--  ETCS on-board (EVC)
--  The test bench of the SUBSET-076 runner, body.

pragma Ada_2012;
with Ada.Real_Time;   use type Ada.Real_Time.Time;
with Interfaces.C;
with Ada.Streams;     use Ada.Streams;
with Ada.Streams.Stream_IO;
with Ada.Text_IO;
with DMI_Ack;
with DMI_Core;
with DMI_Protocol;
with DMI_Text_Messages;
with DMI_Windows;
with Display;
with Supplementary_Driving_Info;
with EVC_Braking;
with EVC_Build_Up;
with EVC_Core;
with EVC_Distances;
with EVC_DMI_Port;
with EVC_Modes;
with EVC_National_Values;
with EVC_Supervision_Input;
with EVC_Fixed;
with EVC_Outbox;
with EVC_Ports;       use EVC_Ports;
with EVC_Position;
with EVC_Radio;
with EVC_SDM;

package body S076_Bench is


   use type EVC_Bytes.Byte_Array;

   ---------------------------------------------------------------------
   --  State of the world
   ---------------------------------------------------------------------

   Is_Powered : Boolean := False;
   --  the on-board was powered since Reset: a power-up after it keeps
   --  the data of 4.10 column NP (EVC_Core.Power_Up), the first one is
   --  that of a new on-board (EVC_Core.Initialise)
   Was_Powered : Boolean := False;
   --  The cold movement detection of the odometer (3.15.8): what it
   --  reports (Set_Cold_Movement), the train's position at the
   --  power-down, and the first sample after a power-up of a powered
   --  on-board still to report it (3.15.8.2)
   Cold_Info : Cold_Info_T := Cold_Not_Available;
   Off_X_Cm  : Integer_64 := 0;
   Cold_Due  : Boolean := False;
   --  the traction status last told to the train interface (Cycle)
   Traction_Told : Boolean := False;
   Traction_On   : Boolean := False;
   Radio_Systems : EVC_Config.Radio_Systems_T := EVC_Config.Both_Systems;
   Network_Type : EVC_Config.Network_Type_T := EVC_Config.GSMR;
   Default_MN : EVC_Config.Network_Id_T := 0;
   Voltages : Natural := EVC_Config.Default_Fixed_Train.Voltages;
   --  The gamma sheet of Set_Gamma and the field it lacked
   Gamma_Sheet : S076_Sequences.Gamma_Sheet_T;
   Gamma_T41   : Boolean := False;
   --  T41 of 3.11.11.6, ms (the on-board's EVC_PBD.T_41)
   T41_Ms      : constant := 1_000;
   Gap         : String (1 .. 48) := (others => ' ');
   Gap_Length  : Natural := 0;
   Clock      : Unsigned_64 := 0;

   --  the RTM input held by Hold_RTM
   Hold_Data     : Byte_Array (1 .. 256) := (others => 0);
   Hold_Length   : Natural := 0;
   Hold_At       : Unsigned_64 := 0;
   Hold_Given    : Boolean := False;
   Hold_Given_At : Unsigned_64 := 0;
   --  given, its step not reached: what New_Window keeps (the first
   --  record, JRU message and radio message since it was given)
   Hold_Keep     : Boolean := False;
   Hold_JRU      : Positive := 1;
   Hold_Msg      : Positive := 1;
   Hold_Radio    : Positive := 1;

   X_Cm      : Integer_64 := 0;     -- antenna, track position
   V_Cms     : Natural := 0;
   Dir       : Integer := 1;
   Odo_Over  : Integer_64 := 0;
   Odo_Under : Integer_64 := 0;
   Acc       : Integer_64 := Accuracy_Per_Mille;
   --  The over- and under-reading's growth not yet stated, in thousandths
   --  of a cm: a cycle adds abs Step * Acc of them and the odometer states
   --  the whole cm, so the interval is Acc per mille of the distance at
   --  every speed (truncated per cycle, a cycle under 1000 / Acc cm added
   --  nothing: at 10 per mille the interval stayed 0 below 36 km/h, a
   --  cycle of 100 cm, and was 0.6 % at 60 km/h, 1.67 cm truncated to 1)
   Odo_Rem   : Integer_64 := 0;
   --  B191: the speed's confidence interval of SUBSET-041 5.3.1.2
   Speed_Acc : Boolean := False;
   --  B262: the speed asked for (Set_Speed), the braking model's
   --  percentage (0: none), and whether the train is below the speed
   --  asked for because of a brake
   Demand_Cms : Natural := 0;
   Lambda     : Natural := 0;
   Is_Braked  : Boolean := False;
   Spent      : Boolean := False;   -- Forced_Spent
   Service_On     : Boolean := True;
   Floor_Cms  : Natural := 0;
   --  EB_Latched: the emergency brake of a protection has stopped the
   --  train and is still commanded
   Latched    : Boolean := False;

   Max_Balises : constant := 64;
   type Balise_T is record
      At_Cm : Integer_64 := 0;
      Bits  : Natural := 0;
      Data  : Byte_Array (1 .. 104) := (others => 0);
      Used  : Boolean := False;
      --  already passed when placed: delivered at the next cycle
      Immediate : Boolean := False;
   end record;
   Balises : array (1 .. Max_Balises) of Balise_T;

   --  frames of the DMI for the on-board's next cycle
   Max_Pending : constant := 32;
   type Frame_Slot_T is record
      Data   : Byte_Array (1 .. 600) := (others => 0);
      Length : Natural := 0;
   end record;
   Pending       : array (1 .. Max_Pending) of Frame_Slot_T;
   Pending_Count : Natural := 0;

   Now     : State_T;
   Win     : Seen_T;
   Cycles  : Natural := 0;

   JRU_List  : array (1 .. Max_JRU) of JRU_Record_T;
   JRU_N     : Natural := 0;

   --  The messages of the window, as received on the port JRU
   type Message_Slot_T is record
      Length : Natural := 0;
      Data   : Byte_Array (1 .. EVC_Ports.JRU_Max_Length) := (others => 0);
   end record;
   Messages   : array (1 .. Max_Messages) of Message_Slot_T;
   Messages_N : Natural := 0;
   Last_Mode, Last_Level_Status, Last_Level : Natural := No_Value;
   --  the bench time of the last entry into TR (0 none)
   Trip_At : Unsigned_64 := 0;
   Last_Commands : Natural := 0;
   Last_Mon, Last_Sup : Natural := 0;

   --  The ring of the supervision changes (Change_T), the commands and
   --  status of the last cycle
   Changes      : array (1 .. Max_Changes) of Change_T;
   Change_Head  : Natural := 0;   -- the latest
   Changes_Kept : Natural := 0;
   Prev_Status  : EVC_SDM.Status_T := EVC_SDM.NoS;
   Prev_SB, Prev_EB, Prev_TCO : Boolean := False;
   --  the quantities of the cycle before (Change_T.Before_*), Prev_Seen
   --  once a cycle was noted since Reset
   Prev_Seen  : Boolean := False;
   Prev_Track : Integer_64 := 0;
   Prev_V_Est : Natural := 0;
   Prev_Over  : Integer_64 := 0;
   LRBG_Known : Boolean := False;
   --  the identity (u24 of the JRU events 2 and 10) of the LRBG and of
   --  the last balise group whose telegram was accepted, No_Value before
   LRBG_Id, Last_BG_Id : Natural := No_Value;
   TC_Phase   : array (0 .. 255) of Integer := (others => -1);
   --  By M_TRACKCOND_TI, the last message 45 gave D_MAXSFE_TO_START -32768
   Start_Gone : array (0 .. 15) of Boolean := (others => False);
   --  the spread spectrum key the on-board last told the loop reader
   Loop_Key : Natural := EVC_Ports.LTM_No_Key;

   Texts   : array (1 .. Max_Events) of Text_Event_T;
   Texts_N : Natural := 0;
   --  The texts the DMI shows since the power-up, across windows: put by
   --  MSG_TEXT, taken off by MSG_TEXT_REMOVE of their identity; and the
   --  classes of which one was ever put (S076_Run.Text_Message)
   type Shown_Text_T is record
      Id    : Natural := 0;
      Class : Natural := 0;
   end record;
   Shown   : array (1 .. Max_Events) of Shown_Text_T;
   Shown_N : Natural := 0;
   Ever_Shown : array (0 .. 3) of Boolean := (others => False);
   SSs     : array (1 .. Max_Events) of SS_Event_T;
   SSs_N   : Natural := 0;
   Sent_N  : Natural := 0;

   Radio_List : array (1 .. Max_Radio) of Radio_Out_T;
   Radio_N    : Natural := 0;
   type Per_Session_I64 is array (1 .. RTM_Max_Sessions) of Integer_64;
   type Per_Session_U64 is array (1 .. RTM_Max_Sessions) of Unsigned_64;
   type Per_Session_Nat is array (1 .. RTM_Max_Sessions) of Natural;
   type By_Nid_T is array (1 .. RTM_Max_Sessions, 0 .. 255) of Integer_64;
   Last_T    : Per_Session_I64 := (others => -1);
   Last_Ms   : Per_Session_U64 := (others => 0);
   Last_Req  : Per_Session_Nat := (others => 0);
   --  e5/registration: the mobile of a session registers to the
   --  network it is ordered to in the next cycle (the sequences
   --  give SA-REGISTRATION.Indication in 12 cases only, "usually
   --  not specified"; the power-up registration of 3.5.6.1 a is
   --  silent in all)
   Registering : array (1 .. RTM_Max_Sessions) of Boolean :=
     (others => False);
   --  EURORADIO's connection establishment timer Testab (SUBSET-037
   --  6.2.4.2.16, 40 s by 6.3.2.3.1): set at each set-up request of a
   --  session, stopped by any RTM event or message given for it or by a
   --  release request; at its time-out the safety layer's
   --  Sa-DISCONNECT.indication, the RTM port's Set_Up_Failed, which the
   --  on-board answers with a new request (3050700_03 step 73: the
   --  request of 147.0 s repeated at 187.0 s)
   Testab_Ms : constant := 40_000;
   Set_Up_Pending : array (1 .. RTM_Max_Sessions) of Boolean :=
     (others => False);
   Set_Up_At      : Per_Session_U64 := (others => 0);
   --  The FRMCS on-board, where installed, reports itself connected and
   --  not registered to the FRMCS Radio Network in the first cycle after
   --  each power-up (3.5.6.1.3, the RTM port's event 8), never
   --  registered: the laboratory had no FRMCS simulator (the sequences'
   --  "without FRMCS simulator available in laboratory"), and its timer
   --  steps of A.3.1 count from that detection with no
   --  SA-REGISTRATION.Indication (3050600_06 step 57, 5040300_23 to 25)
   FRMCS_Due : Boolean := False;
   --  the bench times of that report and of the latest registration
   --  request of a GSM-R mobile since the power-up (0: none)
   FRMCS_Detected_At : Unsigned_64 := 0;
   GSMR_Order_At     : Unsigned_64 := 0;
   T_By_Nid  : By_Nid_T := (others => (others => -1));

   procedure Clear_Radio is
   begin
      Last_T := (others => -1);
      Last_Ms := (others => 0);
      Last_Req := (others => 0);
      Registering := (others => False);
      Set_Up_Pending := (others => False);
      T_By_Nid := (others => (others => -1));
      --  the DMI starts with no text at the power-up
      Shown_N := 0;
      Ever_Shown := (others => False);
   end Clear_Radio;

   ---------------------------------------------------------------------
   --  Byte helpers
   ---------------------------------------------------------------------

   function Get16 (B : Byte_Array; I : Natural) return Natural is
     (Natural (B (I)) + 256 * Natural (B (I + 1)));

   function Get32 (B : Byte_Array; I : Natural) return Unsigned_32 is
     (Unsigned_32 (B (I)) + 256 * (Unsigned_32 (B (I + 1))
      + 256 * (Unsigned_32 (B (I + 2)) + 256 * Unsigned_32 (B (I + 3)))));

   function U32 (V : Integer_64) return Byte_Array is
      U : constant Unsigned_32 := Unsigned_32'Mod (V);
   begin
      return (EVC_Bytes.Byte (U and 16#FF#),
              EVC_Bytes.Byte (Shift_Right (U, 8) and 16#FF#),
              EVC_Bytes.Byte (Shift_Right (U, 16) and 16#FF#),
              EVC_Bytes.Byte (Shift_Right (U, 24) and 16#FF#));
   end U32;

   function U16 (V : Natural) return Byte_Array is
     (EVC_Bytes.Byte (V mod 256), EVC_Bytes.Byte (V / 256 mod 256));

   --  The calls of EVC_Core, all made through the Core_ procedures below:
   --  timed while Timing, recorded while S076_RECORD names a file. The
   --  record is the format of the tunnel's records
   --  (ports/bench/bench_tunnel.ads: kind u8, length u16 little endian,
   --  payload; a port 0 .. 7 for Handle_Input, 16#10# Initialise, 16#11#
   --  Configure, 16#12# Set_UTC u32, 16#13# Enter_Failure, 16#14# Tick
   --  u32), written here without that unit so that the runner does not
   --  build ports/bench, and four kinds of its own for the calls the
   --  tunnel does not carry: 16#16# Power_Up, 16#17# the outputs taken
   --  (u32: the Ticks since Reset; in both files), 16#18# the
   --  configuration's test data
   --  (EVC_Config.Set_Radio_For_Test and Set_Voltages_For_Test: sessions
   --  u8, engine u32, systems u8, network type u8, NID_MN u32, voltages
   --  u16) and 16#19# EVC_Config.Report_Taken. The outputs go to the file
   --  of the same name with ".out" added: at each taking its record
   --  16#17#, then the bytes of every EVC_Core.Take_Outputs of it.
   Record_Name : constant String :=
     (if Ada.Environment_Variables.Exists ("S076_RECORD")
      then Ada.Environment_Variables.Value ("S076_RECORD") else "");
   Rec_On          : Boolean := False;
   Rec_In, Rec_Out : Ada.Streams.Stream_IO.File_Type;

   K_Power_Up    : constant := 16#16#;
   K_Taken       : constant := 16#17#;
   K_Test_Data   : constant := 16#18#;
   K_Report      : constant := 16#19#;

   --  the Ticks since Reset, the Handle_Input calls' time since the last
   --  Tick and the step of the sequence being run (Time_Step)
   Ticks      : Natural := 0;
   Input_Time : Duration := 0.0;
   Step_Now   : Natural := 0;

   procedure Put_Raw (F : Ada.Streams.Stream_IO.File_Type; Data : Byte_Array)
   is
      S : Stream_Element_Array (1 .. Stream_Element_Offset (Data'Length));
   begin
      for I in S'Range loop
         S (I) := Stream_Element
           (Data (Data'First + Natural (I) - 1));
      end loop;
      Ada.Streams.Stream_IO.Write (F, S);
   end Put_Raw;

   procedure Put_Record
     (F : Ada.Streams.Stream_IO.File_Type; Kind : Natural; Data : Byte_Array)
   is
   begin
      Put_Raw (F, EVC_Bytes.Byte (Kind) & U16 (Data'Length));
      Put_Raw (F, Data);
   end Put_Record;

   --  Reset: the record begins anew, the Ticks count from 0
   procedure Rec_Start is
      use Ada.Streams.Stream_IO;
   begin
      Ticks := 0;
      Input_Time := 0.0;
      if Record_Name /= "" then
         if Rec_On then
            Close (Rec_In);
            Close (Rec_Out);
         end if;
         Create (Rec_In, Out_File, Record_Name);
         Create (Rec_Out, Out_File, Record_Name & ".out");
         Rec_On := True;
      end if;
   end Rec_Start;

   --  The times of the run: a histogram of the Tick's time by powers of
   --  two from 16 us (bin 0 below it, the last one open), the twenty
   --  worst cycles, and per sequence its worst cycle and its mean. The
   --  time is the thread's processor time (Ada.Execution_Time), which a
   --  busy machine's preemption does not lengthen, the wall clock's
   --  beside it for the worst cycles. S076_TIME_TRACE=<us> prints a line
   --  for every Tick of at least that many microseconds of processor
   --  time (with VERBOSE=1, among the steps of the trace).
   Bins : constant := 12;
   Hist : array (0 .. Bins - 1) of Natural := (others => 0);

   --  The thread's processor time, by clock_gettime: GNAT has no
   --  Ada.Execution_Time on macOS. CLOCK_THREAD_CPUTIME_ID is 16 on
   --  Darwin and 3 on Linux: the second is tried when the first fails
   type Timespec_T is record
      Sec  : Interfaces.C.long := 0;
      Nsec : Interfaces.C.long := 0;
   end record with Convention => C;
   function Clock_Gettime
     (Id : Interfaces.C.int; T : access Timespec_T) return Interfaces.C.int
     with Import, Convention => C, External_Name => "clock_gettime";
   function CPU_Now return Duration is
      use type Interfaces.C.int;
      T : aliased Timespec_T;
   begin
      if Clock_Gettime (16, T'Access) /= 0
        and then Clock_Gettime (3, T'Access) /= 0
      then
         return 0.0;
      end if;
      return Duration (T.Sec) + Duration (Long_Float (T.Nsec) / 1.0E9);
   end CPU_Now;

   Trace_Us : constant Natural :=
     (if Ada.Environment_Variables.Exists ("S076_TIME_TRACE")
      then Natural'Value (Ada.Environment_Variables.Value ("S076_TIME_TRACE"))
      else Natural'Last);
   type Cycle_Time_T is record
      Name   : String (1 .. 48) := (others => ' ');
      Name_N : Natural := 0;
      Step   : Natural := 0;
      Cycle  : Natural := 0;
      Tick   : Duration := 0.0;
      Wall   : Duration := 0.0;
      Inputs : Duration := 0.0;
   end record;
   Worst_N : Natural := 0;
   Worst   : array (1 .. 20) of Cycle_Time_T;
   type Seq_Time_T is record
      Worst        : Cycle_Time_T;
      Cycles       : Natural := 0;
      Total        : Duration := 0.0;
      Inputs_Worst : Duration := 0.0;
   end record;
   Max_Seqs : constant := 4_096;
   Seqs     : array (1 .. Max_Seqs) of Seq_Time_T;
   Seq_N    : Natural := 0;
   All_Cycles : Natural := 0;
   All_Total  : Duration := 0.0;
   All_Inputs : Duration := 0.0;

   procedure Note_Tick (D, Wall : Duration) is
      S   : Seq_Time_T renames Seqs (Natural'Max (Seq_N, 1));
      C   : Cycle_Time_T := S.Worst;
      Us  : Duration := 16.0E-6;
      Bin : Natural := 0;
   begin
      if Natural (D * 1_000_000.0) >= Trace_Us then
         Ada.Text_IO.Put_Line
           ("    [time] step" & Natural'Image (Step_Now) & ", cycle"
            & Natural'Image (Ticks) & ": Tick"
            & Natural'Image (Natural (D * 1_000_000.0)) & " us processor,"
            & Natural'Image (Natural (Wall * 1_000_000.0)) & " us wall");
      end if;
      C.Step := Step_Now;
      C.Cycle := Ticks;
      C.Tick := D;
      C.Wall := Wall;
      C.Inputs := Input_Time;
      S.Cycles := S.Cycles + 1;
      S.Total := S.Total + D;
      S.Inputs_Worst := Duration'Max (S.Inputs_Worst, Input_Time);
      if D > S.Worst.Tick then
         S.Worst := C;
      end if;
      All_Cycles := All_Cycles + 1;
      All_Total := All_Total + D;
      All_Inputs := All_Inputs + Input_Time;
      while Bin < Bins - 1 and then D >= Us loop
         Bin := Bin + 1;
         Us := Us * 2;
      end loop;
      Hist (Bin) := Hist (Bin) + 1;
      if Worst_N < Worst'Last or else D > Worst (Worst'Last).Tick then
         declare
            K : Positive := Natural'Min (Worst_N + 1, Worst'Last);
         begin
            Worst_N := K;
            while K > 1 and then Worst (K - 1).Tick < D loop
               Worst (K) := Worst (K - 1);
               K := K - 1;
            end loop;
            Worst (K) := C;
         end;
      end if;
      Input_Time := 0.0;
   end Note_Tick;

   procedure Time_Sequence (Name : String) is
      N : constant Natural := Natural'Min (Name'Length, 48);
   begin
      if Timing and then Seq_N < Max_Seqs then
         Seq_N := Seq_N + 1;
         Seqs (Seq_N).Worst.Name (1 .. N) :=
           Name (Name'First .. Name'First + N - 1);
         Seqs (Seq_N).Worst.Name_N := N;
      end if;
   end Time_Sequence;

   procedure Time_Step (Step : Natural) is
   begin
      Step_Now := Step;
   end Time_Step;

   procedure Write_Times is
      use Ada.Text_IO;
      F : File_Type;
      function Us (D : Duration) return String is
        (Natural'Image (Natural (D * 1_000_000.0)));
      function Line (C : Cycle_Time_T) return String is
        (Us (C.Tick) & Us (C.Wall) & Us (C.Inputs) & " "
         & C.Name (1 .. C.Name_N)
         & Natural'Image (C.Step) & Natural'Image (C.Cycle));
      Order : array (1 .. Seq_N) of Positive;
      Lim   : Duration := 16.0E-6;
   begin
      if not Timing then
         return;
      end if;
      for I in Order'Range loop
         Order (I) := I;
         --  insertion by the sequence's worst Tick, the worst first
         for K in reverse 2 .. I loop
            exit when Seqs (Order (K - 1)).Worst.Tick
                        >= Seqs (Order (K)).Worst.Tick;
            declare
               T : constant Positive := Order (K);
            begin
               Order (K) := Order (K - 1);
               Order (K - 1) := T;
            end;
         end loop;
      end loop;
      Create (F, Out_File, "obj/evc_s076_time.txt");
      Put_Line (F, "EVC_Core.Tick on the host, processor time of the thread:"
                & Natural'Image (All_Cycles)
                & " cycles of" & Natural'Image (Seq_N) & " sequences, mean"
                & Us (All_Total / Natural'Max (All_Cycles, 1))
                & " us; Handle_Input per cycle mean"
                & Us (All_Inputs / Natural'Max (All_Cycles, 1)) & " us");
      Put_Line (F, "histogram of the Tick's processor time (us): bin, cycles");
      for B in Hist'Range loop
         Put_Line (F, (if B = Bins - 1 then "  >=" else "  < ")
                   & Us (if B = Bins - 1 then Lim / 2 else Lim)
                   & Natural'Image (Hist (B)));
         Lim := Lim * 2;
      end loop;
      Put_Line (F, "worst cycles: Tick us (processor, wall), Handle_Input us,"
                & " sequence, step, cycle");
      for I in 1 .. Worst_N loop
         Put_Line (F, " " & Line (Worst (I)));
      end loop;
      Put_Line (F, "sequences by their worst cycle: Tick us (processor, wall),"
                & " Handle_Input us,"
                & " sequence, step, cycle; cycles, mean Tick us, worst"
                & " Handle_Input us");
      for I of Order loop
         Put_Line (F, " " & Line (Seqs (I).Worst)
                   & Natural'Image (Seqs (I).Cycles)
                   & Us (Seqs (I).Total / Natural'Max (Seqs (I).Cycles, 1))
                   & Us (Seqs (I).Inputs_Worst));
      end loop;
      Close (F);
   end Write_Times;

   procedure Core_Input (Port : Port_T; Data : Byte_Array) is
      T0 : Duration;
   begin
      if Rec_On then
         Put_Record (Rec_In, Port_T'Pos (Port), Data);
      end if;
      if Timing then
         T0 := CPU_Now;
         EVC_Core.Handle_Input (Port, Data);
         Input_Time := Input_Time + (CPU_Now - T0);
      else
         EVC_Core.Handle_Input (Port, Data);
      end if;
   end Core_Input;

   procedure Core_Tick (Dt : Natural) is
      T0 : Duration;
      W0 : Ada.Real_Time.Time;
   begin
      if Rec_On then
         Put_Record (Rec_In, 16#14#, U32 (Integer_64 (Dt)));
      end if;
      Ticks := Ticks + 1;
      if Timing then
         W0 := Ada.Real_Time.Clock;
         T0 := CPU_Now;
         EVC_Core.Tick (Dt);
         Note_Tick
           (CPU_Now - T0,
            Ada.Real_Time.To_Duration (Ada.Real_Time.Clock - W0));
      else
         EVC_Core.Tick (Dt);
      end if;
   end Core_Tick;

   procedure Core_Configure (Image : Byte_Array) is
   begin
      if Rec_On then
         Put_Record (Rec_In, 16#11#, Image);
      end if;
      EVC_Core.Configure (Image);
   end Core_Configure;

   procedure Core_Initialise is
   begin
      if Rec_On then
         Put_Record (Rec_In, 16#10#, (1 .. 0 => 0));
      end if;
      EVC_Core.Initialise;
   end Core_Initialise;

   procedure Core_Power_Up is
   begin
      if Rec_On then
         Put_Record (Rec_In, K_Power_Up, (1 .. 0 => 0));
      end if;
      EVC_Core.Power_Up;
   end Core_Power_Up;

   procedure Core_Set_UTC (Seconds : Unsigned_32) is
   begin
      if Rec_On then
         Put_Record (Rec_In, 16#12#, U32 (Integer_64 (Seconds)));
      end if;
      EVC_Core.Set_UTC (Seconds);
   end Core_Set_UTC;

   procedure Core_Enter_Failure is
   begin
      if Rec_On then
         Put_Record (Rec_In, 16#13#, (1 .. 0 => 0));
      end if;
      EVC_Core.Enter_Failure;
   end Core_Enter_Failure;

   procedure Core_Test_Data (R : EVC_Config.Radio_Config_T; V : Natural) is
   begin
      if Rec_On then
         Put_Record (Rec_In, K_Test_Data,
                     Byte_Array'(1 => EVC_Bytes.Byte (R.Sessions))
                     & U32 (Integer_64 (R.Engine_Id))
                     & EVC_Bytes.Byte (EVC_Config.Radio_Systems_T'Pos
                                         (R.Systems))
                     & EVC_Bytes.Byte (EVC_Config.Network_Type_T'Pos
                                         (R.Default_Type))
                     & U32 (Integer_64 (R.Default_MN)) & U16 (V));
      end if;
      EVC_Config.Set_Radio_For_Test (R);
      EVC_Config.Set_Voltages_For_Test (V);
   end Core_Test_Data;

   procedure Core_Report_Taken is
   begin
      if Rec_On then
         Put_Record (Rec_In, K_Report, (1 .. 0 => 0));
      end if;
      EVC_Config.Report_Taken;
   end Core_Report_Taken;

   ---------------------------------------------------------------------
   --  Outputs of the on-board
   ---------------------------------------------------------------------

   Radio_Status_Model : constant Boolean :=
     Ada.Environment_Variables.Exists ("S076_RADIO_STATUS");

   procedure To_DMI (Frame : Byte_Array) is
      --  type u8, length u32, payload
      Len : constant Natural := Frame'Length - 5;
      P   : Stream_Element_Array (1 .. Stream_Element_Offset (Len));
   begin
      for I in 1 .. Len loop
         P (Stream_Element_Offset (I)) :=
           Stream_Element (Frame (Frame'First + 4 + I));
      end loop;
      --  A verification aid, off by default (S076_RADIO_STATUS=1): the
      --  on-board does not report the radio equipment in the MSG_ONBOARD
      --  radio byte yet (network type GSM-R, installed GSM-R only,
      --  registered: bits 0 .. 5); with it the runner shows what the
      --  sequences do once it does. It hides that gap, so it never
      --  belongs in the baseline.
      if Radio_Status_Model and then Frame (Frame'First) = 16#0A#
        and then Len >= 9
      then
         P (9) := P (9) or 43;
      end if;
      DMI_Core.Handle_Message (DMI_Protocol.Msg_Type_T (Frame (Frame'First)),
                               P);
   end To_DMI;

   procedure Observe_DMI (Frame : Byte_Array) is
      T : constant Natural := Natural (Frame (Frame'First));
      P : constant Byte_Array := Frame (Frame'First + 5 .. Frame'Last);
      B : constant Natural := P'First;
   begin
      case T is
         when 16#02# =>   -- MSG_MODE_LEVEL
            if P'Length >= 9 then
               Now.Mode := Natural (P (B));
               Now.Level := Natural (P (B + 1));
               Now.Mode_Ack := Natural (P (B + 2));
               Now.Level_Ann := Natural (P (B + 3));
               Now.Level_Ann_Ack := P (B + 4) /= 0;
               Now.Override := P (B + 5) /= 0;
               Now.TAF := P (B + 6) /= 0;
               --  a value of the LSSMA shown that changed: the JRU record
               --  44 (none when the display stops, 4080300_17 step 178)
               if Get16 (P, B + 7) /= Now.LSSMA
                 and then Get16 (P, B + 7) /= 16#FFFF#
               then
                  Win.LSSMA_Changed := True;
               end if;
               Now.LSSMA := Get16 (P, B + 7);
            end if;
         when 16#0A# =>   -- MSG_ONBOARD
            if P'Length >= 11 then
               Now.Onboard := P (B .. B + 10);
               Now.Has_Onboard := True;
            end if;
         when 16#07# =>   -- MSG_STATUS
            if P'Length >= 23 then
               Now.Brake := Natural (P (B));
               Now.Radio := Natural (P (B + 1));
               Now.Adhesion := P (B + 2) /= 0;
               Now.BMM := P (B + 3) /= 0;
               Now.Reversing := P (B + 4) /= 0;
               Now.SM_Dir := Natural (P (B + 5));
               Now.Tunnel := Natural (P (B + 11));
               Now.Geo_Known := Get32 (P, B + 16) /= 16#FFFF_FFFF#;
            end if;
         when 16#01# =>   -- MSG_SPEED_STATE
            if P'Length >= 21 then
               Now.Has_Speed := True;
               Now.V_Cur := Get16 (P, B);
               Now.V_Perm := Get16 (P, B + 2);
               Now.V_Target := Get16 (P, B + 4);
               Now.V_Release := Get16 (P, B + 6);
               Now.V_SBI := Get16 (P, B + 8);
               Now.V_Wsl := Get16 (P, B + 10);
               Now.D_Target := Natural (Get32 (P, B + 12) and 16#7FFF_FFFF#);
               Now.Monitoring := Natural (P (B + 16));
               Now.Flags := Natural (P (B + 18));
               Now.Sup_Status := Natural (P (B + 19));
            end if;
         when 16#06# =>   -- MSG_PLANNING
            if P'Length >= 9 then
               declare
                  G : constant Natural := Natural (P (B + 8));
                  S_At : constant Natural := B + 9 + 3 * G;
               begin
                  Now.Has_Planning := True;
                  Now.Plan_MA := Get16 (P, B);
                  Now.Ceiling := Get16 (P, B + 6);
                  Now.Indication := Get16 (P, B + 2) /= 16#FFFF#;
                  Now.Gradients := G;
                  if S_At <= P'Last then
                     Now.Speeds := Natural (P (S_At));
                     declare
                        O_At : constant Natural := S_At + 1 + 4 * Now.Speeds;
                     begin
                        Now.Orders :=
                          (if O_At <= P'Last then Natural (P (O_At)) else 0);
                     end;
                  end if;
               end;
            end if;
         when 16#05# =>   -- MSG_TRACK_COND
            if P'Length >= 1 then
               Now.TC := (others => False);
               for I in 1 .. Natural (P (B)) loop
                  exit when B + 2 * I > P'Last;
                  if Natural (P (B + 2 * I)) <= 63 then
                     Now.TC (Natural (P (B + 2 * I))) := True;
                  end if;
               end loop;
            end if;
         when 16#03# =>   -- MSG_TEXT
            if P'Length >= 6 and then Texts_N < Max_Events then
               Texts_N := Texts_N + 1;
               Texts (Texts_N) :=
                 (Remove => False, Id => Get16 (P, B),
                  Class  => Natural (P (B + 2)) / 4 mod 4,
                  Ack    => P (B + 2) mod 2 = 1);
               Ever_Shown (Texts (Texts_N).Class) := True;
               if Shown_N < Shown'Last
                 and then (for all K in 1 .. Shown_N =>
                             Shown (K).Id /= Texts (Texts_N).Id)
               then
                  Shown_N := Shown_N + 1;
                  Shown (Shown_N) := (Texts (Texts_N).Id,
                                      Texts (Texts_N).Class);
               end if;
            end if;
         when 16#04# =>   -- MSG_TEXT_REMOVE
            if P'Length >= 2 and then Texts_N < Max_Events then
               Texts_N := Texts_N + 1;
               Texts (Texts_N) :=
                 (Remove => True, Id => Get16 (P, B), Class => 0,
                  Ack => False);
               for K in reverse 1 .. Shown_N loop
                  if Shown (K).Id = Texts (Texts_N).Id then
                     Shown (K .. Shown_N - 1) := Shown (K + 1 .. Shown_N);
                     Shown_N := Shown_N - 1;
                  end if;
               end loop;
            end if;
         when 16#0C# =>   -- MSG_SYSTEM_STATUS
            if P'Length >= 2 and then SSs_N < Max_Events then
               SSs_N := SSs_N + 1;
               SSs (SSs_N) := (Natural (P (B)), Natural (P (B + 1)));
            end if;
         when 16#0E# =>   -- MSG_SYSTEM_VERSION
            if P'Length >= 2 then
               Now.SV_X := Natural (P (B));
               Now.SV_Y := Natural (P (B + 1));
            end if;
         when others =>
            null;
      end case;
   end Observe_DMI;

   procedure Observe_TIU (P : Byte_Array) is
   begin
      if Is_TIU_TC_Output (P) then
         Now.TIU_TC := (others => False);
         declare
            Count : constant Natural := Natural (P (P'First + 2));
         begin
            for I in 0 .. Count - 1 loop
               declare
                  K : constant Natural := P'First + TIU_TC_Header_Length
                                          + I * TIU_TC_Entry_Length;
               begin
                  exit when K > P'Last;
                  if Natural (P (K)) <= 63 then
                     Now.TIU_TC (Natural (P (K))) := True;
                  end if;
               end;
            end loop;
         end;
      elsif P'Length >= 3 then
         Now.EBC := (P (P'First) and TIU_EBC) /= 0;
         Now.SBC := (P (P'First) and TIU_SBC) /= 0;
         Now.TCO := (P (P'First) and TIU_TCO) /= 0;
         Now.Reasons := Get16 (P, P'First + 1);
      end if;
   end Observe_TIU;

   --  the u24 of bytes 2 to 4 of a JRU event, least significant first
   --  (EVC_Position.Put_Identity_Event, EVC_JRU_Messages.View)
   function Identity (P : Byte_Array) return Natural is
     (Natural (P (P'First + 3)) * 65536 + Natural (P (P'First + 2)) * 256
      + Natural (P (P'First + 1)));

   --  A JRU output, a message of SUBSET-027, as the event of EVC_Ports it
   --  records (EVC_JRU_Messages.View): the event and its three bytes
   procedure Observe_Event (P : Byte_Array);

   --  A message 45 (SUBSET-027 4.2.4.45) into Start_Gone, each condition
   --  it lists by its M_TRACKCOND_TI (the length of an item by it)
   procedure Read_Track_Conds (P : Byte_Array)
     with Pre => P'Length <= 2**16;
   procedure Read_Track_Conds (P : Byte_Array) is
      use EVC_JRU_Messages;
      At_Bit : Natural := Body_Bit (P) + 2;
      N      : constant Natural := Natural (Get_Bits (P, At_Bit, 5));
      TI     : Natural;
   begin
      At_Bit := At_Bit + 5;
      Start_Gone := (others => False);
      for K in 1 .. N loop
         TI := Natural (Get_Bits (P, At_Bit, 4));
         At_Bit := At_Bit + 4;
         case TI is
            when 0 | 1 => At_Bit := At_Bit + 16;
            when 2 .. 6 => At_Bit := At_Bit + 15;
            when 7 =>
               At_Bit := At_Bit + 4
                 + (if Get_Bits (P, At_Bit, 4) /= 0 then 10 else 0);
            when 8 => At_Bit := At_Bit + 10;
            when 9 => At_Bit := At_Bit + 16 + 4 + 2;
            when others => return;
         end case;
         Start_Gone (TI) := Get_Bits (P, At_Bit, 16) = 32_768;
         At_Bit := At_Bit + 16;
      end loop;
   end Read_Track_Conds;

   procedure Observe_JRU (P : Byte_Array) is
      V : EVC_JRU_Messages.View_T;
   begin
      if P'Length > 2**16 or else not EVC_JRU_Messages.Is_Message (P) then
         return;
      end if;
      if Messages_N < Max_Messages and then P'Length <= JRU_Max_Length then
         Messages_N := Messages_N + 1;
         Messages (Messages_N).Length := P'Length;
         Messages (Messages_N).Data (1 .. P'Length) := P;
      end if;
      V := EVC_JRU_Messages.View (P);
      if P (P'First) = EVC_JRU_Messages.NID_Track_Conds then
         Read_Track_Conds (P);
      end if;
      if V.Event /= 0 then
         Observe_Event ((V.Event, V.B2, V.B3, V.B4));
         if JRU_N >= 1 then
            JRU_List (JRU_N).NID := Natural (P (P'First));
         end if;
      elsif P (P'First) = EVC_JRU_Messages.NID_Loop_Message then
         --  the record 7 (SUBSET-027 4.2.4.7), which View leaves out: the
         --  bench's event Loop_Record_Event with the loop's identity from
         --  the message's header (SUBSET-026 8.4.3.1: NID_C at bit 9,
         --  NID_LOOP at bit 19), the u24 of the record 6's event 2
         declare
            At_Bit : constant Natural := EVC_JRU_Messages.Body_Bit (P);
            Id : constant Natural :=
              Natural (EVC_JRU_Messages.Get_Bits (P, At_Bit + 9, 10))
              * 2**14
              + Natural (EVC_JRU_Messages.Get_Bits (P, At_Bit + 19, 14));
         begin
            Observe_Event ((Byte (Loop_Record_Event), Byte (Id mod 256),
                            Byte (Id / 256 mod 256),
                            Byte (Id / 65536 mod 256)));
            if JRU_N >= 1 then
               JRU_List (JRU_N).NID := Natural (P (P'First));
            end if;
         end;
      end if;
   end Observe_JRU;

   procedure Observe_Event (P : Byte_Array) is
   begin
      if JRU_N < Max_JRU then
         JRU_N := JRU_N + 1;
         JRU_List (JRU_N) := (Natural (P (P'First)), Natural (P (P'First + 1)),
                              Natural (P (P'First + 2)),
                              Natural (P (P'First + 3)), Last_Commands,
                              0,
                              P (P'First) = 45
                              and then Start_Gone (Natural (P (P'First + 1))
                                                   mod 16));
      end if;
      if P (P'First) = 1 then
         if Natural (P (P'First + 1)) = EVC_Modes.Mode_T'Pos (EVC_Modes.M_TR)
           and then Last_Mode /= Natural (P (P'First + 1))
         then
            Trip_At := Time_Ms;
         end if;
         Last_Mode := Natural (P (P'First + 1));
         Last_Level_Status := Natural (P (P'First + 2));
         Last_Level := Natural (P (P'First + 3));
      elsif P (P'First) = 40 and then P (P'First + 1) = 1 then
         --  EVC_Levels: level switched
         Last_Level_Status := 2;
         Last_Level := Natural (P (P'First + 2));
      elsif P (P'First) = 20 then
         Last_Commands := Natural (P (P'First + 1));
      elsif P (P'First) = 21 then
         Last_Mon := Natural (P (P'First + 1));
         Last_Sup := Natural (P (P'First + 2));
      elsif P (P'First) = 10 then
         --  a new LRBG
         LRBG_Known := True;
         LRBG_Id := Identity (P);
      elsif P (P'First) = 2 then
         Last_BG_Id := Identity (P);
      elsif P (P'First) = 8 and then P (P'First + 1) = 0 then
         --  the train position unknown
         LRBG_Known := False;
      elsif P (P'First) = 45 then
         TC_Phase (Natural (P (P'First + 1))) := Natural (P (P'First + 2));
      end if;
   end Observe_Event;

   --  An RTM output (EVC_Ports: RTM_Tag_Message, session, message;
   --  RTM_Tag_Request, session, request, its bytes)
   procedure Observe_RTM (P : Byte_Array) is
      R : Radio_Out_T;
   begin
      if P'Length < 3 or else Radio_N = Max_Radio
        or else P (P'First + 1) not in 1 .. RTM_Max_Sessions
      then
         return;
      end if;
      R.Session := Natural (P (P'First + 1));
      R.Is_Request := P (P'First) = RTM_Tag_Request;
      if P (P'First) = RTM_Tag_Message then
         R.Code := Natural (P (P'First + 2));
         R.Length := Natural'Min (P'Length - 2, Max_Radio_Bytes);
         R.Data (1 .. R.Length) := P (P'First + 2 .. P'First + 1 + R.Length);
         if EVC_Radio.Info (EVC_Radio.Session_T (R.Session)).Version_Known
           and then EVC_Radio.Info (EVC_Radio.Session_T (R.Session)).Version
                      in 16 | 17 | 32 .. 35
         then
            R.Version := Natural
              (EVC_Radio.Info (EVC_Radio.Session_T (R.Session)).Version);
         end if;
         if P'Length >= 2 + 8 then
            --  T_TRAIN: bits 18 .. 49 of the message (8.4.4.7.1)
            declare
               M : constant Natural := P'First + 2;
               T : Unsigned_64 := 0;
            begin
               for K in 0 .. 5 loop
                  T := T * 256 + Unsigned_64 (P (M + 2 + K));
               end loop;
               --  the 48 bits from bit 16 on: T_TRAIN is bits 2 .. 33
               T := Shift_Right (T, 14) and 16#FFFF_FFFF#;
               Last_T (R.Session) := Integer_64 (T);
               Last_Ms (R.Session) := Clock;
               T_By_Nid (R.Session, R.Code) := Integer_64 (T);
            end;
         end if;
      elsif R.Is_Request then
         R.Code := Natural (P (P'First + 2));
         R.Length := Natural'Min (P'Length - 3, Max_Radio_Bytes);
         R.Data (1 .. R.Length) := P (P'First + 3 .. P'First + 2 + R.Length);
         Last_Req (R.Session) := R.Code;
         if R.Code = RTM_Request_T'Pos (Request_Set_Up) + 1 then
            Set_Up_Pending (R.Session) := True;
            Set_Up_At (R.Session) := Clock;
         elsif R.Code = RTM_Request_T'Pos (Request_Release) + 1 then
            Set_Up_Pending (R.Session) := False;
         end if;
         if R.Code = RTM_Request_T'Pos (Request_Registration) + 1 then
            Registering (R.Session) := True;
            GSMR_Order_At := Clock;
         end if;
      else
         return;
      end if;
      Radio_N := Radio_N + 1;
      Radio_List (Radio_N) := R;
      Radio_List (Radio_N).At_Ms := Clock;
   end Observe_RTM;

   Out_Buf : Byte_Array (1 .. EVC_Outbox.Capacity + 16);

   procedure Take_Outputs is
      Last : Natural;
      Pos  : Natural;
   begin
      if Rec_On then
         Put_Record (Rec_In, K_Taken, U32 (Integer_64 (Ticks)));
         Put_Record (Rec_Out, K_Taken, U32 (Integer_64 (Ticks)));
      end if;
      loop
         EVC_Core.Take_Outputs (Out_Buf, Last);
         exit when Last < Out_Buf'First;
         if Rec_On then
            Put_Raw (Rec_Out, Out_Buf (Out_Buf'First .. Last));
         end if;
         Pos := 0;
         while Pos + 3 <= Last loop
            declare
               Port_Pos : constant Natural := Natural (Out_Buf (Pos + 1));
               Len      : constant Natural := Get16 (Out_Buf, Pos + 2);
               First    : constant Natural := Pos + 4;
               L        : constant Natural := Pos + 3 + Len;
            begin
               exit when L > Last or else Port_Pos > Port_T'Pos (Port_T'Last);
               declare
                  P : constant Byte_Array := Out_Buf (First .. L);
               begin
                  case Port_T'Val (Port_Pos) is
                     when DMI =>
                        if P'Length >= 5 then
                           Observe_DMI (P);
                           To_DMI (P);
                        end if;
                     when TIU =>
                        Observe_TIU (P);
                     when JRU =>
                        Observe_JRU (P);
                     when RTM =>
                        Observe_RTM (P);
                     when LTM =>
                        --  the key told to the loop reader (3.4.5.1.3)
                        if P'Length = EVC_Ports.LTM_Key_Length then
                           Loop_Key := Natural (P (P'First));
                        end if;
                     when others =>
                        null;
                  end case;
               end;
               Pos := L;
            end;
         end loop;
      end loop;
   end Take_Outputs;

   ---------------------------------------------------------------------
   --  The DMI's outputs
   ---------------------------------------------------------------------

   DMI_Buf : Stream_Element_Array (1 .. DMI_Core.Outbox_Size);

   procedure Take_DMI is
      Last : Stream_Element_Offset;
      Pos  : Stream_Element_Offset := 0;
   begin
      DMI_Core.Take_Outbox (DMI_Buf, Last, With_Sounds => True);
      while Pos + 5 <= Last loop
         declare
            T   : constant Natural := Natural (DMI_Buf (Pos + 1));
            Len : constant Stream_Element_Offset :=
              Stream_Element_Offset (DMI_Buf (Pos + 2))
              + 256 * Stream_Element_Offset (DMI_Buf (Pos + 3));
            L   : constant Stream_Element_Offset := Pos + 5 + Len;
         begin
            exit when L > Last;
            --  the driver's actions and data, the sounds started
            --  (MSG_SOUND, the record 22)
            if (T = 16#40# or else T = 16#41# or else T = 16#61#)
              and then Pending_Count < Max_Pending
              and then Natural (L - Pos) <= Pending (1).Data'Length
            then
               Pending_Count := Pending_Count + 1;
               for I in Pos + 1 .. L loop
                  Pending (Pending_Count).Data (Natural (I - Pos)) :=
                    EVC_Bytes.Byte (DMI_Buf (I));
               end loop;
               Pending (Pending_Count).Length := Natural (L - Pos);
               Sent_N := Sent_N + 1;
            end if;
            Pos := L;
         end;
      end loop;
   end Take_DMI;

   ---------------------------------------------------------------------
   --  The window
   ---------------------------------------------------------------------

   --  The speed dial on the DMI's screen this cycle: a mode the DMI shows
   --  with the dial (DMI 8.2.1.5.7, Table 10; in OS, SR and SH the dial,
   --  its hooks by the toggle) and no open window over area B
   function Dial_On_Screen return Boolean is
      package SDI renames Supplementary_Driving_Info;
      A : constant Display.Area_T := Display.Get_Area (Display.B);
      W : Display.Area_T;
   begin
      if SDI.Mode not in SDI.M_FS | SDI.M_AD | SDI.M_SM | SDI.M_LS
        | SDI.M_RV | SDI.M_UN | SDI.M_OS | SDI.M_SR | SDI.M_SH
      then
         return False;
      elsif not DMI_Windows.Is_Open then
         return True;
      end if;
      W := DMI_Windows.Window_Area;
      return W.Position.X >= A.Position.X + A.Width
        or else W.Position.X + W.Width <= A.Position.X
        or else W.Position.Y >= A.Position.Y + A.Height
        or else W.Position.Y + W.Height <= A.Position.Y;
   end Dial_On_Screen;

   procedure Fold is
   begin
      Cycles := Cycles + 1;
      Win.Dial := Win.Dial or else Dial_On_Screen;
      if Now.Mode <= 63 then
         Win.Mode (Now.Mode) := True;
      end if;
      if Now.Mode_Ack <= 63 then
         Win.Mode_Ack (Now.Mode_Ack) := True;
      end if;
      if Now.Level <= 63 then
         Win.Level (Now.Level) := True;
      end if;
      if Now.Level_Ann <= 63 then
         if Now.Level_Ann_Ack then
            Win.Level_Ann_Ack (Now.Level_Ann) := True;
         else
            Win.Level_Ann (Now.Level_Ann) := True;
         end if;
      end if;
      Win.Override := Win.Override or else Now.Override;
      Win.Brake_Shown := Win.Brake_Shown or else Now.Brake /= 0;
      Win.Brake_Ack := Win.Brake_Ack or else Now.Brake = 2;
      Win.EBC := Win.EBC or else Now.EBC;
      Win.SBC := Win.SBC or else Now.SBC;
      Win.TCO := Win.TCO or else Now.TCO;
      Win.Not_EBC := Win.Not_EBC or else not Now.EBC;
      Win.Not_SBC := Win.Not_SBC or else not Now.SBC;
      Win.Not_TCO := Win.Not_TCO or else not Now.TCO;
      Win.Speed_Shown := Win.Speed_Shown or else Now.Has_Speed;
      Win.Planning_Shown := Win.Planning_Shown or else Now.Has_Planning;
      Win.Indication := Win.Indication or else Now.Indication;
      Win.Gradients := Win.Gradients or else Now.Gradients > 0;
      Win.Geo := Win.Geo or else Now.Geo_Known;
      Win.Reversing := Win.Reversing or else Now.Reversing;
      Win.Adhesion := Win.Adhesion or else Now.Adhesion;
      Win.Radio_Up := Win.Radio_Up or else Now.Radio = 1;
      Win.Radio_Lost := Win.Radio_Lost or else Now.Radio = 2;
      Win.TAF := Win.TAF or else Now.TAF;
      for I in Now.TC'Range loop
         Win.TC (I) := Win.TC (I) or else Now.TC (I);
         Win.TIU_TC (I) := Win.TIU_TC (I) or else Now.TIU_TC (I);
      end loop;
   end Fold;

   Win_Ms : Unsigned_64 := 0;

   function Window_Ms return Unsigned_64 is (Win_Ms);
   function Now_Ms return Unsigned_64 is (Clock);

   procedure New_Window (Keep_Radio : Boolean := False) is
      Old_JRU : constant Natural := JRU_N;
      Old_Msg : constant Natural := Messages_N;
      Old_Radio : constant Natural := Radio_N;
   begin
      Win_Ms := Clock;
      Win := (others => <>);
      Cycles := 0;
      JRU_N := 0;
      Messages_N := 0;
      Texts_N := 0;
      SSs_N := 0;
      Sent_N := 0;
      if not Keep_Radio or else Radio_N > Max_Radio / 2 then
         Radio_N := 0;
      end if;
      --  a held RTM input given and its step not reached yet: the
      --  records, JRU messages and radio messages since it stay listed
      --  for the answer's step
      if Hold_Keep then
         for K in Hold_JRU .. Old_JRU loop
            JRU_N := JRU_N + 1;
            JRU_List (JRU_N) := JRU_List (K);
         end loop;
         for K in Hold_Msg .. Old_Msg loop
            Messages_N := Messages_N + 1;
            Messages (Messages_N) := Messages (K);
         end loop;
         if Radio_N = 0 then
            for K in Hold_Radio .. Old_Radio loop
               Radio_N := Radio_N + 1;
               Radio_List (Radio_N) := Radio_List (K);
            end loop;
         end if;
         Hold_JRU := 1;
         Hold_Msg := 1;
         Hold_Radio := 1;
      end if;
   end New_Window;

   function Window_Cycles return Natural is (Cycles);

   ---------------------------------------------------------------------
   --  Power and time
   ---------------------------------------------------------------------

   procedure Reset is
   begin
      Rec_Start;
      Is_Powered := False;
      Was_Powered := False;
      Cold_Due := False;
      Cold_Info := Cold_Not_Available;
      Off_X_Cm := 0;
      Clock := 0;
      Cancel_RTM_Hold;
      Hold_Given := False;
      X_Cm := 0;
      V_Cms := 0;
      Demand_Cms := 0;
      Lambda := 0;
      Is_Braked := False;
      Spent := False;
      Service_On := True;
      Floor_Cms := 0;
      Latched := False;
      Dir := 1;
      Odo_Over := 0;
      Odo_Under := 0;
      Odo_Rem := 0;
      Acc := Accuracy_Per_Mille;
      Speed_Acc := False;
      for B of Balises loop
         B.Used := False;
      end loop;
      Pending_Count := 0;
      Traction_Told := False;
      Now := (others => <>);
      Last_Mode := No_Value;
      Last_Level_Status := No_Value;
      Last_Level := No_Value;
      Last_Commands := 0;
      Last_Mon := 0;
      Last_Sup := 0;
      LRBG_Known := False;
      LRBG_Id := No_Value;
      Last_BG_Id := No_Value;
      TC_Phase := (others => -1);
      Start_Gone := (others => False);
      Loop_Key := EVC_Ports.LTM_No_Key;
      Change_Head := 0;
      Changes_Kept := 0;
      Prev_Status := EVC_SDM.NoS;
      Prev_SB := False;
      Prev_EB := False;
      Prev_TCO := False;
      Prev_Seen := False;
      Clear_Radio;
      New_Window;
   end Reset;

   --  The quantities of a change in this cycle (Change_T)
   function Current return Change_T is
      use type EVC_SDM.Monitoring_T;
      use type EVC_Distances.Cm_T;
      R : constant EVC_SDM.Result_T := EVC_Core.Supervision;
   begin
      return
        (Kind     => To_Indication,
         Time_Ms  => Natural (Clock mod 2**31),
         Track_Cm => X_Cm,
         V_Est    => Natural (R.V_Est),
         Shown    => R.Monitoring /= EVC_SDM.CSM or else R.CSM_Target,
         V_Target => Natural (R.V_Target),
         EOA_Kind => R.Shown_At.Target_EOA /= R.Shown_At.Target_X,
         D_Loc    => Integer_64 (R.Shown_At.Target_X - R.Shown_At.X_Est),
         D_EOA    => Integer_64 (R.Shown_At.Target_EOA - R.Shown_At.X_Est),
         Over     => Doubt_Over,
         Before_Track_Cm => X_Cm,
         Before_V_Est    => Natural (R.V_Est),
         Before_Over     => Doubt_Over);
   end Current;

   --  The changes of this cycle's supervision into the ring (B172)
   procedure Note_Changes is
      use type EVC_SDM.Status_T;
      R : constant EVC_SDM.Result_T := EVC_Core.Supervision;

      procedure Add (K : Change_Kind_T) is
         C : Change_T := Current;
      begin
         C.Kind := K;
         if Prev_Seen then
            C.Before_Track_Cm := Prev_Track;
            C.Before_V_Est := Prev_V_Est;
            C.Before_Over := Prev_Over;
         end if;
         Change_Head := Change_Head mod Max_Changes + 1;
         Changes_Kept := Natural'Min (Changes_Kept + 1, Max_Changes);
         Changes (Change_Head) := C;
      end Add;
   begin
      if R.Status /= Prev_Status and then R.Status /= EVC_SDM.NoS then
         Add (Change_Kind_T'Val (EVC_SDM.Status_T'Pos (R.Status) - 1));
      end if;
      if R.SB and then not Prev_SB then
         Add (SB_On);
      end if;
      if R.EB and then not Prev_EB then
         Add (EB_On);
      end if;
      if R.TCO and then not Prev_TCO then
         Add (TCO_On);
      end if;
      Prev_Status := R.Status;
      Prev_SB := R.SB;
      Prev_EB := R.EB;
      Prev_TCO := R.TCO;
      Prev_Seen := True;
      Prev_Track := X_Cm;
      Prev_V_Est := Natural (R.V_Est);
      Prev_Over := Doubt_Over;
   end Note_Changes;

   function Change_Count return Natural is (Changes_Kept);
   function Change (I : Positive) return Change_T is
     (Changes ((Change_Head - I + Max_Changes) mod Max_Changes + 1));

   procedure Set_Radio_Systems (Systems : EVC_Config.Radio_Systems_T) is
   begin
      Radio_Systems := Systems;
   end Set_Radio_Systems;

   procedure Set_Default_MN (MN : EVC_Config.Network_Id_T) is
   begin
      Default_MN := MN;
   end Set_Default_MN;

   procedure Set_Network_Type (Net_Type : EVC_Config.Network_Type_T) is
   begin
      Network_Type := Net_Type;
   end Set_Network_Type;

   procedure Set_Voltages (Voltages : Natural) is
   begin
      S076_Bench.Voltages := Natural'Min (Voltages, 2**16 - 1);
   end Set_Voltages;

   procedure Set_Gamma (Sheet        : S076_Sequences.Gamma_Sheet_T;
                        T41_In_Sheet : Boolean := False) is
   begin
      Gamma_Sheet := Sheet;
      Gamma_T41 := T41_In_Sheet;
   end Set_Gamma;

   function Gamma_Installed return Boolean is
     (EVC_Supervision_Input."=" (EVC_Config.Current.Train.Model,
                                 EVC_Supervision_Input.Gamma));

   function Gamma_Gap return String is (Gap (1 .. Gap_Length));

   type Kept_T is array (1 .. 7) of Boolean;

   --  The gamma train of the sheet S; Gap names the first number
   --  missing. The two combinations of the sheet are the models by
   --  combination of the special brakes in use (3.13.2.2.3.1.7,
   --  3.13.2.2.3.2.8): combination 2 (the workbook's brake inhibition
   --  area, Track!Brake_inhibition) for the set of its brakes, for the
   --  service brake without the magnetic shoe brake (which counts for
   --  the emergency brake only, EVC_Config.Default), and with or without
   --  the Ep brake for the times; combination 1 for every other set.
   --  The nominal rotating mass is the workbook's Train (main)!D19 when
   --  its option RotatingMassEnter is taken (3.13.4.3.2 b), both ways),
   --  else unknown (A.3.1's bounds, a)): the sequences' train data entry
   --  names no value, the workbook's train is the train. Kn+ and Kn-
   --  (3.13.2.2.9.2) are the workbook's sheet Gradient correction
   --  factors, for the same reason; none (the kernel's default) when
   --  the sequence's file has not that sheet. Decisions on what the
   --  sheet has no cells for: no normal service
   --  sets (A_SB01, A_SB12); Kdry_rst and Kwet_rst of combination 1 (the
   --  image has one set), the sheet's Kdry_rst, for its own confidence
   --  level, for every M_NVEBCL. Less_T41: combination 1's
   --  T_brake_emergency taken 1 s (T41) less (Set_Gamma)
   procedure Build_Gamma (S        : S076_Sequences.Gamma_Sheet_T;
                          Less_T41 : Boolean;
                          G        : out EVC_Config.Gamma_T)
   is
      package SQ renames S076_Sequences;
      package SIn renames EVC_Supervision_Input;
      subtype Comb_T is Positive range 1 .. 2;
      Kept, Unused : Kept_T := (others => False);

      procedure Missing (What : String; Row : Natural) is
         M : constant String := What & " row" & Natural'Image (Row);
      begin
         if Gap_Length = 0 then
            Gap_Length := Natural'Min (M'Length, Gap'Length);
            Gap (1 .. Gap_Length) := M (M'First .. M'First + Gap_Length - 1);
         end if;
      end Missing;

      function Cell (Comb : Comb_T; Col : SQ.Gamma_Column_T; Row : Positive;
                     What : String) return Long_Float
      is
         V : constant Long_Float := S.Cells (Comb, Col, Row);
      begin
         if V = SQ.No_Value or else V < 0.0 then
            Missing (What, Row);
            return 0.0;
         end if;
         return V;
      end Cell;

      function Milli (V : Long_Float; Max : Natural) return Natural is
        (Natural'Min (Max, Natural (V * 1000.0)));

      --  the step function at the rows from First: a step whose upper
      --  speed does not rise is an empty interval and is dropped (the
      --  normal service curves repeat 280 km/h from V2 to V6)
      function Curve (Comb : Comb_T; First : Positive; What : String;
                      K : in out Kept_T) return SIn.Decel_Curve_T
      is
         C    : SIn.Decel_Curve_T := SIn.No_Decel_Curve;
         Last : Long_Float := 0.0;
      begin
         for J in 1 .. 7 loop
            declare
               V : constant Long_Float :=
                 Cell (Comb, SQ.Speed_Column, First + 2 * J - 1, What);
               A : constant Long_Float :=
                 Cell (Comb, SQ.Value_Column, First + 2 * (J - 1), What);
            begin
               if V > Last then
                  C.Count := C.Count + 1;
                  C.Steps (C.Count) :=
                    (Speed => Natural'Min
                       (SIn.Speed_Cms_T'Last,
                        Natural (V * 100_000.0 / 3_600.0)),
                     Decel => Milli (A, 30_000));
                  K (J) := True;
                  Last := V;
               end if;
            end;
         end loop;
         return C;
      end Curve;

      --  a factor per kept step of A_brake_emergency
      function Factors (First : Positive; What : String)
        return SIn.Factor_Steps_T
      is
         F : SIn.Factor_Steps_T := (others => 1_000);
         N : Natural := 0;
      begin
         for J in Kept_T'Range loop
            if Kept (J) then
               N := N + 1;
               F (N) := Milli
                 (Cell (1, SQ.Value_Column, First + 2 * (J - 1), What),
                  2_000);
            end if;
         end loop;
         return F;
      end Factors;

      --  Kn+ or Kn- of the sheet Gradient correction factors: a step a
      --  pair of rows (its factor in the first, its upper speed in the
      --  second), the last step open ended (3.13.2.2.9.2.6), none when
      --  the sequence's file has not the sheet
      function Kn_Curve (T : SQ.Sheet_Table_T) return SIn.Decel_Curve_T is
         C    : SIn.Decel_Curve_T := SIn.No_Decel_Curve;
         Last : Long_Float := -1.0;
      begin
         for J in 1 .. T'Length / 2 loop
            declare
               K : constant Long_Float := T (2 * J - 1).K;
               V : constant Long_Float := T (2 * J).X;
            begin
               exit when K = SQ.No_Value or else V = SQ.No_Value
                 or else K < 0.0 or else C.Count = SIn.Max_Curve_Steps;
               if V > Last then
                  C.Count := C.Count + 1;
                  C.Steps (C.Count) :=
                    (Speed => Natural'Min
                       (SIn.Speed_Cms_T'Last,
                        Natural (V * 100_000.0 / 3_600.0)),
                     Decel => Milli (K, 10_000));
                  Last := V;
               end if;
            end;
         end loop;
         if C.Count > 0 then
            C.Steps (C.Count).Speed := SIn.Speed_Cms_T'Last;
         end if;
         return C;
      end Kn_Curve;

      function Ms (Comb : Comb_T; Row : Positive; What : String)
        return SIn.Time_Ms_T is
        (Milli (Cell (Comb, SQ.Time_Column, Row, What), 60_000));

      --  the set of special brakes of a combination (bit 0 regenerative,
      --  1 eddy current, 2 magnetic shoe)
      function Set_Of (Comb : Comb_T) return SIn.Brake_Combination_T is
        ((if S.Brakes (Comb, 6) then 1 else 0)
         + (if S.Brakes (Comb, 7) then 2 else 0)
         + (if S.Brakes (Comb, 8) then 4 else 0));

      Second : constant SIn.Brake_Combination_T := Set_Of (2);
      Second_Service : constant SIn.Brake_Combination_T := Second mod 4;
      Times_E, Times_S : array (Comb_T) of SIn.Build_Up_T;
   begin
      G := EVC_Config.No_Gamma;
      G.A_Brake_Emergency :=
        Curve (1, SQ.Gamma_Emergency_Row, "A_brake_emergency", Kept);
      G.A_Brake_Service :=
        Curve (1, SQ.Gamma_Service_Row, "A_brake_service", Unused);
      G.A_Brake_Normal :=
        Curve (1, SQ.Gamma_Normal_Row, "A_brake_normal_service", Unused);
      G.T_Brake_Emergency :=
        Ms (1, SQ.Gamma_T_Emergency_Row, "T_brake_emergency");
      if Less_T41 and then G.T_Brake_Emergency >= T41_Ms then
         G.T_Brake_Emergency := G.T_Brake_Emergency - T41_Ms;
      end if;
      G.T_Brake_Service := Ms (1, SQ.Gamma_T_Service_Row, "T_brake_service");
      G.Extra.T_Brake_Emergency_React :=
        Ms (1, SQ.Gamma_T_Emergency_React_Row, "T_brake_emergency_react");
      G.Extra.T_Brake_Service_React :=
        Ms (1, SQ.Gamma_T_Service_React_Row, "T_brake_service_react");
      G.Extra.Kdry_Rst := (others => Factors (SQ.Gamma_Kdry_Row, "Kdry_rst"));
      G.Extra.Kwet_Rst := Factors (SQ.Gamma_Kwet_Row, "Kwet_rst");
      for C in Comb_T loop
         Times_E (C) :=
           (Ms (C, SQ.Gamma_T_Emergency_React_Row, "T_brake_emergency_react"),
            (if C = 1 then G.T_Brake_Emergency
             else Ms (C, SQ.Gamma_T_Emergency_Row, "T_brake_emergency")));
         Times_S (C) :=
           (Ms (C, SQ.Gamma_T_Service_React_Row, "T_brake_service_react"),
            Ms (C, SQ.Gamma_T_Service_Row, "T_brake_service"));
      end loop;
      G.Extra.By_Combination := True;
      G.Extra.A_Emergency_Combination := (others => G.A_Brake_Emergency);
      G.Extra.A_Service_Combination := (others => G.A_Brake_Service);
      G.Extra.T_Emergency_Combination := (others => Times_E (1));
      G.Extra.T_Service_Combination := (others => Times_S (1));
      Unused := (others => False);
      G.Extra.A_Emergency_Combination (Second) :=
        Curve (2, SQ.Gamma_Emergency_Row, "A_brake_emergency 2", Unused);
      G.Extra.A_Service_Combination (Second_Service) :=
        Curve (2, SQ.Gamma_Service_Row, "A_brake_service 2", Unused);
      G.Extra.T_Emergency_Combination (Second) := Times_E (2);
      G.Extra.T_Emergency_Combination (Second + 8) := Times_E (2);
      G.Extra.T_Service_Combination (Second_Service) := Times_S (2);
      G.Extra.T_Service_Combination (Second_Service + 8) := Times_S (2);
      if S.Rotating_Known and then S.M_Rotating_Nom /= SQ.No_Value
        and then S.M_Rotating_Nom >= 0.5
      then
         G.Extra.M_Rotating_Nom :=
           Natural (Long_Float'Min (100.0, S.M_Rotating_Nom));
      end if;
      G.Extra.Kn_Plus := Kn_Curve (S.Kn_Plus);
      G.Extra.Kn_Minus := Kn_Curve (S.Kn_Minus);
   end Build_Gamma;

   --  At the power-up, in No Power: the image of the gamma train
   --  of Set_Gamma when its sheet is complete; back to the default
   --  configuration (its JRU report taken) after a gamma sequence
   procedure Install_Train is
      C   : EVC_Config.Config_T := EVC_Config.Current;
      G   : EVC_Config.Gamma_T;
      Img : EVC_Config.Max_Image_T;
      Len : Natural;
   begin
      Gap_Length := 0;
      if Gamma_Sheet.Present then
         Build_Gamma (Gamma_Sheet, Gamma_T41, G);
      end if;
      if Gamma_Sheet.Present and then Gap_Length = 0 then
         C.Train.Model := EVC_Supervision_Input.Gamma;
         C.Train.Has_Regenerative := Gamma_Sheet.Brakes (1, 6);
         C.Train.Has_Eddy_Current := Gamma_Sheet.Brakes (1, 7);
         C.Train.Has_Magnetic_Shoe := Gamma_Sheet.Brakes (1, 8);
         --  the workbook's train interfaces: the service brake and
         --  traction cut-off commands and the traction cut-off time
         C.Supervision.Service_Brake_Command := Gamma_Sheet.Service_Brake;
         C.Supervision.Traction_Cut_Off := Gamma_Sheet.Traction_Cut_Off;
         if Gamma_Sheet.T_Traction_Cut_Off in 0.0 .. 60.0 then
            C.Train.T_Traction_Cut_Off :=
              EVC_Supervision_Input.Time_Ms_T
                (Long_Float'Rounding
                   (Gamma_Sheet.T_Traction_Cut_Off * 1000.0));
         end if;
         EVC_Config.Encode_V3 (C, G, Img, Len);
         Core_Configure (Img (1 .. Len));
      elsif Gamma_Installed then
         Core_Configure (EVC_Config.Encode (EVC_Config.Default));
         Core_Report_Taken;
      end if;
   end Install_Train;

   procedure Power_On is
      --  The ETCS identity of the on-board the sequences were recorded
      --  with (NID_ENGINE 76000 in nearly all of them, e5/session-3)
      procedure Set_Test_Data is
      begin
         Core_Test_Data
           ((Sessions => EVC_Config.Current.Radio.Sessions,
             Engine_Id => 76_000, Systems => Radio_Systems,
             Default_Type => Network_Type, Default_MN => Default_MN, Phones => <>),
            Voltages);
      end Set_Test_Data;
   begin
      Set_Test_Data;
      Cold_Due := Was_Powered;
      if Was_Powered then
         Core_Power_Up;
      else
         Core_Initialise;
      end if;
      --  the installation's image replaces the radio and the voltages of
      --  the configuration: set again (the radio was taken at the power-up)
      Install_Train;
      Set_Test_Data;
      --  the bench page's UTC reference, 2026-01-01 00:00:00 at the
      --  on-board time 0 (Sim_Onboard_Env): the JRU messages' DATE and
      --  TIME known (SUBSET-027 4.2.3.3, 4.2.3.4)
      Core_Set_UTC (820_540_800);
      DMI_Core.Initialise;
      Is_Powered := True;
      Was_Powered := True;
      FRMCS_Due := Radio_Systems not in EVC_Config.GSMR_Only;
      FRMCS_Detected_At := 0;
      GSMR_Order_At := 0;
      --  the special brakes of a gamma train active (their status
      --  counts, 3.13.5.2): the combination in use is the train's, or
      --  combination 2 of the sheet where a track condition inhibits one
      if Gamma_Installed then
         for B in 6 .. 8 loop
            if Gamma_Sheet.Brakes (1, B) then
               TIU_Input (TIU_Signal_T'Pos (Regenerative_Brake_Active) + 1
                            + (B - 6), 1);
            end if;
         end loop;
      end if;
      Pending_Count := 0;
      Traction_Told := False;
      Now := (others => <>);
      Last_Mode := No_Value;
      Last_Level_Status := No_Value;
      Last_Level := No_Value;
      LRBG_Known := False;
      LRBG_Id := No_Value;
      Last_BG_Id := No_Value;
      TC_Phase := (others => -1);
      Start_Gone := (others => False);
      --  4.4.4.1.2: the emergency brake commanded in No Power
      Last_Commands := Natural (EVC_Ports.TIU_EBC);
      Last_Mon := 0;
      Last_Sup := 0;
      Clear_Radio;
      --  the odometer's first sample: the frame starts at the train
      Cycle;
   end Power_On;

   procedure Power_Off is
   begin
      Is_Powered := False;
      Pending_Count := 0;
      Off_X_Cm := X_Cm;
      Cold_Info := Cold_Not_Available;
   end Power_Off;

   procedure Set_Cold_Movement (Info : Cold_Info_T) is
   begin
      Cold_Info := Info;
   end Set_Cold_Movement;

   function Powered return Boolean is (Is_Powered);

   procedure Fault is
   begin
      if Is_Powered then
         Core_Enter_Failure;
      end if;
   end Fault;

   function Time_Ms return Unsigned_64 is (Clock);

   --  SUBSET-041 5.3.1.2: the speed accuracy, 2 km/h up to 30 km/h,
   --  then linearly up to 12 km/h at 500 km/h, cm/s rounded up:
   --  (640 + 0.36 V) / 470 km/h = (64 000 + 36 V) / 1692 cm/s. The
   --  bench's own copy of the formula (EVC_Limits.F41 is the
   --  on-board's): the odometer states it, the on-board takes V_ura
   --  from it (SUBSET-026 3.13.9.3.2.1)
   function F41 (V : Natural) return Natural is
     ((Natural'Max (64_000 + 36 * V, 94_000) + 1_691) / 1_692);

   --  The odometer frame of EVC_Ports: d_est, over, under, then v_est,
   --  v_min, v_max (B191: the interval of F41 while Speed_Acc, the
   --  exact speed otherwise; the three speeds 0 at standstill), the
   --  movement, and the cold movement detection in the first sample
   --  after a power-up of an on-board powered before (Cold_Info; not
   --  available otherwise). Decision: the sequences give the detector's
   --  verdict, not a distance: no cold movement is 0, a cold movement
   --  the distance moved since the power-down, 5 m at least
   procedure Sample is
      Movement : constant EVC_Bytes.Byte :=
        (if V_Cms = 0 then 0 elsif Dir > 0 then 1 else 2);
      V : constant Natural := Natural'Min (V_Cms, 65_535);
      D : constant Natural := (if Speed_Acc and V > 0 then F41 (V) else 0);
      V_Min : constant Natural := (if V > D then V - D else 0);
      V_Max : constant Natural := Natural'Min (V + D, 65_535);
      Available : constant Boolean :=
        Cold_Due and then Cold_Info /= Cold_Not_Available;
      Cold : constant Natural :=
        (if Available and then Cold_Info = Cold_Detected
         then Natural (Integer_64'Max
                         (500,
                          Integer_64'Min (abs (X_Cm - Off_X_Cm), 65_535)))
         else 0);
   begin
      Core_Input
        (Odometer,
         U32 (X_Cm) & U32 (Odo_Over) & U32 (Odo_Under)
         & U16 (V) & U16 (V_Min) & U16 (V_Max)
         & Byte_Array'(Movement, (if Available then 1 else 0)) & U16 (Cold));
      Cold_Due := False;
   end Sample;

   procedure Deliver (I : Positive) is
      B : Balise_T renames Balises (I);
      N : constant Natural := (B.Bits + 7) / 8;
   begin
      if Is_Powered then
         Core_Input
           (BTM, U32 (B.At_Cm) & U16 (B.Bits) & B.Data (1 .. N));
      end if;
      B.Used := False;
      B.Immediate := False;
   end Deliver;

   procedure Settle;

   procedure Cycle is
   begin
      Settle;
      Cycle (Integer_64 (V_Cms) * Cycle_Ms / 1000);
   end Cycle;

   --  The time the next cycle adds to the on-board's (Pass_Time)
   Jump_Ms : Natural := 0;

   procedure Pass_Time (Ms : Unsigned_64) is
      Day  : constant := 86_400_000;
      Left : Unsigned_64 := Ms;
   begin
      while Left > 0 loop
         Jump_Ms := Natural (Unsigned_64'Min (Left, Day));
         Left := Left - Unsigned_64 (Jump_Ms);
         Cycle (0);
      end loop;
   end Pass_Time;

   procedure Brake_Cycle;

   procedure Cycle (Distance_Cm : Integer_64) is
      Old_X : constant Integer_64 := X_Cm;
      Step  : constant Integer_64 := Distance_Cm * Integer_64 (Dir);
      New_X : constant Integer_64 := X_Cm + Step;
   begin
      Settle;
      Clock := Clock + Cycle_Ms + Unsigned_64 (Jump_Ms);
      if Hold_Length > 0 and then Clock >= Hold_At then
         Hold_JRU := JRU_N + 1;
         Hold_Msg := Messages_N + 1;
         Hold_Radio := Radio_N + 1;
         Hold_Keep := True;
         RTM_Input (Hold_Data (1 .. Hold_Length));
         Hold_Length := 0;
         Hold_Given := True;
         Hold_Given_At := Clock;
      end if;
      --  the balises placed behind the antenna, in their order
      loop
         declare
            Best : Natural := 0;
         begin
            for I in Balises'Range loop
               if Balises (I).Used and then Balises (I).Immediate
                 and then (Best = 0
                           or else (if Dir > 0
                                    then Balises (I).At_Cm
                                         < Balises (Best).At_Cm
                                    else Balises (I).At_Cm
                                         > Balises (Best).At_Cm))
               then
                  Best := I;
               end if;
            end loop;
            exit when Best = 0;
            Deliver (Best);
         end;
      end loop;
      --  the balises passed during the cycle, in the order of passing
      if Step /= 0 then
         loop
            declare
               Best : Natural := 0;
            begin
               for I in Balises'Range loop
                  if Balises (I).Used and then not Balises (I).Immediate
                    and then (if Step > 0
                              then Balises (I).At_Cm > Old_X
                                   and then Balises (I).At_Cm <= New_X
                              else Balises (I).At_Cm < Old_X
                                   and then Balises (I).At_Cm >= New_X)
                    and then (Best = 0
                              or else (if Step > 0
                                       then Balises (I).At_Cm
                                            < Balises (Best).At_Cm
                                       else Balises (I).At_Cm
                                            > Balises (Best).At_Cm))
                  then
                     Best := I;
                  end if;
               end loop;
               exit when Best = 0;
               Deliver (Best);
            end;
         end loop;
         Odo_Rem := Odo_Rem + abs Step * Acc;
         Odo_Over := Odo_Over + Odo_Rem / 1000;
         Odo_Under := Odo_Under + Odo_Rem / 1000;
         Odo_Rem := Odo_Rem mod 1000;
      end if;
      X_Cm := New_X;
      if Is_Powered then
         Sample;
         for I in 1 .. Pending_Count loop
            Core_Input
              (DMI, Pending (I).Data (1 .. Pending (I).Length));
         end loop;
         Pending_Count := 0;
         for S in Registering'Range loop
            if Registering (S) then
               Registering (S) := False;
               Core_Input
                 (RTM, (RTM_Tag_Event, Byte (S),
                        Byte (RTM_Event_T'Pos (Registered) + 1)));
            end if;
         end loop;
         for S in Set_Up_Pending'Range loop
            if Set_Up_Pending (S) and then Clock - Set_Up_At (S) >= Testab_Ms
            then
               RTM_Input ((RTM_Tag_Event, Byte (S),
                           Byte (RTM_Event_T'Pos (Set_Up_Failed) + 1)));
            end if;
         end loop;
         if FRMCS_Due then
            FRMCS_Due := False;
            FRMCS_Detected_At := Clock;
            Core_Input
              (RTM, (RTM_Tag_Event, 1,
                     Byte (RTM_Event_T'Pos (FRMCS_Not_Registered) + 1)));
         end if;
         --  SUBSET-034 2.5.4.1: the traction status, on while the driver
         --  asks for a speed and the on-board commands neither a traction
         --  cut-off nor a brake; told at the first cycle and each change
         declare
            On : constant Boolean :=
              Demand_Cms > 0
              and then not (Now.TCO or else Now.SBC or else Now.EBC);
         begin
            if not Traction_Told or else On /= Traction_On then
               TIU_Input (TIU_Signal_T'Pos (Traction_Status) + 1,
                          (if On then 1 else 0));
               Traction_Told := True;
               Traction_On := On;
            end if;
         end;
         Core_Tick (Cycle_Ms + Jump_Ms);
         Jump_Ms := 0;
         Take_Outputs;
         DMI_Core.Tick (Cycle_Ms);
         Take_DMI;
         Note_Changes;
         Brake_Cycle;
      end if;
      Fold;
   end Cycle;

   procedure Run (Ms : Natural) is
   begin
      for I in 1 .. (Ms + Cycle_Ms - 1) / Cycle_Ms loop
         Cycle;
      end loop;
   end Run;

   ---------------------------------------------------------------------
   --  The train
   ---------------------------------------------------------------------

   function Position return Integer_64 is (X_Cm);
   --  B262: the on-board commands a brake the model applies (the
   --  service brake unless disabled; none in Trip, see Brake_Cycle)
   function Braking return Boolean is
     (Lambda > 0 and then Is_Powered
      and then (Now.EBC or else (Now.SBC and then Service_On))
      and then Now.Mode /= Natural (EVC_DMI_Port.Mode_Code (EVC_Modes.M_TR)));

   --  B262: the speed of the next cycle, from the train's (V_Cms, after
   --  the last cycle) and the speed asked for (Set_Speed: the last one
   --  asked for before the cycle counts): a lower one at once (the
   --  driver's own braking is not modelled), a higher one at once
   --  unless a brake is commanded (then no speed is gained but the
   --  crawl, Set_Brake_Floor) or the train regains its speed after one
   function Settled return Natural is
     (if Demand_Cms <= V_Cms then Demand_Cms
      elsif Braking
      then Natural'Max (V_Cms, (if Latched then 0
                                else Natural'Min (Floor_Cms, Demand_Cms)))
      elsif Is_Braked then V_Cms
      else Demand_Cms);

   procedure Settle is
      V : constant Natural := Settled;
   begin
      Is_Braked := V < Demand_Cms and then (Is_Braked or else Braking);
      V_Cms := V;
   end Settle;

   function Speed return Natural is (Settled);
   function Direction return Integer is (Dir);

   --  B262: see Settled
   procedure Set_Speed (Cms : Natural) is
   begin
      Demand_Cms := Cms;
   end Set_Speed;

   function Braked return Boolean is (Is_Braked);

   function Forced_Spent return Boolean is (Spent);

   procedure Force_Speed (Cms : Natural) is
   begin
      V_Cms := Cms;
      Demand_Cms := Cms;
      Is_Braked := False;
      Spent := False;
   end Force_Speed;

   procedure Set_Brake_Floor (Cms : Natural) is
   begin
      Floor_Cms := Cms;
   end Set_Brake_Floor;

   function EB_Latched return Boolean is (Latched);

   procedure Stand_Under_Brake is
   begin
      Latched := Is_Powered and then Now.EBC
        and then EVC_Core.Brake_Commands.Protection;
   end Stand_Under_Brake;

   --  B262: the decelerations of the conversion model (A.3.7), cached
   --  per percentage: the emergency brake at Lambda, the service brake
   --  at min (Lambda, 135) (A.3.7.1)
   EB_Decel, SB_Decel : EVC_Braking.Steps_T := EVC_Braking.No_Steps;

   procedure Set_Service_Brake (On : Boolean) is
   begin
      Service_On := On;
   end Set_Service_Brake;

   procedure Set_Brake_Percentage (Lambda : Natural) is
   begin
      S076_Bench.Lambda :=
        (if Lambda in 10 .. EVC_Braking.Lambda_T'Last then Lambda else 0);
      if S076_Bench.Lambda > 0 then
         EB_Decel := EVC_Braking.Basic_Deceleration (S076_Bench.Lambda);
         SB_Decel := EVC_Braking.Basic_Deceleration
           (Natural'Min (S076_Bench.Lambda, 135));
      end if;
   end Set_Brake_Percentage;

   --  B262: one cycle of the braking model, after the on-board's outputs
   --  of the cycle: under a brake command the speed falls by the
   --  deceleration at the speed (Decel_Unit, 10 um/s2: a cycle of 100 ms
   --  takes Value / 10 000 cm/s, rounded) down to standstill; released,
   --  it regains the speed asked for at Regain_Mms2
   procedure Brake_Cycle is
      Per_Cycle : constant Natural := Regain_Mms2 * Cycle_Ms / 10_000;
   begin
      Latched := Latched and then Now.EBC;
      if Lambda = 0 then
         return;
      elsif Now.Mode = Natural (EVC_DMI_Port.Mode_Code (EVC_Modes.M_TR))
      then
         --  decision: in Trip the train follows the speed asked for (the
         --  chart's stop is the sequence's own train braking, more gently
         --  than the conversion model of lambda 109: 5170200_01 expects
         --  the train still moving 20 m after the trip, 4080300_03 at
         --  standstill 175 m after it at 52 km/h, 0.6 m/s2)
         Is_Braked := False;
         Latched := False;
      elsif Now.EBC or else (Now.SBC and then Service_On) then
         declare
            D : constant Natural :=
              (Natural (EVC_Braking.Value_At
                 ((if Now.EBC then EB_Decel else SB_Decel),
                  EVC_Fixed.Num (Natural'Min (V_Cms, EVC_Fixed.Max_Speed))))
               * Cycle_Ms / 100 + 5_000) / 10_000;
         begin
            Latched := Latched and then EVC_Core.Brake_Commands.Protection;
            V_Cms := Natural'Max ((if V_Cms > D then V_Cms - D else 0),
                                  (if Latched then 0
                                   else Natural'Min (Floor_Cms, Demand_Cms)));
            Is_Braked := V_Cms < Demand_Cms or else Is_Braked;
         end;
      elsif Is_Braked then
         Spent := True;
         V_Cms := Natural'Min (Demand_Cms, V_Cms + Per_Cycle);
         Is_Braked := V_Cms < Demand_Cms;
      end if;
   end Brake_Cycle;

   function Grade_Acceleration (Grades : S076_Sequences.Grades_T;
                                Before_M : Long_Float; Length_M : Natural)
                                return Long_Float
   is
      Front : constant Long_Float := Grades.Target_M - Before_M;
      Rear  : constant Long_Float := Front - Long_Float (Length_M);
      Low   : Long_Float := Long_Float'Last;
   begin
      for I in 1 .. Natural'Min (Grades.Grade_Count, Grades.Bound_Count) loop
         declare
            From : constant Long_Float := Grades.Bounds (I);
            To   : constant Long_Float :=
              (if I < Grades.Bound_Count then Grades.Bounds (I + 1)
               else Long_Float'Last);
         begin
            if From <= Front and then To >= Rear then
               Low := Long_Float'Min (Low, Grades.Permil (I));
            end if;
         end;
      end loop;
      if Low = Long_Float'Last then
         return 0.0;
      end if;
      return 9.81 * Low / (1000.0 + (if Low > 0.0 then 150.0 else 20.0));
   end Grade_Acceleration;

   function Ebd_Distance (Lambda, Position, Length_M : Natural;
                          From_Kmh, To_Kmh : Long_Float;
                          Grades : S076_Sequences.Grades_T := (others => <>);
                          With_Bec : Boolean := False)
                          return Long_Float
   is
      use EVC_Braking;
      use EVC_Supervision_Input;
      use type EVC_Fixed.Num;
      E   : constant Steps_T :=
        Basic_Deceleration (if Lambda in 10 .. Lambda_T'Last then Lambda
                            else 100);
      P   : constant Brake_Position_T :=
        (case Position is
            when 2 => Freight_P, when 3 => Freight_G,
            when others => Passenger_P);
      NV  : constant National_Values_T := EVC_National_Values.Current.Values;
      Kv  : constant Steps_T := Kv_Int (NV, P, A_Ebmax (E, 5_556));
      Kr  : constant Long_Float :=
        Long_Float (Kr_Int (NV.Kr_Int,
                            EVC_Fixed.Num
                              (Natural'Min (Length_M, 1_500) * 100)))
        / 1.0E6;
      Top : constant Long_Float := Long_Float'Min (From_Kmh, 2_000.0) / 3.6;
      V   : Long_Float := Long_Float'Max (To_Kmh, 0.0) / 3.6;
      D   : Long_Float := 0.0;
      --  A.3.12.2.2, .3: the least brake deceleration and the greatest
      --  one with the gradient on the way, m/s2
      A_EB, A_Safe_Max : Long_Float := -1.0;
   begin
      --  in steps of 0.05 m/s, the deceleration at the middle of each
      while V < Top loop
         declare
            Dv  : constant Long_Float := Long_Float'Min (0.05, Top - V);
            Mid : constant Long_Float := V + Dv / 2.0;
            Cms : constant EVC_Fixed.Num :=
              EVC_Fixed.Num (Long_Float'Min (Mid * 100.0, 60_000.0));
            A_B : constant Long_Float :=
              Long_Float (Value_At (E, Cms)) * 1.0E-5
              * Long_Float (Value_At (Kv, Cms)) / 1.0E6 * Kr;
            A   : constant Long_Float :=
              A_B + Grade_Acceleration (Grades, D, Length_M);
         begin
            A_EB := (if A_EB < 0.0 then A_B else Long_Float'Min (A_EB, A_B));
            A_Safe_Max := Long_Float'Max (A_Safe_Max, A);
            if A > 0.0 then
               D := D + Mid * Dv / A;
            end if;
            V := V + Dv;
         end;
      end loop;
      if not With_Bec or else A_EB <= 0.0 then
         return D;
      end if;
      declare
         Low : constant Long_Float := Long_Float'Max (To_Kmh, 0.0) / 3.6;
         T   : constant Times_T :=
           Conversion_Emergency
             (P, EVC_Fixed.Num (Natural'Min (Length_M, 1_500) * 100),
              Zero_Speed => Low = 0.0);
         --  3.13.6.2.2.3: T_be = Kt_int * T_brake_emergency
         function Kt (X : EVC_Fixed.Num) return EVC_Fixed.Num is
           (EVC_Fixed.Min
              (EVC_Fixed.Div_Ceil (X * EVC_Fixed.Num (NV.Kt_Int), 1_000),
               EVC_Fixed.Max_Time));
         I : constant EVC_Build_Up.Input_T :=
           (Kind       => (if Low = 0.0 then EVC_Build_Up.Zero_Target
                           else EVC_Build_Up.Speed_Target),
            V_Est      => EVC_Fixed.Num (Top * 100.0),
            V_Target   => EVC_Fixed.Num (Low * 100.0),
            T_Be_React => Kt (T.React),
            T_Be       => Kt (T.Build_Up),
            A_EB       => EVC_Fixed.Num (A_EB * 1.0E5),
            A_Safe_Max => EVC_Fixed.Num (Long_Float'Max (A_Safe_Max, 0.0)
                                         * 1.0E5),
            others     => <>);
      begin
         return D + Top * Long_Float (EVC_Build_Up.T_Be_Reduced (I)) / 1000.0;
      end;
   end Ebd_Distance;

   function Sbd_Terms (Lambda, Position, Length_M : Natural;
                       V_Kmh, To_Kmh : Long_Float;
                       Grades : S076_Sequences.Grades_T := (others => <>))
                       return Sbd_Terms_T
   is
      use EVC_Braking;
      use EVC_Supervision_Input;
      use type EVC_Fixed.Num;
      L   : constant Natural := (if Lambda in 10 .. 250 then Lambda else 100);
      E   : constant Steps_T := Basic_Deceleration (Natural'Min (L, 135));
      Top : constant Long_Float :=
        Long_Float'Min (Long_Float'Max (V_Kmh, 0.0), 500.0) / 3.6;
      Low : constant Long_Float :=
        Long_Float'Min (Long_Float'Max (To_Kmh, 0.0) / 3.6, Top);
      P   : constant Brake_Position_T :=
        (case Position is
            when 2 => Freight_P, when 3 => Freight_G,
            when others => Passenger_P);
      T   : constant Times_T :=
        Conversion_Service
          (P, EVC_Fixed.Num (Natural'Min (Length_M, 1_500) * 100),
           Zero_Speed => Low = 0.0);
      V   : Long_Float := Low;
      D   : Long_Float := 0.0;
      A_Lo, A_Hi : EVC_Fixed.Num :=
        Value_At (E, EVC_Fixed.Num (Low * 100.0));
   begin
      --  in steps of 0.05 m/s, the deceleration at the middle of each;
      --  the extremes at the sampled speeds and at V_Kmh
      while V < Top loop
         declare
            Dv  : constant Long_Float := Long_Float'Min (0.05, Top - V);
            Mid : constant Long_Float := V + Dv / 2.0;
            A   : constant EVC_Fixed.Num :=
              Value_At (E, EVC_Fixed.Num (Mid * 100.0))
              + EVC_Fixed.Num
                  (Grade_Acceleration (Grades, D, Length_M) * 1.0E5);
         begin
            A_Lo := EVC_Fixed.Min (A_Lo, A);
            A_Hi := EVC_Fixed.Max (A_Hi, A);
            if A > 0 then
               D := D + Mid * Dv / (Long_Float (A) * 1.0E-5);
            end if;
            V := V + Dv;
         end;
      end loop;
      A_Lo := EVC_Fixed.Min (A_Lo, Value_At (E, EVC_Fixed.Num (Top * 100.0)));
      A_Hi := EVC_Fixed.Max (A_Hi, Value_At (E, EVC_Fixed.Num (Top * 100.0)));
      declare
         I : constant EVC_Build_Up.Input_T :=
           (Kind           => (if Low = 0.0 then EVC_Build_Up.EOA_Target
                               else EVC_Build_Up.Speed_Target),
            V_Est          => EVC_Fixed.Num (Top * 100.0),
            V_Target       => EVC_Fixed.Num (Low * 100.0),
            T_Bs_React     => T.React,
            T_Bs           => T.Build_Up,
            A_SB           => A_Lo,
            A_Expected_Max => A_Hi,
            others         => <>);
      begin
         return (D_Sbd => D,
                 T_Bs  => Long_Float (EVC_Build_Up.T_Bs_Reduced (I)) / 1000.0);
      end;
   end Sbd_Terms;

   procedure Set_Direction (Dir : Integer) is
   begin
      S076_Bench.Dir := (if Dir < 0 then -1 else 1);
   end Set_Direction;

   procedure Move_To (To_Cm : Integer_64; Cms : Positive;
                      Max_Ms : Natural := 3_600_000) is
      Elapsed : Natural := 0;
      Held : Natural := 0;  -- ms at standstill under a brake command
   begin
      Set_Speed (Cms);
      if To_Cm = X_Cm then
         return;
      end if;
      Dir := (if To_Cm > X_Cm then 1 else -1);
      while (if Dir > 0 then X_Cm < To_Cm else X_Cm > To_Cm)
        and then Elapsed < Max_Ms and then Held < 10_000
      loop
         declare
            Left : constant Integer_64 := abs (To_Cm - X_Cm);
            Full : constant Integer_64 :=
              Integer_64 (Settled) * Cycle_Ms / 1000;
         begin
            --  the last cycle ends at the target, at the speed (B224);
            --  the train's speed is that of the braking model (B262)
            if Left < Full then
               Cycle (Left);
            else
               Cycle;
            end if;
            Set_Speed (Cms);
            Elapsed := Elapsed + Cycle_Ms;
            Held := (if V_Cms = 0 then Held + Cycle_Ms else 0);
         end;
      end loop;
   end Move_To;

   procedure Place_Balise (At_Cm : Integer_64; Bits : Natural;
                           Data : Byte_Array) is
   begin
      for B of Balises loop
         if not B.Used then
            B.At_Cm := At_Cm;
            B.Bits := Bits;
            B.Data := (others => 0);
            B.Data (1 .. Natural'Min (Data'Length, 104)) :=
              Data (Data'First .. Data'First
                                  + Natural'Min (Data'Length, 104) - 1);
            B.Used := True;
            B.Immediate := (if Dir > 0 then At_Cm <= X_Cm else At_Cm >= X_Cm);
            return;
         end if;
      end loop;
   end Place_Balise;

   function Balises_Pending return Natural is
      N : Natural := 0;
   begin
      for B of Balises loop
         if B.Used then
            N := N + 1;
         end if;
      end loop;
      return N;
   end Balises_Pending;

   function Doubt_Over return Integer_64 is
     (if Is_Powered then Integer_64 (EVC_Position.Interval_Over) else 0);
   function Doubt_Under return Integer_64 is
     (if Is_Powered then Integer_64 (EVC_Position.Interval_Under) else 0);
   function Front_Offset return Integer_64 is
     (Integer_64 (EVC_Position.Front_Offset (EVC_Distances.Plus)));

   ---------------------------------------------------------------------
   --  Other inputs
   ---------------------------------------------------------------------

   procedure TIU_Input (Signal : Natural; Value : Natural) is
   begin
      if Is_Powered then
         Core_Input
           (TIU, (EVC_Bytes.Byte (Signal mod 256),
                  EVC_Bytes.Byte (Value mod 256)));
      end if;
   end TIU_Input;

   procedure BTM_Alarm (Raised : Boolean) is
   begin
      if Is_Powered then
         Core_Input (BTM, (1 => (if Raised then 1 else 0)));
      end if;
   end BTM_Alarm;

   function LTM_Key return Natural is (Loop_Key);

   procedure Loop_Message (Key : Natural; Bits : Natural;
                           Data : Byte_Array; Given : out Boolean) is
      N : constant Natural :=
        Natural'Min ((Bits + 7) / 8, EVC_Ports.LTM_Max_Length - 2);
   begin
      Given := Is_Powered and then Loop_Key /= EVC_Ports.LTM_No_Key
        and then Key = Loop_Key and then Bits in 1 .. EVC_Ports.LTM_Max_Bits
        and then Data'Length >= N;
      if Given then
         Core_Input
           (LTM, U16 (Bits) & Data (Data'First .. Data'First + N - 1));
      end if;
   end Loop_Message;

   procedure TIU_Safe_Consist (Available : Boolean;
                               Front, Rear : Natural := 0;
                               Front_Min, Front_Max : Integer := -1;
                               Rear_Min, Rear_Max   : Integer := -1)
   is
      function Metres (L, Nominal : Integer) return Natural is
        (Natural'Min (Natural'Max ((if L < 0 then Nominal else L), 0),
                      4095));
      --  the nominal, minimum and maximum lengths of each side
      L : constant array (0 .. 5) of Natural :=
        (Metres (Front, 0), Metres (Front_Min, Front),
         Metres (Front_Max, Front), Metres (Rear, 0),
         Metres (Rear_Min, Rear), Metres (Rear_Max, Rear));
      Frame : Byte_Array (1 .. EVC_Ports.TIU_SCL_Length) := (others => 0);
   begin
      Frame (1) := 15;
      Frame (2) := (if Available then 1 else 0);
      for K in L'Range loop
         Frame (3 + 2 * K) := EVC_Bytes.Byte (L (K) mod 256);
         Frame (4 + 2 * K) := EVC_Bytes.Byte (L (K) / 256);
      end loop;
      if Is_Powered then
         Core_Input (TIU, Frame);
      end if;
   end TIU_Safe_Consist;

   procedure DMI_Frame (Frame : Byte_Array) is
   begin
      if Is_Powered then
         Core_Input (DMI, Frame);
      end if;
   end DMI_Frame;

   procedure Set_Accuracy (Per_Mille : Natural) is
   begin
      Acc := Integer_64 (Per_Mille);
   end Set_Accuracy;

   procedure Set_Speed_Accuracy (On : Boolean) is
   begin
      Speed_Acc := On;
   end Set_Speed_Accuracy;

   procedure Odometer_Error (Extra_Cm : Natural) is
   begin
      Odo_Over := Odo_Over + Integer_64 (Extra_Cm);
      Odo_Under := Odo_Under + Integer_64 (Extra_Cm);
   end Odometer_Error;

   procedure Pointer (Event : Natural; X, Y : Natural) is
      P : constant Stream_Element_Array :=
        (Stream_Element (Event),
         Stream_Element (X mod 256), Stream_Element (X / 256),
         Stream_Element (Y mod 256), Stream_Element (Y / 256));
   begin
      if Is_Powered then
         DMI_Core.Handle_Message (DMI_Protocol.MSG_POINTER, P);
      end if;
   end Pointer;

   procedure Touch (X, Y : Natural; Hold_Ms : Natural := 0) is
   begin
      Pointer (0, X, Y);
      Run (Natural'Max (Cycle_Ms, Hold_Ms));
      Pointer (1, X, Y);
      Cycle;
   end Touch;

   ---------------------------------------------------------------------
   --  Observations
   ---------------------------------------------------------------------

   function State return State_T is (Now);
   function Seen return Seen_T is (Win);
   function JRU_Count return Natural is (JRU_N);
   function JRU (I : Positive) return JRU_Record_T is (JRU_List (I));
   function JRU_Mode return Natural is (Last_Mode);
   function Trip_Ms return Unsigned_64 is (Trip_At);
   function JRU_Level_Status return Natural is (Last_Level_Status);
   function JRU_Level return Natural is (Last_Level);
   function JRU_Monitoring return Natural is (Last_Mon);
   function JRU_Sup_Status return Natural is (Last_Sup);
   function JRU_LRBG_Known return Boolean is (LRBG_Known);
   function JRU_LRBG_Id return Natural is (LRBG_Id);
   function JRU_Last_BG_Id return Natural is (Last_BG_Id);
   function JRU_TC_Phase (TI : Natural) return Integer is
     (if TI <= 255 then TC_Phase (TI) else -1);
   function Message_Count return Natural is (Messages_N);
   function Message_NID (I : Positive) return Natural is
     (if I <= Messages_N and then Messages (I).Length > 0
      then Natural (Messages (I).Data (1)) else 0);

   function Message_Header (I : Positive) return EVC_JRU_Messages.Header_T
   is
      H : EVC_JRU_Messages.Header_T;
   begin
      if I <= Messages_N then
         EVC_JRU_Messages.Get_Header
           (Messages (I).Data (1 .. Messages (I).Length), H);
      end if;
      return H;
   end Message_Header;

   function Message_Body (I : Positive; Offset : Natural;
                          Bits : EVC_JRU_Messages.Width_T) return Natural
   is
   begin
      if I > Messages_N or else Bits > 30 then
         return 0;
      end if;
      declare
         P : Byte_Array renames Messages (I).Data (1 .. Messages (I).Length);
      begin
         return Natural (EVC_JRU_Messages.Get_Bits
                           (P, EVC_JRU_Messages.Body_Bit (P) + Offset, Bits));
      end;
   end Message_Body;

   function Text_Count return Natural is (Texts_N);
   function Text (I : Positive) return Text_Event_T is (Texts (I));
   function Text_Shown (Class : Natural) return Boolean is
     (for some K in 1 .. Shown_N => Shown (K).Class = Class);
   function Text_Ever_Shown (Class : Natural) return Boolean is
     (Class in Ever_Shown'Range and then Ever_Shown (Class));
   function Text_On_DMI (Class : Natural) return Boolean is
      Id : Natural := 0;
      Found : Boolean := False;
   begin
      for K in 1 .. Shown_N loop
         if Shown (K).Class = Class then
            Id := Shown (K).Id;
            Found := True;
         end if;
      end loop;
      return Found
        and then DMI_Text_Messages.Holds (Id)
        and then (not DMI_Text_Messages.Ack_Pending
                  or else (DMI_Ack.Current_Valid
                           and then DMI_Ack.Current_Kind
                                      in DMI_Ack.Text_Kind_T
                           and then DMI_Ack.Current_Text_ID = Id));
   end Text_On_DMI;
   function SS_Count return Natural is (SSs_N);
   function SS (I : Positive) return SS_Event_T is (SSs (I));
   function DMI_Sent return Natural is (Sent_N);

   procedure RTM_Input (Payload : Byte_Array) is
   begin
      if Payload'Length >= 2
        and then Payload (Payload'First) in RTM_Tag_Event | RTM_Tag_Message
        and then Payload (Payload'First + 1) in 1 .. RTM_Max_Sessions
      then
         --  the connection's establishment over (Testab stopped)
         Set_Up_Pending (Natural (Payload (Payload'First + 1))) := False;
      end if;
      if Is_Powered then
         Core_Input (RTM, Payload);
      end if;
   end RTM_Input;

   procedure Hold_RTM (Payload : Byte_Array; At_Ms : Unsigned_64) is
   begin
      Hold_Length := 0;
      Hold_Given := False;
      Hold_Keep := False;
      if Payload'Length in 1 .. Hold_Data'Length then
         Hold_Data (1 .. Payload'Length) := Payload;
         Hold_Length := Payload'Length;
         Hold_At := At_Ms;
      end if;
   end Hold_RTM;

   procedure Cancel_RTM_Hold is
   begin
      Hold_Length := 0;
      Hold_Keep := False;
   end Cancel_RTM_Hold;

   function RTM_Held return Boolean is (Hold_Length > 0);
   function RTM_Hold_Given return Boolean is (Hold_Given);
   function RTM_Hold_Given_Ms return Unsigned_64 is (Hold_Given_At);

   function FRMCS_Timer_Origin_Ms return Unsigned_64 is
     (if Radio_Systems in EVC_Config.GSMR_Only then 0
      elsif Radio_Systems in EVC_Config.FRMCS_Only or else GSMR_Order_At = 0
      then FRMCS_Detected_At
      else GSMR_Order_At);

   function Radio_Count return Natural is (Radio_N);
   function Radio (I : Positive) return Radio_Out_T is (Radio_List (I));
   function Last_T_Train (Session : Positive) return Integer_64 is
     (if Session <= RTM_Max_Sessions then Last_T (Session) else -1);
   function Last_Sent_Ms (Session : Positive) return Unsigned_64 is
     (if Session <= RTM_Max_Sessions then Last_Ms (Session) else 0);
   function T_Train_Of (Session : Positive; Nid : Natural) return Integer_64
   is (if Session <= RTM_Max_Sessions and then Nid <= 255
       then T_By_Nid (Session, Nid) else -1);
   function Last_Request (Session : Positive) return Natural is
     (if Session <= RTM_Max_Sessions then Last_Req (Session) else 0);

end S076_Bench;
