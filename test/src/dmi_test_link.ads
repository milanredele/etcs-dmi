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

   --  The order on the on-board's clock (DMI_Link_Frame's header), case
   --  by case: (1) the review's sequence, a late copy of an older epoch
   --  first, the restarted DMI's frame lost, its earlier self's frames in
   --  flight; (2) a DMI restarting twice within one cycle of the
   --  on-board; (3) the on-board restarting, both, a DMI staying up over
   --  it; (4) copies, reordering, loss and corruption inside a run both
   --  ways; (5) copies 40000 and 70000 frames old; (6) two DMIs on one
   --  on-board; (7) an echo later than now, another epoch
   procedure Scenario_Link_Review_Sequence;
   procedure Scenario_Link_DMI_Restarts;
   procedure Scenario_Link_Onboard_Restarts;
   procedure Scenario_Link_Inside_A_Run;
   procedure Scenario_Link_Old_Copies;
   procedure Scenario_Link_Two_DMIs;
   procedure Scenario_Link_Echo_Judged;

   --  Both ends through random restarts, losses, copies, corruption and
   --  delays, the property of DMI_Link_Frame.Push checked from outside
   procedure Scenario_Link_Random;

   --  The DMI's receiver keeps its place over a silence: a copy from
   --  before it does not end the failure picture
   procedure Scenario_Link_Silence_Keeps_Place;

end DMI_Test_Link;
