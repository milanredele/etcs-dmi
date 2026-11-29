--  ETCS on-board (EVC)
--  The procedures of SUBSET-026 chapter 5 around the modes: shunting
--  initiated by the driver and ordered by the trackside (5.6, 5.7) with
--  Passive Shunting, override (5.8, with 3.11.10), On Sight (5.9), train
--  trip and post trip (5.11), reversing (5.13), passing a level crossing
--  not protected (5.16), changing Train Data from sources different from
--  the driver (5.17), Limited Supervision (5.19), the exit of supervised
--  manoeuvre (5.21), the inhibition of the BTM alarm reaction (5.22) and
--  the mode related speed restrictions of 3.11.7. The text messages of
--  3.12.3 are EVC_Text_Messages; 5.18 and 5.20 are EVC_Track_Conditions.
--
--  Entry points in the cycle of EVC_Core:
--  - Evaluate, between the supervision and the mode machine, with the
--    context of the cycle (Context_T: mode, level, desk, train interface,
--    the filters of 4.8), the snapshot and the supervision's result,
--    writes State: the packets the procedures own (132, 135, 49, 137,
--    138, 139; 73 and 74 to EVC_Text_Messages), the override (5.8.2.1,
--    5.8.3.1.1, 5.8.4.1 a to h), the mode profile against the train
--    position (the areas and the requests for acknowledgement, never
--    taken back: 5.7.3.3, 5.9.3.4, 5.19.3.4), the trip conditions and the
--    linking reaction (3.16.2.3, 3.14.1.6), post trip, reversing, the BTM
--    alarm, the level crossing (5.16), the Train Data of another source
--    (5.17), then the conditions of 4.6.3 of this unit (Condition);
--  - Mode_Changed, from EVC_Core's Enter_Mode, does what entering the
--    mode means here (the trip of 5.11 A025 / A035, the end of override
--    5.8.4.1 i, the acknowledgement asked, the brake reasons of 4.12);
--  - Train_Data_Revalidated when the driver validates Train Data
--    (5.17.2.2);
--  - Brake_Demand (3.14.1.3, 3.14.1.6, 3.14.1.7.1 to 3.14.1.7.4,
--    4.4.13.1.2) and the queries, read by the outputs (DMI, JRU).
--
--  Every trip condition of 4.6.3 is computed here, those of the levels
--  and of SR included ([39], [42], [67]), so that the reason of a trip
--  (4.4.13.1.3) is the condition of the transition the mode machine took.
--  "Continue Shunting on desk closure" is EVC_Mission's ([26], [27]).
--  An acknowledgement of a mode that the start of mission took is not
--  the procedures'.
--
--  Positions are frame positions of the odometer frame (EVC_Distances),
--  "ahead" the sense of the snapshot. Decision: the locations kept (the
--  former EOA, the reversing area, the start of the post trip movement,
--  the substitution of a level crossing) are taken when the information
--  is received or the procedure starts and not relocated with the
--  reference balise group: the relocation moves a location by less than
--  the confidence interval it already had.
--
--  The radio units detect T_NVCONTACT [41], a group not listed in SR
--  [36] and the unconditional emergency stop [20]; this unit turns them
--  into the trip. Not in this unit: the Shunting and Supervised
--  Manoeuvre requests of level 2, the balise beyond the EOA in release
--  speed monitoring [11]; the National System ([35], [38], [63]: out of
--  scope, PLAN.md); the automatic triggering of 5.22.3.1.

pragma Unevaluated_Use_Of_Old (Allow);

with ETCS_Bits;
with ETCS_Catalogue;
with EVC_Acceptance;
with EVC_Brake_Commands;
with EVC_Distances;         use EVC_Distances;
with EVC_Modes;             use EVC_Modes;
with EVC_Movement_Authority;
with EVC_Origins;
with EVC_Position;
with EVC_Driver_Requests;
with EVC_SDM;
with EVC_Radio_Authority;
with EVC_Sessions;
with EVC_Stored_Information;
with EVC_Supervision_Input; use EVC_Supervision_Input;
with EVC_Track_Conditions;
with EVC_Track_Description;
with Interfaces;            use Interfaces;

