--  ETCS on-board (EVC)
--  the installation configuration (EVC_Config): data, not code --
--  the byte image and its checks, EVC_Core.Configure, and every
--  field the supervision or the position reads.
--  Run by evc_test (test/src/evc_test.adb); shared machinery is in
--  EVC_Test_Support.

package EVC_Test_Config is

      procedure Scenario_Config_Image;
      procedure Scenario_Config_Core;
      procedure Scenario_Config_Behaviour;
      --  3.18.5.1: the zones of the image of format version 3, the
      --  calendar of the EU summer time
      procedure Scenario_Config_Zones;
      --  3.18.3.2 c) 1st bullet, 3.13.2.2.2.1: the image of format version
      --  4 carries the traction cut-off time; version 3 keeps the default
      procedure Scenario_Config_Traction;
      --  3.18.3.2.1, SUBSET-034 2.6.4.1: the image of format version 5
      --  carries the Train Data sets of the train configurations; a set
      --  out of its ranges or a configuration number twice refuses it
      procedure Scenario_Config_Sets;
      --  3.4.5.1.6: the image of format version 6 carries the Euroloop
      --  antenna; version 5 keeps the balise antenna's
      procedure Scenario_Config_Loop;
      procedure Scenario_Config_Brake_Factors;
      --  3.13.2.2.3.1.9, 3.13.2.2.9.2.1: the image of format version 8
      --  carries Kn+, Kn- and the normal service sets of a lambda train
      procedure Scenario_Config_Lambda_Image;
      --  3.13.8.5.2, 3.13.9.3.5.4: the guidance curve of that train
      procedure Scenario_Config_Lambda_GUI;
      --  3.13.2.2.9.2.1, 3.13.2.2.9.2.2: Kn+ and Kn- up to eight steps
      procedure Scenario_Config_Kn_Steps;
      --  CRC_32 by its table against the bitwise CRC-32: every byte
      --  value, the check value, random buffers
      procedure Scenario_Config_CRC_Table;
      --  No_Gamma, written with static values to be in the flash, equal
      --  to the defaults of Gamma_T (the variable of the loaded gamma
      --  train starts from those defaults)
      procedure Scenario_Config_No_Gamma;

end EVC_Test_Config;
