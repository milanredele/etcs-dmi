--  ETCS DMI
--  The age of the speed shown: the DMI's supervision of the on-board's
--  speed state, by its silence and by the on-board's time in the link's
--  frame: scenarios.

package DMI_Test_Freshness is

   --  Limited Supervision at 80 km/h, then MSG_STATUS every 500 ms and no
   --  speed state: the failure picture at 1000 ms; speed states every
   --  100 ms keep the picture; the recovery by a speed state only
   procedure Scenario_Speed_Silence;

   --  Speed states with the on-board's time: a constant delay kept, a
   --  delay growing by 100 ms a second caught, a drift of 200 ppm of the
   --  clocks, a restart of the on-board
   procedure Scenario_Speed_Age;

end DMI_Test_Freshness;
