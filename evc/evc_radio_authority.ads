--  ETCS on-board (EVC)
--  The authority by radio half (doc/EVC-PLAN.md §13): the MA by radio
--  (messages 3 and 33, 3.8.5 the update, 3.8.6 the co-operative shortening
--  with message 9 and 137/138), the MA request of 3.8.2 (message 132, packet
--  57, Q_MARQSTREASON), the emergency messages of 3.10 (15, 16, their
--  acknowledgement 147, the revocation 18), the authorisations of the modes by
--  the RBC (4.4 and chapter 5: SR authorisation 2, the recognition of the exit
--  from Trip 6 and the reports of 5.11, the shunting request 130 and its
--  answers 27, 28 of 5.6, track ahead free 34 and 149, the Supervised
--  Manoeuvre of 5.21), the Train Data to the RBC and its changes (5.17), the
--  text message acknowledgements (message 158).
--
--  EVC_Core calls the entry points below from its steps. This half reads the
--  session table of EVC_Radio and sends through EVC_Radio.Send; it does not
--  write the table. The order of the cycle is in EVC_Sessions: each step of
--  this half follows the same step of the session half.

with ETCS_Variables;
with EVC_Balise_Groups;
with EVC_Bytes;
with EVC_Levels;
with EVC_Modes;  use EVC_Modes;
with EVC_Movement_Authority;
with EVC_Odometry;
with EVC_Origins;
with EVC_Ports;
with EVC_Position;
with EVC_Profiles;
with EVC_Radio;
with EVC_Radio_Info;
with EVC_Received;
with EVC_Stored_Information;
with Interfaces;

--  @req 3.6.7.1 g), 3.10.2.4, 3.13.11.8, 4.4.11.1.3, 4.4.11.1.6.4
--  @req 4.4.19.1.4.2 a), 4.6.3 Table, 4.8.3.1.1 Table-footnote [5]
--  @req 5.4.3.2 S21, 5.6.2.2 D020, 5.11.2.2 S140 b), 5.11.2.2 S150
--  @req 5.11.2.2 S150 c)
package EVC_Radio_Authority
  with SPARK_Mode => On,
       Abstract_State => State,
       Initializes => State
