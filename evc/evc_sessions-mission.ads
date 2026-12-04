--  ETCS on-board (EVC)
--  The session and link half's level 2 parts of the start of mission (5.4.3.2:
--  the RBC contact and its status of 5.4.3.3, A31 the session opened, D31 /
--  A32, the SoM position report of D32 / A33 / A34 and the RBC's answers A35,
--  D34 / A24, D35 / A39 / A40), the Train Data sent to the RBC (3.18.3.4,
--  repeated until acknowledged, 3.18.3.4.1 and 3.18.3.4.2) and the end of
--  mission (5.5.3.1.3, 5.5.3.1.4, 5.5.4.1).
--  A private child of EVC_Sessions, its state a part of the parent's:
--  the parent calls it from its entry points and does what it asks
--  (Request_T: open or terminate a session, show a status message).
--
--  Decisions (doc/EVC-PLAN.md §13):
--  (1) D7 and the radio networks: the session is opened at D7 (stored
--      level 2, position and level valid) with the stored contact when
--      one is known; with none the driver's entry (S3) opens it. The
--      Radio Network type and the registration of D7 / S4 (3.5.6) are
--      the Network child's: this unit is told whether S3's contact
--      options are offered (the driver's RBC data are taken only then)
--      and marks where the opening began (S3 or D7), which S4's
--      handling and the set-up request read.
--  (2) The Train Data of the start of mission go in the SoM position
--      report (A33 / A34, packet 11) when they are valid then; message 8
--      acknowledges them as it does message 129 (D15).
--  (3) Message 8 acknowledges the Train Data when its second T_TRAIN
--      (8.7.4 field 6) is the T_TRAIN of the message that carried them.
--  (4) The Train Data are repeated every 15 s ("waiting time before
--      radio message repetition", A.3.1) until acknowledged, without a
--      limit: an RBC that never acknowledges keeps the train at S11.
--  (5) D34 / D35 "a valid train position referred to an unlinked balise
--      group": the position status is Valid while the report did not say
--      "valid referred to an LRBG" (the status is kept), else it is
--      deleted (A24, A39).
--  (6) N_AXLE of packet 11 is the installation datum
--      EVC_Config.Fixed_Train_T N_Axle, carried with the categories of
--      the Train Data (EVC_Train_Data.Categories_T) as the traction
--      systems are; M_AIRTIGHT is the driver's entry.

with ETCS_Message_Catalogue; use ETCS_Message_Catalogue;
with EVC_Driver_Requests;
with EVC_Levels;
with EVC_Mission;
with EVC_Odometry;
with EVC_Position;
with EVC_Received;
with EVC_Train_Data;

--  @req 3.18.3.4, 3.18.3.4 a), 3.18.3.4 b), 3.18.3.4 c), 3.18.3.4 d)
--  @req 3.18.3.4 e), 3.18.3.4 f), 3.18.3.4 g), 3.18.3.4 h), 3.18.3.4 i)
--  @req 3.18.3.4.2, 5.4.3.2 A24, 5.4.3.2 A31, 5.4.3.2 A32, 5.4.3.2 A33
--  @req 5.4.3.2 A34, 5.4.3.2 A35, 5.4.3.2 A39, 5.4.3.2 A40, 5.4.3.2 D7
--  @req 5.4.3.2 D15, 5.4.3.2 D31, 5.4.3.2 D32, 5.4.3.2 D34, 5.4.3.2 D35
--  @req 5.4.3.2 D11
--  @req 5.4.3.2 S3, 5.4.3.2 S11, 5.4.3.2.2, 5.4.5.3 j), 5.5.3.1.3, 5.5.3.1.4
--  @req 5.5.4.1.1, 5.5.4.1.1.1, 5.5.4.1.2, 5.10.3.1.3, 5.10.3.2.2, 5.10.3.7.2
--  @req 5.10.3.15.2, 5.10.3.15.2 b)
private package EVC_Sessions.Mission
  with SPARK_Mode => On,
       Abstract_State => (State with Part_Of => EVC_Sessions.State)
