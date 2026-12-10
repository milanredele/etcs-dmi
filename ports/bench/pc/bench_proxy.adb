--  ETCS on-board on the bench, the PC's side
--  The proxy of the on-board: implementation.

with Bench_PC_Link;
with EVC_Outbox;

package body EVC_Core is

   use Bench_Tunnel;
   use EVC_Bytes;
   use type Interfaces.Unsigned_8;
   use type Interfaces.Unsigned_32;

   --  The records of the PC's turn, sent at its end (or when full)
   Queue   : Byte_Array (1 .. 16_384) := (others => 0);
   Queued  : Natural := 0;
   Turn_Records, Turn_Bytes : Natural := 0;

   --  The outputs of the last cycle, for Take_Outputs
   Taken   : Byte_Array (1 .. EVC_Outbox.Take_Room) := (others => 0);
   Taken_N : Natural := 0;

   --  The board's bytes: the reader and the piece being read
   Reader  : Parser_T;
   Rx      : Byte_Array (1 .. 4_096) := (others => 0);
   Rx_Pos  : Positive := 1;
   Rx_Last : Natural := 0;

   Status_Of_Board : Status_Record_T;
   Stale           : Boolean := True;

   --  The image of the last Configure and its check; the check of the
   --  image the configuration was loaded from (0: none)
   Candidate       : Byte_Array (1 .. Max_Payload) := (others => 0);
   Candidate_Last  : Natural := 0;
   Candidate_Check : Interfaces.Unsigned_32 := 0;
   Mirror_Check    : Interfaces.Unsigned_32 := 0;

   C : Counts_T;

   --  The test switch: the next record of Lose_Kind is lost
   Losing    : Boolean := False;
   Lose_Kind : Kind_T := 0;

   procedure Lose_Next (Kind : Kind_T) is
   begin
      Losing := True;
      Lose_Kind := Kind;
   end Lose_Next;

   function Inc (N : Natural; By : Natural := 1) return Natural is
     (if N <= Natural'Last - By then N + By else Natural'Last);

   --  The status against the turn: the outputs' check, the image
   procedure Verify (Turn_Number : Natural) is
      S : Status_Record_T renames Status_Of_Board;
   begin
      if EVC_Config.CRC_32 (Taken (1 .. Taken_N)) /= S.Outputs_Check then
         C.Outputs_Mismatch := Inc (C.Outputs_Mismatch);
         if C.First_Mismatch = 0 then
            C.First_Mismatch := Turn_Number;
         end if;
      end if;
      if S.Image_Check /= 0 and then S.Image_Check /= Mirror_Check then
         if Candidate_Last > 0 and then S.Image_Check = Candidate_Check
         then
            EVC_Config.Load (Candidate (1 .. Candidate_Last));
            Mirror_Check := Candidate_Check;
         else
            C.Image_Mismatch := Inc (C.Image_Mismatch);
         end if;
      end if;
   end Verify;


   procedure Flush is
   begin
      if Queued > 0 then
         Bench_PC_Link.Send (Queue (1 .. Queued));
         Queued := 0;
      end if;
   end Flush;

   procedure Put (Kind : Kind_T; Payload : Byte_Array) is
      Length : constant Natural := Payload'Length;
   begin
      if Length > Max_Payload then
         C.Dropped := Inc (C.Dropped);
         return;
      elsif Losing and then Kind = Lose_Kind then
         Losing := False;
         return;
      end if;
      if Queued + Header_Length + Length > Queue'Length then
         Flush;
      end if;
      Queue (Queued + 1 .. Queued + Header_Length) := Header (Kind, Length);
      Queue (Queued + Header_Length + 1 .. Queued + Header_Length + Length)
        := Payload;
      Queued := Queued + Header_Length + Length;
      Turn_Records := Turn_Records + 1;
      Turn_Bytes := Turn_Bytes + Header_Length + Length;
   end Put;

   procedure Put_U32 (Kind : Kind_T; Value : Interfaces.Unsigned_32) is
   begin
      Put (Kind, (Byte (Value and 16#FF#),
                  Byte (Interfaces.Shift_Right (Value, 8) and 16#FF#),
                  Byte (Interfaces.Shift_Right (Value, 16) and 16#FF#),
                  Byte (Interfaces.Shift_Right (Value, 24))));
   end Put_U32;

   --  End the PC's turn with Kind (Tick or Sync) and read the board's
   --  answer to its status
   procedure Turn (Kind : Kind_T; Dt : Interfaces.Unsigned_32) is
      Complete : Boolean;
      Done     : Boolean := False;
      In_Records, In_Bytes : Natural := 0;
   begin
      if Kind = Bench_Tunnel.Tick then
         Put_U32 (Kind, Dt);
      else
         Put (Kind, (1 .. 0 => 0));
      end if;
      Flush;
      Taken_N := 0;
      while not Done loop
         if Rx_Pos > Rx_Last then
            Bench_PC_Link.Receive (Rx, Rx_Last);
            Rx_Pos := 1;
            if Rx_Last = 0 then
               C.Lost := True;
               Status_Of_Board.Failed := True;
               exit;
            end if;
         end if;
         Push (Reader, From_Board, Rx (Rx_Pos), Complete);
         Rx_Pos := Rx_Pos + 1;
         if Complete then
            In_Records := In_Records + 1;
            In_Bytes := In_Bytes + Header_Length + Reader.Length;
            if Reader.Kind = Status then
               Status_Of_Board := Decode (Reader.Data (1 .. Status_Length));
               Done := True;
            elsif Taken_N + Header_Length + Reader.Length <= Taken'Length
            then
               Taken (Taken_N + 1 .. Taken_N + Header_Length) :=
                 Header (Reader.Kind, Reader.Length);
               Taken (Taken_N + Header_Length + 1
                      .. Taken_N + Header_Length + Reader.Length) :=
                 Reader.Data (1 .. Reader.Length);
               Taken_N := Taken_N + Header_Length + Reader.Length;
            else
               C.Dropped := Inc (C.Dropped);
            end if;
         end if;
      end loop;
      Stale := False;
      C.Turns := Inc (C.Turns);
      if Done then
         Verify (C.Turns);
      end if;
      C.Records_Out := Inc (C.Records_Out, Turn_Records);
      C.Bytes_Out := Inc (C.Bytes_Out, Turn_Bytes);
      C.Records_In := Inc (C.Records_In, In_Records);
      C.Bytes_In := Inc (C.Bytes_In, In_Bytes);
      C.Max_Records_Out := Natural'Max (C.Max_Records_Out, Turn_Records);
      C.Max_Bytes_Out := Natural'Max (C.Max_Bytes_Out, Turn_Bytes);
      C.Max_Records_In := Natural'Max (C.Max_Records_In, In_Records);
      C.Max_Bytes_In := Natural'Max (C.Max_Bytes_In, In_Bytes);
      C.Dropped := Natural'Max (C.Dropped, Reader.Dropped);
      C.Board_Dropped := Natural (Status_Of_Board.Dropped);
      Turn_Records := 0;
      Turn_Bytes := 0;
   end Turn;

   procedure Initialise is
   begin
      Put (Bench_Tunnel.Initialise, (1 .. 0 => 0));
      --  the board's power-up: failed or not by its image
      Stale := True;
   end Initialise;

   procedure Configure (Bytes : Byte_Array) is
   begin
      Put (Bench_Tunnel.Configure, Bytes);
      Candidate_Last := 0;
      if Bytes'Length <= Candidate'Length then
         Candidate (1 .. Bytes'Length) := Bytes;
         Candidate_Last := Bytes'Length;
         --  as the board's executive names an image (Board_Executive)
         Candidate_Check :=
           EVC_Config.CRC_32
             (Bytes (Bytes'First
                     .. Bytes'Last - Natural'Min (4, Bytes'Length)));
      end if;
      Stale := True;
   end Configure;

   procedure Set_UTC (Seconds : Interfaces.Unsigned_32) is
   begin
      Put_U32 (Bench_Tunnel.Set_UTC, Seconds);
   end Set_UTC;

   procedure Handle_Input (Port    : EVC_Ports.Port_T;
                           Payload : Byte_Array) is
   begin
      Put (EVC_Ports.Port_T'Pos (Port), Payload);
   end Handle_Input;

   procedure Tick (Dt_Ms : Natural) is
   begin
      Turn (Bench_Tunnel.Tick, Interfaces.Unsigned_32 (Dt_Ms));
   end Tick;

   procedure Take_Outputs (Buffer : out Byte_Array; Last : out Natural) is
      Pos    : Natural := 1;
      Length : Natural;
   begin
      Buffer := (others => 0);
      Last := Buffer'First - 1;
      --  whole records, as many as fit, the others kept
      while Pos + Header_Length - 1 <= Taken_N loop
         Length := Natural (Taken (Pos + 1)) + 256 * Natural (Taken (Pos + 2));
         exit when Last + Header_Length + Length > Buffer'Last;
         Buffer (Last + 1 .. Last + Header_Length + Length) :=
           Taken (Pos .. Pos + Header_Length + Length - 1);
         Last := Last + Header_Length + Length;
         Pos := Pos + Header_Length + Length;
      end loop;
      Taken (1 .. Taken_N - Pos + 1) := Taken (Pos .. Taken_N);
      Taken_N := Taken_N - Pos + 1;
   end Take_Outputs;

   procedure Enter_Failure is
   begin
      Put (Bench_Tunnel.Enter_Failure, (1 .. 0 => 0));
      Stale := True;
   end Enter_Failure;

   function Board_Status return Status_Record_T is
   begin
      if Stale then
         Turn (Sync, 0);
      end if;
      return Status_Of_Board;
   end Board_Status;

   function Failed return Boolean is (Board_Status.Failed);

   function Time_Ms return Time_Ms_T is
     (Time_Ms_T (Board_Status.Time_Ms));

   --  The image of the last Configure not yet named by a status: the
   --  board's status first
   function Configuration return EVC_Config.Config_T is
   begin
      if Candidate_Last > 0 and then Candidate_Check /= Mirror_Check
        and then Stale
      then
         Turn (Sync, 0);
      end if;
      return EVC_Config.Current;
   end Configuration;

   function Counts return Counts_T is (C);

   procedure Reset_Counts is
   begin
      C := (others => <>);
   end Reset_Counts;

   procedure Send_Raw (Kind : Kind_T; Payload : Byte_Array) is
   begin
      Flush;
      Bench_PC_Link.Send ((Kind, Byte (Payload'Length mod 256),
                           Byte (Payload'Length / 256 mod 256)));
      Bench_PC_Link.Send (Payload);
   end Send_Raw;

end EVC_Core;