is

   --  The conditions of 4.6.3 this half owns (EVC_Transition_Conditions)
   type Condition_T is (C_6, C_11, C_20, C_31, C_36, C_81);

   --  The power-up: nothing received, nothing counted
   procedure Clear
     with Global => (Output => (State, EVC_Radio_Info.State)),
          Post => Messages_Taken = 0
                  and then not Unconditional_Stop_Received
                  and then (for all C in Condition_T => not Holds (C));

   --  1. A message of the session S that EVC_Sessions passed (received
   --  in this cycle, or released from the transition buffer): its bits
   --  are EVC_Received.Last_Message. Now_Ms: the on-board time.
   --  Messages 3 and 33 (3.8): their stored information to
   --  EVC_Radio_Info, referred to the LRBG they name (3.6.2.2.2 c,
   --  EVC_Position.Radio_Origin), for the stored information of the
   --  cycle (EVC_Stored_Information.Evaluate).
   --  Accepting: the message is the Accepting RBC's, released from the
   --  handover buffer of EVC_Sessions (4.8.2.1 c) exception 2).
   --  Part: a general message released from the transition buffer as a
   --  set of information (Released_Part): only its packets on the rows
   --  R [2] taken, the others were at the reception (4.8.5.2.1)
   --  @req 3.8.2.3.2 b), 3.8.4.2.1, 3.8.4.2.1 a), 3.8.6.1, 4.8.3.1.1 Table
   --  @req 4.8.4.2 Table, 4.8.5.6, 4.8.5.6 b), 4.8.3.1.1 Table-footnote [3]
   procedure Take_Message (S         : EVC_Radio.Session_T;
                           Now_Ms    : EVC_Radio.Time_Ms_T;
                           Accepting : Boolean := False;
                           Part      : Boolean := False)
     with Global => (In_Out => (State, EVC_Origins.State,
                                EVC_Radio_Info.State),
                     Input  => (EVC_Received.Store, EVC_Position.State,
                                EVC_Odometry.State, EVC_Radio.State));

   --  1. 4.8.3 [2], 4.8.5.1: the last message received (EVC_Received) is
   --  to be kept in the transition buffer instead of taken (Store_Message)
   function To_Buffer return Boolean
     with Global => (State, EVC_Received.Store);

   --  1. 4.8.3, the row RBC Transition Order, From RBC: A [3] [15] [17]
   --  in level 2: a packet 131 of the message received now on the
   --  session S is rejected while the Train Data are not acknowledged by
   --  the RBC of S at its reception (TD_Unacked, as Take_Message judges
   --  a message: an 8 taken before it in the cycle counts) or a message
   --  133 is not acknowledged (EVC_Sessions, which takes the order)
   --  @req 4.8.3.1.1 Table-footnote [3]
   function Transition_Order_Rejected (S : EVC_Radio.Session_T)
     return Boolean
     with Global => (State, EVC_Radio.State);

   --  1. 4.8.5.1, 4.8.5.3: the message Data of the session S kept in the
   --  transition buffer (three messages, the oldest replaced); Accepting:
   --  held from the Accepting RBC (4.8.2.1 c), 4.8.5.2), except the
   --  request to shorten the MA (9) and the revocation of an emergency
   --  stop (18), rejected at once (exception 2; Data is the message
   --  EVC_Received holds last)
   --  @req 3.15.1.3.6, 4.8.2.1 c)
   procedure Store_Message (S         : EVC_Radio.Session_T;
                            Data      : EVC_Bytes.Byte_Array;
                            Accepting : Boolean := False)
     with Global => (In_Out => State, Input => EVC_Received.Store),
          Pre  => EVC_Ports.Valid_RTM (Data);

   --  1. 4.8.5.2.1, 4.8.3 [2], 4.8.1.3.1: the last message (EVC_Received,
   --  its bytes Data, of the session S) is a general message received
   --  outside level 2 with packets on the rows R [2] that the first
   --  filter stores (level 2 announced, or a level transition order in
   --  the same message: step 1, as if announced): kept in the transition
   --  buffer as a set of information, its other packets taken at once
   --  (Take_Message). Decision: the message is kept whole and the row
   --  applied again at the release, only its packets on the rows R [2]
   --  taken then (Released_Part); with an order in the message, step 2
   --  is the buffer's: released at once when the order makes the level
   --  2 in this cycle, deleted when it is for another level (4.8.5.4 a)
   --  @req 4.8.5.1, 4.8.1.3.1
   procedure Keep_Level_2_Part (S    : EVC_Radio.Session_T;
                                Data : EVC_Bytes.Byte_Array)
     with Global => (In_Out => State, Input => EVC_Received.Store),
          Pre  => EVC_Ports.Valid_RTM (Data);

   --  4.8.5.2.1: of the message Take_Released gives next only the
   --  packets on the rows R [2] are the set (Keep_Level_2_Part)
   function Released_Part return Boolean
     with Global => State;

   --  4.8.5.1: the messages the transition buffer keeps

   Buffer_Size : constant := 3;

   --  The messages in the transition buffer
   function Buffered return Natural
     with Global => State;

   --  5.17.2.2 D5: an MA and a track description received from the RBC
   --  are stored on-board for a level 2 or RBC transition ordered at a
   --  further location: held in the transition buffer (4.8.5.1, 4.8.2.1
   --  c)). Decision: both in the sets held, in one message or in two
   --  (the MA, packet 15; the track description, packets 27 and 21)
   --  @req 5.17.2.2 D5
   function Buffered_MA_Stored return Boolean
     with Global => State;

   --  1d. 4.8.5.5: the transition buffer is released (the level is 2):
   --  Take_Released gives its oldest message, with its session, into
   --  Data (Data'First .. Last); EVC_Core parses it and gives it to
   --  Take_Message as received in this cycle
   function Has_Released return Boolean
     with Global => State;

   --  4.8.2.1 c) exception 2: the message Take_Released
   --  gives next was held from the Accepting RBC
   --  @req 4.8.2.1 c)
   function Released_Accepting return Boolean
     with Global => State;

   --  4.8.5.5 "at the same time": the level became 2 in this
   --  cycle (EVC_Core, after the levels): the buffer released at once and
   --  its messages judged in level 2
   --  @req 4.8.5.5
   procedure Release_At_Transition
     with Global => (In_Out => State),
          Post => Buffered = Buffered'Old
                  and then Has_Released = (Buffered > 0);

   --  4.8.5.1, 4.8.5.3, 4.8.5.5: one transition buffer, the radio sets
   --  here and the balise sets of EVC_Stored_Information, ordered by
   --  their reception: the messages stored in this cycle stamped with
   --  its time (EVC_Core, after the stored information); the reception
   --  of the oldest; the oldest deleted when a newer balise set makes
   --  four in all
   --  @req 4.8.5.3
   procedure Stamp_Buffered (Now_Ms : Interfaces.Unsigned_64)
     with Global => (In_Out => State),
          Post => Buffered = Buffered'Old;
   function Oldest_Buffered_Ms return Interfaces.Unsigned_64
     with Global => State,
          Pre => Buffered > 0;
   procedure Delete_Oldest_Buffered
     with Global => (In_Out => State),
          Pre  => Buffered > 0,
          Post => Buffered = Buffered'Old - 1;

   --  3.18.3.7 b): the train category, axle load category, loading gauge
   --  or traction system changed at standstill: the MA, linking and track
   --  description received from the RBC after a level 2 or RBC transition
   --  was ordered deleted. Decision: they are the messages the transition
   --  buffer holds (4.8.5.1 for level 2, 4.8.2.1 c) from the Accepting
   --  RBC), deleted whole
   --  @req 3.18.3.7 b)
   procedure Delete_Transition_Information
     with Global => (In_Out => State),
          Post => Buffered = 0 and then not Has_Released;
   procedure Take_Released (S    : out EVC_Radio.Session_T;
                            Data : in out EVC_Bytes.Byte_Array;
                            Last : out Natural)
     with Global => (In_Out => State),
          Pre  => Has_Released
                  and then Data'Length >= EVC_Ports.RTM_Max_Length
                  and then Data'Last < Positive'Last,
          Post => Last in Data'Range
                  and then EVC_Ports.Valid_RTM (Data (Data'First .. Last));

   --  5. The cycle of the half, after EVC_Sessions.Evaluate: the MA
   --  request, the emergency stops, the conditions of 4.6.3
   --  What the cycle tells the half besides the context (EVC_Core)
   type Facts_T is record
      --  3.13.11.8: the location to request an MA passed (EVC_SDM)
      MA_Request : Boolean := False;
      --  3.8.2.3.1: the driver selected Start in this cycle
      Start      : Boolean := False;
      --  3.8.2.3.2 c): a desk is open
      Desk_Open  : Boolean := False;
      --  3.8.6.1 b): the train front end in rear of the Indication
      --  supervision limit of the shortened MA proposed in the cycle
      --  (EVC_SDM.Result_T.Proposal_In_Rear)
      Proposal_In_Rear : Boolean := False;
      --  3.7.2.3: the SSP and gradients cover the
      --  proposal (EVC_Stored_Information.Proposal_Covered)
      Proposal_Covered : Boolean := True;
      --  4.4.11.1.6.4 a): the driver entered the SR speed and distance in
      --  the cycle (taken by EVC_Mission)
      SR_Entered : Boolean := False;
      --  4.6.3 [36]: the override is active (EVC_Procedures, as of the
      --  last cycle)
      Override_Active : Boolean := False;
      --  5.6.2.2 S0, E015: the driver selected Shunting in the cycle; the
      --  train is at standstill
      Shunting_Selected : Boolean := False;
      Standstill        : Boolean := False;
      --  4.8.4 [2], [4], [11]: a cab is active, valid Train Data, a valid
      --  train running number; Train_Data_Unacked is not read (4.8.3 [3]
      --  is judged per session at the reception, TD_Unacked)
      Cab_Active         : Boolean := False;
      Train_Data_Valid   : Boolean := False;
      TRN_Valid          : Boolean := False;
      Train_Data_Unacked : Boolean := False;
      --  4.8.3 [17]: a Safe consist length information for SM (message
      --  133) sent and not acknowledged
      Consist_Unacked    : Boolean := False;
      --  3.15.5.3: the driver acknowledged the track ahead free request
      TAF_Confirmed      : Boolean := False;
      --  4.6.3 [11]: the speed and distance monitoring of the cycle is
      --  the release speed monitoring (EVC_SDM.Result_T.Monitoring)
      Release_Monitoring : Boolean := False;
   end record;

   --  @req 3.8.2.1.5, 5.11.2.2 D130, 5.11.2.2 S130
   --  @req 4.8.3.1.1 Table-footnote [4]
   procedure Evaluate (Ctx : EVC_Radio.Context_T; Facts : Facts_T)
     with Global => (In_Out => (State, EVC_Radio_Info.State),
                     Input  => (EVC_Stored_Information.State,
                                EVC_Position.State, EVC_Radio.State,
                                EVC_Levels.State, EVC_Odometry.State,
                                EVC_Movement_Authority.State,
                                EVC_Origins.State)),
          Post => EVC_Radio_Info.Count <= 1;

   --  3.8.2: the reasons of the MA request applicable (Q_MARQSTREASON,
   --  7.5.1.118.3: bit 0 Start, 1 perturbation, 2 timer, 3 track
   --  description deleted, 4 track ahead free), as of the last Evaluate,
   --  and the MA requests sent since Clear
   function MA_Request_Reasons return Natural
     with Global => State;
   function MA_Requests_Sent return Natural
     with Global => State;

   --  3.8.6: the requests to shorten the MA granted (137) and rejected
   --  (138) since Clear
   function Shortenings_Granted return Natural
     with Global => State;
   function Shortenings_Rejected return Natural
     with Global => State;

   --  3.10: the emergency stops accepted and not revoked
   function Emergency_Stops return Natural
     with Global => State;

   --  6. The mode changed from From to To
   procedure Mode_Changed (From, To : Mode_T)
     with Global => (In_Out => State);

   --  8. The messages of the cycle (EVC_Radio.Send), after those of
   --  EVC_Sessions
   procedure Produce (Ctx : EVC_Radio.Context_T)
     with Global => (In_Out => (State, EVC_Radio.State, EVC_Radio.Queue),
                     Input  => (EVC_Position.State, EVC_Odometry.State,
                                EVC_Levels.State));

   --  4.4.11.1.6.2, 4.4.11.1.6.4 b): the SR distance given by the RBC in
   --  an SR authorisation (message 2), supervised from its reception
   --  (4.4.11.1.3.1 b); not Active when the national value or the
   --  driver's applies (RBC_SR_Given False), nor for D_SR "infinite"
   function RBC_SR_Given return Boolean
     with Global => State;
   function RBC_SR_Distance return EVC_Odometry.Virtual_T
     with Global => State;
   --  5.4.3.2 E26, 5.11.2.2 S150 a): the number of SR authorisations
   --  (message 2) taken since Clear, saturated; a change while 'Start'
   --  waits at S21 / S150 is E26 (EVC_Mission)
   --  @req 5.4.3.2 S21
   function SR_Authorisations return Natural
     with Global => State;

   --  4.4.11.1.6.4: the SR distance that applies: the RBC's while it is
   --  the last one received, else Mission (EVC_Mission's: the national,
   --  the driver's or a loop's). The driver's entry deletes the RBC's
   --  (Evaluate); a loop's was received after the RBC's when no SR
   --  authorisation was taken since the Loop_After that EVC_Mission saw
   --  before it (EVC_Mission.Loop_SR_After)
   --  @req 4.4.11.1.6.4
   function SR_Distance_Of (Mission    : EVC_Odometry.Virtual_T;
                            Loop_After : Natural)
     return EVC_Odometry.Virtual_T
   is (if RBC_SR_Given and then SR_Authorisations > Loop_After
       then RBC_SR_Distance else Mission)
     with Global => State;

   --  4.4.11.1.3 c), d): the RBC sent a list of expected balise groups in
   --  SR (packet 63) and Id is in it
   function In_SR_List (Id : EVC_Balise_Groups.Identity_T) return Boolean
     with Global => State;

   --  4.4.11.1.3 d): the groups passed in the cycle are all in that list
   --  (as of the last Evaluate; for the "stop if in SR" of EVC_Procedures)
   --  @req 4.4.11.1.3 d)
   function Groups_Passed_Listed return Boolean
     with Global => State;

   --  5.8.4.1 g): with that list stored, a group passed in the cycle is
   --  not in it (as of the last Evaluate; the end of the override,
   --  EVC_Procedures)
   function Group_Passed_Unlisted return Boolean
     with Global => State;

   --  5.11.2.2 S120, E125: the RBC recognised the exit from TRIP mode
   --  (message 6) in the PT mode of the on-board (for 4.8.4 [1] and
   --  the choices of S140)
   --  @req 5.11.2.2 S120
   function Trip_Exit_Recognised return Boolean
     with Global => State;

   --  5.11.2.2 A115, S120, E125: the RBC acknowledged the PT report by a
   --  message 6 received in PT, whatever its time stamp (the "Start" of
   --  S140 b))
   --  @req 5.11.2.2 S120
   function Trip_Exit_Acknowledged return Boolean
     with Global => State;

   --  5.6 in level 2: the request for shunting (message 130) waits for
   --  the answer of the RBC (MSG_ONBOARD waiting 4, dmi_protocol.ads),
   --  and the answer (1 authorised, 0 refused or no reply)
   function SH_Waiting return Boolean
     with Global => State;
   function SH_Answer return Natural
     with Global => State,
          Post => SH_Answer'Result <= 1;

   --  5.6.2.2 S050, A050: the list of balise groups for the SH area of
   --  the authorisation (message 28, packet 49), for EVC_Procedures when
   --  SH is entered by [6]; SH_List_Given False: no list
   Max_SH_List : constant := 32;
   function SH_List_Given return Boolean
     with Global => State;
   function SH_List_Count return Natural
     with Global => State,
          Post => SH_List_Count'Result <= Max_SH_List;
   function SH_List_Item (I : Positive) return EVC_Balise_Groups.Identity_T
     with Global => State,
          Pre => I <= SH_List_Count;

   --  The requests for shunting sent since Clear, and T_TRAIN of the last
   --  one (4.8.4 [14]: an answer names it)
   function SH_Requests_Sent return Natural
     with Global => State;
   function SH_Request_Stamp return ETCS_Variables.T_TRAIN_T
     with Global => State;

   --  5.6.4.1.2: no reply after the repetitions; the session is to be
   --  terminated (the session half's), latched until the next request
   function SH_Request_Failed return Boolean
     with Global => State;

   --  The DMI system status message of the cycle (EVC_DMI_Port entry
   --  number, started; 0: none): SH refused (5.6.2.2 A220), SH request
   --  failed (5.6.4.1.2)
   --  @req 5.6.2.2 A220
   function Status_Entry return Natural
     with Global => State;

   --  4.4.11.1.6.5: "Override" selected; the SR distance given by the RBC
   --  is deleted (EVC_Core, with EVC_Mission.Override_In_SR)
   procedure Override_Selected
     with Global => (In_Out => State),
          Post => not RBC_SR_Given;

   --  The condition C holds in this cycle (computed by Evaluate)
   function Holds (C : Condition_T) return Boolean
     with Global => State;

   --  [6] (train is at standstill) AND (ERTMS/ETCS level is 2) AND
   --  (reception of the information "Shunting granted by RBC", due to a
   --  Shunting request from the driver): 5.6, message 28
   function Shunting_Granted return Boolean is (Holds (C_6))
     with Global => State;

   --  [11] in release speed monitoring, a balise group known by linking
   --  to be at or beyond the EOA (or in rear of it by less than the
   --  antenna to front end distance), level 2: the level 2 trip of
   --  5.11 (the level 1 one is [12], EVC_Procedures)
   function Group_At_EOA_In_RSM return Boolean is (Holds (C_11))
     with Global => State;

   --  [20] (unconditional emergency stop message is accepted): 3.10,
   --  message 16
   --  @req 3.10.2.3
   function Unconditional_Stop_Accepted return Boolean is (Holds (C_20))
     with Global => State;

   --  [31] (MA+SSP+gradient are on-board) AND (the train position
   --  confidence interval does not overlap any Mode Profile) AND
   --  (ERTMS/ETCS level is 2)
   function MA_On_Board_Level_2 return Boolean is (Holds (C_31))
     with Global => State;

   --  [36] (the identity of the overpassed balise group is not in the
   --  list of expected balises related to SR mode) AND (override is not
   --  active): the list of packet 63 with the SR authorisation (message
   --  2)
   function Group_Not_In_SR_List return Boolean is (Holds (C_36))
     with Global => State;

   --  [81] An MA, which is included in a "Supervised Manoeuvre
   --  authorisation" due to a Supervised Manoeuvre request by the
   --  driver, is received from the RBC: 5.21
   function SM_Authorised return Boolean is (Holds (C_81))
     with Global => State;

   --  5.21.2.2 A075: a Supervised Manoeuvre authorisation was taken in
   --  this cycle, before Evaluate (SM_Taken); the direction of its MA
   --  is opposite to the train orientation (SM_Opposite); its slot in
   --  EVC_Radio_Info (SM_Slot, 0 when the table refused it)
   function SM_Taken return Boolean
     with Global => State;
   function SM_Opposite return Boolean
     with Global => State;
   function SM_Slot return EVC_Radio_Info.Count_T
     with Global => State;

   --  V_SM (7.5.1.170.1, field 9 of message 4, 8.7.2.1) of the last
   --  Supervised Manoeuvre authorisation taken: the one in force while in
   --  SM, which is entered only on one (4.4.21.1.2) and in which a new
   --  one replaces it (4.4.21.1.10); 0, the most restrictive, before the
   --  first one since power-up (Clear). The codes 121 to 127 are spare:
   --  the codec refuses the message (3.16.1.1.1)
   function SM_Speed_Code return Natural
     with Global => State,
          Post   => SM_Speed_Code'Result <= 127;

   --  The speed limit of Supervised Manoeuvre, cm/s: for SM there is no
   --  national or default value, the speed limit is always given from
   --  trackside (3.11.7.1.2), V_SM of the authorisation in force
   --  @req 3.11.7.1, 7.5.1.170.1
   function SM_Speed return Natural is
     (EVC_Profiles.V5_To_Cms (SM_Speed_Code))
     with Global => State;

   --  [45] (no unconditional emergency stop message has been received):
   --  an unconditional emergency stop accepted and not revoked (3.10)
   function Unconditional_Stop_Received return Boolean
     with Global => State;

   --  For the tests: the messages taken since Clear (saturating)
   --  3.15.5: a track ahead free request of the RBC is stored, shown to
   --  the driver (MSG_MODE_LEVEL taf), and the answers sent (149)
   function TAF_Stored return Boolean
     with Global => State;
   function TAF_Shown return Boolean
     with Global => State;
   function TAF_Granted return Natural
     with Global => State;

   --  4.8: the messages the tables rejected since Clear
   function Messages_Rejected return Natural
     with Global => State;

   function Messages_Taken return Natural
     with Global => State;
   --  the mode changes heard and the cycles produced since Clear
   function Mode_Changes_Taken return Natural
     with Global => State;
   function Cycles_Produced return Natural
     with Global => State;
   --  the MAs received by radio and accepted since Clear (saturating)
   function Radio_MAs_Accepted return Natural
     with Global => State;

end EVC_Radio_Authority;
