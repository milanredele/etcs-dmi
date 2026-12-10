--  ETCS on-board (EVC)
--  The session and link half of the procedure Supervised Manoeuvre of 5.21 up
--  to the RBC's answer (S0, E015, A045 the request, message 131, S050 the wait
--  with the repetitions of 5.21.4.1, the answers 4 and 5 matched by their time
--  stamp, 4.8.4 [14], A220 "SM refused"). What message 4 authorises (the MA,
--  C_81, the mode) is the authority half's (EVC_Radio_Authority).
--
--  A private child of EVC_Sessions, its state a part of the parent's:
--  the parent calls it from its entry points and shows the system
--  status messages it asks for.
--
--  Decisions:
--  (1) S0 without a communication session with the Supervising RBC: the
--      request fails at once ("SM request failed"), as the request for
--      shunting of 5.6 does.
--  (2) A045: the position report is packet 0 of the on-board's position
--      (its front end as the train position has it); packet 12 with the
--      Train Data of the on-board (EVC_Train_Data) as the default Train
--      Data for Supervised Manoeuvre, sent when the mode is not SM (the
--      installation has no default set of its own yet).
--  (3) 5.21.4.1 repeats "in case a communication session is
--      established": without it the message due is counted as not sent
--      (Send_Request) and the time-outs run on to the end of the count.
--      A mode change leaves the request, to the letter: S050 is left by
--      E115, E215 or that count only, and 4.8.4 judges messages 4 and 5
--      in the mode of their reception ('SM Authorisation', 'SM refused':
--      A [14] in SB, FS, AD, LS, SR, OS, PT [1]; R elsewhere).
--  (4) The answer byte of MSG_ONBOARD is this procedure's from a request
--      for Supervised Manoeuvre until the driver selects Shunting (the
--      DMI reads it in the frame that ends the wait 5).

with ETCS_Message_Catalogue; use ETCS_Message_Catalogue;
with EVC_Driver_Requests;
with ETCS_Train_Packets.P10;
with EVC_Levels;
with EVC_Mission;
with EVC_Odometry;
with EVC_Position;
with EVC_Received;
with EVC_System_Version;
with EVC_Train_Data;

--  @req 5.21.2.2 S0, 5.21.2.2 A045, 5.21.2.2 S050, 5.21.4.1
private package EVC_Sessions.Manoeuvre
  with SPARK_Mode => On,
       Abstract_State => (State with Part_Of => EVC_Sessions.State)
is

   procedure Clear
     with Global => (Output => State);

   --  S0, E015: the driver's selection of the cycle starts the request
   --  (Order_Stored: an RBC transition order is stored); S050, 5.21.4.1:
   --  the repetitions and their end. Status: the DMI system status entry
   --  to show (0 none). Rules.No_Supervised_Manoeuvre (X = 1, or the
   --  supervising RBC of 2.0 .. 2.2): 5.21 does not apply, the selection
   --  starts nothing (the DMI does not offer it then: the session byte
   --  of MSG_ONBOARD is 3 only with a supervising RBC above 2.2)
   --  @req 4.4.21.1.3
   --  @req 6.6.2.3.1, 6.6.2.3.2, 6.6.2.3.6, 6.6.2.3.7, 6.6.4.3.1
   procedure Evaluate (Ctx          : EVC_Radio.Context_T;
                       Order_Stored : Boolean;
                       Rules        : EVC_System_Version.Rules_T;
                       Status       : out Natural)
     with Global => (In_Out => State,
                     Input  => (EVC_Radio.State, EVC_Levels.State,
                                EVC_Position.State, EVC_Odometry.State,
                                EVC_Train_Data.State, EVC_Mission.State,
                                EVC_Driver_Requests.State)),
          Post => Status <= 255;

   --  4.8.4 [14], S050 E115 / E215: message 4 or 5 (Kind) of session S
   --  answers the last request sent when its second T_TRAIN is that
   --  request's time stamp, the wait over or not, and ends the wait,
   --  accepted or rejected (4.8.3 [4], [5], [17] alike); Matched: taken;
   --  Refused: message 5, the driver to be told (A220); one not matched
   --  is not taken, nor its packet 45; message 4 is not matched while a
   --  message 133 is not acknowledged (4.8.3 [17])
   --  @req 4.8.4.2 Table-footnote [13], 4.8.4.2 Table-footnote [14]
   --  @req 4.8.3.1.1 Table-footnote [4], 4.8.3.1.1 Table-footnote [5]
   --  @req 4.8.3.1.1 Table-footnote [17]
   procedure Take_Answer (S       : EVC_Radio.Session_T;
                          Kind    : Message_Kind_T;
                          Matched : out Boolean;
                          Refused : out Boolean)
     with Global => (In_Out => State, Input => EVC_Received.Store),
          Post => (if Refused then Matched);

   --  3.18.3.10.1: message 7 of session S acknowledges the safe consist
   --  length information sent (message 133) when its second T_TRAIN is
   --  the time stamp of that message
   --  @req 3.18.3.10
   procedure Take_Consist_Ack (S : EVC_Radio.Session_T)
     with Global => (In_Out => State, Input => EVC_Received.Store);

   --  Packet 10 (7.4.3.4.3) of the safe consist length of the train
   --  interface: its lengths when available, Q_SAFECONSISTLENGTH 0 when
   --  not (5.4.3.2 A33 / A34 and message 133 use it too)
   function Consist_Packet return ETCS_Train_Packets.P10.Packet_T
     with Global => EVC_Train_Data.State;

   --  message 133 sent (the resends after a lost connection included)
   --  and awaiting its acknowledgement
   function Consist_Sent return Natural
     with Global => State;
   function Consist_Awaited return Boolean
     with Global => State;

   --  A045: message 131 when due; 3.18.3.10: message 133 when due
   procedure Produce (Ctx : EVC_Radio.Context_T)
     with Global => (In_Out => (State, EVC_Radio.State, EVC_Radio.Queue),
                     Input  => (EVC_Position.State, EVC_Odometry.State,
                                EVC_Levels.State, EVC_Train_Data.State));

   --  3.15.1.3.3: in Supervised Manoeuvre the safe consist length
   --  information (message 133) to the Accepting RBC instead of the Train
   --  Data, once its session S is established; message 7 is then awaited
   --  on S
   --  @req 3.15.1.3.3
   procedure Send_Consist_To (S : EVC_Radio.Session_T;
                              Ctx : EVC_Radio.Context_T)
     with Global => (In_Out => (State, EVC_Radio.State, EVC_Radio.Queue),
                     Input  => (EVC_Position.State, EVC_Odometry.State,
                                EVC_Levels.State, EVC_Train_Data.State));

   --  S050: the answer is awaited (MSG_ONBOARD waiting 5)
   function Waiting return Boolean
     with Global => State;

   --  the outcome of the last request: 1 authorised, 0 not; Latest: the
   --  last request of the driver was this one (decision 4)
   function Answer return Natural
     with Global => State,
          Post => Answer'Result <= 1;
   function Latest return Boolean
     with Global => State;

   --  the requests sent (message 131, repetitions included)
   function Sent_Count return Natural
     with Global => State;

end EVC_Sessions.Manoeuvre;
