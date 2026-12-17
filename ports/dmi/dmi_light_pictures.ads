--  The pictures the DMI's trial program can draw: the protocol messages a
--  host of DMI_Core receives before its Tick and Render, as Test_Support's
--  EVC sends them. Planning_FS is the picture of the golden
--  test/golden/planning_fs.sha256 (run.sh compares it); the others are
--  heavy pictures for the profile of Render (ports/dmi/run.sh with
--  DMI_PICTURE): Driver_ID the Driver ID window with its alphanumeric
--  keyboard in Stand By, the Start Up sequence engaged (the frame of the
--  golden startup_driver_id), Messages_Full five text messages of the
--  first group in Full Supervision with the planning area (no golden).
--  Send_Speed_State moves Planning_FS's speed dial (the board's picture
--  program, ports/esp32p4/picture).

with Interfaces;

package DMI_Light_Pictures is

   type Picture_T is (Planning_FS, Driver_ID, Messages_Full);

   --  The messages of Picture, after DMI_Core.Initialise
   procedure Prepare (Picture : Picture_T);

   --  MSG_SPEED_STATE in ceiling speed monitoring, no release speed (the
   --  speeds in km/h, the target in m)
   procedure Send_Speed_State
     (V_Cur, V_Perm, V_Sbi, V_Wsl : Interfaces.Unsigned_16;
      D_Target                    : Interfaces.Unsigned_32;
      Dial_Range                  : Interfaces.Unsigned_8);

end DMI_Light_Pictures;
