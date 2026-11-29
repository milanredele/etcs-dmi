--  ETCS on-board (EVC)
--  Brake command handling and the protection against undesirable train
--  movements: SUBSET-026 3.14.1 (the brake commands, their reasons and
--  their release conditions), 3.14.2 (roll away protection), 3.14.3
--  (unauthorised direction movement protection) and the standstill
--  supervision of Stand By (4.4.7.1.5), which 3.14.1.5 releases the same
--  way.
--
--  Step combines, once per cycle, the commands of the speed and distance
--  monitoring (EVC_SDM, 3.13.10) with the brake reasons of this unit into
--  the commands to the train interface (SUBSET-034 2.3.1 service brake,
--  2.3.3 emergency brake, 2.4.9 traction cut-off) and says what the
--  driver is to be shown (the brake applied, the acknowledgement asked
--  at standstill, 3.14.1.9). The brake reasons of trip, linking, radio,
--  reversing, train data, acknowledgements and consist length (3.14.1.3,
--  3.14.1.6 to 3.14.1.7.6) come from the procedures and the modes
--  (EVC_Procedures.Brake_Demand, EVC_Core); the mode change handling of
--  3.14.1.11 is EVC_Core's, with 4.12.
--
--  The protections supervise the distance run away from where the
--  unwanted movement was detected: the change of the estimated front
--  end plus the growth of the confidence interval since (3.6.7: the
--  distance is measured with the odometer's accuracy), against
--  D_NVROLL. "A mode with speed and distance monitoring" is the
--  snapshot's Supervise (EVC_SDM): the roll
--  away protection and the unauthorised direction movement protection
--  run under it (and in the other modes of 4.5.2 Figure 1 that have
--  them), the standstill supervision in Stand By without it.

pragma Unevaluated_Use_Of_Old (Allow);

with EVC_Distances;         use EVC_Distances;
with EVC_Fixed;             use EVC_Fixed;
with EVC_Modes;             use EVC_Modes;
with EVC_SDM;
with EVC_Supervision_Input; use EVC_Supervision_Input;

--  @req 3.14.1.5, 3.14.1.8, 3.14.1.10, 3.14.3.1, 3.14.3.6, 3.15.4.5
--  @req 3.18.3.3.1, 4.4.7.1.5, 4.4.7.1.5.1, 4.4.7.1.5.3, 4.4.11.1.3 e)
--  @req 4.4.11.1.5.1, 4.4.14.1.3.1, 4.4.18.1.8, 4.5.2.1, 4.5.2.2 Table
--  @req 4.5.2.2 Table-footnote {2}, 4.5.2.2 Table-footnote {4}
package EVC_Brake_Commands
  with SPARK_Mode => On
