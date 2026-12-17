--  ETCS on-board (EVC)
--  Phase E5, the authority by radio half (e5/authority,
--  EVC_Radio_Authority): the MA by radio (messages 3 and 33), the MA
--  request (message 132), the co-operative shortening (9, 137, 138) and
--  the emergency messages (15, 16, 18, 147). The session half is not in
--  these scenarios: a session is put into the state they need through
--  the writers of EVC_Radio (Establish), the on-board is then driven
--  through its ports only. Level 2 is set by the test entry of the core
--  (EVC_Core.Set_Mode_For_Test), the level table having level 2 "not
--  available" until the session half makes it selectable.
--  Run by evc_test (test/src/evc_test.adb); shared machinery is in
--  EVC_Test_Support.

with EVC_Bytes;
with Interfaces;
with EVC_Test_Support;

package EVC_Test_Authority is

   procedure Scenario_Radio_MA;
   procedure Scenario_Radio_MA_Shifted;
   procedure Scenario_Radio_MA_Direction;
   procedure Scenario_MA_Request;
   procedure Scenario_MA_Request_Perturbation;
   --  3.16.3.4.5 b), 3.8.2.5.1: the service brake of T_NVCONTACT and no
   --  new message until standstill shorten the MA to the train, and the
   --  deletion asks for an MA
   procedure Scenario_Contact_Shortening;
   procedure Scenario_Shortening;
   procedure Scenario_Shortening_Cover;
   procedure Scenario_Emergency_Stops;
   procedure Scenario_LX_By_Radio;
   --  3.12.2.3 c), 3.12.2.4: route suitability data of message 24
   procedure Scenario_Suitability_By_Radio;
   --  8.7.9, 4.8.3 [3]: a track condition of message 24 to the stores
   procedure Scenario_Track_Condition_By_Radio;
   --  3.10.2.2 b) 2nd and 4th bullets: a conditional stop between the EOA
   --  and an SvL further (a danger point), and one beyond a LOA
   procedure Scenario_Conditional_Stop_Ends;
   procedure Scenario_SR_Authorisation;
   --  4.4.11.1.3 d): a "stop if in SR" group in the RBC's list passed
   procedure Scenario_SR_Stop_Listed;
   procedure Scenario_Trip_L2;
   --  4.8.4 [1]: the rows A [1] of PT, in level 1 rejected after message 6
   procedure Scenario_PT_Acceptance_Level;
   --  4.6.3 [11], 3.13.10.2.6 b): the level 2 trip for a group known by
   --  the linking to be at the EOA, read in release speed monitoring
   procedure Scenario_Linked_Group_At_EOA;
   --  5.8.4.1 f), g): the override ended by an MA of the RBC in level 2
   --  and by a group not in the SR list of packet 63
   procedure Scenario_Override_Ends_By_Radio;

   --  A.3.5.2: a group read in the cycle that passes the EOA, the LOA or
   --  the former EOA: its message taken first (its three examples)
   procedure Scenario_Group_Read_At_EOA;
   procedure Scenario_Shunting_L2;
   procedure Scenario_Radio_Acceptance;
   procedure Scenario_Transition_Buffer;
   --  4.8.3 [2], 4.8.5.5: a balise level crossing kept in level 0 for
   --  the transition to level 2
   procedure Scenario_L2_Balise_Buffer_LX;

   --  4.8.5.1, 4.8.5.3, 4.8.5.5: radio and balise sets in one transition
   --  buffer of three, released in the order received
   procedure Scenario_Transition_Buffer_Order;
   procedure Scenario_PBD_By_Radio_Buffered;
   procedure Scenario_Buffer_Three_Sets;
   procedure Scenario_Own_Units_Stored;
   procedure Scenario_Released_Linking;
   --  A.3.4.1.3 [8]: a text starting beyond the new SvL deleted by a
   --  shortened MA, one starting before it kept
   procedure Scenario_Text_Shortening;
   --  A.3.5.1 3rd bullet: a text's start passed, the train rolled back
   --  in rear of it and forward again: neither reverted nor shown twice
   procedure Scenario_Text_Roll_Back;

   --  A.3.5.1 3rd bullet: a text ended at its end location, the train
   --  rolled back in rear of it and forward again: not shown again
   procedure Scenario_Text_Stop_Roll_Back;

   procedure Scenario_Start_After_Ack;

   --  B081, 3.8.2.4: the MA request on "track ahead free up to the level
   --  2 transition location" (packet 90) in level 1
   procedure Scenario_TAF_Up_To_L2;
   procedure Scenario_Track_Ahead_Free;
   procedure Scenario_TAF_Roll_Back;
   --  3.11.5.13, 4.8.3 [8]: packet 64 of message 24 stores the
   --  inhibition of revocable TSRs from balises in level 2: a revocable
   --  TSR of a group read then is rejected, a non revocable one taken;
   --  entering level 1 deletes it (4.9.1.3.1), the next group's revocable
   --  TSR is taken; entering SR deletes it (4.10.1.3), the session with
   --  its RBC terminated too (3.11.5.14 a); not taken in level 1 (R [2])
   procedure Scenario_TSR_Inhibition;
   --  3.11.5.14 b): the inhibition stored with an RBC transition order
   --  (packet 131) is deleted when the max safe front end crosses the
   --  RBC/RBC border, the session with its RBC still established; the
   --  deletion kept over a roll-back behind the border
   procedure Scenario_TSR_Inhibition_Border;
   --  A.3.5.1 3rd bullet over a relocation: a text's start passed, the
   --  relocation on a linked group puts the front end in rear of it
   procedure Scenario_Text_Relocated;
   procedure Scenario_Text_Stop_Relocated;
   --  3.12.3.4, ERA_ERTMS_015560 5.4.1.9, 5.4.1.10, SUBSET-027 4.3.1.1:
   --  the texts to be acknowledged sent and recorded one at a time, a text
   --  without acknowledgement once none awaits it
   procedure Scenario_Texts_Held;
   --  ERA_ERTMS_015560 8.2.3.4.8 a), 5.4.1.10, SUBSET-027 4.3.1.1: a text
   --  without acknowledgement already shown revoked, and its end of
   --  display recorded, when a text to be acknowledged is sent; sent and
   --  recorded again once that one is acknowledged
   procedure Scenario_Texts_Hidden;
   --  A.3.5.1 9th bullet over a relocation: the track ahead free request's
   --  beginning passed, the relocation puts the front end in rear of it
   procedure Scenario_TAF_Relocated_In_Rear;
   --  Message 34 referring to the group 10 of country 123: the display
   --  from Begin_M to Begin_M + Len_M metres beyond it
   function TAF_Message (Begin_M, Len_M : Natural)
     return EVC_Bytes.Byte_Array;

   --  For EVC_Test_Levels (e5/levels): the session 1 with the RBC 123/1
   --  established through the writers of EVC_Radio, the Train Data
   --  acknowledged; message 3 referring to the group NID_BG of country
   --  123 with the MA of Lengths (MA_Of), an SSP and a gradient
   procedure Establish_Session;
   function Radio_MA (NID_BG  : Natural;
                      Lengths : EVC_Test_Support.Nat_List)
     return EVC_Bytes.Byte_Array;
   --  The same with packet 140 (the train running number TRN)
   function Radio_MA_TRN (NID_BG  : Natural;
                          Lengths : EVC_Test_Support.Nat_List;
                          TRN     : Interfaces.Unsigned_64)
     return EVC_Bytes.Byte_Array;
   --  The same with packet 5 after its profiles, linking the group Id at
   --  D_Link metres (accuracy 10 m, no linking reaction) when Id is not 0,
   --  time-stamped Ago_Ms before now (3.16.3.3.3: a later message of the
   --  same cycle needs a later stamp)
   function Radio_MA_Linked (NID_BG  : Natural;
                             Lengths : EVC_Test_Support.Nat_List;
                             Id, D_Link : Natural;
                             Ago_Ms  : Natural := 0)
     return EVC_Bytes.Byte_Array;
   --  For EVC_Test_Position (e5/radio-geo-buffer): level 1 in FS, the
   --  session established and the Train Data acknowledged, the group 10
   --  at 100 m announcing level 2 at 400 m, passed
   procedure Start_L2_Announced;

   --  3.6.3.1.3: packets 57 and 63 by the train orientation
   procedure Scenario_Parameters_Direction;
   procedure Scenario_SR_List_Direction;

   --  4.8.3 [3] applied to the packet, not to its message
   procedure Scenario_Train_Data_Per_Packet;
   --  4.8.3 [3] second bullet: the four values changed and sent again
   procedure Scenario_Train_Data_Changed;

   --  6.6.2.2.1, 6.6.2.2.2: "stop if in SR" trips with X = 1 whatever
   --  the RBC's list
   procedure Scenario_SR_Stop_Version;

   --  4.8.4, the row Fixed Text Information: a text of a message 24 in
   --  level 2 is rejected in SH (R) and not kept for a later mode, taken
   --  and shown in FS (A)
   procedure Scenario_Radio_Text_Mode;

   --  6.6.3.4.5 [4], 6.6.3.4.1.4: the MA request to an RBC of 1.0 in its
   --  layout, Q_TRACKDEL for Q_MARQSTREASON; to 2.0 and 3.0 unchanged
   procedure Scenario_MA_Request_Version;

   --  6.6.3.4.5 [5]: the acknowledgement of an emergency stop to an RBC
   --  of 1.0 by the table of X = 1; to 3.0 unchanged
   procedure Scenario_Emergency_Stop_Version;

   --  3.9.3.14, 3.8.4.6.5 c), 3.9.3.15: the infill MA of a radio infill
   --  unit (message 37) joined to the MA from the next main signal's
   --  group its packet 136 names, as an infill balise group's; an older
   --  time stamp, a group the linking does not hold, a group already
   --  read, level 2: not taken
   procedure Scenario_Infill_MA_By_Radio;

   --  3.7.3.1 n): the linking of a message 37 of a radio infill unit
   --  replaces the stored linking from the group its packet 136 names; a
   --  group the linking does not hold, level 2: not taken
   procedure Scenario_Infill_Linking_By_Radio;

   --  A.3.4.1.3 [8]: a text shown by its mode before its start location,
   --  braking for want of an acknowledgement, deleted with its brake by
   --  an MA shortened in rear of its start; one starting in rear of the
   --  new SvL kept, braking until acknowledged
   procedure Scenario_Text_Braking_Shortened;

   --  5.11.4.3: in level 2 and PT, a transition to level 0 announced by
   --  the RBC is executed: D085 of 5.11.2.2, mode UN
   procedure Scenario_PT_Level_0;

   --  4.8.3, the row "LSSMA display toggle on order", From RBC, level 2
   --  (A [3] [5]): rejected while an emergency stop is accepted and not
   --  revoked ([5]), taken without a stop and after the revocation; the
   --  toggle off order (A, no [5]) taken under the stop
   procedure Scenario_LSSMA_Under_Stop;
   --  3.16.1.1, 3.16.1.4, 3.16.3.1.1.2: a radio message 3 whose gradients
   --  have no room, with an MA shorter than the one held: refused as a
   --  whole, the stores unchanged, M_ERROR 3 to the RBC and no
   --  acknowledgement (3.16.3.5.1); received at standstill, the MA held
   --  withdrawn to the train by the next cycle and the train moving off
   --  braked (the user's decision of 2026-12-17); the controls, the
   --  same gradients without an MA (reported, nothing shortened) and the
   --  same message with room (taken and acknowledged)
   procedure Scenario_Store_Full_Radio;
   --  4.8.3 [2], [5], 4.8.5.6 b): the RBC's toggle on order held for an
   --  announced level 2 rejected at its release while an emergency stop
   --  is accepted and not revoked; taken without the stop
   procedure Scenario_LSSMA_Held_Under_Stop;
   --  4.8.3, From RBC No: an RIU's toggle on order in level 1 taken under
   --  an emergency stop kept from level 2 (A without [5]); the RBC's in
   --  level 2 under the same stop rejected ([5])
   procedure Scenario_LSSMA_RIU_Under_Stop;

end EVC_Test_Authority;
