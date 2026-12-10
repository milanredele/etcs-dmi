--  ETCS DMI
--  The link between the on-board and a DMI (DMI_Link_Frame, DMI_Link_CRC,
--  DMI_Link_End): the frame's layout and cost, and each of its defences
--  on a byte stream and in datagrams.

package DMI_Test_Link is

   procedure Scenario_Link_Layout;

   procedure Scenario_Link_Corruption;

   procedure Scenario_Link_Sequence;

   procedure Scenario_Link_Resync;

   procedure Scenario_Link_Foreign_And_Malformed;

   procedure Scenario_Link_Gap_Asks_Again;

   --  The sender's start by its epoch; the epoch's circle
   procedure Scenario_Link_Epoch;

   --  A restart of either end seen from the driver's seat
   procedure Scenario_Link_Restart_Seen;

   --  At most one request for the picture a second on a lossy link
   procedure Scenario_Link_Lossy_Requests;

end DMI_Test_Link;
