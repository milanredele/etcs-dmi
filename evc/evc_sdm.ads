--  ETCS on-board (EVC)
--  Speed and distance monitoring: SUBSET-026 3.13.8.2 (the supervised
--  targets), 3.13.9.4 (release speed), 3.13.10 (ceiling, target and
--  release speed monitoring, the supervision statuses and the commands
--  to the train interface, Tables 5 to 16, the most relevant displayed
--  target and what the driver is shown), 3.13.11 (perturbation
--  location), with the service brake feedback of A.3.10.
--
--  Step runs once per cycle, at the fourth step of EVC_Core.Tick, on the
--  snapshot of the stored information. It keeps its state in a State_T
--  the core holds (no package state) and returns a Result_T: the
--  commands of the speed and distance monitoring (traction cut-off,
--  service brake, emergency brake, 3.13.10.2.2: each held until its
--  revocation condition), the monitoring and status, and the values of
--  MSG_SPEED_STATE. EVC_Brake_Commands combines the commands with the
--  other brake reasons of 3.14.
--
--  The monitoring runs when the snapshot gives a ceiling speed (an MRSP
--  under Supervise, or a mode related speed); the targets are
--  supervised with Supervise and a valid train position.

pragma Unevaluated_Use_Of_Old (Allow);

with EVC_Braking;           use EVC_Braking;
with EVC_Distances;         use EVC_Distances;
with EVC_Fixed;             use EVC_Fixed;
with EVC_Profile;           use EVC_Profile;
with EVC_Supervision_Input; use EVC_Supervision_Input;

--  @req 3.12.4.7, 3.12.4.7 a), 3.12.4.7 b), 3.12.4.7 c), 3.12.5.8, 3.13.1.5
--  @req 3.13.2.2.7.1, 3.13.2.2.8.1, 3.13.2.3.2.1, 3.13.2.3.6.1
--  @req 3.13.2.3.6.1 a), 3.13.2.3.6.1 b), 3.13.9.2.7, 3.13.9.3.5.11
--  @req 3.13.9.3.5.12, 3.13.10.2.1, 3.13.10.4.9, 3.13.10.4.9 a)
--  @req 3.13.10.4.9 b), A.3.1 Table, 4.4.11.1.3 b), 4.5.2.1, 4.5.2.2 Table
--  @req 4.5.2.2 Table-footnote {2}, 4.5.2.2 Table-footnote {4}
--  @req 4.6.3 Table-footnote {9}, 5.18.4.2, 5.18.4.2 a), 5.18.4.2 b)
--  @req 5.18.4.2 c), 5.18.8.3, 5.18.8.3 a), 5.18.8.3 b), 5.18.8.4, 5.18.8.5
--  @req 5.18.8.5 1st bullet, 5.18.8.5 2nd bullet
package EVC_SDM
  with SPARK_Mode => On
