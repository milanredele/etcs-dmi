--  ETCS on-board (EVC)
--  phase E1: the ERTMS/ETCS language (evc/language) -- packets,
--  telegrams and messages built, parsed, damaged, and received by
--  the core on the BTM and RTM ports.
--  Run by evc_test (test/src/evc_test.adb); shared machinery is in
--  EVC_Test_Support.

package EVC_Test_Language is

      procedure Scenario_Packet_Round_Trips;
      procedure Scenario_Telegram;
      procedure Scenario_Telegram_Versions;
      procedure Scenario_Message_Versions;
      procedure Scenario_Telegram_Damaged;
      procedure Scenario_Message;
      procedure Scenario_Telegram_Length;
      procedure Scenario_Spare_Values;
      procedure Scenario_Senders;
      procedure Scenario_Received;
   procedure Scenario_Version_Tables;

   --  6.5.1.5.27.1 .. 3, 6.5.1.5.34.1, 6.5.1.5.34.4, 6.5.1.5.35.2,
   --  6.5.2.3.5.1, 6.5.2.3.6.1, 6.5.2.3.8.2, 6.5.2.3.9.2: the tables of
   --  what the on-board sends by the version of its receiver, code by
   --  code, and the packets 0 and 4 judged by them
   procedure Scenario_Version_Send_Tables;

   --  6.5.1.5.34.4: a field of a message judged by the version of its
   --  receiver, the 147's Q_EMERGENCYSTOP
   procedure Scenario_Version_Message_Fields;

   --  6.5.2.3.1.2.1: a packet 67 in a message of an RBC of 2.0 or 2.1
   procedure Scenario_Packet_67_By_Version;

   --  ETCS_Bits.Read reads what the bit-by-bit reading read (SUBSET-026
   --  7.3.2.10: the most significant bit of a byte first), at every
   --  position and width of a string, and fails past its end
   procedure Scenario_Bits_Read_Equal;

end EVC_Test_Language;
