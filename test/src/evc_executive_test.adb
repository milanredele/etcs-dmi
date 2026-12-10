--  ETCS on-board, host test of the board's executive
--  Board_Executive (ports/board) around the real EVC_Core on a simulated
--  board: a timer whose compare flag is set every period on a clock of
--  milliseconds, a watchdog that counts its services, a storage with or
--  without an image, a transport that gives one TIU input a cycle and
--  takes the outputs; the work of a cycle costs simulated time. The main
--  loop polls Step; a poll that finds no flag lets a millisecond pass.
--  Checked, after the unit's header (X1 to X5):
--
--  1. the nominal run: N cycles, Tick called N times with the period,
--     a TIU command record sent and the watchdog served each cycle;
--  2. a late cycle (its work 2.5 periods): one overrun, the next Tick
--     the time elapsed, the on-board's time the wall's;
--  3. overruns beyond the bound: the state Overrun, nothing sent, the
--     on-board's time frozen, the watchdog still served;
--  4. no image, a damaged image: failed, nothing sent, ever;
--  5. the on-board failed in a cycle: its failure's records sent once,
--     then nothing, the loop going on.

with Ada.Command_Line;
with Ada.Text_IO;     use Ada.Text_IO;
with Board_Executive;
with EVC_Bytes;
with EVC_Config;
with EVC_Core;
with EVC_Ports;
with Interfaces;      use Interfaces;

