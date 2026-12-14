--  ETCS on-board (EVC)
--  The End Of Loop Marker information (SUBSET-026 3.4.5.1, EVC_Loop),
--  driven through the ports: a balise group with a packet 134, the
--  train running through the loop area or reversing in it.
--  Run by evc_test (test/src/evc_test.adb); shared machinery is in
--  EVC_Test_Support.

with Interfaces;

package EVC_Test_EOLM is

   --  A group NID at At_M with the EOLM of loop Loop on the key Key, its
   --  area D_M + L_M metres from the group; Link_M > 0: linked to the
   --  group Link_NID at Link_M metres (Q_LOCACC Locacc); Q_LOOPDIR the
   --  loop's orientation against the group's; for the track of
   --  EVC_Test_Support (Start_X)
   procedure EOLM_Group (NID       : Natural;
                         At_M      : Interfaces.Integer_64;
                         Loop_Id   : Natural;
                         D_M, L_M  : Natural;
                         Key       : Natural;
                         Link_M    : Natural := 0;
                         Link_NID  : Natural := 0;
                         Locacc    : Natural := 5;
                         Q_DIR     : Natural := 2;
                         Q_LOOPDIR : Natural := 1);

   --  3.4.5.1.4 one EOLM at a time, 3.4.5.1.5 its area, 3.4.5.1.6 its
   --  deletion by the loop antenna (through, reversing, relocated by
   --  linking, the loop antenna of the configuration), 4.8.4 and
   --  4.10.1.3 the modes
   procedure Scenario_EOLM;

   --  3.4.5.1.3 the key of the stored EOLM told to the loop reader (the
   --  LTM port's output), 3.4.5.2.1 a loop message accepted only with
   --  the NID_LOOP of the stored EOLM, 3.4.5.2.2 from the cycle of its
   --  reception on
   procedure Scenario_Loop_Key;

   --  4.10 column NP, 4.11.1.1: the EOLM kept over No Power, invalid at
   --  the power-up, valid again with its key and its area when no cold
   --  movement is detected, deleted when one is
   procedure Scenario_EOLM_Kept;

   --  3.17.2.3, 3.17.2.6, 3.17.3.3, 3.17.3.6: the system version operated
   --  after a loop message: the X of an accepted one when higher, or at a
   --  country mismatch; another loop's message, or one of a higher X than
   --  the on-board's, changes nothing; the JRU header with the X operated
   procedure Scenario_Loop_Version;

   --  3.4.5.2.3 b), 3.6.2.3.1, 3.8.4.6.5 b), 3.9.2.11: the infill
   --  information of an accepted loop message (the packets after its
   --  packet 136) taken from the next main signal's group the 136 names
   --  as an infill balise group's, oriented by the loop's Q_LOOPDIR
   --  (3.6.3.1.1 c)), the section timers started at its reception; a
   --  group the linking does not hold, the group read, SR and level 2:
   --  not taken
   procedure Scenario_Loop_Infill;

   --  4.4.11.1.3.1 c), 4.4.11.1.3.1.1, 4.4.11.1.6.7, 4.8.3, 4.8.4.2 [6],
   --  5.8.3.8: the SR distance of a packet 13 of an accepted loop message
   --  taken in level 1 SR by the reference group that is the LRBG,
   --  counted from its location reference and kept over a new LRBG; the
   --  LRBG not listed, FS, level 2, the main signal's group read and
   --  override active: not taken
   procedure Scenario_Loop_SR;

   --  3.4.5.2.3 a), 3.6.3.1.1 c), 4.8.3: the non-infill information of
   --  an accepted loop message (a packet 70 without a packet 136) taken
   --  from the location reference of the group that gave the EOLM,
   --  whether that group is the LRBG or another group was read since
   --  (the text gives none: the user's decision)
   procedure Scenario_Loop_Other;

   --  3.16.1.1, 3.16.1.4: a loop message that brings a profile store
   --  one element more than it has room for is ignored as a whole, with
   --  no reaction, as a radio infill message is (decision: the
   --  coordinator's, the user's confirmation pending); one that fits is
   --  taken
   procedure Scenario_Loop_Room;

   --  4.8.3 [1], 4.8.5.1, 4.8.5.5, 4.8.5.6: the infill information of a
   --  loop message read in level 2 with level 1 announced kept in the
   --  transition buffer, not used, and taken at the transition
   procedure Scenario_Loop_Infill_L2;

   --  3.7.3.1 n), 3.8.4.6.4: the linking after the packet 136 of a loop
   --  message taken as an infill balise group's, from the next main
   --  signal's group on; not taken when the stored linking does not hold
   --  that group; in level 2 with level 1 announced kept in the
   --  transition buffer and taken at the transition (4.8.3 [1])
   procedure Scenario_Loop_Linking;

   --  4.8.3 [1]: the non-infill information of a loop message read in
   --  level 2 with level 1 announced while the LRBG is not the group
   --  that gave the EOLM, beside an infill part kept in the transition
   --  buffer: not kept, and recorded for the juridical recorder (the
   --  restrictive information is not dropped without a trace)
   procedure Scenario_Loop_Other_L2;

   --  3.16.2.4.8, 3.16.2.4.9, 3.6.3.1.1 c): the driver informed
   --  ("Trackside malfunction") by a packet 254 of an accepted loop
   --  message valid by the loop's orientation; not by a loop message
   --  not accepted (3.4.5.2.1), nor by a 254 for the other direction
   procedure Scenario_Loop_Default;

end EVC_Test_EOLM;
