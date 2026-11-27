--  ETCS on-board (EVC)
--  The position reports of the session and link half (3.6.5, message
--  136, 8.6.6), sent to the supervising RBC on the events of 3.6.5.1.4
--  and as the position report parameters of packet 58 ask (3.6.5.1.5,
--  3.6.5.1.7), and the deletion of those parameters on entering level 1
--  (4.9.1.3). Entry points, numbered as in EVC_Sessions: Take_Message,
--  Evaluate, Mode_Changed, Produce (Request: the integrity reports;
--  Supervise_Mode_Report before Evaluate: the report of SH or PT awaiting
--  the RBC's reply, 5.6.4.2, 5.11.4.1.1); the radio infill request of
--  3.9.3.10 (message 153): Take_Infill_Area with an RIU's order, its
--  area written, Produce_Infill after Produce.
--
--  A private child of EVC_Sessions, its state a part of the parent's.
--  EVC_Position computes what the position knows (Report_Triggers:
--  standstill reached and left, the LRBG passed, the periods, the
--  locations, "immediately") and keeps the parameters; this unit adds
--  the events the radio and the modes know, decides and sends.
--
--  Decisions (doc/EVC-PLAN.md §13):
--  (1) The mode change (b) and the level change (g) are seen here, in
--      the cycle they happen (Mode_Changed, the level at Evaluate): the
--      report goes at the end of that cycle with its consequences
--      (3.6.5.1.4.1); the same triggers of EVC_Position, one cycle
--      later, are not used.
--  (2) h) "a communication session is successfully established": the
--      supervising RBC's session becomes established (EVC_Radio.
--      In_Communication); during the level 2 start of mission the SoM
--      position report (157, EVC_Sessions.Mission) is that report.
--  (3) Reports go to the supervising RBC's session only while it is
--      established and its connection up; an event meanwhile is not
--      kept (the next event or period reports the position).
--  (4) Packet 58 is taken from any message the half passes to the
--      authority (its acceptance, 4.8, is the authority half's) and is
--      referred to the LRBG of the message; applied by the next
--      Evaluate (EVC_Position.Set_Report_Parameters; refused when that
--      group is none the position keeps).
--  (5) The periods of 3.6.5.1.5 a) and b) run from the parameters'
--      reception and from their own last report (EVC_Position): a
--      report for another reason does not restart them.
--  (6) c), d) of 3.6.5.1.4 (integrity) are EVC_Sessions.Integrity's,
--      requested through Request; f) is the level change.

pragma Unevaluated_Use_Of_Old (Allow);

with EVC_Balise_Groups;
with EVC_Levels;
with EVC_Modes;
with EVC_Odometry;
with EVC_Position;
with EVC_Received;
with EVC_Sessions.Integrity;
with EVC_Text_Messages;
with ETCS_Variables;

--  @req 3.4.2.3.3.1, 3.6.5.1.2, 3.6.5.1.4, 3.6.5.1.4 a), 3.6.5.1.4 b)
--  @req 3.6.5.1.4 g), 3.6.5.1.4 h), 3.6.5.1.4 i), 3.6.5.1.4 j), 3.6.5.1.4.1
--  @req 3.6.5.1.6, 3.6.5.1.8, 5.10.3.1.5, 5.10.3.2.5, 5.10.3.7.5, 5.10.3.15.3
private package EVC_Sessions.Reports
  with SPARK_Mode => On,
       Abstract_State => (State with Part_Of => EVC_Sessions.State)
