--  ETCS on-board (EVC)
--  The session and link half of the radio (doc/EVC-PLAN.md §13): the
--  communication sessions of 3.5 (set-up, the system version of 3.5.3 and
--  3.17, maintaining, termination, the radio networks of 3.5.6, the safe radio
--  connection indication of 3.5.7), the time stamps and the link supervision
--  of 3.16.3 (T_NVCONTACT), the position reports of 3.6.5, the acceptance of
--  radio information of 4.8 with the transition buffer of 4.8.5, the level 2
--  parts of the start and end of mission (5.4, 5.5), the level transitions
--  into and out of level 2 (5.10, 5.15) and the RBC handover (3.15.1).
--
--  EVC_Core calls the entry points below in the order of the cycle, from
--  its steps Read_Radio, Evaluate_Radio, Radio_Mode_Changed and
--  Send_Radio. This half is the only writer of the session table of
--  EVC_Radio.
--
--  The cycle (EVC_Core.Tick):
--    1. Read_Ports: Take_Event for each connection event of the RTM
--       port, then Take_Message for each message the codec accepted (its
--       bits are EVC_Received.Last_Message); a message whose verdict is
--       Pass goes on to EVC_Radio_Authority.Take_Message. Then, while
--       Has_Released, Take_Released hands a message of the transition
--       buffer (4.8.5) back: the core parses it and gives it to the
--       authority as received in this cycle.
--    5. after the levels and the mission (EVC_Levels, EVC_Mission):
--       Evaluate, then EVC_Radio_Authority.Evaluate; the conditions of
--       4.6.3 this half owns are computed there for the mode machine.
--    6. after the mode machine, when the mode changed: Mode_Changed.
--    8. at the end of the outputs: Produce (the messages and requests
--       of the cycle, EVC_Radio.Send), then the authority's Produce, then
--       EVC_Radio.Drain.

pragma Unevaluated_Use_Of_Old (Allow);

with ETCS_Variables;
with EVC_Balise_Groups;
with Interfaces;
with EVC_Bytes;
with EVC_Config;
with EVC_Distances;
with EVC_Driver_Requests;
with EVC_Levels;
with EVC_System_Version;
with EVC_Location;
with EVC_Mission;
with EVC_Modes;  use EVC_Modes;
with EVC_National_Values;
with EVC_Odometry;
with EVC_Ports;
with EVC_Position;
with EVC_Profiles;
with EVC_Radio;
with EVC_Received;
limited with EVC_Radio_Authority;
with EVC_Text_Messages;
with EVC_Train_Data;
use type EVC_Location.Anchor_T;
use type EVC_Position.Status_T;
use type EVC_Position.Cab_T;
use type EVC_Distances.Sense_T;
use type EVC_Distances.Cm_T;

--  @req 3.5.2.4, 3.5.3.7, 3.5.5.1, 3.5.7.2, 3.5.7.5, 3.5.7.5 Table 1
--  @req 3.5.7.5 Table 2, 3.12.1.2.1.5, 3.16.3.4.4, 3.16.3.4.5, 4.6.3 Table
--  @req 5.4.3.2 A31, 5.4.3.2 A32, 5.4.3.2 A40, 5.5.3.1.4, 5.5.3.1.4 step 4
package EVC_Sessions
  with SPARK_Mode => On,
       --  Contact: the service brake of the expiry of T_NVCONTACT
       --  (3.16.3.4.2 b), 3.14.1.7), named only by the subprograms that
       --  apply, release or read it
       Abstract_State => (State, Contact),
       Initializes => (State, Contact)