is

   --  What the parent does for the procedure in the cycle
   type Request_T is record
      --  A31: establish a session with RBC on Radio, the three attempts
      --  of A.3.1 (Capped)
      Open      : Boolean := False;
      RBC       : EVC_Radio.RBC_Id_T := EVC_Radio.No_RBC;
      Radio     : ETCS_Variables.NID_RADIO_T := 0;
      --  A40, 5.5.4.1.1: terminate this session
      Stop      : Boolean := False;
      Session   : EVC_Radio.Session_T := 1;
      --  A40: "Train is rejected" (DMI entry 20) to show
      Rejected  : Boolean := False;
      --  3.5.3.8 a): the desk closed during the start of mission
      Desk_Closed : Boolean := False;
   end record;

   procedure Clear
     with Global => (Output => State);

   --  1. The messages of the procedure received on S (8, 40, 41, 43):
   --  Taken when Kind is one of them
   procedure Take_Answer (S     : EVC_Radio.Session_T;
                          Kind  : Message_Kind_T;
                          Taken : out Boolean)
     with Global => (In_Out => (State, EVC_Radio.State),
                     Input  => (EVC_Received.Store, EVC_Position.State));

   --  5. The steps of the cycle
   --  Queued: a session with Queued_RBC waits for a free session
   --  (3.5.3.5.2: the one it replaces is being terminated); X1_EoM: the
   --  end of mission of X = 1 operated (EVC_System_Version.Rules_T);
   --  Offered: the sub-conditions under which 5.4.3.2 S3 offers the
   --  options for the RBC contact information hold
   --  (Network.RBC_Contact_Offered); Short: the option of the short
   --  number is offered (Network.Short_Number_Offered)
   procedure Evaluate (Ctx        : EVC_Radio.Context_T;
                       Queued     : Boolean;
                       Queued_RBC : EVC_Radio.RBC_Id_T;
                       X1_EoM     : Boolean;
                       Offered    : Boolean;
                       Short      : Boolean;
                       Req        : out Request_T)
     with Global => (In_Out => (State, EVC_Radio.State),
                     Input  => (EVC_Mission.State, EVC_Levels.State,
                                EVC_Position.State, EVC_Train_Data.State,
                                EVC_Driver_Requests.State));

   --  5.10.3.15.2 b): the driver's Radio data
   --  entered outside the start of mission (MSG_DRIVER_DATA kind 5),
   --  read as at S3 of 5.4.3.2 ("by the same means as for Start of
   --  Mission"): no option taken unless Offered (S3's "only if any of
   --  the following sub-conditions is fulfilled",
   --  Network.RBC_Contact_Offered); Found when usable, the contact to
   --  call in RBC / Radio; a contact entered (choice 0) is stored,
   --  valid; the short number only when Short
   --  (Network.Short_Number_Offered)
   procedure Take_Radio_Data (Offered : Boolean;
                              Short   : Boolean;
                              Found   : out Boolean;
                              RBC     : out EVC_Radio.RBC_Id_T;
                              Radio   : out ETCS_Variables.NID_RADIO_T)
     with Global => (In_Out => (State, EVC_Radio.State),
                     Input  => EVC_Driver_Requests.State),
          Post   => (if not Offered then not Found);

   --  5.5.2.1, 5.5.2.3: the change From -> To ends a mission (also what
   --  3.5.3.4 c) leaves out)
   function Ends_Mission (From, To : EVC_Modes.Mode_T) return Boolean
     with Global => EVC_Mission.State;

   --  6. 5.5.2: the end of mission by the mode entered
   --  @req 3.15.1.3.4.1
   procedure Mode_Changed (From, To : EVC_Modes.Mode_T)
     with Global => (In_Out => State,
                     Input  => (EVC_Mission.State, EVC_Radio.State));

   --  3.15.1.3.3: the valid Train Data to the session S
   --  (the Accepting RBC's), their acknowledgement awaited from it
   --  @req 3.15.1.3.3
   procedure Send_Train_Data (S : EVC_Radio.Session_T;
                              Ctx : EVC_Radio.Context_T)
     with Global => (In_Out => (State, EVC_Radio.State, EVC_Radio.Queue),
                     Input  => (EVC_Position.State, EVC_Odometry.State,
                                EVC_Levels.State, EVC_Train_Data.State,
                                EVC_Mission.State));

   --  8. The messages of the cycle: 157, 129, 150
   procedure Produce (Ctx : EVC_Radio.Context_T)
     with Global => (In_Out => (State, EVC_Radio.State, EVC_Radio.Queue),
                     Input  => (EVC_Position.State, EVC_Odometry.State,
                                EVC_Levels.State, EVC_Train_Data.State,
                                EVC_Mission.State));

   --  A35 (the RBC confirmed the position) and A24 / A39 (to delete it)
   --  in this cycle, for EVC_Core (EVC_Position); cleared by Produce
   function Position_Confirmed return Boolean
     with Global => State;
   function Position_To_Delete return Boolean
     with Global => State;

   --  A31 / D31: the session of the start of mission is being opened
   --  (MSG_ONBOARD waiting 2)
   function Opening return Boolean
     with Global => State;

   --  Of Opening: A31 begun by the driver's RBC data at S3, not by
   --  D7, so not S4's: the set-up request repeated on EURORADIO's
   --  failures whatever the registration (3.5.3.7 a), 3.5.6.7 holding
   --  back an order received from trackside only) until D31
   function Driver_Opening return Boolean
     with Global => State;
   --  Driver_Opening, and RBC is the one it opens the session with
   function Driver_Opens (RBC : EVC_Radio.RBC_Id_T) return Boolean
     with Global => State;

   --  3.5.3.4 h): the session the driver's RBC data opened outside the
   --  start of mission is awaited (MSG_ONBOARD waiting 2)
   function Entry_Opening return Boolean
     with Global => State;

   --  5.4.3.2 D7 -> S4 in level 2 without a known RBC contact: the
   --  registration to the Radio Network awaited, no session being opened
   function Awaiting_Registration return Boolean
     with Global => State;

   --  A31 to A33: the session of the start of mission is being opened or
   --  its SoM position report is due (EVC_Sessions.Reports, 3.6.5.1.4 h)
   function Reporting return Boolean
     with Global => State;

   --  For the tests: the Train Data sent (129 or 157 with packet 11),
   --  the SoM position reports and the End of Mission messages sent
   function Train_Data_Sent return Natural
     with Global => State;
   function Reports_Sent return Natural
     with Global => State;
   function EoM_Sent return Natural
     with Global => State;

   --  4.8.3 [3]: Train Data sent to the RBC and their
   --  acknowledgement (message 8) not received yet
   function Train_Data_Awaited return Boolean
     with Global => State;

end EVC_Sessions.Mission;
