--  ETCS on-board (EVC)
--  Phase E5, the session and link half (EVC_Sessions): the communication
--  sessions of SUBSET-026 3.5 and the link supervision of 3.16.3, driven
--  through the ports (a balise group with packet 42, the RTM events and
--  messages).
--  Run by evc_test (test/src/evc_test.adb); shared machinery is in
--  EVC_Test_Support.

with EVC_Bytes;

package EVC_Test_Sessions is

   --  3.5.3 establishment by a balise group order, 3.16.3.3 and
   --  3.16.3.5, 3.5.5 termination by order, 3.5.5.6
   procedure Scenario_Session_Establish;

   --  3.5.3.7 d) no compatible version, 3.5.4 the connection lost and
   --  the session kept, then terminated after 5 minutes; 3.5.3.5.2 with
   --  one session
   procedure Scenario_Session_Lost_Version;

   --  3.16.3.4: T_NVCONTACT, its reaction train trip ([41]) and the
   --  release and set-up 60 s later
   procedure Scenario_Session_NVCONTACT;
   procedure Scenario_Session_NVCONTACT_Brake;
   --  3.16.3.4.5 b): the supervision stable at the standstill after the
   --  service brake of T_NVCONTACT and the shortening to the train
   procedure Scenario_Session_NVCONTACT_Standstill;
   procedure Scenario_Session_Indication;
   procedure Scenario_Session_Radio_Hole;

   --  Phase 2 (e5/session-3): 5.4.3.2 in level 2, 3.18.3.4, 5.5.3.1
   procedure Scenario_Session_SoM_Level_2;
   procedure Scenario_Session_TRN;
   --  e5/registration: 3.5.6, 3.18.4.3.6, 5.4.3.2 S4
   procedure Scenario_Session_Registration;
   --  5.4.3.2 D3 -> D7 -> S4 in level 2 without a known RBC contact
   procedure Scenario_SoM_S4_Without_Contact;
   --  e5/sr-proposal: 5.4.3.2 S21, E26 -> S24, E32
   procedure Scenario_SoM_L2_SR_Proposal;

   --  e5/mode-proposal: 5.4.3.2 S21, E27 -> S25, E33
   procedure Scenario_SoM_L2_Mode_Proposal;
   --  Message 3 referring to the group NID_BG of country 123: an MA of
   --  2000 m and, when Mode is not negative, a mode profile of M_MAMODE
   --  Mode (0 OS, 1 SH, 2 LS) from D metres (the MA of 5.4.3.2 E27)
   function MA_With_Profile (NID_BG : Natural;
                             Mode   : Integer;
                             D      : Natural) return EVC_Bytes.Byte_Array;
   procedure Scenario_SoM_L2_Session_Lost;
   --  e5/mode-proposal-2: 5.4.3.2 E27 / S25 with Shunting, E29 (an MA
   --  without a mode profile);
   --  5.11.2.2 S150 a) / S160 and S150 b) / S170 in PT level 2
   procedure Scenario_SoM_L2_Mode_Proposal_SH;
   procedure Scenario_SoM_L2_MA_Without_Profile;
   procedure Scenario_PT_L2_SR_Proposal;
   procedure Scenario_PT_L2_Mode_Proposal;
   --  e5/same-cycle: 5.4.3.2 E26 / E27, a message 2 and an MA with a mode
   --  profile in the same cycle (the MA wins)
   procedure Scenario_SoM_L2_Same_Cycle;
   --  e5/same-cycle: 5.4.3.2 E27 / S25 with Limited Supervision
   procedure Scenario_SoM_L2_Mode_Proposal_LS;
   --  5.4.5.3 a), 5.8.2.1: Override at S20 of the level 2 start of
   --  mission, not at S21
   procedure Scenario_SoM_L2_Override;
   procedure Scenario_SoM_L2_Override_Before_S10;
   procedure Scenario_SoM_L2_Override_From_S20;
   procedure Scenario_Session_SoM_Failures;
   procedure Scenario_Session_EoM;

   --  Phase 3 (e5/session-4): 3.6.5 the position reports
   procedure Scenario_Session_Reports;
   procedure Scenario_Report_Packet;
   procedure Scenario_Coordinate_Assignment;
   --  4.4.18.1.7: the position report in RV
   procedure Scenario_Report_Reversing;
   procedure Scenario_Session_Sleeping;
   --  4.4.6.1.6, 4.4.15.1.5, 4.4.6.1.10 c): a safety critical fault in
   --  SL or NL reported to the RBC by packet 4 (M_ERROR 6), the session
   --  opened for it in SL in level 2; none in PS
   procedure Scenario_Session_Fault;

   --  5.4.1.4: the session established at desk opening terminated
   procedure Scenario_Session_Desk_Opening;

   --  5.6.4.2, 5.6.4.3: the report of the mode change to SH repeated
   --  without the RBC's order to terminate, three times 15 s apart
   --  (A.3.1), the session terminated 15 s after the last; 5.11.4.1.1,
   --  5.11.4.1.2: the report of PT the same without message 6, none
   --  repeated once message 6 is received
   procedure Scenario_Mode_Report_Repeated;

   --  5.6.4.1.2: the request for shunting in level 2 without the RBC's
   --  answer after its repetitions: the request fails and the session is
   --  terminated
   procedure Scenario_SH_Request_Failed;
   --  3.12.3.5: message 158 at the driver's acknowledgement of a text
   --  message with a request to report it, to the RBC of the request
   procedure Scenario_Text_Ack_Report;

   --  3.6.5.2: the train integrity information of the position reports,
   --  confirmed by the driver and by the TIU, lost, unknown; the RBC bit
   --  of MSG_ONBOARD that enables the Train integrity button
   procedure Scenario_Train_Integrity;

   --  e5/error-report: 3.16.3.1.1.2, an inconsistent message reported to
   --  the RBC by packet 4 in message 136
   procedure Scenario_Session_Error_Report;
   --  3.16.3.1.1 a), 3.16.3.1.1.2: a message the Euroradio check failed
   --  (the RTM port's event 9 with its bytes) recorded, reported by
   --  M_ERROR 3, not evaluated
   procedure Scenario_Message_Failed_Check;
   --  e5/jru-radio: one JRU record of a message from the RBC (SUBSET-027
   --  record 9, event 3) per message received (3.16.3.1.1.2), at
   --  reception, whatever its later use
   procedure Scenario_Session_JRU_Received;
   --  3.6.1.7 / 3.18.3: the train length of the valid Train Data known to
   --  the position (EVC_Core.Sync_Train_Length), unknown again without them
   procedure Scenario_Train_Length_To_Position;
   --  3.5.3.4 c): a session for a mode change to report in level 2
   procedure Scenario_Session_Mode_Change;
   --  3.5.3.4 a), 5.4.3.2 S1, D7: after a power-up the session waits
   --  for the driver ID of the start of mission
   procedure Scenario_Session_Power_Up;
   procedure Scenario_Session_Mode_Change_Capped;
   procedure Scenario_Session_Lost_Send;

   --  e5/session-rows: 3.5.3.4 e) g) h), 3.5.3.8 a) b) g), 3.5.3.11
   procedure Scenario_Session_Abort_Desk;
   procedure Scenario_Session_Abort_EoM;
   procedure Scenario_Session_Short_Number;
   procedure Scenario_Session_SoM_Completed;
   procedure Scenario_Session_Hole_Rows;
   procedure Scenario_Session_Driver_Contact;
   --  3.16.3.4.1.3
   procedure Scenario_Session_Hole_Contact;
   --  3.16.3.3.2
   procedure Scenario_Session_Stamp_Increment;
   --  3.16.3.4.5 a)
   procedure Scenario_Session_NVCONTACT_Values;
   --  4.8.3 [14], [15], 4.8.4 [8]
   procedure Scenario_Session_Order_Rows;
   --  5.6.2.2 in level 2 to the RBC's order to terminate: the request for
   --  shunting, SH authorised, the mode change reported (no mission) or
   --  the End of Mission (a mission), the session terminated on the order
   procedure Scenario_Shunting_L2_Terminated;

   --  3.6.3.1.3: packet 58 by the train orientation
   procedure Scenario_Report_Parameters_Direction;

   --  3.16.3.4.3, 7.5.1.64: M_ERROR 5 once the connection is set up again
   procedure Scenario_Contact_Error_Report;

   --  3.16.4.1: a balise group error kept while the connection is lost
   procedure Scenario_Balise_Error_While_Lost;

   --  3.5.5.2 a), 3.5.7.4: an order to terminate a session whose safe
   --  radio connection is lost
   procedure Scenario_Session_Terminate_Lost;

   --  3.5.3.4 h), 3.5.3.4.2, DMI 11.2.1.6: the driver's RBC data of the
   --  RBC whose session is terminating
   procedure Scenario_Session_Entry_Terminating;

   --  3.5.3.4 d), DMI Table 50 D5 -> S8: the driver's selection of level
   --  2 in level 2 after the RBC's termination of the session
   procedure Scenario_Session_Level_2_Reselected;

   --  3.5.3.4 d), 3.5.3.4.2: the same selection while the session with
   --  the stored RBC terminates
   procedure Scenario_Session_Level_2_Reselected_Terminating;
   --  3.5.3.8 b), 3.5.3.4.2: that selection kept pending, then the End of
   --  Mission: no session opened after it
   procedure Scenario_Session_Level_2_Pending_EoM;

   --  5.4.5.3 i), 5.4.3.2 S1: a Set / Remove VBC taken at S1, S10 and
   --  S20 only, refused at S2, during the Train Data entry (S12), at S13
   --  and after 'Start'; DMI Table 36 #5, #6: MSG_ONBOARD national bit 5
   --  says which; SUBSET-027 4.3.1.1: a refused code is not recorded
   procedure Scenario_SoM_VBC_Steps;

   --  5.4.3.3 Table, 5.4.5.3 e): the level re-entered at S20 takes the
   --  RBC contact information valid to invalid
   procedure Scenario_SoM_Level_Reentered;

   --  3.17.3.11 b), c), 7.3.3.4, 8.4.4.1.1: an unknown packet and an
   --  unknown message from an RBC of 3.1 and of 3.0; the packet ignored
   --  from 3.1 only in a message that takes optional packets (8.4.4.4.1)
   procedure Scenario_Unknown_By_Version;

   --  3.5.6.7 b): an order to establish from trackside received while
   --  FRMCS is not registered leads to no request, also once the type
   --  changes to GSM-R; the next order opens the session
   procedure Scenario_Order_Not_Executable;

   --  6.6.3.4.2, 6.6.3.4.3 (an RBC of X = 1), 6.6.3.4.3.1 (X = 1, 2.0
   --  by 6.6.5.3.5, 2.1 by 6.6.5.4.4): the SoM position report without
   --  the Train Data, which follow as a 129; a train running number
   --  entered sent to an RBC of X = 1 as the Train Data, never as a
   --  packet 5; the number of the RBC (packet 140) sends nothing
   procedure Scenario_Session_TRN_Older_RBC;

   --  6.6.3.4.1.5: a text acknowledgement requested to be reported to an
   --  RBC of X = 1 sends no message 158; to one of 2.0 or 3.0 it does
   procedure Scenario_Text_Ack_Older_RBC;

   --  6.6.2.3.3 to 6.6.2.3.5 (X = 1), 6.6.4.3.2 (an RBC of 2.0 .. 2.2):
   --  the end of mission at a desk closure in level 2: the RBC's request
   --  awaited, the 150 repeated, the session terminated at the request;
   --  with 3.0 the end of the procedure (5.5.3.1.3)
   procedure Scenario_EoM_Older_RBC;

   --  6.6.5.5.4, 6.6.5.5.6 [3] (an RBC of 2.2), 6.6.3.4.5 [7] (X = 1,
   --  2.0 by 6.6.5.3.7 [4], 2.1 by 6.6.5.4.6 [3]): the SoM position report
   --  without valid Train Data carries no safe consist length
   procedure Scenario_SoM_Report_Consist_Older_RBC;

   --  3.9.3.4, 8.5.3, 7.4.2.37.1: a session whose peer is a radio infill
   --  unit: its messages read as an RIU's (message 37 and packet 143
   --  taken, message 3 refused), an RBC's the reverse; the RIU's session
   --  takes no role of 3.15.1; a packet 72 of 2.1 from an RIU of 2.1
   --  refused (7.4.2 "Transmitted by": balise, RBC)
   procedure Scenario_Session_RIU_Peer;

   --  3.9.3.5, 3.5.6.8, 4.8.3, 4.8.4: the order of a packet 133 of a
   --  balise group (Q_RIU 1): placed at D_INFILL from the group, the
   --  set-up at the location to the RIU on its number, then 155, the 32
   --  answered by the 159 alone; rejected in level 2, kept with level 1
   --  announced and executed in level 1; rejected in SH, without a
   --  registered mobile and with a packet 45 to a network not registered
   --  to; a second order: the first RIU's session terminated, the second
   --  established; no free session: the order held until one is
   procedure Scenario_Session_RIU_Order;

   --  3.9.3.16, 3.5.4.3 third bullet, 3.5.3.8 h), 5.5.3.1.2, A.3.4.1.3:
   --  the order of a packet 133 with Q_RIU 0 placed at D_INFILL from its
   --  group, the 156 to the RIU at the location and not before, the
   --  connection released after the 39; an order to establish and one to
   --  terminate kept side by side; the session ended when level 1 is
   --  left and at an End of Mission; an order not executed deleted
   --  beyond the new SvL of a shortened MA
   procedure Scenario_Session_RIU_End;

   --  3.9.3.10, 3.9.3.11: the message 153 to the RIU: the entry of the
   --  infill area once its session is established, the next main signal
   --  balise group read or missed, each once, to the RIU's session
   --  only; to an RIU of 2.1 in the coding of its version
   procedure Scenario_Session_RIU_Report;

   --  3.17.2.3, 3.17.3.7: in level 1 with X = 1 operated, the X of an
   --  RIU (its message 32) operated when higher; a group of 1.1 read
   --  after, the session terminated, an RIU of a lower X: the X kept
   procedure Scenario_Session_RIU_Version;

   --  8.5.3, 6.6.3.4.1, 3.9.3.14: to an RIU of 1.1 the 159 by its
   --  version; an inconsistent message of an RIU reported to it by a 136
   --  with a packet 4; on over a group, nothing else to the RIU but
   --  what 8.5.3 sends to one
   procedure Scenario_Session_RIU_Messages;

   --  SUBSET-027 4.2.4.5, 4.2.4.8: the messages to and from a session
   --  whose peer is an RIU recorded as the messages 5 and 8 with the
   --  RIU's identity (NID_C, NID_RIU); those of an RBC's session as the
   --  messages 10 and 9
   procedure Scenario_Session_RIU_Records;

   --  3.9.3.10 b), A.3.4.1.3: the area of an order kept until its exit is
   --  reported: its next main signal balise group carrying a new order
   --  to the same RIU, or the order to terminate its session (the exit
   --  before the 156); the area of an order deleted before its location
   --  is passed never reported
   procedure Scenario_Session_RIU_Area;

   --  3.9.3.6 a), b), 3.9.3.16, 3.9.3.8.1, 4.8.3, 4.8.4.2: the order of a
   --  packet 143 of an RIU executed at once: with one session with an
   --  RIU a second one set up, with two the one of the current area kept
   --  and the other terminated; its termination order; its rows
   procedure Scenario_Session_RIU_143;

   --  Two infill areas of two RIUs, each with its order (3.9.3.10)
   procedure Scenario_Session_RIU_Two_Areas;

   --  The order to terminate an RIU session reached with its connection
   --  lost (3.5.4.3)
   procedure Scenario_Session_RIU_Terminate_Lost;

   --  The orders of the packet 133 deleted by the standstill situations
   --  g), h), l), m) of A.3.4.1.2 (A.3.4.1.3, Radio Infill Area
   --  information, [10])
   procedure Scenario_Session_RIU_Standstill;

   --  The safe radio connection indicated with sessions with RIUs: the
   --  one of the current infill area (3.5.7.7)
   procedure Scenario_Session_RIU_Shown;

   --  An order of a packet 133 to establish, then one to terminate, each
   --  executed at its location, the train reversing to in rear of the
   --  location and running over it again: neither executed twice
   --  (A.3.5.1 fifth bullet)
   procedure Scenario_Session_RIU_Reverse;

   --  An order of a packet 133 to establish a session with an RIU on an
   --  on-board with FRMCS only, ignored (3.9.3.3 b)); with both systems
   --  and FRMCS registered but no GSM-R mobile, no set-up (3.5.6.8)
   procedure Scenario_Session_RIU_GSMR;

   --  A packet 180 in an RIU's message 24 judged as from a balise group
   --  (4.8.3.1.1, From RBC: No): in level 1 LS the toggle on taken; the
   --  RBC's in level 1: Scenario_LS_Radio_Held
   procedure Scenario_Session_RIU_LSSMA;

   --  3.9.3.10 a), 3.9.3.8: an order to establish overwritten at the last
   --  of the places kept, by a packet 133 and by a packet 143, takes its
   --  infill area with it: a session with its RIU set up later by a
   --  packet 143 gets no entry 153 for that area
   procedure Scenario_Session_RIU_Overwritten;

   --  3.9.3.5 a), b): an order held at its location (no session free)
   --  is given up when the location of a later order for another RIU is
   --  reached: the first session freed goes to the later order's RIU
   procedure Scenario_Session_RIU_Held_Given_Up;

   --  3.14.1.7, 3.16.3.4.5 a): the service brake of T_NVCONTACT applied
   --  while running is kept when the supervising session is terminated
   --  by order (3.5.5.1 a), the train moving; released at standstill
   procedure Scenario_Contact_Brake_Session_Ended;

   --  3.14.1.7, 3.16.3.4.1.3: kept when the engine enters an announced
   --  radio hole, the supervision stopped; released at standstill
   procedure Scenario_Contact_Brake_Radio_Hole;

   --  3.14.1.7: kept after the termination of the session; released,
   --  the train moving, by the first message of a session with the RBC
   --  established again
   procedure Scenario_Contact_Brake_New_Session;

   --  3.14.1.7: the 39 acknowledging the termination of the session,
   --  a message of the RBC whose contact applied the service brake,
   --  received while running, releases it (the coordinator's reading)
   procedure Scenario_Contact_Brake_Termination_Ack;

   --  3.13.10.2.3, 3.13.10.2.2, 3.14.1.7: in target speed monitoring with
   --  Q_NVSBTSMPERM "No" the service brake of T_NVCONTACT is the
   --  emergency brake instead, kept out of target speed monitoring until
   --  its own release at standstill; in ceiling speed monitoring the
   --  service brake
   procedure Scenario_Contact_Brake_SB_Not_Allowed;

   --  4.5.2 Figure 1 (the row Check safe radio connection (only level 2):
   --  SM, FS, AD, LS, OS), 4.5.2.1, 3.16.3.4: T_NVCONTACT passed in level
   --  1 after level 2 and in level 2 in SR, SH and SB, the session
   --  established: no reaction; in level 2 in FS the service brake or
   --  [41]; the service brake applied in FS revoked on entering SR by the
   --  override ([37]; 4.12.1.2 Table, R under SR); applied in level 2 in
   --  FS and the level 1 ordered now, the mode staying FS: kept running,
   --  released at standstill or by a new message of the RBC (3.14.1.7)
   procedure Scenario_Contact_Level_Modes;

   --  3.13.10.2.2, 3.13.10.2.3 per source of the procedures, with
   --  Q_NVSBTSMPERM "No": (a) the Train Data brake (5.17.2.2 S2)
   --  triggered as the service brake in ceiling speed monitoring stays
   --  one in target speed monitoring, and the linking reaction (3.16.2.6.2)
   --  newly specified there is the emergency brake instead; (b) the
   --  linking reaction's emergency brake, triggered in target speed
   --  monitoring, ends at its own release at standstill (3.14.1.6) while
   --  the Train Data brake, triggered in ceiling speed monitoring, stays
   --  the service brake (3.14.1.7.2)
   procedure Scenario_Procedures_SB_Per_Source;

   --  3.13.10.2.3, 3.12.3.4.7: a text to be acknowledged with the service
   --  brake (Q_TEXTCONFIRM 2) not acknowledged by its end: in target speed
   --  monitoring with Q_NVSBTSMPERM "No" the emergency brake instead, in
   --  ceiling speed monitoring the service brake
   procedure Scenario_Text_Brake_SB_Not_Allowed;

   --  Two texts to be acknowledged with the service brake, the second
   --  held behind the first: the brake of each triggered by the
   --  monitoring of its own end, both commands at once, each released by
   --  its own acknowledgement
   procedure Scenario_Two_Texts_Brake;

   --  5.6 in level 2: the request for shunting awaiting the RBC's reply
   --  (S050) when the RBC orders the termination of the session, and
   --  when the mode changes
   procedure Scenario_SH_Request_Session_Lost;

   --  3.5.3.7.4.1 with the End of Mission (5.5.4.1.2, 3.5.3.8 b): the
   --  session established report unacknowledged after its repetition,
   --  the session terminated to be established again; the desk closed
   --  while message 156 is repeated
   procedure Scenario_Session_Pending_EoM;

   --  3.5.3.7.4.1 with 3.5.3.8 a), c) and d): the session terminated to
   --  be established again; while message 156 is repeated, the desk
   --  closed during the start of mission, an order to terminate from a
   --  balise group naming the RBC, or a termination begun in level 1
   --  then level 2 and out of it: no session set up again
   procedure Scenario_Session_Pending_Conditions;

   --  3.5.3.7.4.1 with 3.5.3.8 d): the session terminated to be
   --  established again after the order to level 1 was executed at the
   --  border and before the min safe rear end passed it; the rear end
   --  passing the border while message 156 is repeated: no session set
   --  up again
   procedure Scenario_Session_Pending_Border;

   --  3.5.3.7.4.1 with 3.5.3.8 g): the session terminated to be
   --  established again; the engine front end at the start of an
   --  announced radio hole while message 156 is repeated: no session set
   --  up again inside the hole
   procedure Scenario_Session_Pending_Hole;

   --  3.5.3.7.4.1 with a session with an RIU (3.5.3.7 e), 8.5.3: message
   --  38 from an RBC or an RIU): in level 1 beside a session with an
   --  RBC, the session with the RIU ordered by packet 133 established,
   --  its session established report unacknowledged after the
   --  repetition: terminated, then set up again with the RIU as its
   --  peer; the session with the RBC untouched
   procedure Scenario_Session_RIU_Pending;

   --  3.5.3.7.4.1 with 3.5.3.8 h): the session with the RIU terminated
   --  to be established again; level 1 left while message 156 is
   --  repeated: no session set up again, the session with the RBC
   --  untouched
   procedure Scenario_Session_RIU_Pending_Level;

   --  3.5.3.7.4.1 with 3.5.3.5.2, 3.5.2.4: two sessions, level 1, RBC
   --  300's and the RIU's established; an order to establish a session
   --  with RBC 400 waiting for a free session and the RIU's waiting to be
   --  set up again, the order passed before or after the RIU's
   --  termination: neither replaces the other (decision of the user),
   --  RBC 400's set up in the first session free, the RIU's in the next
   procedure Scenario_Session_RIU_Slot;

   --  The same, the RIU's session over first (one session free, both
   --  waiting): RBC 400's set up in it, the RIU's in the next one free
   --  (decision of the user: the RBC's first)
   procedure Scenario_Session_RIU_Slot_Tie;

   --  3.5.3.8 c) for the session with an RIU of 3.5.3.7.4.1: the order of
   --  a packet 133 with Q_RIU 0 for that RIU reached while message 156 is
   --  repeated: not set up again; an RBC's order to terminate naming no
   --  RBC in session meanwhile: set up again (3.9.3.16)
   procedure Scenario_Session_RIU_Pending_Ended;

   --  3.5.4.2.1, 3.5.4.3.1, 3.5.3.4 f) for a session with an RIU: its
   --  safe radio connection lost and not set up again within the defined
   --  time (A.3.1), RBC 300's session beside it: set up again with the
   --  RIU as its peer, RBC 300's untouched; an order to establish a
   --  session with RBC 400 waiting for a free session meanwhile: RBC
   --  400's set up first, in the session of the RIU over, the RIU's in
   --  the next one free (neither waiting session replacing the other)
   procedure Scenario_Session_RIU_Lost;

   --  3.9.3.10 a), 3.9.3.6 a): an order of a packet 133 to establish a
   --  session with an RIU, placed for a location ahead, then a packet
   --  143 naming the same RIU before that location: the session is set
   --  up by the 143, the 133 is kept, the entry 153 of its area goes
   --  only once its location is passed, the session found ongoing there
   procedure Scenario_Session_RIU_143_Before_133;

end EVC_Test_Sessions;
