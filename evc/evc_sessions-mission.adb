--  ETCS on-board (EVC)
--  The session and link half: the level 2 start and end of
--  mission and the Train Data to the RBC (see the specification).

with ETCS_Bits;
with ETCS_Message;
with EVC_Air_Gap;
with ETCS_Train_Packets.P5;
with ETCS_Train_Packets.P10;
with ETCS_Train_Packets.P11;
with EVC_Bytes;
with EVC_JRU_Records;
with EVC_Ports;
with EVC_Sessions.Manoeuvre;
with Interfaces;       use Interfaces;
with ETCS_Variables;   use ETCS_Variables;

package body EVC_Sessions.Mission
  with SPARK_Mode => On,
       Refined_State => (State => (Step, SoM_RBC, SoM_S, Report_Valid,
                                   Reject_Due, Reject_S, Awaiting_Network,
                                   By_Driver,
                                   TD_Due, TD_Awaited, TD_Stamp, TD_Since,
                                   Was_Up, TD_Repeats,
                                   EoM_Due, EoM_Awaited, EoM_Since,
                                   EoM_Repeats, EoM_S, EoM_Also,
                                   Confirm, Delete, N_TD, N_Rep, N_EoM,
                                   Entry_Waiting, Entry_RBC))
is
   package R renames EVC_Radio;
   use type R.Session_State_T;
   use type R.Session_Ref_T;
   use type R.Session_T;
   use type R.RBC_Id_T;
   use type EVC_Mission.Data_Status_T;

   --  A.3.1 "Waiting time before radio message repetition" (15 s) and
   --  "Repetition of radio messages" (3, excluding the first sending)
   Repeat_Ms   : constant := 15_000;
   Max_Repeats : constant := 3;

   --  Q_STATUS (7.5.1.134): 0 invalid, 1 valid, 2 unknown
   Q_Invalid : constant := 0;
   Q_Valid   : constant := 1;
   Q_Unknown : constant := 2;

   --  State

   --  The steps of the start of mission this half follows: Idle (no
   --  start of mission, or D2 not reached), Decided (D2 passed: S2, S3,
   --  S10 ...), Opening (A31, until D31), Report_Due (D32: the SoM
   --  position report of the next Produce), Reported (S10 after A33 /
   --  A34, the RBC's answer may come).
   --  decision: after A34 (an invalid or unknown position reported) the
   --  process is at S10 at once. The flowchart of 5.4.3.2 draws S10
   --  after the RBC's answer (A35; A23 with D34 or A24; A38 with A40)
   --  and names no end when none comes; the SUBSET-076 test cases
   --  3040200_04, 3060300_02, 4080445_01 and 9990400_43 go on to the
   --  Train Data and 'Start' with no such answer
   type Step_T is (Idle, Decided, Opening, Report_Due, Reported);
   Step         : Step_T := Idle;
   SoM_RBC      : R.RBC_Id_T := R.No_RBC;
   SoM_S        : R.Session_T := 1;
   --  the SoM position report said "valid train position referred to an
   --  LRBG"
   Report_Valid : Boolean := False;
   --  A40: the session to terminate, then "Train is rejected"
   Reject_Due   : Boolean := False;
   --  5.4.3.2 D3 -> D7 -> S4 in level 2 without a known RBC contact: the
   --  registration to the Radio Network awaited at the Main window, no
   --  session to open at A31 (decision: S4 is reached by D7 whatever the
   --  contact; with a known one A31 follows at once, decision 1, and the
   --  registration is awaited in Opening)
   Awaiting_Network : Boolean := False;
   --  A31 begun by the driver's RBC data (S3), not by D7: its set-up
   --  request is not held back by the registration (3.5.6.7 holds back
   --  an order received from trackside), S4 being reached from D7 only
   By_Driver    : Boolean := False;
   Reject_S     : R.Session_T := 1;

   --  3.18.3.4, per session: the Train Data to send (TD_Due), sent and
   --  awaiting their acknowledgement (message 8 with TD_Stamp) since
   --  TD_Since; Was_Up: the session was established at the last cycle;
   --  TD_Repeats: the repetitions of the awaited set sent (A.3.1)
   type Flags_T is array (R.Session_T) of Boolean;
   type Stamps_T is array (R.Session_T) of T_TRAIN_T;
   type Times_T is array (R.Session_T) of R.Time_Ms_T;
   subtype Repeat_Count_T is Natural range 0 .. Max_Repeats;
   type Repeats_T is array (R.Session_T) of Repeat_Count_T;
   TD_Due       : Flags_T := (others => False);
   TD_Awaited   : Flags_T := (others => False);
   TD_Stamp     : Stamps_T := (others => 0);
   TD_Since     : Times_T := (others => 0);
   Was_Up       : Flags_T := (others => False);
   TD_Repeats   : Repeats_T := (others => 0);

   --  5.5.3.1.3, 5.5.4.1.1: End of Mission to send, sent and repeated
   --  while the desk is open until the RBC terminates the session
   EoM_Due      : Boolean := False;
   EoM_Awaited  : Boolean := False;
   EoM_Since    : R.Time_Ms_T := 0;
   EoM_Repeats  : Natural range 0 .. Max_Repeats := 0;
   EoM_S        : R.Session_T := 1;
   --  3.15.1.3.4.1: the other RBC's session, connected at the End of
   --  Mission; given the same 150 (decision: its repetitions and the end
   --  of 5.5.4.1.1 follow the supervising session's)
   EoM_Also     : R.Session_Ref_T := R.No_Session;

   Confirm      : Boolean := False;
   Delete       : Boolean := False;
   N_TD         : Natural := 0;
   N_Rep        : Natural := 0;
   N_EoM        : Natural := 0;

   --  3.5.3.4 h): the session the driver's RBC data outside the start of
   --  mission open with Entry_RBC is awaited (MSG_ONBOARD waiting 2)
   Entry_Waiting : Boolean := False;
   Entry_RBC     : R.RBC_Id_T := R.No_RBC;

   function Position_Confirmed return Boolean is (Confirm)
     with Refined_Global => Confirm;
   function Position_To_Delete return Boolean is (Delete)
     with Refined_Global => Delete;
   function Opening return Boolean is (Step = Opening)
     with Refined_Global => Step;
   function Driver_Opening return Boolean is
     (Step = Opening and then By_Driver)
     with Refined_Global => (Step, By_Driver);
   function Driver_Opens (RBC : EVC_Radio.RBC_Id_T) return Boolean is
     (Step = Opening and then By_Driver and then RBC = SoM_RBC)
     with Refined_Global => (Step, By_Driver, SoM_RBC);
   function Entry_Opening return Boolean is (Entry_Waiting)
     with Refined_Global => Entry_Waiting;
   function Awaiting_Registration return Boolean is
     (Step = Decided and then Awaiting_Network)
     with Refined_Global => (Step, Awaiting_Network);
   function Reporting return Boolean is
     (Step = Step_T'(Opening) or else Step = Report_Due)
     with Refined_Global => Step;
   function Train_Data_Sent return Natural is (N_TD)
     with Refined_Global => N_TD;
   function Reports_Sent return Natural is (N_Rep)
     with Refined_Global => N_Rep;
   function EoM_Sent return Natural is (N_EoM)
     with Refined_Global => N_EoM;
   function Train_Data_Awaited return Boolean is
     (for some S in R.Session_T => TD_Awaited (S))
     with Refined_Global => TD_Awaited;

   procedure Bump (N : in out Natural) is
   begin
      if N < Natural'Last then
         N := N + 1;
      end if;
   end Bump;

   function Elapsed (Since, Now : R.Time_Ms_T) return R.Time_Ms_T is
     (if Now >= Since then Now - Since else 0);

   --  The session S is established (3.5.3.7 d: the system version agreed)
   function Up (S : R.Session_T) return Boolean is
     (R.Usable (S) and then R.Info (S).State = R.Established
      and then R.Info (S).Version_Known)
     with Global => R.State;

   --  The RBC of S, its version known, is one of X = 1, 2.0 or 2.1: its
   --  Train Data follow the SoM position report (6.6.3.4.3.1)
   function Train_Data_After_Report (S : R.Session_T) return Boolean is
     (R.Info (S).Version_Known
      and then EVC_System_Version.Train_Data_After_Report
                 (R.Info (S).Version))
     with Global => R.State;

   --  The RBC of S, its version known, is one of X = 1: the train
   --  running number goes to it in the Train Data (6.6.3.4.2)
   function TRN_By_Train_Data (S : R.Session_T) return Boolean is
     (R.Info (S).Version_Known
      and then EVC_System_Version.TRN_By_Train_Data (R.Info (S).Version))
     with Global => R.State;

   procedure Clear is
   begin
      Step := Idle;
      SoM_RBC := R.No_RBC;
      SoM_S := 1;
      Report_Valid := False;
      Reject_Due := False;
      Reject_S := 1;
      Awaiting_Network := False;
      By_Driver := False;
      TD_Due := (others => False);
      TD_Awaited := (others => False);
      TD_Stamp := (others => 0);
      TD_Since := (others => 0);
      Was_Up := (others => False);
      TD_Repeats := (others => 0);
      EoM_Due := False;
      EoM_Awaited := False;
      EoM_Since := 0;
      EoM_Repeats := 0;
      EoM_S := 1;
      EoM_Also := R.No_Session;
      Confirm := False;
      Delete := False;
      N_TD := 0;
      N_Rep := 0;
      N_EoM := 0;
      Entry_Waiting := False;
      Entry_RBC := R.No_RBC;
   end Clear;

   --  1. The answers of the RBC

   --  D34, D35: the position is kept when it is valid and was not
   --  reported "valid referred to an LRBG" (decision 5), else deleted
   --  (A24, A39)
   procedure Judge_Position
     with Global => (Input  => (EVC_Position.State, Report_Valid),
                     Output => Delete)
   is
   begin
      Delete := not (EVC_Position.Status = EVC_Position.Valid
                     and then not Report_Valid);
   end Judge_Position;

   procedure Take_Answer (S     : EVC_Radio.Session_T;
                          Kind  : Message_Kind_T;
                          Taken : out Boolean)
   is
   begin
      Taken := Kind in Track_M8 | Track_M40 | Track_M41 | Track_M43;
      case Kind is
         when Track_M8 =>
            --  3.18.3.4.1, decision 3: the second T_TRAIN, field 6 of
            --  8.7.4, is the catalogue's seventh value (NID_LRBG is its
            --  NID_C and NID_BG; before, it read NID_BG)
            if TD_Awaited (S)
              and then T_TRAIN_T (EVC_Received.Last_Field (7)
                                  and 16#FFFF_FFFF#) = TD_Stamp (S)
            then
               TD_Awaited (S) := False;
               --  4.8.3 [3]: for the session too (EVC_Radio_Authority
               --  judges each RBC's messages by its own); acknowledged
               --  when no session awaits a set any more
               R.Note_Train_Data_Acknowledged (S);
               if (for all X in R.Session_T => not TD_Awaited (X)) then
                  R.Set_Train_Data_Acknowledged (True);
               end if;
            end if;
         when Track_M43 =>
            --  A35: the reported position is valid
            if Step = Reported
              and then EVC_Position.Status = EVC_Position.Invalid
            then
               Confirm := True;
            end if;
         when Track_M41 =>
            --  A23 / D34: accepted without a valid position
            if Step = Reported then
               Judge_Position;
            end if;
         when Track_M40 =>
            --  A38 / D35: rejected; A40 the session terminated
            if Step = Reported then
               Judge_Position;
               Reject_Due := True;
               Reject_S := S;
            end if;
         when others =>
            null;
      end case;
   end Take_Answer;

   --  5. The start of mission (5.4.3.2)

   --  S3: the RBC contact information the driver gave (DMI 11.3.5,
   --  MSG_DRIVER_DATA kind 5 of dmi_protocol.ads): choice 0 entered (the
   --  RBC ID, NID_C above the 14 bits of NID_RBC; the phone number,
   --  NID_RADIO as 16 BCD digits padded with F, 7.5.1.95), 1 'Contact
   --  last RBC' (the stored contact, 3.5.3.13), 2 'Use short number'
   --  (NID_RADIO all F, 3.5.3.11: the stored RBC ID and number not
   --  used; decision: the RBC identity is unknown, 0), taken only when
   --  Short (S3: the type GSM-R or FRMCS+GSM-R and a GSM-R Mobile
   --  Terminal registered). Found: usable; Entered: choice 0 (5.4.3.3
   --  "Following S3": the contact valid)
   --  @req 3.5.3.11, A.3.11 Table, 5.4.5.3 j) 1st bullet
   --  @req 3.18.4.3.2, 3.18.4.3.5
   procedure Driver_Contact (Short          : Boolean;
                             Found, Entered : out Boolean;
                             C              : out R.RBC_Contact_T)
     with Global => (Input => (EVC_Driver_Requests.State, R.State))
   is
      B     : constant EVC_Driver_Requests.Bytes_23_T :=
        EVC_Driver_Requests.RBC_Data;
      N     : constant Natural := Natural'Min (Natural (B (6)), 16);
      Id    : Unsigned_32;
      Radio : Unsigned_64 := 0;
   begin
      C := R.Contact;
      Found := False;
      Entered := False;
      case B (1) is
         when 0 =>
            Id := Unsigned_32 (B (2))
              or Shift_Left (Unsigned_32 (B (3)), 8)
              or Shift_Left (Unsigned_32 (B (4)), 16)
              or Shift_Left (Unsigned_32 (B (5)), 24);
            if Id <= 16_777_214 then
               for I in 1 .. 16 loop
                  pragma Loop_Invariant (True);
                  Radio := Shift_Left (Radio, 4)
                    or (if I <= N and then B (6 + I) in 48 .. 57
                        then Unsigned_64 (B (6 + I) - 48) else 16#F#);
               end loop;
               C := (Known => True, Valid => True,
                     RBC   => (NID_C   => NID_C_T (Id / 2**14),
                               NID_RBC => NID_RBC_T (Id mod 2**14)),
                     Radio => NID_RADIO_T (Radio));
               Found := True;
               Entered := True;
            end if;
         when 1 =>
            Found := C.Known;
         when 2 =>
            if Short then
               C := (Known => True, Valid => C.Valid, RBC => R.No_RBC,
                     Radio => NID_RADIO_T'Last);
               Found := True;
            end if;
         when others =>
            null;
      end case;
   end Driver_Contact;

   procedure Take_Radio_Data (Offered : Boolean;
                              Short   : Boolean;
                              Found   : out Boolean;
                              RBC     : out EVC_Radio.RBC_Id_T;
                              Radio   : out ETCS_Variables.NID_RADIO_T)
   is
      C       : R.RBC_Contact_T;
      Entered : Boolean;
   begin
      Driver_Contact (Short, Found, Entered, C);
      --  S3's gate: none of the options offered, the entry not taken
      --  (the Radio data stay awaited)
      if not Offered then
         Found := False;
      end if;
      if Found and then Entered then
         R.Set_Contact (C);
      end if;
      RBC := C.RBC;
      Radio := C.Radio;
      --  the session it opens is awaited, unless already established
      --  with that RBC (3.5.3.4.1: nothing to exchange); a new entry
      --  replaces the one awaited
      if Found then
         Entry_RBC := C.RBC;
         Entry_Waiting :=
           (for all S in R.Session_T =>
              not (Up (S) and then R.Info (S).RBC = C.RBC));
      end if;
   end Take_Radio_Data;

   --  A31: the session with RBC opened, three attempts (A.3.1); Driver:
   --  begun by the driver's RBC data at S3, else by D7
   procedure Open_SoM (RBC    : R.RBC_Id_T;
                       Radio  : NID_RADIO_T;
                       Driver : Boolean;
                       Req    : in out Request_T)
     with Global => (Output => (Step, SoM_RBC, Report_Valid,
                                Awaiting_Network, By_Driver))
   is
   begin
      Awaiting_Network := False;
      By_Driver := Driver;
      Req.Open := True;
      Req.RBC := RBC;
      Req.Radio := Radio;
      SoM_RBC := RBC;
      Step := Opening;
      Report_Valid := False;
   end Open_SoM;

   --  D31: opened (the system version agreed: D32, and 5.4.3.3
   --  "Following D31" the contact valid) or failed (A32: no session
   --  with the RBC any more; the driver is informed by the indication
   --  of 3.5.7, EVC_Sessions: S10); decision: a session with the RBC
   --  queued for a free session (Queued, Queued_RBC) is not a failure,
   --  3.5.3.5.2 terminating the one it replaces first. 3.18.4.3.4: a
   --  session called on the EIRENE short number stores the RBC
   --  identity EURORADIO reported (unknown, No_RBC, when it reported
   --  none)
   --  @req 3.18.4.3.4, 3.5.3.5.2
   procedure Judge_Opening (Queued     : Boolean;
                            Queued_RBC : R.RBC_Id_T)
     with Global => (In_Out => (Step, R.State),
                     Input  => SoM_RBC,
                     Output => SoM_S)
   is
      Any   : Boolean := False;
      Found : R.Session_Ref_T := R.No_Session;
   begin
      SoM_S := 1;
      for S in R.Session_T loop
         pragma Loop_Invariant (True);
         if R.Usable (S) and then R.Info (S).State /= R.Idle
           and then R.Info (S).RBC = SoM_RBC
         then
            Any := True;
            if Up (S) then
               Found := R.Session_Ref_T (S);
            end if;
         end if;
      end loop;
      if Found /= R.No_Session then
         SoM_S := R.Session_T (Found);
         R.Set_Contact ((Known => True, Valid => True,
                         RBC   =>
                           (if R.Info (SoM_S).Radio = NID_RADIO_T'Last
                            then R.Info (SoM_S).Reported
                            else R.Info (SoM_S).RBC),
                         Radio => R.Info (SoM_S).Radio));
         Step := Report_Due;
      elsif not Any and then not (Queued and then Queued_RBC = SoM_RBC)
      then
         Step := Decided;
      end if;
   end Judge_Opening;

   --  @req 3.5.3.4 a), 3.5.3.8 a), 5.4.3.2 D7, 5.4.3.3 Table
   procedure Evaluate_SoM (Ctx        : R.Context_T;
                           Queued     : Boolean;
                           Queued_RBC : R.RBC_Id_T;
                           Offered    : Boolean;
                           Short      : Boolean;
                           Req        : in out Request_T)
     with Global => (In_Out => (Step, SoM_RBC, SoM_S, Report_Valid,
                                Reject_Due, Awaiting_Network, By_Driver,
                                R.State),
                     Input  => (Reject_S, EVC_Mission.State,
                                EVC_Levels.State, EVC_Position.State,
                                EVC_Driver_Requests.State))
   is
      C       : R.RBC_Contact_T := R.Contact;
      Found   : Boolean;
      Entered : Boolean;
      Sv      : constant R.Session_Ref_T := R.Supervising;
   begin
      if Ctx.Mode /= M_SB or else not EVC_Mission.SoM_Engaged then
         --  5.4.3.2.2: the desk closed during the start of mission;
         --  3.5.3.8 a): the session of the start of mission being
         --  established is aborted (Terminate_Session releases it)
         if Step /= Idle and then Ctx.Mode = M_SB
           and then EVC_Position.Active_Cab = EVC_Position.No_Cab
         then
            Req.Desk_Closed := True;
            if Sv /= R.No_Session then
               Req.Stop := True;
               Req.Session := R.Session_T (Sv);
            else
               for S in R.Session_T loop
                  pragma Loop_Invariant (True);
                  if R.Usable (S) and then R.Being_Established (S)
                    and then R.Info (S).RBC = SoM_RBC
                  then
                     Req.Stop := True;
                     Req.Session := S;
                  end if;
               end loop;
            end if;
         end if;
         Step := Idle;
         Reject_Due := False;
         return;
      end if;
      --  D2 once the Driver ID is entered or revalidated (S1)
      if Step = Idle
        and then EVC_Mission.Driver_ID_Status = EVC_Mission.Valid
      then
         Step := Decided;
         Awaiting_Network := False;
         if EVC_Position.Status /= EVC_Position.Valid
           or else not EVC_Levels.Valid
         then
            --  5.4.3.3 "Following D2": the contact valid -> invalid
            if C.Valid then
               C.Valid := False;
               R.Set_Contact (C);
            end if;
         elsif EVC_Levels.Level = L2 and then C.Known then
            --  D3 -> D7 -> A31 (decision 1)
            Open_SoM (C.RBC, C.Radio, Driver => False, Req => Req);
         elsif EVC_Levels.Level = L2 then
            --  D3 -> D7 -> S4 without a contact to open a session with
            Awaiting_Network := True;
         end if;
      elsif Step /= Idle
        and then EVC_Driver_Requests.Level_Selected
        and then C.Valid
      then
         --  5.4.3.3 "Following S10 or S20: driver chooses to re-enter the
         --  level" (5.4.5.3 e): the contact valid -> invalid. Past D2 a
         --  level entry is at S2, where D2 has already invalidated it,
         --  or a re-entry at S10 / S20
         C.Valid := False;
         R.Set_Contact (C);
      end if;
      --  S3, and 5.4.5.3 j) at S10 / S20: the driver's RBC contact, the
      --  options offered "only if any of the following sub-conditions is
      --  fulfilled" (Offered): else not taken, the process staying at S3
      if Step in Decided | Reported
        and then EVC_Driver_Requests.Entered (EVC_Driver_Requests.RBC_Data)
        and then EVC_Levels.Valid and then EVC_Levels.Level = L2
        and then Offered
      then
         Driver_Contact (Short, Found, Entered, C);
         if Found then
            if Entered then
               R.Set_Contact (C);
            end if;
            Open_SoM (C.RBC, C.Radio, Driver => True, Req => Req);
         end if;
      end if;
      if Step = Opening and then not Req.Open then
         Judge_Opening (Queued, Queued_RBC);
      end if;
      --  A40: the session terminated, the driver informed; S10
      if Reject_Due then
         Reject_Due := False;
         Req.Stop := True;
         Req.Session := Reject_S;
         Req.Rejected := True;
         Step := Decided;
      end if;
   end Evaluate_SoM;

   --  5. The Train Data to the RBC (3.18.3.4)

   --  Sent when the supervising session is established with valid Train
   --  Data (not while the start of mission sends its report, decision
   --  2), when the driver validates them in a session or the train
   --  interface's configuration changes them (5.17.2.2 A7), again after a
   --  connection lost before the acknowledgement (3.18.3.4.2) and, not
   --  acknowledged, repeated Max_Repeats times Repeat_Ms apart (decision
   --  4, A.3.1: four sendings in all; then the acknowledgement is still
   --  awaited but nothing more is sent: the RBC's silence is the
   --  session's own supervision, T_NVCONTACT of 3.16.3.4, no brake or
   --  mode action of its own). Decision: each established session of the
   --  supervising and the Accepting RBC awaits and repeats its own set
   --  (3.18.3.4 "the RBC" of any established session; with two,
   --  3.15.1.3.3 makes the Accepting RBC one of them): a validation or a
   --  change is sent to both, each acknowledged by its own 8; the first
   --  set of the Accepting RBC is sent by EVC_Sessions.Handover after
   --  its 32; a session in neither role (the Handing Over RBC after the
   --  switch) is sent nothing and its awaited set is forgotten, as with
   --  the session. To an RBC of X = 1 also when the driver enters the
   --  train running number (it is in their packet 11)
   --  @req A.3.1 Table, 3.18.3.4, 3.15.1.3.3
   --  @req 6.6.3.4.2, 6.6.3.4.3
   procedure Evaluate_TD (Ctx : R.Context_T)
     with Global => (In_Out => (TD_Due, TD_Awaited, Was_Up, TD_Repeats,
                                R.State),
                     Input  => (TD_Since, Step, EVC_Train_Data.State,
                                EVC_Mission.State))
   is
      Sv    : constant R.Session_Ref_T := R.Supervising;
      Ac    : constant R.Session_Ref_T := R.Accepting;
      Is_Up : Boolean;
      First : Boolean;
   begin
      if not (Sv /= R.No_Session
              and then (Up (R.Session_T (Sv))
                        or else R.Info (R.Session_T (Sv)).State
                                  = R.Connection_Lost))
        and then R.Train_Data_Acknowledged
      then
         R.Set_Train_Data_Acknowledged (False);
      end if;
      for S in R.Session_T loop
         pragma Loop_Invariant (True);
         if not TD_Awaited (S) then
            TD_Repeats (S) := 0;
         end if;
         Is_Up := (R.Session_Ref_T (S) = Sv or else R.Session_Ref_T (S) = Ac)
           and then Up (S);
         if not Is_Up then
            if not (R.Usable (S)
                    and then R.Info (S).State = R.Connection_Lost)
            then
               TD_Awaited (S) := False;
               TD_Due (S) := False;
            end if;
            Was_Up (S) := False;
         else
            First := (R.Session_Ref_T (S) = Sv and then not Was_Up (S)
                      and then (TD_Awaited (S)
                                or else not R.Train_Data_Acknowledged))
                     or else EVC_Mission.Train_Data_Validated
                     or else EVC_Train_Data.Set_By_Interface
                     --  6.6.3.4.2, 6.6.3.4.3: an entry of the train
                     --  running number by the driver, to an RBC of X = 1
                     or else (EVC_Mission.TRN_Entered
                              and then not EVC_Mission.TRN_From_RBC
                              and then TRN_By_Train_Data (S));
            if EVC_Train_Data.Valid and then Step not in Opening | Report_Due
              and then (First
                        or else (TD_Awaited (S)
                                 and then TD_Repeats (S) < Max_Repeats
                                 and then Elapsed (TD_Since (S), Ctx.Now_Ms)
                                            >= Repeat_Ms))
            then
               TD_Due (S) := True;
               TD_Repeats (S) := (if First then 0 else TD_Repeats (S) + 1);
            end if;
            Was_Up (S) := True;
         end if;
      end loop;
   end Evaluate_TD;

   --  The RBC of S, its version known, is below 2.3: the packet 10 is
   --  deleted from its SoM position report (6.6.3.4.5 [7] for X = 1, 2.0
   --  and 2.1 by 6.6.5.3.7 [4] and 6.6.5.4.6 [3], 6.6.5.5.6 [3] for 2.2)
   function Consist_Deleted (S : R.Session_T) return Boolean is
     (R.Info (S).Version_Known
      and then EVC_System_Version.Below (R.Info (S).Version, 2, 3))
     with Global => R.State;

   --  The RBC of S, its version known, is one of 2.0, 2.1 or 2.2: the end
   --  of mission of 6.6.2.3.3 to 6.6.2.3.5 (6.6.4.3.2)
   function EoM_Old_RBC (S : R.Session_T) return Boolean is
     (EVC_System_Version.RBC_2_0_To_2_2
        (R.Info (S).Version_Known, R.Info (S).Version))
     with Global => R.State;

   --  5. The end of mission (5.5.3.1.3, 5.5.3.1.4, 5.5.4.1.1). X1: the
   --  rules of X = 1 operated (EVC_System_Version.Rules_T); with them, or
   --  with the session's RBC of 2.0 .. 2.2, the RBC's request to
   --  terminate is awaited also after a desk closure and the 150 repeated
   --  in level 2 only. Decision: the termination after the last
   --  repetition (the second paragraph of 5.5.4.1.1) is kept, the words
   --  of 6.6.2.3.5 replacing its first: the five sequences of the
   --  repetition (6060200_07, 6060400_08, 5050400_02) end on it
   --  @req 6.6.2.3.3, 6.6.2.3.4, 6.6.2.3.5, 6.6.4.3.2
   procedure Evaluate_EoM (Ctx : R.Context_T; X1 : Boolean;
                           Req : in out Request_T)
     with Global => (In_Out => (EoM_Awaited, EoM_Due, EoM_Repeats),
                     Input  => (EoM_Since, EoM_S, R.State,
                                EVC_Position.State, EVC_Levels.State))
   is
      Old : constant Boolean := X1 or else EoM_Old_RBC (EoM_S);
   begin
      if not EoM_Awaited then
         return;
      end if;
      if not Up (EoM_S)
        or else (not Old
                 and then EVC_Position.Active_Cab = EVC_Position.No_Cab)
        or else (Old
                 and then not (EVC_Levels.Valid
                               and then EVC_Levels.Level = L2))
      then
         --  terminated (5.5.3.1.4 steps 3, 4), the desk closed: the end
         --  of the procedure (5.5.3.1.3); out of level 2 with the older
         --  rules, the RBC's request awaited without repetition
         EoM_Awaited := False;
      elsif Elapsed (EoM_Since, Ctx.Now_Ms) >= Repeat_Ms then
         if EoM_Repeats < Max_Repeats then
            EoM_Repeats := EoM_Repeats + 1;
            EoM_Due := True;
         else
            --  5.5.4.1.1: no reply after the last repetition
            EoM_Awaited := False;
            Req.Stop := True;
            Req.Session := EoM_S;
         end if;
      end if;
   end Evaluate_EoM;

   --  3.5.3.4 h), 3.5.3.4.2: the session of the driver's RBC data is
   --  awaited while one with Entry_RBC is being established, or is
   --  terminating or queued (Queued, Queued_RBC) to be opened after it;
   --  decision: the wait ends when it is established (3.5.3.7 d), when no
   --  session with that RBC is left or queued (the order refused, the
   --  set-up given up), when level 2 is left and in the modes where the
   --  selection is forgotten (EVC_Level_Sessions: SB, the end of mission;
   --  SL, PS, SF, IS, NP)
   --  @req 3.5.3.4.2
   procedure Evaluate_Entry (Ctx        : R.Context_T;
                             Queued     : Boolean;
                             Queued_RBC : R.RBC_Id_T)
     with Global => (In_Out => Entry_Waiting,
                     Input  => (Entry_RBC, R.State, EVC_Levels.State))
   is
      Any : Boolean := Queued and then Queued_RBC = Entry_RBC;
   begin
      if not Entry_Waiting then
         return;
      end if;
      for S in R.Session_T loop
         pragma Loop_Invariant (True);
         if R.Usable (S) and then R.Info (S).RBC = Entry_RBC then
            if Up (S) then
               Entry_Waiting := False;
               return;
            end if;
            Any := Any or else R.Info (S).State /= R.Idle;
         end if;
      end loop;
      Entry_Waiting := Any
        and then EVC_Levels.Valid and then EVC_Levels.Level = L2
        and then Ctx.Mode not in M_SB | M_SL | M_PS | M_SF | M_IS | M_NP;
   end Evaluate_Entry;

   procedure Evaluate (Ctx        : EVC_Radio.Context_T;
                       Queued     : Boolean;
                       Queued_RBC : EVC_Radio.RBC_Id_T;
                       X1_EoM     : Boolean;
                       Offered    : Boolean;
                       Short      : Boolean;
                       Req        : out Request_T) is
   begin
      Req := (others => <>);
      Evaluate_Entry (Ctx, Queued, Queued_RBC);
      Evaluate_SoM (Ctx, Queued, Queued_RBC, Offered, Short, Req);
      Evaluate_TD (Ctx);
      Evaluate_EoM (Ctx, X1_EoM, Req);
   end Evaluate;

   --  5.5.2.1, 5.5.2.3: the modes entered that end a mission (from PT:
   --  when a mission was going on, EVC_Mission.Mission)
   function Ends_Mission (From, To : EVC_Modes.Mode_T) return Boolean is
     ((To = M_SB
       and then (From in M_FS | M_AD | M_LS | M_OS | M_SM | M_UN | M_NL
                       | M_SR | M_RV | M_SN
                 or else (From = M_PT and then EVC_Mission.Mission)))
      or else
      (To = M_SH
       and then (From in M_FS | M_AD | M_LS | M_OS | M_SR | M_SM | M_SN
                       | M_UN
                 or else (From = M_PT and then EVC_Mission.Mission))));

   procedure Mode_Changed (From, To : EVC_Modes.Mode_T) is
      Sv  : constant R.Session_Ref_T := R.Supervising;
      EoM : constant Boolean := Ends_Mission (From, To);
   begin
      if EoM and then Sv /= R.No_Session and then Up (R.Session_T (Sv))
      then
         EoM_Due := True;
         EoM_S := R.Session_T (Sv);
         EoM_Repeats := 0;
         EoM_Awaited := False;
         EoM_Also := R.No_Session;
         --  3.15.1.3.4.1: connected to both RBCs, with both
         for S in R.Session_T loop
            pragma Loop_Invariant (True);
            if R.Session_Ref_T (S) /= Sv and then Up (S) then
               EoM_Also := R.Session_Ref_T (S);
            end if;
         end loop;
      end if;
   end Mode_Changed;

   --  8. The messages (8.6.1 129, 8.6.10 150, 8.6.15 157)

   subtype Writer_T is ETCS_Bits.Writer (128);

   --  Packet 11 (7.4.3.5) from the Train Data (3.18.3.4 a to i):
   --  L_TRAIN in m, V_MAXTRAIN in 5 km/h steps (the speed rounded to the
   --  km/h first), the traction systems of the bits of Voltages (bit k:
   --  M_VOLTAGE k, NID_CTRACTION 0), no National System; N_AXLE the
   --  installation datum (decision 6)
   --  @req 3.18.3.2 k), 3.18.3.4 i)
   function Train_Packet return ETCS_Train_Packets.P11.Packet_T
     with Global => EVC_Train_Data.State
   is
      Cat  : constant EVC_Train_Data.Categories_T :=
        EVC_Train_Data.Categories;
      Len  : constant Natural :=
        (if EVC_Train_Data.Data.Length in 0 .. 409_500
         then Natural (EVC_Train_Data.Data.Length) / 100 else 4095);
      Kmh  : constant Natural :=
        (Natural (EVC_Train_Data.Data.Max_Speed) * 36 + 500) / 1000;
      P    : ETCS_Train_Packets.P11.Packet_T;
      N    : Natural range 0 .. 5 := 0;
   begin
      P.NC_CDTRAIN := Cat.Cant_Deficiency;
      P.NC_TRAIN := Cat.Other;
      P.L_TRAIN := L_TRAIN_T (Natural'Min (Len, 4095));
      P.V_MAXTRAIN := V_MAXTRAIN_T (Natural'Min (Kmh / 5, 120));
      P.M_LOADINGGAUGE := Cat.Loading_Gauge;
      P.M_AXLELOADCAT := Cat.Axle_Load;
      P.M_AIRTIGHT := Cat.Airtight;
      P.N_AXLE := Cat.N_Axle;
      for V in 1 .. 5 loop
         pragma Loop_Invariant (N < V);
         if (Cat.Voltages / 2**V) mod 2 = 1 then
            N := N + 1;
            P.M_VOLTAGE_List (N) :=
              (M_VOLTAGE         => M_VOLTAGE_T (V),
               Has_NID_CTRACTION => True,
               NID_CTRACTION     => 0);
         end if;
      end loop;
      P.N_ITER := N_ITER_T (N);
      P.N_ITER_2 := 0;
      return P;
   end Train_Packet;

   --  NID_OPERATIONAL for the packet 11 to an RBC of X = 1 (6.6.3.4.5
   --  [3a], "the value stored on-board"): the train running number when
   --  valid, else FFFF FFFF ("Unknown" in 6.5.1.5.34.3)
   function Running_Number return NID_OPERATIONAL_T
     with Global => EVC_Mission.State
   is
   begin
      if EVC_Mission.TRN_Status = EVC_Mission.Valid then
         return NID_OPERATIONAL_T (EVC_JRU_Records.TRN_Code (EVC_Mission.TRN));
      else
         return 16#FFFF_FFFF#;
      end if;
   end Running_Number;

   --  The header of Kind (8.4.4.7.1) with T, NID_ENGINE and V5, then
   --  packet 0 (EVC_Position.Position_Report, 3.6.5.1.2), both for the
   --  version of the session S (the layout of the message by
   --  ETCS_Message.Write_Fields, the packet by EVC_Air_Gap.Encode_0)
   procedure Start (W    : in out Writer_T;
                    S    : R.Session_T;
                    Kind : Known_Message_T;
                    T    : T_TRAIN_T;
                    V5   : Unsigned_64;
                    Mode : EVC_Modes.Mode_T;
                    OK   : out Boolean)
     with Global => (Input => (R.State, EVC_Position.State,
                               EVC_Odometry.State, EVC_Levels.State))
   is
      V : ETCS_Message.Value_Array := (others => 0);
   begin
      ETCS_Bits.Clear (W);
      V (3) := Unsigned_64 (T);
      V (4) := Unsigned_64 (R.Engine_Id);
      V (5) := V5;
      --  in the layout of the session's version (the 150 of 1.0 .. 2.2
      --  without Q_DESK); no field of an older layout needs a value of
      --  its own in the messages written here
      ETCS_Message.Write_Fields
        (W, Kind, V,
         (if R.Info (S).Version_Known then Natural (R.Info (S).Version)
          else 48),
         (others => 0), OK);
      if OK then
         EVC_Air_Gap.Encode_0
           (EVC_Position.Position_Report (Mode, EVC_Levels.Level),
            R.Info (S).Version_Known, R.Info (S).Version, W, OK);
      end if;
   end Start;

   --  The padding and L_MESSAGE, then the message to the outbox of S
   procedure Finish_And_Send (W  : in out Writer_T;
                              S  : R.Session_T;
                              OK : in out Boolean)
     with Global => (In_Out => (R.State, R.Queue))
   is
   begin
      if OK then
         ETCS_Message.Finish (W, OK);
      end if;
      if OK then
         declare
            M : constant EVC_Bytes.Byte_Array := ETCS_Bits.Data (W);
         begin
            OK := EVC_Ports.Valid_RTM (M);
            if OK then
               R.Send (S, M);
            end if;
         end;
      end if;
   end Finish_And_Send;

   pragma Warnings
     (GNATprove, Off, """W"" is set by ""Finish_And_Send"" but not used*",
      Reason => "the writer of one message is not used after it");

   --  The Train Data are awaiting their acknowledgement (message 8); the
   --  session keeps the categories sent (4.8.3 [3] second bullet)
   procedure Await_TD (S    : R.Session_T; T : T_TRAIN_T;
                       Now  : R.Time_Ms_T;
                       Sent : Boolean)
     with Global => (In_Out => (R.State, N_TD, TD_Awaited, TD_Stamp,
                                TD_Since),
                     Input  => EVC_Train_Data.State)
   is
   begin
      R.Note_Train_Data_Sent (S, EVC_Train_Data.Categories);
      TD_Awaited (S) := True;
      --  3.16.3.3.2: the stamp EVC_Radio.Send gave the message
      TD_Stamp (S) :=
        (if Sent and then R.Info (S).Sent then R.Info (S).Last_Sent else T);
      TD_Since (S) := Now;
      R.Set_Train_Data_Acknowledged (False);
      if Sent then
         Bump (N_TD);
      end if;
   end Await_TD;

   --  A33, A34: the SoM position report with Q_STATUS, and packet 11
   --  when the Train Data are valid (decision 2), packet 10 when not
   --  but the safe consist length is available; to an RBC of X = 1, 2.0
   --  or 2.1 neither (their Train Data follow it, Produce), to one of
   --  X = 1 no packet 5; to an RBC of 2.2 the packet 11 but not the
   --  packet 10
   --  @req 5.4.3.2 A33, 5.4.3.2 A34
   --  @req 6.6.3.4.3.1, 6.6.5.3.5, 6.6.5.4.4, 6.6.5.5.4
   --  @req 6.6.5.5.6 Table-footnote [3], 6.6.3.4.5 Table-footnote [7]
   --  @req 6.6.5.3.7 Table-footnote [4], 6.6.5.4.6 Table-footnote [3]
   procedure Send_Report (S : R.Session_T; Ctx : R.Context_T; T : T_TRAIN_T)
     with Global => (In_Out => (R.State, R.Queue, N_TD, N_Rep, TD_Awaited,
                                TD_Stamp, TD_Since),
                     Output => Report_Valid,
                     Input  => (EVC_Position.State, EVC_Odometry.State,
                                EVC_Levels.State, EVC_Train_Data.State,
                                EVC_Mission.State))
   is
      Q  : constant Unsigned_64 :=
        (if not EVC_Position.LRBG.Valid then Q_Unknown
         elsif EVC_Position.Status = EVC_Position.Valid then Q_Valid
         elsif EVC_Position.Status = EVC_Position.Invalid then Q_Invalid
         else Q_Unknown);
      Old : constant Boolean := Train_Data_After_Report (S);
      TD  : constant Boolean := EVC_Train_Data.Valid and then not Old;
      W   : Writer_T;
      OK  : Boolean;
   begin
      Report_Valid := Q = Q_Valid;
      Start (W, S, Train_M157, T, Q, Ctx.Mode, OK);
      if OK and then TD then
         EVC_Air_Gap.Encode_11 (Train_Packet, R.Info (S).Version_Known,
                                R.Info (S).Version, Running_Number, W, OK);
      end if;
      --  5.4.3.2 A33, 3.18.4.5.4: the train running number when valid
      if OK and then EVC_Mission.TRN_Status = EVC_Mission.Valid
        and then not TRN_By_Train_Data (S)
      then
         ETCS_Train_Packets.P5.Encode
           ((NID_OPERATIONAL =>
               NID_OPERATIONAL_T (EVC_JRU_Records.TRN_Code (EVC_Mission.TRN)),
             others => <>), W, OK);
      end if;
      --  A33, A34: the safe consist length information when available
      --  while no valid Train Data is stored; never to an RBC below 2.3
      --  (6.6.3.4.5 [7], 6.6.5.5.6 [3])
      if OK and then not EVC_Train_Data.Valid
        and then not Consist_Deleted (S)
        and then EVC_Train_Data.Consist_Available
      then
         ETCS_Train_Packets.P10.Encode (Manoeuvre.Consist_Packet, W, OK);
      end if;
      Finish_And_Send (W, S, OK);
      if OK then
         Bump (N_Rep);
         if TD then
            Await_TD (S, T, Ctx.Now_Ms, Sent => True);
         end if;
      end if;
   end Send_Report;

   --  3.18.3.4: message 129 with packets 0 and 11
   procedure Send_TD (S : R.Session_T; Ctx : R.Context_T; T : T_TRAIN_T)
     with Global => (In_Out => (R.State, R.Queue, N_TD, TD_Awaited, TD_Stamp,
                                TD_Since),
                     Input  => (EVC_Position.State, EVC_Odometry.State,
                                EVC_Levels.State, EVC_Train_Data.State,
                                EVC_Mission.State))
   is
      W  : Writer_T;
      OK : Boolean;
   begin
      Start (W, S, Train_M129, T, 0, Ctx.Mode, OK);
      if OK then
         EVC_Air_Gap.Encode_11 (Train_Packet, R.Info (S).Version_Known,
                                R.Info (S).Version, Running_Number, W, OK);
      end if;
      Finish_And_Send (W, S, OK);
      --  a message that could not be built is not awaited: tried again
      --  at the next repetition time, as if sent
      Await_TD (S, T, Ctx.Now_Ms, Sent => OK);
   end Send_TD;

   --  5.5.3.1.3: message 150 with Q_DESK and packet 0 (8.6.10: Q_DESK
   --  1 when a desk is open, 7.5.1.102.2, as the cab status of the
   --  position knows it)
   procedure Send_EoM (S : R.Session_T; Ctx : R.Context_T; T : T_TRAIN_T)
     with Global => (In_Out => (R.State, R.Queue, N_EoM),
                     Output => (EoM_Awaited, EoM_Since),
                     Input  => (EVC_Position.State, EVC_Odometry.State,
                                EVC_Levels.State))
   is
      W  : Writer_T;
      OK : Boolean;
   begin
      Start (W, S, Train_M150, T,
             (if EVC_Position.Active_Cab = EVC_Position.No_Cab then 0
              else 1),
             Ctx.Mode, OK);
      Finish_And_Send (W, S, OK);
      EoM_Awaited := True;
      EoM_Since := Ctx.Now_Ms;
      if OK then
         Bump (N_EoM);
      end if;
   end Send_EoM;

   pragma Warnings
     (GNATprove, On, """W"" is set by ""Finish_And_Send"" but not used*");

   procedure Send_Train_Data (S : EVC_Radio.Session_T;
                              Ctx : EVC_Radio.Context_T)
   is
   begin
      if EVC_Train_Data.Valid then
         Send_TD (S, Ctx, R.T_Train_At (Ctx.Now_Ms));
      end if;
   end Send_Train_Data;

   procedure Produce (Ctx : EVC_Radio.Context_T) is
      T  : constant T_TRAIN_T := R.T_Train_At (Ctx.Now_Ms);
   begin
      if Step = Report_Due then
         if Up (SoM_S) then
            Send_Report (SoM_S, Ctx, T);
            --  6.6.3.4.3.1: valid Train Data immediately after the report
            if Train_Data_After_Report (SoM_S) and then EVC_Train_Data.Valid
            then
               Send_TD (SoM_S, Ctx, T);
            end if;
         end if;
         Step := Reported;
      end if;
      for S in R.Session_T loop
         pragma Loop_Invariant (True);
         if TD_Due (S) then
            TD_Due (S) := False;
            if Up (S) then
               Send_TD (S, Ctx, T);
            end if;
         end if;
      end loop;
      if EoM_Due then
         EoM_Due := False;
         if Up (EoM_S) then
            Send_EoM (EoM_S, Ctx, T);
         end if;
         if EoM_Also /= R.No_Session and then Up (R.Session_T (EoM_Also))
         then
            Send_EoM (R.Session_T (EoM_Also), Ctx, T);
         end if;
      end if;
      Confirm := False;
      Delete := False;
   end Produce;

end EVC_Sessions.Mission;
