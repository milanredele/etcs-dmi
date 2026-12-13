--  ETCS on-board, host test of the board's executive
--  Board_Executive (ports/board) around the real EVC_Core on a simulated
--  board: a timer whose compare flag is set every period on a clock of
--  milliseconds; a watchdog with a time (Watchdog_Ms, a parameter of the
--  test: the chip's value comes with the board) that records when it is
--  served and after what in the step (the flag cleared, the inputs
--  taken and the work done, EVC_Core ticked, the outputs taken and sent)
--  and expires, its expiry the chip's reset, which the harness models
--  as a power-up: the double stopped, Start again; a storage with or
--  without an image; a transport that gives one TIU input a cycle and
--  takes the outputs; the work of a cycle costs simulated time, a hang
--  is a cycle whose work outlasts the watchdog. The main loop polls
--  Step; a poll that finds no flag lets a millisecond pass.
--  Checked, after the unit's header (X1 to X5):
--
--  1. the nominal run: N cycles, Tick called N times with the period,
--     a TIU command record sent and the watchdog served each cycle after
--     the cycle's work and Send, never expired;
--  2. the negative control: the service moved before the cycle's work
--     (the double serves when the flag is cleared, the executive's
--     service ignored) is seen out of order every cycle; the argument
--     --serve-early runs the whole test so, which then fails;
--  3. a late cycle (its work 2.5 periods): one overrun, the next Tick
--     the time elapsed, the on-board's time the wall's;
--  4. overruns beyond the bound: the state Overrun, not served from
--     that step on, the reset; the overload staying, the restarts loop;
--     the overload over, the on-board runs from its power-up, its first
--     outputs those of a start;
--  5. no image, a damaged image: not served, the restarts loop, nothing
--     ever sent; an image present again: the on-board runs from its
--     power-up, its first outputs those of a start;
--  6. the on-board failed in a cycle by the host's call: its failure's
--     records sent once, then nothing, served in every cycle, no reset;
--  7. a hang (in System Failure): not served, the reset, the restart,
--     System Failure forgotten (the limit named in the unit's header);
--  8. the on-board failed by its own path: a fault in Sleeping held,
--     System Failure at the Tick whose mode left Sleeping.

with Ada.Command_Line;
with Ada.Text_IO;     use Ada.Text_IO;
with Board_Executive;
with EVC_Bytes;
with EVC_Config;
with EVC_Core;
with EVC_DMI_Port;
with EVC_Modes;
with EVC_Outbox;
with EVC_Ports;
with EVC_Retained;
with Interfaces;      use Interfaces;

procedure Evc_Executive_Test is

   use type EVC_Core.Time_Ms_T;
   use type EVC_Core.Cycle_T;
   use type EVC_Modes.Mode_T;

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

   Watchdog_Ms : constant := 500;

   Wall         : Unsigned_32 := 1_000;
   Next_Compare : Unsigned_32 := 0;
   Flag_Bit     : Boolean := False;
   Period_Given : Natural := 0;
   Cleared_At   : Unsigned_32 := 0;

   --  The watchdog double: running from Start_Watchdog until the reset,
   --  expired when not served for more than Watchdog_Ms
   WD_Running   : Boolean := False;
   WD_Last      : Unsigned_32 := 0;
   Expired      : Boolean := False;
   Served       : Natural := 0;
   Late_Served  : Natural := 0;   -- served after the expiry: no effect
   Out_Of_Order : Natural := 0;   -- served before the step's work ended
   Unwatched    : Natural := 0;   -- an image read, the watchdog stopped
   Resets       : Natural := 0;
   Serve_Early  : Boolean := False;
   Early_Arg    : Boolean := False;

   --  What the current step has done when the watchdog is served
   Cleared_Step   : Boolean := False;
   Inputs_Done    : Boolean := False;
   Cycle_At_Clear : EVC_Core.Cycle_T := 0;
   Sends_At_Clear : Natural := 0;

   type Storage_T is (None, Good, Damaged);
   Storage : Storage_T := Good;

   Work_Ms     : Natural := 0;   -- the work of every cycle
   Late_Once   : Natural := 0;   -- the work of the next cycle only
   Fail_Now    : Boolean := False;
   Hang_Now    : Boolean := False;
   In_Signal   : EVC_Ports.TIU_Signal_T := EVC_Ports.Cab_A_Active;
   In_Value    : Boolean := False;
   Input_Ready : Boolean := False;
   Odometer_Too : Boolean := False;  -- a standstill sample after the TIU
   Odo_Ready   : Boolean := False;
   Isolate_Now : Boolean := False;   -- the driver's isolation, once
   Inputs_Left : Natural := 0;
   Sends, Commands : Natural := 0;
   --  the records of the takes, and those of them on the DMI port
   Records, DMI_Records : Natural := 0;
   Since_Start : Natural := 0;   -- sends since the last Start
   --  The first take after a Start, and that of the first power-up
   First_Take, Start_Take : EVC_Bytes.Byte_Array (1 .. 4_096) :=
     (others => 0);
   First_Last, Start_Last : Natural := 0;

   procedure Advance (Ms : Natural) is
   begin
      for I in 1 .. Ms loop
         Wall := Wall + 1;
         if Wall = Next_Compare then
            Flag_Bit := True;
            Next_Compare := Next_Compare + Unsigned_32 (Period_Given);
         end if;
         if WD_Running and then not Expired
           and then Wall - WD_Last > Watchdog_Ms
         then
            Expired := True;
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

   procedure Start_Watchdog is
   begin
      WD_Running := True;
      WD_Last := Wall;
   end Start_Watchdog;

   --  A service as the chip sees it: none after the expiry; in order when
   --  the step cleared the flag, took its inputs and did its work, ticked
   --  EVC_Core and sent the take (unless EVC_Core failed: then silent),
   --  the outbox left empty
   procedure Record_Service is
   begin
      if Expired then
         Late_Served := Late_Served + 1;
         return;
      end if;
      Served := Served + 1;
      WD_Last := Wall;
      if not (Cleared_Step and then Inputs_Done
              and then (EVC_Core.Cycle > Cycle_At_Clear
                        or else EVC_Core.Failed)
              and then (Sends > Sends_At_Clear or else EVC_Core.Failed)
              and then EVC_Outbox.Used = 0)
      then
         Out_Of_Order := Out_Of_Order + 1;
      end if;
      Cleared_Step := False;
   end Record_Service;

   --  The data kept over No Power: the host's two copies, both holding
   --  the installation's empty image (Install) and given back at every
   --  Start; when carried, the image of the power-up written after Start
   --  and that of every cycle served (the board's FRAM); the start a
   --  reset when the watchdog expired (Poll), a power-up after the power
   --  was off else
   Carry_Kept  : Boolean := False;
   Reset_Start : Boolean := False;
   Copies      : array (EVC_Retained.Slot_T) of EVC_Retained.Image_T :=
     (others => (others => 0));

   --  The board's installation: the empty image in both copies
   procedure Install is
   begin
      EVC_Retained.Installation_Image (Copies (EVC_Retained.First));
      Copies (EVC_Retained.Second) := Copies (EVC_Retained.First);
   end Install;

   procedure Write_Kept is
      Image : EVC_Retained.Image_T;
      Copy  : EVC_Retained.Copy_T;
   begin
      if Carry_Kept then
         EVC_Core.Take_Retained (Image, Copy);
         Copies (Copy) := Image;
      end if;
   end Write_Kept;

   function Start_Kind return EVC_Retained.Start_T is
     (if Reset_Start then EVC_Retained.Reset_With_Power
      else EVC_Retained.Power_Was_Off);

   procedure Serve_Watchdog is
   begin
      if not Serve_Early then
         Record_Service;
      end if;
      Write_Kept;
   end Serve_Watchdog;

   procedure Clear_Flag is
   begin
      Flag_Bit := False;
      Cleared_At := Wall;
      Input_Ready := True;
      Cleared_Step := True;
      Inputs_Done := False;
      Cycle_At_Clear := EVC_Core.Cycle;
      Sends_At_Clear := Sends;
      if Serve_Early then
         --  the negative control: the service moved before the work
         Record_Service;
      end if;
   end Clear_Flag;

   function Clock_Ms return Unsigned_32 is (Wall);

   procedure Read_Image (Image : out EVC_Bytes.Byte_Array;
                         Length : out Natural) is
      G : constant EVC_Config.Image_T :=
        EVC_Config.Encode (EVC_Config.Default);
   begin
      if not WD_Running then
         Unwatched := Unwatched + 1;
      end if;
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
      use type EVC_Retained.Copy_T;
      Used : EVC_Retained.Copy_T;
   begin
      EVC_Core.Give_Retained (Copies (EVC_Retained.First),
                              Copies (EVC_Retained.Second), Used);
      Restored := Used /= EVC_Retained.None;
   end Restore_Kept;

   --  One TIU input a cycle (the desk closed, no cab, or In_Signal), a
   --  standstill sample of the odometer when Odometer_Too, then
   --  the cycle's work: simulated time, the hang and the failure when
   --  asked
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
         --  the signal's number counts from 1 (EVC_Ports.To_TIU)
         Payload (Payload'First) :=
           EVC_Ports.TIU_Signal_T'Pos (In_Signal) + 1;
         Payload (Payload'First + 1) := Boolean'Pos (In_Value);
         Last := Payload'First + EVC_Ports.TIU_Length - 1;
         Odo_Ready := Odometer_Too;
      elsif Odo_Ready then
         --  every byte 0: at standstill, no speed, no cold movement data
         Odo_Ready := False;
         Port := EVC_Ports.Odometer;
         Last := Payload'First + EVC_Ports.Odometer_Length - 1;
         Got := True;
      elsif Isolate_Now then
         --  the driver's isolation, MSG_DRIVER_ACTION Isolate (20)
         Isolate_Now := False;
         Port := EVC_Ports.DMI;
         Payload (Payload'First .. Payload'First + 7) :=
           (EVC_DMI_Port.MSG_DRIVER_ACTION, 3, 0, 0, 0, 20, 0, 0);
         Last := Payload'First + 7;
         Got := True;
      else
         Advance (Work_Ms + Late_Once);
         Late_Once := 0;
         if Hang_Now then
            --  a cycle that does not complete within the watchdog's time
            Hang_Now := False;
            Advance (2 * Watchdog_Ms);
         end if;
         if Fail_Now then
            Fail_Now := False;
            EVC_Core.Enter_Failure;
         end if;
         Inputs_Done := True;
      end if;
   end Next_Input;

   --  The records of a take: the TIU command records counted, the first
   --  take after a Start kept
   procedure Send (Data : EVC_Bytes.Byte_Array) is
      Pos    : Natural := Data'First;
      Length : Natural;
   begin
      Sends := Sends + 1;
      if Since_Start = 0 then
         First_Last := Natural'Min (Data'Length, First_Take'Length);
         First_Take (1 .. First_Last) :=
           Data (Data'First .. Data'First + First_Last - 1);
      end if;
      Since_Start := Since_Start + 1;
      while Pos + 2 <= Data'Last loop
         Length := Natural (Data (Pos + 1)) + 256 * Natural (Data (Pos + 2));
         Records := Records + 1;
         if Data (Pos) = EVC_Ports.Port_T'Pos (EVC_Ports.DMI) then
            DMI_Records := DMI_Records + 1;
         end if;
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
      Start_Watchdog => Start_Watchdog,
      Serve_Watchdog => Serve_Watchdog,
      Read_Image     => Read_Image,
      Restore_Kept   => Restore_Kept,
      Start_Kind     => Start_Kind,
      Next_Input     => Next_Input,
      Send           => Send);

   use type Exec.State_T;

   --  A power-up of the board: Start, the first take to come counted
   procedure Do_Start is
   begin
      Since_Start := 0;
      First_Last := 0;
      Exec.Start;
      --  X1: the image of the power-up written before the first cycle
      if Exec.State = Exec.Running then
         Write_Kept;
      end if;
   end Do_Start;

   --  The first take after the last Start is that of the first power-up:
   --  byte for byte but one, the byte holding the count of refused
   --  images of the JRU's configuration record, 0 at the first power-up
   --  (EVC_Config.Rejections, counted since the program was loaded: the
   --  chip's reset clears it, the test's Start in the same process does
   --  not, and EVC_Core.Initialise keeps the installation's state)
   function Start_Outputs return Boolean is
      Differ : Natural := 0;
   begin
      if First_Last /= Start_Last or else First_Last = 0 then
         return False;
      end if;
      for K in 1 .. First_Last loop
         if First_Take (K) /= Start_Take (K) then
            Differ := Differ + 1;
            if Start_Take (K) /= 0 then
               return False;
            end if;
         end if;
      end loop;
      return Differ <= 1;
   end Start_Outputs;

   --  One poll of the main loop: an expired watchdog first resets the
   --  board (the double stopped, the transport emptied, Start again);
   --  Completed when the poll completed a cycle the watchdog saw end
   procedure Poll (Completed : out Boolean) is
      Before : constant Natural := Exec.Cycles;
   begin
      Completed := False;
      if Expired then
         Resets := Resets + 1;
         WD_Running := False;
         Expired := False;
         Input_Ready := False;
         Reset_Start := True;
         Do_Start;
         return;
      end if;
      Exec.Step;
      Completed := Exec.Cycles /= Before and then not Expired;
      if Exec.Cycles = Before then
         Advance (1);
      end if;
   end Poll;

   procedure Clear_Counts is
   begin
      Sends := 0;
      Commands := 0;
      Records := 0;
      DMI_Records := 0;
      Served := 0;
      Late_Served := 0;
      Out_Of_Order := 0;
      Resets := 0;
   end Clear_Counts;

   --  The main loop until N more cycles completed (a minute of the wall
   --  at most); the on-board's time after each kept in Times
   Times : array (1 .. 64) of EVC_Core.Time_Ms_T := (others => 0);

   procedure Run (N : Positive) is
      T0   : constant Unsigned_32 := Wall;
      Done : Natural := 0;
      Completed : Boolean;
   begin
      Clear_Counts;
      while Done < N and then Wall - T0 < 60_000 loop
         Poll (Completed);
         if Completed then
            Done := Done + 1;
            Check (Inputs_Left = 0 and then not Input_Ready,
                   "the cycle's inputs taken");
            if Done <= Times'Last then
               Times (Done) := EVC_Core.Time_Ms;
            end if;
         end if;
      end loop;
      Check (Done = N, "the cycles completed within a minute");
   end Run;

   --  The main loop for Ms of the wall, or until the state Stop_At
   procedure Run_Ms (Ms : Natural; Stop_At : Exec.State_T := Exec.Not_Started)
   is
      T0 : constant Unsigned_32 := Wall;
      Completed : Boolean;
   begin
      Clear_Counts;
      while Wall - T0 < Unsigned_32 (Ms)
        and then (Stop_At = Exec.Not_Started or else Exec.State /= Stop_At)
      loop
         Poll (Completed);
      end loop;
   end Run_Ms;

   --  A power-up after the power was off, or (Reset) a reset with the
   --  power on
   procedure Power_Up (S : Storage_T; Reset : Boolean := False) is
   begin
      Storage := S;
      Work_Ms := 0;
      Late_Once := 0;
      In_Signal := EVC_Ports.Cab_A_Active;
      In_Value := False;
      Reset_Start := Reset;
      Do_Start;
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
                      = EVC_Config.CRC_32 (Image (Image'First .. Image'Last - 4))
             and then WD_Running and then Unwatched = 0,
             "X1: a good image: running, the timer at the period, the"
             & " image's check kept, the watchdog started before the image"
             & " was read");
      Run (50);
      Start_Take := First_Take;
      Start_Last := First_Last;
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
      Check (Out_Of_Order = 0 and then Resets = 0 and then Late_Served = 0,
             "X3: each service after the cycle's work, Tick and Send of the"
             & " same step, the watchdog never expired (out of order"
             & Out_Of_Order'Image & ", resets" & Resets'Image & ")");
   end Nominal;

   procedure Early_Service_Control is
   begin
      Serve_Early := True;
      Run (5);
      Serve_Early := Early_Arg;
      Check (Out_Of_Order = 5 and then Served = 5,
             "control: a service moved before the cycle's work is seen out"
             & " of order every cycle (out of order" & Out_Of_Order'Image
             & " of" & Served'Image & ")");
   end Early_Service_Control;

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
             and then Served = 4 and then Commands = 4
             and then Out_Of_Order = 0 and then Resets = 0,
             "X2: the on-board's time is the wall's ("
             & EVC_Core.Time_Ms_T'Image (EVC_Core.Time_Ms - Time_0)
             & " ms against" & Unsigned_32'Image (Cleared_At - T0) & ")");
   end Late_Cycle;

   procedure Overruns_Beyond is
   begin
      Work_Ms := 150;
      Run (3);
      Check (Exec.State = Exec.Running and then Exec.Overruns_In_Row = 3
             and then Served = 3,
             "X3: three overruns in a row are within the bound, served");
      Run (1);
      Check (Exec.State = Exec.Overrun and then Exec.Failed
             and then Exec.Overruns_In_Row = 4 and then Served = 0
             and then Commands = 1,
             "X3: the fourth in a row is beyond it: the state Overrun, its"
             & " outputs sent, the step not served (served" & Served'Image
             & ")");
      Run_Ms (5_000);
      Check (Resets >= 3 and then Late_Served = 0 and then Out_Of_Order = 0
             and then Sends <= 4 * Resets and then Sends + 4 >= 4 * Resets
             and then EVC_Core.Time_Ms <= 1_000,
             "X4: the overload staying, the watchdog expires and the board"
             & " restarts, again and again, the on-board's time from its"
             & " power-up (resets" & Resets'Image & ", sends" & Sends'Image
             & ", on-board time" & EVC_Core.Time_Ms'Image & ")");
      Run_Ms (5_000, Stop_At => Exec.Overrun);
      Work_Ms := 0;
      Run_Ms (Watchdog_Ms + 150);
      Check (Resets = 1 and then Exec.State = Exec.Running
             and then Since_Start >= 1 and then Start_Outputs
             and then EVC_Core.Cycle = EVC_Core.Cycle_T (Since_Start),
             "X1: the overload over, the board restarted runs from its"
             & " power-up, its first outputs those of a start (resets"
             & Resets'Image & ", sends" & Since_Start'Image & ", cycles"
             & EVC_Core.Cycle'Image & ")");
      Run (20);
      Check (Resets = 0 and then Served = 20 and then Commands = 20
             and then Out_Of_Order = 0,
             "X2, X3: then served every cycle, no reset");
   end Overruns_Beyond;

   procedure No_Or_Damaged_Image is
      Rejections : Natural;
   begin
      Power_Up (None);
      Check (Exec.State = Exec.No_Image and then Exec.Failed
             and then Exec.Image_Check = 0,
             "X1: no image: failed");
      Run_Ms (3_000);
      Check (Sends = 0 and then Served = 0 and then Resets >= 5
             and then Exec.State = Exec.No_Image
             and then EVC_Core.Time_Ms = 0 and then Unwatched = 0,
             "X4: no image: nothing sent, the watchdog not served, the"
             & " board restarting, again and again (resets" & Resets'Image
             & ", sends" & Sends'Image & ")");
      Rejections := EVC_Config.Rejections;
      Storage := Damaged;
      Run_Ms (3_000);
      Check (Exec.State = Exec.Image_Refused and then Exec.Failed
             and then Resets >= 5
             and then EVC_Config.Rejections = Rejections + Resets,
             "X1: a damaged image: refused at every restart (resets"
             & Resets'Image & ")");
      Check (Sends = 0 and then Served = 0 and then Late_Served = 0,
             "X4: a damaged image: nothing sent, the watchdog not served");
      Storage := Good;
      Run_Ms (Watchdog_Ms + 150);
      Check (Resets = 1 and then Exec.State = Exec.Running
             and then Since_Start >= 1 and then Start_Outputs
             and then EVC_Core.Cycle = EVC_Core.Cycle_T (Since_Start),
             "X1: the image present again, the board restarted runs from"
             & " its power-up, its first outputs those of a start (resets"
             & Resets'Image & ", sends" & Since_Start'Image & ", cycles"
             & EVC_Core.Cycle'Image & ")");
      Run (10);
      Check (Resets = 0 and then Served = 10 and then Commands = 10,
             "X2, X3: then served every cycle, no reset");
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
             and then Exec.Failed and then Sends = 1 and then Commands = 1
             and then Served = 1 and then Out_Of_Order = 0,
             "X5: the on-board failed in a cycle: its failure's records"
             & " sent, served after them (commands" & Commands'Image & ")");
      Run (100);
      Check (Sends = 0 and then Served = 100 and then Resets = 0
             and then Late_Served = 0 and then Out_Of_Order = 0
             and then EVC_Core.Failed,
             "X5: then nothing sent, served every cycle, never reset: System"
             & " Failure held (sends" & Sends'Image & ", served"
             & Served'Image & ", resets" & Resets'Image & ")");
   end On_Board_Fails;

   --  X5 with the driver: the isolation given through the transport to
   --  a failed on-board in SF is taken (SUBSET-026 4.6.2: SF left to IS
   --  by [1]); the next cycle sends the entry into IS once (the TIU
   --  command record without a command, 4.4.3.1.1), then nothing, served
   procedure Isolated_In_Failure is
   begin
      Power_Up (Good);
      Run (3);
      Fail_Now := True;
      Run (1);
      Run (3);
      Check (EVC_Core.Failed and then EVC_Core.Mode = EVC_Modes.M_SF
             and then Sends = 0 and then Served = 3,
             "X5: failed in SF, silent");
      Isolate_Now := True;
      Run (1);
      Check (EVC_Core.Failed and then EVC_Core.Mode = EVC_Modes.M_IS
             and then Sends = 1 and then Commands = 1 and then Served = 1,
             "X5: the driver's isolation through the transport: IS (4.6.2 "
             & "SF to IS [1]), sent once (mode " & EVC_Core.Mode'Image
             & ", sends" & Sends'Image & ", commands" & Commands'Image & ")");
      Run (10);
      Check (Sends = 0 and then Served = 10 and then Resets = 0
             and then EVC_Core.Mode = EVC_Modes.M_IS,
             "X5: then IS, nothing sent, served every cycle");
      --  4.4.3.1.2, the user's decision of 2026-12-13: the isolation
      --  requested again, the mode told again, the one DMI record
      Isolate_Now := True;
      Run (1);
      Check (EVC_Core.Failed and then EVC_Core.Mode = EVC_Modes.M_IS
             and then Sends = 1 and then Records = 1 and then DMI_Records = 1
             and then Commands = 0 and then Served = 1,
             "X5: the isolation requested again through the transport: "
             & "the mode told again, one DMI record, nothing else (records"
             & Records'Image & ", DMI" & DMI_Records'Image & ")");
      Run (3);
      Check (Sends = 0 and then Served = 3 and then Resets = 0,
             "X5: then silent again, served every cycle");
   end Isolated_In_Failure;

   --  X1 with the mark of Isolation: a hang in IS, the kept image
   --  carried; the reset (the chip's reset cause, not a power-on) comes
   --  up in IS (SUBSET-026 4.6.2: IS left to NP by [29] only; the user's
   --  decision of 2026-12-12), its cycles in IS, no brake commanded; the
   --  same out of SF isolated by the driver: IS, not SF. Control: the
   --  power cut and back: a new start, not IS
   procedure Reset_In_Isolation is
   begin
      Carry_Kept := True;
      Power_Up (Good);
      Run (2);
      Isolate_Now := True;
      Run (2);
      Check (EVC_Core.Mode = EVC_Modes.M_IS and then not EVC_Core.Failed,
             "X2: the driver's isolation: IS");
      Hang_Now := True;
      Run_Ms (2 * Watchdog_Ms + 250);
      Run (3);
      Check (Exec.State = Exec.Running and then not EVC_Core.Failed
             and then EVC_Core.Mode = EVC_Modes.M_IS and then Commands = 3
             and then not EVC_Core.Brake_Commands.EB,
             "X1: a hang in IS restarts the on-board in IS (4.6.2), its "
             & "cycles without a brake command (mode "
             & EVC_Core.Mode'Image & ", commands" & Commands'Image & ")");
      Power_Up (Good);
      Run (3);
      Fail_Now := True;
      Run (1);
      Isolate_Now := True;
      Run (2);
      Hang_Now := True;
      Run_Ms (2 * Watchdog_Ms + 250);
      Check (Resets = 1 and then not EVC_Core.Failed
             and then EVC_Core.Mode = EVC_Modes.M_IS,
             "X1: isolated out of SF, a hang: IS, not SF (mode "
             & EVC_Core.Mode'Image & ")");
      Power_Up (Good);
      Run (3);
      Check (not EVC_Core.Failed and then EVC_Core.Mode /= EVC_Modes.M_IS,
             "4.6.2 [29]: the power cut and back, Isolation left (mode "
             & EVC_Core.Mode'Image & ")");
      Carry_Kept := False;
   end Reset_In_Isolation;

   --  A hang in System Failure, the kept image carried: the reset (the
   --  chip's reset cause, not a power-on) comes up in System Failure from
   --  the mark of the image (SUBSET-026 4.6.2: SF left to NP by [29] or
   --  to IS only), the emergency brake for the failure sent once
   --  (4.4.5.1.2), then served and silent. Control: the power cut and
   --  back, the same hang restarts the on-board from its power-up
   procedure Hang_In_Failure is
   begin
      Carry_Kept := True;
      Run (2);
      Check (EVC_Core.Failed and then Sends = 0 and then Served = 2,
             "X5: the images of the failed on-board written");
      Hang_Now := True;
      Run_Ms (2 * Watchdog_Ms + 250);
      Check (Resets = 1 and then Late_Served = 1 and then Out_Of_Order = 0,
             "X3: a hang: the watchdog expired before the cycle's end, the"
             & " board restarted (resets" & Resets'Image & ", late"
             & Late_Served'Image & ")");
      Check (Exec.State = Exec.Running and then EVC_Core.Failed
             and then EVC_Core.Mode = EVC_Modes.M_SF
             and then Since_Start = 1 and then Commands = 1,
             "4.6.2: a hang in System Failure restarts the on-board in"
             & " System Failure, its emergency brake sent once (state "
             & Exec.State'Image & ", failed " & EVC_Core.Failed'Image
             & ", sends" & Since_Start'Image & ", commands"
             & Commands'Image & ")");
      Run (20);
      Check (Sends = 0 and then Served = 20 and then Resets = 0
             and then EVC_Core.Failed,
             "X5: then nothing sent, served every cycle, never reset");
      Power_Up (Good);
      Run (5);
      Check (Exec.State = Exec.Running and then not EVC_Core.Failed
             and then EVC_Core.Mode /= EVC_Modes.M_SF and then Commands = 5,
             "4.6.2 [29]: the power cut and back, System Failure left (mode "
             & EVC_Core.Mode'Image & ")");
      Hang_Now := True;
      Run_Ms (2 * Watchdog_Ms + 250);
      Check (Resets = 1 and then Exec.State = Exec.Running
             and then not EVC_Core.Failed and then Since_Start >= 1,
             "X3: the same hang after the power-off: the restart from the"
             & " power-up, not failed (resets" & Resets'Image & ", failed "
             & EVC_Core.Failed'Image & ")");
      Carry_Kept := False;
   end Hang_In_Failure;

   --  X1: a reset with the power on whose store holds no valid image
   --  means damage (the installation wrote an empty image into both
   --  copies): System Failure, the emergency brake sent once, then
   --  silent and served, held over a further reset by the mark of the
   --  image written at the start; the power cut and back: not failed.
   --  Controls: the same damaged store after the power was off, a new
   --  on-board; a reset with the installation's empty image, a new
   --  on-board, not SF
   procedure No_Valid_Image_At_Reset is
   begin
      Carry_Kept := True;
      Install;
      for C in EVC_Retained.Slot_T loop
         Copies (C) (20) := Copies (C) (20) xor 1;
      end loop;
      Power_Up (Good, Reset => True);
      Check (Exec.State = Exec.Running and then EVC_Core.Failed
             and then EVC_Core.Mode = EVC_Modes.M_SF,
             "X1: a reset with no valid kept image: System Failure (state "
             & Exec.State'Image & ", mode " & EVC_Core.Mode'Image & ")");
      Run (5);
      Check (Sends = 1 and then Commands = 1 and then Served = 5
             and then EVC_Core.Failed,
             "X5: its emergency brake sent once, then silent, served (sends"
             & Sends'Image & ", commands" & Commands'Image & ")");
      Power_Up (Good, Reset => True);
      Check (EVC_Core.Failed and then EVC_Core.Mode = EVC_Modes.M_SF,
             "X1: a further reset: still System Failure (the mark)");
      Power_Up (Good);
      Run (3);
      Check (not EVC_Core.Failed and then EVC_Core.Mode = EVC_Modes.M_SB,
             "4.6.2 [29]: the power cut and back, a new on-board (mode "
             & EVC_Core.Mode'Image & ")");
      --  the damaged store after the power was off: System Failure
      --  once, then a new on-board at the next power cycle
      for C in EVC_Retained.Slot_T loop
         Copies (C) (20) := Copies (C) (20) xor 1;
      end loop;
      Power_Up (Good);
      Check (Exec.State = Exec.Running and then EVC_Core.Failed
             and then EVC_Core.Mode = EVC_Modes.M_SF,
             "X1: no valid kept image after the power was off: System "
             & "Failure (mode " & EVC_Core.Mode'Image & ")");
      Run (5);
      Check (Sends = 1 and then Commands = 1 and then Served = 5
             and then EVC_Core.Failed,
             "X5: its emergency brake sent once, then silent, served (sends"
             & Sends'Image & ", commands" & Commands'Image & ")");
      Power_Up (Good);
      Run (3);
      Check (not EVC_Core.Failed and then EVC_Core.Mode = EVC_Modes.M_SB
             and then Unsigned_16 (EVC_Core.Language) = 0,
             "X1: the next power cycle: a new on-board (mode "
             & EVC_Core.Mode'Image & ")");
      --  a board never installed (its copies never written): System
      --  Failure at its first power-up, a new on-board at its second
      Copies := (others => (others => 0));
      Power_Up (Good);
      Check (EVC_Core.Failed and then EVC_Core.Mode = EVC_Modes.M_SF,
             "X1: a board not installed, its first power-up: System "
             & "Failure (mode " & EVC_Core.Mode'Image & ")");
      Power_Up (Good);
      Run (3);
      Check (not EVC_Core.Failed and then EVC_Core.Mode = EVC_Modes.M_SB,
             "X1: its second power-up: a new on-board (mode "
             & EVC_Core.Mode'Image & ")");
      --  the installation's empty image at a reset
      Install;
      declare
         K  : EVC_Retained.Kept_T;
         OK : Boolean;
      begin
         EVC_Retained.Decode (Copies (EVC_Retained.First), K, OK);
         Check (OK and then EVC_Retained.Valid (Copies (EVC_Retained.First))
                and then not K.Saved
                and then EVC_Retained."=" (K.Mark, EVC_Retained.No_Mark)
                and then EVC_Retained.Counter_Of
                           (Copies (EVC_Retained.First)) = 0,
                "the installation's image: valid, nothing saved, no mark");
      end;
      Power_Up (Good, Reset => True);
      Check (Exec.State = Exec.Running and then not EVC_Core.Failed
             and then EVC_Core.Mode = EVC_Modes.M_NP,
             "X1: a reset with the installation's empty image: a new "
             & "on-board, not SF (mode " & EVC_Core.Mode'Image & ")");
      Run (3);
      Check (not EVC_Core.Failed and then EVC_Core.Mode = EVC_Modes.M_SB,
             "X1: then Stand By");
      Carry_Kept := False;
      Install;
   end No_Valid_Image_At_Reset;

   procedure Fails_Leaving_Sleeping is
   begin
      Power_Up (Good);
      In_Signal := EVC_Ports.Sleeping_Requested;
      In_Value := True;
      Odometer_Too := True;
      Run (5);
      Check (EVC_Core.Mode = EVC_Modes.M_SL,
             "the sleeping input: the on-board in Sleeping (mode "
             & EVC_Core.Mode'Image & ")");
      Fail_Now := True;
      Run (3);
      Check (EVC_Core.Fault_Memorised and then not EVC_Core.Failed
             and then EVC_Core.Mode = EVC_Modes.M_SL
             and then Served = 3 and then Commands = 3,
             "4.4.6.1.6: a fault in Sleeping memorised, the on-board going"
             & " on, served");
      In_Value := False;
      Run (1);
      Check (EVC_Core.Failed and then Sends = 1 and then Served = 1
             and then Out_Of_Order = 0,
             "X5: System Failure at the Tick whose mode left Sleeping, its"
             & " records sent, served after them (mode "
             & EVC_Core.Mode'Image & ")");
      Run (20);
      Check (Sends = 0 and then Served = 20 and then Resets = 0,
             "X5: then nothing sent, served every cycle, never reset");
   end Fails_Leaving_Sleeping;

begin
   Early_Arg := Ada.Command_Line.Argument_Count > 0
     and then Ada.Command_Line.Argument (1) = "--serve-early";
   Serve_Early := Early_Arg;
   Install;
   Nominal;
   Early_Service_Control;
   Late_Cycle;
   Overruns_Beyond;
   No_Or_Damaged_Image;
   On_Board_Fails;
   Hang_In_Failure;
   Isolated_In_Failure;
   Reset_In_Isolation;
   No_Valid_Image_At_Reset;
   Fails_Leaving_Sleeping;
   Put_Line ("evc_executive_test:" & Checks'Image & " checks,"
             & Failures'Image & " failed");
   if Failures > 0 then
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
   end if;
end Evc_Executive_Test;
