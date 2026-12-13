--  ETCS on-board (EVC)
--  The authority by radio half (see the specification).

with ETCS_Bits;
with ETCS_Catalogue;
with ETCS_Message;
with ETCS_Message_Catalogue;
with ETCS_Track_Packets.P49;
with ETCS_Track_Packets.P15;
with ETCS_Track_Packets.P57;
with ETCS_Track_Packets.P63;
with ETCS_Track_Packets.P64;
with EVC_Air_Gap;
with ETCS_Train_Packets.P9;
with ETCS_Variables;          use ETCS_Variables;
with EVC_DMI_Port;
with EVC_Distances;           use EVC_Distances;
with EVC_Location;
with EVC_Radio_Acceptance;
with EVC_Radio_Authority.Buffer;
with Interfaces;              use Interfaces;

package body EVC_Radio_Authority
  with SPARK_Mode => On,
       Refined_State => (State => (Messages, Rejected_N, Held,
                                   Stop_Received,
                                   Mode_Changes, Cycles, Radio_MAs,
                                   Params, Params_Level, Params_Seen,
                                   Inhibition, Reasons, Request_Due,
                                   Request_Sent, Last_Request_Ms,
                                   TAF_Request, TAF_Group,
                                   SR_Authorised, Requests, Start_Reason,
                                   Deleted_Reason, Shortening, Emergency,
                                   SR_Auth, SR_Taken, Passed_Listed,
                                   Passed_Unlisted,
                                   Mode_Now,
                                   Exit_Recognised, Exit_Acknowledged,
                                   SH_Req, SM_Auth,
                                   Status_Now, TAF,
                                   EVC_Radio_Authority.Buffer.State))
