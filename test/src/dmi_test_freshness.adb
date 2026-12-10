--  ETCS DMI
--  The age of the speed shown: scenarios.

with Ada.Streams;      use Ada.Streams;
with DMI_Core;
with DMI_Protocol;     use DMI_Protocol;
with DMI_Test_Support;
with General_Parameters;
with Interfaces;       use Interfaces;
with Supplementary_Driving_Info;
with Test_Support;     use Test_Support;

package body DMI_Test_Freshness is

   package SDI renames Supplementary_Driving_Info;
   use type SDI.Mode_T;

   Limit : constant := 1000;

   --  The speed state's payload with the train speed V (km/h)
   function Speed_Payload (V : Unsigned_16) return Stream_Element_Array is
      Result : Stream_Element_Array (1 .. Speed_State_Length);
      Offset : Stream_Element_Offset := Result'First;
   begin
      Put_U16 (Result, Offset, V);
      for K in 1 .. 5 loop
         Put_U16 (Result, Offset, 120);
      end loop;
      Put_U32 (Result, Offset, 0);
      Put_U8 (Result, Offset, 0);
      Put_U8 (Result, Offset, 1);
      Put_U8 (Result, Offset, 0);
      Put_U8 (Result, Offset, 0);
      Put_U8 (Result, Offset, 0);
      return Result;
   end Speed_Payload;

   procedure Send_LS_80 is
   begin
      Send_Speed_State (V_Cur => 80, V_Perm => 0, V_Target => 0,
                        V_Release => 0, V_Sbi => 0, V_Wsl => 0,
                        D_Target => 0, Monitoring => 0, Dial_Range => 1,
                        Vrelease_Exists => False);
   end Send_LS_80;

   ---------------------------------------------------------------------
   --  B9935: the silence of the speed state alone gives the failure
   --  picture, whatever else arrives (4.4.19.3.2: in LS the driver keeps
   --  the line-side limits by the speed shown, 4.7.2 LS column)
   ---------------------------------------------------------------------

   procedure Scenario_Speed_Silence is
      Lost_At : Natural := 0;
   begin
      DMI_Test_Support.Reset;
      External_EVC;
      General_Parameters.EVC_Link_Timeout_Ms := Limit;
      Send_Mode_Level (Mode => SDI.Mode_T'Pos (SDI.M_LS), Level => 4);
      Send_LS_80;
      --  then MSG_STATUS every 500 ms and no speed state, for 5 s
      for Ms in 1 .. 100 loop
         if Ms mod 10 = 0 then
            Send_Status;
         end if;
         DMI_Core.Tick (50);
         if Lost_At = 0 and then DMI_Core.EVC_Link_Lost then
            Lost_At := Ms * 50;
         end if;
      end loop;
      Check (Lost_At = Limit and then SDI.Mode = SDI.M_SF,
             "speed age: LS at 80 km/h, then MSG_STATUS every 500 ms and no "
             & "speed state: the failure picture at" & Lost_At'Image
             & " ms (the limit, 1000 ms)");

      --  the recovery: a message other than the speed keeps the failure
      --  picture, a speed state ends it
      Send_Mode_Level (Mode => SDI.Mode_T'Pos (SDI.M_LS), Level => 4);
      Send_Status;
      DMI_Core.Tick (50);
      Check (DMI_Core.EVC_Link_Lost and then SDI.Mode = SDI.M_SF,
             "speed age: the failure picture kept while other messages "
             & "arrive");
      Send_LS_80;
      DMI_Core.Tick (50);
      Send_Mode_Level (Mode => SDI.Mode_T'Pos (SDI.M_LS), Level => 4);
      DMI_Core.Tick (50);
      Check (not DMI_Core.EVC_Link_Lost and then SDI.Mode = SDI.M_LS,
             "speed age: a speed state ends the failure picture, the next "
             & "messages rebuild the picture");

      --  the control: speed states every 100 ms keep the picture
      Lost_At := 0;
      for Ms in 1 .. 200 loop
         if Ms mod 2 = 0 then
            Send_LS_80;
         end if;
         if Ms mod 10 = 0 then
            Send_Status;
         end if;
         DMI_Core.Tick (50);
         if DMI_Core.EVC_Link_Lost then
            Lost_At := Ms;
         end if;
      end loop;
      Check (Lost_At = 0 and then SDI.Mode = SDI.M_LS,
             "speed age: speed states every 100 ms keep the picture (10 s)");
      General_Parameters.EVC_Link_Timeout_Ms := 0;
      External_EVC (False);
      DMI_Test_Support.Reset;
   end Scenario_Speed_Silence;

   ---------------------------------------------------------------------
   --  B9937: the on-board's time in the frame; the DMI aligns its clock
   --  at the frames that arrive soonest and counts a speed state older
   --  than the limit by that alignment as not received
   ---------------------------------------------------------------------

   --  Cycles of 100 ms of the DMI: a speed state each, made at the
   --  on-board's time Board_Ms (Cycle) and received now; the cycle
   --  (from 1) at which the failure picture came, 0 if none
   type Board_Clock is access function (Cycle : Natural) return Unsigned_32;

   function Run (Cycles   : Natural;
                 Board_Ms : Board_Clock;
                 From     : Positive := 1) return Natural is
   begin
      for Cycle in From .. From + Cycles - 1 loop
         DMI_Core.Handle_Timed_Message
           (MSG_SPEED_STATE, Speed_Payload (80), Board_Ms (Cycle));
         DMI_Core.Tick (100);
         if DMI_Core.EVC_Link_Lost then
            return Cycle;
         end if;
      end loop;
      return 0;
   end Run;

   --  The on-board's clock 5000 ms ahead of the DMI's (an arbitrary
   --  offset), its frames delayed by 300 ms on the way
   function Constant_300 (Cycle : Natural) return Unsigned_32 is
     (Unsigned_32 (5_000 + Cycle * 100 - 300));

   --  The same, the delay growing by 100 ms a second from the 600th
   --  cycle on (one ms a cycle)
   function Growing (Cycle : Natural) return Unsigned_32 is
     (Unsigned_32 (5_000 + Cycle * 100 - 300
                   - (if Cycle > 600 then (Cycle - 600) * 10 else 0)));

   --  The on-board's clock 200 ppm slower than the DMI's (both within
   --  100 ppm of the true time: an assumption), no delay
   function Drift_200 (Cycle : Natural) return Unsigned_32 is
     (Unsigned_32 (5_000 + Cycle * 100 - (Cycle * 100) / 5_000));

   --  The on-board restarted at the 300th cycle: its clock from 0 again
   function Restarted (Cycle : Natural) return Unsigned_32 is
     (if Cycle < 300 then Constant_300 (Cycle)
      else Unsigned_32 ((Cycle - 300) * 100));

   procedure Start is
   begin
      DMI_Test_Support.Reset;
      External_EVC;
      DMI_Core.Link_Restarted;
      General_Parameters.EVC_Link_Timeout_Ms := Limit;
      Send_Mode_Level (Mode => SDI.Mode_T'Pos (SDI.M_LS), Level => 4);
   end Start;

   procedure Scenario_Speed_Age is
      Lost : Natural;
   begin
      Start;
      Lost := Run (600, Constant_300'Access);
      Check (Lost = 0 and then SDI.Mode = SDI.M_LS,
             "speed age: a constant delay of 300 ms keeps the picture (60 s)");

      Start;
      Lost := Run (1_200, Growing'Access);
      --  the speed shown is 1000 ms old 100 ms after one received 900 ms
      --  late: the 90th cycle of the growth
      Check (Lost in 600 + 89 .. 600 + 91,
             "speed age: a delay growing by 100 ms a second gives the "
             & "failure picture when the speed is 1000 ms older than the "
             & "soonest frames, cycle" & Lost'Image & " (the growth from 600)");

      --  drift: the DMI's clock runs 200 ppm faster than the on-board's;
      --  the soonest frame stays the first, the apparent age grows by
      --  0.2 ms a second: 720 ms in an hour; with a speed state every
      --  100 ms the limit at 900 ms of drift, 4500 s
      Start;
      Lost := Run (36_000, Drift_200'Access);
      Check (Lost = 0,
             "speed age: a drift of 200 ppm not caught within an hour");
      Lost := Run (20_000, Drift_200'Access, From => 36_001);
      Check (Lost in 44_990 .. 45_010,
             "speed age: a drift of 200 ppm alone looks like the limit after"
             & Natural'Image (Lost / 10) & " s");

      --  the restart: the alignment starts again with the new epoch
      Start;
      Lost := Run (299, Restarted'Access);
      DMI_Core.Link_Restarted;
      Lost := Lost + Run (300, Restarted'Access, From => 300);
      Check (Lost = 0,
             "speed age: after the on-board's restart (its clock from 0) the "
             & "alignment starts again, the picture kept");
      Start;
      Lost := Run (299, Restarted'Access);
      Lost := Lost + Run (300, Restarted'Access, From => 300);
      Check (Lost in 300 .. 311,
             "speed age: the same clock jump without the restart told "
             & "counts the speed as old (control)");
      General_Parameters.EVC_Link_Timeout_Ms := 0;
      External_EVC (False);
      DMI_Test_Support.Reset;
   end Scenario_Speed_Age;

end DMI_Test_Freshness;
