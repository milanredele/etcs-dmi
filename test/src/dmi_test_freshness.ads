--  ETCS DMI
--  The age of the speed shown: the DMI's supervision of the on-board's
--  speed state by its silence alone (the DMI measures the time since the
--  last message, the on-board's is the only clock): scenarios.

package DMI_Test_Freshness is

   --  Limited Supervision at 80 km/h, then MSG_STATUS every 500 ms and no
   --  speed state: the failure picture at 1000 ms; speed states every
   --  100 ms keep the picture; the recovery by a speed state only
   procedure Scenario_Speed_Silence;

   --  60000 speed states every 100 ms of the on-board's clock while the
   --  DMI's own clock runs 200 and 2000 ppm faster and slower: never the
   --  failure picture; then silence: the failure picture at the tick of
   --  1000 ms; then one speed state ends it
   procedure Scenario_Speed_Drift;

end DMI_Test_Freshness;
