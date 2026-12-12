--  ETCS on-board (EVC)
--  Phase E5 (e5/levels): the level transitions to and from level 2
--  (5.10.3, 4.8.5.5, 4.8.3 [3]): the transition buffer released in the
--  cycle of the transition, the sessions of the driver's change of level
--  and of the exit from level 2 (EVC_Level_Sessions).
--  Run by evc_test (test/src/evc_test.adb); shared machinery is in
--  EVC_Test_Support.

with ETCS_Track_Packets.P41;
with ETCS_Variables;
with EVC_Bytes;

package EVC_Test_Levels is

   --  Packet 41: an order to the level M at D_M metres from the group,
   --  or now (D_M < 0)
   function Order (M : ETCS_Variables.M_LEVELTR_T; D_M : Integer)
     return ETCS_Track_Packets.P41.Packet_T;

   --  Message 24 referring to the group NID_BG with the packet 41 P
   function Level_Message (NID_BG : Natural;
                           P      : ETCS_Track_Packets.P41.Packet_T)
     return EVC_Bytes.Byte_Array;

   procedure Scenario_L2_Buffer_Same_Cycle;
   --  4.8.1.3.1: the level 1 MA of the group of an immediate order to
   --  level 2
   procedure Scenario_L2_Order_With_L1_MA;
   procedure Scenario_L1_Order_With_L1_MA_In_L0;
   procedure Scenario_L1_Order_With_L1_MA_In_Second_Balise;
   procedure Scenario_L1_Order_After_L0_Order;
   --  e5/balise-buffer: 4.8.3 [1], 4.8.5 for balise groups
   procedure Scenario_L1_Balise_Buffer;
   procedure Scenario_L1_Balise_Buffer_Deleted;
   procedure Scenario_L1_Balise_Buffer_From_L0;
   procedure Scenario_L1_Balise_Buffer_Units;
   procedure Scenario_L1_Order_Own_Group_Linking;
   procedure Scenario_L2_Driver_Change;
   procedure Scenario_L2_Exit_By_Order;
   procedure Scenario_L2_Exit_In_NL;
   procedure Scenario_L2_Exit_Aborts_Establishment;
   procedure Scenario_L2_Switch_Contact;
   procedure Scenario_L2_Order_Linked_Group;
   --  e5/level2-radio-data: 5.10.3.15.2 b) and its note
   procedure Scenario_L2_Radio_Data_No_Contact;
   procedure Scenario_L2_Radio_Data_No_Registration;
   procedure Scenario_L2_Radio_Data_Into_TR;
   procedure Scenario_SR_Order_Single_Group;
   --  4.8.4 [5], [7] and the order of message 24 (8.4.1)
   procedure Scenario_Radio_Level_Orders;
   procedure Scenario_SH_Order_At_Zero;
   --  4.11.1.4: the order kept in SH evaluated at the power-up
   procedure Scenario_SH_Order_Power_Up;
   --  4.11.1.4: not evaluated when the mode left to No Power was SF
   procedure Scenario_SH_Order_After_Failure;
   --  6.6.3.2.2: a packet of an older layout kept in the transition
   --  buffer, translated at its release
   procedure Scenario_L1_Buffer_Old_Layout;
   --  5.10.3.15.2 b): the Radio data under 5.4.3.2 S3's gate
   procedure Scenario_L2_Radio_Data_S3_Gate;

end EVC_Test_Levels;
