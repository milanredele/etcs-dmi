--  ETCS on-board (EVC)
--  phase E4, modes and levels (e4/modes): the mode machine of 4.6,
--  the start of mission of 5.4, the level transitions of 5.10,
--  the acceptance of 4.8, the data of 4.10 and A.3.4.
--  Run by evc_test (test/src/evc_test.adb); shared machinery is in
--  EVC_Test_Support.

package EVC_Test_Modes is

      procedure Scenario_E4_Tables;
      procedure Scenario_E4_SoM_Level_1;
      procedure Scenario_E4_SoM_Other_Levels;
      procedure Scenario_Train_Data_Movement;
      procedure Scenario_Train_Data_Left;
      procedure Scenario_SR_Data_Movement;
      procedure Scenario_SR_Data_Brake_Revoked;
      procedure Scenario_E4_SR_Distance;
      procedure Scenario_SR_National_Distance;
      procedure Scenario_Driver_Adhesion;
      procedure Scenario_Train_Data_Categories;
      procedure Scenario_Driver_Level_Table;
      procedure Scenario_E4_Level_Transition_0;
      procedure Scenario_E4_Level_0_Ack_In_SH;
      procedure Scenario_Level_Ack_No_SB_Interface;
      procedure Scenario_Level_Ack_SB_No_Feedback;
      procedure Scenario_E4_Level_Ack_Again;
      procedure Scenario_E4_Level_Orders;
      procedure Scenario_E4_Acceptance;
      procedure Scenario_E4_SL_NL_IS;
   procedure Scenario_Fault_Memorised;
      procedure Scenario_E4_Odometer_Failure;
      procedure Scenario_E4_Desk_Closed;
      procedure Scenario_E4_Continue_Shunting;
      procedure Scenario_Infill_Rejected;
      procedure Scenario_E5P_JRU_Records;
      procedure Scenario_E5P_JRU_Bodies;
      procedure Scenario_JRU_Inputs;
      procedure Scenario_JRU_Level_Again;
      procedure Scenario_TR_Desk_Closed;
      procedure Scenario_SB_Desk_Closed;
      procedure Scenario_TIU_Full_Outbox;
      procedure Scenario_Kept_Revalidated_Late;
      procedure Scenario_Level_Selected_Under_Ack;
      procedure Scenario_Kept_Contact_Late;
      procedure Scenario_Level_In_Force_Under_Order;
      procedure Scenario_Conditional_Under_Order;

      --  A new on-board in SB at standstill, the cab A active when Cab
      --  (for the level 2 start of mission of EVC_Test_Sessions)
      procedure Start_E4 (Cab : Boolean := True);

      --  The driver's start of mission in the level of its DMI code (4
      --  level 1) to its mode, the proposal acknowledged (for the
      --  juridical records of EVC_Test_JRU)
      procedure Mission (Level_Code : Natural);

end EVC_Test_Modes;
