--  ETCS on-board (EVC)
--  The session and link half (see the specification): the
--  communication sessions of 3.5 and the link of 3.16.3.

pragma Unevaluated_Use_Of_Old (Allow);

with ETCS_Bits;
with ETCS_Catalogue;
with ETCS_Message;
with ETCS_Message_Catalogue; use ETCS_Message_Catalogue;
with ETCS_Track_Packets.P42;
with ETCS_Track_Packets.P131;
with ETCS_Track_Packets.P143;
with ETCS_Train_Packets.P2;
with ETCS_Train_Packets.P3_V1_0;
with ETCS_Variables;         use ETCS_Variables;
with EVC_Acceptance;
with EVC_DMI_Port;
with EVC_Radio_Acceptance;
with EVC_Radio_Authority;
with EVC_Sessions.Handover;
with EVC_Sessions.Integrity;
with EVC_Sessions.Manoeuvre;
with EVC_Sessions.Mission;
with EVC_Sessions.Network;
with EVC_Sessions.Reports;
with Interfaces;             use Interfaces;

package body EVC_Sessions
  with SPARK_Mode => On,
       Refined_State => (State => (Events, Messages, Rejected_N,
                                   Held_Back, Held,
                                   Mode_Changes, Cycles, Links, Order,
                                   Pending, Pending_RIU, RIU_Orders, RIU_End,
                                   Acks, Ack_N,
                                   NV, Ind,
                                   Requesting, Timer_On, Timer_Since,
                                   Shown, SB_Shown, Status_List, Status_N,
                                   Noted, Noted_Code, Phones, Mode_Session,
                                   Mode_Capped, Sleeping, Desk_Was_Open,
                                   SH_Failed_Seen,
                                   Contact_Tripped,
                                   In_Hole, Ref_On, Ref_Ms,
                                   EVC_Sessions.Handover.State,
                                   EVC_Sessions.Integrity.State,
                                   EVC_Sessions.Manoeuvre.State,
                                   EVC_Sessions.Mission.State,
                                   EVC_Sessions.Network.State,
                                   EVC_Sessions.Reports.State),
                       Contact => (Contact_SB, NV_By_Message))