is

   use type ETCS_Message_Catalogue.Message_Kind_T;
   use type ETCS_Catalogue.Packet_Kind_T;
   use type EVC_Radio_Info.Action_T;
   use type EVC_Balise_Groups.Identity_T;

   type Held_T is array (Condition_T) of Boolean;

   Messages      : Natural := 0;

   function TD_Changed (S : EVC_Radio.Session_T) return Boolean
     with Global => EVC_Radio.State;
   function TD_Unacked (S : EVC_Radio.Session_Ref_T) return Boolean
     with Global => EVC_Radio.State;
   --  4.8: the messages rejected since Clear
   Rejected_N    : Natural := 0;
   Held          : Held_T := (others => False);
   Stop_Received : Boolean := False;
   Mode_Changes  : Natural := 0;
   Cycles        : Natural := 0;
   --  the MAs by radio accepted since Clear
   Radio_MAs     : Natural := 0;

   --  3.8.2.1.2, 3.8.2.1.4: the MA request parameters of the RBC (packet
   --  57), valid until new ones are received
   type Params_T is record
      Known         : Boolean := False;
      T_MAR         : T_MAR_T := T_MAR_No_MA_Request_Triggering;
      T_TIMEOUTRQST : T_TIMEOUTRQST_T :=
        T_TIMEOUTRQST_No_MA_Request_Triggering;
      T_CYCRQST     : T_CYCRQST_T := T_CYCRQST_No_Repetition;
   end record;
   Params          : Params_T := (others => <>);

   --  4.9.1.3: the level of the latest valid level seen (packet 57 is
   --  taken in every level, so the entry to level 1 is a change of it)
   Params_Level    : Level_T := L0;
   Params_Seen     : Boolean := False;

   --  3.11.5.12, 3.11.5.13: the inhibition of revocable TSRs from balises
   --  in level 2 (packet 64) stored, and the session of the RBC that
   --  ordered it (3.11.5.14); EVC_Radio_Info.TSR_Inhibited holds On for
   --  the stored information
   type Inhibition_T is record
      On      : Boolean := False;
      Session : EVC_Radio.Session_T := EVC_Radio.Session_T'First;
   end record;
   Inhibition : Inhibition_T := (others => <>);
   --  the reasons applicable (Q_MARQSTREASON bits), a request due in the
   --  cycle, one sent since Clear and when
   Reasons         : Q_MARQSTREASON_T := 0;
   Request_Due     : Boolean := False;
   Request_Sent    : Boolean := False;
   Last_Request_Ms : EVC_Radio.Time_Ms_T := 0;
   --  3.8.2.4: the one request for the reason "track
   --  ahead free up to the level 2 transition location" still to be
   --  sent (3.8.2.4.3), with the group the information named (3.8.2.4.2)
   --  @req 3.8.2.4.3
   TAF_Request     : Boolean := False;
   TAF_Group       : EVC_Balise_Groups.Identity_T := (others => <>);
   --  3.8.2.3.2 b): an SR authorisation (message 2) received
   SR_Authorised   : Boolean := False;
   Requests        : Natural := 0;
   --  the reasons that persist (3.8.2.3.2, 3.8.2.5.2)
   Start_Reason    : Boolean := False;
   Deleted_Reason  : Boolean := False;

   --  3.8.6: a request to shorten the MA (message 9) taken in the cycle
   --  (Pending), the answer owed (137 or 138) with the T_TRAIN of the
   --  request (8.6.5, 8.6.6) to the session it came from, the answers
   --  given since Clear
   type Answer_T is (None, Granted, Rejected);
   type Shortening_T is record
      Pending  : Boolean := False;
      --  4.8 rejected the request
      Refused  : Boolean := False;
      Answer   : Answer_T := None;
      Session  : EVC_Radio.Session_T := 1;
      Stamp    : T_TRAIN_T := 0;
      Granted  : Natural := 0;
      Rejected : Natural := 0;
   end record;
   Shortening : Shortening_T := (others => <>);

   --  3.10: the emergency stops accepted and not revoked, by NID_EM
   --  (3.10.1.3.1: a new one with the same identifier replaces it); the
   --  NID_EM of the conditional stop of each radio message of the cycle;
   --  an unconditional stop accepted in the cycle ([20]); the
   --  acknowledgements 147 owed (3.10.1.4), with Q_EMERGENCYSTOP
   type Stop_Kind_T is (No_Stop, Conditional, Unconditional);
   type Stops_T is array (NID_EM_T) of Stop_Kind_T;
   type Ack_T is record
      NID     : NID_EM_T := 0;
      Q       : Q_EMERGENCYSTOP_T := 0;
      Session : EVC_Radio.Session_T := 1;
   end record;
   type Slot_EM_T is array (EVC_Radio_Info.Index_T) of Ack_T;
   Max_Acks : constant := 4;
   type Ack_Array_T is array (1 .. Max_Acks) of Ack_T;
   type Emergency_T is record
      Stops      : Stops_T := (others => No_Stop);
      Slot_EM    : Slot_EM_T := (others => (others => <>));
      Uncond_New : Boolean := False;
      Acks       : Ack_Array_T := (others => (others => <>));
      Acks_N     : Natural range 0 .. Max_Acks := 0;
      Acks_Lost  : Natural := 0;
   end record;
   Emergency : Emergency_T := (others => <>);

   --  4.4.11: the SR authorisation of the RBC (message 2): its SR
   --  distance (Given: the RBC's applies; Distance not Active: D_SR
   --  infinite) and its list of expected balise groups (packet 63;
   --  List_Known False: no list, every group may be passed)
   Max_SR_List : constant := 31;
   type SR_List_T is array (1 .. Max_SR_List)
     of EVC_Balise_Groups.Identity_T;
   type SR_Auth_T is record
      Given      : Boolean := False;
      Distance   : EVC_Odometry.Virtual_T := (others => <>);
      List_Known : Boolean := False;
      List_N     : Natural range 0 .. Max_SR_List := 0;
      List       : SR_List_T := (others => (others => <>));
   end record;
   SR_Auth : SR_Auth_T := (others => <>);
   --  5.4.3.2 E26, 5.11.2.2 S150 a): the SR authorisations taken since
   --  Clear (saturated), the edge EVC_Mission waits for at S21 / S150;
   SR_Taken : Natural := 0;
   --  4.4.11.1.3 d): the groups passed in the cycle are in the list
   Passed_Listed : Boolean := False;
   --  5.8.4.1 g): a group passed in the cycle not in the list of
   --  expected balise groups in SR
   Passed_Unlisted : Boolean := False;

   --  The mode of the last cycle (EVC_Radio.Context_T.Mode, Evaluate),
   --  and 5.11.2.2 S120: message 6, "Recognition of exit from TRIP mode",
   --  received in PT with a time stamp more recent than the trip (4.8.4
   --  [1]: the information it lets in), and Exit_Acknowledged: any
   --  message 6 received in PT, the acknowledgement of the PT report
   --  (S120, E125 -> D130: the choices of S140)
   Mode_Now          : Mode_T := M_NP;
   Exit_Recognised   : Boolean := False;
   Exit_Acknowledged : Boolean := False;

   --  5.6 in level 2: the request for shunting (130) and its answer (27,
   --  28): Pending from the driver's selection to the answer or the
   --  last time-out, Due when 130 is to be sent, the time and T_TRAIN of
   --  the last one sent (4.8.4 [14]: the answer names it), the
   --  repetitions (A.3.1: 3, every 15 s), the grant of the cycle, the
   --  list of balise groups for the SH area of the grant (packet 49)
   type SH_List_T is array (1 .. Max_SH_List)
     of EVC_Balise_Groups.Identity_T;
   type SH_Request_T is record
      Pending    : Boolean := False;
      Due        : Boolean := False;
      Sent       : Boolean := False;
      Sent_Ms    : EVC_Radio.Time_Ms_T := 0;
      Stamp      : T_TRAIN_T := 0;
      Repeats    : Natural range 0 .. 3 := 0;
      Granted    : Boolean := False;
      Answer     : Natural range 0 .. 1 := 0;
      Failed     : Boolean := False;
      Count      : Natural := 0;
      List_Known : Boolean := False;
      List_N     : Natural range 0 .. Max_SH_List := 0;
      List       : SH_List_T := (others => (others => <>));
   end record;
   SH_Req    : SH_Request_T := (others => <>);
   SH_Repeat_Ms : constant := 15_000;
   --  5.21.2.2 E115: the SM authorisation (message 4) taken in the cycle,
   --  [81] in the next Evaluate; V_SM (7.5.1.170.1, the speed limit of the
   --  mode, kept for its supervision: SM_Speed); Opposite: the direction
   --  of its MA (Q_DIR of packet 15) is opposite to the train orientation
   --  (A075); Slot: its place in EVC_Radio_Info (0: refused, the table
   --  full), for the verdict on its own MA (4.6.3 [81])
   type SM_Auth_T is record
      Taken    : Boolean := False;
      V_SM     : Natural range 0 .. 127 := 0;
      Opposite : Boolean := False;
      Slot     : EVC_Radio_Info.Count_T := 0;
   end record;
   SM_Auth : SM_Auth_T := (others => <>);
   --  the DMI system status message of the cycle (0: none)
   Status_Now : Natural := 0;

   --  3.15.5: the track ahead free request of the RBC (message 34): the
   --  locations where its display begins and ends (from the reception,
   --  along the orientation), whether it is shown, the answer (149) owed
   --  to the session of the request
   --  (3.6.4.2.5 a: while On_LRBG, the window as offsets from the LRBG
   --  Ref along the orientation, moved by the linking distance when the
   --  LRBG changes; else the odometer's)
   type TAF_T is record
      Stored  : Boolean := False;
      Begin_V : EVC_Odometry.Virtual_T := (others => <>);
      End_V   : EVC_Odometry.Virtual_T := (others => <>);
      On_LRBG : Boolean := False;
      Ref     : EVC_Balise_Groups.Identity_T := (others => <>);
      Begin_D : Dist_T := 0;
      End_D   : Dist_T := 0;
      Shown   : Boolean := False;
      --  its beginning reached: kept over a reverse movement (A.3.5.1)
      Begun   : Boolean := False;
      Due     : Boolean := False;
      Session : EVC_Radio.Session_T := 1;
      Granted : Natural := 0;
   end record;
   TAF : TAF_T := (others => <>);

   --  5.11.2.2 A035, S120, 4.8.4 [1]: in TR no MA, track description or
   --  mode authorisation of the RBC is taken; in PT only once the exit
   --  from TR is recognised by the RBC (a time stamp later than message
   --  6: EVC_Sessions' order of the time stamps)
   function Authorisation_Allowed return Boolean is
     (Mode_Now /= M_TR and then (Mode_Now /= M_PT or else Exit_Recognised))
     with Global => (Mode_Now, Exit_Recognised);

   --  3.10.2.4: an emergency stop accepted and not revoked
   function Any_Stop return Boolean is
     (for some N in NID_EM_T => Emergency.Stops (N) /= No_Stop)
     with Global => Emergency;

   --  An acknowledgement 147 owed (dropped, counted, when too many are
   --  owed in one cycle: an engineering limit)
   procedure Owe_Ack (A : Ack_T)
     with Global => (In_Out => Emergency)
   is
   begin
      if Emergency.Acks_N < Max_Acks then
         Emergency.Acks_N := Emergency.Acks_N + 1;
         Emergency.Acks (Emergency.Acks_N) := A;
      elsif Emergency.Acks_Lost < Natural'Last then
         Emergency.Acks_Lost := Emergency.Acks_Lost + 1;
      end if;
   end Owe_Ack;

   --  A.3.1 TCYCRQSTD: the repetition cycle without parameters, ms
   Default_Cycle_Ms : constant := 60_000;

   --  Q_MARQSTREASON (7.5.1.118.3) of the reasons
   function Reason_Bits (Start, Perturbation, Timer, Deleted : Boolean)
     return Q_MARQSTREASON_T
   is ((if Start then 1 else 0) + (if Perturbation then 2 else 0)
       + (if Timer then 4 else 0) + (if Deleted then 8 else 0));

   procedure Count (N : in out Natural) is
   begin
      if N < Natural'Last then
         N := N + 1;
      end if;
   end Count;

   function Holds (C : Condition_T) return Boolean is (Held (C))
     with Refined_Global => Held;
   function Unconditional_Stop_Received return Boolean is (Stop_Received)
     with Refined_Global => Stop_Received;
   function Messages_Rejected return Natural is (Rejected_N);

   function TAF_Shown return Boolean is (TAF.Shown);
   function TAF_Stored return Boolean is (TAF.Stored);
   function TAF_Granted return Natural is (TAF.Granted);

   function Messages_Taken return Natural is (Messages)
     with Refined_Global => Messages;
   function Mode_Changes_Taken return Natural is (Mode_Changes)
     with Refined_Global => Mode_Changes;
   function Cycles_Produced return Natural is (Cycles)
     with Refined_Global => Cycles;
   function Radio_MAs_Accepted return Natural is (Radio_MAs)
     with Refined_Global => Radio_MAs;
   function MA_Request_Reasons return Natural is (Natural (Reasons))
     with Refined_Global => Reasons;
   function MA_Requests_Sent return Natural is (Requests)
     with Refined_Global => Requests;
   function Emergency_Stops return Natural
     with Refined_Global => Emergency
   is
      N : Natural := 0;
   begin
      for I in NID_EM_T loop
         pragma Loop_Invariant (N <= Natural (I));
         if Emergency.Stops (I) /= No_Stop then
            N := N + 1;
         end if;
      end loop;
      return N;
   end Emergency_Stops;
   function RBC_SR_Given return Boolean is (SR_Auth.Given);

   function SR_Authorisations return Natural is (SR_Taken);

   function RBC_SR_Distance return EVC_Odometry.Virtual_T is
     (SR_Auth.Distance);

   function In_SR_List (Id : EVC_Balise_Groups.Identity_T) return Boolean
   is (SR_Auth.List_Known
       and then (for some I in 1 .. SR_Auth.List_N =>
                   SR_Auth.List (I) = Id));

   function Groups_Passed_Listed return Boolean is (Passed_Listed);

   function Group_Passed_Unlisted return Boolean is (Passed_Unlisted);

   function Trip_Exit_Recognised return Boolean is (Exit_Recognised);

   function Trip_Exit_Acknowledged return Boolean is (Exit_Acknowledged);

   function SH_Waiting return Boolean is (SH_Req.Pending);
   function SH_Answer return Natural is (SH_Req.Answer);
   function SH_List_Given return Boolean is (SH_Req.List_Known);
   function SH_List_Count return Natural is (SH_Req.List_N);
   function SH_List_Item (I : Positive) return EVC_Balise_Groups.Identity_T
   is (SH_Req.List (I));
   function SH_Request_Failed return Boolean is (SH_Req.Failed);
   function SH_Requests_Sent return Natural is (SH_Req.Count);
   function SH_Request_Stamp return T_TRAIN_T is (SH_Req.Stamp);
   function Status_Entry return Natural is (Status_Now);

   use type EVC_Radio_Acceptance.Verdict_T;

   --  4.8.1.3.1: the last message carries a level transition order
   --  (packet 41 or 46)
   function Order_In_Last return Boolean is
     (for some I in 1 .. EVC_Received.Last_Packet_Count =>
        EVC_Received.Last_Packet_Kind (I)
          in ETCS_Catalogue.Track_P41 | ETCS_Catalogue.Track_P46)
     with Global => EVC_Received.Store;

   --  the last message carries a packet of the kind P
   function In_Last (P : ETCS_Catalogue.Packet_Kind_T) return Boolean is
     (for some I in 1 .. EVC_Received.Last_Packet_Count =>
        ETCS_Catalogue."=" (EVC_Received.Last_Packet_Kind (I), P))
     with Global => EVC_Received.Store;

   --  5.17.2.2 D5: the last message carries a track description, the
   --  SSP and the gradient (3.7.1.1 b), c), 3.7.3.1)
   function Track_In_Last return Boolean is
     (In_Last (ETCS_Catalogue.Track_P27)
      and then In_Last (ETCS_Catalogue.Track_P21))
     with Global => EVC_Received.Store;

   --  4.8.3, From RBC: R [2] outside level 2, A in level 2, for the
   --  packets a general message hands to their own units: linking (5,
   --  EVC_Position.Take_Radio_Linking), plain and fixed text (73, 74,
   --  EVC_Text_Messages.Take_Radio), geographical position (79,
   --  EVC_Position.Take_Radio_Geo)
   function Own_Unit_Row (P : ETCS_Catalogue.Packet_Kind_T) return Boolean
   is (P in ETCS_Catalogue.Track_P5 | ETCS_Catalogue.Track_P73
          | ETCS_Catalogue.Track_P74 | ETCS_Catalogue.Track_P79);

   --  4.8.3 [2] for the packets of the last message, a general message:
   --  one of them stored by the first filter of its row (Level_2_Row, or
   --  a row of the units' own packets)
   function Holds_Level_2_Part return Boolean is
     (EVC_Received.Last_Kind = ETCS_Message_Catalogue.Track_M24
      and then (for some I in 1 .. EVC_Received.Last_Packet_Count =>
                  EVC_Radio_Acceptance.Packet_Filter
                    (EVC_Received.Last_Packet_Kind (I),
                     Buffer.Context.Level_Valid, Buffer.Context.Level,
                     Buffer.Context.L2_Announced, Order_In_Last)
                  = EVC_Radio_Acceptance.Stored
                  or else (Own_Unit_Row (EVC_Received.Last_Packet_Kind (I))
                           and then not (Buffer.Context.Level_Valid
                                         and then Buffer.Context.Level = L2)
                           and then (Buffer.Context.L2_Announced
                                     or else Order_In_Last))))
     with Global => (Buffer.State, EVC_Received.Store);

   function To_Buffer return Boolean is
     (Buffer.Judge (EVC_Received.Last_Kind) = EVC_Radio_Acceptance.Stored);

   function Transition_Order_Rejected (S : EVC_Radio.Session_T)
     return Boolean is
     (EVC_Radio_Acceptance.Packet_Rejected
        (ETCS_Catalogue.Track_P131,
         TD_Unacked (EVC_Radio.Session_Ref_T (S)),
         Buffer.Context.Consist_Unacked));

   procedure Keep_Level_2_Part (S    : EVC_Radio.Session_T;
                                Data : EVC_Bytes.Byte_Array) is
   begin
      if Holds_Level_2_Part then
         Buffer.Store (S, Data, Part => True,
                       MA => In_Last (ETCS_Catalogue.Track_P15),
                       Track => Track_In_Last);
      end if;
   end Keep_Level_2_Part;

   function Released_Part return Boolean is (Buffer.Oldest_Part);

   procedure Store_Message (S         : EVC_Radio.Session_T;
                            Data      : EVC_Bytes.Byte_Array;
                            Accepting : Boolean := False)
   is
      Kind : constant ETCS_Message_Catalogue.Message_Kind_T :=
        EVC_Received.Last_Kind;
   begin
      --  4.8.2.1 c) exception 2: rejected, not held, at the
      --  reception; a request to shorten the MA so rejected is not
      --  answered (3.8.6.1 c: Judge_Shortening).
      --  The RBC transition order and the LSSMA toggle order of the
      --  exception are packets: rejected at the release (Take_Radio)
      if Accepting
        and then Kind in ETCS_Message_Catalogue.Track_M9
                       | ETCS_Message_Catalogue.Track_M18
      then
         Count (Rejected_N);
         if Kind = ETCS_Message_Catalogue.Track_M9 then
            Shortening.Pending := True;
            Shortening.Refused := True;
            Shortening.Session := S;
            Shortening.Stamp :=
              T_TRAIN_T (EVC_Received.Last_Value (T_TRAIN) mod 2**32);
         end if;
         return;
      end if;
      Buffer.Store (S, Data, Accepting,
                    MA => In_Last (ETCS_Catalogue.Track_P15),
                    Track => Track_In_Last);
   end Store_Message;

   function Buffered_MA_Stored return Boolean is
     (Buffer.MA_And_Track_Stored);

   function Buffered return Natural is (Buffer.Buffered);

   function Has_Released return Boolean is (Buffer.Has_Released);

   function Released_Accepting return Boolean is (Buffer.Oldest_Accepting);

   procedure Release_At_Transition is
   begin
      Buffer.Release_At_Transition;
   end Release_At_Transition;

   procedure Stamp_Buffered (Now_Ms : Unsigned_64) is
   begin
      Buffer.Stamp_Received (Now_Ms);
   end Stamp_Buffered;

   function Oldest_Buffered_Ms return Unsigned_64 is (Buffer.Oldest_Ms);

   procedure Delete_Oldest_Buffered is
   begin
      Buffer.Delete_Oldest;
   end Delete_Oldest_Buffered;

   procedure Delete_Transition_Information is
   begin
      Buffer.Delete_Held;
   end Delete_Transition_Information;

   procedure Take_Released (S    : out EVC_Radio.Session_T;
                            Data : in out EVC_Bytes.Byte_Array;
                            Last : out Natural) is
   begin
      Buffer.Take_Released (S, Data, Last);
   end Take_Released;

   procedure Override_Selected is
   begin
      SR_Auth.Given := False;
      SR_Auth.Distance := (others => <>);
   end Override_Selected;

   function Shortenings_Granted return Natural is (Shortening.Granted)
     with Refined_Global => Shortening;
   function Shortenings_Rejected return Natural is (Shortening.Rejected)
     with Refined_Global => Shortening;

   procedure Clear is
   begin
      Buffer.Clear;
      Messages := 0;
      Rejected_N := 0;
      Held := (others => False);
      Stop_Received := False;
      Mode_Changes := 0;
      Cycles := 0;
      Radio_MAs := 0;
      Params := (others => <>);
      Params_Level := L0;
      Params_Seen := False;
      Inhibition := (others => <>);
      Reasons := 0;
      Request_Due := False;
      Request_Sent := False;
      TAF_Request := False;
      TAF_Group := (others => <>);
      Last_Request_Ms := 0;
      SR_Authorised := False;
      Requests := 0;
      Start_Reason := False;
      Deleted_Reason := False;
      Shortening := (others => <>);
      Emergency := (others => <>);
      SR_Auth := (others => <>);
      SR_Taken := 0;
      Passed_Listed := False;
      Passed_Unlisted := False;
      Mode_Now := M_NP;
      Exit_Recognised := False;
      Exit_Acknowledged := False;
      SH_Req := (others => <>);
      SM_Auth := (others => <>);
      Status_Now := 0;
      TAF := (others => <>);
      EVC_Radio_Info.Clear;
   end Clear;

   --  The messages received

   function SM_Taken return Boolean is (SM_Auth.Taken)
     with Refined_Global => SM_Auth;

   function SM_Opposite return Boolean is (SM_Auth.Opposite)
     with Refined_Global => SM_Auth;

   function SM_Slot return EVC_Radio_Info.Count_T is (SM_Auth.Slot)
     with Refined_Global => SM_Auth;

   function SM_Speed_Code return Natural is (SM_Auth.V_SM)
     with Refined_Global => SM_Auth;

   --  The fields of the header of the last message received (8.4.4.6.1)
   function LRBG_Of_Last return EVC_Balise_Groups.Identity_T is
     ((NID_C  => NID_C_T (EVC_Received.Last_Value (NID_C) mod 1024),
       NID_BG => NID_BG_T (EVC_Received.Last_Value (NID_BG) mod 16384)))
     with Global => EVC_Received.Store;

   function Stamp_Of_Last return T_TRAIN_T is
     (T_TRAIN_T (EVC_Received.Last_Value (T_TRAIN) mod 2**32))
     with Global => EVC_Received.Store;

   --  D_REF of message 33 (7.5.1.17), with its Q_SCALE: the distance
   --  from the LRBG to the shifted location reference, signed along the
   --  nominal direction of the LRBG; Valid False for a spare Q_SCALE
   procedure Shift_Of_Last (Shift : out Dist_T; Valid : out Boolean)
     with Global => EVC_Received.Store
   is
      Scale : constant Natural :=
        Natural (EVC_Received.Last_Value (Q_SCALE) mod 4);
      Ref   : constant D_REF_T :=
        To_D_REF (EVC_Received.Last_Value (D_REF) mod 65536);
   begin
      Shift := 0;
      Valid := Scale <= 2;
      if Valid then
         Shift := Scaled (Natural (abs Integer (Ref)), Scale);
         if Ref < 0 then
            Shift := -Shift;
         end if;
      end if;
   end Shift_Of_Last;

   --  3.8.5, 3.8.4.2.1 a), 3.8.4.3.1 a), 3.6.2.2.2 c): the MA of message
   --  3 or 33 (Shifted: 33, its location reference shifted by D_REF), to
   --  the stores through EVC_Radio_Info: referred to the LRBG it
   --  names (an LRBG the on-board does not know leaves no origin, and
   --  the stored information rejects the MA), its timers started at
   --  the time stamp of the message; Action: how the stored information
   --  takes it (Shortening: message 9, 3.8.6); Reversed: for the train
   --  orientation after the shift of a Supervised Manoeuvre
   --  authorisation in the opposite direction (4.4.21.1.7); Part: a set
   --  of information released from the transition buffer (Take_Message);
   --  TD_Unacked, SCL_Unacked: 4.8.3 [3] and [17] in the context of the
   --  message, for the stored information's verdict per packet
   --  (EVC_Radio_Acceptance.Packet_Rejected)
   procedure Take_Stored_Information
     (Shifted     : Boolean;
      Now_Ms      : EVC_Radio.Time_Ms_T;
      Action      : EVC_Radio_Info.Action_T := EVC_Radio_Info.Packets;
      Accepting   : Boolean := False;
      Reversed    : Boolean := False;
      Part        : Boolean := False;
      TD_Unacked  : Boolean := False;
      SCL_Unacked : Boolean := False;
      From_RIU    : Boolean := False)
     with Global => (Input  => (EVC_Received.Store, EVC_Position.State,
                                EVC_Odometry.State, Emergency),
                     In_Out => (EVC_Origins.State, EVC_Radio_Info.State))
   is
      Sl    : EVC_Radio_Info.Slot_T;
      Shift : Dist_T := 0;
      Valid : Boolean := True;
   begin
      if Shifted then
         Shift_Of_Last (Shift, Valid);
      end if;
      if Valid then
         EVC_Position.Radio_Origin
           (LRBG_Of_Last, Shifted, Shift, Sl.Origin, Sl.G, Sl.T, Sl.S,
            Reversed);
      end if;
      Sl.Start_Ms := EVC_Radio.Time_Of_Stamp (Stamp_Of_Last, Now_Ms);
      Sl.Action := Action;
      Sl.From_Accepting := Accepting;
      Sl.Level_2_Part := Part;
      Sl.Train_Data_Unacked := TD_Unacked;
      Sl.Consist_Unacked := SCL_Unacked;
      Sl.Old_Level_Coding := EVC_Received.Last_Old_Level_Coding;
      Sl.X1_Sender := EVC_Received.Last_Version in 16 .. 17;
      Sl.From_RIU := From_RIU;
      Sl.Stamp := Stamp_Of_Last;
      --  3.10.2.4: no MA while an emergency stop is not revoked
      Sl.MA_Allowed := not Any_Stop;
      --  3.10.2.2: the stop location of message 15 from the shifted
      --  location reference, for the direction of Q_DIR (one the train
      --  is not running in leaves no origin: rejected, a decision)
      if Action = EVC_Radio_Info.Conditional_Stop then
         Sl.Stop_D := Scaled
           (Natural (EVC_Received.Last_Value (D_EMERGENCYSTOP) mod 32768),
            Natural (EVC_Received.Last_Value (Q_SCALE) mod 4) mod 3);
         if not EVC_Position.Valid_For
                  (Q_DIR_T (EVC_Received.Last_Value (Q_DIR) mod 4),
                   Sl.G, Sl.T)
         then
            Sl.Origin := 0;
         end if;
      end if;
      EVC_Radio_Info.Put_Last (Sl);
   end Take_Stored_Information;

   --  4.9.1.3: entering level 1 deletes the MA request parameters; the
   --  valid level Level compared with the latest one seen, so that
   --  parameters taken once level 1 is entered are kept
   --  @req 4.9.1.3
   procedure Note_Level (Valid : Boolean; Level : Level_T)
     with Global => (In_Out => (Params, Params_Level, Params_Seen))
   is
   begin
      if Valid then
         if Params_Seen and then Params_Level /= L1 and then Level = L1
         then
            Params := (others => <>);
         end if;
         Params_Level := Level;
         Params_Seen := True;
      end if;
   end Note_Level;

   --  3.8.2.1.2, 3.8.2.1.4: packet 57 of the last message, the new MA
   --  request parameters; C, the message's context: a level 1 entered
   --  before the message is judged first (Note_Level). 3.6.3.1.3: only
   --  a packet valid for the train orientation relative to the LRBG of
   --  the message (its Q_DIR, 7.5.1.103) is taken, the packet alone
   --  ignored otherwise ("other information shall be ignored": the rest
   --  of the message is judged by its own packets); with the
   --  orientation not known it is taken (EVC_Position.Radio_Valid_For)
   --  @req 3.8.2.1.4, 3.6.3.1.3
   procedure Take_Parameters (C : EVC_Radio_Acceptance.Context_T)
     with Global => (Input  => (EVC_Received.Store, EVC_Position.State),
                     In_Out => (Params, Params_Level, Params_Seen))
   is
      pragma Warnings
        (GNATprove, Off, """R"" is set by ""Decode"" but not used after*",
         Reason => "the reader of one packet is not used after it");
      R  : ETCS_Bits.Reader (ETCS_Bits.Max_Bytes);
      P  : ETCS_Track_Packets.P57.Packet_T;
      OK : Boolean;
   begin
      Note_Level (C.Level_Valid, C.Level);
      for I in 1 .. EVC_Received.Last_Packet_Count loop
         pragma Loop_Invariant (True);
         if EVC_Received.Last_Packet_Kind (I) = ETCS_Catalogue.Track_P57
         then
            EVC_Received.Open_Message_Packet (I, R);
            ETCS_Track_Packets.P57.Decode (R, P, OK);
            if OK
              and then EVC_Position.Radio_Valid_For (LRBG_Of_Last, P.Q_DIR)
            then
               Params := (Known         => True,
                          T_MAR         => P.T_MAR,
                          T_TIMEOUTRQST => P.T_TIMEOUTRQST,
                          T_CYCRQST     => P.T_CYCRQST);
            end if;
         end if;
      end loop;
   end Take_Parameters;

   --  3.11.5.13: packet 64 of the last message of the session S stores
   --  the inhibition, effective for the balise groups read from this
   --  cycle (EVC_Radio_Info.TSR_Inhibited); 4.8.3, From RBC: A in level
   --  2, R [2] in the others (C, the context of the message's verdict).
   --  3.6.3.1.3: only a packet valid for the train orientation relative
   --  to the LRBG of the message (its Q_DIR, 7.5.1.103) is taken, as
   --  packet 45 of EVC_Sessions.Network.Take_Radio_Order; with the
   --  orientation not known it is taken (EVC_Position.Radio_Valid_For)
   --  @req 3.11.5.13, 7.4.2.16.1
   procedure Take_Inhibition (S : EVC_Radio.Session_T;
                              C : EVC_Radio_Acceptance.Context_T)
     with Global => (Input  => (EVC_Received.Store, EVC_Position.State),
                     In_Out => (Inhibition, EVC_Radio_Info.State))
   is
      pragma Warnings
        (GNATprove, Off, """R"" is set by ""Decode"" but not used after*",
         Reason => "the reader of one packet is not used after it");
      R  : ETCS_Bits.Reader (ETCS_Bits.Max_Bytes);
      P  : ETCS_Track_Packets.P64.Packet_T;
      OK : Boolean;
   begin
      if not (C.Level_Valid and then C.Level = L2) then
         return;
      end if;
      for I in 1 .. EVC_Received.Last_Packet_Count loop
         pragma Loop_Invariant (True);
         if EVC_Received.Last_Packet_Kind (I) = ETCS_Catalogue.Track_P64
         then
            EVC_Received.Open_Message_Packet (I, R);
            ETCS_Track_Packets.P64.Decode (R, P, OK);
            if OK
              and then EVC_Position.Radio_Valid_For (LRBG_Of_Last, P.Q_DIR)
            then
               Inhibition := (On => True, Session => S);
               EVC_Radio_Info.Set_TSR_Inhibited (True);
            end if;
         end if;
      end loop;
   end Take_Inhibition;

   --  4.4.11.1.3 c), 4.4.11.1.6.6: packet 63 of the last message, the
   --  list of expected balise groups in SR (7.4.2.16), replacing the
   --  stored one; an empty list lets no group pass. A group's country is
   --  the one of the item before it, the first the LRBG's of the message
   --  (Q_NEWCOUNTRY 0). 3.6.3.1.3: taken only when valid for the train
   --  orientation relative to the LRBG of the message (its Q_DIR), as
   --  packet 57 of Take_Parameters; the packet alone ignored otherwise,
   --  the authorisation of the message then without a list
   --  @req 4.4.11.1.3 c), 3.6.3.1.3
   procedure Take_SR_List
     with Global => (Input  => (EVC_Received.Store, EVC_Position.State),
                     In_Out => SR_Auth)
   is
      pragma Warnings
        (GNATprove, Off, """R"" is set by ""Decode"" but not used after*",
         Reason => "the reader of one packet is not used after it");
      R  : ETCS_Bits.Reader (ETCS_Bits.Max_Bytes);
      P  : ETCS_Track_Packets.P63.Packet_T;
      OK : Boolean;
      C  : NID_C_T;
   begin
      for I in 1 .. EVC_Received.Last_Packet_Count loop
         pragma Loop_Invariant (True);
         if EVC_Received.Last_Packet_Kind (I) = ETCS_Catalogue.Track_P63
         then
            EVC_Received.Open_Message_Packet (I, R);
            ETCS_Track_Packets.P63.Decode (R, P, OK);
            if OK
              and then EVC_Position.Radio_Valid_For (LRBG_Of_Last, P.Q_DIR)
            then
               C := LRBG_Of_Last.NID_C;
               SR_Auth.List_Known := True;
               SR_Auth.List_N := 0;
               SR_Auth.List := (others => (others => <>));
               for J in 1 .. Natural'Min (Natural (P.N_ITER), Max_SR_List)
               loop
                  pragma Loop_Invariant (SR_Auth.List_N < J);
                  if P.Q_NEWCOUNTRY_List (J).Has_NID_C then
                     C := P.Q_NEWCOUNTRY_List (J).NID_C;
                  end if;
                  SR_Auth.List_N := SR_Auth.List_N + 1;
                  SR_Auth.List (SR_Auth.List_N) :=
                    (NID_C  => C,
                     NID_BG => P.Q_NEWCOUNTRY_List (J).NID_BG);
               end loop;
            end if;
         end if;
      end loop;
   end Take_SR_List;

   --  4.4.11.1.6.2, 4.4.11.1.6.4 b), 4.4.11.1.3.1 b), 4.4.11.1.6.6:
   --  message 2, the SR authorisation. Its SR distance applies (Given),
   --  supervised from its reception along the train orientation
   --  (D_SR_Infinite: no distance); its list of expected balise groups
   --  replaces the stored one, a message without packet 63 deletes it.
   --  A spare Q_SCALE: the message is not taken. That it authorises SR
   --  (3.8.2.3.2 b, the proposal of SR) is SR_Authorised
   --  @req 4.4.11.1.6.4 b), 4.4.11.1.6.6
   procedure Take_SR_Authorisation
     with Global => (Input  => (EVC_Received.Store, EVC_Position.State,
                                EVC_Odometry.State),
                     In_Out => (SR_Auth, SR_Taken))
   is
      Scale : constant Natural :=
        Natural (EVC_Received.Last_Value (Q_SCALE) mod 4);
      D     : constant D_SR_T :=
        To_D_SR (EVC_Received.Last_Value (D_SR) mod 32768);
   begin
      if Scale <= 2 then
         SR_Auth.Given := True;
         if SR_Taken < Natural'Last then
            SR_Taken := SR_Taken + 1;
         end if;
         SR_Auth.Distance := (others => <>);
         if D /= D_SR_Infinite then
            SR_Auth.Distance := EVC_Odometry.Start_Virtual
              (Scaled (Natural (D), Scale), EVC_Position.Orientation);
         end if;
         SR_Auth.List_Known := False;
         SR_Auth.List_N := 0;
         Take_SR_List;
      end if;
   end Take_SR_Authorisation;

   --  5.6.2.2 S050, A050: packet 49 of message 28, the list of balise
   --  groups for the SH area (7.4.2.12), its countries as in Take_SR_List
   procedure Take_SH_List
     with Global => (Input => EVC_Received.Store, In_Out => SH_Req)
   is
      pragma Warnings
        (GNATprove, Off, """R"" is set by ""Decode"" but not used after*",
         Reason => "the reader of one packet is not used after it");
      R  : ETCS_Bits.Reader (ETCS_Bits.Max_Bytes);
      P  : ETCS_Track_Packets.P49.Packet_T;
      OK : Boolean;
      C  : NID_C_T;
   begin
      for I in 1 .. EVC_Received.Last_Packet_Count loop
         pragma Loop_Invariant (True);
         if EVC_Received.Last_Packet_Kind (I) = ETCS_Catalogue.Track_P49
         then
            EVC_Received.Open_Message_Packet (I, R);
            ETCS_Track_Packets.P49.Decode (R, P, OK);
            if OK then
               C := LRBG_Of_Last.NID_C;
               SH_Req.List_Known := True;
               SH_Req.List_N := 0;
               SH_Req.List := (others => (others => <>));
               for J in 1 .. Natural'Min (Natural (P.N_ITER), 31) loop
                  pragma Loop_Invariant (SH_Req.List_N < J);
                  if P.Q_NEWCOUNTRY_List (J).Has_NID_C then
                     C := P.Q_NEWCOUNTRY_List (J).NID_C;
                  end if;
                  SH_Req.List_N := SH_Req.List_N + 1;
                  SH_Req.List (SH_Req.List_N) :=
                    (NID_C  => C,
                     NID_BG => P.Q_NEWCOUNTRY_List (J).NID_BG);
               end loop;
            end if;
         end if;
      end loop;
   end Take_SH_List;

   --  5.6.2.2 S050, E090, E215: message 27 (SH refused) or 28 (SH
   --  authorised) answering the last request for shunting sent (4.8.4
   --  [14]: its second T_TRAIN is the time stamp of that request; any
   --  other answer, or one without a request pending, is not taken).
   --  28: the grant of the cycle ([6], Evaluate) with its list of balise
   --  groups for the SH area (none without packet 49); 27: the driver is
   --  told (A220, DMI system status "SH refused")
   --  @req 4.8.4.2 Table-footnote [14]
   procedure Take_SH_Answer (Granted : Boolean)
     with Global => (Input  => EVC_Received.Store,
                     In_Out => (SH_Req, Status_Now))
   is
   begin
      if SH_Req.Pending and then SH_Req.Sent
        and then EVC_Received.Last_Field (7) = Unsigned_64 (SH_Req.Stamp)
      then
         SH_Req.Pending := False;
         SH_Req.Due := False;
         SH_Req.Granted := Granted;
         SH_Req.Answer := (if Granted then 1 else 0);
         SH_Req.List_Known := False;
         SH_Req.List_N := 0;
         if Granted then
            Take_SH_List;
         else
            Status_Now := EVC_DMI_Port.SS_SH_Refused;
         end if;
      end if;
   end Take_SH_Answer;

   --  3.10: the emergency messages. 15: to EVC_Radio_Info with its stop
   --  location, judged by the stored information of the cycle (3.10.2.2)
   --  and acknowledged in Evaluate; 16: accepted, the train tripped by
   --  [20] (3.10.2.3), acknowledged with Q_EMERGENCYSTOP 2; 18: the stop
   --  of its NID_EM revoked (3.10.3.3: the others stay), acknowledged by
   --  the general acknowledgement of 3.16.3.5 (M_ACK, the session half)
   --  @req 3.10.1.3.1, 3.10.3.3
   procedure Take_Emergency (S      : EVC_Radio.Session_T;
                             Kind   : ETCS_Message_Catalogue.Message_Kind_T;
                             Now_Ms : EVC_Radio.Time_Ms_T)
     with Global => (Input  => (EVC_Received.Store, EVC_Position.State,
                                EVC_Odometry.State),
                     In_Out => (Emergency, EVC_Origins.State,
                                EVC_Radio_Info.State))
   is
      NID : constant NID_EM_T :=
        NID_EM_T (EVC_Received.Last_Value (NID_EM) mod 16);
      N   : constant EVC_Radio_Info.Count_T := EVC_Radio_Info.Count;
   begin
      if Kind = ETCS_Message_Catalogue.Track_M15 then
         Take_Stored_Information
           (True, Now_Ms, EVC_Radio_Info.Conditional_Stop);
         if EVC_Radio_Info.Count > N then
            Emergency.Slot_EM (EVC_Radio_Info.Count) :=
              (NID => NID, Q => 0, Session => S);
         end if;
      elsif Kind = ETCS_Message_Catalogue.Track_M16 then
         Emergency.Stops (NID) := Unconditional;
         Emergency.Uncond_New := True;
         Owe_Ack ((NID => NID, Q => 2, Session => S));
      else
         Emergency.Stops (NID) := No_Stop;
      end if;
   end Take_Emergency;

   --  3.15.5.2, 3.15.5.6: message 34 referred to the LRBG of the
   --  on-board (decision: one referred to another group is ignored), the
   --  display from D_REF + D_TAFDISPLAY to that plus L_TAFDISPLAY ahead of
   --  the location reference, along the orientation; a new request
   --  replaces the one stored
   --  a bound of the distances of a request (1000 km, beyond any
   --  D_TAFDISPLAY or L_TAFDISPLAY: 32767 x 10 m)
   TAF_Cap : constant := 100_000_000;

   --  @req 3.15.5.2, 3.15.5.6, 4.4.11.1.9, 4.4.12.1.5
   procedure Take_TAF (S : EVC_Radio.Session_T)
     with Global => (Input  => (EVC_Received.Store, EVC_Position.State,
                                EVC_Odometry.State),
                     In_Out => TAF)
   is
      Scale : constant Natural :=
        Natural (EVC_Received.Last_Value (Q_SCALE) mod 4);
      LRBG  : constant EVC_Balise_Groups.Identity_T := LRBG_Of_Last;
      Shift : Dist_T;
      Valid : Boolean;
      Front : constant Dist_T := EVC_Position.Estimated_Front;
      Ahead   : Dist_T;
      Begin_D : Dist_T;
      Length  : Dist_T;
   begin
      Shift_Of_Last (Shift, Valid);
      if Scale > 2 or else not Valid
        or else not EVC_Position.LRBG.Valid
        or else EVC_Position.LRBG.Id /= LRBG
        or else abs Shift > TAF_Cap or else abs Front > TAF_Cap
      then
         return;
      end if;
      Begin_D := Shift + Cm_T'Min
        (TAF_Cap, Scaled (Natural (EVC_Received.Last_Value (D_TAFDISPLAY)
                                   mod 32768), Scale));
      Length := Cm_T'Min
        (TAF_Cap, Scaled (Natural (EVC_Received.Last_Value (L_TAFDISPLAY)
                                   mod 32768), Scale));
      Ahead := (if Begin_D > Front then Begin_D - Front else 0);
      Begin_D := Front + Ahead;
      TAF := (Stored  => True,
              Begin_V => EVC_Odometry.Start_Virtual
                           (Ahead, EVC_Position.Orientation),
              End_V   => EVC_Odometry.Start_Virtual
                           (Ahead + Length, EVC_Position.Orientation),
              On_LRBG => True,
              Ref     => LRBG,
              Begin_D => Begin_D,
              End_D   => Begin_D + Length,
              Shown   => False,
              Begun   => False,
              Due     => False,
              Session => S,
              Granted => TAF.Granted);
   end Take_TAF;

   --  5.21.2.2 A075: the direction of the MA of the last message, the
   --  Q_DIR of its packet 15 (a packet field, which Last_Value does not
   --  read); 2 ("both") without one
   function MA_Q_DIR return Q_DIR_T
     with Global => EVC_Received.Store
   is
      pragma Warnings
        (GNATprove, Off, """R"" is set by ""Decode"" but not used after*",
         Reason => "the reader of one packet is not used after it");
      R  : ETCS_Bits.Reader (ETCS_Bits.Max_Bytes);
      P  : ETCS_Track_Packets.P15.Packet_T;
      OK : Boolean;
   begin
      for I in 1 .. EVC_Received.Last_Packet_Count loop
         pragma Loop_Invariant (True);
         if EVC_Received.Last_Packet_Kind (I) = ETCS_Catalogue.Track_P15
         then
            EVC_Received.Open_Message_Packet (I, R);
            ETCS_Track_Packets.P15.Decode (R, P, OK);
            if OK then
               return Q_DIR_T (P.Q_DIR mod 4);
            end if;
         end if;
      end loop;
      return 2;
   end MA_Q_DIR;

   --  5.21.2.2 E115, 4.6.3 [81]: message 4 (8.7.2.1), the answer to the
   --  request for Supervised Manoeuvre (matched by EVC_Sessions, 4.8.4
   --  [14]): its MA, gradient and SSP to the stores as those of message 33
   --  (referred to the LRBG shifted by D_REF), V_SM kept, [81] for the
   --  next cycle once its MA is stored (Evaluate, 4.8.3 [4]); none while
   --  an emergency stop is accepted and not revoked (4.8.3, the row of
   --  the SM authorisation, [5])
   --  @req 5.21.2.2 D080, 5.21.2.2 A050, 3.6.3.1.3.2
   --  @req 4.8.3.1.1 Table-footnote [5]
   procedure Take_SM_Authorisation (Now_Ms    : EVC_Radio.Time_Ms_T;
                                    Accepting : Boolean)
     with Global => (Input  => (EVC_Received.Store, EVC_Position.State,
                                EVC_Odometry.State, Emergency),
                     In_Out => (EVC_Origins.State, EVC_Radio_Info.State),
                     Output => SM_Auth),
          Post   => SM_Speed_Code
                    = Natural (EVC_Received.Last_Value (V_SM) mod 128)
   is
      Q : constant Q_DIR_T := MA_Q_DIR;
      N : constant EVC_Radio_Info.Count_T := EVC_Radio_Info.Count;
   begin
      --  A075: the direction of the MA (packet 15, the first Q_DIR of
      --  the message) is for the train only when turned
      SM_Auth.Opposite :=
        Q <= 1
        and then not EVC_Position.Radio_Valid_For (LRBG_Of_Last, Q)
        and then EVC_Position.Radio_Valid_For (LRBG_Of_Last, 1 - Q);
      --  4.8.3 [5], 3.10.2.4: rejected while an emergency stop is
      --  accepted and not revoked (its packet 15 by the slot's MA_Allowed);
      --  in the opposite direction rejected whole (3.6.3.1.3; decision
      --  of the user, 2026-12-10: nothing of it taken)
      SM_Auth.Taken := not Any_Stop;
      if SM_Auth.Taken or else not SM_Auth.Opposite then
         Take_Stored_Information (True, Now_Ms, Accepting => Accepting,
                                  Reversed => SM_Auth.Opposite);
      end if;
      SM_Auth.Slot :=
        (if EVC_Radio_Info.Count > N then EVC_Radio_Info.Count else 0);
      SM_Auth.V_SM :=
        Natural (EVC_Received.Last_Value (V_SM) mod 128);
   end Take_SM_Authorisation;

   --  A general message (24): one of its packets is taken through the
   --  stored information in the context C (Take_Message), the message
   --  put there for it; the stored information judges each packet again
   --  (4.8.3 [3] and [17] per packet, EVC_Radio_Acceptance.Packet_Rejected,
   --  so a packet of a row with [3] or [17] does not go along with a
   --  packet taken)
   function General_Taken (C : EVC_Radio_Acceptance.Context_T)
     return Boolean is
     (for some I in 1 .. EVC_Received.Last_Packet_Count =>
        not EVC_Radio_Acceptance.Packet_Rejected
              (EVC_Received.Last_Packet_Kind (I), C.Train_Data_Unacked,
               C.Consist_Unacked)
        and then
        (EVC_Received.Last_Packet_Kind (I)
            in ETCS_Catalogue.Track_P73
               | ETCS_Catalogue.Track_P74
               | ETCS_Catalogue.Track_P79
               | ETCS_Catalogue.Track_P41
               | ETCS_Catalogue.Track_P46
               | ETCS_Catalogue.Track_P64
               | ETCS_Catalogue.Track_P67
               | ETCS_Catalogue.Track_P71
               | ETCS_Catalogue.Track_P5
          or else (EVC_Received.Last_Packet_Kind (I)
                     in ETCS_Catalogue.Track_P21
                      | ETCS_Catalogue.Track_P27
                      | ETCS_Catalogue.Track_P39
                      | ETCS_Catalogue.Track_P40
                      | ETCS_Catalogue.Track_P65
                      | ETCS_Catalogue.Track_P66
                      | ETCS_Catalogue.Track_P68
                      | ETCS_Catalogue.Track_P69
                      | ETCS_Catalogue.Track_P70
                      | ETCS_Catalogue.Track_P88
                      | ETCS_Catalogue.Track_P180)
          or else (EVC_Received.Last_Packet_Kind (I)
                     in ETCS_Catalogue.Track_P51
                      | ETCS_Catalogue.Track_P52
                   and then EVC_Radio_Acceptance.Level_2_Track_Filter
                              (C) = EVC_Radio_Acceptance.Accepted)))
     with Global => EVC_Received.Store;

   procedure Take_Message (S         : EVC_Radio.Session_T;
                           Now_Ms    : EVC_Radio.Time_Ms_T;
                           Accepting : Boolean := False;
                           Part      : Boolean := False)
   is
      Kind : constant ETCS_Message_Catalogue.Message_Kind_T :=
        EVC_Received.Last_Kind;
      C    : EVC_Radio_Acceptance.Context_T := Buffer.Context;
   begin
      Count (Messages);
      --  4.8: the context of the last cycle, with what this cycle's
      --  messages changed (the mode, message 6)
      C.Mode := Mode_Now;
      C.Trip_Exit_Known := Exit_Recognised;
      --  4.8.3 [3] by the RBC of the message's session
      C.Train_Data_Unacked :=
        TD_Unacked (EVC_Radio.Session_Ref_T (S));
      if EVC_Radio_Acceptance.Verdict
           (EVC_Radio_Acceptance.Info_Of (Kind), C)
         /= EVC_Radio_Acceptance.Accepted
      then
         Count (Rejected_N);
         --  3.8.6.1 c): a request 4.8 rejects is not answered
         --  (Judge_Shortening); counted as refused
         if Kind = ETCS_Message_Catalogue.Track_M9 then
            Shortening.Pending := True;
            Shortening.Refused := True;
            Shortening.Session := S;
            Shortening.Stamp := Stamp_Of_Last;
         end if;
         return;
      end if;
      Take_Parameters (C);
      Take_Inhibition (S, C);
      if Kind = ETCS_Message_Catalogue.Track_M6 then
         --  5.11.2.2 S120, E125: in PT (4.8.4: rejected in other modes),
         --  4.8.4 [1]: the recognition the session half judged by the
         --  time stamps (one recognition for both halves)
         --  decision: any message 6 in PT acknowledges the PT report
         --  (A115, S120); the time stamp of [1] judges only what the
         --  recognition lets in (MA, track description, SM authorisation)
         if Mode_Now = M_PT then
            Exit_Recognised :=
              Exit_Recognised or else EVC_Radio.Trip_Exit_Recognised;
            Exit_Acknowledged := True;
         end if;
      elsif Kind in ETCS_Message_Catalogue.Track_M2
                  | ETCS_Message_Catalogue.Track_M27
                  | ETCS_Message_Catalogue.Track_M28
                  | ETCS_Message_Catalogue.Track_M3
                  | ETCS_Message_Catalogue.Track_M33
                  | ETCS_Message_Catalogue.Track_M9
                  | ETCS_Message_Catalogue.Track_M4
        and then not Authorisation_Allowed
      then
         null;
      elsif Kind = ETCS_Message_Catalogue.Track_M2 then
         SR_Authorised := True;
         Take_SR_Authorisation;
      elsif Kind in ETCS_Message_Catalogue.Track_M27
                  | ETCS_Message_Catalogue.Track_M28
      then
         Take_SH_Answer (Kind = ETCS_Message_Catalogue.Track_M28);
      elsif Kind = ETCS_Message_Catalogue.Track_M3 then
         --  4.8.2.1 c) exception 2: the RBC transition order of
         --  the Accepting RBC's message rejected by Take_Radio
         Take_Stored_Information (False, Now_Ms, Accepting => Accepting,
                                  TD_Unacked  => C.Train_Data_Unacked,
                                  SCL_Unacked => C.Consist_Unacked);
      elsif Kind = ETCS_Message_Catalogue.Track_M33 then
         Take_Stored_Information (True, Now_Ms, Accepting => Accepting,
                                  TD_Unacked  => C.Train_Data_Unacked,
                                  SCL_Unacked => C.Consist_Unacked);
      elsif Kind = ETCS_Message_Catalogue.Track_M4 then
         Take_SM_Authorisation (Now_Ms, Accepting);
      elsif Kind = ETCS_Message_Catalogue.Track_M9 then
         --  3.8.6.1 a): the proposed shortened MA, judged in this cycle
         --  (Evaluate); a second request in the cycle replaces the first
         Take_Stored_Information (False, Now_Ms, EVC_Radio_Info.Shortening);
         Shortening.Pending := True;
         Shortening.Session := S;
         Shortening.Stamp := Stamp_Of_Last;
      elsif Kind in ETCS_Message_Catalogue.Track_M15
                  | ETCS_Message_Catalogue.Track_M16
                  | ETCS_Message_Catalogue.Track_M18
      then
         Take_Emergency (S, Kind, Now_Ms);
      elsif Kind = ETCS_Message_Catalogue.Track_M34 then
         Take_TAF (S);
      elsif Kind = ETCS_Message_Catalogue.Track_M45 then
         --  3.4.2.3.3.6: the assignment of a co-ordinate system, to the
         --  position through EVC_Radio_Info (taken in step 5c by
         --  EVC_Position.Take_Radio_Assignment); Q_ORIENTATION 1
         --  nominal, 0 reverse
         EVC_Radio_Info.Put_Assignment
           ((Valid   => True,
             Id      => LRBG_Of_Last,
             Nominal => EVC_Received.Last_Value (Q_ORIENTATION) mod 2 = 1));
      elsif Kind = ETCS_Message_Catalogue.Track_M37 then
         --  3.9.3.14, 3.8.4.6.5 c): the infill MA of a radio infill unit
         --  (its time stamp judged by EVC_Sessions, 3.16.3.3.3), to the
         --  stores through EVC_Radio_Info referred to its LRBG, its timers
         --  from the time stamp; its packets after the packet 136 placed
         --  and judged as infill information by the stored information
         --  (EVC_Stored_Information.Radio_Infill_Origin), level 1 only
         Take_Stored_Information (False, Now_Ms);
      elsif Kind = ETCS_Message_Catalogue.Track_M24
        and then General_Taken (C)
      then
         --  3.12.3, 3.6.2.2.2 c): a general message with a text message,
         --  to the stores through EVC_Radio_Info referred to its LRBG (the
         --  text messages take packets 73 and 74 from there,
         --  EVC_Text_Messages.Take_Radio; the stored information its
         --  track description, as of message 3); or
         --  a geographical position (packet 79, EVC_Position.Take_Radio_Geo);
         --  or route suitability data (packet 70, 3.12.2.2: location
         --  data from any trackside, the track description's);
         --  or level crossing information (packet 88, 3.12.5: its start
         --  a temporary EOA when not protected, 3.12.5.8), rejected while
         --  the Train Data are not acknowledged (4.8.3 [3], the packet
         --  alone: the other packets of its message are taken);
         --  or an LSSMA display toggle order (packet 180,
         --  4.4.19.1.4.2 a, EVC_LS_Display through the stored information;
         --  rejected from the Accepting RBC, 4.8.2.1 c exception 2);
         --  or a level transition order (packets 41 and 46, 5.10.1.2:
         --  to EVC_Levels through the stored information); or the track
         --  description of 8.7.9 (gradient, SSP, track conditions, TSRs,
         --  platforms), rejected like packet 88 while the Train Data are
         --  not acknowledged (4.8.3 [3]; not for the big metal masses, the
         --  adhesion and the inhibition of revocable TSRs, whose rows have
         --  no [3]); or the axle load speed profile and the permitted
         --  braking distance (packets 51, 52) in level 2 (4.8.3: A [3];
         --  kept for level 2 when announced, To_Buffer); or linking
         --  (packet 5, EVC_Position.Take_Radio_Linking).
         --  Not taken: packets 3, 57, 138, 139
         Take_Stored_Information
           (False, Now_Ms, Accepting => Accepting,
            Part        => Part,
            TD_Unacked  => C.Train_Data_Unacked,
            SCL_Unacked => C.Consist_Unacked,
            From_RIU    => ETCS_Catalogue."=" (EVC_Radio.Info (S).Peer,
                                               ETCS_Catalogue.RIU));

      end if;
   end Take_Message;

   --  The cycle

   --  The repetition cycle of the MA requests in ms (3.8.2.1.5): the
   --  RBC's T_CYCRQST, A.3.1 TCYCRQSTD without parameters; 0: none
   function Cycle_Ms return EVC_Radio.Time_Ms_T is
     (if not Params.Known then Default_Cycle_Ms
      elsif Params.T_CYCRQST = T_CYCRQST_No_Repetition then 0
      else 1000 * EVC_Radio.Time_Ms_T (Params.T_CYCRQST))
     with Global => Params;

   --  3.8.2 (level 2 only, 3.8.2.1.1): the reasons applicable in the
   --  cycle and whether a request is due. MA_Received: an MA was taken
   --  in the cycle. A reason that becomes applicable sends at once and
   --  restarts the cycle (3.8.2.1.6); while one is applicable the request
   --  is repeated every Cycle_Ms (3.8.2.1.5; new parameters apply at
   --  once, 3.8.2.1.4.1). The track ahead free reason (3.8.2.4, 3.8.2.1.1
   --  e) in every level: one request (3.8.2.4.3)
   --  @req 3.8.2.1.6, 3.8.2.2.3, 3.8.2.3.1, 3.8.2.3.2, 3.8.2.4.1, 3.8.2.5.2
   --  @req 4.4.11.1.6
   procedure Evaluate_Request (Now_Ms      : EVC_Radio.Time_Ms_T;
                               Facts       : Facts_T;
                               MA_Received : Boolean)
     with Global => (Input  => (Params, EVC_Levels.State,
                                EVC_Movement_Authority.State,
                                EVC_Stored_Information.State,
                                EVC_Radio.State, Mode_Now),
                     In_Out => (Reasons, Request_Due, Start_Reason,
                                Deleted_Reason, SR_Authorised, TAF_Request,
                                TAF_Group))
   is
      L2     : constant Boolean :=
        EVC_Levels.Valid and then EVC_Levels.Level = EVC_Modes.L2;
      --  5.4.3.2 D15, S11: "Start" is offered at S20 (in SB), once the
      --  RBC acknowledged the Train Data (3.18.3.4); before, the driver's
      --  Start waits for it (a decision). Start in
      --  another mode (SR, PT) is not the start of mission
      Acked  : constant Boolean :=
        Mode_Now /= M_SB
        or else EVC_Radio.Train_Data_Acknowledged
        or else (for some X in EVC_Radio.Session_T =>
                   EVC_Radio.Info (X).TD_Acked);
      Old    : constant Q_MARQSTREASON_T := Reasons;
      Pert   : Boolean;
      Timer  : Boolean;
      Rising : Boolean;
   begin
      --  3.8.2.3: from Start until an MA, an SR authorisation or the
      --  desk closed; 3.8.2.5: from a deletion until an MA
      if Facts.Start then
         Start_Reason := True;
      end if;
      if MA_Received or else SR_Authorised or else not Facts.Desk_Open then
         Start_Reason := False;
      end if;
      if EVC_Stored_Information.MA_Timer_Deletion then
         Deleted_Reason := True;
      end if;
      if MA_Received then
         Deleted_Reason := False;
      end if;
      SR_Authorised := False;
      --  3.8.2.2: only with the parameters of the RBC (3.8.2.1.3)
      Pert := Params.Known
        and then Params.T_MAR /= T_MAR_No_MA_Request_Triggering
        and then Facts.MA_Request;
      Timer := Params.Known
        and then Params.T_TIMEOUTRQST
                   /= T_TIMEOUTRQST_No_MA_Request_Triggering
        and then EVC_Movement_Authority.Timer_Expiring
                   (Now_Ms, 1000 * Unsigned_64 (Params.T_TIMEOUTRQST));
      --  3.8.2.4.1: the information received from a balise group (4.8.3:
      --  in level 0, 1 or NTC with level 2 announced) with a session
      --  established; decision: a request not sent before the session is
      --  lost is dropped (3.8.2.4.3, one request upon the reception)
      if EVC_Stored_Information.TAF_L2_Received
        and then EVC_Levels.Announced
        and then EVC_Levels.Announced_Level = EVC_Modes.L2
        and then EVC_Radio.In_Communication
      then
         TAF_Request := True;
         TAF_Group := EVC_Stored_Information.TAF_L2_Location;
      elsif not EVC_Radio.In_Communication then
         TAF_Request := False;
      end if;
      if not L2 then
         Start_Reason := False;
         Deleted_Reason := False;
         Reasons := (if TAF_Request then 16 else 0);
         Request_Due := TAF_Request;
         return;
      end if;
      Reasons := Reason_Bits (Start_Reason and then Acked, Pert, Timer,
                              Deleted_Reason)
                 + (if TAF_Request then 16 else 0);
      Rising := (Start_Reason and then Acked
                 and then (Facts.Start or else Old mod 2 = 0))
        or else (Pert and then Old / 2 mod 2 = 0)
        or else (Timer and then Old / 4 mod 2 = 0)
        or else (Deleted_Reason and then Old / 8 mod 2 = 0)
        or else (TAF_Request and then Old / 16 mod 2 = 0);
      Request_Due := Request_Due or else Rising;
   end Evaluate_Request;

   --  3.8.6.1 b), c): the request to shorten the MA taken in the cycle,
   --  judged on the supervision of the cycle: granted when the train
   --  front end is in rear of the Indication supervision limit of the
   --  proposed MA (EVC_SDM, Facts.Proposal_In_Rear): its message stays in
   --  EVC_Radio_Info and the stored information of the next cycle takes
   --  it as the new MA, with its mode profile and list of balise groups
   --  for SH area (3.8.6.2: the deletions of A.3.4 of an MA replacing a
   --  longer one, 3.8.5.1.3); rejected otherwise, and in a level other
   --  than 2 (3.8.6 "Level 2 only"), when nothing changes. Either way
   --  the RBC is answered (3.8.6.1 c, Produce). The other messages of
   --  the cycle were taken by the stored information.
   --  3.10.2.2, 3.10.1.4: the conditional stops of the cycle as the
   --  stored information judged them (EVC_Stored_Information.Stop_Outcome:
   --  accepted with or without a new EOA, or rejected): the accepted
   --  ones stored, each acknowledged with its Q_EMERGENCYSTOP
   procedure Collect_Stops
     with Global => (Input  => (EVC_Radio_Info.State,
                                EVC_Stored_Information.State),
                     In_Out => Emergency)
   is
   begin
      for I in 1 .. EVC_Radio_Info.Count loop
         pragma Loop_Invariant (True);
         if EVC_Radio_Info.Slot (I).Action = EVC_Radio_Info.Conditional_Stop
           and then EVC_Stored_Information.Stop_Outcome (I) <= 3
         then
            declare
               A : Ack_T := Emergency.Slot_EM (I);
            begin
               A.Q := Q_EMERGENCYSTOP_T
                        (EVC_Stored_Information.Stop_Outcome (I));
               if A.Q <= 1 then
                  Emergency.Stops (A.NID) := Conditional;
               end if;
               Owe_Ack (A);
            end;
         end if;
      end loop;
   end Collect_Stops;

   --  @req 3.7.2.3, 3.8.6.1 b)
   procedure Judge_Shortening (Facts : Facts_T)
     with Global => (Input  => (EVC_Levels.State, Emergency),
                     In_Out => (Shortening, EVC_Radio_Info.State)),
          Post => EVC_Radio_Info.Count <= 1
   is
      Level_2 : constant Boolean :=
        EVC_Levels.Valid and then EVC_Levels.Level = L2;
   begin
      if not Shortening.Pending then
         EVC_Radio_Info.Empty;
      elsif Shortening.Refused or else not Level_2
        --  3.10.2.4: not while an emergency stop is not revoked
        or else Any_Stop
        --  3.7.2.3: an MA its SSP and gradients do not cover is
        --  not accepted: no decision of 3.8.6.1 b) either (SUBSET-076
        --  4080407_01 steps 111, 113: neither 137 nor 138)
        or else not Facts.Proposal_Covered
      then
         --  3.8.6.1 c): the RBC is informed of
         --  the decision of b), the train front end against the
         --  indication limit of the proposal. Decision: a request
         --  rejected before it (4.8, 4.8.2.1 c) exception 2, 3.10.2.4)
         --  is no request the on-board decides on: ignored, no answer
         --  (SUBSET-076 4080407_01 steps 90, 111, 136; 4080421_01 and
         --  _03, which expect 138 for a rejection in SH, are triaged)
         Shortening.Answer := None;
         Count (Shortening.Rejected);
         EVC_Radio_Info.Empty;
      elsif Facts.Proposal_In_Rear then
         Shortening.Answer := Granted;
         Count (Shortening.Granted);
         EVC_Radio_Info.Keep_Granted;
      else
         Shortening.Answer := Rejected;
         Count (Shortening.Rejected);
         EVC_Radio_Info.Empty;
      end if;
      Shortening.Pending := False;
      Shortening.Refused := False;
   end Judge_Shortening;

   --  4.6.3 [36], 4.4.11.1.3 c): in SR with a list of expected balise
   --  groups of the RBC, a group passed in the cycle that is not in it,
   --  the override not active
   function Group_Not_Listed (Ctx : EVC_Radio.Context_T; Facts : Facts_T)
     return Boolean
     with Global => (SR_Auth, EVC_Position.State)
   is
   begin
      if Ctx.Mode /= M_SR or else not SR_Auth.List_Known
        or else Facts.Override_Active
      then
         return False;
      end if;
      for G in 1 .. EVC_Position.Taken_Count loop
         pragma Loop_Invariant (True);
         if not In_SR_List (EVC_Position.Taken (G).Group.Id) then
            return True;
         end if;
      end loop;
      return False;
   end Group_Not_Listed;

   --  5.6 in level 2: the driver's selection of Shunting at standstill
   --  in FS, LS, AD, OS, SM, SR, UN, PT (after message 6) or SB (5.6.2.2
   --  S0, D020, A045) starts the request (message 130, Produce), sent
   --  once the session of the Supervising RBC is established, at once a
   --  failure without it (a decision); 5.6.4.1.1: no answer within 15 s,
   --  sent again, at most 3 times (A.3.1), the time-outs running on when
   --  the session is lost; 5.6.4.1.2: then the driver is
   --  told ("SH request failed") and the request ends (the termination
   --  of the session is the session half's: SH_Request_Failed). [6]:
   --  the grant of the cycle at standstill in level 2
   --  @req 5.6.2.2 A045, 5.6.4.1.1
   procedure Evaluate_SH (Ctx : EVC_Radio.Context_T; Facts : Facts_T;
                          L2  : Boolean)
     with Global => (Input  => (Mode_Now, Exit_Recognised,
                                EVC_Radio.State),
                     In_Out => (SH_Req, Status_Now, Held))
   is
   begin
      Held (C_6) := SH_Req.Granted and then Facts.Standstill and then L2;
      SH_Req.Granted := False;
      if Facts.Shunting_Selected and then L2 and then Facts.Standstill
        and then not SH_Req.Pending
        and then Ctx.Mode in M_FS | M_LS | M_AD | M_OS | M_SM | M_SR
                           | M_UN | M_PT | M_SB
        and then Authorisation_Allowed
      then
         SH_Req.Failed := False;
         SH_Req.Answer := 0;
         if EVC_Radio.In_Communication then
            SH_Req.Pending := True;
            SH_Req.Due := True;
            SH_Req.Sent := False;
            SH_Req.Repeats := 0;
         else
            SH_Req.Failed := True;
            Status_Now := EVC_DMI_Port.SS_SH_Request_Failed;
         end if;
      elsif SH_Req.Pending and then not SH_Req.Due
        and then Ctx.Now_Ms - SH_Req.Sent_Ms >= SH_Repeat_Ms
      then
         if SH_Req.Repeats < 3 then
            SH_Req.Repeats := SH_Req.Repeats + 1;
            SH_Req.Due := True;
         else
            SH_Req.Pending := False;
            SH_Req.Failed := True;
            Status_Now := EVC_DMI_Port.SS_SH_Request_Failed;
         end if;
      end if;
      --  decision: 5.6.4.1.1 repeats the message "in case a
      --  communication session is established"; without the session the
      --  message due is counted as not sent and its time-out runs on, so
      --  that 5.6.4.1.2 ends the request after the count, as the request
      --  for Supervised Manoeuvre (EVC_Sessions.Manoeuvre.Send_Request)
      if SH_Req.Pending and then SH_Req.Due
        and then not EVC_Radio.In_Communication
      then
         SH_Req.Due := False;
         SH_Req.Sent_Ms := Ctx.Now_Ms;
      end if;
   end Evaluate_SH;

   --  3.6.4.2.5 a): the window of the request follows a new LRBG by the
   --  linking distance from the former one. Decision: when that distance
   --  is not known (the groups not linked, or not in this order), the
   --  window stays where the odometer put it at the reception
   --  @req 3.6.4.2.5 a)
   procedure Rebase_TAF
     with Global => (Input  => EVC_Position.State,
                     In_Out => TAF)
   is
      D : EVC_Position.Group_Distance_T;
   begin
      if not TAF.On_LRBG then
         return;
      elsif not EVC_Position.LRBG.Valid then
         TAF.On_LRBG := False;
         return;
      elsif EVC_Position.LRBG.Id = TAF.Ref then
         return;
      end if;
      D := EVC_Position.Linking_Distance (TAF.Ref, EVC_Position.LRBG.Id);
      if D.Known and then abs D.D <= TAF_Cap
        and then abs TAF.Begin_D <= 3 * TAF_Cap
        and then abs TAF.End_D <= 3 * TAF_Cap
      then
         TAF.Begin_D := TAF.Begin_D - D.D;
         TAF.End_D := TAF.End_D - D.D;
         TAF.Ref := EVC_Position.LRBG.Id;
      else
         TAF.On_LRBG := False;
      end if;
   end Rebase_TAF;

   --  3.15.5.2 to 3.15.5.4: the request shown from its beginning to its
   --  end (the estimated front end), the driver's acknowledgement while
   --  shown ends it with message 149 owed (Produce); passed its end, it
   --  ends unanswered (3.15.5.5); 4.9.1.3: deleted out of level 2
   --  @req 3.15.5.2 a), 3.15.5.2 b), 3.15.5.4, 4.9.1.3, A.3.5.1
   procedure Evaluate_TAF (Facts : Facts_T)
     with Global => (Input  => (EVC_Levels.State, EVC_Odometry.State,
                                EVC_Position.State),
                     In_Out => TAF)
   is
      Front  : Dist_T := 0;
      To_End : Cm_T;
   begin
      if not (EVC_Levels.Valid and then EVC_Levels.Level = L2) then
         TAF.Stored := False;
      end if;
      Rebase_TAF;
      if TAF.On_LRBG then
         Front := EVC_Position.Estimated_Front;
      end if;
      To_End := (if TAF.On_LRBG then TAF.End_D - Front
                 else EVC_Odometry.Remaining_Estimated (TAF.End_V));
      --  A.3.5.1: the beginning once reached is kept, a reverse movement
      --  in rear of it neither withdraws the request nor shows it again
      TAF.Shown := TAF.Stored and then To_End > 0
        and then (TAF.Begun
                  or else (if TAF.On_LRBG then TAF.Begin_D - Front <= 0
                           else EVC_Odometry.Remaining_Estimated (TAF.Begin_V)
                                  <= 0));
      TAF.Begun := TAF.Begun or else TAF.Shown;
      if TAF.Stored and then To_End <= 0 then
         TAF.Stored := False;
      end if;
      if TAF.Shown and then Facts.TAF_Confirmed then
         TAF.Due := True;
         TAF.Stored := False;
         TAF.Shown := False;
      end if;
   end Evaluate_TAF;

   --  The inhibition of revocable TSRs from balises deleted: 4.9.1.3.1,
   --  on entering level 0, NTC or 1 (it is only taken in level 2, so a
   --  valid level other than 2 is the entry); 4.10.1.3, its row of the
   --  table: on entering NP, SB, PS, SH, SR, SL, NL, UN, SN or RV (Mode,
   --  entered in this cycle when Entered); 3.11.5.14 a), the session
   --  with the RBC that ordered it terminated; 3.11.5.14 b), the max
   --  safe front end crossing the RBC/RBC border in this cycle (the
   --  border trigger of EVC_Position, set once per transition order, the
   --  only border it watches: a roll-back behind it does not repeat it)
   --  @req 4.9.1.3.1, 4.10.1.3 Table, 3.11.5.14, 3.11.5.14 1st bullet
   --  @req 3.11.5.14 2nd bullet
   procedure Delete_Inhibition (Mode : Mode_T; Entered : Boolean)
     with Global => (Input  => (EVC_Levels.State, EVC_Radio.State,
                                EVC_Position.State),
                     In_Out => (Inhibition, EVC_Radio_Info.State)),
          Post => EVC_Radio_Info.Count = EVC_Radio_Info.Count'Old
   is
   begin
      if Inhibition.On
        and then ((EVC_Levels.Valid and then EVC_Levels.Level /= L2)
                  or else (Entered
                           and then Mode in M_NP | M_SB | M_PS | M_SH
                                          | M_SR | M_SL | M_NL | M_UN
                                          | M_SN | M_RV)
                  or else not EVC_Radio.Established (Inhibition.Session)
                  or else EVC_Position.Report_Triggers.Border_Front)
      then
         Inhibition.On := False;
      end if;
      EVC_Radio_Info.Set_TSR_Inhibited (Inhibition.On);
   end Delete_Inhibition;

   --  4.6.3 [11], 3.13.10.2.6 b): a group of the cycle whose first
   --  possible location is known by the linking to be in rear of the EOA
   --  by less than the antenna to front end distance, at it or beyond
   --  it. Both are measured from the group the EOA's location is
   --  referred to (the reference of the MA, or the group it was
   --  relocated to): the group's first possible location is its linking
   --  distance from that group (none for the group itself) less its
   --  location accuracy; the EOA is the estimated location of the MA's
   --  (an LOA has none)
   --  @req 3.13.10.2.6 b), 3.13.10.2.6 b) 1st bullet,
   --  @req 3.13.10.2.6 b) 2nd bullet, 3.13.10.2.6 b) 3rd bullet
   function Linked_Group_At_EOA return Boolean
     with Global => (EVC_Position.State, EVC_Movement_Authority.State,
                     EVC_Origins.State)
   is
      MA  : constant EVC_Movement_Authority.MA_T :=
        EVC_Movement_Authority.MA;
      S   : constant Sense_T := MA.Sense;
      L   : constant EVC_Profiles.Location_T :=
        EVC_Movement_Authority.EOA_Location (MA);
      Ant : constant Dist_T :=
        EVC_Position.Front_Offset (EVC_Position.Orientation);
      R   : EVC_Location.Anchor_T;
      EOA : Dist_T;
   begin
      if not EVC_Movement_Authority.MA_Present
        or else EVC_Movement_Authority.Is_LOA (MA)
        or else L.Origin = 0
      then
         return False;
      end if;
      R := EVC_Origins.Get (L.Origin).Est.Ref;
      if not R.Valid then
         return False;
      end if;
      --  the EOA from R, along the MA
      EOA := Diff (Along (S, EVC_Profiles.Frame
                             (EVC_Profiles.Origin_Table, L,
                              EVC_Location.Estimated_Item)),
                   Along (S, R.X));
      for G in 1 .. EVC_Position.Taken_Count loop
         pragma Loop_Invariant (True);
         declare
            A : constant EVC_Location.Anchor_T :=
              EVC_Position.Taken (G).Group;
            D : constant EVC_Position.Group_Distance_T :=
              (if not A.Linked then (Known => False, D => 0)
               elsif A.Id = R.Id then (Known => True, D => 0)
               else EVC_Position.Linking_Distance (R.Id, A.Id));
         begin
            if D.Known and then Diff (D.D, A.Locacc) > Diff (EOA, Ant) then
               return True;
            end if;
         end;
      end loop;
      return False;
   end Linked_Group_At_EOA;

   --  4.8.3 [3] second bullet, per RBC: the train category (the cant
   --  deficiency and the other international categories), the axle load
   --  category, the loading gauge or the traction systems of the Train
   --  Data last sent on the session S differ from those its RBC
   --  acknowledged last (3.18.3.7 names the same four). Decision: the
   --  values sent (EVC_Radio.Note_Train_Data_Sent), not the current ones:
   --  the driver can change them while the set sent waits for its 8 and
   --  the new set is not sent at once (the connection lost, 3.18.3.4.2,
   --  or the start of mission's report due), and that 8 acknowledges the
   --  set it names by its time stamp, not the values entered since
   --  @req 4.8.3.1.1 Table-footnote [3]
   function TD_Changed (S : EVC_Radio.Session_T) return Boolean is
     (EVC_Radio.Info (S).TD_Sent.Cant_Deficiency
        /= EVC_Radio.Info (S).TD_Values.Cant_Deficiency
      or else EVC_Radio.Info (S).TD_Sent.Other
                /= EVC_Radio.Info (S).TD_Values.Other
      or else EVC_Radio.Info (S).TD_Sent.Axle_Load
                /= EVC_Radio.Info (S).TD_Values.Axle_Load
      or else EVC_Radio.Info (S).TD_Sent.Loading_Gauge
                /= EVC_Radio.Info (S).TD_Values.Loading_Gauge
      or else EVC_Radio.Info (S).TD_Sent.Voltages
                /= EVC_Radio.Info (S).TD_Values.Voltages);

   --  4.8.3 [3] for the messages of the session S (No_Session: none
   --  established, nothing awaited): Train Data sent on S and not
   --  acknowledged (EVC_Radio.Info (S).TD_Awaited, read at the reception,
   --  so the set sent at the end of the last cycle counts) and the first
   --  bullet, "not yet acknowledged any train data in the
   --  ongoing communication session", by the RBC of S itself (decision:
   --  per session as the text reads, so after 3.15.1.3.3 the Accepting
   --  RBC's messages are judged by its own message 8, the Handing Over
   --  RBC's by its own; EVC_Radio.Info (S).TD_Acked, forgotten with the
   --  session); the second, Train Data of other values than those the
   --  RBC of S acknowledged awaited (decision: per RBC, the values last
   --  sent on S against those acknowledged on S, TD_Changed (S)); all
   --  read at the reception, so an 8 taken earlier in the same cycle
   --  counts
   --  @req 4.8.3.1.1 Table-footnote [3]
   function TD_Unacked (S : EVC_Radio.Session_Ref_T) return Boolean is
     (EVC_Radio."/=" (S, EVC_Radio.No_Session)
      and then EVC_Radio.Info (EVC_Radio.Session_T (S)).TD_Awaited
      and then (not EVC_Radio.Info (EVC_Radio.Session_T (S)).TD_Acked
                or else TD_Changed (EVC_Radio.Session_T (S))));

   procedure Evaluate (Ctx : EVC_Radio.Context_T; Facts : Facts_T) is
      MA_Received : constant Boolean :=
        EVC_Stored_Information.Radio_MA_Accepted;
      F           : Facts_T := Facts;
      --  the mode of the cycle is entered now (4.10.1.3)
      Entered     : constant Boolean := Ctx.Mode /= Mode_Now;
   begin
      if MA_Received then
         Count (Radio_MAs);
      end if;
      Mode_Now := Ctx.Mode;
      if Mode_Now /= M_PT then
         Exit_Recognised := False;
         Exit_Acknowledged := False;
      end if;
      Evaluate_TAF (Facts);
      --  4.8: the context of the messages of the next cycle; 4.8.5.4,
      --  4.8.5.5: the transition buffer deleted or released
      Buffer.Update
        ((Mode               => Mode_Now,
          Level_Valid        => EVC_Levels.Valid,
          Level              => EVC_Levels.Level,
          L2_Announced       => EVC_Levels.Announced
                                and then EVC_Levels.Announced_Level = L2,
          Train_Data_Unacked => TD_Unacked (EVC_Radio.Supervising),
          Consist_Unacked    => Facts.Consist_Unacked,
          Trip_Exit_Known    => Exit_Recognised,
          Cab_Active         => Facts.Cab_Active,
          Train_Data_Valid   => Facts.Train_Data_Valid,
          TRN_Valid          => Facts.TRN_Valid));
      --  5.11.2.2 S120, D130, S130, S140 b), S150: in PT, "Start" requests
      --  an MA once the RBC acknowledged the PT report (message 6) and no
      --  emergency stop is pending
      F.Start := Facts.Start
                 and then (Ctx.Mode /= M_PT
                           or else (Exit_Acknowledged
                                    and then not Any_Stop));
      Evaluate_Request (Ctx.Now_Ms, F, MA_Received);
      --  3.8.2.1.5: the repetition
      if Reasons /= 0 and then Request_Sent and then Cycle_Ms > 0
        and then Ctx.Now_Ms - Last_Request_Ms >= Cycle_Ms
      then
         Request_Due := True;
      end if;
      Note_Level (EVC_Levels.Valid, EVC_Levels.Level);
      --  3.13.11.8: T_MAR for the snapshot of the next cycle
      EVC_Radio_Info.Set_T_MAR
        (if Params.Known
           and then Params.T_MAR /= T_MAR_No_MA_Request_Triggering
         then 1000 * Unsigned_64 (Params.T_MAR) else 0);
      --  3.8.2.1.3: T_MAR = 0 s asks for the request too
      EVC_Radio_Info.Set_MAR_Known
        (Params.Known
         and then Params.T_MAR /= T_MAR_No_MA_Request_Triggering);
      Delete_Inhibition (Ctx.Mode, Entered);
      Held := (others => False);
      --  4.4.11.1.6.4: the driver's entry is now the last value received
      if Facts.SR_Entered then
         Override_Selected;
      end if;
      Held (C_36) := Group_Not_Listed (Ctx, Facts);
      --  [11] (the override inhibits the trip, 5.8.3.6)
      Held (C_11) := Facts.Release_Monitoring
                     and then not Facts.Override_Active
                     and then EVC_Levels.Valid
                     and then EVC_Levels.Level = L2
                     and then Linked_Group_At_EOA;
      --  [81]: the SM authorisation of the last messages, for one cycle,
      --  only with the MA of that message 4 accepted, not another one of
      --  the cycle: 4.8.3 [4] rejects the row "Movement authority (SM
      --  Authorisation)" as a whole
      Held (C_81) := SM_Auth.Taken and then SM_Auth.Slot > 0
        and then EVC_Stored_Information.MA_Of (SM_Auth.Slot);
      SM_Auth.Taken := False;
      Evaluate_SH (Ctx, Facts,
                   EVC_Levels.Valid and then EVC_Levels.Level = L2);
      Passed_Unlisted := SR_Auth.List_Known
        and then (for some G in 1 .. EVC_Position.Taken_Count =>
                    not In_SR_List (EVC_Position.Taken (G).Group.Id));
      Passed_Listed := SR_Auth.List_Known
        and then EVC_Position.Taken_Count > 0
        and then (for all G in 1 .. EVC_Position.Taken_Count =>
                    In_SR_List (EVC_Position.Taken (G).Group.Id));
      --  [31] (MA+SSP+gradient are on-board) AND (the train position
      --  confidence interval does not overlap any Mode Profile) AND
      --  (ERTMS/ETCS level is 2)
      Held (C_31) := EVC_Stored_Information.MA_On_Board
                     and then not EVC_Stored_Information.Mode_Profile_Overlap
                     and then EVC_Levels.Valid
                     and then EVC_Levels.Level = L2;
      --  3.10: the emergency stops; [20] an unconditional stop accepted in
      --  the cycle (3.10.2.3), [45] one not revoked
      Collect_Stops;
      Held (C_20) := Emergency.Uncond_New;
      Emergency.Uncond_New := False;
      Stop_Received :=
        (for some N in NID_EM_T => Emergency.Stops (N) = Unconditional);
      --  the messages of the cycle were taken by the stored information
      Judge_Shortening (Facts);
   end Evaluate;

   --  4.10 (the rows of the emergency stops): entering NP, SB, PS, SH,
   --  SR, SL, NL, UN, SN or RV deletes them; SM, FS, AD, LS, OS, TR and
   --  PT keep them (so [45] holds back the exit from Trip until the
   --  revocation). The end of a session deletes none: no clause asks it.
   --  4.4.11.1.6.2: SR entered from SB or PT (the SR authorisation of
   --  5.4, 5.11 acknowledged) keeps the SR distance and the list of the
   --  RBC; any other change of mode deletes them (4.10: a decision for
   --  the authorisation received in SB or PT and not used)
   procedure Mode_Changed (From, To : Mode_T) is
   begin
      Count (Mode_Changes);
      Mode_Now := To;
      --  4.10 'Track Ahead Free Request': kept entering SR, OS, PT only
      if To not in M_SR | M_OS | M_PT then
         TAF.Stored := False;
         TAF.Shown := False;
      end if;
      --  5.11.2.2 S120: the recognition is that of the PT entered
      if To /= M_PT then
         Exit_Recognised := False;
         Exit_Acknowledged := False;
      end if;
      if not (To = M_SR and then From in M_SB | M_PT) then
         SR_Auth := (others => <>);
      end if;
      if To in M_NP | M_SB | M_PS | M_SH | M_SR | M_SL | M_NL | M_UN
             | M_SN | M_RV
      then
         Emergency.Stops := (others => No_Stop);
         Stop_Received := False;
      end if;
      --  4.10.1.3, the row MA Request Parameters: deleted entering NP
      if To = M_NP then
         Params := (others => <>);
      end if;
   end Mode_Changed;

   --  A train to track message of Kind with the variables V (3 ..: its
   --  T_TRAIN and NID_ENGINE, the ETCS identity of the configuration,
   --  8.4.4.7.1, are set here) and packet 0, the position
   --  report of EVC_Position (3.6.5.1.2; the session half builds its own
   --  for message 136: to be unified at integration), sent in the
   --  session S; OK False when it could not be built. LTR: packet 9 after
   --  packet 0, the level 2 transition location group (3.8.2.4.2). The
   --  message is written in the layout of the session's version: the 132
   --  to an RBC of X = 1 with Q_TRACKDEL, the fifth field of its layout
   --  (Train_M132_V1_0), 1 when the reason "track description deleted"
   --  (Q_MARQSTREASON x1xxx, the bit of value 8) is applicable, else 0;
   --  the other reasons are sent all the same, only their bits are lost
   --  (3.8.2.1.1 is not replaced for X = 1)
   --  @req 3.8.2.4.2, 6.6.3.4.5 Table-footnote [4], 6.6.3.4.1.4
   procedure Send_With_Report (S      : EVC_Radio.Session_T;
                               Kind   : ETCS_Message_Catalogue
                                          .Known_Message_T;
                               V      : ETCS_Message.Value_Array;
                               Ctx    : EVC_Radio.Context_T;
                               OK     : out Boolean;
                               LTR    : Boolean := False;
                               Group  : EVC_Balise_Groups.Identity_T :=
                                 (others => <>))
     with Global => (In_Out => (EVC_Radio.State, EVC_Radio.Queue),
                     Input  => (EVC_Position.State, EVC_Odometry.State,
                                EVC_Levels.State))
   is
      W      : ETCS_Bits.Writer (128);
      Values : ETCS_Message.Value_Array := V;
      Own    : ETCS_Message.Value_Array := (others => 0);
   begin
      Values (3) := Unsigned_64 (EVC_Radio.T_Train_At (Ctx.Now_Ms));
      Values (4) := Unsigned_64 (EVC_Radio.Engine_Id);
      if Kind = ETCS_Message_Catalogue.Train_M132 then
         Own (5) := Values (5) / 8 mod 2;
      end if;
      ETCS_Bits.Clear (W);
      ETCS_Message.Write_Fields
        (W, Kind, Values,
         (if EVC_Radio.Info (S).Version_Known
          then Natural (EVC_Radio.Info (S).Version) else 48),
         Own, OK);
      if OK then
         EVC_Air_Gap.Encode_0
           (EVC_Position.Position_Report (Ctx.Mode, EVC_Levels.Level),
            EVC_Radio.Info (S).Version_Known, EVC_Radio.Info (S).Version,
            W, OK);
      end if;
      if OK and then LTR then
         ETCS_Train_Packets.P9.Encode
           ((NID_C => Group.NID_C, NID_BG => Group.NID_BG, others => <>),
            W, OK);
      end if;
      if OK then
         ETCS_Message.Finish (W, OK);
      end if;
      if OK then
         declare
            D : constant EVC_Bytes.Byte_Array := ETCS_Bits.Data (W);
         begin
            OK := EVC_Ports.Valid_RTM (D);
            if OK then
               EVC_Radio.Send (S, D);
            end if;
         end;
      end if;
   end Send_With_Report;

   --  3.8.6.1 c): the answer to the request to shorten the MA, 137
   --  granted or 138 rejected with the time stamp of the request (8.6.5,
   --  8.6.6), to the session it came from; kept while the outbox has no
   --  room, dropped when the session is no longer established
   --  @req 3.8.6.1 c)
   procedure Answer_Shortening (Ctx : EVC_Radio.Context_T)
     with Global => (In_Out => (Shortening, EVC_Radio.State,
                                EVC_Radio.Queue),
                     Input  => (EVC_Position.State, EVC_Odometry.State,
                                EVC_Levels.State))
   is
      OK : Boolean := True;
      V  : ETCS_Message.Value_Array := (others => 0);
   begin
      if Shortening.Answer /= None
        and then EVC_Radio.Established (Shortening.Session)
      then
         V (5) := Unsigned_64 (Shortening.Stamp);
         Send_With_Report
           (Shortening.Session,
            (if Shortening.Answer = Granted
             then ETCS_Message_Catalogue.Train_M137
             else ETCS_Message_Catalogue.Train_M138),
            V, Ctx, OK);
      end if;
      if OK then
         Shortening.Answer := None;
      end if;
   end Answer_Shortening;

   --  3.10.1.4: the acknowledgements 147 owed (8.6.8: NID_EM,
   --  Q_EMERGENCYSTOP), each to the session of its message; kept while
   --  the outbox has no room, dropped when the session is no longer
   --  established; Q_EMERGENCYSTOP by the version of the session
   --  (EVC_Air_Gap.Old_Stop)
   --  @req 3.10.1.4
   procedure Acknowledge_Stops (Ctx : EVC_Radio.Context_T)
     with Global => (In_Out => (Emergency, EVC_Radio.State,
                                EVC_Radio.Queue),
                     Input  => (EVC_Position.State, EVC_Odometry.State,
                                EVC_Levels.State))
   is
      Kept : Ack_Array_T := (others => (others => <>));
      N    : Natural range 0 .. Max_Acks := 0;
      OK   : Boolean;
      V    : ETCS_Message.Value_Array := (others => 0);
   begin
      for I in 1 .. Emergency.Acks_N loop
         pragma Loop_Invariant (N < I);
         declare
            A : constant Ack_T := Emergency.Acks (I);
         begin
            if EVC_Radio.Established (A.Session) then
               V (5) := Unsigned_64 (A.NID);
               V (6) := Unsigned_64
                 (EVC_Air_Gap.Old_Stop
                    (A.Q, EVC_Radio.Info (A.Session).Version_Known,
                     EVC_Radio.Info (A.Session).Version));
               Send_With_Report (A.Session,
                                 ETCS_Message_Catalogue.Train_M147,
                                 V, Ctx, OK);
               if not OK then
                  N := N + 1;
                  Kept (N) := A;
               end if;
            end if;
         end;
      end loop;
      Emergency.Acks := Kept;
      Emergency.Acks_N := N;
   end Acknowledge_Stops;

   procedure Produce (Ctx : EVC_Radio.Context_T) is
      OK : Boolean;
      V  : ETCS_Message.Value_Array := (others => 0);
   begin
      Count (Cycles);
      --  3.8.2: message 132 with the reasons (3.8.2.1.7) to the
      --  Supervising RBC, once the session is established
      if Request_Due and then Reasons /= 0
        and then EVC_Radio.In_Communication
      then
         V (5) := Unsigned_64 (Reasons);
         --  3.8.2.4.2: with the level 2 transition location group
         Send_With_Report
           (EVC_Radio.Session_T (EVC_Radio.Supervising),
            ETCS_Message_Catalogue.Train_M132, V, Ctx, OK,
            LTR   => TAF_Request and then Reasons / 16 mod 2 = 1,
            Group => TAF_Group);
         if OK then
            --  3.8.2.4.3: one request for this reason
            TAF_Request := False;
            Request_Due := False;
            Request_Sent := True;
            Last_Request_Ms := Ctx.Now_Ms;
            Count (Requests);
         end if;
      end if;
      Answer_Shortening (Ctx);
      Acknowledge_Stops (Ctx);
      --  5.6.2.2 A045: message 130 with the position report (8.6.12)
      if SH_Req.Due and then EVC_Radio.In_Communication then
         V := (others => 0);
         Send_With_Report
           (EVC_Radio.Session_T (EVC_Radio.Supervising),
            ETCS_Message_Catalogue.Train_M130, V, Ctx, OK);
         if OK then
            SH_Req.Due := False;
            SH_Req.Sent := True;
            SH_Req.Sent_Ms := Ctx.Now_Ms;
            --  3.16.3.3.2: the stamp EVC_Radio.Send gave the message
            SH_Req.Stamp :=
              (if EVC_Radio."=" (EVC_Radio.Supervising, EVC_Radio.No_Session)
               then EVC_Radio.T_Train_At (Ctx.Now_Ms)
               else EVC_Radio.Info
                 (EVC_Radio.Session_T (EVC_Radio.Supervising)).Last_Sent);
            Count (SH_Req.Count);
         end if;
      end if;
      --  3.15.5.4: message 149 with the position report (8.6.10) to the
      --  session of the request
      if TAF.Due then
         V := (others => 0);
         if EVC_Radio.Established (TAF.Session) then
            Send_With_Report (TAF.Session,
                              ETCS_Message_Catalogue.Train_M149, V, Ctx, OK);
            if OK then
               Count (TAF.Granted);
            end if;
         end if;
         TAF.Due := False;
      end if;
      --  the system status message of the cycle was sent (EVC_Core)
      Status_Now := 0;
   end Produce;

end EVC_Radio_Authority;
