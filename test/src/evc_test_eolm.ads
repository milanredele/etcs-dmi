--  ETCS on-board (EVC)
--  The End Of Loop Marker information (SUBSET-026 3.4.5.1, EVC_Loop),
--  driven through the ports: a balise group with a packet 134, the
--  train running through the loop area or reversing in it.
--  Run by evc_test (test/src/evc_test.adb); shared machinery is in
--  EVC_Test_Support.

package EVC_Test_EOLM is

   --  3.4.5.1.4 one EOLM at a time, 3.4.5.1.5 its area, 3.4.5.1.6 its
   --  deletion by the loop antenna (through, reversing, relocated by
   --  linking, the loop antenna of the configuration), 4.8.4 and
   --  4.10.1.3 the modes
   procedure Scenario_EOLM;

end EVC_Test_EOLM;
