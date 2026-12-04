--  ETCS on-board (EVC)
--  The mission data and the start and end of mission: SUBSET-026 5.4 (the
--  start of mission), 5.5 (the end of mission), the data of 5.4.2 the driver
--  enters (driver ID, train running number, Train Data), the acknowledgements
--  of the modes the start of mission proposes (4.6.3 [8], [58], [60]) and the
--  data of the mode Staff Responsible (4.4.11: the SR mode speed limit and the
--  SR distance, 4.6.3 [42]).
--
--  Data statuses (5.4.2.1): unknown, invalid, valid. Nothing is kept
--  over No Power (EVC_Core: Initialise is a cold start), so every datum
--  starts unknown; an entry makes it valid; entering a mode makes it
--  invalid or unknown as 4.10 says (Mode_Entered: driver ID and train
--  running number "TBR" in SB, deleted in SL; Train Data "TBR" in SB,
--  SH, SM and NL).
--
--  Start of mission (5.4.3.2). The procedure is engaged (S0) while the
--  mode is SB with a desk open (the RBC parts of level 2 are
--  EVC_Sessions.Mission's); its steps are the
--  DMI's dialogue (DMI 11.7.2, Table 49), so the on-board takes the
--  driver's entries when they come and answers 'Start' (S20):
--    - the driver ID (S1, and 5.4.5.3 b), the train running number (S1,
--      S13, 5.4.5.3 c), the Train Data (S12, 5.4.5.3 d) are taken in the
--      modes where 4.7.2 makes them available; the level (S2) is
--      EVC_Levels';
--    - 'Start' with the driver ID, the level and the Train Data valid
--      (5.4.5.3 h: 'Start' at S10 needs valid Train Data, not a train
--      running number): level 1 proposes Staff Responsible
--      (S24), level 0 Unfitted (S23), level NTC National System (S22);
--      in level 2 the on-board waits for the RBC (S21: an SR
--      authorisation proposes Staff Responsible, an MA allowing FS
--      changes the mode), and without a session proposes Staff
--      Responsible as 5.4.5.3 h) says;
--    - the driver's acknowledgement of the proposed mode is the
--      condition [8], [60] or [58] of 4.6.3 (Acknowledged).
--  In Post Trip, 'Start' in level 1 proposes Staff Responsible
--  (4.4.14.1.6). A proposal ends when a mode is entered, when the
--  procedure ends (5.4.3.2.1: the desk is closed) or when the driver
--  enters data again.
--  The desk closed during the start of mission (A.3.4.1.2 k): the
--  driver ID, the train running number and the Train Data are to be
--  revalidated, the other deletions of the column k are EVC_Core's
--  (Desk_Closed_In_SoM).
--
--  Train Data (3.18.3, 5.4.3.2 S12): the flexible entry of DMI Table 40
--  with the installation's fixed Train Data (EVC_Config.Fixed_Train_T);
--  the brake position from the "other international" train category
--  (7.5.1.84: passenger train, freight train in P, in G); an entry out
--  of the ranges of the variables of 7.5 (L_TRAIN, V_MAXTRAIN, NC_CDTRAIN,
--  NC_TRAIN, M_AXLELOADCAT, M_AIRTIGHT, M_LOADINGGAUGE) or of A.3.11
--  (the brake percentage, 10 to 250) is refused, and the Train Data
--  keep their status. 16#FF# ("no value") keeps the installation's
--  value of a category.
--
--  End of mission (5.5.2): entering SB from FS, AD, LS, OS, SM, UN, NL,
--  SR, PT, RV or SN, or SH from FS, AD, LS, OS, SR, SM, SN or UN (from
--  PT: when a mission was going on). Its first step is the deletions of
--  4.10; the RBC session steps are EVC_Sessions.Mission's.
--
--  Staff Responsible (4.4.11.1.3, 4.4.11.1.6.2, 4.4.11.1.6.3): entering
--  SR the national values V_NVSTFF and D_NVSTFF apply, the distance
--  counted from the entry (4.4.11.1.3.1 a, the virtual position of
--  3.6.7, EVC_Odometry); the driver's entry at standstill in SR (kind 3,
--  4.4.11.1.5) replaces both and restarts the distance (4.4.11.1.3.1 b).
--  The estimated front end beyond the end of the distance is the
--  condition [42] (with the override of 5.8, EVC_Procedures, not
--  active; the trip is EVC_Procedures', which reports its reason).

pragma Unevaluated_Use_Of_Old (Allow);

with EVC_Config;
with EVC_Driver_Requests;   use EVC_Driver_Requests;
with EVC_Distances;         use EVC_Distances;
with EVC_Modes;             use EVC_Modes;
with EVC_Odometry;
with EVC_Received;
with EVC_Supervision_Input; use EVC_Supervision_Input;
with EVC_Train_Data;
with Interfaces;            use Interfaces;

--  @req 3.6.1.6, 3.6.7.1 g), 3.11.3.3.2, 3.11.7.1, 3.11.7.1.3, A.3.4.1.3
--  @req A.3.4.1.3 a), A.3.4.1.3 b), A.3.4.1.3 c), A.3.4.1.3 d)
--  @req A.3.4.1.3 Table, A.3.11 Table, 4.4.7.1.4, 4.4.8.1.2, 4.4.11.1.3.1 a)
--  @req 4.4.11.1.3.1 b), 4.4.11.1.5, 4.4.11.1.5.2, 4.4.11.1.6.4
--  @req 4.4.11.1.6.4 a), 4.7.2.1.1, 4.7.2.1.2, 4.7.2.1.4 Table, 5.3.1.3
--  @req 5.4.3.2 D2, 5.4.3.2 D3, 5.4.3.2 D10, 5.4.3.2 D12, 5.4.3.2 S0
--  @req 5.4.3.2 S1, 5.4.3.2 S2, 5.4.3.2 S12, 5.4.3.2 S13, 5.4.3.2 S20
--  @req 5.4.3.2 S21, 5.4.3.2 S22, 5.4.3.2 S23, 5.4.3.2 S24, 5.4.3.2.1
--  @req 5.4.3.2.1 1st bullet, 5.4.3.2.1 2nd bullet, 5.4.3.3 Table, 5.4.5.3 b)
--  @req 5.4.5.3 c), 5.4.5.3 d), 5.4.5.3 e), 5.4.5.3 f), 5.4.5.3 h)
--  @req 5.4.5.3 h) 1st bullet, 5.4.5.3 h) 2nd bullet, 5.4.5.3 h) 3rd bullet
--  @req 5.4.5.3 h) 4th bullet, 5.4.5.3 h) 5th bullet, 5.8.2.1 c), 5.8.4.1 h)
--  @req 5.11.2.2 S140, 5.11.2.2 S140 a), 5.11.2.2 S140 b)
package EVC_Mission
  with SPARK_Mode => On,
       Abstract_State => State,
       Initializes => State
