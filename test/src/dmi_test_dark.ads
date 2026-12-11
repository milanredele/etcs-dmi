--  ETCS DMI
--  The dark screen of a DMI whose cab is not active
--  (DMI_Protocol.MSG_DARK_SCREEN): nothing shown, no touch, no sound,
--  the isolation key kept; refreshed by the on-board's host every
--  cycle, the failure picture after General_Parameters.
--  EVC_Link_Timeout_Ms without one; a message of the picture ends it
--  and asks for the whole picture.

package DMI_Test_Dark is

   --  The dark screen: no touch, no Settings key, no sound; the
   --  isolation key and every message of the on-board that is not of
   --  the picture leave it dark; a speed state ends it
   procedure Scenario_Dark_Screen;

   --  Refreshed every cycle for five seconds: dark throughout
   procedure Scenario_Dark_Refreshed;

   --  The silence since the last dark screen: dark before the bound,
   --  the failure picture at it, dark again by the next dark screen;
   --  the control, the picture's own silence
   procedure Scenario_Dark_Silence;

end DMI_Test_Dark;
