--  ETCS on-board (EVC)
--  The fourth step of the cycle: the speed and distance monitoring and
--  the brake command handling on the snapshot of the stored
--  information (Monitor_Speed_And_Distance), and the BTM alarm's
--  distance (Supervise_BTM_Alarm). Writes the parent's snapshot, SDM
--  and brake state.

pragma Unevaluated_Use_Of_Old (Allow);

with EVC_Braking;
with EVC_Fixed;

private package EVC_Core.Monitoring
  with SPARK_Mode => On
is

   --  MSG_SPEED_STATE from the result of the speed and distance
   --  monitoring (dmi_protocol.ads: the DMI derives nothing): speeds in
   --  km/h to the nearest, the distance in m rounded down; the dial range
   --  (DMI 8.2.1.1.3, pre-configured on-board) the smallest that shows
   --  the ceiling EBI of the maximum train speed, 180 km/h without train
   --  data
   function To_Speed_State (S : EVC_Supervision_Input.Snapshot_T;
                            R : EVC_SDM.Result_T) return Speed_State_T
;

   --  The snapshot of the cycle (Snapshot): the stored information's one,
   --  taken in place, unless the tests set theirs. Taken once a cycle,
   --  after EVC_Stored_Information.Evaluate, the only writer of the
   --  stored information's snapshot in a cycle (Clear aside, at Start):
   --  the procedures and the mode machine read it as taken here
   procedure Take_Snapshot
     with Global => (Input  => (Test_Snapshot_Set,
                                EVC_Stored_Information.State),
                     In_Out => Snapshot),
          Post   => (if not Test_Snapshot_Set
                     then Snapshot.Supervise
                            = EVC_Stored_Information.Current.Supervise
                          and then Snapshot.MRSP.Count
                                     = EVC_Stored_Information.Current
                                         .MRSP.Count);

   --  3.14.1.2: the service brake commanded by a source other than the
   --  speed and distance monitoring, on a train with its interface
   --  (3.13.10.2.3): the level (5.10.4.2), the procedures, the texts
   --  (3.12.3.4.7), the safe radio connection (3.16.3.4.2 b)), each
   --  triggered as the service brake (SB_Given, 3.13.10.2.3: not the
   --  emergency brake instead). Read before the modes and the procedures
   --  of the cycle: their demands of the previous cycle after this
   --  cycle's inputs, as the train interface was given them
   function SB_Commanded_Elsewhere return Boolean is
     (EVC_Config.Service_Brake_Interface
      and then ((EVC_Levels.Ack_Brake and then SB_Given.Level = As_Service)
                or else (for some P in EVC_Procedures.Procedure_SB_T =>
                           EVC_Procedures.Brake_Demand.SB (P)
                           and then SB_Given.Procedures (P) = As_Service)
                or else (for some I in EVC_Text_Messages.Slot_T =>
                           EVC_Text_Messages.Service_Brakes (I)
                           and then SB_Given.Texts (I) = As_Service)
                or else (EVC_Sessions.Service_Brake
                         and then SB_Given.Contact = As_Service)))
     with Global => (EVC_Config.State, EVC_Levels.State,
                     EVC_Procedures.State, EVC_Text_Messages.State,
                     EVC_Sessions.Contact, SB_Given);

   --  SUBSET-034 2.3.2: the brake pressure input of the cycle, kPa
   function Pressure_Now return EVC_SDM.Pressure_Kpa_T is
     (EVC_SDM.Pressure_Kpa_T (TIU_Value_Now (Brake_Pressure)) * 4)
     with Global => TIU_Value_Now;

   --  A.3.10: the service brake feedback of the cycle as the speed and
   --  distance monitoring took it (EVC_SDM.Pressure_Feedback): available
   --  for use, the main brake pipe pressure, p0
   function Feedback_Now return EVC_SDM.Pressure_Feedback_T is
     (EVC_SDM.Pressure_Feedback (Snapshot, TIU_Known_Now (Brake_Pressure),
                                 Pressure_Now, SDM_State.Feedback))
     with Global => (Snapshot, TIU_Known_Now, TIU_Value_Now, SDM_State);

   --  3.14.1.2 with 3.13.6.3.2.4 and 3.13.3.4.4.1: the T_bs that judges
   --  whether a commanded service brake is applied, by the command's
   --  target (the user's decision): T_brake_service of a target of zero
   --  speed (cm0 with the conversion model) while the monitoring's own
   --  service brake command is on for such a target (R.SB_Zero),
   --  whatever else commands the brake (the coordinator's ruling: the
   --  earlier judgement); that of a target above zero (cmt) otherwise,
   --  and for a service brake with no target (the ceiling speed, the
   --  other sources), for which the text names no T_bs
   --  @req 3.14.1.2, 3.13.6.3.2.4
   function T_Bs_Of (R : EVC_SDM.Result_T;
                     M : EVC_Braking.Model_T) return EVC_Fixed.Time_T
     with Ghost,
          Post => T_Bs_Of'Result
                  = (if R.SB and then R.SB_Zero
                     then M.Service_Zero.Build_Up
                     else M.Service_Target.Build_Up);

   --  4. Speed and distance monitoring (3.13, EVC_SDM) and the brake
   --  commands (3.14, EVC_Brake_Commands) on the snapshot the stored
   --  information built at the third step (or the tests' one), with the
   --  inputs of the train interface and the driver's acknowledgement of
   --  the cycle
   --  @req 3.14.1.2, 3.14.1.5
   procedure Monitor_Speed_And_Distance (Dt_Ms : Natural)
     with Global => (Input  => (Test_Snapshot_Set, TIU_Now,
                                TIU_Value_Now, TIU_Known_Now, Brake_Ack_Now,
                                Current_Mode, EVC_Levels.State,
                                EVC_Position.State, EVC_Mission.State,
                                EVC_Stored_Information.State,
                                EVC_Config.State, EVC_Procedures.State,
                                EVC_Text_Messages.State,
                                EVC_Sessions.Contact,
                                SB_Given),
                     Proof_In => EVC_Train_Data.State,
                     In_Out => (Snapshot, SDM_Work, SDM_State, Brake_State,
                                Brake_Output),
                     Output => (SDM_Result, Speed_State,
                                Ack_For_Protection)),
          --  the stored information's snapshot monitors the MRSP as the
          --  cycle's mode asks it (4.5.2); the tests' snapshot apart
          Pre  => Test_Snapshot_Set
                  or else EVC_Stored_Information.Supervise_Of (Current_Mode),
          --  the contracts of EVC_SDM.Step and EVC_Brake_Commands.Step on
          --  the state of the cycle: the demands of the supervision given
          --  (3.14.1.4), the emergency brake on a failed service brake
          --  (3.14.1.2), commanded alone by any source and, from T_bs
          --  after the command on, the main brake pipe pressure of the
          --  feedback available for use above p1 (A.3.10.2, A.3.10.4),
          --  and only then,
          --  a protection's brake released only at standstill
          --  with the acknowledgement (3.14.1.5), the emergency brake of
          --  the supervision revoked only by Tables 6, 10, 11, 14 (in
          --  target speed monitoring, for every supervised target,
          --  3.13.10.4.14)
          Post => (if SDM_Result.EB then Brake_Output.EB)
                  and then (if SDM_Result.SB then Brake_Output.SB)
                  and then (if Brake_State.SB_Failed then Brake_Output.EB)
                  and then EVC_Brake_Commands.SB_Failure_Given
                             ((SDM_Result.SB or else SB_Commanded_Elsewhere)
                              and then not SDM_Result.EB,
                              Feedback_Now,
                              T_Bs_Of (SDM_Result, SDM_Work.Model),
                              Brake_State.SB_Ms, Brake_State.SB_Failed'Old,
                              Brake_Output)
                  and then Protections_Released
                             (Brake_State'Old, Brake_State,
                              Snapshot.Train.Standstill, Brake_Ack_Now)
                  and then (if SDM_State.EB'Old and then not SDM_State.EB
                            then Snapshot.Train.Standstill
                                 or else (EVC_SDM.Revocable
                                            (Snapshot.Train.Standstill,
                                             Snapshot.National.Q_NVEMRRLS
                                             or else SDM_State.Reevaluate'Old,
                                             SDM_Result)
                                          and then
                                            (if SDM_Result.Monitoring
                                                in EVC_SDM.TSM
                                             then SDM_Result.Targets_Revoked))
                                 or else (not SDM_Result.Active
                                          and then EVC_SDM.Unsupervised
                                                     (Snapshot,
                                                      SDM_Work.Elements)))
                  --  4.5.2 (Figure 1, the row of the MRSP): the monitoring
                  --  not active only without a ceiling speed of the mode
                  --  (3.11.7) and in a mode without the braking curves of
                  --  the MRSP, or without the Train Data to supervise
                  --  with (the MRSP has an element, 3.13.7); the tests'
                  --  snapshot apart
                  and then
                    (if not SDM_Result.Active and then not Test_Snapshot_Set
                     then Snapshot.Mode_Speed
                            >= EVC_Supervision_Input.No_Speed_Limit
                          and then
                            (not EVC_Stored_Information.Curve_Mode
                                   (Current_Mode)
                             or else not (EVC_Train_Data.Valid
                                          or else
                                          EVC_Train_Data.Manoeuvre_Set)));

   --  7f. 3.15.7: the safety reaction to the BTM alarm of the port, after
   --  the procedures and the mode machine (the inhibition of 5.22 and the
   --  mode of the cycle): decision (3.15.7.6.1), the reaction is a fault
   --  that affects safety, 4.6.3 [13] in the next cycle's mode machine
   --  (EVC_Procedures.BTM_Alarm_Failure), System Failure with its
   --  emergency brake (4.4.5.1.2), which the on-board keeps cycling to
   --  command and show. The distance of 3.15.7.2 is counted from where
   --  the alarm was raised (3.6.7.1 d), in either direction; it starts
   --  again with the next alarm
   --  @req 3.15.7.2, 3.15.7.4, 3.15.7.5, 3.15.7.6, 3.6.7.1 d), 5.22.4.2
   procedure Supervise_BTM_Alarm
     with Global => (Input  => (Latched_BTM_Alarm, Current_Mode, Proc_Ctx,
                                Snapshot, EVC_Track_Conditions.State,
                                EVC_Origins.State, EVC_Position.State,
                                EVC_Odometry.State),
                     In_Out => (BTM_Alarm_Run, EVC_Procedures.State));

end EVC_Core.Monitoring;