procedure Evc_Executive_Test is

   use type EVC_Core.Time_Ms_T;
   use type EVC_Core.Cycle_T;

   Checks, Failures : Natural := 0;

   procedure Check (OK : Boolean; What : String) is
   begin
      Checks := Checks + 1;
      if not OK then
         Failures := Failures + 1;
         Put_Line ("FAILED: " & What);
      end if;
   end Check;

   --  The simulated board

   Wall         : Unsigned_32 := 1_000;
   Next_Compare : Unsigned_32 := 0;
   Flag_Bit     : Boolean := False;
   Period_Given : Natural := 0;
   Cleared_At   : Unsigned_32 := 0;
   Served       : Natural := 0;

   type Storage_T is (None, Good, Damaged);
   Storage : Storage_T := Good;

   Work_Ms     : Natural := 0;   -- the work of every cycle
   Late_Once   : Natural := 0;   -- the work of the next cycle only
   Fail_Now    : Boolean := False;
   Input_Ready : Boolean := False;
   Inputs_Left : Natural := 0;
   Sends, Commands : Natural := 0;

   procedure Advance (Ms : Natural) is
   begin
      for I in 1 .. Ms loop
         Wall := Wall + 1;
         if Wall = Next_Compare then
            Flag_Bit := True;
            Next_Compare := Next_Compare + Unsigned_32 (Period_Given);
         end if;
      end loop;
   end Advance;

   procedure Start_Timer (Period : Positive) is
   begin
      Period_Given := Period;
      Next_Compare := Wall + Unsigned_32 (Period);
      Flag_Bit := False;
   end Start_Timer;

   function Flag_Set return Boolean is (Flag_Bit);

   procedure Clear_Flag is
   begin
      Flag_Bit := False;
      Cleared_At := Wall;
      Input_Ready := True;
   end Clear_Flag;

   function Clock_Ms return Unsigned_32 is (Wall);

   procedure Serve_Watchdog is
   begin
      Served := Served + 1;
   end Serve_Watchdog;

   procedure Read_Image (Image : out EVC_Bytes.Byte_Array;
                         Length : out Natural) is
      G : constant EVC_Config.Image_T :=
        EVC_Config.Encode (EVC_Config.Default);
   begin
      Image := (others => 0);
      Length := 0;
      if Storage /= None then
         Image (Image'First .. Image'First + G'Length - 1) :=
           EVC_Bytes.Byte_Array (G);
         Length := G'Length;
         if Storage = Damaged then
            Image (Image'First + G'Length - 1) :=
              Image (Image'First + G'Length - 1) xor 16#5A#;
         end if;
      end if;
   end Read_Image;

   procedure Restore_Kept (Restored : out Boolean) is
   begin
      Restored := False;
   end Restore_Kept;

   --  One TIU input a cycle (the desk closed, no cab), then the cycle's
   --  work: simulated time, and the failure when asked
   procedure Next_Input (Port    : out EVC_Ports.Port_T;
                         Payload : out EVC_Bytes.Byte_Array;
                         Last    : out Natural;
                         Got     : out Boolean) is
   begin
      Port := EVC_Ports.TIU;
      Payload := (others => 0);
      Last := Payload'First - 1;
      Got := Input_Ready;
      if Input_Ready then
         Input_Ready := False;
         Inputs_Left := 0;
         Last := Payload'First + EVC_Ports.TIU_Length - 1;
      else
         Advance (Work_Ms + Late_Once);
         Late_Once := 0;
         if Fail_Now then
            Fail_Now := False;
            EVC_Core.Enter_Failure;
         end if;
      end if;
   end Next_Input;

   --  The records of a take: the TIU command records counted
   procedure Send (Data : EVC_Bytes.Byte_Array) is
      Pos    : Natural := Data'First;
      Length : Natural;
   begin
      Sends := Sends + 1;
      while Pos + 2 <= Data'Last loop
         Length := Natural (Data (Pos + 1)) + 256 * Natural (Data (Pos + 2));
         if Data (Pos) = EVC_Ports.Port_T'Pos (EVC_Ports.TIU)
           and then Length = EVC_Ports.TIU_Output_Length
         then
            Commands := Commands + 1;
         end if;
         Pos := Pos + 3 + Length;
      end loop;
   end Send;

   package Exec is new Board_Executive
     (Period_Ms      => 100,
      Max_Overruns   => 3,
      Start_Timer    => Start_Timer,
      Flag_Set       => Flag_Set,
      Clear_Flag     => Clear_Flag,
      Clock_Ms       => Clock_Ms,
      Serve_Watchdog => Serve_Watchdog,
      Read_Image     => Read_Image,
      Restore_Kept   => Restore_Kept,
      Next_Input     => Next_Input,
      Send           => Send);

   use type Exec.State_T;

   --  The main loop until N more cycles completed; the on-board's time
   --  after each kept in Times
   Times : array (1 .. 64) of EVC_Core.Time_Ms_T := (others => 0);

   procedure Run (N : Positive) is
      Before : Natural;
      Done   : Natural := 0;
   begin
      Sends := 0;
      Commands := 0;
      Served := 0;
      while Done < N loop
         Before := Exec.Cycles;
         Exec.Step;
         if Exec.Cycles = Before then
            Advance (1);
         else
            Done := Done + 1;
            Check (Inputs_Left = 0 and then not Input_Ready,
                   "the cycle's inputs taken");
            if Done <= Times'Last then
               Times (Done) := EVC_Core.Time_Ms;
            end if;
         end if;
      end loop;
   end Run;

   procedure Power_Up (S : Storage_T) is
   begin
      Storage := S;
      Work_Ms := 0;
      Late_Once := 0;
      Exec.Start;
   end Power_Up;

   procedure Nominal is
      Image : constant EVC_Bytes.Byte_Array :=
        EVC_Bytes.Byte_Array (EVC_Config.Encode (EVC_Config.Default));
      T0    : Unsigned_32;
   begin
      Power_Up (Good);
      T0 := Wall;
      Check (Exec.State = Exec.Running and then not Exec.Failed
             and then Period_Given = 100
             and then Exec.Image_Check
                      = EVC_Config.CRC_32 (Image (Image'First .. Image'Last - 4)),
             "X1: a good image: running, the timer at the period, the"
             & " image's check kept");
      Run (50);
      Check (EVC_Core.Cycle = 50 and then EVC_Core.Time_Ms = 5_000
             and then Times (1) = 100 and then Times (50) = 5_000
             and then Cleared_At - T0 = 5_000,
             "X2: 50 cycles, Tick 50 times with the period (cycles"
             & EVC_Core.Cycle'Image & ", time" & EVC_Core.Time_Ms'Image
             & ")");
      Check (Sends = 50 and then Commands = 50 and then Served = 50
             and then Exec.Overruns = 0 and then Exec.Longest_Cycle_Ms = 0,
             "X2, X3: a TIU command record sent and the watchdog served"
             & " each cycle, no overrun (sends" & Sends'Image
             & ", commands" & Commands'Image & ", served" & Served'Image
             & ")");
   end Nominal;

   procedure Late_Cycle is
      T0     : constant Unsigned_32 := Wall;
      Time_0 : constant EVC_Core.Time_Ms_T := EVC_Core.Time_Ms;
   begin
      --  the next cycle's work: 2.5 periods
      Late_Once := 250;
      Run (4);
      Check (Exec.Overruns = 1 and then Exec.Overruns_In_Row = 0
             and then Exec.State = Exec.Running
             and then Exec.Longest_Cycle_Ms = 250,
             "X3: a cycle of 2.5 periods is one overrun (overruns"
             & Exec.Overruns'Image & ", longest"
             & Exec.Longest_Cycle_Ms'Image & ")");
      Check (Times (1) - Time_0 = 100 and then Times (2) - Times (1) = 250
             and then Times (3) - Times (2) = 50
             and then Times (4) - Times (3) = 100,
             "X2: the Tick after the late cycle gets the 250 ms elapsed,"
             & " the next the 50 ms to the period (times"
             & Times (1)'Image & Times (2)'Image & Times (3)'Image
             & Times (4)'Image & ")");
      Check (EVC_Core.Time_Ms - Time_0
               = EVC_Core.Time_Ms_T (Cleared_At - T0)
             and then Served = 4 and then Commands = 4,
             "X2: the on-board's time is the wall's ("
             & EVC_Core.Time_Ms_T'Image (EVC_Core.Time_Ms - Time_0)
             & " ms against" & Unsigned_32'Image (Cleared_At - T0) & ")");
   end Late_Cycle;

   procedure Overruns_Beyond is
      Time_1 : EVC_Core.Time_Ms_T;
   begin
      Work_Ms := 150;
      Run (3);
      Check (Exec.State = Exec.Running and then Exec.Overruns_In_Row = 3,
             "X3: three overruns in a row are within the bound");
      Run (1);
      Time_1 := EVC_Core.Time_Ms;
      Check (Exec.State = Exec.Overrun and then Exec.Failed
             and then Exec.Overruns_In_Row = 4,
             "X3: the fourth in a row is beyond it: the state Overrun");
      Work_Ms := 0;
      Run (10);
      Check (Sends = 0 and then Served = 10 and then EVC_Core.Time_Ms = Time_1
             and then Exec.State = Exec.Overrun,
             "X4: then nothing sent, the on-board not ticked, the watchdog"
             & " served (sends" & Sends'Image & ", served" & Served'Image
             & ")");
   end Overruns_Beyond;

   procedure No_Or_Damaged_Image is
      Time_1     : constant EVC_Core.Time_Ms_T := EVC_Core.Time_Ms;
      Rejections : constant Natural := EVC_Config.Rejections;
   begin
      Power_Up (None);
      Check (Exec.State = Exec.No_Image and then Exec.Failed
             and then Exec.Image_Check = 0,
             "X1: no image: failed");
      Run (10);
      Check (Sends = 0 and then Served = 10
             and then EVC_Core.Time_Ms = Time_1,
             "X4: no image: nothing sent, the watchdog served (sends"
             & Sends'Image & ")");
      Power_Up (Damaged);
      Check (Exec.State = Exec.Image_Refused and then Exec.Failed
             and then EVC_Config.Rejections = Rejections + 1,
             "X1: a damaged image: refused, failed");
      Run (10);
      Check (Sends = 0 and then Served = 10,
             "X4: a damaged image: nothing sent, the watchdog served");
   end No_Or_Damaged_Image;

   procedure On_Board_Fails is
   begin
      Power_Up (Good);
      Run (5);
      Check (Exec.State = Exec.Running and then not EVC_Core.Failed
             and then EVC_Core.Cycle = 5 and then Commands = 5,
             "X1: a good image after a failure: a new start");
      Fail_Now := True;
      Run (1);
      Check (EVC_Core.Failed and then Exec.State = Exec.Running
             and then Exec.Failed and then Sends = 1 and then Commands = 1,
             "X5: the on-board failed in a cycle: its failure's records"
             & " sent (commands" & Commands'Image & ")");
      Run (10);
      Check (Sends = 0 and then Served = 10,
             "X5: then nothing sent, the loop going on (sends"
             & Sends'Image & ", served" & Served'Image & ")");
   end On_Board_Fails;

begin
   Nominal;
   Late_Cycle;
   Overruns_Beyond;
   No_Or_Damaged_Image;
   On_Board_Fails;
   Put_Line ("evc_executive_test:" & Checks'Image & " checks,"
             & Failures'Image & " failed");
   if Failures > 0 then
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
   end if;
end Evc_Executive_Test;