is

   type Monitoring_T is (CSM, TSM, RSM);
   type Status_T is (NoS, IndS, OvS, WaS, IntS);

   --  3.13.8.2.1: a) an MRSP element, b) the LOA, c) the EOA with the
   --  SvL (one target: Tables 9 and 11 take them together), d) the end
   --  of the SR distance
   type Target_Kind_T is (MRSP_Target, LOA_Target, EOA_Target, SR_Target);

   --  Location: the MRSP element start, the LOA, the SvL, the SR end;
   --  EOA: the EOA of an EOA_Target (ahead coordinates, EVC_Profile).
   --  3.13.1.5: the EOA and the SvL of an EOA_Target are the closest of
   --  those of the MA and the temporary ones (Snapshot_T.Temporary);
   --  TSR: an MRSP target due to a TSR (3.13.4.1.3 a, the MRSP's TSR
   --  flag), whose curves take the default gradient for TSR
   --  @req 3.13.2.3.3.1
   type Target_T is record
      Kind     : Target_Kind_T := MRSP_Target;
      Location : Dist_T := 0;
      EOA      : Dist_T := 0;
      Speed    : Speed_T := 0;
      TSR      : Boolean := False;
   end record;
   No_Target : constant Target_T := (others => <>);

   --  Inputs besides the snapshot

   --  SUBSET-034 2.3.2: the brake pressure, kPa
   subtype Pressure_Kpa_T is Natural range 0 .. 1_100;

   --  @req 4.4.18.1.6
   type Inputs_T is record
      Dt_Ms          : Natural := 0;
      --  SUBSET-034 2.3.6, 2.3.7: the status of the special brakes
      Special_Active : Brakes_T := (others => True);
      Additional     : Boolean := False;
      --  SUBSET-034 2.3.2: the brake pressure, kPa, when acquired
      Pressure_Known : Boolean := False;
      Pressure       : Pressure_Kpa_T := 0;
      --  the level is 1 (alpha of 3.13.9.4.8.2, 3.13.10.2.7)
      Level_1        : Boolean := False;
      --  the distance from the active antenna to the front end
      Antenna_Offset : Natural range 0 .. 100_000 := 0;
      --  4.4.18.1.6: in Reversing an SBI exceeded commands the
      --  emergency brake instead of the service brake (revoked as the
      --  service brake would be, 3.13.10.2.4)
      EB_Instead_Of_SB : Boolean := False;
   end record;

   --  State

   --  A.3.10: the service brake feedback
   type Feedback_T is record
      P0_Known     : Boolean := False;
      P0           : Num range 0 .. 11_000 := 5_000;   -- tenths of kPa
      Window_Lo    : Num range 0 .. 11_000 := 0;       -- 3 s stability
      Window_Hi    : Num range 0 .. 11_000 := 0;
      Window_Ms    : Time_T := 0;
      Adapt_Ms     : Time_T := 0;
      Active       : Boolean := False;   -- Q_feedback_active
      Locked       : Boolean := False;   -- Q_Tbslocked
      --  the reduction of T_bs (thousandths) in the last cycle, for the
      --  display locks
      Ratio_Prev   : Factor_T := 1_000;
   end record;

   --  A.3.10.3, A.3.10.4: a main brake pipe pressure, tenths of kPa
   subtype Pressure_T is Num range 0 .. 11_000;

   --  A.3.10.2: the service brake feedback is acquired: implemented
   --  (3.13.2.2.7.2), its use not inhibited by the national value
   --  (3.13.2.3.7.4, Q_NVSBFBPERM), and the brake pressure input known
   --  (SUBSET-034 2.3.2)
   --  @req A.3.10.2, A.3.10.2 a), A.3.10.2 b)
   function Feedback_Acquired (S : Snapshot_T; Pressure_Known : Boolean)
     return Boolean is
     (S.Extra.Config.Service_Brake_Feedback and then S.National.Q_NVSBFBPERM
      and then Pressure_Known);

   --  A.3.10.3: the main brake pipe pressure p of the brake pressure
   --  input (kPa), fictive for a brake cylinder pressure, p = 500 -
   --  p_cylinder / k1; p limited to 550 kPa (A.3.10.4)
   --  @req A.3.10.3
   function Pipe_Pressure (Config   : Onboard_Config_T;
                           Pressure : Natural) return Pressure_T is
     (Max (Min ((if Config.Feedback_From_Cylinder
                 then 5_000 - Div_Floor (Min (Num (Pressure), 1_100) * 10_000,
                                         Num (Config.K1_Milli))
                 else Min (Num (Pressure), 1_100) * 10),
                5_500),
           0));

   --  A.3.10.4: p1, the pressure at which the train starts to brake,
   --  p0 - 30 kPa
   --  @req A.3.10.4
   function P1_Of (P0 : Pressure_T) return Num is (P0 - 300);

   --  A.3.10: the service brake feedback of a cycle, as the supervision
   --  takes it: available for use (A.3.10.2) once the reference pressure
   --  p0 is set (A.3.10.4: the first stable pressure, then adapted), the
   --  pressure p and p0
   --  @req A.3.10.2, A.3.10.4
   type Pressure_Feedback_T is record
      Available : Boolean := False;
      P         : Pressure_T := 0;
      P0        : Pressure_T := 5_000;
   end record;

   function Pressure_Feedback (S              : Snapshot_T;
                               Pressure_Known : Boolean;
                               Pressure       : Natural;
                               F              : Feedback_T)
     return Pressure_Feedback_T is
     ((Available => Feedback_Acquired (S, Pressure_Known) and then F.P0_Known,
       P         => Pipe_Pressure (S.Extra.Config, Pressure),
       P0        => F.P0));

   --  @req 3.13.10.2.2
   type State_T is record
      Active      : Boolean := False;   -- the monitoring ran last cycle
      Monitoring  : Monitoring_T := CSM;
      Status      : Status_T := NoS;
      --  the commands in force (3.13.10.2.2); EB_For_SB: the emergency
      --  brake commanded instead of the service brake (3.13.10.2.3)
      TCO         : Boolean := False;
      SB          : Boolean := False;
      EB          : Boolean := False;
      EB_For_SB   : Boolean := False;
      --  the service brake command SB was triggered, and has stayed on
      --  since, by a target of zero speed (Tables 10, 11), whose
      --  T_brake_service is that of V_target = 0 (3.13.3.4.4.1): the
      --  T_bs (3.13.6.3.2.4) of 3.14.1.2. Decision of the coordinator:
      --  set by any such target, held while SB stays on
      SB_Zero     : Boolean := False;
      --  4.12.1.2 c): a mode was entered in which the speed and distance
      --  monitoring reason of the brake commands is to be re-evaluated on
      --  the data of that mode (set by the mode change, taken by Step)
      Reevaluate  : Boolean := False;
      --  3.13.10.4.5: the MRDT, and the number the DMI knows it by
      MRDT_Valid  : Boolean := False;
      MRDT        : Target_T := No_Target;
      MRDT_Id     : Natural range 0 .. 255 := 0;
      --  3.13.10.6.1 Table 16: the list of targets and V_MRSP of the
      --  last cycle, to see their updates
      Signature   : Num := 0;
      Target_Count : Natural := 0;
      V_MRSP      : Speed_T := 0;
      --  the measured acceleration, mm/s², and the last speed
      V_Prev      : Speed_T := 0;
      A_Est       : Accel_T := 0;
      Feedback    : Feedback_T := (others => <>);
      --  3.13.10.4.8.1, A.3.10, A.3.13: the values displayed last, and
      --  whether they may not increase
      Shown_P     : Speed_T := 0;
      Shown_SBI   : Speed_T := 0;
      Shown_D     : Num := 0;
      Lock_P      : Boolean := False;
      Lock_SBI    : Boolean := False;
      Lock_D      : Boolean := False;
      --  the values shown last were of TSM or RSM (A.3.13)
      Active_Display : Boolean := False;
   end record;

   --  Result

   No_TTI : constant := 16#FFFF#;

   --  The location of the target shown (ahead coordinates, cm; 0 when
   --  none): Target_X the MRSP element start, the LOA, the SvL or the SR
   --  end (D_Target of an MRSP or LOA target counts to the reference
   --  location of 3.13.9.3.5.9 instead), Target_EOA the EOA of an EOA
   --  target (else Target_X); X_Est the estimated front end in the same
   --  coordinates (they follow the sense of the MA, which no other output
   --  names); RSM_Start the start location of the release speed
   --  monitoring for the release speed in force (Result_T.V_Release) when
   --  one is supervised (else 0), to be passed by the estimated front end
   --  (the SBI1 of the EOA) or, RSM_Max_Safe, by the max safe front end
   --  (the SBI2 of the SvL or of a target in rear of it)
   --  @req 3.13.9.4.6, 3.13.9.4.7
   type Shown_At_T is record
      Target_X     : Num := 0;
      Target_EOA   : Num := 0;
      X_Est        : Num := 0;
      RSM_Start    : Num := 0;
      RSM_Max_Safe : Boolean := False;
   end record;

   --  @req 3.8.2.2.2, 3.8.2.2.3, 3.13.10.2.6 a), 3.13.10.2.7, 3.13.11.8
   --  @req 5.16.1.4, 5.16.1.4 a), 5.16.1.4 b), 5.16.3.1, 5.16.3.2
   type Result_T is record
      --  the monitoring runs (a ceiling speed is known)
      Active         : Boolean := False;
      Monitoring     : Monitoring_T := CSM;
      Status         : Status_T := NoS;
      --  the commands (3.13.10.3.3, 3.13.10.4.10, 3.13.10.5.4)
      TCO            : Boolean := False;
      SB             : Boolean := False;
      EB             : Boolean := False;
      --  SB triggered by a target of zero speed and on since (State_T)
      SB_Zero        : Boolean := False;
      --  an emergency brake triggering condition holds in this cycle
      EB_Triggered   : Boolean := False;
      --  what the driver is shown (3.13.10.3 to 3.13.10.5), cm/s and cm
      V_Est          : Speed_T := 0;
      V_MRSP         : Speed_T := 0;
      V_Perm         : Speed_T := 0;
      V_Warning      : Speed_T := 0;
      V_SBI          : Speed_T := 0;
      V_Target       : Speed_T := 0;
      V_Release      : Speed_T := 0;
      Release_Exists : Boolean := False;
      Release_Shown  : Boolean := False;
      D_Target       : Num := 0;
      --  where the target shown is, for the test tools (Shown_At_T)
      Shown_At       : Shown_At_T;
      --  3.13.10.3.9: target information in ceiling speed monitoring
      CSM_Target     : Boolean := False;
      MRDT_Id        : Natural range 0 .. 255 := 0;
      --  3.13.10.3.10: time to Indication, tenths of a second, or No_TTI
      TTI            : Natural range 0 .. No_TTI := No_TTI;
      --  3.13.10.3.8: the distance to the first Indication location, cm,
      --  when there is one
      Indication     : Boolean := False;
      Indication_D   : Num := 0;
      --  3.13.10.2.6 a), 3.13.10.2.7: the min safe front end (level 2)
      --  or the min safe antenna position (level 1) passed the EOA or the
      --  LOA; the max safe front end passed the SvL
      EOA_Passed     : Boolean := False;
      SvL_Passed     : Boolean := False;
      --  3.13.11: the perturbation location (ahead coordinates) and
      --  whether the location to request an MA (3.13.11.8) was passed
      Perturbation   : Boolean := False;
      Perturbation_X : Num := 0;
      MA_Request     : Boolean := False;
      --  3.8.6.1 b): with a proposed shortened MA in the snapshot
      --  (Extra.Proposal), the estimated front end is in rear of the
      --  Indication location of its EOA and the max safe front end in
      --  rear of that of its SvL (or of its LOA) for the current speed
      --  @req 3.8.6.1 b)
      Proposal_In_Rear : Boolean := False;
      --  5.16 (the temporary EOA and SvL of the target c) is the start of the
      --  level crossing not protected of Snapshot_T.LX): LX_MRDT, it is the
      --  most relevant displayed target (5.16.1.4 a); LX_Release, stopping in
      --  rear of it not being required, the estimated or the max safe front
      --  end (as the SBI1 or the SBI2 for V_LX is the most restrictive) has
      --  reached the location of the Permitted speed supervision limit
      --  calculated for V_LX (3.13.9.3.5.11, .12) at or below V_LX (5.16.3.2),
      --  and LX_From that location, a frame position
      LX_MRDT        : Boolean := False;
      LX_Release     : Boolean := False;
      LX_From        : Dist_T := 0;
      --  5.18.4.2, 5.18.8.3: for
      --  each foot of Snapshot_T.Virtual, the locations of the SBI (SBI1)
      --  and of the Permitted limit without the GUI of an SBD curve with
      --  that foot, at the estimated speed (frame positions)
      Virtual        : Virtual_Limits_T;
      --  3.13.10.4.14, Tables 10, 11: in target speed monitoring, a
      --  revocation condition (r1 or r3) of its table held in this cycle
      --  for every supervised target, at the cycle's estimated speed and
      --  front ends, with the Permitted location of each target as the
      --  supervision computes it (d_P (V_est)); a copy of the survey's
      --  verdict for the contract of Step, used by nothing else
      Targets_Revoked : Boolean := False;
   end record;

   --  The work area of a cycle, rebuilt by every Step (the core keeps it
   --  in static memory, not on the stack)

   --  the MRSP elements, the LOA, the EOA (and a temporary EOA beside
   --  an LOA, 3.13.1.5), the end of the SR distance
   Max_Targets : constant := Max_Speed_Segments + 3;
   subtype Target_Count_T is Natural range 0 .. Max_Targets;
   type Target_Array is array (1 .. Max_Targets) of Target_T;

   --  The MRSP in ahead coordinates: element K from Starts (K) to Starts
   --  (K + 1), the last one open ended, the elements before the first in
   --  the snapshot's order that do not start further ahead left out
   type Element_T is record
      Start : Dist_T := 0;
      Speed : Speed_T := 0;
      TSR   : Boolean := False;
   end record;
   type Element_Array is array (1 .. Max_Speed_Segments) of Element_T;

   --  (every component has a default expression and the arrays a named
   --  element: (others => <>) of the type is built in place, not in a
   --  temporary on the stack and copied)
   No_Element : constant Element_T := (others => <>);
   type Work_T is record
      Model    : Model_T := (others => <>);
      Profile  : Profile_T := (others => <>);
      Count    : Target_Count_T := 0;
      Targets  : Target_Array := (others => No_Target);
      Elements : Natural range 0 .. Max_Speed_Segments := 0;
      MRSP     : Element_Array := (others => No_Element);
   end record;

   --  Tables 6, 10, 11, 14: the emergency brake of the supervision may be
   --  revoked at standstill (r0 of each) or, where Allowed (Q_NVEMRRLS,
   --  7.5.1.123, or the re-evaluation after a mode change, 4.12.1.2 c),
   --  by r1 or r3 of ceiling or target speed monitoring, each of which
   --  holds only at or below V_MRSP; release speed monitoring has no
   --  other (Table 14)
   --  @req 3.13.10.4.10.1 Table 10, 3.13.10.4.10.1 Table 11
   function Revocable (Standstill, Allowed : Boolean;
                       R                   : Result_T) return Boolean is
     (Standstill
      or else (Allowed and then R.Monitoring /= RSM
               and then R.V_Est <= R.V_MRSP))
     with Ghost;

   --  Nothing to supervise (3.13.10.2): no ceiling speed, the mode giving
   --  none (Mode_Speed, 3.11.7) and no static speed profile supervised
   --  (Supervise: a mode of 4.4 that supervises the MRSP, with valid
   --  Train Data) or no element of it, the snapshot's MRSP being empty
   function Unsupervised (S : Snapshot_T; Elements : Natural) return Boolean
   is (S.Mode_Speed >= No_Speed_Limit
       and then (not S.Supervise
                 or else (Elements = 0 and then S.MRSP.Count = 0)))
     with Ghost;

   --  The emergency brake of the supervision, from EB_Before to EB_After,
   --  revoked only as Revocable says or with nothing supervised, which
   --  holds only when Unsupervised; in target speed monitoring, away from
   --  standstill, only when a revocation condition held for every
   --  supervised target (3.13.10.4.14, Targets_Revoked); one disjunction,
   --  a check of it one VC a path
   function Revoked_By_Tables
     (EB_Before, EB_After, Standstill, Allowed, Unsupervised : Boolean;
      R : Result_T) return Boolean
   is ((if EB_Before and then not EB_After
        then Standstill or else not R.Active
             or else (Revocable (Standstill, Allowed, R)
                      and then (if R.Monitoring = TSM
                                then R.Targets_Revoked)))
       and then (if not R.Active then Unsupervised))
     with Ghost;

   --  The speeds shown are ordered: Permitted, Warning, SBI
   function Shown_Ordered (R : Result_T) return Boolean is
     (R.V_Perm <= R.V_Warning and then R.V_Warning <= R.V_SBI)
     with Ghost;

   --  The commands of the result are those in force (State_T), the
   --  zero-speed target of the service brake only while it is on (a
   --  function with its contract: one goal in the Post of Step)
   function Commands_Given (State : State_T; R : Result_T) return Boolean
     with Ghost,
          Post => Commands_Given'Result
                  = (R.SB = State.SB
                     and then R.EB = (State.EB or else State.EB_For_SB)
                     and then R.SB_Zero = State.SB_Zero
                     and then (if R.SB_Zero then R.SB));

   --  @req 3.13.8.2.1, 3.13.8.2.1 a), 3.13.8.2.1 b), 3.13.8.2.1 c)
   --  @req 3.13.8.2.1 d), 3.13.8.2.2, 3.13.8.2.3, 3.13.9.4.4, 3.13.9.4.9
   --  @req 3.13.10.2.2, 3.13.10.2.3, 3.13.10.2.4, 3.13.10.2.5, 3.13.10.3.1
   --  @req 3.13.10.3.2, 3.13.10.3.3, 3.13.10.3.3 Table 5, 3.13.10.3.3 Table 6
   --  @req 3.13.10.3.4, 3.13.10.3.4 Table 7, 3.13.10.3.5, 3.13.10.3.6
   --  @req 3.13.10.3.8, 3.13.10.3.8.1, 3.13.10.3.8.2, 3.13.10.3.9
   --  @req 3.13.10.3.9.1, 3.13.10.3.10, 3.13.10.3.10.1, 3.13.10.4.2
   --  @req 3.13.10.4.3, 3.13.10.4.4, 3.13.10.4.5, 3.13.10.4.6, 3.13.10.4.7
   --  @req 3.13.10.4.8, 3.13.10.4.8.1, 3.13.10.4.15, 3.13.10.4.15 Table 12
   --  @req 3.13.10.4.16, 3.13.10.4.17, 3.13.10.5.1, 3.13.10.5.2, 3.13.10.5.3
   --  @req 3.13.10.5.3.1, 3.13.10.5.4, 3.13.10.5.4 Table 13
   --  @req 3.13.10.5.4 Table 14, 3.13.10.5.5, 3.13.10.5.5 Table 15
   --  @req 3.13.10.5.6, 3.13.10.5.7, 3.13.10.6.1, 3.13.10.6.1 Table 16
   --  @req 3.13.10.6.2, 3.13.10.6.3, 3.13.10.6.4, 3.13.10.6.5, A.3.13.2
   --  @req 7.5.1.123
   procedure Step (S       : Snapshot_T;
                   Inputs  : Inputs_T;
                   Work    : in out Work_T;
                   State   : in out State_T;
                   Result  : out Result_T)
     with Post =>
       --  3.13.10.2.5: the Intervention status is left only once no
       --  brake command is applied, and it never stands without one
       (if Result.Status = IntS then Result.SB or else Result.EB)
       --  the emergency brake is commanded whenever one of its
       --  triggering conditions holds (Tables 5, 8, 9, 13)
       and then (if Result.EB_Triggered then Result.EB)
       --  and revoked only (Tables 6, 10, 11, 14): at standstill (r0 of
       --  each); by r1 or r3, outside release speed monitoring (Table 14
       --  has no other) and so at or below V_MRSP, only where the national
       --  value allows it (Q_NVEMRRLS, 7.5.1.123) or on the re-evaluation
       --  after a mode change (4.12.1.2 c), and in target speed
       --  monitoring only when a revocation condition holds for every
       --  supervised target (3.13.10.4.14); or when nothing is supervised
       --  any more
       and then Revoked_By_Tables
                  (EB_Before    => State.EB'Old,
                   EB_After     => State.EB,
                   Standstill   => S.Train.Standstill,
                   Allowed      => S.National.Q_NVEMRRLS
                                   or else State.Reevaluate'Old,
                   Unsupervised => Unsupervised (S, Work.Elements),
                   R            => Result)
       --  release speed monitoring only with a release speed
       and then (if Result.Monitoring = RSM then Result.Release_Exists)
       --  the speeds shown are ordered
       and then Shown_Ordered (Result)
       and then Commands_Given (State, Result);

end EVC_SDM;
