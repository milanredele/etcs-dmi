--  ETCS on-board on the bench, the PC's side
--  The joined bench on the host: implementation.

with Bench_Pieces;
with GNAT.Expect;
with GNAT.OS_Lib;
with Interfaces; use Interfaces;
with Join_Net;
with Net_Box;
with Net_UDP;
with Net_Wire;

package body Bench_Join_PC is

   use type Join_Net.Box_T;

   type Child_T is (Board_C, A_C, B_C);
   Procs   : array (Child_T) of GNAT.Expect.Process_Descriptor;
   Running : Boolean := False;
   Dirty   : array (Child_T) of Boolean := (others => False);
   Polls   : Positive := 1;

   Box     : Net_Box.Box_T;
   Frame   : Net_Box.Frame_T := (others => 0);
   Payload : Net_Wire.Octets (1 .. Net_UDP.Max_Payload) := (others => 0);

   Sender   : Bench_Pieces.Sender_T;
   Receiver : Bench_Pieces.Receiver_T;
   Piece    : Byte_Array (1 .. Bench_Pieces.Max_Piece) := (others => 0);

   Rx       : Byte_Array (1 .. 65_536) := (others => 0);
   Rx_First : Positive := 1;
   Rx_Last  : Natural := 0;

   --  The segment's frames in the order they were put on it
   Max_Queue : constant := 512;
   type Slot_T is record
      From   : Join_Net.Box_T := Join_Net.PC;
      Length : Natural range 0 .. 1_514 := 0;
      Data   : Byte_Array (1 .. 1_514) := (others => 0);
   end record;
   type Queue_T is array (1 .. Max_Queue) of Slot_T;
   Queue      : Queue_T;
   Q_Head     : Positive := 1;
   Q_Count    : Natural := 0;
   Overflowed : Natural := 0;

   Shown_Room : constant := 262_144;
   type Shown_T is record
      Data  : Byte_Array (1 .. Shown_Room) := (others => 0);
      Last  : Natural := 0;
   end record;
   Shown  : array (DMI_T) of Shown_T;
   States : array (DMI_T) of DMI_State_T;
   By_Type : array (DMI_T, Byte) of Natural := (others => (others => 0));
   Board_S : Board_State_T;

   type Log_Entry_T is record
      Cycle  : Natural := 0;
      DMI    : DMI_T := A;
      Length : Natural range 0 .. 1_024 := 0;
      Data   : Byte_Array (1 .. 1_024) := (others => 0);
   end record;
   Logs  : array (Log_T, 1 .. Max_Log) of Log_Entry_T;
   Log_N : array (Log_T) of Natural := (others => 0);

   procedure Note (L : Log_T; Cycle : Natural; D : DMI_T; Data : Byte_Array)
   is
      N : constant Natural := Natural'Min (Data'Length, 1_024);
   begin
      if Log_N (L) < Max_Log then
         Log_N (L) := Log_N (L) + 1;
         Logs (L, Log_N (L)).Cycle := Cycle;
         Logs (L, Log_N (L)).DMI := D;
         Logs (L, Log_N (L)).Length := N;
         Logs (L, Log_N (L)).Data (1 .. N) :=
           Data (Data'First .. Data'First + N - 1);
      end if;
   end Note;

   Why     : String (1 .. 512) := (others => ' ');
   Why_N   : Natural := 0;
   Report  : String (1 .. 256) := (others => ' ');
   Report_N : Natural := 0;

   Cut_Off : array (DMI_T) of Boolean := (others => False);

   F_Way   : Way_T := PC_To_Board;
   F_Kind  : Fault_T := None;
   F_Left  : Natural := 0;
   Held    : Slot_T;
   Holding : Boolean := False;

   function Child_Of (D : DMI_T) return Child_T is
     (if D = A then A_C else B_C);

   --  Pipes

   procedure Write_Child (C : Child_T; Kind : Byte; Data : Byte_Array) is
      Message : constant Byte_Array :=
        (Kind, Byte (Data'Length mod 256), Byte (Data'Length / 256)) & Data;
      Pos : Natural := Message'First;
      N   : Integer;
   begin
      while Pos <= Message'Last loop
         N := GNAT.OS_Lib.Write (GNAT.Expect.Get_Input_Fd (Procs (C)),
                                 Message (Pos)'Address,
                                 Message'Last - Pos + 1);
         exit when N <= 0;
         Pos := Pos + N;
      end loop;
   end Write_Child;

   procedure Read_Exact (C : Child_T; Data : out Byte_Array;
                         Ok : out Boolean) is
      Pos : Natural := Data'First;
      N   : Integer;
   begin
      Data := (others => 0);
      Ok := True;
      while Pos <= Data'Last loop
         N := GNAT.OS_Lib.Read (GNAT.Expect.Get_Output_Fd (Procs (C)),
                                Data (Pos)'Address, Data'Last - Pos + 1);
         if N <= 0 then
            Ok := False;
            return;
         end if;
         Pos := Pos + N;
      end loop;
   end Read_Exact;

   procedure Enqueue (From : Join_Net.Box_T; Data : Byte_Array) is
      Slot : Positive;
   begin
      if Q_Count = Max_Queue or else Data'Length > 1_514 then
         Overflowed := Overflowed + 1;
         return;
      end if;
      Slot := (Q_Head + Q_Count - 1) mod Max_Queue + 1;
      Queue (Slot).From := From;
      Queue (Slot).Length := Data'Length;
      Queue (Slot).Data (1 .. Data'Length) := Data;
      Q_Count := Q_Count + 1;
   end Enqueue;

   function Box_Of (C : Child_T) return Join_Net.Box_T is
     (case C is when Board_C => Join_Net.Board, when A_C => Join_Net.DMI_A,
                 when B_C => Join_Net.DMI_B);

   function U32_At (D : Byte_Array; I : Positive) return Natural is
     (Natural (Get_U32 (D, I) and 16#3FFF_FFFF#));

   --  A Sync to the child, its messages taken until its answer
   procedure Sync_Child (C : Child_T) is
      Head : Byte_Array (1 .. 3);
      Data : Byte_Array (1 .. Join_Net.Max_Message);
      Length : Natural;
      Ok   : Boolean;
   begin
      Write_Child (C, Join_Net.Sync, (1 .. 0 => 0));
      loop
         Read_Exact (C, Head, Ok);
         exit when not Ok;
         Length := Natural (Head (2)) + 256 * Natural (Head (3));
         Read_Exact (C, Data (1 .. Length), Ok);
         exit when not Ok;
         if Head (1) = Join_Net.Frame then
            Enqueue (Box_Of (C), Data (1 .. Length));
         elsif Head (1) = Join_Net.Report then
            Report_N := Natural'Min (Length, Report'Length);
            for I in 1 .. Report_N loop
               Report (I) := Character'Val (Data (I));
            end loop;
         elsif Head (1) = Join_Net.Shown and then C /= Board_C then
            declare
               D : constant DMI_T := (if C = A_C then A else B);
               S : Shown_T renames Shown (D);
            begin
               States (D).Shown := States (D).Shown + 1;
               if Length >= 1 then
                  By_Type (D, Data (1)) := By_Type (D, Data (1)) + 1;
               end if;
               if Length + 3 <= S.Data'Last - S.Last then
                  S.Data (S.Last + 1 .. S.Last + 3) :=
                    (4, Byte (Length mod 256), Byte (Length / 256));
                  S.Data (S.Last + 4 .. S.Last + 3 + Length) :=
                    Data (1 .. Length);
                  S.Last := S.Last + 3 + Length;
               end if;
            end;
         elsif Head (1) = Join_Net.DMI_In and then Length >= 5 then
            Note (Board_Log, U32_At (Data, 1), (if Data (5) = 2 then B else A),
                  Data (6 .. Length));
         elsif Head (1) = Join_Net.Sent and then C /= Board_C then
            Note (Box_Log, Board_S.Cycles, (if C = A_C then A else B),
                  Data (1 .. Length));
         elsif Head (1) = Join_Net.Sync then
            if C = Board_C and then Length >= 64 then
               Board_S :=
                 (Cycles => U32_At (Data, 1), Pieces_In => U32_At (Data, 5),
                  Pieces_Out => U32_At (Data, 9),
                  Datagrams_DMI => U32_At (Data, 13),
                  Bytes_DMI => U32_At (Data, 17),
                  Bytes_PC => U32_At (Data, 21),
                  Not_Served => U32_At (Data, 25),
                  Dropped_A => U32_At (Data, 29),
                  Dropped_B => U32_At (Data, 33),
                  Isolations => U32_At (Data, 37),
                  Dark_A => U32_At (Data, 41),
                  Dark_B => U32_At (Data, 45),
                  Broken => U32_At (Data, 49) /= 0,
                  Lost_A => U32_At (Data, 53),
                  Stale_A => U32_At (Data, 57),
                  Corrupted_A => U32_At (Data, 61));
            elsif C /= Board_C and then Length >= 44 then
               declare
                  D : constant DMI_T := (if C = A_C then A else B);
               begin
                  States (D) :=
                    (Started => U32_At (Data, 1) /= 0,
                     Link_Lost => U32_At (Data, 5) /= 0,
                     Accepted => U32_At (Data, 9),
                     Restarts => U32_At (Data, 13),
                     Lost => U32_At (Data, 17), Stale => U32_At (Data, 21),
                     Foreign => U32_At (Data, 25),
                     Corrupted => U32_At (Data, 29),
                     Sent => U32_At (Data, 33),
                     Dark => U32_At (Data, 37) /= 0,
                     Isolated => U32_At (Data, 41) /= 0,
                     Shown => States (D).Shown);
               end;
            end if;
            exit;
         end if;
      end loop;
   end Sync_Child;

   --  The PC's box takes a frame: a piece of the tunnel
   procedure PC_Take (Data : Byte_Array) is
      Got    : Boolean;
      From   : Net_Box.Partner_Index;
      Length : Net_Box.Payload_Length_T;
      Ok     : Boolean;
      N      : Natural;
   begin
      Net_Box.Receive (Box, Net_Wire.Octets (Data), 0, Got, From, Payload,
                       Length);
      if not Got then
         return;
      end if;
      Bench_Pieces.Check (Receiver, Byte_Array (Payload (1 .. Length)), Ok);
      if Ok then
         N := Length - Bench_Pieces.Head_Length - Bench_Pieces.Check_Length;
         if Rx_First > Rx_Last then
            Rx_First := 1;
            Rx_Last := 0;
         end if;
         if N <= Rx'Last - Rx_Last then
            Rx (Rx_Last + 1 .. Rx_Last + N) := Byte_Array
              (Payload (Bench_Pieces.Head_Length + 1
                        .. Bench_Pieces.Head_Length + N));
            Rx_Last := Rx_Last + N;
         end if;
      end if;
   end PC_Take;

   procedure Deliver (S : Slot_T) is
      Station : constant Byte := S.Data (6);
   begin
      case Station is
         when 10 => PC_Take (S.Data (1 .. S.Length));
         when 1 =>
            Write_Child (Board_C, Join_Net.Frame, S.Data (1 .. S.Length));
            Dirty (Board_C) := True;
         when 21 =>
            if not Cut_Off (A) then
               Write_Child (A_C, Join_Net.Frame, S.Data (1 .. S.Length));
               Dirty (A_C) := True;
            end if;
         when 22 =>
            if not Cut_Off (B) then
               Write_Child (B_C, Join_Net.Frame, S.Data (1 .. S.Length));
               Dirty (B_C) := True;
            end if;
         when others => null;
      end case;
   end Deliver;

   function Way_Of (S : Slot_T) return Way_T is
     (case S.From is
         when Join_Net.PC => PC_To_Board,
         when Join_Net.Board =>
           (if S.Data (6) = 10 then Board_To_PC else Board_To_DMI),
         when others => DMI_To_Board);

   --  One byte of the UDP payload one up, the byte two further one down
   procedure Damage (S : in out Slot_T) is
      First : constant := 14 + 20 + 8 + 1;
   begin
      for K in First .. S.Length - 2 loop
         if S.Data (K) < 255 and then S.Data (K + 2) > 0 then
            S.Data (K) := S.Data (K) + 1;
            S.Data (K + 2) := S.Data (K + 2) - 1;
            return;
         end if;
      end loop;
   end Damage;

   procedure Process (S : in out Slot_T) is
      Way : constant Way_T := Way_Of (S);
   begin
      if F_Kind /= None and then F_Left > 0 and then Way = F_Way then
         F_Left := F_Left - 1;
         if F_Left = 0 then
            case F_Kind is
               when Drop => null;
               when Double =>
                  Deliver (S);
                  Deliver (S);
               when Swap =>
                  Held := S;
                  Holding := True;
               when Flip =>
                  Damage (S);
                  Deliver (S);
               when None => null;
            end case;
            return;
         end if;
      end if;
      Deliver (S);
      --  the held frame after the next one of its way to the same box
      --  (the destination MAC, the frame's first six bytes)
      if Holding and then Way = Way_Of (Held)
        and then S.Data (1 .. 6) = Held.Data (1 .. 6)
      then
         Holding := False;
         Deliver (Held);
      end if;
   end Process;

   procedure Run_Network is
      S : Slot_T;
   begin
      loop
         while Q_Count > 0 loop
            S := Queue (Q_Head);
            Q_Head := Q_Head mod Max_Queue + 1;
            Q_Count := Q_Count - 1;
            Process (S);
         end loop;
         exit when not (for some D of Dirty => D);
         for C in Child_T loop
            if Dirty (C) then
               Dirty (C) := False;
               Sync_Child (C);
            end if;
         end loop;
      end loop;
   end Run_Network;

   procedure Spawn (C : Child_T; Program, Argument : String) is
      Args : GNAT.OS_Lib.Argument_List_Access :=
        new GNAT.OS_Lib.Argument_List'(1 => new String'(Argument));
   begin
      GNAT.Expect.Non_Blocking_Spawn
        (Procs (C), Program, Args.all, Buffer_Size => 0,
         Err_To_Out => False);
      GNAT.OS_Lib.Free (Args);
   end Spawn;

   function Image (N : Natural) return String is
      S : constant String := N'Image;
   begin
      return S (S'First + 1 .. S'Last);
   end Image;

   procedure Restart_Board (Board_Program : String; Epoch : Natural) is
      Status : Integer;
   begin
      GNAT.Expect.Close (Procs (Board_C), Status);
      Spawn (Board_C, Board_Program, Image (Epoch));
      Sender := (Data => (others => 0), others => <>);
      Receiver := (others => <>);
      Rx_First := 1;
      Rx_Last := 0;
      Report_N := 0;
      Board_S := (others => <>);
      Dirty := (others => True);
      Run_Network;
   end Restart_Board;

   procedure Restart_DMI (D : DMI_T; DMI_Program : String) is
      Status : Integer;
   begin
      GNAT.Expect.Close (Procs (Child_Of (D)), Status);
      Spawn (Child_Of (D), DMI_Program, (if D = A then "1" else "2"));
      Dirty (Child_Of (D)) := True;
      Run_Network;
   end Restart_DMI;

   procedure Cut_DMI (D : DMI_T; Cut : Boolean) is
   begin
      Cut_Off (D) := Cut;
   end Cut_DMI;

   procedure Start (Board_Program, DMI_Program : String;
                    Status_Polls : Positive;
                    Epoch        : Natural := 1_000) is
   begin
      Polls := Status_Polls;
      Spawn (Board_C, Board_Program, Image (Epoch));
      Spawn (A_C, DMI_Program, "1");
      Spawn (B_C, DMI_Program, "2");
      Running := True;
      Net_Box.Start (Box, Join_Net.Config (Join_Net.PC));
      Sender := (Data => (others => 0), others => <>);
      Receiver := (others => <>);
      Rx_First := 1;
      Rx_Last := 0;
      Q_Count := 0;
      Overflowed := 0;
      Log_N := (others => 0);
      Why_N := 0;
      Report_N := 0;
      F_Kind := None;
      Holding := False;
      Cut_Off := (others => False);
      States := (others => (others => <>));
      By_Type := (others => (others => 0));
      Board_S := (others => <>);
      --  the board's announcement and the DMIs' start requests
      Dirty := (others => True);
      Run_Network;
      for D in DMI_T loop
         Shown (D).Last := 0;
      end loop;
   end Start;

   procedure Stop is
      Status : Integer;
   begin
      if Running then
         for C in Child_T loop
            GNAT.Expect.Close (Procs (C), Status);
         end loop;
         Running := False;
      end if;
   end Stop;

   function Active return Boolean is (Running);

   procedure Send (Data : Byte_Array) is
      Pos    : Natural := Data'First;
      Taken  : Natural;
      Length : Natural;

      procedure Cut is
         Frame_Length : Natural;
      begin
         Bench_Pieces.Cut (Sender, Piece, Length);
         if Length > 0 then
            Net_Box.Send (Box, 1, Net_Wire.Octets (Piece (1 .. Length)), 0,
                          Frame, Frame_Length);
            if Frame_Length > 0 then
               Enqueue (Join_Net.PC, Byte_Array (Frame (1 .. Frame_Length)));
            end if;
         end if;
      end Cut;
   begin
      while Pos <= Data'Last loop
         Bench_Pieces.Put (Sender, Data (Pos .. Data'Last), Taken);
         Pos := Pos + Taken;
         Cut;
      end loop;
      Run_Network;
   end Send;

   procedure Set_Why (Text : String) is
   begin
      Why_N := Natural'Min (Text'Length, Why'Length);
      Why (1 .. Why_N) := Text (Text'First .. Text'First + Why_N - 1);
   end Set_Why;

   procedure Receive (Data : out Byte_Array; Last : out Natural) is
      N : Natural;
   begin
      Data := (others => 0);
      Last := Data'First - 1;
      for P in 1 .. Polls loop
         exit when Rx_First <= Rx_Last;
         Dirty (Board_C) := True;
         Run_Network;
      end loop;
      if Rx_First > Rx_Last then
         Set_Why
           ("no byte of the board within" & Polls'Image
            & " runs of the segment; the PC's tunnel from the board: "
            & (if Receiver.Broken then "broken, " else "whole, ")
            & Bench_Pieces.Image (Receiver) & "; the board's: "
            & (if Board_S.Broken then Report (1 .. Report_N) else "whole")
            & "; pieces PC to board" & Sender.Pieces'Image
            & ", taken by the board" & Board_S.Pieces_In'Image);
         return;
      end if;
      N := Natural'Min (Data'Length, Rx_Last - Rx_First + 1);
      Data (Data'First .. Data'First + N - 1) := Rx (Rx_First .. Rx_First + N - 1);
      Last := Data'First + N - 1;
      Rx_First := Rx_First + N;
   end Receive;

   function Reason return String is (Why (1 .. Why_N));

   procedure Driver (D : DMI_T; Frame : Byte_Array) is
   begin
      Note (Driver_Log, Board_S.Cycles, D, Frame);
      Write_Child (Child_Of (D), Join_Net.Driver, Frame);
      Dirty (Child_Of (D)) := True;
      Run_Network;
   end Driver;

   procedure Desk (D : DMI_T; Frame : Byte_Array) is
   begin
      Write_Child (Child_Of (D), Join_Net.Desk, Frame);
      Dirty (Child_Of (D)) := True;
      Run_Network;
   end Desk;

   procedure Tick_DMIs (Dt_Ms : Natural) is
      Dt : constant Byte_Array := Join_Net.U32 (Dt_Ms);
   begin
      for D in DMI_T loop
         Write_Child (Child_Of (D), Join_Net.Tick, Dt);
         Dirty (Child_Of (D)) := True;
      end loop;
      Run_Network;
   end Tick_DMIs;

   procedure Take_Shown (D : DMI_T; Buffer : out Byte_Array;
                         Last : out Natural) is
      S      : Shown_T renames Shown (D);
      Pos    : Natural := 1;
      Length : Natural;
   begin
      Buffer := (others => 0);
      Last := Buffer'First - 1;
      while Pos + 2 <= S.Last loop
         Length := Natural (S.Data (Pos + 1)) + 256 * Natural (S.Data (Pos + 2));
         exit when Last + 3 + Length > Buffer'Last;
         Buffer (Last + 1 .. Last + 3 + Length) :=
           S.Data (Pos .. Pos + 2 + Length);
         Last := Last + 3 + Length;
         Pos := Pos + 3 + Length;
      end loop;
      S.Data (1 .. S.Last - Pos + 1) := S.Data (Pos .. S.Last);
      S.Last := S.Last - Pos + 1;
   end Take_Shown;

   function DMI_State (D : DMI_T) return DMI_State_T is (States (D));
   function Board_State return Board_State_T is (Board_S);

   function Shown_Of_Type (D : DMI_T; T : Byte) return Natural is
     (By_Type (D, T));
   function PC_Pieces_Out return Natural is (Sender.Pieces);
   function PC_Broken return Boolean is (Receiver.Broken);

   function Entries (L : Log_T) return Natural is (Log_N (L));
   function Cycle (L : Log_T; I : Positive) return Natural is
     (Logs (L, I).Cycle);
   function DMI (L : Log_T; I : Positive) return DMI_T is (Logs (L, I).DMI);
   function Logged (L : Log_T; I : Positive) return Byte_Array is
     (Logs (L, I).Data (1 .. Logs (L, I).Length));

   procedure Inject (Way : Way_T; Fault : Fault_T; After : Positive) is
   begin
      F_Way := Way;
      F_Kind := Fault;
      F_Left := After;
   end Inject;

   function Fault_Done return Boolean is (F_Kind = None or else F_Left = 0);

end Bench_Join_PC;
