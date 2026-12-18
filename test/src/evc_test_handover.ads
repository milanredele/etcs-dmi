--  ETCS on-board (EVC)
--  Phase E5 (e5/handover): the RBC/RBC handover of SUBSET-026 3.15.1.3
--  and 5.15.1.4 (EVC_Sessions.Handover), driven through the ports (the
--  RTM messages of two RBCs, balise groups with packet 131).
--  Run by evc_test (test/src/evc_test.adb); shared machinery is in
--  EVC_Test_Support.

package EVC_Test_Handover is

   --  An order by radio: the second session, Train Data, reports to
   --  both, the transition buffer, the border, the switch, the
   --  termination by the Handing Over RBC; an order replaced
   procedure Scenario_Handover_Radio;

   --  An order by balise group with packet 42 for the Accepting RBC
   --  (4.8.3 [14]), at once (3.15.1.3.7); one session only (3.15.1.3.2);
   --  3.15.1.3.9
   procedure Scenario_Handover_Balise;

   --  S776cef6c, 4.8.2.1 c), 4.8.5.2, 3.12.3: a text message of the
   --  Accepting RBC before the switch, shown after it
   procedure Scenario_Handover_Text;

   --  e4/ls-display-2 (B092), 4.8.2.1 c) exception 2: the LSSMA display
   --  toggle order of the Accepting RBC rejected, also when released
   procedure Scenario_Handover_LSSMA;

   --  3.15.1.3.8 b), 4.10 (the row of the RBC transition order),
   --  3.5.3.4 f): the retained contact of the Handing Over RBC used to set
   --  its lost session up again, then deleted by a mode of 4.10
   procedure Scenario_Handover_Deletion;

   --  3.15.1.3.4.1: End of Mission while connected to both RBCs
   procedure Scenario_Handover_EoM;

   --  3.5.7.5, 3.5.7.6: the indication of the safe radio connection while
   --  the Accepting RBC is not set up: lost, released (Table 1)
   procedure Scenario_Handover_Indication;

   --  3.5.3.4.1, 3.5.3.4.2 b), 3.15.1.3.7: an order naming the RBC in
   --  session: no second session; set up again after its termination
   procedure Scenario_Handover_Same_RBC;

   --  3.5.3.7.4.1 with 3.15.1.3.1 a): the Accepting RBC's session set up
   --  again without its 38, the supervising one kept (3150100_01)
   procedure Scenario_Handover_Ack_Missing;

   --  3.15.1.3.1 c), 3.15.1.3.9: the min safe rear end past the border
   --  reported, the report repeated, then the session terminated
   procedure Scenario_Handover_Rear_Repeat;

   --  B121, 4.8.2.1 c) exception 2: the request to shorten the MA, the
   --  revocation of an emergency stop of the Accepting RBC are rejected,
   --  not taken at the switch
   procedure Scenario_Handover_Exception_2;
   --  3.16.3.4.1.2
   procedure Scenario_Handover_Contact;
   --  3.5.3.8 f)
   procedure Scenario_Handover_Rear_Border;

   --  3.15.1.1.6, 3.15.1.3.1 a), 3.5.3.8 f): an RBC transition order while
   --  the set-up with the first RBC is unanswered: the session with the
   --  order's RBC is the Accepting one and is kept past the border
   procedure Scenario_Handover_Unanswered_Rear;
   --  3.6.5.1.4 e), 3.15.1.3.1 c), 3.15.1.3.4: the report in the cycle
   --  the min safe rear end passes the border, to both RBCs
   procedure Scenario_Handover_Rear_Report;
   --  A.3.5.1 6th bullet: the border passed by the front, then by the
   --  rear, each followed by a roll back in rear of it and forward again
   procedure Scenario_Handover_Roll_Back;

   --  3.15.1.3.3, 3.18.3.4: the Train Data to the Accepting RBC sent
   --  once its session is established, not repeated to the Handing
   --  Over RBC that acknowledged its own, also after the Accepting
   --  session's end
   procedure Scenario_Handover_Train_Data_Once;

   --  3.15.1.3.1 c), 3.15.1.3.2.2, 3.15.1.3.4: after the switch a group
   --  past the border orders the transition at once to the RBC already
   --  supervising: the border kept, the min safe rear end's report to
   --  the Handing Over RBC, the reports to both until then
   procedure Scenario_Handover_Order_Again;

   --  3.6.3.1.4, 3.12.3.4.3.1.3, 3.15.1.3.6: the Accepting RBC's fixed
   --  texts referred to an LRBG "unknown" without a location
   --  sub-condition, stored until the switch: the one valid for both
   --  directions shown at the switch, the one valid for the nominal
   --  direction rejected
   procedure Scenario_Handover_Text_No_LRBG;

   --  3.18.3.4, A.3.1: the Train Data (message 129) not acknowledged:
   --  sent once and repeated three times 15 s apart, then no more
   procedure Scenario_Train_Data_Repeats;

   --  3.6.5.1.4 h), 3.15.1.3.3, 3.15.1.3.4: the session with the
   --  Accepting RBC established, its Train Data then a position report
   --  to both RBCs
   procedure Scenario_Handover_Session_Report;

   --  3.6.5.1.4 l), 3.16.4.1, 3.15.1.3.4: connected to both RBCs, a
   --  balise group error reported to both
   procedure Scenario_Handover_Error_Report;

   --  A.3.5.1 6th bullet over a relocation: the border passed by the
   --  max safe front end, the relocation on a linked group puts it in
   --  rear of the border, forward again
   procedure Scenario_Handover_Relocated;
   --  3.16.3.1.1.2, 3.15.1.3.4: connected to both RBCs, an inconsistent
   --  radio message of either RBC reported to both
   procedure Scenario_Handover_Message_Error;

   --  4.8.3 [3] first bullet, "in the ongoing communication session",
   --  3.15.1.3.3: the Accepting RBC's level crossing rejected until its
   --  own acknowledgement of the Train Data, the Handing Over RBC's taken
   procedure Scenario_Handover_TD_Per_Session;

   --  4.8.3 [3] second bullet per RBC: both RBCs acknowledged the Train
   --  Data, the driver changes the axle load category: the RBC sent the
   --  changed values has its information rejected until its message 8,
   --  the RBC that acknowledged the values it was sent keeps its own
   procedure Scenario_Handover_TD_Values_Per_RBC;

   --  4.10 (the row "RBC transition order"), 3.15.1.3.8 b): the order
   --  deleted by a mode change while its border is ahead: the border
   --  goes with it, the rear end passing the old location neither aborts
   --  a session being established (3.5.3.8 f) nor is a location to report
   --  (3.15.1.3.1 b, c)
   procedure Scenario_Handover_Deleted_Border;

   --  3.18.3.4 with 3.15.1.3.5: the changed Train Data sent to both RBCs,
   --  acknowledged by the Handing Over RBC only after the switch; its
   --  level crossing then, and its order to terminate
   procedure Scenario_Handover_TD_Late_Ack;

   --  3.11.5.14 with 4.10: the order deleted on entering TR, the max safe
   --  front end past its border in the next cycle: the inhibition of
   --  revocable TSRs is kept
   procedure Scenario_Handover_Deleted_Border_TSR;

   --  3.5.3.7.4.1 with 3.5.3.8 f): the Handing Over RBC's session
   --  terminated to be established again; the min safe rear end past the
   --  RBC/RBC border while message 156 is repeated: no session with the
   --  Handing Over RBC set up again
   procedure Scenario_Handover_Pending_Rear;

   --  3.5.3.7.4.1 with 3.5.3.8 e): the supervising RBC's session
   --  terminated to be established again; an order to switch to an
   --  Accepting RBC while message 156 is repeated: the session set up
   --  again beside the Accepting RBC's
   procedure Scenario_Handover_Pending_Accepting;

   --  A.3.4 [1] with 3.8.5.1.5: an RBC message repeating its transition
   --  order with the MA shortened in rear of the order's border: the
   --  message's own order kept, the handover performed at its border
   procedure Scenario_Handover_Shortened_Repeat;

end EVC_Test_Handover;