is

   --  What becomes of a message received (3.16.3, 3.5.5.6, 4.8)
   type Verdict_T is
     (Pass,       -- accepted: the authority takes it now
      Ignore,     -- rejected or consumed here (the session messages)
      Buffered);  -- kept in the transition buffer (4.8.5)

   --  The conditions of 4.6.3 this half owns (EVC_Transition_Conditions)
   type Condition_T is (C_41);

   --  The power-up: no session, nothing buffered, nothing counted
   procedure Clear
     with Global => (Output => (State, Contact)),
          Post => Events_Taken = 0
                  and then Messages_Taken = 0
                  and then not Has_Released
                  and then (for all C in Condition_T => not Holds (C));

   --  1. A connection event of the RTM port on the session S, at the
   --  on-board time Now_Ms; Reported: the RBC identity EURORADIO
   --  reports with a connection set up (EVC_Ports), else No_RBC; the
   --  connection released by 3.16.3.4.3 set up again: M_ERROR 5 requested
   --  @req 3.5.3.7 b), 3.5.4.1, 3.5.4.2, 3.5.4.3, 3.5.4.3 1st bullet
   --  @req 3.16.3.4.3
   procedure Take_Event (S        : EVC_Radio.Session_T;
                         Event    : EVC_Ports.RTM_Event_T;
                         Now_Ms   : EVC_Radio.Time_Ms_T;
                         Reported : EVC_Radio.RBC_Id_T := EVC_Radio.No_RBC)
     with Global => (In_Out => (State, EVC_Radio.State)),
          Post => Has_Released = Has_Released'Old;

   --  1. A message received on the session S and accepted by the codec
   --  (EVC_Received.Last_Message): its time stamp and sequence (3.16.3),
   --  the messages of the session (3.5: 32, 39, ...), the acceptance of
   --  4.8; Verdict says what becomes of it
   --  @req 3.5.5.2 c), 3.5.5.6, 3.15.1.3.5, 3.15.1.3.6, 3.16.3.1.1.2
   --  @req 3.10.3.2, 3.16.3.3.3, 3.16.3.5.1, 4.8.3.1.1 Table
   --  @req 4.8.4.2 Table, 3.14.1.7
   procedure Take_Message (S       : EVC_Radio.Session_T;
                           Now_Ms  : EVC_Radio.Time_Ms_T;
                           Verdict : out Verdict_T)
     with Global => (In_Out => (State, Contact, EVC_Radio.State),
                     Input  => (EVC_Received.Store, EVC_Position.State,
                                EVC_Levels.State,
                                EVC_Radio_Authority.State)),
          Post => Has_Released = Has_Released'Old
                  --  3.14.1.7: the service brake of T_NVCONTACT released
                  --  by a message of the RBC whose contact applied it
                  and then (if Service_Brake'Old and then not Service_Brake
                            then New_Message_From_RBC (S)'Old
                                 and then EVC_Radio."="
                                            (EVC_Radio.Info (S).RBC'Old,
                                             Contact_Brake_RBC'Old))
                  --  and released by a new message of that RBC
                  and then (if Service_Brake'Old
                              and then New_Message_From_RBC (S)'Old
                              and then EVC_Radio."="
                                         (EVC_Radio.Info (S).RBC'Old,
                                          Contact_Brake_RBC'Old)
                            then not Service_Brake)
                  --  released by a message only
                  and then Contact_By_Message (Contact_Brake'Old);

   --  3. 3.5.2.6.1, 3.5.3.4 b), 3.5.5.1 a): a session management order
   --  (packet 42) of a balise group accepted (4.8): establish (Q_RBC 1)
   --  or terminate the session with RBC on the number Radio; applied by
   --  the next Evaluate (the last order of a cycle wins). Trackside: the
   --  order is the trackside's (3.5.6.7), not one the on-board makes for
   --  the start of mission, the driver's level or its own termination
   --  @req 3.5.3.4 b)
   procedure Take_Order (Establish : Boolean;
                         RBC       : EVC_Radio.RBC_Id_T;
                         Radio     : ETCS_Variables.NID_RADIO_T;
                         Trackside : Boolean := False)
     with Global => (In_Out => State),
          Post => Has_Released = Has_Released'Old;

   --  3.15.1.3: an RBC transition order (packet 131) of a
   --  balise group accepted (4.8): the Accepting RBC and its number, the
   --  border D from the group Ref (D 0: at once); applied by the next
   --  Evaluate
   procedure Take_Transition (RBC   : EVC_Radio.RBC_Id_T;
                              Radio : ETCS_Variables.NID_RADIO_T;
                              Ref   : EVC_Balise_Groups.Identity_T;
                              D     : EVC_Distances.Length_T)
     with Global => (In_Out => State),
          Post => Has_Released = Has_Released'Old;

   --  3.9.3.5: the order of a packet 133 (Q_RIU 1) of a balise group
   --  accepted (4.8) to establish a session with the RIU on the number
   --  Radio once the location At_Loc is reached along Sense (placed at
   --  reception: D_INFILL from the group); not Establish (Q_RIU 0): the
   --  order to terminate the session with that RIU at the location
   --  (3.9.3.16, 3.5.4.3 third bullet). The orders are kept side by side
   --  until executed (an order to establish and one to terminate at two
   --  locations); decision: a later order of the same kind for the same
   --  RIU replaces one not yet executed, and with every place in use the
   --  last place is taken. 4.8.3 [15] is judged by the next Evaluate,
   --  with the Radio Network transition order of the same message
   procedure Take_RIU_Order (RIU       : EVC_Radio.RBC_Id_T;
                             Radio     : ETCS_Variables.NID_RADIO_T;
                             At_Loc    : EVC_Profiles.Location_T;
                             Sense     : EVC_Distances.Sense_T;
                             Establish : Boolean := True)
     with Global => (In_Out => State),
          Post => Has_Released = Has_Released'Old;

   --  The places of the orders of packets 133 kept
   Max_RIU_Orders : constant := 4;
   subtype RIU_Order_Index_T is Positive range 1 .. Max_RIU_Orders;

   --  An order of Take_RIU_Order is placed, its location not reached
   function RIU_Order_Placed return Boolean
     with Global => State;
   --  The order in place I is placed, its location not reached
   function RIU_Order_Placed (I : RIU_Order_Index_T) return Boolean
     with Global => State;
   --  The location and the sense of its distances of the first order to
   --  establish that is placed (none: the default location)
   function RIU_Order_At return EVC_Profiles.Location_T
     with Global => State;
   function RIU_Order_Sense return EVC_Distances.Sense_T
     with Global => State;
   --  Its location and the sense of its distances
   function RIU_Order_At (I : RIU_Order_Index_T)
     return EVC_Profiles.Location_T
     with Global => State;
   function RIU_Order_Sense (I : RIU_Order_Index_T)
     return EVC_Distances.Sense_T
     with Global => State;

   --  The location of the order in place I is reached (the stored
   --  information compares it with the front end): executed by the next
   --  Evaluate
   procedure RIU_Order_Reached (I : RIU_Order_Index_T)
     with Global => (In_Out => State),
          Post => Has_Released = Has_Released'Old;

   --  A.3.4.1.3, the row "Radio Infill Area information": the order in
   --  place I deleted (its location beyond the location of [1] or [10])
   procedure Delete_RIU_Order (I : RIU_Order_Index_T)
     with Global => (In_Out => State),
          Post => Has_Released = Has_Released'Old;

   --  3.9.3.8 b), 3.9.3.10: the next main signal balise group NMBG of
   --  the order of Take_RIU_Order to the RIU RIU, given with it: the end
   --  of its radio infill area, for the message 153 (EVC_Sessions.Reports)
   procedure Take_Infill_Area (RIU  : EVC_Radio.RBC_Id_T;
                               NMBG : EVC_Balise_Groups.Identity_T)
     with Global => (In_Out => State),
          Post => Has_Released = Has_Released'Old;

   --  5.10.3.15.2 b) (for EVC_Level_Sessions):
   --  the driver's Radio data entered outside the start of mission,
   --  read by EVC_Sessions.Mission as at 5.4.3.2 S3, its gate included
   --  (Network.RBC_Contact_Offered, Network.Short_Number_Offered;
   --  Found: usable; a contact entered is stored, valid)
   --  @req 5.10.3.15.2 b)
   procedure Take_Radio_Data (Found : out Boolean;
                              RBC   : out EVC_Radio.RBC_Id_T;
                              Radio : out ETCS_Variables.NID_RADIO_T)
     with Global => (In_Out => (State, EVC_Radio.State),
                     Input  => EVC_Driver_Requests.State),
          Post   => Has_Released = Has_Released'Old;

   --  1b. The transition buffer (4.8.5) has a message to release
   function Has_Released return Boolean
     with Global => State;

   --  1c. a radio message received on S and refused by
   --  the codec (3.16.1.1, 3.16.3.1.1 c: 8.4.4.2.1), reported to the RBC
   --  like the one of Take_Message refused by its time stamp
   procedure Take_Inconsistent (S : EVC_Radio.Session_T)
     with Global => (In_Out => State, Input => EVC_Radio.State),
          Post => Has_Released = Has_Released'Old;

   --  1d. 3.16.3.5.1, 3.16.3.1.1.2: the radio message of time stamp T
   --  received on S found inconsistent after its reception (refused as
   --  a whole by the stored information, a profile store having no
   --  room for it): reported as Take_Inconsistent, and the
   --  acknowledgement it asked for not sent ("unless this message is
   --  considered as inconsistent")
   procedure Take_Refused (S : EVC_Radio.Session_T;
                           T : ETCS_Variables.T_TRAIN_T)
     with Global => (In_Out => State, Input => EVC_Radio.State),
          Post => Has_Released = Has_Released'Old;

   --  1d. The message of the last Take_Message or Take_Inconsistent was
   --  inconsistent (3.16.3.1.1) and reported: JRU record 13 with its
   --  M_ERROR (7.5.1.64)
   function Error_Noted return Boolean
     with Global => State;
   function Error_Noted_Code return ETCS_Variables.M_ERROR_T
     with Global => State;
   --  3.16.3.4: the reaction to the expiry of T_NVCONTACT was triggered
   --  by the last Evaluate (SUBSET-027 4.2.4.13: M_ERROR 5, safe radio
   --  connection error, recorded by EVC_Core)
   function Contact_Error return Boolean
     with Global => State;

   --  1b. The next message released from the transition buffer, into
   --  Data (Data'First .. Last), with its session
   procedure Take_Released (S    : out EVC_Radio.Session_T;
                            Data : out EVC_Bytes.Byte_Array;
                            Last : out Natural)
     with Global => (In_Out => State),
          Pre  => Has_Released
                  and then Data'Length >= EVC_Ports.RTM_Max_Length
                  and then Data'Last < Positive'Last,
          Post => Last in Data'Range
                  and then EVC_Ports.Valid_RTM (Data (Data'First .. Last));

   --  5. The cycle of the half (after the levels and the mission): the
   --  sessions, the link supervision, the reports to send, the
   --  conditions of 4.6.3. Rules: those of chapter 6 of the cycle
   --  (EVC_System_Version.Rules_Of), read by the Supervised Manoeuvre
   --  @req 3.5.3.4, 3.5.3.4 e), 3.5.3.7.4.1, 3.15.1.3.8, 3.17.2.8
   --  @req 3.5.3.8 d)
   procedure Evaluate (Ctx   : EVC_Radio.Context_T;
                       Rules : EVC_System_Version.Rules_T)
     with Global => (In_Out => (State, Contact, EVC_Radio.State,
                                EVC_Position.State,
                                EVC_System_Version.State),
                     Input  => (EVC_National_Values.State,
                                EVC_Odometry.State, EVC_Mission.State,
                                EVC_Levels.State,
                                EVC_Train_Data.State,
                                EVC_Driver_Requests.State,
                                EVC_Config.State)),
          --  the position report parameters (3.6.5) change
          --  nothing of the position itself
          Post => EVC_Position.LRBG = EVC_Position.LRBG'Old
                  and then EVC_Position.Orientation
                             = EVC_Position.Orientation'Old
                  and then EVC_Position.Manoeuvre_Orientation
                             = EVC_Position.Manoeuvre_Orientation'Old
                  and then EVC_Position.Active_Cab
                             = EVC_Position.Active_Cab'Old
                  and then EVC_Position.Status = EVC_Position.Status'Old
                  and then EVC_Position.Doubt_Over
                             = EVC_Position.Doubt_Over'Old
                  and then EVC_Position.Doubt_Under
                             = EVC_Position.Doubt_Under'Old
                  --  3.14.1.7, 3.16.3.4.5 a): the service brake of
                  --  T_NVCONTACT released only at standstill or by a
                  --  message
                  and then Contact_Supervised (Contact_Brake'Old,
                                               EVC_Odometry.Standstill);

   --  6. The mode changed from From to To (3.5.3.4 c, 3.6.5.1.4, ...)
   --  @req 3.5.3.4 c), 3.5.3.4 g), 3.5.3.8 b), 3.15.1.3.8 b), 4.10.1.3 Table
   --  @req 4.4.6.1.10 b), 5.5.4.1.2
   procedure Mode_Changed (From, To : Mode_T)
     with Global => (In_Out => (State, EVC_Radio.State),
                     Input  => EVC_Mission.State),
          Post => EVC_Radio.Sessions = EVC_Radio.Sessions'Old;

   --  The driver closed the desk during the start of mission
   --  (EVC_Mission.Desk_Closed_In_SoM, A.3.4.1.2 k): A.3.4 column k's
   --  mission with only one radio system deleted (EVC_Sessions.Network)
   procedure Desk_Closed_In_SoM
     with Global => (In_Out => State),
          Post => Has_Released = Has_Released'Old;

   --  A safety critical fault memorised in SL or NL whose error
   --  information (packet 4, M_ERROR 6) is not yet given to the
   --  sessions of a report (EVC_Sessions.Reports.Take_Fault)
   function Fault_Report_Due return Boolean
     with Global => State;

   --  A session to open is due for the next Evaluate
   --  (Mode_Session_Order: in level 2 with a valid stored contact and no
   --  session established or being established)
   function Session_Due return Boolean
     with Global => State;

   --  A fault memorised in Mode taken by Take_Fault: in SL and NL the
   --  error information due, in SL the session to report it
   function Fault_Taken (Mode : Mode_T) return Boolean is
     ((if Mode in M_SL | M_NL then Fault_Report_Due)
      and then (if Mode = M_SL then Session_Due))
     with Global => State;

   --  A safety critical fault memorised in Mode (EVC_Core.Enter_Failure),
   --  nothing in PS; in SL and NL its error information to the RBC (4.4.6.1.6,
   --  4.4.15.1.5, EVC_Sessions.Reports.Take_Fault); in SL the session
   --  to report it (4.4.6.1.10 c), "in level 2": the level is looked at
   --  by the next Evaluate). Decision: its set-up requests are repeated
   --  until successful (3.5.3.7 a) caps only the start of mission and
   --  3.5.3.4 c)); none is opened while one is established or being
   --  established, nor without a valid stored contact
   --  (Mode_Session_Order)
   --  @req 4.4.6.1.10 c)
   procedure Take_Fault (Mode : Mode_T)
     with Global => (In_Out => State),
          Post => Fault_Taken (Mode)
                  and then Has_Released = Has_Released'Old;

   --  After the authority's cycle: Failed is
   --  EVC_Radio_Authority.SH_Request_Failed (the request for shunting
   --  without the RBC's answer after its repetitions, latched until the
   --  next request); at its rise the session with the Supervising RBC the
   --  request went to is terminated (5.6.4.1.2)
   procedure Take_SH_Request_Failed (Failed : Boolean;
                                     Now    : EVC_Radio.Time_Ms_T)
     with Global => (In_Out => (State, EVC_Radio.State)),
          Post => EVC_Radio.Sessions = EVC_Radio.Sessions'Old;

   --  8. The messages and requests of the cycle (EVC_Radio.Send); the
   --  service brake of the safe radio connection (3.16.3.4.2 b) is not
   --  changed by them: it is the one the cycle commanded
   --  @req 3.5.5.3, 3.16.3.5.3
   procedure Produce (Ctx : EVC_Radio.Context_T)
     with Global => (In_Out => (State, EVC_Radio.State, EVC_Radio.Queue),
                     Input  => (EVC_Position.State, EVC_Odometry.State,
                                EVC_Levels.State, EVC_Train_Data.State,
                                EVC_Text_Messages.State, EVC_Mission.State));

   --  The level 2 start of mission (5.4.3.2, EVC_Sessions.Mission), for
   --  EVC_Core after Evaluate: A35 the RBC confirmed the position
   --  (EVC_Position.Revalidate), A24 / A39 the position to delete
   --  (EVC_Position.Delete_Position); A31 / D31 the session being opened
   --  (MSG_ONBOARD waiting 2)
   function Position_Confirmed return Boolean
     with Global => State;
   function Position_To_Delete return Boolean
     with Global => State;
   --  3.15.1.3.8: the contact of the Handing Over RBC retained after the
   --  switch (a test and bench query)
   function Handing_Over_Retained return Boolean
     with Global => State;
   function SoM_Opening return Boolean
     with Global => State;
   --  Of SoM_Opening: begun by the driver's RBC data at 5.4.3.2 S3, not
   --  by D7, so awaiting the RBC whatever the registration until D31
   --  (MSG_ONBOARD waiting 2)
   function SoM_Driver_Opening return Boolean
     with Global => State;
   --  3.5.3.4 h), 3.5.3.4.2: the session the driver's RBC data opened
   --  outside the start of mission is awaited, also while the one it
   --  replaces is terminating (MSG_ONBOARD waiting 2)
   function Entry_Opening return Boolean
     with Global => State;
   --  5.4.3.2 D7 -> S4 without a known RBC contact (MSG_ONBOARD waiting 1
   --  until the registration ends or times out)
   function SoM_Awaiting_Registration return Boolean
     with Global => State;
   --  5.4.3.2 S3 -> A41: of the waits above, the FRMCS registration
   --  awaited after the driver's Radio Network type (MSG_ONBOARD waiting
   --  6, the rest of SoM_Awaiting_Registration being S4)
   function SoM_Awaiting_Type return Boolean
     with Global => State;

   --  (3.5.6, EVC_Sessions.Network), for EVC_Core: the
   --  registration conditions of 3.5.6.7 hold (5.4.3.2 S4 otherwise:
   --  MSG_ONBOARD waiting 1); the radio bits 0-6 of MSG_ONBOARD; its
   --  radio_wait 2, the registration to the network the driver selected
   --  @req 5.10.3.15.2 a), 5.10.3.15.2 a) 1st bullet
   --  @req 5.10.3.15.2 a) 2nd bullet, 5.10.3.15.2 a) 3rd bullet
   function Network_Ready return Boolean
     with Global => (State, EVC_Radio.State);
   function Radio_Bits return Natural
     with Global => (State, EVC_Radio.State),
          Post => Radio_Bits'Result < 128;
   function Registration_Awaited return Boolean
     with Global => State;

   --  (3.18.4.3.6.2, EVC_Sessions.Network), for
   --  EVC_Core: the list of GSM-R networks (MSG_RADIO_NETWORKS) is due
   --  in this cycle; its networks
   function Networks_List_Due return Boolean
     with Global => State;
   --  5.4.3.2 S4 -> A42: the registration was not achieved in time
   function Registration_Timed_Out return Boolean
     with Global => State;
   function Networks_Count return Natural
     with Global => (State, EVC_Radio.State),
          Post => Networks_Count'Result <= 2;
   function Networks_Entry (I : Positive) return ETCS_Variables.NID_MN_T
     with Global => (State, EVC_Radio.State),
          Pre => I <= 2;

   --  3.5.6.1 c), 3.5.6.5: a Radio Network transition order (packet 45)
   --  of a balise group or of the stored information of an RBC message
   procedure Take_Network_Order (Q_Type : Natural;
                                 NID_MN : ETCS_Variables.NID_MN_T)
     with Global => (In_Out => State);

   --  For the tests: the Train Data sent to the RBC (129, or 157 with
   --  packet 11), the SoM position reports (157), the End of Mission
   --  messages (150), since Clear
   function Train_Data_Sent return Natural
     with Global => State;
   function SoM_Reports_Sent return Natural
     with Global => State;
   function EoM_Sent return Natural
     with Global => State;

   --  For the tests: the position reports 136 sent (3.6.5) and
   --  the position report parameters (packet 58) applied
   function Position_Reports_Sent return Natural
     with Global => State;
   function Report_Parameters_Taken return Natural
     with Global => State;

   --  The condition C holds in this cycle (computed by Evaluate)
   function Holds (C : Condition_T) return Boolean
     with Global => State;

   --  [41] (T_NVCONTACT is passed) AND (associated reaction is "train
   --  trip"): 3.16.3.4
   function T_NVCONTACT_Trip return Boolean is (Holds (C_41))
     with Global => State;

   --  3.16.3.4.2 b): the service brake of T_NVCONTACT is commanded
   --  (released by a new message, 3.14.1.7)
   function Service_Brake return Boolean
     with Global => Contact;

   --  The service brake of T_NVCONTACT across the cycle (3.14.1.7,
   --  3.16.3.4.5 a)): Applied is Service_Brake; By_Message says that its
   --  last release was by a new message, of the RBC whose contact applied
   --  it (Take_Message) or of the supervising session after the expiry
   --  (Evaluate), not at standstill nor by a mode; false from each
   --  application
   type Contact_Brake_T is record
      Applied    : Boolean := False;
      By_Message : Boolean := False;
   end record
     with Ghost;

   function Contact_Brake return Contact_Brake_T
     with Ghost, Global => Contact,
          Post => Contact_Brake'Result.Applied = Service_Brake;

   --  4.12.1.2 Table, the row "Check safe radio connection": the modes
   --  whose cell is R
   function Contact_Revoked_In (To : Mode_T) return Boolean is
     (To in M_NP | M_SB | M_SH | M_SR | M_UN | M_TR | M_SN)
     with Ghost;

   --  From Was, the brake released by a message only (Take_Message)
   function Contact_By_Message (Was : Contact_Brake_T) return Boolean is
     (Contact_Brake = Was
      or else (Was.Applied
               and then Contact_Brake
                          = (Applied => False, By_Message => True)))
     with Ghost, Global => Contact;

   --  From Was, the brake not applied at the end only as before, at
   --  Standstill or released by a message (Evaluate)
   function Contact_Supervised (Was        : Contact_Brake_T;
                                Standstill : Boolean) return Boolean is
     (if not Contact_Brake.Applied
      then Contact_Brake = Was or else Standstill
           or else Contact_Brake.By_Message)
     with Ghost, Global => Contact;

   --  From Was, the brake revoked only on entering To of an R cell
   --  (Revoke_Contact_Brake)
   function Contact_Revoked (Was : Contact_Brake_T;
                             To  : Mode_T) return Boolean is
     (Contact_Brake = Was
      or else (Contact_Revoked_In (To)
               and then Contact_Brake
                          = (Applied => False, By_Message => Was.By_Message)))
     with Ghost, Global => Contact;

   --  3.14.1.7: the RBC whose contact was supervised when T_NVCONTACT
   --  passed and applied the service brake still commanded (No_RBC:
   --  none, the reference of 3.16.3.4.1.1 with no session)
   function Contact_Brake_RBC return EVC_Radio.RBC_Id_T
     with Ghost, Global => Contact;

   --  3.14.1.7, 3.16.3.3.3: the message just received on S
   --  (EVC_Received) is a new message of an RBC: S usable, its peer an
   --  RBC, its time stamp later than the one of the message received
   --  before it on S
   function New_Message_From_RBC (S : EVC_Radio.Session_T) return Boolean
     with Ghost, Global => (EVC_Radio.State, EVC_Received.Store);

   --  4.12.1.2 Table, "Check safe radio connection (T_NVCONTACT)": the
   --  service brake of the expiry revoked on entering NP, SB, SH, SR,
   --  UN, TR or SN (maintained in FS, LS and OS; not applied again until
   --  a new expiry)
   --  @req 4.12.1.2 a), 4.12.1.2 b)
   procedure Revoke_Contact_Brake (To : Mode_T)
     with Global => (In_Out => Contact),
          Post   => (if To in M_NP | M_SB | M_SH | M_SR | M_UN | M_TR
                               | M_SN
                     then not Service_Brake
                     else Service_Brake = Service_Brake'Old)
                    and then Contact_Revoked (Contact_Brake'Old, To);

   --  3.5.7.1: the indication status of the safe radio connection with
   --  the relevant RBC (Table 1; MSG_STATUS radio: 0, 1, 2)
   type Indication_T is (No_Connection, Connection_Up, Connection_Lost);
   --  @req 3.5.7.1
   function Indication return Indication_T
     with Global => State;

   --  The system status messages of the catalogue of DMI chapter 15
   --  that started or ended in the cycle (MSG_SYSTEM_STATUS: entry,
   --  event 0 start, 1 end): 3.5.3.7 d) "Trackside not compatible",
   --  3.16.3.4.4 "Communication error" (the service brake; the trip is
   --  the reason of EVC_Procedures). Emptied by Produce.
   Max_Status_Events : constant := 4;
   type Status_Event_T is record
      Entry_Number : Natural range 0 .. 255 := 0;
      Event        : Natural range 0 .. 2 := 0;
   end record;
   function Status_Event_Count return Natural
     with Global => State,
          Post => Status_Event_Count'Result <= Max_Status_Events;
   function Status_Event (I : Positive) return Status_Event_T
     with Global => State,
          Pre => I <= Status_Event_Count;

   --  For the tests: the events and messages taken since Clear
   --  (saturating)
   function Events_Taken return Natural
     with Global => State;
   function Messages_Taken return Natural
     with Global => State;
   --  the session messages 4.8 rejected since Clear (saturating)
   function Messages_Rejected return Natural
     with Global => State;
   --  the mode changes heard and the cycles produced since Clear
   function Mode_Changes_Taken return Natural
     with Global => State;
   function Cycles_Produced return Natural
     with Global => State;

   --  4.8.3 [3]: Train Data sent to the RBC (129, or 157 with
   --  packet 11) and not acknowledged yet (message 8)
   --  @req 4.8.3.1.1 Table-footnote [3]
   function Train_Data_Awaited return Boolean
     with Global => State;

   --  5.21.2.2 S050: the answer to the request for Supervised Manoeuvre is
   --  awaited (MSG_ONBOARD waiting 5); its outcome (1 authorised, 0 not);
   --  the last request of the driver was this one, not one for shunting
   --  (the answer byte of MSG_ONBOARD); the requests sent (message 131)
   function SM_Waiting return Boolean
     with Global => State;
   function SM_Answer return Natural
     with Global => State,
          Post => SM_Answer'Result <= 1;
   function SM_Latest return Boolean
     with Global => State;
   function SM_Requests_Sent return Natural
     with Global => State;

   --  3.18.3.10: the safe consist length information for Supervised
   --  Manoeuvre sent (message 133) and awaiting its acknowledgement
   function SM_Consist_Sent return Natural
     with Global => State;
   function SM_Consist_Awaited return Boolean
     with Global => State;

   --  5.10.3.3.3, 5.10.3.3.5, 5.10.3.15.4: a position report
   --  (136) due to the supervising RBC, sent by the next Produce (with a
   --  session established)
   procedure Request_Position_Report
     with Global => (In_Out => State),
          Post => Has_Released = Has_Released'Old;

   --  5.21.2.2 A075: a Supervised Manoeuvre authorisation whose MA is
   --  opposite to the train orientation was taken, which turns it: the
   --  train integrity information of 3.6.5.2.5 Table 2c [10] and [3]
   procedure Manoeuvre_Turned
     with Global => (In_Out => State),
          Post => Has_Released = Has_Released'Old;

   --  3.7.3.4 b): the RBC transition order, location based information
   --  (the table of 3.6.4.2.4), deleted at a Supervised Manoeuvre
   --  authorisation in the direction opposite to the train orientation
   --  @req 3.7.3.4 b)
   procedure Delete_RBC_Order
     with Global => (In_Out => (State, EVC_Radio.State)),
          Post => EVC_Radio.Sessions = EVC_Radio.Sessions'Old;

   --  3.8.5.1.5: the RBC transition order taken in the cycle by the
   --  group's message or radio message of rank Rank in its cycle
   --  (EVC_Position.Rank_T): the order of the inputs where they enter
   procedure Rank_Order (Rank : EVC_Position.Rank_T)
     with Global => (In_Out => State),
          Post => Has_Released = Has_Released'Old;

   --  4.8.5.6 a), b): the next item released from the transition buffer
   --  is evaluated: an RBC transition order taken before it is stored
   --  prior to it (3.8.5.1.5)
   procedure Next_Message
     with Global => (In_Out => State),
          Post => Has_Released = Has_Released'Old;

   --  A.3.4.1.3 [1] with 3.8.5.1.5: the RBC transition order deleted
   --  as Delete_RBC_Order, unless the message of rank From that asks the
   --  deletion or a later one gave it in the cycle (EVC_Sessions.
   --  Handover.Delete_Prior)
   --  @req A.3.4.1.3 Table-footnote [1]
   procedure Delete_Prior_Order (From : EVC_Position.Rank_T)
     with Global => (In_Out => (State, EVC_Radio.State)),
          Post => EVC_Radio.Sessions = EVC_Radio.Sessions'Old;

   --  An RBC transition order stored (EVC_Sessions.Handover)
   function RBC_Order_Stored return Boolean
     with Global => State;

   --  3.5.3.8 d): the min safe rear end has passed a level transition
   --  border out of level 2 (EVC_Level_Sessions): the establishment of
   --  every session with an RBC being established aborted, its safe
   --  radio connection released (a session with an RIU, ordered in the
   --  level 1 area, is not concerned: 3.5.3.8 h) for it)
   --  @req 3.5.3.8 d)
   procedure Abort_Establishment
     with Global => (In_Out => (State, EVC_Radio.State)),
          Post => Has_Released = Has_Released'Old
                  and then EVC_Radio.Sessions = EVC_Radio.Sessions'Old;

   --  The TIU input "train integrity" (EVC_Ports signal 14: 0 unknown,
   --  1 confirmed, 2 lost), the external source of 3.6.5.2 Table 2c,
   --  evaluated by the next Evaluate
   procedure Take_Integrity_Input (Value : Natural)
     with Global => (In_Out => State),
          Post => Has_Released = Has_Released'Old;

   --  Q_INTEGRITY the next position report carries (3.6.5.2.3 a))
   function Integrity_Status return Natural
     with Global => State;

   --  The group the header of the last message received names (NID_LRBG,
   --  8.4.2.1): the reference of its packets' directions and distances
   function Last_LRBG return EVC_Balise_Groups.Identity_T is
     ((NID_C  => ETCS_Variables.NID_C_T
                   (Interfaces."mod"
                      (EVC_Received.Last_Value (ETCS_Variables.NID_C), 1024)),
       NID_BG => ETCS_Variables.NID_BG_T
                   (Interfaces."mod"
                      (EVC_Received.Last_Value (ETCS_Variables.NID_BG),
                       16384))))
     with Global => EVC_Received.Store;

end EVC_Sessions;