--  @req 3.4.4.4.7, 3.6.1.6, 3.6.3.1.3, 3.6.3.1.4, 3.6.4.2.4
--  @req 3.6.4.2.4 Table 2a, 3.11.6.4, 3.13.10.2.6, 3.13.10.2.6 a), 3.13.10.2.7
--  @req 3.14.1.3, 3.14.1.7.3, 3.14.1.8, 3.14.1.10, 3.14.3.1, 3.15.4.2.1
--  @req 3.16.3.4.4, 3.17.3.5 d), 4.4.11.1.3, 4.4.11.1.3 c), 4.4.11.1.3 d)
--  @req 4.4.12.1.2, 4.4.19.1.2, 4.6.3 Table, 4.7.2.1.1, 4.7.2.1.2
--  @req 4.7.2.1.4 Table, 5.4.3.2 S10, 5.4.5.3 g), 5.6.2.2 D020, 5.6.2.2 E015
--  @req 5.7.3.3, 5.8.3.1 b), 5.8.3.6, 5.9.2.2, 5.9.2.7, 5.9.3.4, 5.9.3.6
--  @req 5.9.3.7, 5.9.6.1.1, 5.11.2.2 A140, 5.11.2.2 A145, 5.11.2.2 D085
--  @req 5.11.2.2 D090, 5.11.2.2 S010, 5.11.2.2 S140 d), 5.11.4.2, 5.13.1.4
--  @req 5.19.1.2, 5.19.2.1, 5.19.2.2, 5.19.2.3, 5.19.2.7, 5.19.3.2
--  @req 5.19.3.2 a), 5.19.3.2 b), 5.19.3.2 c), 5.19.3.4, 5.19.3.6, 5.19.3.7
--  @req 5.19.6.1.1
package EVC_Procedures
  with SPARK_Mode => On,
       Abstract_State => State,
       Initializes => State
