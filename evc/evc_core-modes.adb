--  ETCS on-board (EVC)
--  EVC_Core.Modes, implementation.

pragma Unevaluated_Use_Of_Old (Allow);

with EVC_Core.Inputs; use EVC_Core.Inputs;
with EVC_Core.Stored; use EVC_Core.Stored;

with EVC_Transition_Conditions;
with EVC_Profiles;
with EVC_Acceptance;

package body EVC_Core.Modes
  with SPARK_Mode => On
is

   use type EVC_Mission.Data_Status_T;

   procedure Evaluate_Modes_And_Levels is
      Solr  : constant EVC_Location.Anchor_T := EVC_Position.SOLR;
      Valid : constant Boolean :=
        EVC_Position.Status = EVC_Position.Valid and then Solr.Valid;
      NV    : constant EVC_Supervision_Input.National_Values_T :=
        EVC_National_Values.Current.Values;
   begin
      EVC_Levels.Evaluate
        (T            => EVC_Profiles.Origin_Table,
         C            =>
           (Mode           => Current_Mode,
            Standstill     => EVC_Odometry.Standstill,
            Position_Valid => Valid,
            Est_Front      => EVC_Position.Front_X,
            Max_Front      =>
              (if Valid
               then EVC_Distances.Advance
                      (Solr.X, EVC_Position.Orientation,
                       EVC_Position.SOLR_Max_Safe_Front)
               else EVC_Position.Front_X),
            Now_Ms         => Unsigned_64 (Clock_Ms)),
         Driver_Level => EVC_Driver_Requests.Level_Selected,
         Code         => EVC_Driver_Requests.Selected_Level_Code,
         Ack          => EVC_Driver_Requests.Level_Acknowledged);
      EVC_Mission.Evaluate
        ((Mode        => Current_Mode,
          Level_Valid => EVC_Levels.Valid,
          Level       => EVC_Levels.Level,
          Standstill  => EVC_Odometry.Standstill,
          Desk_Open   => EVC_Train_Inputs.Desk_Open,
          Non_Leading => EVC_Train_Inputs.Non_Leading_Permitted,
          Sense       => EVC_Position.Orientation,
          V_NVSTFF    => NV.V_NVSTFF,
          D_NVSTFF    => NV.D_NVSTFF,
          In_Communication => EVC_Radio.In_Communication,
          SR_Authorisations => EVC_Radio_Authority.SR_Authorisations,
          Profile_Ack => EVC_Procedures.Ack_Requested,
          Radio_MAs => EVC_Radio_Authority.Radio_MAs_Accepted,
          ID_Running => EVC_National_Values.M_NVDERUN));
      --  5.4.3.3 "Following D2": the stored position invalid or unknown,
      --  the level valid -> invalid (the D2 of the start of mission)
      if EVC_Mission.D2_Passed and then not Valid then
         EVC_Levels.Invalidate;
      end if;
      --  A.3.4.1.2 k), column k: what entering SB has not deleted
      --  already (the TSRs, the adhesion, the big metal masses, the level
      --  transition orders, the national values not yet applicable, the
      --  mission with only one radio system); the Train Data, the driver
      --  ID and the train running number are to be revalidated
      --  (EVC_Mission)
      if EVC_Mission.Desk_Closed_In_SoM then
         EVC_National_Values.Delete_Pending;
         EVC_Track_Description.Delete
           ((Track       => True,
             PBD         => True,
             Suitability => True,
             TSR         => True,
             Adhesion    => True));
         EVC_Movement_Authority.Delete_MA;
         --  5.22.3.1 before the reset: the antenna in a big metal mass
         --  (the snapshot of this cycle's monitoring; of the context of
         --  the last cycle only the antenna's offset is read)
         EVC_Procedures.BMM_Store_Reset (Current_Mode, Proc_Ctx, Snapshot);
         EVC_Track_Conditions.Reset (Rest => True, Horn => True,
                                     BMM => True);
         EVC_Position.Delete_Linking;
         EVC_Stored_Information.Set_Driver_Slippery (False);
         EVC_Levels.Delete_Orders;
         EVC_Sessions.Desk_Closed_In_SoM;
      end if;
   end Evaluate_Modes_And_Levels;

   function Radio_Context return EVC_Radio.Context_T is
     ((Mode       => Current_Mode, Now_Ms => Unsigned_64 (Clock_Ms),
       Radio_Hole => EVC_Track_Conditions.Engine_In_Radio_Hole));

   function Version_Rules return EVC_System_Version.Rules_T is
     (EVC_System_Version.Rules_Of
        (EVC_System_Version.Operated,
         EVC_Radio.Supervising_Version_Known,
         (if EVC_Radio.Supervising_Version_Known
          then EVC_Radio.Info
                 (EVC_Radio.Session_T (EVC_Radio.Supervising)).Version
          else 0)));

   procedure Evaluate_Radio is
   begin
      --  the sessions of the level transitions (5.10.3)
      EVC_Level_Sessions.Evaluate (Current_Mode, Unsigned_64 (Clock_Ms));
      EVC_Sessions.Evaluate (Radio_Context, Version_Rules);
      --  5.4.3.2 A35: the RBC confirmed the reported position
      --  A24, A39: the RBC's answer (41 with the train
      --  unknown, 40) deletes it (EVC_Sessions.Mission, decision 5;
      --  like Delete_Invalid_Position)
      if EVC_Sessions.Position_Confirmed then
         EVC_Position.Revalidate;
      elsif EVC_Sessions.Position_To_Delete then
         EVC_Position.Delete_Position;
      end if;
      EVC_Radio_Authority.Evaluate
        (Radio_Context,
         (MA_Request => SDM_Result.MA_Request,
          Start      => EVC_Driver_Requests.Start_Selected,
          Desk_Open  => EVC_Train_Inputs.Desk_Open,
          Proposal_In_Rear => SDM_Result.Proposal_In_Rear,
          Proposal_Covered => EVC_Stored_Information.Proposal_Covered,
          --  the driver's SR entry as EVC_Mission takes it (4.4.11.1.5)
          SR_Entered =>
            EVC_Driver_Requests.Entered (EVC_Driver_Requests.SR_Data)
            and then Current_Mode = M_SR
            and then EVC_Odometry.Standstill
            and then EVC_Driver_Requests.SR_Data.Speed_Kmh in 5 .. 600,
          Override_Active => EVC_Procedures.Override_Active,
          Release_Monitoring =>
            SDM_Result.Monitoring in EVC_SDM.RSM,
          Shunting_Selected => EVC_Driver_Requests.Shunting_Selected,
          Standstill => EVC_Odometry.Standstill,
          Cab_Active => EVC_Train_Inputs.Desk_Open,
          Train_Data_Valid => EVC_Train_Data.Valid,
          TRN_Valid => EVC_Mission.TRN_Status = EVC_Mission.Valid,
          --  4.8.3 [3]: Train Data sent and their
          --  acknowledgement (message 8) not received yet. Decision: the
          --  second bullet (values changed) is taken as any Train Data
          --  sent again: the on-board does not compare the four values
          Train_Data_Unacked => EVC_Sessions.Train_Data_Awaited,
          Consist_Unacked => EVC_Sessions.SM_Consist_Awaited,
          TAF_Confirmed =>
            EVC_Driver_Requests.Selected (EVC_Driver_Requests.TAF_Yes)));
      --  5.6.4.1.2: the session after the request for shunting failed
      EVC_Sessions.Take_SH_Request_Failed
        (EVC_Radio_Authority.SH_Request_Failed, Radio_Context.Now_Ms);
   end Evaluate_Radio;

   procedure Radio_Mode_Changed (From, To : Mode_T) is
   begin
      EVC_Sessions.Mode_Changed (From, To);
      EVC_Radio_Authority.Mode_Changed (From, To);
   end Radio_Mode_Changed;

   procedure Run_Procedures is
      --  the snapshot of the cycle (Take_Snapshot)
      S : EVC_Supervision_Input.Snapshot_T renames Snapshot;
      --  5.17.2.2 S0 -> D0: the train configuration changed
      Config : constant EVC_Bytes.Byte :=
        TIU_Value_Now (Train_Configuration);
      Config_Changed : constant Boolean :=
        TIU_Known_Now (Train_Configuration) and then Config_Seen
        and then Config /= Config_Last;
   begin
      if TIU_Known_Now (Train_Configuration) then
         Config_Last := Config;
         Config_Seen := True;
      end if;
      Proc_Ctx :=
        (Mode              => Current_Mode,
         Level_Valid       => EVC_Levels.Valid,
         Level             => EVC_Levels.Level,
         --  the level transitions of the cycle (EVC_Levels, 5.10)
         Level_Switched    => EVC_Levels.Switched_To (L1)
                              or else EVC_Levels.Switched_To (L2),
         Switched_To_L1    => EVC_Levels.Switched_To (L1),
         Desk_Open         => EVC_Train_Inputs.Desk_Open,
         Passive_Shunting  => EVC_Train_Inputs.Passive_Shunting_Permitted,
         Controller        => Controller_Now,
         Train_Data_Valid  => EVC_Train_Data.Valid,
         --  the train running number of the start of mission (5.4.2)
         TRN_Valid         => EVC_Mission.TRN_Status = EVC_Mission.Valid,
         --  5.4.5.3 a): the extent of "only at S10 and S20" shared with
         --  the level entry (EVC_Core.Inputs), the two terms below
         --  inside it; a registration timed out (A42 -> D9) is S10
         SoM_Started       => SoM_Not_At_S10_S20,
         TD_Ack_Awaited    => EVC_Sessions.Train_Data_Awaited,
         SoM_Opening       => SoM_Radio_Wait,
         Speed_Est         =>
           EVC_Supervision_Input.Speed_Cms_T
             (Natural'Min (Natural (Odometer_Now.V_Est),
                           EVC_Supervision_Input.Speed_Cms_T'Last)),
         Antenna_Offset    =>
           EVC_Position.Front_Offset (EVC_Position.Orientation),
         Brake_Release_Ack => Brake_Ack_Now and then not Ack_For_Protection,
         Now_Ms            => Unsigned_64 (Clock_Ms),
         TD_Change         => Config_Changed,
         TD_Validation     => (Config and TIU_Config_Validation) /= 0,
         TD_Category       => (Config and TIU_Config_Category) /= 0,
         TD_RBC_Stored     => EVC_Radio_Authority.Buffered_MA_Stored,
         SR_Distance_Passed => SR_Distance_Passed,
         SR_Listed         => EVC_Radio_Authority.Groups_Passed_Listed,
         SR_Stop_Always    => Version_Rules.SR_Stop_Always,
         SR_Unlisted       => EVC_Radio_Authority.Group_Passed_Unlisted,
         Radio_MA_L2       => EVC_Stored_Information.Radio_MA_Accepted
                              and then EVC_Levels.Valid
                              and then EVC_Levels.Level = L2,
         --  the start of mission's proposal comes first (EVC_Mission)
         Mode_Ack          => EVC_Driver_Requests.Mode_Acknowledged
                              and then not EVC_Mission.Ack_Taken,
         Filters           => Acceptance_Context);
      EVC_Procedures.Evaluate (Proc_Ctx, S, SDM_Result);
      --  4.4.11.1.6.5, 4.4.11.1.3.1 a): "Override" selected in SR: the SR
      --  speed limit and distance of the driver are deleted, the national
      --  values apply, the distance counted from here (EVC_Mission)
      if EVC_Procedures.Condition (37) then
         EVC_Radio_Authority.Override_Selected;
      end if;
      if Current_Mode = M_SR and then EVC_Procedures.Condition (37) then
         EVC_Mission.Override_In_SR
           ((Mode        => Current_Mode,
             Level_Valid => EVC_Levels.Valid,
             Level       => EVC_Levels.Level,
             Standstill  => EVC_Odometry.Standstill,
             Desk_Open   => EVC_Train_Inputs.Desk_Open,
             Non_Leading => EVC_Train_Inputs.Non_Leading_Permitted,
             Sense       => EVC_Position.Orientation,
             V_NVSTFF    => EVC_National_Values.Current.Values.V_NVSTFF,
             D_NVSTFF    => EVC_National_Values.Current.Values.D_NVSTFF,
          In_Communication => EVC_Radio.In_Communication,
          --  read by EVC_Mission.Evaluate only
          SR_Authorisations => 0,
          Profile_Ack => False,
          Radio_MAs => 0,
          ID_Running => True));
      end if;
      --  ERA_ERTMS_015560 5.4.1.9: the texts to be acknowledged wait
      --  behind every acknowledgement asked of the driver and not given:
      --  a mode, a level transition, the system status message to be
      --  acknowledged (15.1.1.4.1: "NL no longer permitted", the entry
      --  the on-board saw sent) and a brake's release (3.14.1.9: the
      --  protections' brake, the procedures' brakes). decision: of a
      --  request asked in the same cycle as the text (5.4.1.9.1) the
      --  status entry and the procedures' brake are seen from the next
      --  cycle, so the text goes first (3) before 5) and 6)); the
      --  protections' brake, which the monitoring wrote earlier in this
      --  cycle, too: it holds the text once a cycle before sent its
      --  request to the DMI (Status_Brake_Sent), so a text and a request
      --  of the same cycle reach the DMI together and its FIFO puts the
      --  text first; the text waits only behind a request asked before it
      EVC_Text_Messages.Evaluate
        (Current_Mode, EVC_Levels.Valid, EVC_Levels.Level,
         S.Train.Est_Front, Unsigned_64 (Clock_Ms),
         Taken  => EVC_Acceptance.Accepted (EVC_Acceptance.Text_Message,
                                            Acceptance_Context),
         Asked  =>
           EVC_Mission.Proposed or else EVC_Procedures.Ack_Requested
           or else EVC_Levels.Ack_Asked
           or else EVC_JRU_Records.Entry_Shown (SS_NL_No_Longer_Permitted)
           or else (Brake_Output.Ack_Required
                    and then Status_Brake_Sent = Brake_Ack)
           or else EVC_Procedures.Brake_Demand.Ack_Required,
         Request => Brake_Output.Ack_Required,
         Ack_Always => Version_Rules.Ack_Ends_Text);
   end Run_Procedures;

   function Any_Holds (L : Condition_List_T) return Boolean is
     (for some I in L'Range =>
        L (I) /= 0 and then EVC_Transition_Conditions.Holds (L (I)));

   procedure Run_Mode_Machine is
      From          : constant Mode_T := Current_Mode;
      Best          : Mode_T := From;
      Best_Priority : Priority_T := No_Transition;
   begin
      for To in Mode_T loop
         if To /= M_NP
           and then Transitions (From, To) /= No_Transition
           and then (Best_Priority = No_Transition
                     or else Transitions (From, To) < Best_Priority)
           and then Any_Holds (Conditions (From, To))
         then
            Best := To;
            Best_Priority := Transitions (From, To);
         end if;
         pragma Loop_Invariant
           (if Best_Priority = No_Transition
            then Best = From
            else Transitions (From, Best) = Best_Priority
                 and then Best /= M_NP);
         pragma Loop_Invariant
           (if From = M_NP and then To >= M_SB
            then Best_Priority /= No_Transition);
         pragma Loop_Invariant
           (if From = M_NP and then Best_Priority /= No_Transition
            then Best = (if EVC_Driver_Requests.Isolation_Selected
                           and then To >= M_IS
                         then M_IS else M_SB));
      end loop;
      Current_Mode := Best;
   end Run_Mode_Machine;

   procedure Delete_On_Mode_Entry (To : Mode_T) is
   begin
      EVC_Track_Description.Delete
        ((Track       => To in M_NP | M_SB | M_PS | M_SH | M_SR | M_SL
                             | M_NL | M_UN | M_TR | M_SN | M_RV,
          PBD         => To in M_NP | M_SB | M_PS | M_SH | M_SM | M_SR
                             | M_SL | M_NL | M_UN | M_TR | M_SN | M_RV,
          Suitability => To in M_NP | M_SB | M_PS | M_SH | M_SM | M_SR
                             | M_SL | M_NL | M_UN | M_TR | M_SN | M_RV,
          TSR         => To in M_NP | M_SB | M_PS | M_SH | M_SL | M_NL
                             | M_SN | M_RV,
          Adhesion    => To in M_NP | M_SB | M_PS | M_SH | M_SL | M_NL
                             | M_SN));
      --  the MA, the mode profile, the signalling related speed
      --  restriction; SM is entered only by [81], with the MA of the
      --  Supervised Manoeuvre authorisation accepted in the cycle (its
      --  row: "U" in SM, "D" in the other modes but PT; the MA it
      --  replaced went with its mode profile, 3.12.4.3)
      if To in M_NP | M_SB | M_PS | M_SH | M_SR | M_SL | M_NL
             | M_UN | M_TR | M_SN | M_RV
      then
         EVC_Movement_Authority.Delete_MA;
      end if;
      EVC_Track_Conditions.Reset
        (Rest   => To in M_NP | M_SB | M_PS | M_SH | M_SR | M_SL | M_UN
                       | M_SN | M_RV,
         Horn   => To in M_NP | M_SB | M_PS | M_SH | M_SR | M_SL | M_NL
                       | M_UN | M_TR | M_PT | M_SN | M_RV,
         BMM    => To in M_NP | M_SB | M_PS | M_SH | M_SR | M_SL | M_RV);
      if To in M_NP | M_SB | M_PS | M_SH | M_SR | M_SL | M_NL | M_UN
             | M_TR | M_SN | M_RV
      then
         EVC_Position.Delete_Linking;
      end if;
      if To in M_NP | M_PS | M_SH | M_SL | M_SN | M_RV then
         EVC_Position.Delete_Geo;
      end if;
      --  the adhesion factor from the driver
      if To in M_NP | M_SB | M_PS | M_SH | M_SL | M_NL then
         EVC_Stored_Information.Set_Driver_Slippery (False);
      end if;
      --  (the train position: "D" in SL when invalid, and the deletions
      --  of 5.4.3.2 after E10, E12, E30, E31, E32 when still invalid: the
      --  position of this on-board is never "invalid", nothing is kept
      --  over No Power)
   end Delete_On_Mode_Entry;

   procedure Revoke_Brake_Reasons (From, To : Mode_T) is
      pragma Annotate (GNATprove, Unhide_Info, "Expression_Function_Body",
                       Entered_By_Table);
      --  4.12.1.2 Table-footnote [2]: the SM authorisation changes the
      --  train orientation (SM is entered by an authorisation only, 4.6.3
      --  [81], and this is the last one taken)
      SM_Turned : constant Boolean := EVC_Radio_Authority.SM_Opposite;
   begin
      Entered_Turned := SM_Turned;
      --  4.12: Speed & Distance monitoring revoked in NP, SB, TR (to be
      --  re-evaluated in the others: the monitoring runs again on the
      --  data of the new mode)
      if To in M_NP | M_SB | M_TR then
         SDM_State.TCO := False;
         SDM_State.SB := False;
         SDM_State.EB := False;
         SDM_State.EB_For_SB := False;
      elsif To /= From then
         SDM_State.Reevaluate := True;
      end if;
      --  4.12: Roll Away Protection revoked in NP, SB, TR, SN; the
      --  Unauthorised Direction Movement Protection in NP, SB, SH, UN, TR,
      --  SN and, from PT, in FS, LS, SR, OS ([1]); the Standstill
      --  Supervision in NP, SH, SM, FS, LS, SR, OS, SL, UN, TR, SN; in IS
      --  the on-board is isolated from the brakes (4.4.3.1.1)
      --  [2]: both protections revoked entering SM by an authorisation
      --  that changes the train orientation
      if To in M_NP | M_SB | M_TR | M_SN | M_IS
        or else (To = M_SM and then SM_Turned)
      then
         Brake_State.Roll_Away := (others => <>);
      end if;
      if To in M_NP | M_SB | M_SH | M_UN | M_TR | M_SN | M_IS
        or else (From = M_PT and then To in M_FS | M_LS | M_SR | M_OS)
        or else (To = M_SM and then SM_Turned)
      then
         Brake_State.Direction := (others => <>);
      end if;
      if To in M_NP | M_SH | M_SM | M_FS | M_LS | M_SR | M_OS | M_SL
             | M_UN | M_TR | M_SN | M_IS
      then
         Brake_State.Standstill := (others => <>);
      end if;
      --  the brake of a movement while the driver modifies the Train Data
      --  (3.18.3.3.1) in NP, SB, SH (4.12.1.2) and IS
      if To in M_NP | M_SB | M_SH | M_IS then
         Brake_State.Data_Entry := False;
      end if;
      --  the brake of a movement while the driver enters the SR speed /
      --  distance limits in every mode other than SR (4.12.1.2 Table: R
      --  in NP, SB, SH, FS, LS, OS, UN, TR, SN, the others not relevant)
      if To /= M_SR then
         Brake_State.SR_Entry := False;
      end if;
      --  the service brake of T_NVCONTACT revoked in NP, SB, SH, SR, UN,
      --  TR, SN (4.12.1.2 Table)
      EVC_Sessions.Revoke_Contact_Brake (To);
   end Revoke_Brake_Reasons;

   procedure Enter_Mode (From, To : Mode_T) is
      NV : constant EVC_Supervision_Input.National_Values_T :=
        EVC_National_Values.Current.Values;
   begin
      --  the procedures and the text messages first: the trip and its
      --  reason, the requests for acknowledgement, their information of
      --  4.10 (the stop shunting on desk opening, the list of balise
      --  groups for the SH area, the reversing information, the text
      --  messages) and their brakes of 4.12
      EVC_Procedures.Mode_Changed (From, To, Proc_Ctx, Snapshot);
      EVC_Text_Messages.Mode_Changed (From, To);
      EVC_Levels.Mode_Entered (From, To);
      EVC_Mission.Mode_Entered
        (From, To,
         (Mode        => To,
          Level_Valid => EVC_Levels.Valid,
          Level       => EVC_Levels.Level,
          Standstill  => EVC_Odometry.Standstill,
          Desk_Open   => EVC_Train_Inputs.Desk_Open,
          Non_Leading => EVC_Train_Inputs.Non_Leading_Permitted,
          Sense       => EVC_Position.Orientation,
          V_NVSTFF    => NV.V_NVSTFF,
          D_NVSTFF    => NV.D_NVSTFF,
          In_Communication => EVC_Radio.In_Communication,
          --  read by EVC_Mission.Evaluate only
          SR_Authorisations => 0,
          Profile_Ack => False,
          Radio_MAs => 0,
          ID_Running => True));
      Delete_On_Mode_Entry (To);
      Revoke_Brake_Reasons (From, To);
   end Enter_Mode;

   procedure Sync_Train_Length is
      --  6.6.2.1.2, 6.6.2.2.3: with the rule the front end is the
      --  engine's and 4.4.7.1.6 b) does not apply
      Engine_Front : constant Boolean := Version_Rules.Engine_Front;
      --  4.4.7.1.6 b), 3.6.1.7: Stand-By without valid Train Data with the
      --  safe consist length, the train's rear end by the consist
      Consist_SB : constant Boolean :=
        Current_Mode = M_SB and then not EVC_Train_Data.Valid
        and then not EVC_Train_Data.Manoeuvre_Set
        and then EVC_Train_Data.Consist_Available
        and then not Engine_Front;
      --  the train orientation is the active cab's (3.6.1.7)
      Same : constant Boolean :=
        (case EVC_Position.Active_Cab is
            when EVC_Position.Cab_A  =>
               EVC_Position.Orientation = EVC_Distances.Plus,
            when EVC_Position.Cab_B  =>
               EVC_Position.Orientation = EVC_Distances.Minus,
            when EVC_Position.No_Cab => True);
      --  the front and rear end of the engine are the train's
      Engine : constant Boolean :=
        Current_Mode in M_SL | M_SH | M_NL | M_PS
        or else (Current_Mode = M_SB and then not EVC_Train_Data.Valid
                 and then not EVC_Train_Data.Manoeuvre_Set
                 and then not Consist_SB);
      Length : constant EVC_Distances.Length_T :=
        (if Engine then EVC_Config.Current.Train.Engine_Length
         elsif Consist_SB then EVC_Train_Data.Consist_Train_Length (Same)
         else EVC_Train_Data.Length);
   begin
      if Engine or else Consist_SB or else EVC_Train_Data.Valid
        or else EVC_Train_Data.Manoeuvre_Set
      then
         if not EVC_Position.Train_Length_Known
           or else EVC_Position.Length_Of_Train /= Length
         then
            EVC_Position.Set_Train_Length (Length);
         end if;
      elsif EVC_Position.Train_Length_Known then
         EVC_Position.Unset_Train_Length;
      end if;
      --  3.6.1.3.4: the front end by the consist in front of or in rear
      --  of the engine, the rear end from it
      EVC_Position.Set_Standby_Front
        (On => Consist_SB and then EVC_Train_Data.Consist_Known,
         C  => EVC_Train_Data.Consist);
      --  3.6.4.1.5 last sentence: gamma 1 in Stand-By without valid Train
      --  Data with the safe consist length, and while a Supervised
      --  Manoeuvre request awaits its answer (decision: with the safe
      --  consist length last received, the one the request carried);
      --  from the first authorisation the term is the position's own;
      --  with the rule of 6.6.2.1.2 none in Stand-By (decision: the terms
      --  measure the consist in front of or in rear of the engine that
      --  the front end no longer takes into account)
      EVC_Position.Set_Gamma
        (On => not EVC_Position.Manoeuvre_Orientation
               and then EVC_Train_Data.Consist_Known
               and then ((Current_Mode = M_SB
                          and then not EVC_Train_Data.Valid
                          and then EVC_Train_Data.Consist_Available
                          and then not Engine_Front)
                         or else EVC_Sessions.SM_Waiting),
         C  => EVC_Train_Data.Consist);
   end Sync_Train_Length;

   procedure Finish_Procedures is
   begin
      EVC_Procedures.Finish_Cycle (Proc_Ctx, Current_Mode, Snapshot);
      if EVC_Movement_Authority.Trip_Ordered
        and then EVC_Levels.Valid and then EVC_Levels.Level = L1
      then
         EVC_Movement_Authority.Clear_Trip_Order;
      end if;
   end Finish_Procedures;

   --  5.21.2.2 A075, A095, 3.18.3.9: the authorisation acted on, its MA
   --  in the direction Opposite or not
   procedure Act_On_Manoeuvre (Opposite : Boolean)
     with Global => (Input    => EVC_Config.State,
                     Proof_In => EVC_Odometry.State,
                     In_Out   => (EVC_Train_Data.State, EVC_Position.State,
                                  EVC_Sessions.State)),
          Post => EVC_Position.Manoeuvre_Orientation
                  and then EVC_Position.Orientation
                           = (if Opposite
                              then EVC_Distances.Opposite
                                     (EVC_Position.Orientation'Old)
                              else EVC_Position.Orientation'Old)
                  and then EVC_Position.Active_Cab
                             = EVC_Position.Active_Cab'Old
                  and then EVC_Position.LRBG = EVC_Position.LRBG'Old
                  and then (if not Opposite
                              and then EVC_Position.Manoeuvre_Orientation'Old
                            then EVC_Position.Doubt_Over
                                   = EVC_Position.Doubt_Over'Old
                                 and then EVC_Position.Doubt_Under
                                            = EVC_Position.Doubt_Under'Old)
   is
   begin
      EVC_Sessions.Request_Position_Report;
      EVC_Position.Shift_For_Manoeuvre (Opposite, EVC_Train_Data.Consist);
      if not EVC_Train_Data.Manoeuvre_Set then
         EVC_Train_Data.Start_Manoeuvre_Set (EVC_Config.Current.Train);
      end if;
   end Act_On_Manoeuvre;

   procedure Adjust_For_Manoeuvre (Same : out Boolean) is
      Slot : constant EVC_Radio_Info.Count_T := EVC_Radio_Authority.SM_Slot;
   begin
      Same := EVC_Radio_Authority.SM_Taken
              and then not EVC_Radio_Authority.SM_Opposite;
      if EVC_Radio_Authority.SM_Taken and then EVC_Radio_Authority.SM_Opposite
      then
         if Slot in 1 .. EVC_Radio_Info.Count
           and then EVC_Stored_Information.Turned_MA_Accepted
                      (Slot,
                       EVC_Position.Turned_Front_X (EVC_Train_Data.Consist))
         then
            EVC_Track_Description.Delete ((others => True));
            EVC_Movement_Authority.Delete_MA;
            EVC_Track_Conditions.Reset
              (Rest => True, Horn => True, BMM => True);
            EVC_Position.Delete_Linking;
            EVC_Position.Delete_Geo;
            --  3.7.3.4 b): the level transition orders and the RBC
            --  transition order (3.6.1.1 a), the table of 3.6.4.2.4)
            EVC_Levels.Delete_Orders;
            EVC_Sessions.Delete_RBC_Order;
            EVC_Sessions.Manoeuvre_Turned;
            Act_On_Manoeuvre (True);
         elsif Slot > 0 then
            EVC_Stored_Information.Ignore_Radio_Message (Slot);
         end if;
      elsif not EVC_Radio_Authority.SM_Taken
        and then (Current_Mode = M_NL or else not EVC_Mission.Mission)
      then
         if EVC_Position.Manoeuvre_Orientation then
            EVC_Position.End_Manoeuvre;
         end if;
         if EVC_Train_Data.Manoeuvre_Set then
            EVC_Train_Data.End_Manoeuvre_Set;
         end if;
      end if;
   end Adjust_For_Manoeuvre;

   procedure Confirm_Manoeuvre (Same : Boolean) is
      Slot : constant EVC_Radio_Info.Count_T := EVC_Radio_Authority.SM_Slot;
   begin
      if Same
        and then EVC_Radio_Authority.SM_Taken
        and then not EVC_Radio_Authority.SM_Opposite
        and then Slot > 0
        and then EVC_Stored_Information.MA_Of (Slot)
      then
         Act_On_Manoeuvre (False);
      end if;
   end Confirm_Manoeuvre;

   procedure Revalidate_Kept is
      use type EVC_Odometry.Cold_T;
      No_Cold : Boolean;
   begin
      if Kept_Pending
        and then EVC_Odometry.Cold /= EVC_Odometry.Cold_Unknown
      then
         No_Cold := EVC_Odometry.Cold = EVC_Odometry.No_Cold_Movement
           and then not Kept_Valid.Moved;
         if No_Cold then
            if Kept_Valid.Level then
               EVC_Levels.Revalidate;
            end if;
            if Kept_Valid.Position then
               EVC_Position.Revalidate;
            end if;
            if Kept_Valid.Contact then
               EVC_Radio.Revalidate_Contact;
            end if;
         else
            EVC_Levels.Delete_Table;
         end if;
         EVC_Loop.Revalidate (No_Cold and then Kept_Valid.Position,
                              EVC_Position.SOLR);
         Kept_Pending := False;
      end if;
   end Revalidate_Kept;

   procedure Delete_Invalid_Position (From, To : Mode_T) is
   begin
      if ((From = M_SB and then To in M_SN | M_UN | M_SR | M_NL | M_SH)
          or else To = M_SL)
        and then EVC_Position.Status = EVC_Position.Invalid
      then
         EVC_Position.Delete_Position;
      end if;
   end Delete_Invalid_Position;

   procedure Save_Retained is
      --  every field is set below
      K : EVC_Retained.Kept_T;
   begin
      K.Saved := True;
      K.Level_Known := EVC_Levels.Status /= Unknown;
      K.Level := EVC_Levels.Level;
      K.Table := EVC_Levels.Table;
      --  4.11.1.4: the order of SH, PS or SM not evaluated yet
      EVC_Levels.Keep_Order (K.Order);
      EVC_Position.Keep (K.Position);
      --  the EOLM, with the position's reference
      EVC_Loop.Keep (K.Position.Ref, K.EOLM);
      --  the RBC contact information (EVC_Sessions writes it)
      K.RBC := EVC_Radio.Contact;
      --  3.5.6.2
      K.Network := EVC_Radio.Network;
      --  3.17.2.9: the system version operated
      K.Version_Known := True;
      K.Operated_X := EVC_System_Version.Operated;
      --  3.18.2.7: the national values applicable
      EVC_National_Values.Keep (K.National);
      --  3.15.9.5
      EVC_VBC.Keep (K.VBC);
      --  4.10 column NP: the generic LS function marker, unchanged
      K.LS_Marker := EVC_LS_Display.Marker_Stored;
      --  4.10 column NP: the language the driver selected, unchanged
      K.Language := Driver_Language;
      --  saved in the cycles of an on-board not failed (Tick) and at the
      --  power-up: the mark of Isolation with the mode IS (4.6.2: left by
      --  [29] only); the mark of System Failure is Enter_Failure's
      --  (EVC_Retained.Mark_Failure)
      K.Mark := (if Current_Mode = M_IS then EVC_Retained.Isolation_Mark
                 elsif Fault_Kept_Mode (Current_Mode) and then Fault_Held
                 then EVC_Retained.Fault_Mark
                 else EVC_Retained.No_Mark);
      --  4.11.1.1: what No Power will set invalid, so that no cold
      --  movement may make it valid again
      K.Position_Valid := EVC_Position.Status = EVC_Position.Valid;
      K.Level_Valid := EVC_Levels.Status = Valid;
      EVC_Retained.Save (K);
   end Save_Retained;

end EVC_Core.Modes;
