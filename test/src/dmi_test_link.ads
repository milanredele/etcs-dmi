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

   --  A follower's receiver and the epoch: a restart seen, a copy from
   --  before it dropped; the epoch's circle
   procedure Scenario_Link_Epoch;

   --  A restart of the on-board seen from the driver's seat
   procedure Scenario_Link_Restart_Seen;

   --  At most one request for the picture a second on a lossy link
   procedure Scenario_Link_Lossy_Requests;

   --  A DMI's end follows the on-board's epoch: nothing but its start
   --  request before it has one (and that only once it took a frame);
   --  restarts, twice in a row, after taking frames, with the request
   --  lost; a frame from before a restart and a late copy of a start
   --  request
   procedure Scenario_Link_DMI_Starts;

   --  The on-board restarts, two DMIs on one host, both ends restart,
   --  and loss, copies, overtaking and corruption inside an epoch
   procedure Scenario_Link_Onboard_Starts;

end DMI_Test_Link;