is

   --  The context of a cycle

   type Context_T is record
      Mode             : Mode_T := M_SB;
      --  the stored level and whether it is valid (5.4.3.2 D2)
      Level_Valid      : Boolean := False;
      Level            : Level_T := L0;
      --  4.6.3 [34], [61], [71], [39]: the level switched to 1 or 2 in
      --  this cycle; [67]: to 1 (EVC_Levels)
      Level_Switched   : Boolean := False;
      Switched_To_L1   : Boolean := False;
      --  a desk is open (SUBSET-034 2.5.1: a cab is active)
      Desk_Open        : Boolean := False;
      --  SUBSET-034 2.2.2: "Passive shunting permitted"
      Passive_Shunting : Boolean := False;
      --  SUBSET-034 2.5.2: the direction controller of the active desk
      Controller       : EVC_Brake_Commands.Controller_T :=
        EVC_Brake_Commands.Unknown;
      --  3.18.3: valid Train Data are stored; 3.18.4 the train running
      --  number is valid (5.8.2.1 c)
      Train_Data_Valid : Boolean := True;
      TRN_Valid        : Boolean := True;
      --  5.4.5.3 a): the driver's 'Start' of the start of mission taken,
      --  the RBC's answer awaited or a mode proposed (5.4.3.2 S21 to
      --  S25): Override is offered in Stand By only at S10 and S20
      SoM_Started      : Boolean := False;
      --  5.4.5.3 a), 5.4.3.2 S11: the Train Data sent to the RBC and its
      --  acknowledgement awaited (EVC_Sessions.Train_Data_Awaited): in
      --  Stand By not S10 nor S20
      TD_Ack_Awaited   : Boolean := False;
      --  5.4.5.3 a), 5.4.3.2 S4, A31, D31: the registration or the session
      --  of the start of mission awaited (EVC_Sessions.SoM_Opening,
      --  SoM_Awaiting_Registration), also after S20 left by 5.4.5.3 e) or
      --  j) with the Train Data still valid: in Stand By not S10 nor S20
      SoM_Opening      : Boolean := False;
      --  the speed the override is compared with (5.8.2.1 a): the
      --  estimated speed, the train speed of the speed monitoring and of
      --  the driver's indication (3.13.10.2.1)
      Speed_Est        : Speed_Cms_T := 0;
      --  the balise antenna from the front end of the engine, cm (the
      --  min safe antenna position of [12] and [43])
      Antenna_Offset   : Length_T := 0;
      --  3.14.1.5 kind of acknowledgement of a brake release (DMI ack
      --  kind 5) in this cycle that the brake commands of 3.14.1.5 did
      --  not take (EVC_Core)
      Brake_Release_Ack : Boolean := False;
      --  the on-board time, ms
      Now_Ms           : Unsigned_64 := 0;
      --  5.17.2.2, new input information: a change of it from the train
      --  interface that affects Train Data in this cycle (EVC_Ports, TIU
      --  input 13), whether the data need the driver's validation (D0)
      --  and whether they are the train category, axle load category,
      --  traction systems or loading gauge (D1)
      TD_Change        : Boolean := False;
      TD_Validation    : Boolean := False;
      TD_Category      : Boolean := False;
      --  5.17.2.2 D5: an MA and a track description of an RBC are stored
      --  for an ordered level 2 or RBC transition
      --  (EVC_Radio_Authority.Buffered_MA_Stored)
      TD_RBC_Stored    : Boolean := False;
      --  4.6.3 [42], 5.8.4.1 h): the estimated front end passed the end
      --  of the SR distance (EVC_Mission)
      SR_Distance_Passed : Boolean := False;
      --  4.4.11.1.3 d): the groups passed in the cycle are in the list of
      --  expected balise groups in SR of the RBC (EVC_Radio_Authority):
      --  their "stop if in SR" does not trip
      SR_Listed        : Boolean := False;
      --  6.6.2.2.1, 6.6.2.2.2: operating with X = 1, "stop if in SR"
      --  trips whatever that list holds (EVC_System_Version.Rules_T)
      SR_Stop_Always   : Boolean := False;
      --  5.8.4.1 g): with that list stored, a group passed in the cycle
      --  is not in it (EVC_Radio_Authority)
      SR_Unlisted      : Boolean := False;
      --  5.8.4.1 f): in level 2, an MA of the RBC accepted in the cycle
      --  (EVC_Stored_Information)
      Radio_MA_L2      : Boolean := False;
      --  the driver acknowledged a mode change in this cycle and the
      --  start of mission did not take it (EVC_Mission: the mode it
      --  proposed)
      Mode_Ack         : Boolean := False;
      --  4.8: the context of the filters for the information this unit
      --  takes from the balise groups (EVC_Acceptance)
      Filters          : EVC_Acceptance.Context_T;
   end record;

   --  The conditions of 4.6.3 this half computes

   subtype Condition_T is Positive range 1 .. 84;

   --  Whether condition C of 4.6.3 holds in the cycle (computed by
   --  Evaluate; the conditions of the other half are False here)
   function Condition (C : Condition_T) return Boolean
     with Global => State;

   --  Train trip (5.11)

   --  The reason of the train trip (4.4.13.1.3), with the condition of
   --  4.6.3 it comes from
   type Trip_Reason_T is
     (No_Trip,
      EOA_Passed,            -- [12], [16]
      Trip_Order,            -- [18]
      Former_EOA_Passed,     -- [43]
      Linking_Error,         -- [17]
      Wrong_Direction,       -- [66]
      SH_Stop_Order,         -- [49]
      SH_Balise_Not_Listed,  -- [52]
      SR_Stop_Order,         -- [54]
      Version_Not_Supported, -- [65]
      No_Track_Description,  -- [69]
      SR_Distance_Passed,    -- [42]
      No_MA_Level_Switch,    -- [39], [67]
      --  T_NVCONTACT passed, reaction train trip (3.16.3.4,
      --  EVC_Sessions)
      Communication_Lost,    -- [41]
      --  a group not in the list of expected balise groups in
      --  SR of the RBC (4.4.11.1.3 c, EVC_Radio_Authority)
      SR_Balise_Not_Listed,  -- [36]
      --  an unconditional emergency stop accepted (3.10.2.3,
      --  EVC_Radio_Authority)
      Emergency_Stop);       -- [20]

   function Trip_Reason return Trip_Reason_T
     with Global => State;

   --  Override (5.8)

   function Override_Active return Boolean
     with Global => State;

   --  What the DMI is told

   --  A request for the acknowledgement of a mode is displayed (On
   --  Sight, Shunting, Limited Supervision, Reversing, Trip)
   function Ack_Requested return Boolean
     with Global => State;
   function Ack_Mode return Mode_T
     with Global => State;

   --  5.8.3.7: the status "override active"
   --  @req 5.8.3.7, 5.8.3.7.2
   function Override_Indicated return Boolean
     with Global => State;

   --  5.8.2.1 a) to c), 5.4.5.3 a): the driver may select "Override",
   --  as the cycle's override step judged it (the answer a selection
   --  of this cycle got), so that the DMI enables its EOA button only
   --  where the selection is taken (DMI 11.2.2.4 Table 34 #1)
   --  @req 5.8.2.1, 5.8.2.1 a), 5.8.2.1 b), 5.8.2.1 c)
   function Override_Selectable return Boolean
     with Global => State;

   --  5.17.2.2 S6: the driver is requested to re-enter or re-validate
   --  the Train Data (the Train Data entry of EVC_Mission; the data
   --  validated end the request: Train_Data_Revalidated)
   --  @req 5.17.2.2 S6
   function Train_Data_Revalidation return Boolean
     with Global => State;

   --  5.17.2.2 A7 after A1 or A5 in the last cycle, the train
   --  configuration of the train interface having changed the train
   --  category, axle load category, traction systems or loading gauge
   --  (its category bit) at standstill: 3.18.3.7 applies (EVC_Core)
   --  @req 5.17.2.2 A7
   function Train_Data_Categories_Changed return Boolean
     with Global => State;

   --  5.17.2.2 A7 after A1 or A5 in the last cycle (the train
   --  configuration of the train interface changed the Train Data), and
   --  the train at standstill then (EVC_Core: the Train Data of the
   --  configuration's set, 3.18.3.4, 3.18.3.7, 3.18.3.8)
   --  @req 5.17.2.2 A7
   function Train_Data_Changed_By_Interface return Boolean
     with Global => State;
   function Train_Data_Changed_At_Standstill return Boolean
     with Global => State;

   --  3.15.4.7: reversing is permitted (MSG_STATUS reversing)
   function Reversing_Possible return Boolean
     with Global => State;

   --  a reversing area (packet 138) is stored
   function Reversing_Area_Known return Boolean
     with Global => State;

   --  4.4.18.1.5: in RV, the remaining distance to run in m (the
   --  estimated front end to the end of the distance allowed, 3.15.4.2.1,
   --  at most 32766), of the last cycle of the procedures; No_RV_Distance
   --  outside RV or without a limit
   No_RV_Distance : constant Interfaces.Unsigned_32 := 16#FFFF_FFFF#;
   --  @req 4.4.18.1.5
   function RV_Distance_Left return Interfaces.Unsigned_32
     with Global => State;

   --  a list of balise groups for the SH area (packet 49) is stored
   function SH_List_Stored return Boolean
     with Global => State;

   --  5.22.4.1: the inhibition of the BTM alarm reaction is active
   --  (MSG_ONBOARD train bit 4)
   --  @req 5.22.4.1
   function BMM_Inhibited return Boolean
     with Global => State;

   --  The BTM alarm's safety reaction of the last cycle, a fault that
   --  affects safety: the mode machine answers 4.6.3 [13] with it
   --  (EVC_Transition_Conditions.Holds), System Failure follows
   --  @req 3.15.7.6
   function BTM_Alarm_Failure return Boolean
     with Global => State;

   --  EVC_Core.Supervise_BTM_Alarm gives its verdict of the cycle
   procedure Set_BTM_Alarm_Failure (Raised : Boolean)
     with Global => (In_Out => State),
          Post => BTM_Alarm_Failure = Raised
                  and then BMM_Inhibited = BMM_Inhibited'Old
                  and then Brake_Demand = Brake_Demand'Old;

   --  The system status messages of the catalogue of DMI chapter 15
   --  that started or ended in the cycle (MSG_SYSTEM_STATUS: entry, event
   --  0 start, 1 end, 2 the event that starts its 30 s)
   Max_Status_Events : constant := 8;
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

   --  What the train interface is told

   --  The service brake commands of the procedures, one per source, each
   --  with its own revocation condition (3.13.10.2.2): Mode_Ack a mode
   --  change ordered from trackside not acknowledged (5.7.2.4, 5.9.2.4,
   --  5.19.2.4; released by the acknowledgement, 3.14.1.7.3), Reverse_PT
   --  the reverse movement distance of PT overpassed (4.4.14.1.3; at
   --  standstill after the acknowledgement, 3.14.1.7.4), Linking the
   --  linking reaction and the balise group message consistency
   --  (3.4.4.2.3 b), 3.16.2.4.4, 3.16.2.5.1; at standstill, 3.14.1.6),
   --  Consist the safe consist length lost (4.4.21.1.12; at standstill,
   --  3.14.1.7.6), Train_Data the Train Data changed by another source
   --  while running (5.17.2.2 S2, S4; at standstill after the
   --  acknowledgement, 3.14.1.7.2)
   type Procedure_SB_T is
     (Mode_Ack, Reverse_PT, Linking, Consist, Train_Data);
   type Procedure_SBs_T is array (Procedure_SB_T) of Boolean;

   --  The brake commands of the procedures, with their reasons
   type Brake_Demand_T is record
      EB              : Boolean := False;
      SB              : Procedure_SBs_T := (others => False);
      --  3.14.1.3, 4.4.13.1.2: the trip
      Trip            : Boolean := False;
      --  3.14.1.7.3: a mode change ordered from trackside not
      --  acknowledged (the brake indication "applied because an
      --  acknowledgement is pending", MSG_STATUS brake 3)
      Ack_Missing     : Boolean := False;
      --  3.14.1.6, 3.14.1.7.1, 3.14.1.7.4: the linking reaction, the
      --  reverse movement distances of RV and PT; 5.17.2.2 S2, S4: the
      --  Train Data changed by another source
      Other           : Boolean := False;
      --  3.14.1.9: the acknowledgement of the release is asked
      Ack_Required    : Boolean := False;
   end record;

   --  A service brake command of the procedures is specified
   function Any_SB (D : Brake_Demand_T) return Boolean is
     (for some P in Procedure_SB_T => D.SB (P));

   --  @req 4.4.13.1.2
   function Brake_Demand return Brake_Demand_T
     with Global => State,
          Post => (if Brake_Demand'Result.Trip
                   then Brake_Demand'Result.EB);

   --  The mode related speed restrictions (3.11.7, 3.11.10)

   --  The mode related speed restriction of the mode M (4.5.2 Figure 1):
   --  the national value of the mode, or the speed the trackside gave
   --  (3.11.7.1.1: the mode profile; 3.11.7.1.2: the reversing
   --  supervision information in RV, V_SM of the Supervised Manoeuvre
   --  authorisation in SM), in SR SR_Speed (the SR mode speed limit of
   --  EVC_Mission: V_NVSTFF or the driver's, 4.4.11.1.3); No_Speed_Limit
   --  for a mode without one. The override speed is not in it.
   function Own_Mode_Speed (M        : Mode_T;
                            NV       : National_Values_T;
                            SR_Speed : Speed_Cms_T) return Speed_Cms_T
     with Global => (State, EVC_Radio_Authority.State),
          Post   => (if M = M_SM
                     then Natural (Own_Mode_Speed'Result)
                          = EVC_Radio_Authority.SM_Speed);

   --  The ceiling of the MRSP of the mode M: its mode related speed
   --  restriction (Own_Mode_Speed), and in SH, SR and UN the override
   --  speed limit under it while the override function is active
   --  (3.11.10.1, only in levels 0, 1 and 2: 5.8.3.6). Decision: the row
   --  "Override related speed restriction" of 4.5.2 Figure 1 (3.13.7.2)
   --  has its cells in SH, SR and UN only, and an empty cell means the
   --  function's requirements shall not apply (4.5.2.1): in any other
   --  mode the override speed is no element of the ceiling, although the
   --  override itself (the trip suppression) may still be active there,
   --  in SB after [28] and in NL after [46], where no end condition of
   --  5.8.4.1 holds. The one source of Snapshot_T.Mode_Speed (EVC_Core).
   --  @req 3.11.7.1, 3.11.7.1.1, 3.11.10.1, 3.15.4.5, 4.4.8.1.1
   --  @req 4.4.8.1.1 a), 4.4.18.1.3, 4.4.20.1.3, 4.4.21.1.8, 5.8.3.6
   --  @req 4.5.2.2 Table
   function Mode_Speed (M        : Mode_T;
                        NV       : National_Values_T;
                        SR_Speed : Speed_Cms_T) return Speed_Cms_T
     with Global => (State, EVC_Radio_Authority.State),
          --  a ceiling speed in SH, SM, LS, OS, SR, UN and RV (4.5.2
          --  Figure 1, the row of the mode related speed restriction) when
          --  the speeds it is taken from are below No_Speed_Limit, as
          --  7.5.1 bounds the national values
          Post   => (if Mode_Inputs_Below (M, NV, SR_Speed)
                     then Mode_Speed'Result < No_Speed_Limit)
                    --  4.5.2 Figure 1, the row of the override related
                    --  speed restriction: the override speed under the
                    --  mode's own in SH, SR and UN while the override is
                    --  active in levels 0, 1 and 2 (3.11.10.1, 5.8.3.6);
                    --  in every other mode the mode's own speed, whatever
                    --  the override (4.5.2.1)
                    and then
                    (if M in M_SH | M_SR | M_UN and then Override_Indicated
                     then Mode_Speed'Result
                          = Speed_Cms_T'Min
                              (Own_Mode_Speed (M, NV, SR_Speed),
                               NV.V_NVSUPOVTRP)
                     else Mode_Speed'Result
                          = Own_Mode_Speed (M, NV, SR_Speed))
                    --  3.11.7.1.2: in SM the speed limit given from
                    --  trackside, V_SM of the authorisation in force
                    and then
                    (if M = M_SM
                     then Natural (Mode_Speed'Result)
                          = EVC_Radio_Authority.SM_Speed);

   --  The speeds the ceiling of mode M is taken from are below
   --  No_Speed_Limit: the national value of the mode (7.5.1: at most
   --  600 km/h), the SR speed, the speed of the reversing supervision
   --  information (3.11.7.1.2), V_SM in SM (3.11.7.1.2, 7.5.1.170.1);
   --  False for a mode without a ceiling speed
   function Mode_Inputs_Below (M        : Mode_T;
                               NV       : National_Values_T;
                               SR_Speed : Speed_Cms_T) return Boolean
     with Ghost, Global => (State, EVC_Radio_Authority.State);

   --  Juridical recording (EVC_Ports: event 23, procedures)

   Max_Events : constant := 8;
   type Event_T is record
      Kind, B3, B4 : Unsigned_8 := 0;
   end record;
   function Event_Count return Natural
     with Global => State,
          Post => Event_Count'Result <= Max_Events;
   function Event (I : Positive) return Event_T
     with Global => State,
          Pre => I <= Event_Count;

   --  The kinds of event 23 (byte 2): 1 train trip (byte 3 the reason,
   --  Trip_Reason_T'Pos), 2 override started (byte 3 1: started again,
   --  5.8.3.9), 3 override ended (byte 3 the condition of 5.8.4.1, 1 for
   --  a) .. 9 for i)), 4 acknowledgement requested (byte 3 the mode,
   --  Mode_T'Pos; byte 4 1: after the transition, with the service brake
   --  after T_ACK), 5 acknowledged, 6 brake of the procedures commanded
   --  or released (byte 3 EB, byte 4 SB), 7 shunting information (byte 3
   --  1 stop shunting on desk opening stored, 2 a list of balise groups
   --  for the SH area stored, byte 4 its length; 3 danger for shunting
   --  "stop"), 8 reversing (byte 3 1 area stored, 2 supervision stored,
   --  3 reversing possible, 4 the distance overpassed), 9 BTM alarm
   --  reaction inhibition (byte 3 1 started, 0 ended), 10 post trip
   --  distance overpassed, 11 Train Data changed by another source
   --  (5.17: byte 3 1 the change detected, 2 the driver informed (A1),
   --  3 the service brake commanded (S2, S4), 4 released (A5, A6), 5
   --  the re-validation requested (S6), 6 considered changed (A7))
   Event_Trip           : constant := 1;
   Event_Override_Start : constant := 2;
   Event_Override_End   : constant := 3;
   Event_Ack_Request    : constant := 4;
   Event_Ack_Given      : constant := 5;
   Event_Brake          : constant := 6;
   Event_Shunting       : constant := 7;
   Event_Reversing      : constant := 8;
   Event_BMM            : constant := 9;
   Event_PT_Distance    : constant := 10;
   Event_Train_Data     : constant := 11;

   --  Operations

   --  Power-up: no procedure running, nothing stored
   procedure Clear
     with Global => (Output => State),
          Post => not Override_Active and then not Ack_Requested
                  and then Trip_Reason = No_Trip
                  and then (for all C in Condition_T => not Condition (C));

   --  3.17.3.5, 4.6.3 [65]: a balise telegram of a system version X above
   --  the highest this on-board supports was received in the cycle
   --  (EVC_Core, when the ports are read)
   procedure Note_Version_Not_Supported
     with Global => (In_Out => State);

   --  5.17.2.2: the Train Data were validated by the driver while
   --  the re-validation was requested (EVC_Core calls it when
   --  EVC_Mission took the driver's Train Data entry); A7 follows
   --  @req 5.17.2.2 S6
   procedure Train_Data_Revalidated
     with Global => (In_Out => State),
          Post => not Train_Data_Revalidation;

   --  One cycle (see above)
   procedure Evaluate (C   : Context_T;
                       S   : Snapshot_T;
                       SDM : EVC_SDM.Result_T)
     with Global => (In_Out => (State,
                                --  5.16: the substitution of a level
                                --  crossing not protected
                                EVC_Track_Description.State),
                     Input  => (EVC_Position.State, EVC_Origins.State,
                                EVC_Movement_Authority.State,
                                EVC_Driver_Requests.State,
                                EVC_Track_Conditions.State,
                                EVC_Stored_Information.State));

   --  The mode machine took the transition From -> To in this cycle
   --  (From /= To), the context of the cycle (EVC_Core.Enter_Mode). The
   --  reason of a trip is the first condition of 4.6.2 for From -> TR
   --  (EVC_Modes.Conditions) that held in the cycle. The brake reasons of
   --  this unit revoked by the mode entered (4.12.1.2 Table): the linking
   --  reaction and the safe consist length's service brake.
   --  @req 4.4.13.1.3, 4.4.14.1.2.1, 5.6.2.2 A050, 5.7.2.3, 5.7.3.6
   --  @req 5.8.4.1 i), 5.9.2.3, 5.17.2.2 D4, 5.17.2.2 S1
   --  @req 4.12.1.2 Table, 4.12.1.2 Table-footnote [2]
   procedure Mode_Changed (From, To : Mode_T; C : Context_T;
                           S : Snapshot_T)
     with Global => (In_Out => State,
                     Input  => (EVC_Sessions.State,
                                EVC_Track_Conditions.State,
                                EVC_Origins.State,
                                EVC_Radio_Authority.State)),
          Post => (if To = M_TR then Brake_Demand.EB);

   --  5.22.3.1: the big metal masses of the store are about to be reset
   --  in Mode without a mode change, the whole store: the desk closed in
   --  the start of mission (A.3.4.1.2 k), A.3.4.1.3 column k: R,
   --  EVC_Core.Modes.Evaluate_Modes_And_Levels). The inhibition started
   --  as at a reset by a mode entry (BMM_Reset). The other resets
   --  without a mode change reach no antenna or end the procedure at
   --  once: the cuts of columns 1 and 2 lie beyond the new SvL or the max
   --  safe front end (A.3.4.1.3 [1], [10]), so beyond the max safe
   --  antenna; the Supervised Manoeuvre authorisation in the opposite
   --  direction comes with the switch to SM (5.22.5.1 b)
   --  @req 5.22.3.1
   procedure BMM_Store_Reset (Mode : Mode_T; C : Context_T;
                              S : Snapshot_T)
     with Global => (In_Out => State,
                     Input  => (EVC_Track_Conditions.State,
                                EVC_Origins.State));

   --  A.3.4.1.3, a deletion of the stored information beyond the frame
   --  position X (the new SvL [1] or the max safe front end [10],
   --  EVC_Stored_Information.Cut_X): the list of balise groups for the
   --  SH area deleted as a whole unless the train is in SH (In_SH, [9];
   --  the situations of the first column come with an MA, never in SH);
   --  the reversing area beyond X deleted: an area that starts beyond X
   --  goes, one that ends beyond it ends at X (decision: as the stores
   --  cut their profiles); the reversing supervision information is
   --  unchanged (U)
   --  @req A.3.4.1.3 Table-footnote [9]
   procedure Delete_Beyond (X : Dist_T; In_SH : Boolean)
     with Global => (In_Out => State);

   --  The brake demand and the outputs after the mode machine, in the
   --  mode of the end of the cycle
   --  @req 4.4.13.1.4, 4.4.14.1.2, 5.7.2.4, 5.7.3.7, 5.11.2.2 S050
   --  @req 5.11.2.2 S060
   procedure Finish_Cycle (C : Context_T; Mode : Mode_T; S : Snapshot_T)
     with Global => (In_Out => State),
          Post => (if Mode = M_TR then Brake_Demand.EB);

   --  4.8.3 [1], 4.8.5.5: a packet 138 or 139
   --  (Kind; any other kind is ignored) of a balise group read in level
   --  0 or 2 with level 1 announced, kept in the balise transition buffer
   --  and released at the transition to level 1 (EVC_Core): taken as at
   --  the passage of its group, whose location reference is now at the
   --  estimated frame position X, its distances along S
   --  @req 4.8.3.1.1 Table
   procedure Take_Released (Kind : ETCS_Catalogue.Packet_Kind_T;
                            R    : in out ETCS_Bits.Reader;
                            X    : Dist_T;
                            S    : Sense_T)
     with Global => (In_Out => State);

end EVC_Procedures;
