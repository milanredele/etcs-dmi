--  ETCS on-board (EVC)
--  The session and link half's radio networks of 3.5.6 and the radio data the
--  driver enters (3.18.4.3.6, 5.4.3.2 S3 / S5, DMI 11.3.15, 11.3.16).
--
--  A private child of EVC_Sessions, its state a part of the parent's.
--  The Radio Network type and the GSM-R network identity stored are
--  EVC_Radio.Network (memorized over No Power by EVC_Core, 3.5.6.2);
--  this unit is their writer and holds the registration of each
--  session's GSM-R Mobile Terminal from the port's events 5 / 6.
--
--  Decisions (doc/EVC-PLAN.md §13, radio network registration):
--  (1) A session of the RTM port is one GSM-R Mobile Terminal: the
--      registration is ordered per session (Request_Registration) and
--      the events 5 / 6 of a session are its mobile's.
--  (2) FRMCS (3.5.6.1.2, 3.5.6.1.3): the port reports no FRMCS
--      registration yet, so the FRMCS on-board counts as not
--      registered; a configuration with FRMCS and a stored type that
--      needs it sets up no connection (3.5.6.7 a / b) until the port
--      brings that report.
--  (3) 3.5.6.1 a): the power-up registration is ordered whenever GSM-R
--      is installed, whatever the type stored, to the stored identity
--      or the configured default (3.5.6.3).
--  (4) 3.5.6.5 / 3.5.6.6: a registration ordered for a mobile whose
--      session is not Idle waits until it is (the session terminated,
--      the connection released); the mobile counts as registered to
--      its former network until its request is sent.
--  (5) 3.5.6.7: an order to establish a session received from trackside
--      while its conditions hold "shall not lead to any request": the
--      order opens no session (EVC_Sessions.Apply_Order; its RBC
--      contact stored, 4.10.1.4.2 b)), and a later registration or
--      change of the type brings no request; the next order does. The
--      on-board's own requests wait for the same conditions instead:
--      D7 / S4 of 5.4.3.2 and 5.10.3.15.2 a) / b), so the start of
--      mission and the driver's level 2 hold their request until the
--      mobile is registered (Ready, EVC_Sessions.Produce_Session). With
--      "mission with only one radio system" either system registered is
--      enough (3.5.6.7 c).
--  (6) The list of networks (3.18.4.3.6.2): the port offers none, so it
--      is empty (5.4.3.2 S3 -> A29: "GSM-R network registration
--      failed"); a network the driver names (six digits at most, the
--      NID_MN digits) is ordered as entered.

pragma Unevaluated_Use_Of_Old (Allow);

with ETCS_Message_Catalogue;
with ETCS_Variables;
with EVC_Config;
with EVC_Driver_Requests;
with EVC_Received;

--  @req 3.5.6.1, 3.18.4.3.6.2, 5.4.3.2 A43, 5.4.3.2 D9
private package EVC_Sessions.Network
  with SPARK_Mode => On,
       Abstract_State => (State with Part_Of => EVC_Sessions.State)
