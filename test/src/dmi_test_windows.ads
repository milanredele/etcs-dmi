--  ETCS DMI
--  Windows of the start-up dialogue and the general window/button
--  mechanics (chapter 10, 11.7.2).
--  Golden-frame scenarios extracted from dmi_test.adb;
--  called from DMI_Test in the original order.

package DMI_Test_Windows is

   procedure Scenario_Startup_Sequence;

   procedure Scenario_Other_Windows;

   procedure Scenario_Data_View;
   procedure Scenario_Data_View_RBC_Contact;

   procedure Scenario_Button_Down_Type;

   procedure Scenario_Button_Up_Type;

   procedure Scenario_Enabling_Conditions;

   procedure Scenario_Override_Selectable;

   procedure Scenario_Waiting_Window;

   procedure Scenario_Network_Type_Wait;

   --  DMI 5.3.2.6.2, 5.3.2.6.3: a window replaced under a finger that is
   --  still down; the release activates no button of the new window
   procedure Scenario_Button_Replaced_Under_Finger;

   --  DMI Table 50 D5, exception: the default window with MO05 first only
   --  for a switch to TR that follows the level entry, not for one after
   --  the Radio data window of that entry was left and opened again
   procedure Scenario_Trip_After_Radio_Data_Reopened;

   --  DMI Table 49 D7 -> S4 -> A42 -> D9 -> S5 only from the Main window
   --  of D7: once the driver went on in the Main window dialogue sequence
   --  (Table 50 S1 -> S4 -> D5 -> S5-1 -> S8), the end of the wait for
   --  the radio network is not Table 49 D9
   procedure Scenario_One_Radio_After_Start_Up_Left;

   --  DMI Table 49 A31 after the DMI's restart: the on-board reports the
   --  start of mission initiated and awaits the RBC; the Main window with
   --  the hour glass, the Driver ID window of S1 not presented again
   procedure Scenario_Restart_During_Start_Up_Wait;

   --  DMI 5.3.2.6.2, 5.3.2.6.3: a window replaced under a finger down on
   --  [Close] by one whose [Close] has the same place and kind (the
   --  on-board requesting the Train Data again over the Main window);
   --  the release activates no button of the new window
   procedure Scenario_Close_Replaced_Under_Finger;

   --  DMI Table 33 #5: Level disabled while the on-board refuses the
   --  level entry (MSG_ONBOARD national bit 6, SUBSET-026 5.4.5.3 e))
   procedure Scenario_Level_Refused_By_Onboard;
   procedure Scenario_Start_During_Registration_Wait;

   --  The button queries with no window open: no index check raised
   procedure Scenario_Buttons_Without_Window;

end DMI_Test_Windows;
