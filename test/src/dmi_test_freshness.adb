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
   --  The DMI measures the time since the last speed state and nothing
   --  else (one clock source, the on-board's): the two boxes' clocks may
   --  drift apart without the picture being lost; silence still loses it
   --  at the limit, and the next speed state ends the loss
   ---------------------------------------------------------------------

   --  What a run of the on-board's frames against the DMI's ticks gave
   type Drift_Run is record
      --  the on-board's frame before which the picture was first lost
      Lost_At    : Natural := 0;
      --  the DMI's ticks that ended with the picture lost
      Lost_Ticks : Natural := 0;
   end record;

   --  A speed state of the on-board taken
   procedure Deliver is
   begin
      DMI_Core.Handle_Message (MSG_SPEED_STATE, Speed_Payload (80));
   end Deliver;

   --  One tick of the DMI's 100 ms, counted into R
   procedure Tick_DMI (R : in out Drift_Run; N : Natural) is
   begin
      DMI_Core.Tick (100);
      if DMI_Core.EVC_Link_Lost then
         R.Lost_Ticks := R.Lost_Ticks + 1;
         if R.Lost_At = 0 then
            R.Lost_At := N;
         end if;
      end if;
   end Tick_DMI;

   --  Frames of the on-board every 100 ms of its clock, Frames of them;
   --  between them the DMI's ticks of 100 ms of its own clock, which runs
   --  Ppm faster than the on-board's (slower when negative): its tick
   --  lasts 100 ms * 10**6 / (10**6 + Ppm) of the on-board's time
   function Run_Drift (Ppm : Integer; Frames : Positive) return Drift_Run
   is
      Tick_Us   : constant Long_Long_Integer :=
        100_000 * 1_000_000 / Long_Long_Integer (1_000_000 + Ppm);
      Next_Tick : Long_Long_Integer := Tick_Us;
      R         : Drift_Run;
   begin
      for N in 1 .. Frames loop
         while Next_Tick <= Long_Long_Integer (N) * 100_000 loop
            Tick_DMI (R, N);
            Next_Tick := Next_Tick + Tick_Us;
         end loop;
         Deliver;
      end loop;
      return R;
   end Run_Drift;

   procedure Start is
   begin
      DMI_Test_Support.Reset;
      External_EVC;
      General_Parameters.EVC_Link_Timeout_Ms := Limit;
      Send_Mode_Level (Mode => SDI.Mode_T'Pos (SDI.M_LS), Level => 4);
   end Start;

   procedure Scenario_Speed_Drift is
      Rates  : constant array (1 .. 4) of Integer :=
        (200, -200, 2_000, -2_000);
      R      : Drift_Run;
      Silent : Natural;
   begin
      for Ppm of Rates loop
         Start;
         R := Run_Drift (Ppm, 60_000);
         Check (R.Lost_Ticks = 0,
                "speed age: 60000 speed states every 100 ms of the "
                & "on-board's clock, the DMI's clock" & Ppm'Image
                & " ppm faster: never the failure picture (lost at frame"
                & R.Lost_At'Image & "," & R.Lost_Ticks'Image & " ticks)");

         --  then silence: the failure picture at the tick at which the
         --  last speed state is 1000 ms old (the 10th of 100 ms)
         Silent := 0;
         while Silent < 20 and then not DMI_Core.EVC_Link_Lost loop
            DMI_Core.Tick (100);
            Silent := Silent + 1;
         end loop;
         Check (Silent = Limit / 100 and then SDI.Mode = SDI.M_SF,
                "speed age: after the drift of" & Ppm'Image
                & " ppm, silence gives the failure picture at the tick of"
                & " 1000 ms, tick" & Silent'Image);

         --  the recovery: one speed state ends it
         Deliver;
         DMI_Core.Tick (100);
         Check (not DMI_Core.EVC_Link_Lost,
                "speed age: after the failure picture by silence (drift of"
                & Ppm'Image & " ppm), one speed state ends it");
      end loop;
      General_Parameters.EVC_Link_Timeout_Ms := 0;
      External_EVC (False);
      DMI_Test_Support.Reset;
   end Scenario_Speed_Drift;

end DMI_Test_Freshness;
