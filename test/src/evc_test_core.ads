--  ETCS on-board (EVC)
--  the core of EVC_Core itself: protocol constants, power-up,
--  malformed input, valid inputs, isolation, time, the outbox,
--  Enter_Failure, and the whole DMI_Core/EVC_Core chain.
--  Run by evc_test (test/src/evc_test.adb); shared machinery is in
--  EVC_Test_Support.

package EVC_Test_Core is

      procedure Scenario_Protocol_Constants;
      procedure Scenario_Power_Up;
      procedure Scenario_Onboard_Entry_Type;
      procedure Scenario_System_Version_To_DMI;
      procedure Scenario_Malformed;
      procedure Scenario_Valid_Inputs;
      procedure Scenario_Isolation;
      procedure Scenario_Time;
      --  3.18.5.1, 3.18.5.2: the local time of the driver from the
      --  calendar clock and the zone of the LRBG's country (EVC_Config's
      --  zones, the EU summer time), UTC without a zone, the on-board
      --  clock without UTC
      procedure Scenario_Local_Time;
      procedure Scenario_Outbox;
      procedure Scenario_Failure;
      procedure Scenario_End_To_End;
      procedure Scenario_Outbox_TIU_Command;
      --  The TIU command record every cycle, the zero command included
      --  (the heartbeat of the platform's watchdog, 4.4.5.1.2)
      procedure Scenario_TIU_Heartbeat;
      --  The snapshot taken once a cycle: after every cycle of the
      --  scenarios before it, the one its readers had is the stored
      --  information's of the cycle's end (3.13.2); run last
      procedure Scenario_Snapshot_Once;

end EVC_Test_Core;