is

   package R renames EVC_Radio;
   use type R.Session_State_T;
   use type R.Session_Ref_T;
   use type R.RBC_Id_T;
   use type ETCS_Catalogue.Packet_Kind_T;
   use type ETCS_Catalogue.Sender_T;

   subtype Session_T is R.Session_T;
   subtype Time_Ms_T is R.Time_Ms_T;

   --  Fixed values (A.3.1) and the system version (3.17, 7.5.1.79)

   --  "The number of times to try to establish a safe radio connection"
   Max_Attempts : constant := 3;
   --  "Repetition of radio messages (i.e. excluding the first sending)"
   Max_Repeats  : constant := 3;
   --  "Waiting time before radio message repetition", "Waiting time for
   --  system version message", "Waiting time for acknowledgement of
   --  session establishment": all 15 s
   Wait_Ms      : constant := 15_000;
   --  "Maximum time to maintain a communication session in case of
   --  failed re-connection attempts"
   Keep_Ms      : constant := 300_000;
   --  "Additional delay time to disconnection on supervision of safe
   --  radio connection"
   Extra_Ms     : constant := 60_000;

   --  A.3.1: the "connection status" timer (3.5.7.2)
   Status_Timer_Ms : constant := 45_000;

   --  7.5.1.96: NID_RBC "contact last known RBC" (3.5.3.13)
   Last_Known_RBC  : constant := 16_383;

   --  State

   --  What this half keeps of a session (the table is EVC_Radio's)
   type Link_T is record
      --  3.5.3.7 a: the requests to set up the safe radio connection are
      --  repeated at most Max_Attempts times (Capped) or until success
      Capped      : Boolean := False;
      Attempts    : Natural := 0;
      --  the requests of the next Produce
      Request_Due : Boolean := False;
      Release_Due : Boolean := False;
      --  the start of the current wait (the system version, the
      --  acknowledgement of 159 or of 156, the connection lost) and the
      --  repetitions made in it
      Since       : Time_Ms_T := 0;
      Repeats     : Natural range 0 .. Max_Repeats := 0;
      --  the messages of the next Produce
      Send_155    : Boolean := False;
      Send_159    : Boolean := False;
      Send_154    : Boolean := False;
      Send_156    : Boolean := False;
      --  3.5.3.7.4: message 38 awaited
      Ack_Awaited : Boolean := False;
      --  3.17.2.3: the version of an RIU given at its contact, for the
      --  operated version at the next Evaluate
      RIU_Version : Boolean := False;
   end record;

   type Links_T is array (Session_T) of Link_T;

   --  A session management order not yet applied (3.5.2.6.1)
   type Order_T is record
      Present   : Boolean := False;
      Establish : Boolean := False;
      RBC       : R.RBC_Id_T := R.No_RBC;
      Radio     : NID_RADIO_T := 0;
      --  3.5.3.7 a: the set-up requests of a session for 3.5.3.4 c)
      Capped    : Boolean := False;
      --  an order from trackside (a packet 42 of a balise group or a radio
      --  message), for 3.5.6.7
      Trackside : Boolean := False;
   end record;

   --  A session to establish once a session is free (3.5.3.4.2,
   --  3.5.3.5.2.1, 3.5.3.7.4.1, 3.5.4.3.1)
   type Pending_T is record
      Active : Boolean := False;
      Capped : Boolean := False;
      RBC    : R.RBC_Id_T := R.No_RBC;
      Radio  : NID_RADIO_T := 0;
      --  3.5.3.7.4.1: the session terminated to be established again;
      --  In_L2: the level has been 2 since that termination began
      Again  : Boolean := False;
      In_L2  : Boolean := False;
   end record;

   --  The order of a packet 133 to establish a session with an RIU
   --  (3.9.3.5), or to terminate it (Establish False, 3.9.3.16): placed
   --  at its location until it is reached, then held until a session can
   --  be handled; Fresh: taken in this cycle, for 4.8.3 [15]; By_RIU: the
   --  order of a packet 143 of the RIU Sender (3.9.3.6), reached at once
   type RIU_Order_T is record
      Placed    : Boolean := False;
      Reached   : Boolean := False;
      Fresh     : Boolean := False;
      Establish : Boolean := True;
      RIU     : R.RBC_Id_T := R.No_RBC;
      Radio   : NID_RADIO_T := 0;
      At_Loc  : EVC_Profiles.Location_T := (others => <>);
      Sense   : EVC_Distances.Sense_T := EVC_Distances.Plus;
      By_RIU  : Boolean := False;
      Sender  : R.RBC_Id_T := R.No_RBC;
   end record;

   --  3.16.3.5: the acknowledgements owed (T_TRAIN of the message)
   Max_Acks : constant := 8;
   type Ack_T is record
      S : Session_T := 1;
      T : T_TRAIN_T := 0;
   end record;
   type Acks_T is array (1 .. Max_Acks) of Ack_T;

   --  3.16.3.4: the supervision of the safe radio connection
   --  3.16.3.4.2 b), 3.14.1.7: the service brake of the expiry of
   --  T_NVCONTACT, kept over a reset of the supervision (NV_T) until
   --  standstill, a new message or a mode of an R cell (4.12.1.2)
   type Contact_SB_T is record
      SB       : Boolean := False;   -- the service brake commanded
      --  the on-board time of the expiry that applied it
      SB_Since : Time_Ms_T := 0;
      --  the RBC of the supervising session then (No_RBC: none), whose
      --  next message releases it, the session ended or not
      SB_RBC   : R.RBC_Id_T := R.No_RBC;
   end record;

   type NV_T is record
      Expired     : Boolean := False;   -- T_NVCONTACT passed
      Since       : Time_Ms_T := 0;     -- at
      Reconnected : Boolean := False;   -- 3.16.3.4.3 done
      --  the session whose connection 3.16.3.4.3 released, its setting up
      --  again still to report (7.5.1.64, M_ERROR 5)
      Released    : R.Session_Ref_T := R.No_Session;
   end record;

   type Held_T is array (Condition_T) of Boolean;

   Events       : Natural := 0;
   Messages     : Natural := 0;
   Rejected_N   : Natural := 0;
   --  the messages waiting in the transition buffer
   Held_Back    : Natural := 0;
   Held         : Held_T := (others => False);
   Mode_Changes : Natural := 0;
   Cycles       : Natural := 0;
   Links        : Links_T := (others => (others => <>));
   Order        : Order_T;
   --  The session waiting with an RBC (Pending) and the one with an RIU
   --  (Pending_RIU, 3.5.3.7.4.1 and 3.5.4.3.1, its RBC the RIU's
   --  identity): each
   --  its own, neither replacing the other (decision of the user on
   --  3.5.3.4.2, 3.5.3.5.2.1 and 3.5.3.7.4.1, which wait for one session
   --  at a time)
   Pending      : Pending_T;
   Pending_RIU  : Pending_T;
   type RIU_Orders_T is array (RIU_Order_Index_T) of RIU_Order_T;
   RIU_Orders   : RIU_Orders_T := (others => (others => <>));
   --  5.5.3.1.2 step 2: an End of Mission performed, the sessions with
   --  RIUs to terminate by the next Evaluate
   RIU_End      : Boolean := False;

   --  3.5.3.4 c), e), g): a mode change to report, the engine out of
   --  an announced radio hole or a start of mission completed was taken,
   --  its session decided by the next Evaluate (Mode_Session_Order)
   Mode_Session : Boolean := False;
   --  3.5.3.7 a: the session of Mode_Session is for 3.5.3.4 c) alone, its
   --  set-up requests repeated a defined number of times (A.3.1)
   Mode_Capped  : Boolean := False;
   --  4.4.6.1.13: the mode is Sleeping (the last change of Mode_Changed)
   Sleeping     : Boolean := False;
   --  5.4.1.4: a desk was open in the last cycle
   Desk_Was_Open : Boolean := False;
   --  Take_SH_Request_Failed's Failed of the last cycle
   SH_Failed_Seen : Boolean := False;
   --  3.16.3.4: the reaction of T_NVCONTACT triggered in this cycle
   Contact_Tripped : Boolean := False;
   Acks         : Acks_T := (others => (S => 1, T => 0));
   Ack_N        : Natural range 0 .. Max_Acks := 0;
   NV           : NV_T;
   Contact_SB   : Contact_SB_T;
   --  Contact_Brake.By_Message: the service brake of NV last released by
   --  a message
   NV_By_Message : Boolean := False with Ghost;

   --  3.5.7: per session (3.5.7.6.1: a transition table and a timer for
   --  each RBC), the indication status, whether requests to set up the
   --  safe radio connection are going on, the "connection status" timer
   --  (3.5.7.2, 3.5.7.3); Shown: the session whose status the driver sees
   --  (3.5.7.5, 3.5.7.6, Follow_Indicated)
   type Ind_Table_T is array (Session_T) of Indication_T;
   type Flag_Table_T is array (Session_T) of Boolean;
   type Time_Table_T is array (Session_T) of Time_Ms_T;
   Ind          : Ind_Table_T := (others => No_Connection);
   Requesting   : Flag_Table_T := (others => False);
   Timer_On     : Flag_Table_T := (others => False);
   Timer_Since  : Time_Table_T := (others => 0);
   Shown        : Session_T := Session_T'First;
   --  3.5.4.4: the engine overlaps an announced
   --  radio hole (EVC_Radio.Context_T.Radio_Hole of the last Evaluate)
   In_Hole      : Boolean := False;

   --  3.16.3.4.1.1, 3.16.3.4.1.3: until a new message is received, the
   --  supervision of the safe radio connection compares the on-board
   --  time with Ref_Ms (the switch to level 2 with no session
   --  established, the engine out of an announced radio hole) instead of
   --  the time stamp of the latest message
   Ref_On       : Boolean := False;
   Ref_Ms       : Time_Ms_T := 0;

   --  3.16.3.4.4: the service brake of T_NVCONTACT shown to the driver
   SB_Shown     : Boolean := False;
   type Status_List_T is array (1 .. Max_Status_Events) of Status_Event_T;
   Status_List  : Status_List_T := (others => (others => <>));
   Status_N     : Natural range 0 .. Max_Status_Events := 0;
   --  the last message taken was inconsistent, its
   --  M_ERROR (Error_Noted, for JRU record 13)
   Noted        : Boolean := False;
   Noted_Code   : M_ERROR_T := 0;
   --  the on-board's telephone numbers of the configuration, taken at
   --  every Evaluate for the packet 3 of the 159 (Send_159)
   Phones       : EVC_Config.Phones_T := (others => <>);

   --  Helpers

   procedure Count (N : in out Natural)
     with Post => (if N'Old < Natural'Last then N = N'Old + 1 else N = N'Old)
   is
   begin
      if N < Natural'Last then
         N := N + 1;
      end if;
   end Count;

   --  The elapsed time from Since to Now (0 when the clock went back)
   function Elapsed (Since, Now : Time_Ms_T) return Time_Ms_T is
     (if Now >= Since then Now - Since else 0);

   --  A system status message of the DMI catalogue for the cycle
   procedure Show (Entry_Number : Natural; Event : Natural)
     with Global => (In_Out => (Status_List, Status_N)),
          Pre => Entry_Number <= 255 and then Event <= 2
   is
   begin
      if Status_N < Max_Status_Events then
         Status_N := Status_N + 1;
         Status_List (Status_N) :=
           (Entry_Number => Entry_Number, Event => Event);
      end if;
   end Show;

   --  The indication of the safe radio connection (3.5.7, Tables 1, 2)

   --  3.5.7.3: a request to set up the safe radio connection of S sent at
   --  Now: the first one of a series starts its "connection status" timer
   --  @req 3.5.7.3, 3.5.7.3 a), 3.5.7.3 b)
   procedure Ind_Request (S : Session_T; Now : Time_Ms_T)
     with Global => (In_Out => (Requesting, Timer_On, Timer_Since))
   is
   begin
      if not Requesting (S) then
         Requesting (S) := True;
         Timer_On (S) := True;
         Timer_Since (S) := Now;
      end if;
   end Ind_Request;

   --  Table 2 [4]: the safe radio connection of S is set up
   procedure Ind_Set_Up (S : Session_T)
     with Global => (In_Out => (Ind, Requesting, Timer_On))
   is
   begin
      Ind (S) := Connection_Up;
      Requesting (S) := False;
      Timer_On (S) := False;
   end Ind_Set_Up;

   --  3.5.7.4: the requests to set up the safe radio connection of S are
   --  stopped, not by success, or its connection is over: the timer is
   --  stopped; Table 2 [1] (Final_SoM: the final attempt of a start of
   --  mission failed) to "Connection Lost/Set-Up failed", else [3], [5],
   --  [6] to "No Connection"
   --  @req 3.5.7.4
   procedure Ind_Stopped (S : Session_T; Final_SoM : Boolean)
     with Global => (In_Out => (Ind, Requesting, Timer_On))
   is
   begin
      Requesting (S) := False;
      Timer_On (S) := False;
      if Final_SoM then
         if Ind (S) = No_Connection then
            Ind (S) := Connection_Lost;
         end if;
      else
         Ind (S) := No_Connection;
      end if;
   end Ind_Stopped;

   --  Table 2 [5]: the on-board releases the safe radio connection of S
   procedure Ind_Released (S : Session_T)
     with Global => (In_Out => Ind)
   is
   begin
      if Ind (S) = Connection_Up then
         Ind (S) := No_Connection;
      end if;
   end Ind_Released;

   --  Table 2 [2]: the "connection status" timer of a session expires;
   --  then the session indicated (3.5.7.5, 3.5.7.6). Decisions: the
   --  supervising RBC's session is indicated once it is established
   --  (3.5.7.6 a: the Accepting RBC supervises when it gets the position
   --  reports) or the one indicated before is over (3.5.7.6 b: its safe
   --  radio connection released, the train past the border, where the
   --  Handing Over RBC terminates it); without a supervising RBC, the
   --  session indicated stays until it is over, then the first one in use.
   --  3.5.7.7: Infill is the RIU of the current infill area in level 1
   --  (none: No_RBC); its session, while in use, is indicated before any
   --  other. Decision: in level 1 an RBC session beside it (a level 2
   --  transition announced) is not indicated while the area is current:
   --  the RIU's connection is the one the train runs on
   --  @req 3.5.7.6, 3.5.7.6 a), 3.5.7.6 b), 3.5.7.7
   procedure Ind_Timer (Now : Time_Ms_T; Infill : R.RBC_Id_T)
     with Global => (Input  => (Timer_Since, R.State),
                     In_Out => (Ind, Timer_On, Shown))
   is
      Sv   : constant R.Session_Ref_T := R.Supervising;
      Area : R.Session_Ref_T := R.No_Session;
   begin
      for S in Session_T loop
         pragma Loop_Invariant (True);
         if Timer_On (S)
           and then Elapsed (Timer_Since (S), Now) >= Status_Timer_Ms
         then
            Ind (S) := Connection_Lost;
            Timer_On (S) := False;
         end if;
         if Infill /= R.No_RBC and then R.Info (S).State /= R.Idle
           and then R.Info (S).Peer = ETCS_Catalogue.RIU
           and then R.Info (S).RBC = Infill
         then
            Area := R.Session_Ref_T (S);
         end if;
      end loop;
      if Area /= R.No_Session then
         Shown := Session_T (Area);
      elsif Sv /= R.No_Session then
         if R.Session_Ref_T (Shown) /= Sv
           and then (R.Info (Session_T (Sv)).State
                       in R.Established | R.Connection_Lost | R.Terminating
                     or else R.Info (Shown).State = R.Idle)
         then
            Shown := Session_T (Sv);
         end if;
      elsif R.Info (Shown).State = R.Idle then
         for S in Session_T loop
            pragma Loop_Invariant (True);
            if R.Info (S).State /= R.Idle then
               Shown := S;
               exit;
            end if;
         end loop;
      end if;
   end Ind_Timer;

   --  The steps of a session (3.5)

   --  3.5.3.7 a: set up a session with RBC on the number Radio in the
   --  first session the on-board handles that is free; none free: it
   --  waits until one is (Pending, 3.5.3.4.2, 3.5.3.5.2.1)
   --  @req 3.5.3.5.2.1, 3.15.1.3.1 a)
   procedure Open (RBC    : R.RBC_Id_T;
                   Radio  : NID_RADIO_T;
                   Capped : Boolean)
     with Global => (In_Out => (Links, R.State), Output => Pending),
          Post => R.Sessions = R.Sessions'Old
                  and then R.Supervising = R.Supervising'Old
                  and then R.Accepting = R.Accepting'Old
   is
      N  : constant R.Session_Count_T := R.Sessions;
      Sv : constant R.Session_Ref_T := R.Supervising;
      Ac : constant R.Session_Ref_T := R.Accepting;
   begin
      for S in Session_T loop
         pragma Loop_Invariant (R.Sessions = N
                                and then R.Supervising = Sv
                                and then R.Accepting = Ac);
         if R.Usable (S) and then R.Info (S).State = R.Idle then
            R.Reset_Session (S);
            R.Set_Peer (S, RBC, Radio);
            R.Set_State (S, R.Connecting);
            --  a release requested by the end of the session before it
            --  goes first (Produce)
            Links (S) := (Capped      => Capped,
                          Request_Due => True,
                          Release_Due => Links (S).Release_Due,
                          others      => <>);
            Pending := (others => <>);
            return;
         end if;
      end loop;
      Pending := (Active => True, Capped => Capped,
                  RBC    => RBC,  Radio  => Radio, others => <>);
   end Open;

   --  The session S is over (3.5.5.2 c, 3.5.5.3.2, 3.5.3.8, 3.5.4.2.1):
   --  back to Idle; Release: the release of its safe radio connection is
   --  requested; the indication (3.5.7.4, Table 2: Final_SoM [1], else
   --  [3], [5], [6])
   procedure Close (S : Session_T; Release : Boolean;
                    Final_SoM : Boolean := False)
     with Global => (In_Out => (Links, R.State, Ind, Requesting, Timer_On)),
          Post => R.Info (S).State = R.Idle
                  and then R.Sessions = R.Sessions'Old
                  and then R.Roles_Consistent
   is
   begin
      Ind_Stopped (S, Final_SoM);
      Links (S) := (Release_Due => Release, others => <>);
      if not R.Roles_Consistent or else R.Supervising = R.Session_Ref_T (S)
      then
         R.Set_Roles (R.No_Session, R.No_Session);
      elsif R.Accepting = R.Session_Ref_T (S) then
         --  3.15.1: the Handing Over RBC still supervises
         R.Set_Roles (R.Supervising, R.No_Session);
      end if;
      R.Reset_Session (S);
   end Close;

   --  3.5.5.2 a: terminate the session S. Established: message 156, its
   --  acknowledgement awaited (3.5.5.3.1); being established: aborted
   --  and its safe radio connection released (3.5.3.8). Its connection
   --  lost (still established, 3.5.4.1): 156 likewise, considered as sent
   --  (3.5.4.5), and decision: the requests to set up the connection
   --  again stop, the session being ended (3.5.4.3 maintains a session,
   --  not its termination), so the "connection status" timer stops with
   --  them and the indication is "No Connection" (3.5.7.4, Table 2 [6])
   --  @req 3.5.3.8, 3.5.5.2, 3.5.5.2 a), 3.5.5.1 b), 3.5.7.4
   procedure Terminate_Session (S : Session_T; Now : Time_Ms_T)
     with Global => (In_Out => (Links, R.State, Ind, Requesting, Timer_On)),
          Post => R.Sessions = R.Sessions'Old
   is
   begin
      case R.Info (S).State is
         when R.Established | R.Connection_Lost =>
            if R.Info (S).State = R.Connection_Lost then
               Ind_Stopped (S, Final_SoM => False);
            end if;
            R.Set_State (S, R.Terminating);
            --  3.5.5.3: nothing else is sent after 156
            Links (S) := (Send_156 => True, Since => Now, others => <>);
         when R.Connecting | R.Initiating =>
            Close (S, Release => True);
         when R.Idle | R.Terminating =>
            null;
      end case;
   end Terminate_Session;

   --  3.5.3.8: abort the establishment of every session being
   --  established (from the first set-up request to the system version,
   --  R.Being_Established), but those with a role when Keep_Roles, those
   --  with an RIU when RBC_Only, and release its safe radio connection
   --  (Close: the indication to "No Connection", Table 2 [3])
   procedure Abort_Being_Established (Keep_Roles : Boolean;
                                      RBC_Only   : Boolean := False)
     with Global => (In_Out => (Links, R.State, Ind, Requesting, Timer_On)),
          Post => R.Sessions = R.Sessions'Old
   is
      N : constant R.Session_Count_T := R.Sessions;
   begin
      for S in Session_T loop
         pragma Loop_Invariant (R.Sessions = N);
         if R.Usable (S) and then R.Being_Established (S)
           and then not (RBC_Only
                         and then R.Info (S).Peer /= ETCS_Catalogue.RBC)
           and then not (Keep_Roles
                         and then (R.Supervising = R.Session_Ref_T (S)
                                   or else R.Accepting = R.Session_Ref_T (S)))
         then
            Close (S, Release => True);
         end if;
      end loop;
   end Abort_Being_Established;

   --  3.5.3.4, 3.5.3.4.1, 3.5.3.4.2, 3.5.3.5.2: establish a session with
   --  RBC. Nothing when one is being established or established with it
   --  (156 not sent); the sessions with other RBCs are terminated; with
   --  a session with it terminating, the new one once it is over
   --  @req 3.5.3.4.1, 3.5.3.4.1 1st bullet, 3.5.3.4.1 2nd bullet, 3.5.3.4.2
   --  @req 3.5.3.5.2, 3.5.3.8 e)
   procedure Establish (RBC    : R.RBC_Id_T;
                        Radio  : NID_RADIO_T;
                        Capped : Boolean;
                        Now    : Time_Ms_T)
     with Global => (In_Out => (Links, Pending, R.State,
                                Ind, Requesting, Timer_On)),
          Post => R.Sessions = R.Sessions'Old
   is
      N : constant R.Session_Count_T := R.Sessions;
      Waiting_For_It : Boolean := False;
   begin
      for S in Session_T loop
         pragma Loop_Invariant (R.Sessions = N);
         if R.Info (S).State /= R.Idle and then R.Info (S).RBC = RBC
           and then R.Info (S).Peer = ETCS_Catalogue.RBC
         then
            if R.Info (S).State /= R.Terminating then
               return;
            end if;
            Waiting_For_It := True;
         end if;
      end loop;
      for S in Session_T loop
         pragma Loop_Invariant (R.Sessions = N);
         if R.Info (S).State /= R.Idle and then R.Info (S).RBC /= RBC
           and then R.Info (S).Peer = ETCS_Catalogue.RBC
         then
            Terminate_Session (S, Now);
         end if;
      end loop;
      if Waiting_For_It then
         Pending := (Active => True, Capped => Capped,
                     RBC    => RBC,  Radio  => Radio, others => <>);
      else
         Open (RBC, Radio, Capped);
      end if;
   end Establish;

   procedure Take_Transition (RBC   : EVC_Radio.RBC_Id_T;
                              Radio : ETCS_Variables.NID_RADIO_T;
                              Ref   : EVC_Balise_Groups.Identity_T;
                              D     : EVC_Distances.Length_T)
   is
   begin
      Handover.Take_Order (RBC, Radio, Ref, D);
   end Take_Transition;

   --  The place of a new order of the kind Establish for RIU: for a
   --  packet 133 the one not yet executed of that kind for that RIU,
   --  else the first free, else the last; for a packet 143 (By_RIU) the
   --  first free, else the last. Decision: a packet 143 replaces no
   --  order of a packet 133 not yet reached, whose location still marks
   --  the entry of its infill area (3.9.3.10 a), 3.9.3.8 a)): at that
   --  location the session the 143 set up is found ongoing
   --  @req 3.9.3.10 a)
   function RIU_Order_Slot (RIU       : R.RBC_Id_T;
                            Establish : Boolean;
                            By_RIU    : Boolean) return RIU_Order_Index_T
     with Global => RIU_Orders
   is
      Slot : RIU_Order_Index_T := Max_RIU_Orders;
   begin
      for I in reverse RIU_Order_Index_T loop
         pragma Loop_Invariant (True);
         if not RIU_Orders (I).Placed then
            Slot := I;
         end if;
      end loop;
      for I in RIU_Order_Index_T loop
         pragma Loop_Invariant (True);
         if not By_RIU
           and then RIU_Orders (I).Placed and then not RIU_Orders (I).Reached
           and then RIU_Orders (I).Establish = Establish
           and then RIU_Orders (I).RIU = RIU
         then
            Slot := I;
         end if;
      end loop;
      return Slot;
   end RIU_Order_Slot;

   --  3.9.3.10, 3.9.3.8: the order in place K overwritten by a new order
   --  of the kind Establish for RIU (By_RIU: of a packet 143). Unless
   --  the new order replaces it (a packet 133 to establish for the same
   --  RIU, not reached), an order to establish goes with its infill
   --  area, which would otherwise count as entered and be reported to
   --  its RIU (3.9.3.10 a)); held at its location, the area is entered
   --  and goes as at the end of its session. Decision: with every place
   --  in use the last place is overwritten, as RIU_Order_Slot says
   --  @req 3.9.3.10 a)
   procedure Overwrite_RIU_Order (K         : RIU_Order_Index_T;
                                  RIU       : R.RBC_Id_T;
                                  Establish : Boolean;
                                  By_RIU    : Boolean)
     with Global => (Input => RIU_Orders, In_Out => Reports.State)
   is
      O : constant RIU_Order_T := RIU_Orders (K);
   begin
      if O.Placed and then O.Establish
        and then not (not By_RIU and then Establish and then O.RIU = RIU
                      and then not O.Reached)
      then
         Reports.Drop_Infill_Area (O.RIU, Ending => O.Reached);
      end if;
   end Overwrite_RIU_Order;

   procedure Take_RIU_Order (RIU       : EVC_Radio.RBC_Id_T;
                             Radio     : ETCS_Variables.NID_RADIO_T;
                             At_Loc    : EVC_Profiles.Location_T;
                             Sense     : EVC_Distances.Sense_T;
                             Establish : Boolean := True)
   is
      K : constant RIU_Order_Index_T :=
        RIU_Order_Slot (RIU, Establish, By_RIU => False);
   begin
      Overwrite_RIU_Order (K, RIU, Establish, By_RIU => False);
      RIU_Orders (K) :=
        (Placed    => True,
         Reached   => False,
         Fresh     => Establish,
         Establish => Establish,
         RIU       => RIU,
         Radio     => Radio,
         At_Loc    => At_Loc,
         Sense     => Sense,
         By_RIU    => False,
         Sender    => R.No_RBC);
   end Take_RIU_Order;

   function RIU_Order_Placed return Boolean is
     (for some I in RIU_Order_Index_T =>
        RIU_Orders (I).Placed and then not RIU_Orders (I).Reached)
     with Refined_Global => RIU_Orders;

   function RIU_Order_Placed (I : RIU_Order_Index_T) return Boolean is
     (RIU_Orders (I).Placed and then not RIU_Orders (I).Reached)
     with Refined_Global => RIU_Orders;

   --  The place of the first order to establish that is placed (none:
   --  the last place)
   function First_Establish return RIU_Order_Index_T
     with Global => RIU_Orders
   is
   begin
      for I in RIU_Order_Index_T loop
         pragma Loop_Invariant (True);
         if RIU_Orders (I).Establish and then RIU_Orders (I).Placed
           and then not RIU_Orders (I).Reached
         then
            return I;
         end if;
      end loop;
      return Max_RIU_Orders;
   end First_Establish;

   function RIU_Order_At return EVC_Profiles.Location_T is
     (if RIU_Order_Placed (First_Establish)
        and then RIU_Orders (First_Establish).Establish
      then RIU_Orders (First_Establish).At_Loc else (others => <>))
     with Refined_Global => RIU_Orders;

   function RIU_Order_Sense return EVC_Distances.Sense_T is
     (RIU_Orders (First_Establish).Sense)
     with Refined_Global => RIU_Orders;

   function RIU_Order_At (I : RIU_Order_Index_T)
     return EVC_Profiles.Location_T is
     (RIU_Orders (I).At_Loc)
     with Refined_Global => RIU_Orders;

   function RIU_Order_Sense (I : RIU_Order_Index_T)
     return EVC_Distances.Sense_T is
     (RIU_Orders (I).Sense)
     with Refined_Global => RIU_Orders;

   procedure RIU_Order_Reached (I : RIU_Order_Index_T) is
   begin
      if RIU_Orders (I).Placed then
         RIU_Orders (I).Reached := True;
      end if;
   end RIU_Order_Reached;

   procedure Delete_RIU_Order (I : RIU_Order_Index_T) is
   begin
      if RIU_Orders (I).Placed and then RIU_Orders (I).Establish then
         Reports.Drop_Infill_Area (RIU_Orders (I).RIU, Ending => False);
      end if;
      RIU_Orders (I) := (others => <>);
   end Delete_RIU_Order;

   procedure Take_Infill_Area (RIU  : EVC_Radio.RBC_Id_T;
                               NMBG : EVC_Balise_Groups.Identity_T)
   is
   begin
      Reports.Take_Infill_Area (RIU, NMBG);
   end Take_Infill_Area;

   procedure Take_Radio_Data (Found : out Boolean;
                              RBC   : out EVC_Radio.RBC_Id_T;
                              Radio : out ETCS_Variables.NID_RADIO_T)
   is
   begin
      Mission.Take_Radio_Data (Network.RBC_Contact_Offered,
                               Network.Short_Number_Offered, Found, RBC,
                               Radio);
   end Take_Radio_Data;

   procedure Take_Order (Establish : Boolean;
                         RBC       : EVC_Radio.RBC_Id_T;
                         Radio     : ETCS_Variables.NID_RADIO_T;
                         Trackside : Boolean := False)
   is
   begin
      Order := (Present => True, Establish => Establish,
                RBC     => RBC,  Radio     => Radio, Capped => False,
                Trackside => Trackside);
   end Take_Order;

   function Service_Brake return Boolean is (Contact_SB.SB)
     with Refined_Global => Contact_SB;
   function Contact_Brake return Contact_Brake_T is
     ((Applied => Contact_SB.SB, By_Message => NV_By_Message))
     with Refined_Global => (Contact_SB, NV_By_Message);
   function Contact_Brake_RBC return EVC_Radio.RBC_Id_T is
     (Contact_SB.SB_RBC)
     with Refined_Global => Contact_SB;

   procedure Revoke_Contact_Brake (To : Mode_T)
     with Refined_Global => (In_Out => Contact_SB, Proof_In => NV_By_Message)
   is
   begin
      if To in M_NP | M_SB | M_SH | M_SR | M_UN | M_TR | M_SN then
         Contact_SB.SB := False;
      end if;
   end Revoke_Contact_Brake;
   function Error_Noted return Boolean is (Noted)
     with Refined_Global => Noted;
   function Contact_Error return Boolean is (Contact_Tripped);

   function Error_Noted_Code return M_ERROR_T is (Noted_Code)
     with Refined_Global => Noted_Code;

   function Has_Released return Boolean is (Held_Back > 0)
     with Refined_Global => Held_Back;
   function Holds (C : Condition_T) return Boolean is (Held (C))
     with Refined_Global => Held;
   function Indication return Indication_T is (Ind (Shown))
     with Refined_Global => (Ind, Shown);
   function Status_Event_Count return Natural is (Status_N)
     with Refined_Global => Status_N;
   function Status_Event (I : Positive) return Status_Event_T is
     (Status_List (I))
     with Refined_Global => (Input => Status_List, Proof_In => Status_N);
   function Events_Taken return Natural is (Events)
     with Refined_Global => Events;
   function Messages_Taken return Natural is (Messages)
     with Refined_Global => Messages;
   function Messages_Rejected return Natural is (Rejected_N)
     with Refined_Global => Rejected_N;
   function Mode_Changes_Taken return Natural is (Mode_Changes)
     with Refined_Global => Mode_Changes;
   function Cycles_Produced return Natural is (Cycles)
     with Refined_Global => Cycles;

   --  3.16.3.3.3, 3.16.3.2.3: T is later than Last, the on-board timer
   --  (EVC_Radio.T_Train_At, modulo 2**32 - 1) wrapping around (a
   --  difference of less than half the range)
   function Newer (T, Last : T_TRAIN_T) return Boolean is
     (T /= T_TRAIN_Unknown and then Last /= T_TRAIN_Unknown
      and then ((Unsigned_64 (T) + (2**32 - 1) - Unsigned_64 (Last))
                  mod (2**32 - 1)) in 1 .. 2**31 - 1);

   function New_Message_From_RBC (S : EVC_Radio.Session_T) return Boolean
   is (R.Usable (S)
       and then R.Info (S).Peer = ETCS_Catalogue.RBC
       and then not (R.Info (S).Received
                     and then not Newer
                       (T_TRAIN_T (EVC_Received.Last_Value (T_TRAIN)
                                   and 16#FFFF_FFFF#),
                        R.Info (S).Last_Received)));

   --  3.5.3.7 d), 3.17.3.7: the RBC's version is compatible when its X
   --  is in the envelope of the on-board (3.17.2.1, 6.4.2: 1 .. 3)
   function Compatible (V : M_VERSION_T) return Boolean
     renames EVC_System_Version.Compatible;

   procedure Clear is
   begin
      Events := 0;
      Messages := 0;
      Rejected_N := 0;
      Held_Back := 0;
      Held := (others => False);
      Mode_Changes := 0;
      Cycles := 0;
      Links := (others => (others => <>));
      Order := (others => <>);
      Mode_Session := False;
      Mode_Capped := False;
      Sleeping := False;
      Desk_Was_Open := False;
      SH_Failed_Seen := False;
      Contact_Tripped := False;
      Ref_On := False;
      Ref_Ms := 0;
      Pending := (others => <>);
      Pending_RIU := (others => <>);
      RIU_Orders := (others => (others => <>));
      RIU_End := False;
      Acks := (others => (S => 1, T => 0));
      Ack_N := 0;
      NV := (others => <>);
      Contact_SB := (others => <>);
      NV_By_Message := False;
      Ind := (others => No_Connection);
      Requesting := (others => False);
      Timer_On := (others => False);
      Timer_Since := (others => 0);
      Shown := Session_T'First;
      In_Hole := False;
      SB_Shown := False;
      Status_List := (others => (others => <>));
      Status_N := 0;
      Noted := False;
      Noted_Code := 0;
      Phones := (others => <>);
      Mission.Clear;
      Manoeuvre.Clear;
      Network.Clear;
      Reports.Clear;
      Integrity.Clear;
      Handover.Clear;
   end Clear;

   --  3.5.3.7 a, 3.5.4.2: the set-up of the safe radio connection of S
   --  failed (or the connection went down before the system version): a
   --  new request at once; in a start of mission, after the last of
   --  Max_Attempts the establishment is given up (3.5.3.7 a), as for the
   --  session of a mode change to report (3.5.3.4 c); the indication is
   --  Table 2 [1] while the start of mission opens it, else [3]
   --  @req 3.5.3.7 a)
   procedure Set_Up_Failed (S : Session_T)
     with Global => (In_Out => (Links, R.State, Ind, Requesting, Timer_On),
                     Input  => Mission.State),
          Post => R.Sessions = R.Sessions'Old
   is
   begin
      if Links (S).Capped and then Links (S).Attempts >= Max_Attempts then
         Close (S, Release => False, Final_SoM => Mission.Opening);
      else
         if R.Info (S).State = R.Initiating then
            R.Set_State (S, R.Connecting);
         end if;
         Links (S).Request_Due := True;
         Links (S).Send_155 := False;
      end if;
   end Set_Up_Failed;

   --  3.5.3.7, 3.5.4, 3.5.5: the events of the safe radio connection.
   --  A connection released that was not ordered is lost (3.5.4.1: the
   --  release the on-board requests closes the session first). The
   --  registration events are those of 3.5.6 (EVC_Sessions.Network).
   --  Decision: the connection lost while terminating ends the session
   --  (no acknowledgement can come, nothing to release).
   procedure Take_Event (S        : EVC_Radio.Session_T;
                         Event    : EVC_Ports.RTM_Event_T;
                         Now_Ms   : EVC_Radio.Time_Ms_T;
                         Reported : EVC_Radio.RBC_Id_T := EVC_Radio.No_RBC)
   is
      St : constant R.Session_State_T := R.Info (S).State;
   begin
      Count (Events);
      if Event in EVC_Ports.FRMCS_Registered | EVC_Ports.FRMCS_Not_Registered
      then
         --  3.5.6.1.3: of the FRMCS on-board, whatever the session byte
         Network.Take_FRMCS
           (Registered => Event in EVC_Ports.FRMCS_Registered,
            Now        => Now_Ms);
         return;
      end if;
      if not R.Usable (S) then
         return;
      end if;
      case Event is
         when EVC_Ports.Connection_Set_Up =>
            if St = R.Connecting then
               --  3.5.3.7 b: message 155, the system version awaited
               R.Set_State (S, R.Initiating);
               R.Set_Reported (S, Reported);
               Links (S).Send_155 := True;
               Links (S).Since := Now_Ms;
               Ind_Set_Up (S);
            elsif St = R.Connection_Lost then
               --  3.5.4.3: set up again within the session
               R.Set_State (S, R.Established);
               Links (S).Request_Due := False;
               Ind_Set_Up (S);
               --  7.5.1.64: M_ERROR 5 "to be sent when communication links
               --  re-established" after the release of 3.16.3.4.3 (decision:
               --  not when a new message ended the reaction before it, no
               --  connection was released)
               if NV.Released = R.Session_Ref_T (S) then
                  Reports.Request_Error
                    (S, M_ERROR_Radio_Safe_Radio_Connection);
                  NV.Released := R.No_Session;
               end if;
            end if;
         when EVC_Ports.Connection_Lost | EVC_Ports.Connection_Released =>
            case St is
               when R.Established =>
                  --  3.5.4.1, 3.5.4.2: kept for Keep_Ms, set up again
                  R.Set_State (S, R.Connection_Lost);
                  Links (S).Since := Now_Ms;
                  Links (S).Request_Due := True;
                  --  Table 2 [7]: lost in a radio hole, "No Connection"
                  --  (no attempt before its end, 3.5.4.4)
                  if In_Hole then
                     Ind_Stopped (S, Final_SoM => False);
                  end if;
               when R.Initiating =>
                  Set_Up_Failed (S);
               when R.Terminating =>
                  Close (S, Release => False);
               when R.Idle | R.Connecting | R.Connection_Lost =>
                  null;
            end case;
         when EVC_Ports.Set_Up_Failed =>
            if St = R.Connecting then
               Set_Up_Failed (S);
            elsif St = R.Connection_Lost then
               Links (S).Request_Due := True;   -- 3.5.4.3
            end if;
         when EVC_Ports.Registered =>
            Network.Take_Event (S, Registered => True);
         when EVC_Ports.Registration_Failed =>
            --  3.5.6, 5.4.3.2 A29 / A42: the driver informed
            Network.Take_Event (S, Registered => False);
            Show (EVC_DMI_Port.SS_GSMR_Registration_Failed, 0);
         when EVC_Ports.FRMCS_Registered | EVC_Ports.FRMCS_Not_Registered =>
            null;   -- taken above
         when EVC_Ports.Message_Failed =>
            --  a message: EVC_Core.Inputs.Read_Radio_Messages
            null;
      end case;
   end Take_Event;

   --  3.5.3.7 d, 3.5.4.7: the system version V of the RBC (message 32)
   --  received on S. The session is established; the on-board supports
   --  a compatible version: 159 (with packet 2) and its acknowledgement
   --  awaited; none: 154, the driver informed and the session terminated.
   --  Decision: the session established becomes the one of the
   --  supervising RBC (the handover of 3.15.1 aside). 8.5.2, 8.5.3: up
   --  to here the on-board sends only version-invariant messages (155,
   --  156) and reads 32 and 39, which are too; after it 154 or 159.
   --  The one layout of each is its layout in every version
   --  @req 3.5.3.7 d), 3.5.3.7 d) 1st bullet, 3.5.3.7 d) 2nd bullet, 3.5.4.7
   --  @req 3.17.3.7, 8.5.2 Table, 4.4.6.1.13
   procedure Take_Version (S : Session_T; V : M_VERSION_T; Now : Time_Ms_T)
     with Global => (Input  => Sleeping,
                     In_Out => (Links, R.State, Ind, Requesting,
                                Timer_On, Status_List, Status_N)),
          Pre  => R.Usable (S),
          Post => R.Sessions = R.Sessions'Old
   is
      St : constant R.Session_State_T := R.Info (S).State;
   begin
      if St not in R.Initiating | R.Established | R.Connection_Lost then
         return;
      end if;
      R.Set_Version (S, V);
      if St = R.Initiating then
         R.Set_State (S, R.Established);
      end if;
      if Compatible (V) then
         Links (S).Send_159 := True;
         --  3.5.3.7.4; 6.5.2.2.2: not from an RBC of 1.x or 2.0 .. 2.2
         Links (S).Ack_Awaited := EVC_System_Version.Session_Acknowledged (V);
         Links (S).Since := Now;
         Links (S).Repeats := 0;
         if R.Info (S).Peer /= ETCS_Catalogue.RBC then
            --  3.9.3.9: a session with an RIU changes no level and takes
            --  no role of 3.15.1 (an RBC's); its version is judged for
            --  the operated one (3.17.2.3) by the next Evaluate
            Links (S).RIU_Version := True;
         elsif R.Supervising = R.No_Session
           and then R.Accepting = R.No_Session
         then
            R.Set_Roles (R.Session_Ref_T (S), R.No_Session);
         elsif R.Supervising = R.No_Session and then R.Roles_Consistent
           and then R.Accepting /= R.Session_Ref_T (S)
         then
            --  3.15.1.1.6: the RBC of the contact, the Handing Over one,
            --  when the order came before its session was established
            R.Set_Roles (R.Session_Ref_T (S), R.Accepting);
         end if;
      else
         --  3.5.3.7 d) second bullet: the driver informed (DMI
         --  "Trackside not compatible", entry 15), not in Sleeping
         --  (4.4.6.1.13)
         Terminate_Session (S, Now);
         Links (S).Send_154 := True;
         if not Sleeping then
            Show (EVC_DMI_Port.SS_Trackside_Not_Compatible,
                  Natural (EVC_DMI_Port.SS_Event_Start));
         end if;
      end if;
   end Take_Version;

   --  3.16.3.3.3: a message whose time stamp is not later than the one
   --  of the message received before it on S is inconsistent: ignored.
   --  3.5.5.6: after 156 only the acknowledgement 39 is taken. 3.16.3.5:
   --  an acknowledgement owed (M_ACK). The session messages (32, 38, 39)
   --  are taken here; the others pass to the authority half.
   --  Decision: a message on a session not established passes (whether
   --  the information is accepted is 4.8's, in the authority half); one
   --  on a session the on-board does not handle is ignored.
   --  3.5.3.4 a), 3.5.5.1 a): packet 42 of a General message (24) of the
   --  RBC, an order to establish or terminate a session (a
   --  message 24 goes to none of the stores; 4.8.4 accepts session
   --  management in the modes in which a session exists). The packet 42
   --  of messages 3 and 33 goes the way of their stored information.
   --  3.6.3.1.3: only an order valid for the train orientation relative
   --  to the LRBG of the message is taken (EVC_Position.Radio_Valid_For).
   --  @req 3.5.5.1 a), 3.6.3.1.3
   procedure Take_Radio_Order
     with Global => (In_Out => Order,
                     Input  => (EVC_Received.Store, EVC_Position.State))
   is
      pragma Warnings
        (GNATprove, Off, """Rd"" is set by ""Decode"" but not used after*",
         Reason => "the reader of one packet is not used after it");
      Rd : ETCS_Bits.Reader (ETCS_Bits.Max_Bytes);
      P  : ETCS_Track_Packets.P42.Packet_T;
      OK : Boolean;
   begin
      for I in 1 .. EVC_Received.Last_Packet_Count loop
         pragma Loop_Invariant (True);
         if EVC_Received.Last_Packet_Kind (I) = ETCS_Catalogue.Track_P42
         then
            EVC_Received.Open_Message_Packet (I, Rd);
            ETCS_Track_Packets.P42.Decode (Rd, P, OK);
            if OK and then ETCS_Track_Packets.P42.Valid (P)
              and then EVC_Position.Radio_Valid_For (Last_LRBG, P.Q_DIR)
            then
               --  as Take_Order: the last order of a cycle wins
               Order := (Present   => True,
                         Establish => P.Q_RBC = 1,
                         RBC       => (NID_C   => P.NID_C,
                                       NID_RBC => P.NID_RBC),
                         Radio     => P.NID_RADIO,
                         Capped    => False,
                         Trackside => True);
            end if;
         end if;
      end loop;
   end Take_Radio_Order;

   --  3.9.3.6, 3.9.3.16: the packets 143 of a General message (24) of
   --  the RIU Sender, an order to establish (Q_RIU 1) or to terminate
   --  (Q_RIU 0) a session with the RIU it names; 3.9.3.8.1: without a
   --  location, so kept as reached, judged by 4.8 and executed by the
   --  next Evaluate (Apply_RIU_Orders). 3.6.3.1.3: only an order valid
   --  for the train orientation relative to the LRBG of the message.
   --  Decision: it takes a free place, else the last; it replaces no
   --  order of a packet 133 not yet reached (RIU_Order_Slot)
   procedure Take_RIU_Session_Order (Sender : R.RBC_Id_T)
     with Global => (In_Out => (RIU_Orders, Reports.State),
                     Input  => (EVC_Received.Store, EVC_Position.State))
   is
      pragma Warnings
        (GNATprove, Off, """Rd"" is set by ""Decode"" but not used after*",
         Reason => "the reader of one packet is not used after it");
      Rd : ETCS_Bits.Reader (ETCS_Bits.Max_Bytes);
      P  : ETCS_Track_Packets.P143.Packet_T;
      OK : Boolean;
   begin
      for I in 1 .. EVC_Received.Last_Packet_Count loop
         pragma Loop_Invariant (True);
         if EVC_Received.Last_Packet_Kind (I) = ETCS_Catalogue.Track_P143
         then
            EVC_Received.Open_Message_Packet (I, Rd);
            ETCS_Track_Packets.P143.Decode (Rd, P, OK);
            if OK and then ETCS_Track_Packets.P143.Valid (P)
              and then EVC_Position.Radio_Valid_For (Last_LRBG, P.Q_DIR)
            then
               declare
                  RIU : constant R.RBC_Id_T :=
                    (NID_C   => P.NID_C,
                     NID_RBC => ETCS_Variables.NID_RBC_T (P.NID_RIU));
                  K   : constant RIU_Order_Index_T :=
                    RIU_Order_Slot (RIU, P.Q_RIU = 1, By_RIU => True);
               begin
                  Overwrite_RIU_Order (K, RIU, P.Q_RIU = 1, By_RIU => True);
                  RIU_Orders (K) :=
                    (Placed    => True,
                     Reached   => True,
                     Fresh     => True,
                     Establish => P.Q_RIU = 1,
                     RIU       => RIU,
                     Radio     => P.NID_RADIO,
                     At_Loc    => (others => <>),
                     Sense     => EVC_Distances.Plus,
                     By_RIU    => True,
                     Sender    => Sender);
               end;
            end if;
         end if;
      end loop;
   end Take_RIU_Session_Order;

   --  3.15.1.3: packet 131 of a message of the supervising
   --  RBC, the border referred to the LRBG of the message (8.4.2.1);
   --  4.8.2.1 c) exception 2: not from the Accepting RBC (the caller);
   --  3.6.3.1.3: valid for the train orientation relative to that LRBG;
   --  4.8.3 [3], [17]: rejected while the Train Data or a message 133 are
   --  not acknowledged by the RBC of S, the session of the message
   --  (EVC_Radio_Authority.Transition_Order_Rejected)
   --  @req 3.6.3.1.3
   procedure Take_Radio_Transition (S : EVC_Radio.Session_T)
     with Global => (In_Out => Handover.State,
                     Input  => (EVC_Received.Store, EVC_Position.State,
                                EVC_Radio_Authority.State,
                                EVC_Radio.State))
   is
      pragma Warnings
        (GNATprove, Off, """Rd"" is set by ""Decode"" but not used after*",
         Reason => "the reader of one packet is not used after it");
      Rd : ETCS_Bits.Reader (ETCS_Bits.Max_Bytes);
      P  : ETCS_Track_Packets.P131.Packet_T;
      OK : Boolean;
   begin
      for I in 1 .. EVC_Received.Last_Packet_Count loop
         pragma Loop_Invariant (True);
         if EVC_Received.Last_Packet_Kind (I) = ETCS_Catalogue.Track_P131
         then
            EVC_Received.Open_Message_Packet (I, Rd);
            ETCS_Track_Packets.P131.Decode (Rd, P, OK);
            if OK and then ETCS_Track_Packets.P131.Valid (P)
              and then P.Q_SCALE <= 2
              and then EVC_Position.Radio_Valid_For (Last_LRBG, P.Q_DIR)
              and then not EVC_Radio_Authority.Transition_Order_Rejected (S)
            then
               Handover.Take_Order
                 (RBC   => (NID_C => P.NID_C, NID_RBC => P.NID_RBC),
                  Radio => P.NID_RADIO,
                  Ref   => Last_LRBG,
                  D     => EVC_Distances.Scaled (Natural (P.D_RBCTR),
                                                 Natural (P.Q_SCALE)));
            end if;
         end if;
      end loop;
   end Take_Radio_Transition;

   --  3.16.3.1.1 a): a message the Euroradio check failed (the RTM
   --  port's event 9); c) and 3.16.1.1: a message the codec refuses
   --  on a usable session, M_ERROR 3 (7.5.1.64); on a session not usable
   --  (not set up, terminated) there is no RBC to inform
   procedure Take_Inconsistent (S : EVC_Radio.Session_T) is
   begin
      Noted := False;
      if R.Usable (S) then
         Reports.Request_Error (S, M_ERROR_Radio_Message_Consistency_Error);
         Noted := True;
         Noted_Code := M_ERROR_Radio_Message_Consistency_Error;
      end if;
   end Take_Inconsistent;

   procedure Take_Refused (S : EVC_Radio.Session_T;
                           T : ETCS_Variables.T_TRAIN_T) is
   begin
      Take_Inconsistent (S);
      for J in 1 .. Ack_N loop
         pragma Loop_Invariant (Ack_N = Ack_N'Loop_Entry);
         if EVC_Ports."=" (Acks (J).S, S) and then Acks (J).T = T then
            Acks (J .. Ack_N - 1) := Acks (J + 1 .. Ack_N);
            Ack_N := Ack_N - 1;
            exit;
         end if;
      end loop;
   end Take_Refused;

   --  4.8.3.1.1, 4.8.4.2: a session message (8, 39, 40, 41, 43) the
   --  tables reject in the level and the mode (Network.Accepts: the mode
   --  of the last Mode_Changed)
   function Rejected_By_Tables (Kind : Message_Kind_T) return Boolean is
     (EVC_Radio_Acceptance.Info_Of (Kind)
        in EVC_Radio_Acceptance.Session_Info_T
      and then not Network.Accepts
                     (Kind, EVC_Position.Active_Cab /= EVC_Position.No_Cab,
                      EVC_Levels.Valid, EVC_Levels.Level));

   --  3.18.3.4.1, 5.4.3.2 A35, A23, A38: the answers 8, 40, 41, 43 to
   --  EVC_Sessions.Mission; one it does not take passes on
   procedure Take_Mission_Answer (S       : EVC_Radio.Session_T;
                                  Kind    : Message_Kind_T;
                                  Verdict : in out Verdict_T)
   is
      Taken : Boolean;
   begin
      Mission.Take_Answer (S, Kind, Taken);
      if not Taken then
         Verdict := Pass;
      end if;
   end Take_Mission_Answer;

   --  4.8.2.1 c), 3.15.1.3.5: a message of session S that is not a
   --  session message (Info: the session on its reception): the
   --  orders and answers taken here, Verdict Pass when it passes to
   --  the authority half, Buffered when it is held for the transition
   --  buffer
   procedure Take_Other_Message (S       : EVC_Radio.Session_T;
                                 Kind    : Message_Kind_T;
                                 Info    : R.Session_Info_T;
                                 Verdict : in out Verdict_T)
   is
   begin
      if Handover.Old = R.Session_Ref_T (S)
        and then R.Supervising /= R.Session_Ref_T (S)
      then
         --  3.15.1.3.5: from the Handing Over RBC after the switch
         --  only the order to terminate the session
         if Kind = Track_M24 then
            Take_Radio_Order;
         end if;
         return;
      elsif Handover.Held (S) then
         --  4.8.2.1 c), 3.15.1.3.6, 4.8.5.2: the Accepting RBC's
         --  to the transition buffer; exception 1: the session
         --  management at once
         if Kind = Track_M24 then
            Take_Radio_Order;
         end if;
         Verdict := Buffered;
         return;
      end if;
      --  4.8.4 [14], 5.21.2.2 S050: message 4 or 5 not answering the
      --  last request for Supervised Manoeuvre sent is not taken; A220;
      --  one that 4.8 rejects ([1], [2], the level) neither answers
      --  the request nor ends its wait
      if Kind in Track_M4 | Track_M5
        and then Network.Accepts
                   (Kind, EVC_Position.Active_Cab /= EVC_Position.No_Cab,
                    EVC_Levels.Valid, EVC_Levels.Level)
      then
         declare
            Matched, Refused : Boolean;
         begin
            Manoeuvre.Take_Answer (S, Kind, Matched, Refused);
            if not Matched then
               return;
            elsif Refused then
               Show (EVC_DMI_Port.SS_SM_Refused,
                     Natural (EVC_DMI_Port.SS_Event_Start));
            end if;
         end;
      end if;
      --  3.18.3.10.1: message 7 acknowledges message 133
      if Kind = Track_M7 then
         Manoeuvre.Take_Consist_Ack (S);
      end if;
      --  3.6.5.1.5: the position report parameters
      Reports.Take_Message;
      if Kind = Track_M24 and then Info.Peer = ETCS_Catalogue.RIU then
         Take_RIU_Session_Order (Info.RBC);
      elsif Kind = Track_M24 then
         Take_Radio_Order;
      end if;
      --  packet 45 filtered by 4.8 (and message
      --  6 noted for 4.8.4 [1])
      Network.Take_Radio_Order
        (Kind, EVC_Position.Active_Cab /= EVC_Position.No_Cab,
         EVC_Levels.Valid, EVC_Levels.Level);
      if R.Supervising = R.Session_Ref_T (S) then
         Take_Radio_Transition (S);
      end if;
      Verdict := Pass;
   end Take_Other_Message;

   --  3.14.1.7: a new message received in the session From from the RBC
   --  whose contact applied the service brake of T_NVCONTACT releases
   --  it, a 39 ending the session too (the coordinator's reading)
   procedure Contact_Message (From : R.Session_Info_T)
     with Global => (In_Out => (Contact_SB, NV_By_Message)),
          Post   => Contact_SB.SB_RBC = Contact_SB.SB_RBC'Old
                    and then (if Contact_SB.SB'Old and then not Contact_SB.SB
                              then From.Peer = ETCS_Catalogue.RBC
                                   and then From.RBC = Contact_SB.SB_RBC)
                    and then (if From.Peer = ETCS_Catalogue.RBC
                                and then From.RBC = Contact_SB.SB_RBC
                              then not Contact_SB.SB)
                    and then Contact_By_Message (Contact_Brake'Old)
   is
   begin
      if Contact_SB.SB and then From.Peer = ETCS_Catalogue.RBC
        and then From.RBC = Contact_SB.SB_RBC
      then
         Contact_SB.SB := False;
         NV_By_Message := True;
      end if;
   end Contact_Message;

   procedure Take_Message (S       : EVC_Radio.Session_T;
                           Now_Ms  : EVC_Radio.Time_Ms_T;
                           Verdict : out Verdict_T)
   is
      Kind : constant Message_Kind_T := EVC_Received.Last_Kind;
      T    : constant T_TRAIN_T :=
        T_TRAIN_T (EVC_Received.Last_Value (T_TRAIN) and 16#FFFF_FFFF#);
      Info : constant R.Session_Info_T := R.Info (S);
      --  the T_NVCONTACT brake and the message on entry, for the Post
      Brake_In : constant Boolean := Contact_SB.SB with Ghost;
      RBC_In   : constant R.RBC_Id_T := Contact_SB.SB_RBC with Ghost;
      New_In   : constant Boolean := New_Message_From_RBC (S) with Ghost;
   begin
      pragma Assert
        (New_In = (R.Usable (S) and then Info.Peer = ETCS_Catalogue.RBC
                   and then not (Info.Received
                                 and then not Newer (T, Info.Last_Received))));
      Count (Messages);
      Verdict := Ignore;
      Noted := False;
      if not R.Usable (S) then
         return;
      elsif Info.Received and then not Newer (T, Info.Last_Received) then
         --  3.16.3.3.3 rejected; 3.16.3.1.1 b), 3.16.3.1.1.2: reported to
         --  the RBC as a sequence error (7.5.1.64: M_ERROR 4)
         Reports.Request_Error (S, M_ERROR_Radio_Sequence_Error_Ref);
         Noted := True;
         Noted_Code := M_ERROR_Radio_Sequence_Error_Ref;
         return;
      end if;
      R.Note_Received (S, T, Now_Ms);
      Ref_On := False;
      pragma Assert (if New_In then Info.Peer = ETCS_Catalogue.RBC);
      pragma Assert (Contact_SB.SB = Brake_In
                     and then Contact_SB.SB_RBC = RBC_In);
      Contact_Message (Info);
      pragma Assert
        (if Brake_In and then New_In and then Info.RBC = RBC_In
         then not Contact_SB.SB);
      pragma Assert
        (if Brake_In and then not Contact_SB.SB
         then New_In and then Info.RBC = RBC_In);
      if Info.State = R.Terminating then
         if Kind = Track_M39 then
            Close (S, Release => True);       -- 3.5.5.2 c
         end if;
         return;
      end if;
      if EVC_Received.Last_Value (M_ACK) = 1 and then Ack_N < Max_Acks
      then
         Ack_N := Ack_N + 1;
         Acks (Ack_N) := (S => S, T => T);
      end if;
      --  4.8.3.1.1, 4.8.4.2: the rows of the session messages. Decision:
      --  one the tables reject is still a message received, so its time
      --  stamp is noted above (3.16.3.3.3 orders the next ones by it,
      --  3.16.3.4.1 supervises the radio by "the latest received
      --  message") and its acknowledgement is owed (3.16.3.5.1 exempts
      --  the inconsistent messages alone)
      if Rejected_By_Tables (Kind) then
         Count (Rejected_N);
         return;
      end if;
      pragma Assert
        (if Brake_In and then New_In and then Info.RBC = RBC_In
         then not Contact_SB.SB);
      case Kind is
         when Track_M32 =>
            Take_Version
              (S, M_VERSION_T (EVC_Received.Last_Value (M_VERSION)
                               and 127),
               Now_Ms);
         when Track_M38 =>
            Links (S).Ack_Awaited := False;   -- 3.5.3.7.4
         when Track_M39 =>
            null;                             -- no termination going on
         when Track_M8 | Track_M40 | Track_M41 | Track_M43 =>
            Take_Mission_Answer (S, Kind, Verdict);
         when others =>
            Take_Other_Message (S, Kind, Info, Verdict);
      end case;
   end Take_Message;

   procedure Take_Released (S    : out EVC_Radio.Session_T;
                            Data : out EVC_Bytes.Byte_Array;
                            Last : out Natural)
   is
   begin
      --  the stub holds nothing: an empty message (NID_MESSAGE 0,
      --  L_MESSAGE 3), which the codec rejects
      S := 1;
      Data := (others => 0);
      Data (Data'First + 2) := 192;
      Last := Data'First + 2;
      if Held_Back > 0 then
         Held_Back := Held_Back - 1;
      end if;
   end Take_Released;

   --  The waits of the session S at the on-board time Now
   --  @req 3.5.3.4 f), 3.5.3.7.3, 3.5.3.7.4, 3.5.3.7.4.1, 3.5.4.2.1
   --  @req 3.5.4.3 2nd bullet, 3.5.5.3.1, 3.5.5.3.2
   procedure Supervise_Session (S : Session_T; Now : Time_Ms_T)
     with Global => (In_Out => (Links, Pending, Pending_RIU, R.State,
                                Ind, Requesting, Timer_On),
                     Input  => EVC_Levels.State),
          Post => R.Sessions = R.Sessions'Old
   is
      L     : Link_T renames Links (S);
      Info  : constant R.Session_Info_T := R.Info (S);
      Over  : constant Boolean := Elapsed (L.Since, Now) >= Wait_Ms;
   begin
      case Info.State is
         when R.Initiating =>
            --  3.5.3.7.3: no system version: released, set up again
            if Over then
               R.Set_State (S, R.Connecting);
               L.Release_Due := True;
               L.Request_Due := True;
            end if;
         when R.Established =>
            --  3.5.3.7.4: 159 once again; 3.5.3.7.4.1: then terminated
            --  and established again
            if L.Ack_Awaited and then Over then
               if L.Repeats = 0 then
                  L.Send_159 := True;
                  L.Repeats := 1;
                  L.Since := Now;
               else
                  Terminate_Session (S, Now);
                  if Info.Peer = ETCS_Catalogue.RBC then
                     Pending := (Active => True, Capped => False,
                                 RBC    => Info.RBC, Radio => Info.Radio,
                                 Again  => True,
                                 In_L2  => EVC_Levels.Valid
                                           and then EVC_Levels.Level = L2);
                  else
                     Pending_RIU := (Active => True, Capped => False,
                                     RBC    => Info.RBC,
                                     Radio  => Info.Radio,
                                     Again  => True, In_L2 => False);
                  end if;
               end if;
            end if;
         when R.Connection_Lost =>
            --  3.5.4.2.1: not set up again in time: terminated (the
            --  attempts stopped); 3.5.4.3.1, 3.5.3.4 f): a new one with
            --  the same peer, an RIU's in the RIU's slot
            if Elapsed (L.Since, Now) >= Keep_Ms then
               Close (S, Release => True);
               if Info.Peer = ETCS_Catalogue.RBC then
                  Pending := (Active => True, Capped => False,
                              RBC    => Info.RBC, Radio => Info.Radio,
                              others => <>);
               else
                  Pending_RIU := (Active => True, Capped => False,
                                  RBC    => Info.RBC, Radio => Info.Radio,
                                  others => <>);
               end if;
            end if;
         when R.Terminating =>
            --  3.5.5.3.1: 156 repeated; 3.5.5.3.2: then terminated
            if Over then
               if L.Repeats < Max_Repeats then
                  L.Send_156 := True;
                  L.Repeats := L.Repeats + 1;
                  L.Since := Now;
               else
                  Close (S, Release => True);
               end if;
            end if;
         when R.Idle | R.Connecting =>
            null;
      end case;
   end Supervise_Session;

   --  3.5.2.6.1, 3.5.5.1 a): the session management order of the cycle
   --  3.5.3.4 c), 3.5.3.4.1, 3.5.3.4.2: the mode
   --  change to report of the last cycle, in level 2 with a valid stored
   --  contact, opens the session through the order path, as d) does
   --  (EVC_Level_Sessions.Driver_To_L2). Decisions: no session is
   --  ordered while one is established or being established with any
   --  RBC (3.5.3.4.1 for the contact's RBC; another RBC's session, a
   --  handover's, is left to its procedure); a trackside order of the
   --  cycle wins; with no valid contact nothing is opened (the report
   --  stays due in Reports until a session carries it)
   procedure Mode_Session_Order
     with Global => (In_Out => (Mode_Session, Mode_Capped, Order),
                     Input  => (R.State, EVC_Levels.State))
   is
      C : constant R.RBC_Contact_T := R.Contact;
   begin
      if Mode_Session
        and then EVC_Levels.Level = L2
        and then C.Known and then C.Valid
        and then not Order.Present
        and then not (for some S in Session_T =>
                        R.Established (S) or else R.Being_Established (S))
      then
         Order := (Present => True, Establish => True,
                   RBC     => C.RBC, Radio   => C.Radio,
                   Capped  => Mode_Capped, Trackside => False);
      end if;
      Mode_Session := False;
      Mode_Capped := False;
   end Mode_Session_Order;

   --  @req 3.5.3.8 c), 3.5.3.13, 3.5.3.13.1, 3.5.3.15, 3.5.5.1 a)
   --  @req 4.8.4.2 Table-footnote [3], 4.8.4.2 Table-footnote [12]
   --  @req 4.4.6.1.10 a), 4.4.8.1.5.2
   --  @req 4.4.20.1.12
   --  @req 3.5.6.7
   procedure Apply_Order (Now : Time_Ms_T; Mode : Mode_T)
     with Global => (In_Out => (Order, Links, Pending, R.State,
                                Ind, Requesting, Timer_On),
                     Input  => (Handover.State, Network.State)),
          Post => R.Sessions = R.Sessions'Old
   is
      N : constant R.Session_Count_T := R.Sessions;
   begin
      if not Order.Present then
         return;
      end if;
      if Order.Establish and then Network.Order_Unregistered then
         --  4.8.3 [15]: an order to establish received together with a
         --  Radio Network transition order to a network the on-board is
         --  not registered to: rejected, neither session nor contact
         null;
      elsif Order.Establish and then Mode = M_SM then
         --  4.8.4.2 [12]: in SM only the order to terminate a session is
         --  accepted; an order to establish is rejected, neither session
         --  nor contact
         null;
      elsif Order.Establish and then Order.RBC.NID_RBC = Last_Known_RBC
      then
         --  3.5.3.13: the stored contact, the number of the order
         --  ignored; none stored: the order ignored (3.5.3.13.1); a
         --  trackside order while the conditions of 3.5.6.7 hold: no
         --  request, now or later
         if R.Contact.Known
           and then (Network.Ready or else not Order.Trackside)
         then
            Establish (R.Contact.RBC, R.Contact.Radio,
                       Capped => Order.Capped, Now => Now);
         end if;
      elsif Order.Establish and then Mode in M_SH | M_PS then
         --  4.8.4 [3]: in SH and PS the RBC
         --  contact of an order to establish is stored, no session (a
         --  later mode change to report opens it, 3.5.3.4 c)
         R.Set_Contact ((Known => True, Valid => True,
                         RBC   => Order.RBC, Radio => Order.Radio));
      elsif Order.Establish and then Handover.Ordered (Order.RBC) then
         --  4.8.3 [14], 3.5.3.5.2.1: the session with the
         --  Accepting RBC is the handover's, the others are kept
         null;
      elsif Order.Establish and then Order.Trackside
        and then not Network.Ready
      then
         --  3.5.6.7: an order from trackside received while the stored
         --  Radio Network type needs a radio system not registered "shall
         --  not lead to any request": no session opened, so none is held
         --  until a later registration or network change; the RBC contact
         --  of the order is stored (4.10.1.4.2 b))
         R.Set_Contact ((Known => True, Valid => True,
                         RBC   => Order.RBC, Radio => Order.Radio));
      elsif Order.Establish then
         --  4.10.1.4.2 b): the RBC contact of the order is stored; 3.5.3.15:
         --  NID_RADIO "use the short number" goes to the RTM as it is
         R.Set_Contact ((Known => True, Valid => True,
                         RBC   => Order.RBC, Radio => Order.Radio));
         Establish (Order.RBC, Order.Radio, Capped => Order.Capped,
                    Now => Now);
      else
         --  the session with the RBC of the order when there
         --  is one (3.15.1.3.5: the Handing Over RBC's), else all those
         --  with an RBC (an RIU's is ended by its own orders, 3.9.3.16,
         --  and its waiting session, Pending_RIU, kept)
         declare
            Named : constant Boolean := R.In_Session_With (Order.RBC);
         begin
            if not Named then
               Pending := (others => <>);
            elsif Pending.Again and then Pending.RBC = Order.RBC then
               --  decision: 3.5.3.8 c) for the session of 3.5.3.7.4.1
               --  with the RBC of the order, as b) and d): cancelled
               Pending := (others => <>);
            end if;
            for S in Session_T loop
               pragma Loop_Invariant (R.Sessions = N);
               if R.Info (S).Peer = ETCS_Catalogue.RBC
                 and then (not Named or else R.Info (S).RBC = Order.RBC)
               then
                  Terminate_Session (S, Now);
               end if;
            end loop;
         end;
      end if;
      Order := (others => <>);
   end Apply_Order;

   --  3.9.3.6: the order O of a packet 143 to establish a session with an
   --  RIU: a) with one session with an RIU ongoing, it is kept; b) with
   --  two, the one related to the current infill area is kept
   --  (Reports.Current_Area_RIU) and the other terminated. Decisions: an
   --  order naming an RIU already in session terminates nothing; with no
   --  current area or none of the two its, the session of the RIU that
   --  sent the order is kept. 3.9.3.6.1 is for an on-board that handles a
   --  single session: this one handles two (EVC_Ports.RTM_Max_Sessions)
   --  @req 3.9.3.6, 3.9.3.6 a), 3.9.3.6 b), 3.9.3.6.1
   procedure Make_Room_For_RIU (O : RIU_Order_T; Now : Time_Ms_T)
     with Global => (In_Out => (Links, R.State, Ind, Requesting, Timer_On),
                     Input  => Reports.State),
          Post => R.Sessions = R.Sessions'Old
   is
      function Ongoing (S : Session_T) return Boolean is
        (R.Info (S).State not in R.Idle | R.Terminating
         and then R.Info (S).Peer = ETCS_Catalogue.RIU)
        with Global => R.State;
      N    : constant R.Session_Count_T := R.Sessions;
      Keep : R.RBC_Id_T := Reports.Current_Area_RIU;
   begin
      if (for some S in Session_T =>
            Ongoing (S) and then R.Info (S).RBC = O.RIU)
        or else not (for all S in Session_T => Ongoing (S))
      then
         return;
      elsif not (for some S in Session_T =>
                   R.Info (S).RBC = Keep)
      then
         Keep := O.Sender;
      end if;
      for S in Session_T loop
         pragma Loop_Invariant (R.Sessions = N);
         if R.Info (S).RBC /= Keep then
            Terminate_Session (S, Now);
            return;
         end if;
      end loop;
   end Make_Room_For_RIU;

   --  3.9.3.5 a), b): the order in place I, for RIU, executed: an order
   --  to establish a session with another RIU held at its location (no
   --  session free) is given up with its area (entered). Decision: by
   --  3.9.3.5 a) of the later order a session with that RIU would be
   --  terminated as soon as it exists, so it is never set up; two
   --  locations passed in one cycle: the order in the lower place is
   --  executed first and gives up the other
   --  @req 3.9.3.5 b)
   procedure Give_Up_Held_RIU_Orders (I : RIU_Order_Index_T; RIU : R.RBC_Id_T)
     with Global => (In_Out => (RIU_Orders, Reports.State))
   is
   begin
      for J in RIU_Order_Index_T loop
         pragma Loop_Invariant (True);
         if J /= I and then RIU_Orders (J).Placed
           and then RIU_Orders (J).Reached and then RIU_Orders (J).Establish
           and then RIU_Orders (J).RIU /= RIU
         then
            Reports.Drop_Infill_Area (RIU_Orders (J).RIU, Ending => True);
            RIU_Orders (J) := (others => <>);
         end if;
      end loop;
   end Give_Up_Held_RIU_Orders;

   --  3.9.3.5: the order of a packet 133 once its location is reached:
   --  a) the sessions with RIUs it does not name terminated; b) the
   --  session with its RIU established as soon as a new session can be
   --  handled: a free session, the order held until one is (with a
   --  session with this RIU terminating, until it is over, 3.5.3.4.2;
   --  with one being established or established, nothing, 3.5.3.4.1).
   --  4.8.3 [15]: received with a Radio Network transition order to a
   --  network not registered to: rejected. 3.9.3.3 b): without the GSM-R
   --  radio system installed, ignored (dropped at its first Evaluate).
   --  3.5.6.8: no request without a GSM-R Mobile Terminal registered,
   --  whatever the Radio Network type stored (an RIU is reached by GSM-R
   --  only, 3.9.3.4); decision: judged when the location is reached, the
   --  order then dropped (no request later), as an RBC's trackside order
   --  under 3.5.6.7 in Apply_Order. Executed, the order is deleted, so a
   --  reverse movement or a relocation in rear of its location does not
   --  execute it again
   --  @req 3.9.3.5 a), 3.9.3.5 b), 3.5.6.8, 3.9.3.3, 3.9.3.3 b)
   --  @req A.3.5.1 5th bullet
   procedure Apply_RIU_Order (I : RIU_Order_Index_T; Now : Time_Ms_T)
     with Global => (In_Out => (RIU_Orders, Links, R.State, Ind, Requesting,
                                Timer_On, Reports.State),
                     Input  => Network.State),
          Post => R.Sessions = R.Sessions'Old
   is
      N : constant R.Session_Count_T := R.Sessions;
      O : constant RIU_Order_T := RIU_Orders (I);
   begin
      RIU_Orders (I).Fresh := False;
      if O.Placed and then not Network.GSMR_Installed then
         Reports.Drop_Infill_Area (O.RIU, Ending => False);
         RIU_Orders (I) := (others => <>);
      elsif O.Fresh and then Network.Order_Unregistered then
         Reports.Drop_Infill_Area (O.RIU, Ending => False);
         RIU_Orders (I) := (others => <>);
      elsif not (O.Placed and then O.Reached) then
         null;
      elsif not Network.GSMR_Registered then
         Reports.Drop_Infill_Area (O.RIU, Ending => False);
         RIU_Orders (I) := (others => <>);
      else
         Give_Up_Held_RIU_Orders (I, O.RIU);
         if O.By_RIU then
            Make_Room_For_RIU (O, Now);
         else
            for S in Session_T loop
               pragma Loop_Invariant (R.Sessions = N);
               if R.Info (S).State not in R.Idle | R.Terminating
                 and then R.Info (S).Peer = ETCS_Catalogue.RIU
                 and then R.Info (S).RBC /= O.RIU
               then
                  Terminate_Session (S, Now);
               end if;
            end loop;
         end if;
         if (for some S in Session_T =>
               R.Info (S).State not in R.Idle | R.Terminating
               and then R.Info (S).Peer = ETCS_Catalogue.RIU
               and then R.Info (S).RBC = O.RIU)
         then
            RIU_Orders (I) := (others => <>);
         elsif not R.In_Session_With (O.RIU, ETCS_Catalogue.RIU) then
            for S in Session_T loop
               pragma Loop_Invariant (R.Sessions = N);
               if R.Usable (S) and then R.Info (S).State = R.Idle then
                  R.Reset_Session (S);
                  R.Set_Peer (S, O.RIU, O.Radio, ETCS_Catalogue.RIU);
                  R.Set_State (S, R.Connecting);
                  Links (S) := (Request_Due => True,
                                Release_Due => Links (S).Release_Due,
                                others      => <>);
                  RIU_Orders (I) := (others => <>);
                  return;
               end if;
            end loop;
         end if;
      end if;
   end Apply_RIU_Order;

   --  3.9.3.16, 3.5.4.3 third bullet: the order of a packet 133 with
   --  Q_RIU 0 once its location is reached: the session with the RIU it
   --  names terminated (being established: aborted, its set-up attempts
   --  stopped), and an order to establish one with that RIU held given up.
   --  Its safe radio connection lost: the attempts to set it up again
   --  end at this location (3.5.4.3 third bullet), the attempt in
   --  progress released; decision: the session is considered terminated
   --  at once, as no acknowledgement of a 156 can come without the
   --  connection (3.5.5.2 c)), so no 156 is repeated (3.5.5.3.1)
   --  @req 3.9.3.16, 3.5.4.3 3rd bullet, 3.5.3.8 c)
   procedure Apply_RIU_Termination (I : RIU_Order_Index_T; Now : Time_Ms_T)
     with Global => (In_Out => (RIU_Orders, Links, R.State, Ind, Requesting,
                                Timer_On, Reports.State, Pending_RIU)),
          Post => R.Sessions = R.Sessions'Old
   is
      N : constant R.Session_Count_T := R.Sessions;
      O : constant RIU_Order_T := RIU_Orders (I);
   begin
      if O.Placed and then O.Reached then
         Reports.Drop_Infill_Area (O.RIU, Ending => True);
         --  decision: 3.5.3.8 c) for the session of 3.5.3.7.4.1 with the
         --  RIU of the order, as for an RBC's (Apply_Order): cancelled
         if Pending_RIU.Active and then Pending_RIU.RBC = O.RIU then
            Pending_RIU := (others => <>);
         end if;
         for S in Session_T loop
            pragma Loop_Invariant (R.Sessions = N);
            if R.Info (S).Peer = ETCS_Catalogue.RIU
              and then R.Info (S).RBC = O.RIU
            then
               if R.Info (S).State = R.Connection_Lost then
                  Close (S, Release => True);
               else
                  Terminate_Session (S, Now);
               end if;
            end if;
         end loop;
         for J in RIU_Order_Index_T loop
            pragma Loop_Invariant (True);
            if RIU_Orders (J).Establish and then RIU_Orders (J).Reached
              and then RIU_Orders (J).RIU = O.RIU
            then
               RIU_Orders (J) := (others => <>);
            end if;
         end loop;
         RIU_Orders (I) := (others => <>);
      end if;
   end Apply_RIU_Termination;

   --  The orders of packets 133 and 143 kept, each by its kind; 4.8.3,
   --  4.8.4.2, the row "Session Management with neighbouring RIU": an
   --  order of a packet 143 judged in the level and the Mode of its
   --  first Evaluate (EVC_Acceptance), deleted when rejected
   procedure Apply_RIU_Orders (Now : Time_Ms_T; Mode : Mode_T)
     with Global => (In_Out => (RIU_Orders, Links, R.State, Ind, Requesting,
                                Timer_On, Reports.State, Pending_RIU),
                     Input  => (Network.State, EVC_Levels.State)),
          Post => R.Sessions = R.Sessions'Old
   is
      N : constant R.Session_Count_T := R.Sessions;
      C : constant EVC_Acceptance.Context_T :=
        (Mode        => Mode,
         Level_Valid => EVC_Levels.Valid,
         Level       => EVC_Levels.Level,
         others      => <>);
   begin
      for I in RIU_Order_Index_T loop
         pragma Loop_Invariant (R.Sessions = N);
         if RIU_Orders (I).By_RIU and then RIU_Orders (I).Fresh
           and then not EVC_Acceptance.Accepted
                          (EVC_Acceptance.RIU_Session_Order, C)
         then
            RIU_Orders (I) := (others => <>);
         elsif RIU_Orders (I).Establish then
            Apply_RIU_Order (I, Now);
         else
            Apply_RIU_Termination (I, Now);
         end if;
      end loop;
   end Apply_RIU_Orders;

   --  3.9.3.16, 3.5.3.8 h): level 1 left, every session with an RIU
   --  terminated or its establishment aborted, and decision: the orders
   --  of packets 133 kept deleted (an order is accepted in level 1 only,
   --  4.8.3); 5.5.3.1.2 step 2: likewise after an End of Mission
   --  @req 3.9.3.16, 3.5.3.8 h), 5.5.3.1.2
   procedure End_RIU_Sessions (Now : Time_Ms_T)
     with Global => (In_Out => (RIU_Orders, RIU_End, Links, Pending_RIU,
                                R.State, Ind, Requesting, Timer_On,
                                Reports.State),
                     Input  => EVC_Levels.State),
          Post => R.Sessions = R.Sessions'Old
   is
      N : constant R.Session_Count_T := R.Sessions;
   begin
      if RIU_End
        or else (EVC_Levels.Valid and then EVC_Levels.Level /= L1)
      then
         --  decision: 3.5.3.8 h) for the session with an RIU of
         --  3.5.3.7.4.1, as b) and d): not set up again
         Pending_RIU := (others => <>);
         Reports.Drop_Infill_Area (R.No_RBC, Ending => True, Every => True);
         for S in Session_T loop
            pragma Loop_Invariant (R.Sessions = N);
            if R.Info (S).Peer = ETCS_Catalogue.RIU then
               Terminate_Session (S, Now);
            end if;
         end loop;
         RIU_Orders := (others => (others => <>));
         RIU_End := False;
      end if;
   end End_RIU_Sessions;

   --  3.16.3.4.1: the age of the time stamp T at the on-board time Now
   --  (the on-board clock of EVC_Radio.Time_Of_Stamp)
   function Age_Ms (T : T_TRAIN_T; Now : Time_Ms_T) return Time_Ms_T is
     (Now - EVC_Radio.Time_Of_Stamp (T, Now));

   --  3.16.3.4: the supervision of the safe radio connection with the
   --  supervising RBC: the time stamp of the latest message older than
   --  T_NVCONTACT, the reaction M_NVCONTACT ([41] train trip, the
   --  service brake, none); 3.16.3.4.3: Extra_Ms later the connection
   --  released and set up again, the session kept. A new message ends
   --  it (the service brake released, 3.14.1.7). The service brake
   --  applied ends only at standstill or by a new message from the RBC
   --  (3.14.1.7): kept when the supervision stops or resets.
   --  4.5.2 Figure 1 (Contact_Active): supervised in level 2 in SM, FS,
   --  AD, LS and OS only, inactive elsewhere (4.5.2.1) with its release
   --  and set-up of 3.16.3.4.3; active again, the latest time stamp (or
   --  the reference of 3.16.3.4.1.1, .1.3) is compared at once. While
   --  the connection is lost the session is maintained (3.5.4) and the
   --  supervision goes on. 3.16.3.4.1.2: the latest message of the
   --  supervising session, the Handing Over RBC's until the switch
   --  (3.15.1.3.5), the Accepting RBC's after it. 3.16.3.4.1.3: stopped
   --  while the engine overlaps an announced radio hole; 3.16.3.4.1.1,
   --  .1.3: Ref_Ms in place of the time stamp until a new message, after
   --  the switch to level 2 with no session established also
   --  @req 3.14.1.7, 3.16.3.4.1, 3.16.3.4.3, 3.16.3.4.5 a)
   --  @req 3.16.3.4.1.1, 3.16.3.4.1.2, 3.16.3.4.1.3
   --  3.16.3.4.1.2: the comparison of the supervision, the latest
   --  received message of the supervising session (the Handing Over
   --  RBC's until the switch of 3.15.1.3.5, the Accepting RBC's after
   --  it) taken later than T; the "new message has been received from
   --  the RBC" of 3.14.1.7 is carried by Take_Message's Post
   function New_RBC_Message (T : Time_Ms_T) return Boolean is
     (R.Supervising /= R.No_Session
      and then R.Info (Session_T (R.Supervising)).Received
      and then R.Info (Session_T (R.Supervising)).Received_Ms > T)
     with Ghost, Global => R.State;

   --  The on-board time at which T_NVCONTACT passed and its reaction
   --  applied the service brake still commanded
   function Contact_Brake_Since return Time_Ms_T is (Contact_SB.SB_Since)
     with Ghost, Global => Contact_SB;

   --  4.5.2 Figure 1, the row Check safe radio connection (only level 2)
   --  of 3.16.3.4: active in level 2 in the modes SM, FS, AD, LS and OS
   --  @req 4.5.2.2 Table
   function Contact_Active (In_L2 : Boolean; Mode : Mode_T) return Boolean
   is (In_L2 and then Mode in M_SM | M_FS | M_AD | M_LS | M_OS);

   procedure Supervise_Contact (Now        : Time_Ms_T;
                                Standstill : Boolean;
                                In_L2      : Boolean;
                                Mode       : Mode_T)
     with Global => (In_Out => (NV, Contact_SB, NV_By_Message, Held, Links,
                                R.State),
                     Output => Contact_Tripped,
                     Input  => (EVC_National_Values.State, In_Hole,
                                Ref_On, Ref_Ms)),
          Post => R.Sessions = R.Sessions'Old
                  --  4.5.2.1, 4.5.2 Figure 1 (the row Check safe radio
                  --  connection (only level 2): SM, FS, AD, LS, OS): no
                  --  reaction of 3.16.3.4.2 newly applied elsewhere (no
                  --  [41], the service brake not newly set), no error to
                  --  report (3.16.3.4.4), no connection released
                  --  (3.16.3.4.3)
                  and then (if not In_L2
                              or else Mode not in M_SM | M_FS | M_AD
                                                | M_LS | M_OS
                            then not Contact_Tripped
                                 and then not Held (C_41)
                                 and then (if Contact_SB.SB
                                           then Contact_SB.SB'Old)
                                 and then Links = Links'Old)
                  --  3.14.1.7, 3.16.3.4.5 a): nothing but standstill or a
                  --  message of the supervising session later than the
                  --  brake's application releases the service brake in
                  --  this procedure (the new message from the RBC is
                  --  Take_Message's)
                  and then (if Service_Brake'Old and then not Service_Brake
                            then Standstill
                                 or else New_RBC_Message
                                           (Contact_Brake_Since)'Old)
                  --  3.14.1.7: released at standstill, also one applied
                  --  in this call
                  and then (if Standstill then not Service_Brake)
                  --  across the cycle (Evaluate): released only so, the
                  --  release by a message noted only away from standstill
                  and then Contact_Supervised (Contact_Brake'Old, Standstill)
                  and then (if Contact_Brake.By_Message
                              and then not Contact_Brake.By_Message'Old
                            then not Standstill)
   is
      Sv   : constant R.Session_Ref_T := R.Supervising;
      NVal : constant EVC_National_Values.Set_T :=
        EVC_National_Values.Current;
      Up   : constant Boolean :=
        Sv /= R.No_Session and then R.Established (Session_T (Sv));
      Gone : constant Boolean :=
        (if Ref_On then not (Up or else In_L2)
         else not Up or else not R.Info (Session_T (Sv)).Received);
      Young : constant Boolean :=
        (if Gone then False
         elsif Ref_On
         then Elapsed (Ref_Ms, Now) <= Unsigned_64 (NVal.T_NVCONTACT)
         else Age_Ms (R.Info (Session_T (Sv)).Last_Received, Now)
                <= Unsigned_64 (NVal.T_NVCONTACT));
      --  a message received since the expiry
      Fresh : constant Boolean :=
        not Gone and then not Ref_On
        and then R.Info (Session_T (Sv)).Received_Ms > NV.Since;
   begin
      Contact_Tripped := False;
      Held (C_41) := False;
      --  3.16.3.4.5: a reaction once triggered ends with a new message
      --  or at standstill, not when other national values lengthen
      --  T_NVCONTACT (decision: such values keep it)
      if In_Hole or else Gone or else not Contact_Active (In_L2, Mode)
        or else (Young and then (not NV.Expired or else Fresh))
      then
         --  the supervision stopped, inactive or reset; the release stays
         --  to report
         --  while the session lasts; 3.14.1.7: the service brake applied
         --  is kept
         NV := (Released => (if Up then NV.Released else R.No_Session),
                others   => <>);
      elsif not NV.Expired then
         --  a brake still applied keeps the time and RBC of its expiry
         if not Contact_SB.SB then
            Contact_SB.SB_Since := Now;
            Contact_SB.SB_RBC := R.No_RBC;
            if Up then
               Contact_SB.SB_RBC := R.Info (Session_T (Sv)).RBC;
            end if;
            if NVal.M_NVCONTACT = 1 then
               NV_By_Message := False;
            end if;
         end if;
         Contact_SB.SB := Contact_SB.SB or else NVal.M_NVCONTACT = 1;
         NV := (Expired => True, Since => Now,
                Reconnected => False, Released => NV.Released);
         Contact_Tripped := True;
      end if;
      --  3.14.1.7, 3.16.3.4.5 a): the service brake released at
      --  standstill or by a new message from the RBC, of the supervising
      --  session (not applied again until a new expiry)
      if Standstill
        or else (Up and then R.Info (Session_T (Sv)).Received
                 and then R.Info (Session_T (Sv)).Received_Ms
                            > Contact_SB.SB_Since)
      then
         if Contact_SB.SB and then not Standstill then
            NV_By_Message := True;
         end if;
         Contact_SB.SB := False;
      end if;
      if not NV.Expired then
         return;
      end if;
      Held (C_41) := NVal.M_NVCONTACT = 0;
      if not NV.Reconnected and then Elapsed (NV.Since, Now) >= Extra_Ms
        and then Up
        and then R.Info (Session_T (Sv)).State = R.Established
      then
         R.Set_State (Session_T (Sv), R.Connection_Lost);
         Links (Session_T (Sv)).Since := Now;
         Links (Session_T (Sv)).Release_Due := True;
         Links (Session_T (Sv)).Request_Due := True;
         NV.Reconnected := True;
         NV.Released := Sv;
      end if;
   end Supervise_Contact;

   --  The requests of the level 2 start and end of mission and of the
   --  Train Data (EVC_Sessions.Mission): A31 (the three attempts of
   --  A.3.1), A40 and 5.5.4.1.1 (the termination), A40 "Train is
   --  rejected" (DMI entry 20); X1_EoM: the end of mission of X = 1
   procedure Apply_Mission (Ctx : EVC_Radio.Context_T; X1_EoM : Boolean)
     with Global => (In_Out => (Mission.State, Links, Pending, Pending_RIU,
                                R.State, Ind, Requesting, Timer_On,
                                Status_List, Status_N),
                     Input  => (EVC_Mission.State, EVC_Levels.State,
                                EVC_Position.State, EVC_Train_Data.State,
                                EVC_Driver_Requests.State, Network.State))
   is
      Req : Mission.Request_T;
   begin
      Mission.Evaluate (Ctx, Pending.Active, Pending.RBC, X1_EoM,
                        Network.RBC_Contact_Offered,
                        Network.Short_Number_Offered, Req);
      if Req.Stop and then R.Usable (Req.Session)
        and then R.Info (Req.Session).State /= R.Idle
      then
         Terminate_Session (Req.Session, Ctx.Now_Ms);
      end if;
      --  decision: 3.5.3.8 a) for the session of 3.5.3.7.4.1, as b) and
      --  d): cancelled, with an RBC or an RIU; and (the user's, 2026-12-10)
      --  for the session of 3.5.3.4.2 kept pending until the one with
      --  this RBC is terminated, as at the End of Mission (Mode_Changed)
      if Req.Desk_Closed then
         Pending := (others => <>);
         Pending_RIU := (others => <>);
      end if;
      if Req.Rejected then
         Show (EVC_DMI_Port.SS_Train_Rejected,
               Natural (EVC_DMI_Port.SS_Event_Start));
      end if;
      if Req.Open then
         Establish (Req.RBC, Req.Radio, True, Ctx.Now_Ms);
      end if;
   end Apply_Mission;

   --  3.15.1.3: the requests of the handover (decision 1
   --  of EVC_Sessions.Handover: Open only into a free session); 3.5.3.8
   --  f): the min safe rear end past the RBC/RBC border aborts a session
   --  being established. Decision: not the one with the supervising or
   --  the accepting role (the RBC the train runs under after the border)
   --  @req 3.5.3.8 f)
   procedure Apply_Handover (Now : Time_Ms_T; Mode : Mode_T)
     with Global => (In_Out => (Handover.State, Reports.State, Links,
                                Pending, R.State, Ind, Requesting,
                                Timer_On, EVC_Position.State),
                     Input  => EVC_Odometry.State),
          Post => R.Sessions = R.Sessions'Old
                  and then EVC_Position.LRBG = EVC_Position.LRBG'Old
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
   is
      Req : Handover.Request_T;
   begin
      Handover.Evaluate (Now, Mode, Req);
      if Req.Stop and then R.Usable (Req.Stop_S) then
         Terminate_Session (Req.Stop_S, Now);
      end if;
      if Req.Open then
         declare
            Kept : constant Pending_T := Pending;
         begin
            Open (Req.RBC, Req.Radio, Capped => False);
            --  3.5.3.8 e): the order to contact an Accepting RBC aborts
            --  no establishment: the session of 3.5.3.7.4.1 pending with
            --  another RBC is kept when the Accepting RBC's is opened
            if Kept.Again and then Kept.RBC /= Req.RBC
              and then not Pending.Active
            then
               Pending := Kept;
            end if;
         end;
      end if;
      if Req.Establish then
         Establish (Req.RBC, Req.Radio, Capped => False, Now => Now);
      end if;
      if Req.Report then
         Reports.Request;
      end if;
      if Req.Rear_Passed then
         Abort_Being_Established (Keep_Roles => True);
         --  decision: the session of 3.5.3.7.4.1 (established again
         --  without a condition) taken as part of the establishment
         --  3.5.3.8 f) aborts: still pending with an RBC that has no role
         --  (neither the supervising session's nor the order's Accepting
         --  RBC), it is cancelled
         if Pending.Again
           and then not Handover.Ordered (Pending.RBC)
           and then not (R.Supervising /= R.No_Session
                         and then R.Info (Session_T (R.Supervising)).RBC
                                    = Pending.RBC)
         then
            Pending := (others => <>);
         end if;
      end if;
   end Apply_Handover;

   --  3.17.2.3, 3.17.3.7 (EVC_System_Version.Take_RIU): the version an
   --  RIU gave at its contact since the last cycle, for the operated X
   procedure Take_RIU_Versions
     with Global => (Input  => R.State,
                     In_Out => (Links, EVC_System_Version.State))
   is
   begin
      for S in Session_T loop
         if Links (S).RIU_Version then
            Links (S).RIU_Version := False;
            if R.Info (S).Version_Known then
               EVC_System_Version.Take_RIU (R.Info (S).Version);
            end if;
         end if;
      end loop;
   end Take_RIU_Versions;

   --  3.17.2.8 (EVC_System_Version): the RBC's X operated in level 2
   --  while the session with the supervising RBC is established and its
   --  version known; else the version last operated stays. 3.17.2.8 e):
   --  without that session in level 2, the precedence of the RBC whose
   --  version is operated is kept until the engine's max safe front end
   --  has passed the RBC/RBC border (the train's front end passed it,
   --  the consist in front of the engine in Supervised Manoeuvre)
   --  @req 3.17.2.8 c), 3.17.2.8 e)
   procedure Follow_Version
     with Global => (Input  => (R.State, EVC_Levels.State,
                                EVC_Position.State),
                     In_Out => EVC_System_Version.State)
   is
      S : constant R.Session_Ref_T := R.Supervising;
   begin
      if EVC_Levels.Level = L2
        and then EVC_Position.Engine_Short_Of_Border
        and then (S = R.No_Session
                  or else R.Info (Session_T (S)).State /= R.Established
                  or else not R.Info (Session_T (S)).Version_Known)
      then
         null;
      elsif S = R.No_Session then
         EVC_System_Version.Follow (False, False, 0);
      else
         EVC_System_Version.Follow
           (Level_2 => EVC_Levels.Level = L2,
            Session => R.Info (Session_T (S)).State = R.Established
                         and then R.Info (Session_T (S)).Version_Known,
            V       => R.Info (Session_T (S)).Version);
      end if;
   end Follow_Version;

   --  the radio networks of the cycle (3.5.6,
   --  EVC_Sessions.Network). 3.18.4.3.6.1: the driver's new Radio
   --  Network type or GSM-R network terminates the sessions and aborts
   --  the attempts to establish one; 5.4.3.2 A29: the list of networks
   --  is empty, the driver informed
   --  @req 3.18.4.3.6.1, 3.5.3.8 i)
   procedure Apply_Network (Now : Time_Ms_T)
     with Global => (In_Out => (Network.State, R.State, Links, Pending,
                                Pending_RIU, Status_List, Status_N, Ind,
                                Requesting, Timer_On),
                     Input  => (EVC_Config.State, EVC_Driver_Requests.State,
                                Mission.State))
   is
      Stop, Failed, FRMCS_Failed : Boolean;
      --  5.4.3.2 S4 is reached from D7 only: with a known RBC contact
      --  the session is opened at once and the registration awaited
      --  while opening (Opening), without one the start of mission
      --  waits at S4 itself (Awaiting_Registration); the time of A.3.1
      --  ends both. A31 begun by the driver's RBC data at S3 is not S4:
      --  it ends through D31 (A32 after the attempts of 3.5.3.7 a))
      In_S4 : constant Boolean :=
        (Mission.Opening and then not Mission.Driver_Opening)
        or else Mission.Awaiting_Registration;
   begin
      Network.Evaluate (Now, In_S4, Stop, Failed, FRMCS_Failed);
      if FRMCS_Failed then
         --  5.4.3.2 A42: the FRMCS network registration failed
         Show (EVC_DMI_Port.SS_FRMCS_Registration_Failed, 0);
      end if;
      if Failed then
         Show (EVC_DMI_Port.SS_GSMR_Registration_Failed, 0);
      end if;
      if Stop then
         Pending := (others => <>);
         Pending_RIU := (others => <>);
         for S in Session_T loop
            pragma Loop_Invariant (True);
            if R.Info (S).State /= R.Idle then
               Terminate_Session (S, Now);
            end if;
         end loop;
      end if;
   end Apply_Network;

   function Network_Ready return Boolean is (Network.Ready);
   function Radio_Bits return Natural is (Network.Radio_Bits);
   function Registration_Awaited return Boolean is
     (Network.Selection_Awaited);
   function Networks_List_Due return Boolean is (Network.List_Due);
   function Registration_Timed_Out return Boolean is
     (Network.Registration_Timed_Out);
   function Networks_Count return Natural is (Network.Offered_Count);
   function Networks_Entry (I : Positive) return ETCS_Variables.NID_MN_T
   is (Network.Offered (I));

   procedure Take_Network_Order (Q_Type : Natural;
                                 NID_MN : ETCS_Variables.NID_MN_T) is
   begin
      Network.Take_Order (Q_Type, NID_MN);
   end Take_Network_Order;

   --  3.5.4.4: the engine reaching an announced
   --  radio hole stops the attempts in progress, Table 2 [3] / [6] (the
   --  requests stopped for another reason than the set-up: "No
   --  Connection", the timer of 3.5.7.4 stopped); 3.5.3.8 g): a session
   --  being established is aborted and its safe radio connection
   --  released (Close), established again by 3.5.3.4 e) once the engine
   --  has left the hole. A connection lost by an established session
   --  goes on as 3.5.4.4 says (set up again once out of the hole)
   --  @req 3.5.4.4, 3.5.3.8 g)
   procedure Stop_Attempts
     with Global => (In_Out => (Links, Pending, R.State, Ind, Requesting,
                                Timer_On),
                     Output => Pending_RIU),
          Post => R.Sessions = R.Sessions'Old
   is
      N : constant R.Session_Count_T := R.Sessions;
   begin
      for S in Session_T loop
         pragma Loop_Invariant (R.Sessions = N);
         if R.Usable (S) and then R.Being_Established (S) then
            Close (S, Release => True);
         elsif Requesting (S) then
            Ind_Stopped (S, Final_SoM => False);
         end if;
      end loop;
      --  decision: the session of 3.5.3.7.4.1 (established again without
      --  a condition) taken as part of the establishment 3.5.3.8 g)
      --  aborts: the re-establishment still pending is cancelled, with
      --  an RBC or an RIU
      if Pending.Again then
         Pending := (others => <>);
      end if;
      Pending_RIU := (others => <>);
   end Stop_Attempts;

   --  5.4.1.4: "upon desk opening, there is an already established
   --  communication session for which no termination is ongoing": the
   --  on-board first terminates it (message 156), whatever the mode
   --  @req 5.4.1.4
   procedure Apply_Desk (Now : Time_Ms_T)
     with Global => (In_Out => (Desk_Was_Open, Links, R.State, Ind,
                                Requesting, Timer_On),
                     Input  => EVC_Position.State),
          Post => R.Sessions = R.Sessions'Old
   is
      N    : constant R.Session_Count_T := R.Sessions;
      Open : constant Boolean :=
        EVC_Position.Active_Cab /= EVC_Position.No_Cab;
   begin
      if Open and then not Desk_Was_Open then
         for S in Session_T loop
            pragma Loop_Invariant (R.Sessions = N);
            if R.Usable (S) and then R.Info (S).State = R.Established then
               Terminate_Session (S, Now);
            end if;
         end loop;
      end if;
      Desk_Was_Open := Open;
   end Apply_Desk;

   --  Decision: the session of 3.5.3.7.4.1 (established again without a
   --  condition) taken as part of the establishment that 3.5.3.8 d)
   --  aborts: cancelled when the level is no longer 2, the level having
   --  been 2 since the termination began (when it began or later)
   procedure Cancel_Out_Of_L2
     with Global => (In_Out => Pending, Input => EVC_Levels.State)
   is
      In_L2 : constant Boolean :=
        EVC_Levels.Valid and then EVC_Levels.Level = L2;
   begin
      if Pending.Again and then In_L2 then
         Pending.In_L2 := True;
      elsif Pending.Again and then Pending.In_L2 then
         Pending := (others => <>);
      end if;
   end Cancel_Out_Of_L2;

   --  3.5.3.4.2, 3.5.3.5.2.1, 3.5.4.3.1: a session waiting for a free
   --  one, or for the end of the one with the same RBC. 3.5.3.7.4.1 with
   --  an RIU (3.5.3.7 e), its message 38, 8.5.3), and 3.5.4.3.1 with an
   --  RIU (3.5.3.4 f) names no peer): set up again with the
   --  RIU as its peer in a free session, as its order of 3.9.3.5 b), the
   --  sessions with RBCs left as they are. Decision (of the user): 3.5.2.4
   --  asks two sessions at least and 3.5.3.7.4.1 gives no order with the
   --  session an RBC's waits for; where both wait for the same free
   --  session the RBC's is set up first (the infill is optional,
   --  2.6.5.2.1; the RBC's is needed at a level 2 border, 4.6.3 [39]),
   --  the RIU's waiting on for the next one
   procedure Apply_Pending (Now : Time_Ms_T)
     with Global => (In_Out => (Links, Pending, Pending_RIU, R.State, Ind,
                                Requesting, Timer_On),
                     Input  => Handover.State),
          Post => R.Sessions = R.Sessions'Old
   is
      N : constant R.Session_Count_T := R.Sessions;
      P : constant Pending_T := Pending;
      Q : constant Pending_T := Pending_RIU;
   begin
      if P.Active and then not R.In_Session_With (P.RBC) then
         if Handover.Old_Contact.Known
           and then Handover.Old_Contact.RBC = P.RBC
           and then R.Supervising /= R.No_Session
         then
            --  3.5.3.4 f), 3.15.1.3.8.1: the Handing Over RBC's session
            --  set up again with its retained contact, beside the
            --  supervising one (not Establish, which ends the others)
            Open (P.RBC, Handover.Old_Contact.Radio, P.Capped);
         elsif Handover.Ordered (P.RBC)
           and then R.Supervising /= R.No_Session
         then
            --  3.5.3.7.4.1 with 3.15.1.3.1 a): the Accepting RBC's
            --  session set up again beside the supervising one
            Open (P.RBC, P.Radio, P.Capped);
         elsif P.Again and then Handover.Order_Stored then
            --  3.5.3.7.4.1 with 3.5.3.8 e): the supervising RBC's
            --  session set up again beside the Accepting RBC's (an
            --  order to contact an Accepting RBC aborts nothing)
            Open (P.RBC, P.Radio, P.Capped);
         else
            Establish (P.RBC, P.Radio, P.Capped, Now);
         end if;
      end if;
      if Q.Active and then not R.In_Session_With (Q.RBC, ETCS_Catalogue.RIU)
      then
         for S in Session_T loop
            pragma Loop_Invariant (R.Sessions = N);
            if R.Usable (S) and then R.Info (S).State = R.Idle then
               R.Reset_Session (S);
               R.Set_Peer (S, Q.RBC, Q.Radio, ETCS_Catalogue.RIU);
               R.Set_State (S, R.Connecting);
               Links (S) := (Request_Due => True,
                             Release_Due => Links (S).Release_Due,
                             others      => <>);
               Pending_RIU := (others => <>);
               return;
            end if;
         end loop;
      end if;
   end Apply_Pending;

   procedure Evaluate (Ctx   : EVC_Radio.Context_T;
                       Rules : EVC_System_Version.Rules_T) is
      N     : constant R.Session_Count_T := R.Sessions;
      In_L2 : constant Boolean :=
        EVC_Levels.Valid and then EVC_Levels.Level = L2;
   begin
      Held := (others => False);
      Phones := EVC_Config.Current_Radio.Phones;
      if Ctx.Radio_Hole and then not In_Hole then
         Stop_Attempts;
      elsif In_Hole and then not Ctx.Radio_Hole then
         --  3.5.3.4 e): the engine has left the announced radio hole; in
         --  level 2 the session with the stored contact (Mode_Session_Order:
         --  none when one is established or being established, 3.5.3.4.1);
         --  3.16.3.4.1.3: the time it left the hole is the reference
         Mode_Session := True;
         Mode_Capped := False;
         Ref_On := True;
         Ref_Ms := Ctx.Now_Ms;
      end if;
      --  3.16.3.4.1.1: switched to level 2 with no session established;
      --  decision: the reference of a switch is forgotten when level 2 is
      --  left with no session established
      if In_L2 and then EVC_Levels.Switched
        and then not (for some S in Session_T => R.Established (S))
      then
         Ref_On := True;
         Ref_Ms := Ctx.Now_Ms;
      elsif not In_L2 and then not (for some S in Session_T =>
                                       R.Established (S))
      then
         Ref_On := False;
      end if;
      In_Hole := Ctx.Radio_Hole;
      Apply_Desk (Ctx.Now_Ms);
      Mode_Session_Order;
      Apply_Order (Ctx.Now_Ms, Ctx.Mode);
      End_RIU_Sessions (Ctx.Now_Ms);
      Apply_RIU_Orders (Ctx.Now_Ms, Ctx.Mode);
      for S in Session_T loop
         pragma Loop_Invariant (R.Sessions = N);
         if R.Usable (S) then
            Supervise_Session (S, Ctx.Now_Ms);
         end if;
      end loop;
      --  the radio networks (3.5.6, 3.18.4.3.6)
      Apply_Network (Ctx.Now_Ms);
      Cancel_Out_Of_L2;
      Apply_Pending (Ctx.Now_Ms);
      Apply_Handover (Ctx.Now_Ms, Ctx.Mode);
      Apply_Mission (Ctx, Rules.EoM_Awaits_Termination);
      declare
         SM_Status : Natural;
      begin
         Manoeuvre.Evaluate (Ctx, Handover.Order_Stored, Rules, SM_Status);
         if SM_Status /= 0 then
            Show (SM_Status, Natural (EVC_DMI_Port.SS_Event_Start));
         end if;
      end;
      --  3.6.5.2.5, 3.6.5.2.6; 3.6.5.1.4 c), d)
      declare
         Report : Boolean;
      begin
         Integrity.Evaluate (Ctx.Mode, SM_Consist_Awaited, Rules.Engine_Front,
                             Report);
         if Report then
            Reports.Request;
         end if;
      end;
      --  5.6.4.3, 5.11.4.1.2: the report of SH or PT without the RBC's
      --  reply after its repetitions
      declare
         Failed : R.Session_Ref_T;
      begin
         Reports.Supervise_Mode_Report (Ctx.Now_Ms, Failed);
         if Failed /= R.No_Session then
            Terminate_Session (Session_T (Failed), Ctx.Now_Ms);
         end if;
      end;
      Reports.Evaluate (SoM => Mission.Reporting, Mode => Ctx.Mode);
      Reports.Request_Balise_Errors (In_L2);
      Supervise_Contact (Ctx.Now_Ms, EVC_Odometry.Standstill, In_L2,
                         Ctx.Mode);
      --  3.16.3.4.4: the driver informed of the service brake ("Communication
      --  error", the DMI's entry 4; its end: 3.14.1.7)
      if Contact_SB.SB /= SB_Shown then
         Show (EVC_DMI_Port.SS_Communication_Error_Brake,
               (if Contact_SB.SB then 0 else 1));
         SB_Shown := Contact_SB.SB;
      end if;
      Ind_Timer (Ctx.Now_Ms,
                 (if EVC_Levels.Valid and then EVC_Levels.Level = L1
                  then Reports.Current_Area_RIU else R.No_RBC));
      Take_RIU_Versions;
      Follow_Version;
   end Evaluate;

   procedure Desk_Closed_In_SoM is
   begin
      Network.Desk_Closed_In_SoM;
      --  A.3.4.1.3 situation k), the row "Radio Infill Area information"
      RIU_Orders := (others => (others => <>));
   end Desk_Closed_In_SoM;

   function Fault_Report_Due return Boolean is (Reports.Fault_Due)
     with Refined_Global => Reports.State;

   function Session_Due return Boolean is (Mode_Session)
     with Refined_Global => Mode_Session;

   procedure Take_Fault (Mode : Mode_T) is
   begin
      if Mode in M_SL | M_NL then
         Reports.Take_Fault;
      end if;
      if Mode = M_SL then
         Mode_Session := True;
         Mode_Capped := False;
      end if;
   end Take_Fault;

   --  @req 5.6.4.1.2
   procedure Take_SH_Request_Failed (Failed : Boolean;
                                     Now    : EVC_Radio.Time_Ms_T)
   is
      Sv : constant R.Session_Ref_T := R.Supervising;
   begin
      if Failed and then not SH_Failed_Seen and then Sv /= R.No_Session
      then
         Terminate_Session (Session_T (Sv), Now);
      end if;
      SH_Failed_Seen := Failed;
   end Take_SH_Request_Failed;

   procedure Mode_Changed (From, To : Mode_T) is
   begin
      Count (Mode_Changes);
      Mission.Mode_Changed (From, To);
      Reports.Mode_Changed (From, To);
      Network.Mode_Changed (To);
      --  3.5.3.4 c): a change reported (4.5.2) that is no End of Mission
      --  (5.5.2) and not out of SB (decision: the start of mission's
      --  exits from SB are a) and g)), except into Sleeping (4.4.6.1.10
      --  b): entering and exiting SL in level 2); the level and the
      --  contact are looked at by the next Evaluate (Mode_Session_Order).
      --  Decision: nor the power-up's entry into SB from NP, the start of
      --  the start of mission (5.4.3.2 S0), whose session is a)'s, opened
      --  at A31 after the driver ID (S1, D2, D3, D7); the level and the
      --  contact revalidated by 4.11.1.1 are its data, not an order
      Sleeping := To = M_SL;
      if Reports.Mode_Reported (From, To)
        and then not Mission.Ends_Mission (From, To)
        and then From /= M_NP
        and then (From /= M_SB or else To = M_SL)
      then
         Mode_Capped := not Mode_Session or else Mode_Capped;
         Mode_Session := True;
      end if;
      --  3.5.3.4 g): a start of mission completed (SB left for a mode of
      --  a mission); in level 2 with no session established or being
      --  established (decision: whatever happened to the session during
      --  the start of mission) the session with the stored valid contact
      if From = M_SB
        and then To in M_FS | M_LS | M_OS | M_SR | M_SH | M_NL | M_UN | M_SN
      then
         Mode_Session := True;
         Mode_Capped := False;
      end if;
      --  3.5.3.8 b): End of Mission aborts a session being established
      if Mission.Ends_Mission (From, To) then
         Abort_Being_Established (Keep_Roles => False);
         RIU_End := True;
         --  decision: 3.5.3.7.4.1 terminates the session and establishes
         --  a new one without a condition; the new one is taken as part of
         --  the establishment that 3.5.3.8 b) aborts, with 5.5.4.1.2 (no
         --  session established after the End of Mission): cancelled; the
         --  one with an RIU cancelled too (End_RIU_Sessions, 5.5.3.1.2).
         --  decision (the user's, 2026-12-10): the session of 3.5.3.4.2
         --  kept pending until the one with this RBC is terminated (the
         --  driver's selection of level 2, 3.5.3.4 d)) is not yet being
         --  established, the text is silent on it at the End of Mission;
         --  it is cancelled with the establishment it belongs to, as
         --  3.5.3.8 b) aborts one being established
         Pending := (others => <>);
         Pending_RIU := (others => <>);
      end if;
      --  4.10 (the row "RBC Transition Order"), 3.15.1.3.8 b): deleted
      --  when entering NP, SB, PS, SH, SM, SR, SL, NL, UN, TR, SN, RV;
      --  kept in FS, AD, LS, OS, PT (SF, IS: not relevant)
      if To not in M_FS | M_AD | M_LS | M_OS | M_PT | M_SF | M_IS then
         Handover.Delete;
      end if;
   end Mode_Changed;

   --  Produce: the messages (8.6) and the requests of the RTM port

   --  The session messages are short: a writer of Msg_Size bytes (the
   --  longest, 159 with the packet 3 of EVC_Config.Max_Phones numbers:
   --  74 + 26 + 4 * 64 = 356 bits; with the seven versions of the
   --  envelope 149 bits)
   Msg_Size : constant := 45;
   subtype Msg_Writer_T is ETCS_Bits.Writer (Msg_Size);

   --  The header of a train to track message of Kind (8.4.4.7.1): T,
   --  NID_ENGINE, and V5, the fifth variable (the T_TRAIN acknowledged
   --  by 146)
   procedure Start (W    : in out Msg_Writer_T;
                    Kind : Known_Message_T;
                    T    : T_TRAIN_T;
                    V5   : Unsigned_64;
                    OK   : out Boolean)
   is
      V : ETCS_Message.Value_Array := (others => 0);
   begin
      ETCS_Bits.Clear (W);
      V (3) := Unsigned_64 (T);
      --  NID_ENGINE (7.5.1.86): the identity of the configuration
      V (4) := Unsigned_64 (R.Engine_Id);
      V (5) := V5;
      ETCS_Message.Write_Fields (W, Kind, V, OK);
   end Start;

   --  The padding and L_MESSAGE, then the message to the outbox of S
   procedure Finish_And_Send (W : in out Msg_Writer_T; S : Session_T;
                              OK : Boolean)
     with Global => (In_Out => (R.State, R.Queue))
   is
      Done : Boolean := OK;
   begin
      if Done then
         ETCS_Message.Finish (W, Done);
      end if;
      if Done then
         declare
            M : constant EVC_Bytes.Byte_Array := ETCS_Bits.Data (W);
         begin
            if EVC_Ports.Valid_RTM (M) then
               R.Send (S, M);
            end if;
         end;
      end if;
   end Finish_And_Send;

   pragma Warnings
     (GNATprove, Off, """W"" is set by ""Finish_And_Send"" but not used*",
      Reason => "the writer of one message is not used after it");

   --  A message of Kind without packets on S
   procedure Send_Plain (S  : Session_T; Kind : Known_Message_T;
                         T  : T_TRAIN_T; V5 : Unsigned_64 := 0)
     with Global => (In_Out => (R.State, R.Queue))
   is
      W  : Msg_Writer_T;
      OK : Boolean;
   begin
      Start (W, Kind, T, V5, OK);
      Finish_And_Send (W, S, OK);
   end Send_Plain;

   --  159 (8.6.17): packet 2 (7.4.3.3), the system versions the on-board
   --  is able to operate: its envelope (6.4.2.2: 1.0 up to 3.0), the
   --  highest in M_VERSION and the others, highest first, in the N_ITER
   --  loop. Decision: every X.Y of the envelope is listed, as the
   --  SUBSET-076 sequences list them for a 3.x on-board, although
   --  3.17.2.1.1 operates only the highest Y of each X
   --  to an RBC or RIU of 1.0, 1.1 or 2.0 (M_VERSION 16, 17, 32) the
   --  packet 3 of the on-board's telephone numbers (Phones) in place of
   --  the packet 2 (6.6.3.4.1.1, 6.6.3.4.5 [6]; 6.6.5.3.2, 6.6.5.3.7
   --  [2]); to 2.1 .. 3.0, and while the version is not known, the
   --  packet 2 (6.6.5.4.6, 6.6.5.5.6, 6.6.5.6.3: unchanged). The fields
   --  of the message are those of 3.0 in every version (6.5.1.6.6.5,
   --  6.5.2.3.3.3)
   --  @req 6.4.2.2
   --  @req 6.6.3.4.1.1, 6.6.3.4.5 Table-footnote [6], 6.6.5.3.2
   --  @req 6.6.5.3.7 Table-footnote [2]
   procedure Send_159 (S : Session_T; T : T_TRAIN_T)
     with Global => (In_Out => (R.State, R.Queue),
                     Input  => Phones)
   is
      Env : EVC_System_Version.Envelope_T renames EVC_System_Version.Envelope;
      W  : Msg_Writer_T;
      OK : Boolean;
      P  : ETCS_Train_Packets.P2.Packet_T;
      P3 : ETCS_Train_Packets.P3_V1_0.Packet_T;
   begin
      Start (W, Train_M159, T, 0, OK);
      if OK and then R.Info (S).Version_Known
        and then R.Info (S).Version in 16 | 17 | 32
      then
         P3.N_ITER := N_ITER_T (Phones.Count);
         for K in 1 .. Phones.Count loop
            P3.NID_RADIO_List (K) := Phones.Numbers (K);
            pragma Loop_Invariant (True);
         end loop;
         ETCS_Train_Packets.P3_V1_0.Encode (P3, W, OK);
      elsif OK then
         P.M_VERSION := Env (1);
         P.N_ITER := Env'Length - 1;
         for K in 2 .. Env'Last loop
            P.M_VERSION_List (K - 1) := Env (K);
            pragma Loop_Invariant (True);
         end loop;
         ETCS_Train_Packets.P2.Encode (P, W, OK);
      end if;
      Finish_And_Send (W, S, OK);
   end Send_159;

   pragma Warnings
     (GNATprove, On, """W"" is set by ""Finish_And_Send"" but not used*");

   --  The requests and the session messages of S (156 apart). 6.6.3.4.1.3
   --  (added 3.5.3.7.6, X = 1; 2.0, 2.1, 2.2 by 6.6.5.3.4, 6.6.5.4.3,
   --  6.6.5.5.3): in SM (Mode) the session with an RBC below 2.3 is
   --  terminated immediately after its 159 (its 156 sent last in the
   --  same cycle, 3.5.5.3)
   --  @req 3.5.6.7, 3.5.3.7 a)
   --  @req 6.6.3.4.1.3, 6.6.5.3.4, 6.6.5.4.3, 6.6.5.5.3
   procedure Produce_Session (S    : Session_T;
                              T    : T_TRAIN_T;
                              Now  : Time_Ms_T;
                              Mode : Mode_T)
     with Global => (In_Out => (Links, R.State, R.Queue, Ind,
                                Requesting, Timer_On, Timer_Since),
                     Input  => (Network.State, Mission.State, In_Hole,
                                Phones))
   is
      L : Link_T renames Links (S);
   begin
      if L.Release_Due then
         R.Request_Release (S);
         L.Release_Due := False;
         Ind_Released (S);
      end if;
      --  3.5.6.7: no request while the registration conditions do not
      --  hold; the on-board's own request stays due (decision 5 of
      --  EVC_Sessions.Network: a trackside order received while they
      --  hold opened no session, Apply_Order), except A31 begun by the
      --  driver's RBC data at S3: 3.5.6.7 holds back an order received
      --  from trackside, 3.5.3.7 a) repeats the request of the start of
      --  mission until successful or the number of A.3.1;
      --  3.5.4.4: nor while the engine overlaps an announced radio hole,
      --  set up again
      --  once it has left it
      if L.Request_Due
        and then (Network.Ready
                  or else Mission.Driver_Opens (R.Info (S).RBC))
        and then not In_Hole
      then
         R.Request_Set_Up (S, R.Info (S).RBC, R.Info (S).Radio, False);
         L.Request_Due := False;
         Count (L.Attempts);
         Ind_Request (S, Now);
      end if;
      if L.Send_155 then
         Send_Plain (S, Train_M155, T);
         L.Send_155 := False;
      end if;
      if L.Send_154 then
         Send_Plain (S, Train_M154, T);
         L.Send_154 := False;
      end if;
      if L.Send_159 then
         Send_159 (S, T);
         L.Send_159 := False;
         if Mode = M_SM and then R.Info (S).Version_Known
           and then EVC_System_Version.Below (R.Info (S).Version, 2, 3)
         then
            Terminate_Session (S, Now);
         end if;
      end if;
   end Produce_Session;

   procedure Produce (Ctx : EVC_Radio.Context_T) is
      T : constant T_TRAIN_T := EVC_Radio.T_Train_At (Ctx.Now_Ms);
   begin
      Count (Cycles);
      --  3.5.6: the registrations first
      Network.Produce (Ctx.Now_Ms);
      for S in Session_T loop
         pragma Loop_Invariant (True);
         Produce_Session (S, T, Ctx.Now_Ms, Ctx.Mode);
      end loop;
      --  3.16.3.5: the acknowledgements (not after 156, 3.5.5.3)
      for I in 1 .. Ack_N loop
         pragma Loop_Invariant (True);
         if R.Info (Acks (I).S).State /= R.Terminating then
            Send_Plain (Acks (I).S, Train_M146, T, Unsigned_64 (Acks (I).T));
         end if;
      end loop;
      Ack_N := 0;
      --  153 (3.9.3.10): the exit of an area to a session terminated in
      --  this cycle before its 156; Awaited: the RIUs of the orders to
      --  establish whose location is not reached
      declare
         Ending  : Reports.Targets_T := Reports.No_Targets;
         Awaited : Reports.Awaited_T := (others => R.No_RBC);
      begin
         for S in Session_T loop
            pragma Loop_Invariant (True);
            if Links (S).Send_156 then
               Ending (S) := True;
            end if;
         end loop;
         for I in RIU_Order_Index_T loop
            pragma Loop_Invariant (True);
            if RIU_Orders (I).Placed and then RIU_Orders (I).Establish
              and then not RIU_Orders (I).Reached
            then
               Awaited (I) := RIU_Orders (I).RIU;
            end if;
         end loop;
         Reports.Produce_Infill (Ctx, Awaited, Ending);
      end;
      --  3.5.5.2 a: 156 last (3.5.5.3)
      for S in Session_T loop
         pragma Loop_Invariant (True);
         if Links (S).Send_156 then
            Send_Plain (S, Train_M156, T);
            Links (S).Send_156 := False;
         end if;
      end loop;
      --  157, 129, 150 (after 159 of the cycle)
      Mission.Produce (Ctx);
      --  131 (5.21.2.2 A045)
      Manoeuvre.Produce (Ctx);
      --  3.15.1.3.3: the Train Data to the Accepting RBC
      declare
         TD     : constant R.Session_Ref_T := Handover.Train_Data_To;
         Also   : Reports.Targets_T := Reports.No_Targets;
         Forced : Reports.Targets_T := Reports.No_Targets;
      begin
         if TD /= R.No_Session and then R.Usable (R.Session_T (TD))
           and then Ctx.Mode = M_SM
         then
            Manoeuvre.Send_Consist_To (R.Session_T (TD), Ctx);
            Handover.Train_Data_Sent;
         elsif TD /= R.No_Session and then R.Usable (R.Session_T (TD)) then
            Mission.Send_Train_Data (R.Session_T (TD), Ctx);
            Handover.Train_Data_Sent;
         end if;
         for S in Session_T loop
            pragma Loop_Invariant (True);
            if Handover.Also_Reported (S) then
               Also (S) := True;
            end if;
            if Handover.Forced_Report (S) then
               Forced (S) := True;
            end if;
         end loop;
         --  136 (3.6.5), after the SoM position report of the cycle;
         --  3.15.1.3.4, 3.15.1.3.9: to the other RBC of a handover too
         Reports.Produce (Ctx, Also, Forced);
         Reports.Produce_Text_Acks (Ctx);
         Handover.Produced;
      end;
      --  the system status messages of the cycle were sent (EVC_Core)
      Status_N := 0;
   end Produce;

   function Position_Confirmed return Boolean is
     (Mission.Position_Confirmed);
   function Position_To_Delete return Boolean is
     (Mission.Position_To_Delete);
   function Handing_Over_Retained return Boolean is
     (Handover.Old_Contact.Known);
   function SoM_Opening return Boolean is (Mission.Opening);
   function SoM_Driver_Opening return Boolean is (Mission.Driver_Opening);
   function Entry_Opening return Boolean is (Mission.Entry_Opening);
   function SoM_Awaiting_Registration return Boolean is
     (Mission.Awaiting_Registration or else Network.Type_Awaited);
   function SoM_Awaiting_Type return Boolean is (Network.Type_Awaited);
   function Train_Data_Sent return Natural is (Mission.Train_Data_Sent);
   function SoM_Reports_Sent return Natural is (Mission.Reports_Sent);
   function EoM_Sent return Natural is (Mission.EoM_Sent);
   function Position_Reports_Sent return Natural is
     (Reports.Reports_Sent);
   function Report_Parameters_Taken return Natural is
     (Reports.Parameters_Taken);
   function Train_Data_Awaited return Boolean is
     (Mission.Train_Data_Awaited);

   function SM_Waiting return Boolean is (Manoeuvre.Waiting);
   function SM_Answer return Natural is (Manoeuvre.Answer);
   function SM_Latest return Boolean is (Manoeuvre.Latest);
   function SM_Requests_Sent return Natural is (Manoeuvre.Sent_Count);
   function SM_Consist_Sent return Natural is (Manoeuvre.Consist_Sent);
   function SM_Consist_Awaited return Boolean is (Manoeuvre.Consist_Awaited);

   procedure Take_Integrity_Input (Value : Natural) is
   begin
      Integrity.Take_Input (Value);
   end Take_Integrity_Input;

   function Integrity_Status return Natural is (Integrity.Q_Integrity);

   procedure Request_Position_Report is
   begin
      Reports.Request;
   end Request_Position_Report;

   procedure Manoeuvre_Turned is
   begin
      Integrity.Take_SM_Turn;
   end Manoeuvre_Turned;

   procedure Delete_RBC_Order is
   begin
      Handover.Delete;
   end Delete_RBC_Order;

   procedure Rank_Order (Rank : EVC_Position.Rank_T) is
   begin
      Handover.Rank_Order (Rank);
   end Rank_Order;

   procedure Next_Message is
   begin
      Handover.Next_Message;
   end Next_Message;

   procedure Delete_Prior_Order (From : EVC_Position.Rank_T) is
   begin
      Handover.Delete_Prior (From);
   end Delete_Prior_Order;

   function RBC_Order_Stored return Boolean is (Handover.Order_Stored);

   procedure Abort_Establishment is
   begin
      Abort_Being_Established (Keep_Roles => False, RBC_Only => True);
      --  decision: the session of 3.5.3.7.4.1 (established again without
      --  a condition) taken as part of the establishment 3.5.3.8 d)
      --  aborts, as at the level (Cancel_Out_Of_L2): the re-establishment
      --  with an RBC still pending at the border is cancelled
      if Pending.Again then
         Pending := (others => <>);
      end if;
   end Abort_Establishment;

end EVC_Sessions;
