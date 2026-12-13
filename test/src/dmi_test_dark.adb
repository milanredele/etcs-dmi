--  ETCS DMI
--  The dark screen of a DMI whose cab is not active: scenarios.

with Ada.Streams;     use Ada.Streams;
with DMI_Core;
with DMI_Planning;
with DMI_Text_Messages;
with DMI_Protocol;    use DMI_Protocol;
with DMI_Test_Support;
with DMI_Windows;
with Display.Screen.Files;
with General_Parameters;
with Interfaces;      use Interfaces;
with Supplementary_Driving_Info;
with Test_Support;    use Test_Support;

package body DMI_Test_Dark is

   package SDI renames Supplementary_Driving_Info;

   --  A speed state of V km/h, the on-board in FS
   procedure Speed (V : Unsigned_16) is
      Payload : Stream_Element_Array (1 .. Speed_State_Length);
      Offset  : Stream_Element_Offset := Payload'First;
   begin
      Put_U16 (Payload, Offset, V);
      for K in 1 .. 5 loop
         Put_U16 (Payload, Offset, 120);
      end loop;
      Put_U32 (Payload, Offset, 0);
      Put_U8 (Payload, Offset, 0);
      Put_U8 (Payload, Offset, 1);
      Put_U8 (Payload, Offset, 0);
      Put_U8 (Payload, Offset, 0);
      Put_U8 (Payload, Offset, 0);
      DMI_Core.Handle_Message (MSG_SPEED_STATE, Payload);
   end Speed;

   procedure Desk (Input, Pressed : Unsigned_8) is
   begin
      DMI_Core.Handle_Message
        (MSG_DESK_INPUT, (Stream_Element (Input), Stream_Element (Pressed)));
   end Desk;

   --  The messages of type T in the DMI's outbox (emptied)
   function Queued (T : Msg_Type_T) return Natural is
      Box  : Stream_Element_Array (1 .. 8192);
      Last : Stream_Element_Offset;
      At_F : Stream_Element_Offset := Box'First;
      N    : Natural := 0;
   begin
      DMI_Core.Take_Outbox (Box, Last, With_Sounds => False);
      while At_F + Header_Length - 1 <= Last loop
         if Box (At_F) = Stream_Element (T) then
            N := N + 1;
         end if;
         At_F := At_F + Header_Length
           + Stream_Element_Offset (Box (At_F + 1))
           + 256 * Stream_Element_Offset (Box (At_F + 2));
      end loop;
      return N;
   end Queued;

   None : constant Stream_Element_Array (1 .. 0) := (others => 0);

   --  The dark screen as the on-board's host sends it every cycle, with
   --  the flag of an isolated on-board when Isolated
   procedure Dark (Isolated : Boolean := False) is
   begin
      if Isolated then
         DMI_Core.Handle_Message (MSG_DARK_SCREEN,
                                  (1 => Dark_Screen_Isolated));
      else
         DMI_Core.Handle_Message (MSG_DARK_SCREEN, None);
      end if;
   end Dark;

   --  N steps of 50 ms, the dark screen every second step (a cycle of
   --  100 ms), flagged isolated when Isolated; Lit: the steps after
   --  which the screen was not dark
   procedure Refreshed (N        : Natural;
                        Lit      : out Natural;
                        Isolated : Boolean := False) is
   begin
      Lit := 0;
      for K in 1 .. N loop
         if K mod 2 = 0 then
            Dark (Isolated);
         end if;
         Step;
         if not DMI_Core.Dark_Screen or else DMI_Core.EVC_Link_Lost then
            Lit := Lit + 1;
         end if;
      end loop;
   end Refreshed;

   --  The steps of silence before the failure picture, at most Max
   function Steps_To_Lost (Max : Natural) return Natural is
   begin
      for K in 1 .. Max loop
         Step;
         if DMI_Core.EVC_Link_Lost then
            return K;
         end if;
      end loop;
      return Max + 1;
   end Steps_To_Lost;

   procedure Scenario_Dark_Screen is
      Lit : Natural;
   begin
      DMI_Test_Support.Reset;
      General_Parameters.EVC_Link_Timeout_Ms :=
        DMI_Test_Support.Shipped_Link_Timeout_Ms;
      Speed (40);
      Step;
      Drain_Sounds;
      Drain_Outbox;
      DMI_Core.Handle_Message (MSG_DARK_SCREEN, (1 => 0));
      Check (not DMI_Core.Dark_Screen,
             "dark: a dark screen message of another length ignored");
      Dark;
      Step;
      Check (DMI_Core.Dark_Screen and then not DMI_Core.EVC_Link_Lost,
             "dark: the cab not active: the dark screen");
      Check_Frame ("dark_screen");
      --  a touch on the main button and the Settings key: nothing
      Pointer_Down (580, 60);
      Pointer_Up (580, 60);
      Desk (DESK_SETTINGS, 1);
      Desk (DESK_SETTINGS, 0);
      Step;
      Check (Queued (MSG_DRIVER_ACTION) = 0 and then not DMI_Windows.Is_Open
             and then DMI_Core.Dark_Screen,
             "dark: no touch and no Settings key taken, still dark");
      --  ten seconds refreshed every cycle: no failure picture, no sound
      Refreshed (200, Lit);
      Check (Lit = 0,
             "dark: ten seconds refreshed every cycle, dark throughout, no"
             & " failure picture (steps lit" & Lit'Image & ")");
      Expect_No_Sound ("dark: no sound");
      Check_Frame ("dark_screen");
      --  the isolation key stays (SUBSET-026 4.4.7.1.4, 4.4.13.1.6) and
      --  does not end the dark screen
      Desk (DESK_ISOLATION, 1);
      Check (DMI_Core.Dark_Screen,
             "dark: the isolation key down, still dark");
      Refreshed (41, Lit);
      Desk (DESK_ISOLATION, 0);
      Check (DMI_Core.Dark_Screen and then Lit = 0,
             "dark: the isolation key up, still dark");
      Check (Queued (MSG_DRIVER_ACTION) = 1,
             "dark: the isolation key held 2 s still taken");
      --  messages of the on-board that are not of the picture: a second
      --  dark screen, the on-board's hello, a type the DMI does not take
      --  (the simulator's desk) and one no message has: still dark, the
      --  picture not asked for; each checked alone, after a dark screen
      Dark;
      Check (DMI_Core.Dark_Screen, "dark: a second dark screen, still dark");
      DMI_Core.Handle_Message (MSG_DMI_HELLO, None);
      Check (DMI_Core.Dark_Screen,
             "dark: the on-board's hello (MSG_DMI_HELLO), still dark");
      Dark;
      DMI_Core.Handle_Message (MSG_DESK, (0, 0));
      Check (DMI_Core.Dark_Screen, "dark: MSG_DESK, still dark");
      Dark;
      DMI_Core.Handle_Message (16#7F#, None);
      Check (DMI_Core.Dark_Screen and then Queued (MSG_DMI_HELLO) = 0,
             "dark: a type no message has, still dark; the picture not"
             & " asked for");
      --  the cab becomes active: a message of the picture ends it
      Speed (0);
      Check (not DMI_Core.Dark_Screen and then Queued (MSG_DMI_HELLO) = 1,
             "dark: a speed state ends the dark screen, the whole picture "
             & "asked for");
      General_Parameters.EVC_Link_Timeout_Ms := 0;
   end Scenario_Dark_Screen;

   procedure Scenario_Dark_Refreshed is
      Lit : Natural;
   begin
      DMI_Test_Support.Reset;
      General_Parameters.EVC_Link_Timeout_Ms :=
        DMI_Test_Support.Shipped_Link_Timeout_Ms;
      Dark;
      Refreshed (100, Lit);
      Check (Lit = 0 and then DMI_Core.Dark_Screen,
             "dark refreshed: a dark screen every cycle for five seconds,"
             & " dark throughout (steps lit" & Lit'Image & ")");
      Check_Frame ("dark_screen");
      General_Parameters.EVC_Link_Timeout_Ms := 0;
   end Scenario_Dark_Refreshed;

   procedure Scenario_Dark_Silence is
      Lost_After : Natural;
      Lit        : Natural;
   begin
      DMI_Test_Support.Reset;
      General_Parameters.EVC_Link_Timeout_Ms :=
        DMI_Test_Support.Shipped_Link_Timeout_Ms;
      Speed (40);
      Step;
      Drain_Sounds;
      Drain_Outbox;
      Dark;
      --  the silence since the last dark screen: 19 steps (950 ms)
      --  dark, the failure picture at the 20th (1000 ms)
      Lost_After := Steps_To_Lost (40);
      Check (Lost_After = 20 and then not DMI_Core.Dark_Screen,
             "dark silence: the failure picture after" & Lost_After'Image
             & " steps of 50 ms without a dark screen (20: the bound,"
             & " 1000 ms), no longer dark");
      Check_Frame ("evc_link_lost");
      --  what the failure picture offers: the isolation key as dark
      Desk (DESK_ISOLATION, 1);
      for K in 1 .. 41 loop
         Step;
      end loop;
      Desk (DESK_ISOLATION, 0);
      Check (Queued (MSG_DRIVER_ACTION) = 1,
             "dark silence: the isolation key taken on the failure picture");
      --  and what a lost picture's failure picture offers: no driver's
      --  action from a touch on the main button, the Settings window (the
      --  DMI's own: brightness, volume) by the desk key
      Pointer_Down (580, 60);
      Pointer_Up (580, 60);
      Step;
      Check (Queued (MSG_DRIVER_ACTION) = 0,
             "dark silence: a touch on the failure picture sends nothing");
      Desk (DESK_SETTINGS, 1);
      Desk (DESK_SETTINGS, 0);
      Step;
      Check (DMI_Windows.Is_Open,
             "dark silence: the Settings key opens the Settings window, as"
             & " on a lost picture's failure picture");
      --  a dark screen after it: dark again, the silence counted anew
      Dark;
      Step;
      Check (DMI_Core.Dark_Screen and then not DMI_Core.EVC_Link_Lost,
             "dark silence: a dark screen ends the failure picture, dark");
      Check_Frame ("dark_screen");
      Refreshed (60, Lit);
      Check (Lit = 0, "dark silence: then refreshed, dark throughout");
      --  the control: the picture's own silence as before, the failure
      --  picture 1000 ms after the last speed state
      Speed (0);
      Lost_After := Steps_To_Lost (40);
      Check (not DMI_Core.Dark_Screen and then Lost_After = 20,
             "dark silence: control, a speed state ends the dark screen,"
             & " the failure picture after" & Lost_After'Image
             & " steps of its silence");
      General_Parameters.EVC_Link_Timeout_Ms := 0;
   end Scenario_Dark_Silence;

   procedure Scenario_Shipped_Bound is
   begin
      Check (DMI_Test_Support.Shipped_Link_Timeout_Ms = 1000,
             "link bound: General_Parameters.EVC_Link_Timeout_Ms as shipped"
             & DMI_Test_Support.Shipped_Link_Timeout_Ms'Image
             & " ms, the user's 1000 ms");
   end Scenario_Shipped_Bound;

   procedure Scenario_Silence_From_Start is
      Bound : constant Natural := DMI_Test_Support.Shipped_Link_Timeout_Ms;
      Steps : constant Natural := Bound / 50;
      Lost_After : Natural;
      Heard      : Natural;

      --  The on-board in FS, level 1, one cycle: its mode, its speed
      procedure FS_Cycle is
      begin
         Send_Mode_Level (Mode => 2, Level => 4);
         Send_Speed_State (V_Cur => 40, V_Perm => 120, V_Target => 0,
                           V_Release => 0, V_Sbi => 135, V_Wsl => 125,
                           D_Target => 0, Monitoring => 0, Dial_Range => 1,
                           Vrelease_Exists => False);
         Drain_Sounds;
         Step;
      end FS_Cycle;
   begin
      --  the reference: a DMI that hears the on-board at its start
      DMI_Test_Support.Reset;
      General_Parameters.EVC_Link_Timeout_Ms := Bound;
      FS_Cycle;
      FS_Cycle;
      declare
         Picture : constant String := Display.Screen.Files.Digest;
      begin
         --  a DMI that never hears the on-board: the failure picture at
         --  the bound, counted from its start, and not before
         DMI_Test_Support.Reset;
         General_Parameters.EVC_Link_Timeout_Ms := Bound;
         Drain_Outbox;
         Lost_After := Steps_To_Lost (2 * Steps);
         Check (Lost_After = Steps,
                "start: the on-board never heard, the failure picture after"
                & Lost_After'Image & " steps of 50 ms from the DMI's start"
                & " (" & Steps'Image & ": the bound)");
         Check_Frame ("evc_link_lost");
         --  the on-board's first messages: the picture of the mode told,
         --  the whole picture asked for, nothing of the failure picture
         Speed (40);
         Check (not DMI_Core.EVC_Link_Lost
                  and then Queued (MSG_DMI_HELLO) = 1,
                "start: the on-board's first speed state ends the failure"
                & " picture, the whole picture asked for");
         FS_Cycle;
         FS_Cycle;
         Check (Display.Screen.Files.Digest = Picture,
                "start: then the picture of the mode told (FS), as on a DMI"
                & " that heard the on-board at its start");
      end;
      --  heard within the bound: never the failure picture
      DMI_Test_Support.Reset;
      General_Parameters.EVC_Link_Timeout_Ms := Bound;
      for K in 1 .. Steps - 1 loop
         Step;
      end loop;
      Heard := 0;
      for K in 1 .. 100 loop
         if K mod 2 = 1 then
            Speed (40);
         end if;
         Step;
         if DMI_Core.EVC_Link_Lost then
            Heard := Heard + 1;
         end if;
      end loop;
      Check (Heard = 0 and then not DMI_Core.EVC_Link_Lost,
             "start: the first speed state one step before the bound, then"
             & " one every 100 ms: never the failure picture (steps lost"
             & Heard'Image & ")");
      --  the supervision off: nothing judged from the start
      DMI_Test_Support.Reset;
      for K in 1 .. 4 * Steps loop
         Step;
      end loop;
      Check (not DMI_Core.EVC_Link_Lost,
             "start: the supervision off (0), no failure picture");
   end Scenario_Silence_From_Start;

   --  The positions of Table 60 on the wire (MSG_MODE_LEVEL)
   Mode_SB : constant := 1;
   Mode_FS : constant := 2;
   Mode_IS : constant := 17;

   --  MSG_MODE_LEVEL of the mode Mode in level 1, nothing else told; a
   --  Length other than its own is a malformed one
   procedure Mode_Level
     (Mode   : Natural;
      Length : Stream_Element_Offset := Mode_Level_Length)
   is
      Payload : Stream_Element_Array (1 .. Length) := (others => 0);
   begin
      Payload (1) := Stream_Element (Mode);
      if Length >= 2 then
         Payload (2) := 4;
      end if;
      for K in 3 .. Stream_Element_Offset'Min (Length, 4) loop
         Payload (K) := 16#FF#;
      end loop;
      if Length >= 9 then
         Payload (8 .. 9) := (16#FF#, 16#FF#);
      end if;
      DMI_Core.Handle_Message (MSG_MODE_LEVEL, Payload);
   end Mode_Level;

   --  The whole outbox taken as the host takes it (MSG_SETTINGS for the
   --  UI included): the messages in it, and the isolated byte of the
   --  last MSG_SETTINGS in it (the indication of the isolation device),
   --  -1 when it holds none
   procedure Take_All (Count : out Natural; Isolated : out Integer) is
      Box  : Stream_Element_Array (1 .. 8192);
      Last : Stream_Element_Offset;
      At_F : Stream_Element_Offset := Box'First;
   begin
      Count := 0;
      Isolated := -1;
      DMI_Core.Take_Outbox (Box, Last);
      while At_F + Header_Length - 1 <= Last loop
         Count := Count + 1;
         if Box (At_F) = Stream_Element (MSG_SETTINGS)
           and then At_F + Header_Length + 2 <= Last
         then
            Isolated := Integer (Box (At_F + Header_Length + 2));
         end if;
         At_F := At_F + Header_Length
           + Stream_Element_Offset (Box (At_F + 1))
           + 256 * Stream_Element_Offset (Box (At_F + 2));
      end loop;
   end Take_All;

   function Shown_Mode return SDI.Mode_T is (SDI.Mode);

   procedure Scenario_Isolation_On_Failure is
      Bound      : constant Natural := DMI_Test_Support.Shipped_Link_Timeout_Ms;
      Lost_After : Natural;
      Count      : Natural;
      Isolated   : Integer;
      use type SDI.Mode_T;
   begin
      DMI_Test_Support.Reset;
      General_Parameters.EVC_Link_Timeout_Ms := Bound;
      Mode_Level (Mode_FS);
      Speed (40);
      Step;
      Drain_Sounds;
      Drain_Outbox;
      --  the on-board fails and sends nothing more: the failure picture
      Lost_After := Steps_To_Lost (40);
      Check (Lost_After = 19 and then Shown_Mode = SDI.M_SF,
             "isolation on failure: the failure picture (MO18) after"
             & Lost_After'Image & " steps");
      --  the driver isolates by the desk's key: the request leaves
      Desk (DESK_ISOLATION, 1);
      for K in 1 .. 41 loop
         Step;
      end loop;
      Desk (DESK_ISOLATION, 0);
      Check (Queued (MSG_DRIVER_ACTION) = 1,
             "isolation on failure: the isolation key's request leaves the"
             & " failure picture");
      --  what the failure picture drops, IS not yet told: another mode,
      --  a malformed IS, another message
      Mode_Level (Mode_FS);
      Mode_Level (Mode_IS, Mode_Level_Length - 1);
      Mode_Level (Mode_IS, Mode_Level_Length + 2);
      DMI_Core.Handle_Message (MSG_SYSTEM_VERSION, (2, 1));
      Step;
      Check (Shown_Mode = SDI.M_SF and then DMI_Core.EVC_Link_Lost,
             "isolation on failure: another mode, a malformed IS, another"
             & " message dropped, MO18 kept");
      Check_Frame ("evc_link_lost");
      Take_All (Count, Isolated);
      --  the on-board's answer: the mode IS
      Mode_Level (Mode_IS);
      Step;
      Check (Shown_Mode = SDI.M_IS and then DMI_Core.EVC_Link_Lost,
             "isolation on failure: MSG_MODE_LEVEL IS taken, still the"
             & " failure picture");
      Take_All (Count, Isolated);
      Check (Isolated = 1,
             "isolation on failure: the isolation device's indication on"
             & " (MSG_SETTINGS isolated" & Isolated'Image & ")");
      Check_Frame ("evc_link_lost_isolated");
      declare
         Picture : constant String := Display.Screen.Files.Digest;
      begin
         for K in 1 .. 200 loop
            Step;
         end loop;
         Check (Shown_Mode = SDI.M_IS and then DMI_Core.EVC_Link_Lost
                  and then Display.Screen.Files.Digest = Picture,
                "isolation on failure: kept over ten seconds of silence");
         Mode_Level (Mode_IS);
         Step;
         Take_All (Count, Isolated);
         Check (Count = 0 and then Shown_Mode = SDI.M_IS
                  and then Display.Screen.Files.Digest = Picture,
                "isolation on failure: IS told again, nothing changes,"
                & " nothing sent (" & Count'Image & " messages)");
         Mode_Level (Mode_FS);
         Mode_Level (Mode_IS, Mode_Level_Length - 1);
         DMI_Core.Handle_Message (MSG_SYSTEM_VERSION, (2, 1));
         Step;
         Take_All (Count, Isolated);
         Check (Count = 0 and then Shown_Mode = SDI.M_IS
                  and then Display.Screen.Files.Digest = Picture,
                "isolation on failure: then another mode, a malformed one,"
                & " another message dropped, the isolation kept");
      end;
      --  the link back: as after any lost link, the mode then told
      Speed (0);
      Check (not DMI_Core.EVC_Link_Lost
               and then Queued (MSG_DMI_HELLO) = 1,
             "isolation on failure: a speed state ends the failure picture,"
             & " the whole picture asked for");
      Mode_Level (Mode_FS);
      Step;
      Take_All (Count, Isolated);
      Check (Shown_Mode = SDI.M_FS and then Isolated = 0,
             "isolation on failure: the mode the on-board then tells (FS)"
             & " replaces the isolation at once, the indication off"
             & " (MSG_SETTINGS isolated" & Isolated'Image & ")");
      General_Parameters.EVC_Link_Timeout_Ms := 0;
   end Scenario_Isolation_On_Failure;

   procedure Scenario_Isolation_Then_Silence is
      Bound      : constant Natural := DMI_Test_Support.Shipped_Link_Timeout_Ms;
      Lost_After : Natural;
      Count      : Natural;
      Isolated   : Integer;
      use type SDI.Mode_T;
   begin
      DMI_Test_Support.Reset;
      General_Parameters.EVC_Link_Timeout_Ms := Bound;
      Mode_Level (Mode_IS);
      Speed (0);
      Step;
      Take_All (Count, Isolated);
      Check (Isolated = 1,
             "isolation then silence: IS told live, the isolation device's"
             & " indication on (MSG_SETTINGS isolated" & Isolated'Image & ")");
      Lost_After := Steps_To_Lost (40);
      Check (Lost_After = 19 and then Shown_Mode = SDI.M_IS,
             "isolation then silence: the failure picture after"
             & Lost_After'Image & " steps, the isolation kept");
      Check_Frame ("evc_link_lost_isolated");
      for K in 1 .. 200 loop
         Step;
      end loop;
      Take_All (Count, Isolated);
      Check (Shown_Mode = SDI.M_IS and then DMI_Core.EVC_Link_Lost
               and then Isolated = -1,
             "isolation then silence: kept over ten seconds more, the"
             & " indication left on (no MSG_SETTINGS, got" & Isolated'Image
             & ")");
      --  the control: Full Supervision told, then the silence: MO18
      DMI_Test_Support.Reset;
      General_Parameters.EVC_Link_Timeout_Ms := Bound;
      Mode_Level (Mode_FS);
      Speed (40);
      Step;
      Lost_After := Steps_To_Lost (40);
      Check (Lost_After = 19 and then Shown_Mode = SDI.M_SF,
             "isolation then silence: control, FS then the silence, MO18");
      Check_Frame ("evc_link_lost");
      General_Parameters.EVC_Link_Timeout_Ms := 0;
   end Scenario_Isolation_Then_Silence;

   procedure Scenario_No_Mode_At_Start is
      Bound      : constant Natural := DMI_Test_Support.Shipped_Link_Timeout_Ms;
      Enabled    : Natural := 0;
      Lost_After : Natural;
      use type SDI.Mode_T;
   begin
      DMI_Test_Support.Reset_Untold;
      Step;
      Check (Shown_Mode = SDI.M_NP,
             "no mode at start: no mode before the on-board tells one");
      Check_Frame ("start_no_mode");
      --  the on-board's state at standstill, every datum valid, but no
      --  mode told: nothing that a mode enables
      DMI_Test_Support.Win_Onboard;
      DMI_Test_Support.Win_Open_Main;
      for K in 1 .. 10 loop
         if DMI_Test_Support.Win_Enabled (K) then
            Enabled := Enabled + 1;
         end if;
      end loop;
      DMI_Test_Support.Win_Menu (2);
      Step;
      Check (Enabled = 0
               and then DMI_Test_Support.Win_Top_Is (DMI_Windows.W_Main)
               and then Queued (MSG_DRIVER_ACTION) = 0,
             "no mode at start: no button of the Main window enabled ("
             & Enabled'Image & "), a touch on Driver ID sends nothing");
      --  the mode told: its symbol and what it enables
      Mode_Level (Mode_SB);
      Step;
      Check (Shown_Mode = SDI.M_SB and then DMI_Test_Support.Win_Enabled (2),
             "no mode at start: Stand By told, Driver ID enabled");
      --  the start, then the silence: the failure picture at the bound
      DMI_Test_Support.Reset_Untold;
      General_Parameters.EVC_Link_Timeout_Ms := Bound;
      Lost_After := Steps_To_Lost (40);
      Check (Lost_After = 20 and then Shown_Mode = SDI.M_SF,
             "no mode at start: then the silence, the failure picture"
             & " (MO18) at the bound");
      Check_Frame ("evc_link_lost");
      General_Parameters.EVC_Link_Timeout_Ms := 0;
   end Scenario_No_Mode_At_Start;

   procedure Scenario_Isolation_Dark is
      Bound      : constant Natural := DMI_Test_Support.Shipped_Link_Timeout_Ms;
      Lit        : Natural;
      Lost_After : Natural;
      Count      : Natural;
      Isolated   : Integer;
      use type SDI.Mode_T;
   begin
      --  the pictures the isolation must not be mistaken for
      DMI_Test_Support.Reset_Untold;
      Step;
      declare
         No_Mode : constant String := Display.Screen.Files.Digest;
      begin
         DMI_Test_Support.Reset;
         General_Parameters.EVC_Link_Timeout_Ms := Bound;
         Mode_Level (Mode_FS);
         Speed (40);
         Step;
         Lost_After := Steps_To_Lost (40);
         declare
            Failure : constant String := Display.Screen.Files.Digest;
         begin
            --  the cab not active: dark, then told the isolation
            Speed (0);
            Dark;
            Step;
            declare
               Dark_Only : constant String := Display.Screen.Files.Digest;
            begin
               Take_All (Count, Isolated);
               Mode_Level (Mode_IS);
               Step;
               Take_All (Count, Isolated);
               Check (DMI_Core.Dark_Screen
                        and then not DMI_Core.EVC_Link_Lost
                        and then Shown_Mode = SDI.M_IS and then Isolated = 1,
                      "isolation dark: MSG_MODE_LEVEL IS taken on the dark"
                      & " screen, still dark, the isolation device's"
                      & " indication on (MSG_SETTINGS isolated"
                      & Isolated'Image & ")");
               Check_Frame ("dark_isolated");
               Check (Display.Screen.Files.Digest /= Dark_Only
                        and then Display.Screen.Files.Digest /= Failure
                        and then Display.Screen.Files.Digest /= No_Mode,
                      "isolation dark: the picture unlike the dark screen,"
                      & " the failure picture (MO18) and the start without"
                      & " a mode");
            end;
         end;
      end;
      declare
         Picture : constant String := Display.Screen.Files.Digest;
      begin
         --  ten dark screens of an isolated on-board, a cycle of 100 ms
         Refreshed (20, Lit, Isolated => True);
         Check (Lit = 0 and then Shown_Mode = SDI.M_IS
                  and then Display.Screen.Files.Digest = Picture,
                "isolation dark: kept over ten dark screens (steps lit"
                & Lit'Image & ")");
         --  a touch and the Settings key: nothing; the isolation key, as
         --  on any dark screen, still taken
         Pointer_Down (580, 60);
         Pointer_Up (580, 60);
         Desk (DESK_SETTINGS, 1);
         Desk (DESK_SETTINGS, 0);
         Desk (DESK_ISOLATION, 1);
         Refreshed (41, Lit, Isolated => True);
         Desk (DESK_ISOLATION, 0);
         Check (Queued (MSG_DRIVER_ACTION) = 1
                  and then not DMI_Windows.Is_Open and then Lit = 0
                  and then Display.Screen.Files.Digest = Picture,
                "isolation dark: no touch, no Settings key taken; the"
                & " isolation key's request leaves; still dark with the"
                & " isolation");
         --  a malformed IS on the dark screen is not taken as one
         Dark;
         Mode_Level (Mode_IS, Mode_Level_Length - 1);
         Check (not DMI_Core.Dark_Screen,
                "isolation dark: a malformed IS taken as a message of the"
                & " picture, as before");
      end;
      --  again dark and isolated, then the silence
      Dark;
      Mode_Level (Mode_IS);
      Step;
      Lost_After := Steps_To_Lost (40);
      Check (Lost_After = 19 and then Shown_Mode = SDI.M_IS
               and then not DMI_Core.Dark_Screen,
             "isolation dark: the silence, the failure picture after"
             & Lost_After'Image & " steps with the isolation kept");
      Check_Frame ("evc_link_lost_isolated");
      for K in 1 .. 200 loop
         Step;
      end loop;
      Check (Shown_Mode = SDI.M_IS and then DMI_Core.EVC_Link_Lost,
             "isolation dark: kept over ten seconds more of silence");
      --  the DMI's restart: no mode, the indication off
      Take_All (Count, Isolated);
      DMI_Test_Support.Reset_Untold;
      Step;
      Take_All (Count, Isolated);
      Check (Shown_Mode = SDI.M_NP and then Isolated = 0,
             "isolation dark: gone after the DMI's restart (MSG_SETTINGS"
             & " isolated" & Isolated'Image & ")");
      Check_Frame ("start_no_mode");
      General_Parameters.EVC_Link_Timeout_Ms := 0;
   end Scenario_Isolation_Dark;

   procedure Scenario_Isolation_Ended is
      Bound    : constant Natural := DMI_Test_Support.Shipped_Link_Timeout_Ms;
      Lit      : Natural;
      Count    : Natural;
      Isolated : Integer;
      use type SDI.Mode_T;
   begin
      DMI_Test_Support.Reset;
      General_Parameters.EVC_Link_Timeout_Ms := Bound;
      Mode_Level (Mode_FS);
      Speed (0);
      Dark;
      Step;
      declare
         Dark_Only : constant String := Display.Screen.Files.Digest;
      begin
         --  the mode IS told, then the flagged dark screen
         Mode_Level (Mode_IS);
         Dark (Isolated => True);
         Step;
         declare
            Dark_IS : constant String := Display.Screen.Files.Digest;
         begin
            Check (DMI_Core.Dark_Screen and then Shown_Mode = SDI.M_IS
                     and then Dark_IS /= Dark_Only,
                   "isolation ended: the flagged dark screen keeps the"
                   & " isolation shown on the dark screen");
            Check_Frame ("dark_isolated");
            Take_All (Count, Isolated);
            --  the power cycled: the dark screen without the flag
            Refreshed (2, Lit);
            Take_All (Count, Isolated);
            Check (Lit = 0 and then Shown_Mode = SDI.No_Mode
                     and then Isolated = 0
                     and then Display.Screen.Files.Digest = Dark_Only,
                   "isolation ended: the dark screen without the flag drops"
                   & " the told IS at once, the screen the plain dark one,"
                   & " the device's indication off (MSG_SETTINGS isolated"
                   & Isolated'Image & ")");
            --  the lost frame: the mode IS lost, the flag alone tells it;
            --  the order of the two frames within a cycle either way
            Refreshed (2, Lit, Isolated => True);
            Check (Lit = 0 and then Shown_Mode = SDI.M_IS
                     and then Display.Screen.Files.Digest = Dark_IS,
                   "isolation ended: the mode IS lost, the flagged dark"
                   & " screen alone shows the isolation");
            Dark (Isolated => True);
            Mode_Level (Mode_IS);
            Step;
            Check (DMI_Core.Dark_Screen and then Shown_Mode = SDI.M_IS,
                   "isolation ended: the flagged dark screen before the"
                   & " mode IS, the isolation shown");
            --  a dark screen without the flag lost: the isolation kept
            --  over the missing refresh, dropped by the next one
            Step;
            Step;
            Check (DMI_Core.Dark_Screen and then Shown_Mode = SDI.M_IS,
                   "isolation ended: a refresh lost, nothing changed");
            Dark;
            Step;
            Check (Shown_Mode = SDI.No_Mode
                     and then Display.Screen.Files.Digest = Dark_Only,
                   "isolation ended: the next refresh without the flag"
                   & " drops it");
            --  malformed dark screens: ignored, nothing changed
            DMI_Core.Handle_Message (MSG_DARK_SCREEN, (1 => 0));
            DMI_Core.Handle_Message (MSG_DARK_SCREEN, (1 => 2));
            DMI_Core.Handle_Message (MSG_DARK_SCREEN,
                                     (1 => Dark_Screen_Isolated, 2 => 0));
            Step;
            Check (DMI_Core.Dark_Screen and then Shown_Mode = SDI.No_Mode,
                   "isolation ended: a flag of another value or length"
                   & " ignored");
            --  from the failure picture with the isolation (the
            --  silence of the power cut): the dark screen without the
            --  flag ends both, the flagged one keeps the isolation
            Mode_Level (Mode_IS);
            Dark (Isolated => True);
            Step;
            Lit := Steps_To_Lost (40);
            Check (DMI_Core.EVC_Link_Lost and then Shown_Mode = SDI.M_IS,
                   "isolation ended: the silence, the failure picture with"
                   & " the isolation kept");
            Dark;
            Step;
            Check (DMI_Core.Dark_Screen and then not DMI_Core.EVC_Link_Lost
                     and then Shown_Mode = SDI.No_Mode
                     and then Display.Screen.Files.Digest = Dark_Only,
                   "isolation ended: from the failure picture, the dark"
                   & " screen without the flag, dark without the isolation");
            Mode_Level (Mode_IS);
            Dark (Isolated => True);
            Step;
            Lit := Steps_To_Lost (40);
            Dark (Isolated => True);
            Step;
            Check (DMI_Core.Dark_Screen and then not DMI_Core.EVC_Link_Lost
                     and then Shown_Mode = SDI.M_IS
                     and then Display.Screen.Files.Digest = Dark_IS,
                   "isolation ended: control, from the failure picture the"
                   & " flagged dark screen, dark with the isolation");
         end;
      end;
      General_Parameters.EVC_Link_Timeout_Ms := 0;
   end Scenario_Isolation_Ended;

   procedure Scenario_No_Mode_Rows is
      Enabled : Natural := 0;
      Count   : Natural;
      Isolated : Integer;
      use type SDI.Mode_T;
   begin
      DMI_Test_Support.Reset_Untold;
      Step;
      --  the Settings window: Table 36, every row names a mode (SB at
      --  standstill, or SH/FS/AD/SM/LS/SR/OS/NL/UN/TR/PT/SN/RV)
      DMI_Test_Support.Win_Onboard;
      DMI_Test_Support.Win_Default;
      DMI_Test_Support.Press (610, 240);
      for K in 1 .. 7 loop
         if DMI_Test_Support.Win_Enabled (K) then
            Enabled := Enabled + 1;
         end if;
      end loop;
      Check (DMI_Test_Support.Win_Top_Is (DMI_Windows.W_Settings)
               and then Enabled = 0 and then Shown_Mode = SDI.M_NP,
             "no mode, Table 36: the Settings window, no row enabled ("
             & Enabled'Image & ")");
      DMI_Test_Support.Win_Menu (1);
      Step;
      Check (DMI_Test_Support.Win_Top_Is (DMI_Windows.W_Settings)
               and then Queued (MSG_DRIVER_ACTION) = 0,
             "no mode, Table 36: a touch on Language opens nothing, sends"
             & " nothing");
      DMI_Test_Support.Win_Close;
      Step;
      --  the desk's isolation key held 2 s (DMI 5.3.2.6.6, 5.6.1.1;
      --  SUBSET-026 4.7.2: Isolation X in every mode)
      Drain_Outbox;
      Desk (DESK_ISOLATION, 1);
      for K in 1 .. 41 loop
         Step;
      end loop;
      Desk (DESK_ISOLATION, 0);
      Check (Queued (MSG_DRIVER_ACTION) = 1 and then Shown_Mode = SDI.M_NP,
             "no mode, 4.7.2: the isolation key's request leaves, no mode"
             & " shown until the on-board tells one");
      Take_All (Count, Isolated);
      --  a speed state, a text and planning data before the first mode
      DMI_Test_Support.Reset_Untold;
      Step;
      declare
         No_Mode : constant String := Display.Screen.Files.Digest;
      begin
         Send_Speed_State (V_Cur => 40, V_Perm => 100, V_Target => 0,
                           V_Release => 0, V_Sbi => 115, V_Wsl => 105,
                           D_Target => 2500, Monitoring => 0,
                           Dial_Range => 1, Vrelease_Exists => False);
         Step;
         --  DMI Table 8 gives the pointer's colour by mode and has no row
         --  without one; SUBSET-026 4.7.2 gives no train speed in NP.
         --  The letter is silent on a DMI told a speed and no mode (the
         --  on-board tells the mode first): what it shows, kept by this
         --  check, the gap in the backlog
         Check (Display.Screen.Files.Digest = No_Mode
                  and then Shown_Mode = SDI.M_NP,
                "no mode: a speed state before the first mode shows no"
                & " pointer and no digits, the picture unchanged");
         --  4.7.2 gives no text in NP; the DMI specification gates no
         --  text by mode (the on-board decides what it sends): taken,
         --  the gap in the backlog
         Send_Text (7, "TEXT");
         Step;
         Check (DMI_Text_Messages.Holds (7),
                "no mode: a text before the first mode is taken (no gate"
                & " by mode in the DMI)");
         --  DMI 8.3.1.1: planning in FS, AD, SM, or OS with the toggle on
         Send_Planning (MA_Dist => 2000, Ceiling => 100);
         Step;
         Check (not DMI_Planning.Displayed,
                "no mode, DMI 8.3.1.1: planning data before the first mode"
                & " not shown");
      end;
   end Scenario_No_Mode_Rows;

end DMI_Test_Dark;
