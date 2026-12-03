--  ETCS on-board (EVC)
--  the mission of the mock (dmi_test Scenario_Mission) with the
--  on-board's speed and distance monitoring, and A.3.12's reduced
--  build up times against the reference model.
--  Run by evc_test (test/src/evc_test.adb); shared machinery is in
--  EVC_Test_Support.

package EVC_Test_Mission is

      procedure Scenario_SDM_Mission;
      procedure Scenario_SDM_Build_Up;
      procedure Scenario_SoM_Proposal_Follows_Level;
      --  5.4.5.3 e): the level re-entry of a level 2 start of mission,
      --  refused wherever it is not at S10 or S20
      procedure Scenario_Level_Refused_Until_S10_S20;

end EVC_Test_Mission;
