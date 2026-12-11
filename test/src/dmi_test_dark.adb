--  ETCS DMI
--  The dark screen of a DMI whose cab is not active: scenarios.

with Ada.Streams;     use Ada.Streams;
with DMI_Core;
with DMI_Protocol;    use DMI_Protocol;
with DMI_Test_Support;
with DMI_Windows;
with General_Parameters;
with Interfaces;      use Interfaces;
with Test_Support;    use Test_Support;

package body DMI_Test_Dark is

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

   procedure Scenario_Dark_Screen is
      None : constant Stream_Element_Array (1 .. 0) := (others => 0);
   begin
      DMI_Test_Support.Reset;
      General_Parameters.EVC_Link_Timeout_Ms := 1000;
      Speed (40);
      Step;
      Drain_Sounds;
      Drain_Outbox;
      DMI_Core.Handle_Message (MSG_DARK_SCREEN, (1 => 0));
      Check (not DMI_Core.Dark_Screen,
             "dark: a dark screen message of another length ignored");
      DMI_Core.Handle_Message (MSG_DARK_SCREEN, None);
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
      Check (Queued (MSG_DRIVER_ACTION) = 0 and then not DMI_Windows.Is_Open,
             "dark: no touch and no Settings key taken");
      --  ten seconds of silence: no failure picture, no sound
      for K in 1 .. 200 loop
         Step;
      end loop;
      Check (DMI_Core.Dark_Screen and then not DMI_Core.EVC_Link_Lost,
             "dark: ten seconds of silence, still dark, no failure picture");
      Expect_No_Sound ("dark: no sound");
      Check_Frame ("dark_screen");
      --  the isolation key stays (SUBSET-026 4.4.7.1.4, 4.4.13.1.6)
      Desk (DESK_ISOLATION, 1);
      for K in 1 .. 41 loop
         Step;
      end loop;
      Desk (DESK_ISOLATION, 0);
      Check (Queued (MSG_DRIVER_ACTION) = 1,
             "dark: the isolation key held 2 s still taken");
      --  the cab becomes active: a message of the picture ends it
      Speed (0);
      Check (not DMI_Core.Dark_Screen and then Queued (MSG_DMI_HELLO) = 1,
             "dark: a speed state ends the dark screen, the whole picture "
             & "asked for");
      for K in 1 .. 21 loop
         Step;
      end loop;
      Check (DMI_Core.EVC_Link_Lost,
             "dark: after it the silence judged again (failure picture "
             & "after 1 s)");
      General_Parameters.EVC_Link_Timeout_Ms := 0;
   end Scenario_Dark_Screen;

end DMI_Test_Dark;