is

   --  The brake reasons of this unit
   type Reason_T is
     (Speed_Distance,          -- 3.13.10 (3.14.1.4)
      Service_Brake_Failed,    -- 3.14.1.2
      Roll_Away,               -- 3.14.2, released per 3.14.1.5
      Direction,               -- 3.14.3, released per 3.14.1.5
      Standstill_Supervision,  -- 4.4.7.1.5, released per 3.14.1.5
      Data_Entry_Movement);    -- 3.18.3.3.1, released per 3.14.1.5
   type Reasons_T is array (Reason_T) of Boolean;

   --  SUBSET-034 2.5.2: the direction controller of the active desk
   type Controller_T is (Unknown, Neutral, Forwards, Backwards);

   --  One protection of 3.14.2, 3.14.3 or 4.4.7.1.5
   type Protection_T is record
      --  an unwanted movement was detected at From, with the confidence
      --  interval Doubt then (frame positions)
      Watching : Boolean := False;
      From     : Dist_T := 0;
      Doubt    : Length_T := 0;
      --  the brake is commanded, until standstill and acknowledgement
      Braking  : Boolean := False;
   end record;

   type State_T is record
      Roll_Away   : Protection_T;
      Direction   : Protection_T;
      Standstill  : Protection_T;
      --  3.14.1.2: how long ago the service brake commanded alone went
      --  out to the train interface, whether it was commanded alone in
      --  the last cycle (so it went out at that cycle's end), and its
      --  failure
      SB_Ms       : Time_T := 0;
      SB_Out      : Boolean := False;
      SB_Failed   : Boolean := False;
      --  3.18.3.3.1: a movement while the driver modifies or revalidates
      --  the Train Data commanded the brake, until standstill and
      --  acknowledgement (3.14.1.5)
      Data_Entry  : Boolean := False;
      --  4.4.11.1.5.1: a movement while the driver enters the SR speed /
      --  distance limits commanded the brake, until standstill and
      --  acknowledgement (3.14.1.5); a reason of its own, revoked in
      --  other modes than the Train Data one (4.12.1.2 Table)
      SR_Entry    : Boolean := False;
   end record;

   type Inputs_T is record
      Mode       : Mode_T := M_SB;
      Controller : Controller_T := Unknown;
      --  the driver acknowledged the release of the brake (DMI 5.4.1,
      --  acknowledgement kind 5)
      Ack        : Boolean := False;
      Dt_Ms      : Natural := 0;
      --  the expected brake build up time of the service brake, T_bs
      --  (3.13.6.3.2.4), that of the command's target (EVC_Braking,
      --  EVC_Core.Monitoring.T_Bs_Of)
      T_Bs       : Time_T := 0;
      --  3.18.3.3.1: the driver is modifying or revalidating the Train
      --  Data after the start of mission (EVC_Mission)
      Modifying_Data : Boolean := False;
      --  4.4.11.1.5.1: the driver is entering the SR speed / distance
      --  limits (EVC_Mission)
      Entering_SR_Data : Boolean := False;
      --  3.14.1.2: the service brake commanded by a source other than
      --  the speed and distance monitoring (the level, the procedures,
      --  the texts, the safe radio connection: EVC_Core)
      Service_Brake    : Boolean := False;
      --  A.3.10: the service brake feedback of the cycle (EVC_SDM)
      Feedback         : EVC_SDM.Pressure_Feedback_T := (others => <>);
   end record;

   --  @req 3.14.1.9
   type Commands_T is record
      EB, SB, TCO  : Boolean := False;
      Reasons      : Reasons_T := (others => False);
      --  a brake of 3.14.1.5 waits, at standstill, for the driver's
      --  acknowledgement (3.14.1.9)
      Ack_Required : Boolean := False;
      --  3.14.2.6, 3.14.3.4, 4.4.7.1.5.4: a protection commands the brake
      Protection   : Boolean := False;
   end record;

   --  The modes of 4.5.2 Figure 1 in which the protections run
   function Roll_Away_Mode (M : Mode_T) return Boolean is
     (M in M_SH | M_SM | M_FS | M_AD | M_LS | M_SR | M_OS | M_UN | M_PT
         | M_RV);
   function Direction_Mode (M : Mode_T) return Boolean is
     (M in M_SM | M_FS | M_AD | M_LS | M_SR | M_OS | M_PT | M_RV);

   --  3.14.1.2: only the application of the service brake is commanded,
   --  by the speed and distance monitoring or by another source, without
   --  the monitoring's emergency brake
   function SB_Alone (SDM : EVC_SDM.Result_T; Inputs : Inputs_T)
     return Boolean is
     ((SDM.SB or else Inputs.Service_Brake) and then not SDM.EB);

   --  3.14.1.2: the service brake commanded alone for SB_Ms fails to be
   --  applied: the service brake feedback F is available for use
   --  (A.3.10.2) and, from the expected brake build up time T_Bs
   --  (3.13.6.3.2.4) after the command on, the main brake pipe pressure
   --  is not at or below p1, the pressure at which the train starts to
   --  brake (A.3.10.4). Without the feedback the on-board has no
   --  information that the service brake is applied: not judged
   --  3.14.1.2: the time since the service brake commanded alone (Alone)
   --  went out to the train interface, at the end of the cycle that
   --  commanded it: commanded alone in the last cycle (Was_Alone), the
   --  last time and Dt_Ms more; else the speed and distance monitoring's
   --  of this cycle goes out at its end (0), and another source's
   --  (Elsewhere), read as the previous cycle left it, went out at the
   --  end of that cycle (Dt_Ms)
   function SB_Time (Alone, Was_Alone, Elsewhere : Boolean;
                     Old_Ms                      : Time_T;
                     Dt_Ms                       : Natural) return Time_T is
     (if not Alone then 0
      elsif Was_Alone then Min (Old_Ms + Num (Dt_Ms), Max_Time)
      elsif Elsewhere then Min (Num (Dt_Ms), Max_Time)
      else 0);

   --  @req 3.14.1.2
   function SB_Not_Applied (SB_Ms, T_Bs : Time_T;
                            F           : EVC_SDM.Pressure_Feedback_T)
     return Boolean is
     (F.Available and then SB_Ms >= T_Bs and then F.P > EVC_SDM.P1_Of (F.P0));

   --  3.14.1.2 with A.3.10.2, A.3.10.4: the service brake commanded
   --  alone (Alone) for SB_Ms fails to be applied when, from its build
   --  up time T_Bs after the command on, the feedback F is available for
   --  use and the main brake pipe pressure is not at or below p1, the
   --  pressure at which the train starts to brake: the emergency brake,
   --  for that reason (Output). And only then: the reason is given while
   --  the service brake is commanded alone, from the cycle it failed on
   --  (Failed_Old: it had failed before); without the feedback the
   --  on-board has no information that the service brake is applied
   function SB_Failure_Given (Alone       : Boolean;
                              F           : EVC_SDM.Pressure_Feedback_T;
                              T_Bs, SB_Ms : Time_T;
                              Failed_Old  : Boolean;
                              Output      : Commands_T) return Boolean
     --  a function with its contract, not an expression: a Post that
     --  takes it stays one goal (the wide checks)
     with Post =>
       SB_Failure_Given'Result
       = ((if Alone and then F.Available and then SB_Ms >= T_Bs
             and then F.P > EVC_SDM.P1_Of (F.P0)
           then Output.EB and then Output.Reasons (Service_Brake_Failed))
          and then (if Output.Reasons (Service_Brake_Failed)
                    then Alone
                         and then (Failed_Old
                                   or else (F.Available
                                            and then SB_Ms >= T_Bs
                                            and then F.P
                                              > EVC_SDM.P1_Of (F.P0)))));

   --  @req 3.14.1.2, 4.12.1.2 Table
   procedure Step (S      : Snapshot_T;
                   SDM    : EVC_SDM.Result_T;
                   Inputs : Inputs_T;
                   State  : in out State_T;
                   Output : out Commands_T)
     with Post =>
       --  3.14.1.4: the commands of the speed and distance monitoring
       --  are given; 3.14.1.2: the emergency brake when the service brake
       --  failed
       (if SDM.EB then Output.EB)
       and then (if SDM.SB then Output.SB)
       and then (if SDM.TCO then Output.TCO)
       and then (if State.SB_Failed then Output.EB)
       --  3.14.1.2: the time since the service brake commanded alone, by
       --  any source, went out to the train interface
       and then State.SB_Ms
                  = SB_Time (SB_Alone (SDM, Inputs), State.SB_Out'Old,
                             Inputs.Service_Brake, State.SB_Ms'Old,
                             Inputs.Dt_Ms)
       and then State.SB_Out = SB_Alone (SDM, Inputs)
       --  3.14.1.2: the emergency brake of a failed service brake
       and then SB_Failure_Given (SB_Alone (SDM, Inputs), Inputs.Feedback,
                                  Inputs.T_Bs, State.SB_Ms,
                                  State.SB_Failed'Old, Output)
       --  3.14.1.5: a protection's brake is released only at standstill
       --  and after the acknowledgement
       and then (if State.Roll_Away.Braking'Old
                   and then not State.Roll_Away.Braking
                 then S.Train.Standstill and then Inputs.Ack)
       and then (if State.Direction.Braking'Old
                   and then not State.Direction.Braking
                 then S.Train.Standstill and then Inputs.Ack)
       and then (if State.Standstill.Braking'Old
                   and then not State.Standstill.Braking
                 then S.Train.Standstill and then Inputs.Ack)
       and then (if State.Data_Entry'Old and then not State.Data_Entry
                 then S.Train.Standstill and then Inputs.Ack)
       and then (if State.Data_Entry then Output.EB)
       and then (if State.SR_Entry'Old and then not State.SR_Entry
                 then S.Train.Standstill and then Inputs.Ack)
       and then (if State.SR_Entry then Output.EB)
       and then (if State.Roll_Away.Braking or else State.Direction.Braking
                   or else State.Standstill.Braking
                 then Output.EB);

end EVC_Brake_Commands;
