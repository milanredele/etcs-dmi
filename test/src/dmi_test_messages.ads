--  ETCS DMI
--  Acknowledgements and text messages (areas C and E): the
--  request FIFO (5.4.1) and the text message store/wrap.
--  Golden-frame scenarios extracted from dmi_test.adb;
--  called from DMI_Test in the original order.

package DMI_Test_Messages is

   procedure Scenario_Text_Unknown_Glyphs;

   procedure Scenario_Text_Messages;

   --  ERA_ERTMS_015560 8.2.3.4.7 d), h): texts the on-board sends again
   --  (the flag of MSG_TEXT) without Sinfo, ordered by their first time
   procedure Scenario_Text_Shown_Before;

   procedure Scenario_Ack_Same_Class;

   procedure Scenario_Ack_Arrival_Order;

   procedure Scenario_Ack_Revoked;

   procedure Scenario_Ack_Remove_One;

   procedure Scenario_Ack_Queue_Full;

   procedure Scenario_Text_Store;

   procedure Scenario_Ack_And_Windows;

   --  DMI 5.3.2.6.2, 5.3.2.6.3, 5.3.2.6.6: the request under a finger
   --  down on the acknowledgement area changes (a text for another in
   --  E5-E9, a level transition for a mode acknowledgement in C1, the
   --  delay-type SR acknowledgement offered again): the release
   --  acknowledges nothing; the same request sent again keeps the press
   procedure Scenario_Ack_Changed_Under_Finger;

   procedure Scenario_Text_Wrap;

end DMI_Test_Messages;
