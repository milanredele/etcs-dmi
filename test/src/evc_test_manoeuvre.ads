--  ETCS on-board (EVC) regression: Supervised Manoeuvre (SUBSET-026
--  4.4.21, 5.21) and the safe consist length it needs (3.18.3.2 b)

package EVC_Test_Manoeuvre is

   --  3.18.3.2 b) 1st bullet: the safe consist length of the TIU
   --  (EVC_Ports signal 15) taken, its frame checked; 3.18.3.2.5 kept
   --  when it becomes unavailable; 3.18.3.5 a) b) no valid Train Data
   --  and no driver entry with a length in front of the engine;
   --  3.18.3.2.4 the train length of the consist; the MSG_ONBOARD bits
   --  of DMI Table 33 #11
   procedure Scenario_Safe_Consist;

   --  4.6.3 [83], 4.6.2: the safe consist length in front of the engine
   --  becoming different from zero with valid Train Data: to Stand-By
   --  from SR and from Unfitted, the Train Data invalid (3.18.3.5 a));
   --  without valid Train Data, or a length in rear only, no transition
   procedure Scenario_Consist_To_Stand_By;

   --  3.18.3.10: in level 2 with a session, the length in front of the
   --  engine that brings SB by [83] from FS is sent by message 133 once
   --  in SB
   procedure Scenario_Consist_To_Stand_By_L2;

   --  5.21.2.2 S0 to S050, E215 / A220, 5.21.4.1: the request for
   --  Supervised Manoeuvre (message 131), the answer matched by its time
   --  stamp (4.8.4 [14]), SM refused, the repetitions without an answer
   procedure Scenario_SM_Request;

   --  5.21.2.2 E115, D080, A050, 4.6.3 [81], 4.8.3 / 4.8.4: message 4
   --  answering the request authorises SM
   procedure Scenario_SM_Authorisation;
   --  4.8.3 [5], 3.10.2.4: message 4 rejected while an emergency stop is
   --  accepted and not revoked, taken after the revocation
   procedure Scenario_SM_Under_Stop;
   --  4.8.3 [17]: message 4 rejected while a message 133 is not
   --  acknowledged ends the wait; message 4 with the same request's time
   --  stamp taken after the acknowledgement (4.8.4 [14], SUBSET-076
   --  4080300_21)
   procedure Scenario_SM_Consist_Keeps_Request;
   --  4.8.4 [14]: message 4 answering the last request sent, with no new
   --  selection, after an answer rejected by 4.8.3 [4], [5] or [17] ended
   --  the wait; one with an older request's time stamp
   procedure Scenario_SM_Stamp_Rule;

   --  4.8.3 [4], 4.6.3 [81]: an SM authorisation whose MA is rejected
   --  (the gradient short of it) leaves the mode; the same one with the
   --  gradient covering it is taken
   procedure Scenario_SM_Rejected_MA;

   --  4.8.3 [4], 5.21.2.2 A075, 3.7.3.4 b): an SM authorisation opposite
   --  to the train orientation whose MA is rejected changes nothing of
   --  the position, the orientation and the stored information. Not
   --  called from evc_test: red on the on-board of today from FS (the MA
   --  and the track description deleted, then TR), B9745
   procedure Scenario_SM_Opposite_Rejected;

   --  4.6.3 [81]: the verdict on the MA of the message 4 itself, not on
   --  another message's MA of the same cycle
   procedure Scenario_SM_Verdict_Per_Message;

   --  3.18.3.9, 3.18.3.2.4: the default Train Data in SM
   procedure Scenario_SM_Default_Data;

   --  4.4.21.1.5, 4.4.21.1.6: "Entering SM" while the SSP and gradient do
   --  not cover the consist
   procedure Scenario_SM_Entering;

   --  3.18.3.10: the safe consist length information for SM
   procedure Scenario_SM_Consist_Info;

   --  3.6.5.2.5 Table 2c with Supervised Manoeuvre: [10] an SM
   --  authorisation changing the train orientation, from "confirmed by
   --  external source" to "no information"; [3] not after it until the
   --  driver confirms; [3] with the safe consist length only once its
   --  information for SM (133) is acknowledged (3.18.3.10.1)
   procedure Scenario_SM_Integrity;

   --  3.15.1.3.3: message 133 to the Accepting RBC in SM
   procedure Scenario_SM_Handover;

   --  3.17.2.8 e): the RBC/RBC border in SM with a consist in front of
   --  the engine, no session with the Accepting RBC
   procedure Scenario_SM_Border_Engine;

   --  4.4.21.1.9: the SM authorised direction to the DMI
   procedure Scenario_SM_Direction;
   procedure Scenario_SM_Brake_Reasons;

   --  3.14.1.11.1, 3.14.1.11.2, 4.12.1.2 Table: a protection's brake over
   --  a mode change, kept where the cell is M, revoked where it is R
   procedure Scenario_Brake_Reason_Mode_Change;

   --  4.8.4 [1]: in PT the exit from TR with a more recent time stamp
   procedure Scenario_SM_Post_Trip;

   --  5.4.3.2 S10: in the Start of Mission in level 2 the driver selects
   --  SM (E34), refused by the RBC back to S10 (E35), then authorised
   procedure Scenario_SM_Start_Of_Mission;

   --  4.8.4.2 Table-footnote [12]: in SM a balise group's order to
   --  establish a session with another RBC is rejected (no session, the
   --  contact unchanged), an order to terminate is taken
   procedure Scenario_SM_Session_Order;

   --  3.6.4.1.5 last sentence: gamma 1 in Stand-By without valid Train
   --  Data with the safe consist length, in a Supervised Manoeuvre
   --  request and from the first authorisation to Non Leading
   procedure Scenario_SM_Gamma;

   --  4.4.21.1.13, 4.4.8.1.4: the TIU output "ready for remote shunting"
   --  with the engine orientation against the MA's direction
   procedure Scenario_SM_Remote_Shunting;
   procedure Scenario_SM_Consist_Rejects;

   --  6.6.4.3.1, 6.6.2.3.7: with an RBC of 2.1 supervising, no Supervised
   --  Manoeuvre ('Initiate SM' starts nothing); 6.6.3.4.1.3, 6.6.5.3.4:
   --  in SM a session established with an RBC of 2.0 is terminated right
   --  after its 159, and gets no 133 (6.6.3.4.1.6); one of 3.0 is kept
   procedure Scenario_SM_Older_RBC;

   --  6.6.4.1.1, 6.6.2.1.2, 6.6.4.2.1, 6.6.2.2.3: in Stand-By in level 2
   --  without valid Train Data with the safe consist length (30 m in
   --  front of the engine), with an RBC of 3.0 the front end, the train
   --  length, the gamma terms and the integrity information by the
   --  consist (3.6.1.3.4, 3.6.4.1.5, 4.4.7.1.6 b)); with an RBC of 2.1
   --  the engine's front end and length, no gamma, no integrity
   --  information
   procedure Scenario_SM_Engine_Front;

   --  The speed limit of SM always given from trackside (3.11.7.1.2):
   --  V_SM of the authorisation (8.7.2.1, 7.5.1.170.1) the ceiling of the
   --  MRSP in SM (4.5.2 Figure 1), its overspeed, warning and intervention
   --  by the margins of 3.13.9.2; a new authorisation at standstill
   --  (4.4.21.1.10) gives its own V_SM in the cycle it is taken
   procedure Scenario_SM_Speed;

   --  The override speed limit (3.11.10.1) an element of the ceiling in
   --  SH, SR and UN only (4.5.2 Figure 1, its row of the override related
   --  speed restriction; 4.5.2.1): the override selected in SR with
   --  V_NVSUPOVTRP below V_SM, then SM by [81], whose MA of the RBC ends
   --  the override (5.8.4.1 f)), V_SM the ceiling; selected in SR again,
   --  then SB by [28], a mode the override outlives (no end condition of
   --  5.8.4.1 met, as in NL by [46]), its speed no element of the
   --  ceiling there; in SH and UN the override speed under the mode's own
   --  while the override is active
   procedure Scenario_Override_SM;

   --  The request for Supervised Manoeuvre awaiting the RBC's reply
   --  (5.21.2.2 S050) when the mode changes, FS to SR by the driver's
   --  Override at standstill: the reply is judged in the new mode
   --  (4.8.4 'SM Authorisation', SR: A [14])
   procedure Scenario_SM_Request_Mode_Change;

end EVC_Test_Manoeuvre;
