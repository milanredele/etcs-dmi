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

   --  The bound of the supervision as shipped: the user's 1000 ms
   --  (DMI_Test_Support.Shipped_Link_Timeout_Ms); run first
   procedure Scenario_Shipped_Bound;

   --  The silence counted from the DMI's start: a DMI that never heard
   --  the on-board shows the failure picture at the bound and not
   --  before; the on-board's first messages end it as after any lost
   --  link; a DMI that hears the on-board within the bound never shows
   --  it; the supervision off (0) changes nothing
   procedure Scenario_Silence_From_Start;

   --  The isolation on the failure picture (SUBSET-026 4.4.3.1.2, DMI
   --  8.2.3.1.2.2): the desk's isolation key leaves it; MSG_MODE_LEVEL IS
   --  is taken there, that message and that mode only: MO18 gone, the
   --  isolation device's indication on (MSG_SETTINGS), still the failure
   --  picture; kept over ten seconds of silence; told again: nothing
   --  sent; another mode, a malformed one, another message: dropped (MO18
   --  as before, the isolation kept after it); a speed state: the link
   --  back as after any lost link, the mode the on-board then tells
   procedure Scenario_Isolation_On_Failure;

   --  The isolation told while the link lived, then the silence to the
   --  bound: the failure picture with the isolation kept; the control,
   --  Full Supervision told then the silence: MO18
   procedure Scenario_Isolation_Then_Silence;

   --  From its start a DMI shows no mode until the on-board tells one:
   --  B7 empty, nothing enabled by a mode never told (a touch sends
   --  nothing), the mode's symbol once told, the failure picture at the
   --  bound as before
   procedure Scenario_No_Mode_At_Start;

end DMI_Test_Dark;
