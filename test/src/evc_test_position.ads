--  ETCS on-board (EVC)
--  phase E2: the train position (evc/evc_position.ads), on the
--  track model and odometer of EVC_Test_Support.
--  Run by evc_test (test/src/evc_test.adb); shared machinery is in
--  EVC_Test_Support.

package EVC_Test_Position is

      procedure Scenario_Position_First_Group;
      procedure Scenario_Linking;
      procedure Scenario_Linking_Errors;
   procedure Scenario_Linking_Double_Missed;
      procedure Scenario_Linking_Replacement;
      procedure Scenario_Single_Balise;
      procedure Scenario_Geo;
      procedure Scenario_Geo_Rejected_In_SH;
      procedure Scenario_Geo_By_Radio;
   procedure Scenario_Radio_Linking;
   procedure Scenario_TAF_Relocated;
      procedure Scenario_Odometer_Accuracy;
      procedure Scenario_Odometer_Check_By_Mode;
      procedure Scenario_Cold_Movement;
      procedure Scenario_Orientation;
      procedure Scenario_Virtual;
      procedure Scenario_Report_Triggers;
      procedure Scenario_Relocation;
      procedure Scenario_Repositioning;
      procedure Scenario_MA_Repositioning;
      procedure Scenario_Geo_Orientation;
      procedure Scenario_Rear_End;
      procedure Scenario_Report_Reference;
      procedure Scenario_Unauthorised_Direction_Groups;
      procedure Scenario_SOLR_Unlinked;
      procedure Scenario_SL_Deletes_Invalid;
      procedure Scenario_SoM_Deletes_Invalid;
      procedure Scenario_Kept_Unlinked;
   --  4.11.1.1, 4.11.1.3: the kept data as the host's image, given back
   --  before the power-up; none, a damaged one
   procedure Scenario_Kept_Image;
   --  the host's two copies: the newer cut at any byte, the counter's wrap
   procedure Scenario_Kept_Two_Copies;
   --  the newer copy refused in a field: the writes after the power-up
   --  leave the copy in use until a newer one is whole
   procedure Scenario_Kept_Refused_Copy;
   --  4.10 column NP: the generic LS function marker kept over No Power
   procedure Scenario_Kept_LS_Marker;
   --  4.10 column NP: the language the driver selected kept over No Power
   procedure Scenario_Kept_Language;
   procedure Scenario_Language_To_DMI;
   --  4.6.2: System Failure held over a reset with the power on, dropped
   --  after the power was off
   procedure Scenario_Kept_Failure;
   --  4.11.1.1, 4.11.1.3: what was kept before System Failure, or before
   --  a reset with the power on, is not revalidated by "no cold movement"
   procedure Scenario_Kept_Through_Failure;
   --  4.6.2: the mark of System Failure only with the mode SF
   procedure Scenario_Kept_Failure_In_IS;
   --  The image of the power-up written before the first cycle: a reset
   --  there finds no old mark of System Failure
   procedure Scenario_Kept_Power_Up_Image;
   --  no valid kept image at a power-up: SF once, then a new on-board
   procedure Scenario_Kept_Damaged_Power_Up;
   --  4.6.2, 4.6.3 [1]: the driver isolates a failed on-board, SF to IS
   procedure Scenario_Isolation_In_Failure;
   --  4.4.3.1.2: a failed on-board in IS answers a repeated isolation
   procedure Scenario_Isolation_Repeated;
   --  4.6.2: Isolation held over a reset with the power on
   procedure Scenario_Kept_Isolation;
   --  An image marked Isolation read as after a cold movement
   procedure Scenario_Kept_Isolation_Moved;
   --  4.4.20.1.10, 4.11.1.3: a Passive Shunting image with a memorised
   --  fault read as moved after a power cut, the fault not kept
   procedure Scenario_Kept_PS_Fault;
   --  3.6.3.1.3.1: a group read in SH against the orientation
   procedure Scenario_Crossing_Direction;
   --  3.6.2.2.2.3: a message of the RBC with NID_LRBG unknown accepted
   procedure Scenario_LRBG_Unknown_Accepted;
   --  A.3.4.1.3 [1]: the linking, the SH list, the reversing area and the
   --  RBC transition order at a shortened MA
   procedure Scenario_Stored_Cells;
   --  3.16.2.3.1.1: the wait for a missed group counted from its own
   --  window, after a new linking replaced the window of the wait
   procedure Scenario_Linking_Wait_Replaced;
   --  3.4.4.4.5.1: a linking replaced before the end of the window of
   --  its expected group, with that group and without it
   procedure Scenario_Linking_Replaced_Before_End;
   --  3.16.2.3.1.1, 3.4.4.4.5.1: a linking taken after the end of the
   --  expected group's window, before its reaction: the reaction kept
   procedure Scenario_Linking_Replaced_During_Wait;
   --  3.16.2.3.1.1, 4.8.5.5: a linking released from the transition
   --  buffer at the transition to level 1 while the window of the
   --  expected group waits for its reaction: the reaction kept
   procedure Scenario_Released_Linking_During_Wait;
   --  3.16.2.3.1 a), b), 3.4.4.4.7: the group of a kept window read
   --  inside it after the new linking came
   procedure Scenario_Read_In_Kept_Window;
   --  3.16.2.3.1 b), 3.16.2.3.1.1: two passed windows kept across two
   --  new linkings, each with its reaction
   procedure Scenario_Two_Windows_Kept;

   --  3.8.5.1.5, A.3.4.1.3 [1], 4.8.5.5: a group's linking and shortened
   --  MA released together from the transition buffer
   procedure Scenario_Released_Linking_Cut;

end EVC_Test_Position;