is

   --  5.4.2.1
   type Data_Status_T is (Unknown, Invalid, Valid);

   function Driver_ID_Status return Data_Status_T
     with Global => State;
   function Driver_ID return Text_T
     with Global => State;
   function TRN_Status return Data_Status_T
     with Global => State;
   --  the train running number (NID_OPERATIONAL, up to 8 digits)
   function TRN return Text_T
     with Global => State;
   --  the driver entered a valid train running number in this cycle (for
   --  the RBC, 3.18.4.5.4)
   function TRN_Entered return Boolean
     with Global => State;
   --  the valid train running number came from the RBC (3.18.4.5.4.1:
   --  not sent back to it)
   function TRN_From_RBC return Boolean
     with Global => State;

   --  3.18.4.5.1, 3.18.4.5.3: packet 140 of the last radio message
   --  (EVC_Received) taken as the train running number, while running
   --  too; a value that is not 1 to 8 digits (A.3.11) is ignored.
   --  Decision: taken from every message the session half passes to the
   --  authority half (EVC_Core.Read_Radio_Messages), in the modes of the
   --  driver's entry (4.7.2)
   --  @req 3.18.4.5.1, 3.18.4.5.3
   procedure Take_RBC_TRN (M : Mode_T)
     with Global => (Input => EVC_Received.Store, In_Out => State);
   --  the Train Data the driver entered in this cycle changed the train
   --  category, axle load category, loading gauge or traction system of
   --  the Train Data entered before (3.18.3.7)
   function Categories_Changed return Boolean
     with Global => State;
   --  The status of the Train Data (EVC_Train_Data keeps them and their
   --  validity; unknown until the first entry)
   function Train_Data_Status return Data_Status_T
     with Global => (State, EVC_Train_Data.State);

   --  5.4.3.2 S0: the start of mission is engaged
   function SoM_Engaged return Boolean
     with Global => State;
   --  5.4.6: a mission is going on
   function Mission return Boolean
     with Global => State;

   --  A mode proposed to the driver for acknowledgement (5.4.3.2 S22,
   --  S23, S24; 4.4.14.1.6), and the driver's acknowledgement of it in
   --  the cycle (4.6.3 [8], [58], [60])
   function Proposed return Boolean
     with Global => State;
   function Proposed_Mode return Mode_T
     with Global => State;
   function Acknowledged (M : Mode_T) return Boolean
     with Global => State;
   --  The driver's acknowledgement of a mode change of the cycle was the
   --  start of mission's (the procedures do not take it)
   function Ack_Taken return Boolean
     with Global => State;
   --  5.4.3.2 S21, 5.11.2.2 S150: 'Start' in level 2 sent the MA request
   --  and waits for the RBC's answer (DMI Table 50 S7: MSG_ONBOARD
   --  "waiting" 3)
   function Waiting_For_RBC return Boolean
     with Global => State;

   --  The driver validated Train Data in this cycle (5.4.3.2 S12; the
   --  re-validation of 5.17.2.2, EVC_Procedures)
   --  @req 5.17.2.2 S6
   function Train_Data_Validated return Boolean
     with Global => State;

   --  The desk was closed in this cycle during the start of mission
   --  (A.3.4.1.2 k)
   function Desk_Closed_In_SoM return Boolean
     with Global => State;

   --  5.4.3.2 D2 passed in this cycle: the driver ID entered or
   --  revalidated in SB during the start of mission
   function D2_Passed return Boolean
     with Global => State;

   --  Staff Responsible: the SR mode speed limit, the SR distance
   --  @req 4.4.11.1.3 a)
   function SR_Speed return Speed_Cms_T
     with Global => State;
   --  @req 4.4.11.1.3 b)
   function SR_Distance return EVC_Odometry.Virtual_T
     with Global => State;
   --  [42]: the estimated front end passed the end of the SR distance
   function SR_Distance_Passed return Boolean
     with Global => (State, EVC_Odometry.State);

   --  The SR distance last taken from a loop in SR (4.4.11.1.3.1 c)): the
   --  loop (NID_LOOP), the main signal's group its packet 13 names, and
   --  the order of reception (EVC_Location.Anchor_T.Seq) of the LRBG it
   --  was referred to, so that the group read after it is known
   --  (4.4.11.1.6.7); not Given outside SR and after Override
   type Loop_SR_T is record
      Given   : Boolean := False;
      NID_Loop : Natural := 0;
      Main_C  : Natural := 0;
      Main_BG : Natural := 0;
      Seq     : Natural := 0;
   end record;
   function Loop_SR return Loop_SR_T
     with Global => State;

   --  4.4.11.1.6.4: the number of SR authorisations of the RBC
   --  (Context_T.SR_Authorisations) taken before the SR distance of the
   --  loop of Loop_SR was received, as of the last Evaluate before it; 0
   --  when no loop's distance is Given. An RBC's distance is the last
   --  received when more were taken (EVC_Radio_Authority.SR_Distance_Of)
   function Loop_SR_After return Natural
     with Global => State;

   --  4.4.11.1.3.1 c), 4.4.11.1.6.4 b): in SR, the SR distance V given by
   --  the loop S (its end referred to the LRBG, kept as a frame position
   --  over a new LRBG, 4.4.11.1.3.1.1; not Active for D_SR "infinite")
   --  applies as the last value given by trackside; the national D_NVSTFF
   --  no longer changes it (4.4.11.1.6.4)
   --  @req 4.4.11.1.3.1 c)
   procedure Take_Loop_SR (S : Loop_SR_T; V : EVC_Odometry.Virtual_T;
                           M : Mode_T)
     with Global => (In_Out => State),
          Post => (if M = M_SR then Loop_SR = S
                                and then EVC_Odometry."=" (SR_Distance, V));

   --  4.4.20.1.5 to 4.4.20.1.7: the function "Continue Shunting on desk
   --  closure", enabled by the driver in SH (MSG_DRIVER_ACTION 19), active
   --  until SH is left (4.6.3 [26], [27])
   --  @req 4.4.20.1.5
   function Continue_Shunting return Boolean
     with Global => State;

   --  4.4.15.1.1.3: in NL, the non-leading input became "Non-leading not
   --  permitted" in this cycle (the driver is informed, EVC_Core)
   --  @req 4.4.15.1.1.3
   function NL_No_Longer_Permitted return Boolean
     with Global => State;

   --  3.18.3.3.1: after the start of mission, the driver is modifying or
   --  revalidating the Train Data: from the selection of 'Train data' in
   --  the Main window (DMI driver action 21) until the Train Data are
   --  entered, the window is left without them (action 22), a
   --  button of the Main window is selected (action 16), the mission
   --  ends or a mode in which the entry is not possible is entered
   --  (4.7.2). A train movement meanwhile commands the brake
   --  (EVC_Brake_Commands, released per 3.14.1.5)
   --  @req 3.14.1.5, 3.18.3.3.1
   function Modifying_Train_Data return Boolean
     with Global => State;

   --  4.4.11.1.5.1: the driver is entering the SR speed / distance limits
   --  in SR: from the window opened (DMI driver action 23) until the data
   --  are entered (MSG_DRIVER_DATA kind 3), the window is left (action
   --  24) or SR is left. A train movement meanwhile commands the brake
   --  (EVC_Brake_Commands, as for 3.18.3.3.1)
   --  @req 3.14.1.5, 4.4.11.1.5.1
   function Entering_SR_Data return Boolean
     with Global => State;

   --  5.4.3.2 S1, S10, S20, 5.4.5.3 i): the steps of the start of mission
   --  at which the driver may set or remove a Virtual Balise Cover.
   --  Decision: the step is read from the statuses the on-board holds,
   --  not kept as a state of its own: S1 the driver ID not valid; S10 and
   --  S20 the driver ID and the level (Level_Valid, EVC_Levels') valid
   --  (D2 and S2 passed), not during the Train Data entry (S12: from the
   --  driver's 'Train data', DMI action 21, until the data are entered
   --  or the window is left), not with the Train Data valid and the train
   --  running number not (S13, D12), not after 'Start' (S21 to S24);
   --  Radio_Step, the caller's, the other steps that are neither S10 nor
   --  S20 (EVC_Core.Inputs.VBC_Entry_Taken: the session being opened and
   --  the registration as long as the DMI is told to wait, S11, the
   --  acknowledgement of S25)
   --  @req 5.4.5.3 i)
   function VBC_Step (Level_Valid, Radio_Step : Boolean) return Boolean
     with Global => (State, EVC_Train_Data.State);

   --  Juridical recording (EVC_Ports, event 41: the mission): kind
   --  (byte 2), two bytes

   --  1 driver ID entered (its length), 2 train running number entered,
   --  3 Train Data entered (the length in m / 100, the brake
   --  percentage / 2), 4 an entry refused (the kind of MSG_DRIVER_DATA),
   --  5 'Start' (1 a mode proposed, 0 refused), 6 a mode proposed
   --  (EVC_Modes.Mode_T'Pos), 7 acknowledged (the mode), 8 start of
   --  mission engaged (1) or ended (0), 9 mission started (the mode),
   --  10 end of mission (the mode), 11 SR speed and distance entered
   --  (km/h / 5, m / 100 saturated at 255), 12 "Continue Shunting on desk
   --  closure" enabled (1) or ended (0), 13 non-leading no longer
   --  permitted in NL
   Event_Driver_ID  : constant := 1;
   Event_TRN        : constant := 2;
   Event_Train_Data : constant := 3;
   Event_Refused    : constant := 4;
   Event_Start      : constant := 5;
   Event_Proposed   : constant := 6;
   Event_Acked      : constant := 7;
   Event_SoM        : constant := 8;
   Event_Mission    : constant := 9;
   Event_EoM        : constant := 10;
   Event_SR_Data    : constant := 11;
   Event_Continue   : constant := 12;
   Event_NL_Lost    : constant := 13;

   type Event_T is record
      Kind, B3, B4 : Unsigned_8 := 0;
   end record;
   Max_Events : constant := 8;
   function Event_Count return Natural
     with Global => State,
          Post => Event_Count'Result <= Max_Events;
   function Event (I : Positive) return Event_T
     with Global => State,
          Pre => I <= Event_Count;

   --  Operations

   type Context_T is record
      Mode        : Mode_T := M_SB;
      Level_Valid : Boolean := False;
      Level       : Level_T := L0;
      Standstill  : Boolean := True;
      Desk_Open   : Boolean := False;
      --  the non-leading input (4.4.15.1.1.3)
      Non_Leading : Boolean := False;
      --  the train orientation (the sense of the SR distance, 3.6.7)
      Sense       : Sense_T := Plus;
      --  the national values of SR (A.3.2, packet 3)
      V_NVSTFF    : Speed_Cms_T := 0;
      D_NVSTFF    : Length_T := Max_Cm;
      --  the session with the supervising RBC is
      --  established (EVC_Radio.In_Communication; 5.4.5.3 h)
      In_Communication : Boolean := False;
      --  the SR authorisations (message 2) taken
      --  since the power-up (EVC_Radio_Authority.SR_Authorisations); a
      --  change while 'Start' waits at S21 / S150 is E26 (5.4.3.2,
      --  5.11.2.2)
      SR_Authorisations : Natural := 0;
      --  the acknowledgement of a mode
      --  profile at the train's position asked in SB / PT in level 2
      --  (EVC_Procedures.Ack_Requested, 5.7.4.1, 5.9.5.1, 5.19.5.1): an MA
      --  with a mode profile while 'Start' waits is E27 (5.4.3.2) / S150
      --  b) (5.11.2.2)
      Profile_Ack : Boolean := False;
      --  the MAs by radio accepted since the
      --  power-up (EVC_Radio_Authority.Radio_MAs_Accepted); a change after
      --  an SR proposal of E26 is the MA of the message 2's cycle (5.4.3.2)
      Radio_MAs   : Natural := 0;
      --  the national value permitting the driver to change the driver
      --  ID while the train is running (M_NVDERUN, 3.18.4.1.2)
      ID_Running  : Boolean := True;
   end record;

   --  Power-up: every datum unknown, no mission
   procedure Clear
     with Global => (Output => State, Proof_In => EVC_Train_Data.State),
          Post => Driver_ID_Status = Unknown and then TRN_Status = Unknown
                  and then Train_Data_Status = Unknown
                  and then not Proposed and then not Mission
                  and then not SoM_Engaged and then Event_Count = 0;

   --  One cycle, the driver's requests of the cycle (EVC_Driver_Requests)
   --  in the context C: the entries, 'Start', the acknowledgements, the
   --  start of mission, the SR distance
   procedure Evaluate (C : Context_T)
     with Global => (In_Out => (State, EVC_Train_Data.State),
                     Input  => (EVC_Driver_Requests.State,
                                EVC_Odometry.State, EVC_Config.State));

   --  4.4.11.1.6.5, 4.4.11.1.3.1 a): "Override" selected in SR: the SR
   --  mode speed limit and the SR distance the driver entered are
   --  deleted, the national values of C apply, the SR distance counted
   --  from now (event 11 with the national values)
   --  @req 4.4.11.1.6.5
   procedure Override_In_SR (C : Context_T)
     with Global => (In_Out => State, Input => EVC_Odometry.State);

   --  For the tests of the hosts (EVC_Core.Set_Mode_For_Test): the mode
   --  is set to M without a transition; in SR the SR mode speed limit and
   --  the SR distance of the national values apply from here, as on
   --  entering SR (4.4.11.1.3.1 a). No event is recorded.
   procedure Set_For_Test (M : Mode_T; C : Context_T)
     with Global => (In_Out => State, Input => EVC_Odometry.State);

   --  The mode machine took the transition From -> To (4.10, 5.4.6,
   --  5.5.2, 4.4.11)
   --  @req 4.4.11.1.6.2, 4.4.11.1.6.3, 4.4.20.1.7, 4.10.1.3, 4.10.1.3 a)
   --  @req 4.10.1.3 b), 4.10.1.3 c), 4.10.1.3 d), 4.10.1.3 e), 4.10.1.3 Table
   --  @req 4.10.1.3 Table-footnote [1], 5.6.2.2 A100, 5.6.2.2 D040
   procedure Mode_Entered (From, To : Mode_T; C : Context_T)
     with Global => (In_Out => (State, EVC_Train_Data.State),
                     Input  => EVC_Odometry.State),
          Post => not Proposed;

end EVC_Mission;