is

   procedure Clear
     with Global => (Output => State);

   --  The port's event 5 (Registered True) or 6 for the mobile of S
   procedure Take_Event (S : EVC_Radio.Session_T; Registered : Boolean)
     with Global => (In_Out => (State, EVC_Radio.State));

   --  The port's event 7 (Registered True) or 8 at Now: the FRMCS
   --  on-board's report of its registration to the FRMCS Radio Network
   --  (3.5.6.1.3), judged only where FRMCS is installed; the first one
   --  since the power-up is its detection as connected, from which the
   --  time of 5.4.3.2 S4 E71 counts
   procedure Take_FRMCS (Registered : Boolean; Now : EVC_Radio.Time_Ms_T)
     with Global => (In_Out => State);

   --  3.5.6.1 c), 3.5.6.5: a Radio Network transition order (packet 45:
   --  Q_NETWORKTYPE, NID_MN when the type is 1 or 2), applied by the
   --  next Evaluate (the last one of a cycle wins)
   --  @req 3.5.6.1 c), 3.5.6.5
   procedure Take_Order (Q_Type : Natural;
                         NID_MN : ETCS_Variables.NID_MN_T)
     with Global => (In_Out => State);

   --  The radio message of Kind just received (EVC_Received) from the
   --  supervising RBC, or the handing over one: its packets 45 when 4.8
   --  accepts them (4.8.3, 4.8.4, the row "Radio Network transition
   --  order", EVC_Radio_Acceptance; Cab_Active for [2], the level Level
   --  when Level_Valid for 4.8.3 and [1]); message 6 for 4.8.4 [1] in
   --  PT, its recognition given to the authority half
   --  (EVC_Radio.Trip_Exit_Recognised)
   --  @req 4.8.4.2 Table-footnote [13]
   procedure Take_Radio_Order
     (Kind        : ETCS_Message_Catalogue.Message_Kind_T;
      Cab_Active  : Boolean;
      Level_Valid : Boolean;
      Level       : Level_T)
     with Global => (In_Out => (State, EVC_Radio.State),
                     Input  => (EVC_Received.Store, EVC_Position.State,
                                EVC_Levels.State)),
          Post => EVC_Radio.Sessions = EVC_Radio.Sessions'Old
                  and then EVC_Radio."=" (EVC_Radio.Supervising,
                                         EVC_Radio.Supervising'Old)
                  and then EVC_Radio."=" (EVC_Radio.Accepting,
                                         EVC_Radio.Accepting'Old)
                  and then EVC_Radio."=" (EVC_Radio.Contact,
                                         EVC_Radio.Contact'Old)
                  and then EVC_Radio."=" (EVC_Radio.Network,
                                         EVC_Radio.Network'Old)
                  and then EVC_Radio.Train_Data_Acknowledged
                           = EVC_Radio.Train_Data_Acknowledged'Old;

   --  A.3.4.1.2 k): the driver closed the desk during the start of
   --  mission. A.3.4 column k deletes the mission with only one radio
   --  system (5.4.3.2 S5); the Radio Network information, the radio
   --  system used and the RBC contact information are unchanged. Decision:
   --  a wait of S4 that timed out belonged to the start of mission that
   --  ended (5.4.3.2.1), so it is watched again from the latest order kept
   --  (3.5.6.1 orders none at desk opening): a start of mission reaching
   --  S4 again after the time of A.3.1 goes to A42 at once (E71, E72)
   procedure Desk_Closed_In_SoM
     with Global => (In_Out => State);

   --  The mode of the on-board changed to To (the third filter of 4.8);
   --  the recognition of the exit from TR ends (EVC_Radio)
   procedure Mode_Changed (To : Mode_T)
     with Global => (In_Out => (State, EVC_Radio.State)),
          Post => EVC_Radio.Sessions = EVC_Radio.Sessions'Old
                  and then EVC_Radio."=" (EVC_Radio.Supervising,
                                         EVC_Radio.Supervising'Old)
                  and then EVC_Radio."=" (EVC_Radio.Accepting,
                                         EVC_Radio.Accepting'Old)
                  and then EVC_Radio."=" (EVC_Radio.Contact,
                                         EVC_Radio.Contact'Old)
                  and then EVC_Radio."=" (EVC_Radio.Network,
                                         EVC_Radio.Network'Old)
                  and then EVC_Radio.Train_Data_Acknowledged
                           = EVC_Radio.Train_Data_Acknowledged'Old;

   --  4.8.3, 4.8.4: 4.8 accepts the message of Kind just received in the
   --  mode of the last Mode_Changed, with message 6 recognised in PT
   --  ([1]), a cab active or not ([2]) and the level Level when
   --  Level_Valid (EVC_Radio_Acceptance.Verdict)
   function Accepts (Kind        : ETCS_Message_Catalogue.Message_Kind_T;
                     Cab_Active  : Boolean;
                     Level_Valid : Boolean;
                     Level       : Level_T) return Boolean
     with Global => State;

   --  The cycle: the defaults of the configuration and the power-up
   --  registration (3.5.6.1 a, 3.5.6.3, 3.5.6.4), the driver's radio
   --  data (3.18.4.3.6). Stop: terminate the sessions and abort the
   --  attempts (3.18.4.3.6.1); Failed: show "GSM-R network
   --  registration failed" (5.4.3.2 A29; A42 at the end of the time
   --  of 5.4.3.2 S4 while the start of mission waits at S4, In_SoM);
   --  FRMCS_Failed: show "FRMCS network registration failed" (A42)
   procedure Evaluate (Now    : EVC_Radio.Time_Ms_T;
                       In_SoM : Boolean;
                       Stop, Failed, FRMCS_Failed : out Boolean)
     with Global => (In_Out => (State, EVC_Radio.State),
                     Input  => (EVC_Config.State,
                                EVC_Driver_Requests.State));

   --  The registration requests due (3.5.6.5, 3.5.6.6)
   --  @req 3.5.6.5 b), 3.5.6.5 c), 3.5.6.6
   procedure Produce (Now : EVC_Radio.Time_Ms_T)
     with Global => (In_Out => (State, EVC_Radio.State, EVC_Radio.Queue));

   --  3.5.6.7: the registration conditions hold, a safe radio connection
   --  may be requested
   --  @req 3.5.6.7, 3.5.6.7 a), 3.5.6.7 b), 3.5.6.7 c), 3.5.6.7 d)
   function Ready return Boolean
     with Global => (State, EVC_Radio.State);

   --  5.4.3.2 S3: the options for the RBC contact information offered,
   --  "only if any of the following sub-conditions is fulfilled". The
   --  first, second and fourth are Ready for the stored Radio Network
   --  type; the third, both systems installed, the type FRMCS+GSM-R and
   --  the mission with only one radio system elected, names no
   --  registration and holds whatever the registration (decision of the
   --  user: S3's letter, not the extra registration of DMI Table 37)
   --  @req 5.4.3.2 S3
   function RBC_Contact_Offered return Boolean
     with Global => (State, EVC_Radio.State);

   --  5.4.3.2 S3, the option of the EIRENE short number: "only if the
   --  Radio Network type is FRMCS+GSM-R or GSM-R, and if at least one
   --  GSM-R Mobile Terminal is registered to a GSM-R Radio Network"
   --  @req 5.4.3.2 S3
   function Short_Number_Offered return Boolean
     with Global => (State, EVC_Radio.State);

   --  The GSM-R radio system installed on-board (EVC_Config.Radio_Systems_T)
   function GSMR_Installed return Boolean
     with Global => State;

   --  At least one GSM-R Mobile Terminal registered to a GSM-R Radio
   --  Network
   function GSMR_Registered return Boolean
     with Global => State;

   --  4.8.3 [15]: a Radio Network transition order taken and not applied
   --  yet whose Radio Network type needs a radio system not registered
   --  to the ordered network (3.5.6.7 a to d for the ordered type and,
   --  for GSM-R, its NID_MN): a session establishment order received
   --  together with it is rejected
   --  @req 4.8.3.1.1 Table-footnote [15]
   function Order_Unregistered return Boolean
     with Global => (State, EVC_Radio.State);

   --  MSG_ONBOARD radio bits 0-6 (common/dmi_protocol.ads)
   function Radio_Bits return Natural
     with Global => (State, EVC_Radio.State),
          Post => Radio_Bits'Result < 128;

   --  radio_wait 2: a network the driver selected, its registration
   --  awaited
   function Selection_Awaited return Boolean
     with Global => State;

   --  3.18.4.3.6.2: the list of GSM-R networks is due in this cycle
   --  (MSG_RADIO_NETWORKS); the networks it offers, the default network of the
   --  configuration and the stored one when different (decision 6 above: the
   --  port offers none), each named by at least one digit
   --  5.4.3.2 S4 -> A42: the registration
   --  ordered last was not achieved within the time of A.3.1; until
   --  the next order (A43)
   function Registration_Timed_Out return Boolean
     with Global => State;

   --  5.4.3.2 S3 -> A41: the FRMCS registration awaited after the driver's
   --  Radio Network type, until achieved or failed (A41)
   function Type_Awaited return Boolean
     with Global => State;

   function List_Due return Boolean
     with Global => State;
   function Offered_Count return Natural
     with Global => (State, EVC_Radio.State),
          Post => Offered_Count'Result <= 2;
   function Offered (I : Positive) return ETCS_Variables.NID_MN_T
     with Global => (State, EVC_Radio.State),
          Pre => I <= 2;

end EVC_Sessions.Network;