is

   procedure Clear
     with Global => (Output => State);

   --  1. The message accepted on S (EVC_Received): its packet 58, kept
   --  for Evaluate
   procedure Take_Message
     with Global => (In_Out => State, Input => EVC_Received.Store);

   --  5. The parameters received to EVC_Position; the events of the
   --  cycle (3.6.5.1.4, 3.6.5.1.5) that make a report due. SoM: the
   --  start of mission sends its own report (decision 2)
   --  Mode: the mode of the cycle, for the table of 4.5.2 ("Report
   --  Train Position": which event is reported in which mode)
   --  @req 4.4.15.1.4, 3.6.5.1.2 g), 3.18.4.5.4, 3.18.4.5.4.1
   procedure Evaluate (SoM : Boolean; Mode : EVC_Modes.Mode_T)
     with Global => (In_Out => (State, EVC_Position.State),
                     Input  => (EVC_Radio.State, EVC_Levels.State,
                                EVC_Odometry.State, EVC_Mission.State)),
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
                             = EVC_Position.Doubt_Under'Old;

   --  6. 3.6.5.1.4 b): the mode changed
   --  4.5.2: not on entering PS (no "X" in its column), nor from PS
   --  to SH (its note {2}), nor in NP, SF, IS
   --  @req 5.11.2.2 A030, 5.11.2.2 A115
   procedure Mode_Changed (From, To : EVC_Modes.Mode_T)
     with Global => (In_Out => State);

   --  5.6.4.2, 5.11.4.1.1: the report of the mode change to SH or to PT
   --  sent to the supervising RBC's established session awaits the RBC's
   --  reply (for SH its order to terminate the session, the session no
   --  longer established; for PT message 6, the exit from TR recognised);
   --  without it the report is repeated at the next Produce after the
   --  fixed waiting time of A.3.1 (15 s), three times. Failed: the session
   --  still without the reply the waiting time after the last repetition,
   --  to terminate (5.6.4.3, 5.11.4.1.2), No_Session else
   --  @req 5.6.4.2, 5.6.4.3, 5.11.4.1.1, 5.11.4.1.2
   procedure Supervise_Mode_Report (Now    : EVC_Radio.Time_Ms_T;
                                    Failed : out EVC_Radio.Session_Ref_T)
     with Global => (In_Out => State, Input => EVC_Radio.State);

   --  4.5.2: the change From -> To is reported (Mode_Changed's rule)
   function Mode_Reported (From, To : EVC_Modes.Mode_T) return Boolean is
     (To not in EVC_Modes.M_NP | EVC_Modes.M_PS | EVC_Modes.M_SF
              | EVC_Modes.M_IS
      and then not (From = EVC_Modes.M_PS and then To = EVC_Modes.M_SH))
     with Global => null;

   --  sessions beyond the supervising RBC's
   type Targets_T is array (EVC_Radio.Session_T) of Boolean;
   No_Targets : constant Targets_T := (others => False);

   --  8. The report due, message 136 with packet 0 or 1 (3.6.5.1.2), to
   --  the supervising RBC and to Also (3.15.1.3.4: both RBCs of a
   --  handover); to Forced whether due or not (3.15.1.3.9). A report due
   --  while the safe radio connection is lost is considered as sent
   --  (3.5.4.5): not given to the port, not kept for the reconnection
   --  @req 3.15.1.3.4, 3.16.4.1, 3.5.4.5
   procedure Produce (Ctx    : EVC_Radio.Context_T;
                      Also   : Targets_T := No_Targets;
                      Forced : Targets_T := No_Targets)
     with Global => (In_Out => (State, EVC_Radio.State, EVC_Radio.Queue,
                                EVC_Sessions.Integrity.State),
                     Input  => (EVC_Position.State, EVC_Odometry.State,
                                EVC_Levels.State, EVC_Mission.State));

   --  For the tests: the reports sent, the parameters applied
   --  8. Message 158, the driver acknowledgement report of each text
   --  message acknowledged in the cycle with a request to report it,
   --  with the position report (8.6.16), to the session established with
   --  the RBC of the request. Decision: no session established with that
   --  RBC, the report is not sent (3.12.3.5.2 names no wait); none to
   --  an RBC of system version 1 (6.6.3.2 [6]: Q_TEXTREPORT set to 0;
   --  6.6.3.4.1.5: 3.12.3.5.2 does not apply, the 158 not relevant in
   --  the table of 6.6.3.4.5)
   --  @req 3.12.3.5.2
   --  @req 6.6.3.4.1.5
   procedure Produce_Text_Acks (Ctx : EVC_Radio.Context_T)
     with Global => (In_Out => (State, EVC_Radio.State, EVC_Radio.Queue,
                                EVC_Sessions.Integrity.State),
                     Input  => (EVC_Position.State, EVC_Odometry.State,
                                EVC_Levels.State, EVC_Text_Messages.State,
                                EVC_Mission.State));

   --  The radio infill area of an order of a packet 133 to establish a
   --  session with the RIU RIU (EVC_Sessions.Take_RIU_Order), ending at
   --  its next main signal balise group NMBG (3.9.3.8 b)). An area goes
   --  with its order: it replaces only the area of an earlier order for
   --  the same RIU whose location is not passed (as the order replaces
   --  that order); the areas of other RIUs are kept, each entered at its
   --  own location. An area of the same RIU whose location is passed and
   --  whose exit is not yet reported is kept too, the new one waiting
   --  until that exit is reported or the session with its RIU is gone
   --  (3.9.3.10 b): the next main signal balise group may carry the next
   --  order)
   procedure Take_Infill_Area (RIU  : EVC_Radio.RBC_Id_T;
                               NMBG : EVC_Balise_Groups.Identity_T)
     with Global => (In_Out => State);

   --  The RIUs of the orders to establish a session whose location is
   --  not yet passed, one per place of the orders (none: No_RBC)
   type Awaited_T is array (RIU_Order_Index_T) of EVC_Radio.RBC_Id_T;

   --  The order to establish a session with RIU (every RIU when Every)
   --  deleted or given up: the area whose location is not passed is
   --  dropped at once; Ending, the session with RIU being terminated: the
   --  area whose location is passed too, after the next Produce_Infill
   --  (its exit, due in that cycle, is reported first)
   procedure Drop_Infill_Area (RIU    : EVC_Radio.RBC_Id_T;
                               Ending : Boolean;
                               Every  : Boolean := False)
     with Global => (In_Out => State);

   --  8. Message 153 (8.6.11) to the RIU of each area, the first of its
   --  RIU, its session established: Q_INFILL 0 (enter) once the location
   --  of its order is passed (no order to establish a session with its
   --  RIU in Awaited), Q_INFILL 1 (exit) once its next main signal
   --  balise group is read (it becomes the LRBG) or is found missed
   --  (3.16.2.3.1: its expectation window ended, b); a group the linking
   --  places beyond it read, a), c)),
   --  each once, the exit after the entry; with the identity of that
   --  group and the position report, packet 0 or 1 as the message 136's
   --  (3.6.5.1.2), in the coding of the session's version. Decisions: an
   --  entry passed before the session is established is reported once it
   --  is; the group read or missed before the location is passed does
   --  not end the area (it is the area's end, beyond its start); the
   --  missed group is only seen when it was announced by linking (an
   --  expectation window exists); nothing to an RIU whose session is
   --  not established, but the exit to a session in Ending, terminated
   --  in this cycle, its 156 not yet sent (called before it): the group
   --  read with the order to terminate at it (3.9.3.10 b), 3.5.5.3)
   --  @req 3.9.3.10, 3.9.3.10 a), 3.9.3.10 b), 3.9.3.11, 3.9.3.11 a)
   --  @req 3.9.3.11 b), 3.9.3.11 c), 3.9.3.11 d)
   procedure Produce_Infill (Ctx     : EVC_Radio.Context_T;
                             Awaited : Awaited_T;
                             Ending  : Targets_T)
     with Global => (In_Out => (State, EVC_Radio.State, EVC_Radio.Queue),
                     Input  => (EVC_Position.State, EVC_Odometry.State,
                                EVC_Levels.State,
                                EVC_Sessions.Integrity.State));

   function Reports_Sent return Natural
     with Global => State;
   function Parameters_Taken return Natural
     with Global => State;

   --  a report due for another reason (5.10.3.3.3, 5.10.3.3.5,
   --  5.10.3.15.4: the exit from level 2), sent by the next Produce
   procedure Request
     with Global => (In_Out => State);

   --  3.16.3.1.1.2, 3.16.4.1: an inconsistent message
   --  received on S, reported by packet 4 with Error (7.5.1.64) in the
   --  message 136 of the next Produce once S is established: to the
   --  sessions of that report when S is one of them, so to both RBCs
   --  while connected to both (decision of the user: 3.15.1.3.4 makes no
   --  exception, packet 4 names neither the message nor the RBC); to S
   --  alone otherwise
   --  @req 3.6.5.1.4 l), 3.16.3.1.1.2, 3.15.1.3.4
   procedure Request_Error (S     : EVC_Radio.Session_T;
                            Error : ETCS_Variables.M_ERROR_T)
     with Global => (In_Out => State);

   --  A safety critical fault memorised in SL or NL whose packet 4
   --  (M_ERROR 6, 7.5.1.64) is not yet given to the sessions of a report
   function Fault_Due return Boolean
     with Global => State;

   --  4.4.6.1.6, 4.4.15.1.5: "should also try to send an error
   --  information to the RBC". Decision (the clauses are silent): the
   --  error is kept until the supervising RBC's session is established
   --  (the session of 4.4.6.1.10 c) in SL in level 2, opened by
   --  EVC_Sessions), then given by Produce in its 136 to the sessions of
   --  a report, both RBCs while connected to both (3.15.1.3.4); one
   --  packet 4 per fault
   --  @req 3.15.1.3.4
   procedure Take_Fault
     with Global => (In_Out => State),
          Post => Fault_Due;

   --  3.16.4.1, 3.16.4.2: the balise group errors of the cycle (the linking
   --  reactions of EVC_Position, applied or not: M_ERROR 0, 3.16.2.3; 7 the
   --  double linking error, 3.16.2.7.1; 8 the double repositioning error,
   --  3.16.2.7.2; the inconsistent message of a
   --  linked group 1, 3.16.2.4, of an unlinked one 2, 3.16.2.5, with or
   --  without a reaction, 3.16.4.2; the odometer accuracy monitoring on
   --  the cycle it reaches a threshold, 9 the impairment threshold,
   --  3.6.8.5, 10 the safety threshold, 3.6.8.7), reported in level 2
   --  while the supervising RBC's session is established, by Produce to
   --  the sessions of its report: while connected to both RBCs to both
   --  (3.15.1.3.4). 3.16.4.3: a group
   --  marked linked and not in the linking information is no linking
   --  reaction, so not reported. Decision: one report per cycle, the
   --  safety threshold first (the mode is SF, it implies the impairment:
   --  9 is not sent with it), the double repositioning error, the double
   --  linking error, then a
   --  linked group's message, an
   --  unlinked group's, the single linking error, the impairment; an
   --  error without an established session is not kept for a later one;
   --  while the supervising session's connection is lost (the session
   --  kept, 3.5.4.1) the error waits for the connection set up again
   --  ("as soon as the availability of a safe radio connection permits",
   --  decision: the last error of the wait, one report)
   --  @req 3.16.4.1, 3.16.4.3, 3.6.5.1.4 l), 3.15.1.3.4
   procedure Request_Balise_Errors (In_L2 : Boolean)
     with Global => (Input  => (EVC_Position.State, EVC_Radio.State),
                     In_Out => State);

   --  3.9.3.6 b): the RIU of the current radio infill area, the location
   --  of its order passed and its exit not reported (none: No_RBC)
   function Current_Area_RIU return EVC_Radio.RBC_Id_T
     with Global => State;

end EVC_Sessions.Reports;
