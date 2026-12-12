--  ETCS on-board on the bench
--  The board's side of the tunnel: implementation.

with Bench_Tunnel; use Bench_Tunnel;
with Board_Executive;
with EVC_Config;
with EVC_Core;
with EVC_Outbox;
with EVC_Modes;
with EVC_Ports;
with EVC_Position;
with EVC_Retained;
with Interfaces; use Interfaces;

package body Bench_Board is

   pragma Compile_Time_Error
     (EVC_Config.Max_Image_Length > Max_Payload,
      "an image of the largest format does not fit a record");
   pragma Compile_Time_Error
     (EVC_Outbox.Capacity > Max_Payload,
      "an output record does not fit a record");
   pragma Compile_Time_Error
     (EVC_Ports.Port_T'Pos (EVC_Ports.Port_T'Last) /= Natural (Last_Port),
      "the ports are not the kinds 0 .. Last_Port");

   Parser : Parser_T;

   --  The bench's storage of the configuration image: the payload of
   --  the last Configure record (none until one came)
   Stored      : EVC_Bytes.Byte_Array (1 .. Max_Payload);
   Stored_Last : Natural range 0 .. Max_Payload := 0;

   --  The records kept for the executive's next taking of the inputs,
   --  whole records in their order; one that does not fit is dropped
   Kept_Room    : constant := 8_192;
   Kept         : EVC_Bytes.Byte_Array (1 .. Kept_Room);
   Kept_Used    : Natural range 0 .. Kept_Room := 0;
   Kept_Read    : Natural range 0 .. Kept_Room := 0;
   Kept_Dropped : Natural := 0;

   --  The timer in lock-step: the tick record's flag and the clock
   --  advanced by its time
   Tick_Pending : Boolean := False;
   Wall         : Unsigned_32 := 0;
   Served       : Natural := 0;

   --  The check of the output records sent in this turn
   Outputs_Sent  : Boolean := False;
   Outputs_Check : Unsigned_32 := 0;

   Answered : Natural := 0;

   --  The DMI's frames handed to the on-board and those dropped by the
   --  caller (saturating)
   DMI_Handed  : Natural := 0;
   DMI_Dropped : Natural := 0;

   --  The output records the tunnel carries when the DMI has its link
   Rest      : EVC_Bytes.Byte_Array (1 .. EVC_Outbox.Take_Room);
   Rest_Last : Natural := 0;

   --  The PC's two copies of the kept data (Kept_Copy), the copy used
   --  at the last power-up, the image of the last cycle
   subtype Copy_Bytes_T is
     EVC_Bytes.Byte_Array (1 .. EVC_Retained.Image_Length);
   type Copies_T is array (1 .. 2) of Copy_Bytes_T;
   Copies      : Copies_T;
   Copy_Length : array (1 .. 2) of Natural range 0 .. EVC_Retained.Image_Length
     := (others => 0);
   Copy_Used   : EVC_Retained.Copy_T := EVC_Retained.None;
   Image       : EVC_Retained.Image_T;
   use type EVC_Retained.Copy_T;

   --  The kind of the start the last Initialise record named (the PC
   --  says it on the bench, the chip's reset cause on the board)
   Kind : EVC_Retained.Start_T := EVC_Retained.Power_Was_Off;

   function Start_Kind return EVC_Retained.Start_T is (Kind);

   procedure Count (N : in out Natural) is
   begin
      if N < Natural'Last then
         N := N + 1;
      end if;
   end Count;

   function Records return Natural is (Parser.Records);
   function Dropped return Natural is (Parser.Dropped);
   function Turns return Natural is (Answered);
   function Services return Natural is (Served);

   function Sat_16 (N : Natural) return Unsigned_16 is
     (Unsigned_16 (Natural'Min (N, Natural (Unsigned_16'Last))));

   --  The executive's formals in lock-step

   procedure Start_Timer (Period : Positive) is null;

   function Flag_Set return Boolean is (Tick_Pending);

   procedure Clear_Flag is
   begin
      Tick_Pending := False;
   end Clear_Flag;

   function Clock_Ms return Unsigned_32 is (Wall);

   --  No watchdog runs on the bench: a failure state lasts until the
   --  PC's next power-up
   procedure Start_Watchdog is null;

   procedure Serve_Watchdog is
   begin
      Count (Served);
   end Serve_Watchdog;

   procedure Read_Image (Image : out EVC_Bytes.Byte_Array;
                         Length : out Natural) is
      N : constant Natural := Natural'Min (Stored_Last, Image'Length);
   begin
      Image := (others => 0);
      Image (Image'First .. Image'First + N - 1) := Stored (1 .. N);
      Length := Stored_Last;
   end Read_Image;

   --  The copies the PC gave back, when the kept data are carried;
   --  else a board without a store: at a power-up after the power was
   --  off an installed board, the installation's empty image in both
   --  copies (EVC_Retained.Installation_Image: a new on-board), at a
   --  reset none (System Failure, Board_Executive X1)
   procedure Restore_Kept (Restored : out Boolean) is
   begin
      Copy_Used := EVC_Retained.None;
      if Carry_Kept then
         EVC_Core.Give_Retained (Copies (1) (1 .. Copy_Length (1)),
                                 Copies (2) (1 .. Copy_Length (2)),
                                 Copy_Used);
      elsif EVC_Retained."=" (Kind, EVC_Retained.Power_Was_Off) then
         declare
            Installed : EVC_Retained.Image_T;
         begin
            EVC_Retained.Installation_Image (Installed);
            EVC_Core.Give_Retained (Installed, Installed, Copy_Used);
         end;
      end if;
      Restored := Copy_Used /= EVC_Retained.None;
   end Restore_Kept;

   --  The next kept input; Set_UTC and Enter_Failure on the way are
   --  acted on in their place
   procedure Next_Input (Port    : out EVC_Ports.Port_T;
                         Payload : out EVC_Bytes.Byte_Array;
                         Last    : out Natural;
                         Got     : out Boolean) is
      Kind   : Kind_T;
      Length : Natural;
      First  : Positive;
   begin
      Port := EVC_Ports.Port_T'First;
      Payload := (others => 0);
      Last := Payload'First - 1;
      Got := False;
      while not Got and then Kept_Read + Header_Length <= Kept_Used loop
         Kind := Kept (Kept_Read + 1);
         Length := Natural (Kept (Kept_Read + 2))
                   + 256 * Natural (Kept (Kept_Read + 3));
         First := Kept_Read + Header_Length + 1;
         Kept_Read := Kept_Read + Header_Length + Length;
         if Kind <= Last_Port then
            if Length <= Payload'Length then
               Port := EVC_Ports.Port_T'Val (Natural (Kind));
               if EVC_Ports."=" (Port, EVC_Ports.DMI) then
                  Count (DMI_Handed);
               end if;
               Last := Payload'First + Length - 1;
               Payload (Payload'First .. Last) :=
                 Kept (First .. First + Length - 1);
               Got := True;
            else
               Count (Kept_Dropped);
            end if;
         elsif Kind = Set_UTC then
            EVC_Core.Set_UTC (EVC_Bytes.Get_U32 (Kept, First));
         elsif Kind = Enter_Failure then
            EVC_Core.Enter_Failure;
         end if;
      end loop;
      if Kept_Read >= Kept_Used then
         Kept_Read := 0;
         Kept_Used := 0;
      end if;
   end Next_Input;

   procedure Send_Outputs (Data : EVC_Bytes.Byte_Array) is
      Pos    : Natural := Data'First;
      Length : Natural;
      DMI    : constant Kind_T := EVC_Ports.Port_T'Pos (EVC_Ports.DMI);
   begin
      if not DMI_Link then
         Outputs_Check := EVC_Config.CRC_32 (Data);
         Outputs_Sent := True;
         Send (Data);
         return;
      end if;
      --  the DMI's records to its link, the others to the tunnel
      Rest_Last := 0;
      while Pos + Header_Length - 1 <= Data'Last loop
         Length := Natural (Data (Pos + 1)) + 256 * Natural (Data (Pos + 2));
         exit when Length > Data'Last - Pos - Header_Length + 1;
         if Data (Pos) = DMI then
            Send_DMI (Data (Pos + Header_Length
                            .. Pos + Header_Length + Length - 1));
         elsif Header_Length + Length <= Rest'Length - Rest_Last then
            Rest (Rest_Last + 1 .. Rest_Last + Header_Length + Length) :=
              Data (Pos .. Pos + Header_Length + Length - 1);
            Rest_Last := Rest_Last + Header_Length + Length;
         end if;
         Pos := Pos + Header_Length + Length;
      end loop;
      Outputs_Check := EVC_Config.CRC_32 (Rest (1 .. Rest_Last));
      Outputs_Sent := True;
      Send (Rest (1 .. Rest_Last));
   end Send_Outputs;

   package Exec is new Board_Executive
     (Period_Ms      => Period_Ms,
      Max_Overruns   => Max_Overruns,
      Start_Timer    => Start_Timer,
      Flag_Set       => Flag_Set,
      Clear_Flag     => Clear_Flag,
      Clock_Ms       => Clock_Ms,
      Start_Watchdog => Start_Watchdog,
      Serve_Watchdog => Serve_Watchdog,
      Read_Image     => Read_Image,
      Restore_Kept   => Restore_Kept,
      Start_Kind     => Start_Kind,
      Next_Input     => Next_Input,
      Send           => Send_Outputs);

   function Cycles return Natural is (Exec.Cycles);

   procedure Send_Status is
      None : constant EVC_Bytes.Byte_Array (1 .. 0) := (others => 0);
      S : constant Status_Record_T :=
        (Failed        => Exec.Failed,
         Config_Status => EVC_Config.Status_T'Pos (EVC_Config.Last_Status),
         Loaded        => EVC_Config.Loaded,
         Executive     => Exec.State_T'Pos (Exec.State),
         Rejections    => Sat_16 (EVC_Config.Rejections),
         Dropped       => Sat_16 (Natural'Min (Parser.Dropped, 65_535)
                                  + Natural'Min (Kept_Dropped, 65_535)),
         Time_Ms       => Unsigned_64 (EVC_Core.Time_Ms),
         Image_Check   => Exec.Image_Check,
         Outputs_Check => (if Outputs_Sent then Outputs_Check
                           else EVC_Config.CRC_32 (None)),
         Cab           => EVC_Position.Cab_T'Pos (EVC_Position.Active_Cab),
         Kept_Used     => EVC_Retained.Copy_T'Pos (Copy_Used),
         Level_Status  => EVC_Modes.Level_Status_T'Pos
                            (EVC_Core.Level_Status),
         Level         => EVC_Modes.Level_T'Pos (EVC_Core.Level),
         DMI_Handed    => Sat_16 (DMI_Handed),
         DMI_Dropped   => Sat_16 (DMI_Dropped),
         Mode          => EVC_Modes.Mode_T'Pos (EVC_Core.Mode));
   begin
      Send (Header (Status, Status_Length));
      Send (Encode (S));
      Outputs_Sent := False;
      Count (Answered);
      End_Turn;
   end Send_Status;

   --  The kept image of the cycle that just ran, to the PC
   procedure Send_Kept is
      Copy : EVC_Retained.Copy_T;
      Which : constant EVC_Bytes.Byte_Array (1 .. 1) := (others => 1);
   begin
      EVC_Core.Take_Retained (Image, Copy);
      Send (Header (Bench_Tunnel.Kept, 1 + Image'Length));
      Send ((if Copy = EVC_Retained.First then Which else (1 => 2)));
      Send (Image);
   end Send_Kept;

   procedure Take_DMI (Frame : EVC_Bytes.Byte_Array) is
      N : constant Natural := Header_Length + Frame'Length;
   begin
      if Frame'Length > Max_Payload or else N > Kept'Length - Kept_Used then
         Count (Kept_Dropped);
         return;
      end if;
      Kept (Kept_Used + 1 .. Kept_Used + Header_Length) :=
        Header (EVC_Ports.Port_T'Pos (EVC_Ports.DMI), Frame'Length);
      Kept (Kept_Used + Header_Length + 1 .. Kept_Used + N) := Frame;
      Kept_Used := Kept_Used + N;
   end Take_DMI;

   procedure Count_DMI_Dropped is
   begin
      Count (DMI_Dropped);
   end Count_DMI_Dropped;

   --  The record kept for the executive
   procedure Keep is
      N : constant Natural := Header_Length + Parser.Length;
   begin
      if N > Kept'Length - Kept_Used then
         Count (Kept_Dropped);
         return;
      end if;
      Kept (Kept_Used + 1 .. Kept_Used + Header_Length) :=
        Header (Parser.Kind, Parser.Length);
      Kept (Kept_Used + Header_Length + 1 .. Kept_Used + N) :=
        Parser.Data (1 .. Parser.Length);
      Kept_Used := Kept_Used + N;
   end Keep;

   --  The record Parser holds
   procedure Act is
      Payload : EVC_Bytes.Byte_Array renames
        Parser.Data (1 .. Parser.Length);
   begin
      case Parser.Kind is
         when 0 .. Last_Port | Set_UTC | Enter_Failure =>
            Keep;
         when Initialise =>
            Kind := (if Parser.Length = 1 and then Payload (1) = 1
                     then EVC_Retained.Reset_With_Power
                     else EVC_Retained.Power_Was_Off);
            Exec.Take_Inputs;
            Exec.Start;
            --  the image of the power-up, before the first cycle
            if Carry_Kept and then Exec."=" (Exec.State, Exec.Running) then
               Send_Kept;
            end if;
         when Configure =>
            Exec.Take_Inputs;
            Stored (1 .. Parser.Length) := Payload;
            Stored_Last := Parser.Length;
         when Tick =>
            Wall := Wall + EVC_Bytes.Get_U32 (Payload, 1);
            Tick_Pending := True;
            declare
               Before : constant Natural := Exec.Cycles;
            begin
               Exec.Step;
               if Carry_Kept and then Exec.Cycles /= Before then
                  Send_Kept;
               end if;
            end;
            Send_Status;
         when Kept_Copy =>
            if Payload (1) in 1 .. 2 then
               Copy_Length (Natural (Payload (1))) :=
                 Natural'Min (Parser.Length - 1, Copy_Bytes_T'Length);
               Copies (Natural (Payload (1)))
                 (1 .. Copy_Length (Natural (Payload (1)))) :=
                 Payload (2 .. 1 + Copy_Length (Natural (Payload (1))));
            end if;
         when Sync =>
            Exec.Take_Inputs;
            Send_Status;
         when others =>
            --  Valid admits no other kind from the PC
            null;
      end case;
   end Act;

   procedure Receive (Data : EVC_Bytes.Byte_Array) is
      Complete : Boolean;
   begin
      for B of Data loop
         Push (Parser, From_PC, B, Complete);
         if Complete then
            Act;
         end if;
      end loop;
   end Receive;

end Bench_Board;
