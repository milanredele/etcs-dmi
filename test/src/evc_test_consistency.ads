--  ETCS on-board (EVC)
--  Phase E6: the consistency of a balise group's message (SUBSET-026
--  3.16.1, 3.16.2.4): the check of a passage (EVC_Balise_Groups) and the
--  record 12 of its reaction (EVC_JRU_Messages).

package EVC_Test_Consistency is

   procedure Scenario_Message_Consistency;
   procedure Scenario_Message_Duplicates;
   procedure Scenario_Consistency_Record;
   procedure Scenario_Duplicated_Pair;
   --  Through EVC_Core: "Trackside malfunction" for default balise
   --  information (3.16.2.4.9)
   procedure Scenario_Default_Balise;
   --  Through EVC_Core: the reactions to an inconsistent message
   --  (3.16.2.4.1, 3.16.2.4.4, 3.16.2.5.1), Linking_Shortening
   procedure Scenario_Consistency_Reactions;
   --  Through EVC_Core: the message consistency reaction by mode, SR
   --  among them and PT excepted, against the linking reaction's modes
   --  (3.16.2.4.4, 3.16.2.5.1, 4.4.14.1.9, 3.16.2.6.2)
   procedure Scenario_Consistency_Modes;
   --  Through EVC_Core in a level 2 session: the balise group errors
   --  reported to the RBC, M_ERROR 0, 1, 2 and 7 (3.16.4.1)
   procedure Scenario_Consistency_Error_Report;
   --  Non Leading and Passive Shunting: an unlinked group's message
   --  inconsistent recorded (JRU 12), no service brake (4.4.15.1.10,
   --  4.4.20.1.15)
   procedure Scenario_Consistency_NL;
   --  3.16.2.4.1 b), 3.16.2.4.4 b), 3.16.2.5.1 b), 3.16.2.2.1: a balise
   --  detected without a decoded telegram
   procedure Scenario_Consistency_Undecoded;
   --  6.6.3.4.5 [2], 6.6.5.3.7 [3], 6.6.5.4.6 [2]: the error reports by
   --  the version of the RBC
   procedure Scenario_Error_Report_Version;
   --  3.4.4.4.6 c): the expectation window of a group whose message is
   --  inconsistent no longer supervised, the next one's supervised
   procedure Scenario_Inconsistent_Next_Window;

   --  3.16.2.4.8.1, 3.16.2.4.9: the default balise information of a
   --  duplicated pair kept, the driver informed once per group
   procedure Scenario_Duplicated_Default;

   --  A default telegram of a duplicated pair read alone used as
   --  received; the counter of the default telegram of a pair read whole
   --  left out whatever the order (3.16.2.4.7, 3.16.2.4.8.1)
   procedure Scenario_Default_Telegram_Used;

   --  A group read during a movement opposite to the authorised
   --  direction, its message inconsistent: no reaction, no record, the
   --  window of a linked group as before; read forwards, the reaction
   --  (3.14.3.6, 3.17.3.3, 3.16.2.5.1)
   procedure Scenario_Reverse_Inconsistent;

   --  A group of a system version X above the highest supported, read in
   --  level 1 FS during a movement opposite to the authorised direction:
   --  ignored, no trip; read forwards: the trip (3.17.3.3, 3.14.3.6,
   --  3.17.3.5 d))
   procedure Scenario_Reverse_Version;

end EVC_Test_Consistency;
