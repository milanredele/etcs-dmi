--  ETCS on-board (EVC)
--  EVC_Core.Stored, implementation.

pragma Unevaluated_Use_Of_Old (Allow);

with EVC_Core.Records; use EVC_Core.Records;
with EVC_Core.Inputs; use EVC_Core.Inputs;
with EVC_Core.Modes;

with EVC_Fixed;
with EVC_DMI_Port;
with EVC_Acceptance;
with ETCS_Message;
with ETCS_Catalogue;
with ETCS_Bits;
with ETCS_Variables;

package body EVC_Core.Stored
  with SPARK_Mode => On
is

   use type EVC_Bytes.Byte_Array;
   use type EVC_Mission.Data_Status_T;
   use type ETCS_Message.Status_T;

   --  4.8.4, the rows Plain Text Information and Fixed Text Information,
   --  for the texts of the radio messages (EVC_Text_Messages.Take_Radio):
   --  the third filter in the mode of C (R in PS, SH, SL, NL; [2] in SB);
   --  in PT, [1] for level 2: after the recognition of the exit from TR
   --  @req 4.8.4.2 Table
   function Radio_Text_Mode (C : EVC_Acceptance.Context_T) return Boolean
   is (EVC_Acceptance.Third_Filter (EVC_Acceptance.Text_Message, C)
       or else (C.Mode = M_PT
                and then EVC_Radio_Authority.Trip_Exit_Recognised))
     with Global => EVC_Radio_Authority.State;

   procedure Update_Position is
   begin
      --  the linking accepted by 4.8 and checked in the modes
      --  of 4.5.2 (3.4.4.2.1.1 b)
      EVC_Position.Set_Linking_Context
        (Accept_Info => EVC_Acceptance.Accepted
                          (EVC_Acceptance.Linking, Acceptance_Context)
                        --  4.8.3 [1]: kept in the balise
                        --  transition buffer instead, taken at the
                        --  transition (Release_Unit_Packets)
                        and then not EVC_Acceptance.Stored
                                       (EVC_Acceptance.Linking,
                                        Acceptance_Context),
         Check       => Linking_Check_Mode (Current_Mode),
         --  4.8.4.2: packet 79 of a balise group in the mode's column
         Accept_P79  => EVC_Acceptance.Accepted
                          (EVC_Acceptance.Geographical_Position,
                           Acceptance_Context),
         --  3.14.3.6: the information of the
         --  groups read during a movement opposite to the authorised
         --  direction is ignored. Decision: that movement is the one the
         --  unauthorised direction protection watches or brakes for
         --  (3.14.3.2, EVC_Brake_Commands, from the cycle before: a group
         --  read in the cycle the movement is first detected still counts)
         Ignore_Info    => Brake_State.Direction.Watching
                           or else Brake_State.Direction.Braking,
         --  4.8.4.1.1: a linking after a packet 136 is infill information;
         --  stored by 4.8.3 [1], it is kept in the transition buffer
         --  (EVC_Stored_Information.Keep_Unit_Packets) instead
         Accept_Infill  => EVC_Acceptance.Accepted
                             (EVC_Acceptance.Linking,
                              Acceptance_Context (Infill => True))
                           and then not EVC_Acceptance.Stored
                                     (EVC_Acceptance.Linking,
                                      Acceptance_Context (Infill => True)));
      EVC_Position.Update
        (Cab_A_Active => TIU_Now (Cab_A_Active),
         Cab_B_Active => TIU_Now (Cab_B_Active),
         Sampled      => Odometer_Fresh,
         Sample       => Odometer_Now,
         Mode         => Current_Mode,
         Level        => EVC_Levels.Level,
         Now_Ms       => Unsigned_64 (Clock_Ms));
      for I in 1 .. EVC_Position.Event_Count loop
         declare
            E : constant EVC_Position.Event_T := EVC_Position.Event (I);
         begin
            Put_Event (EVC_Position.Event_Code (E.Kind), E.B2, E.B3, E.B4);
         end;
      end loop;
      Standstill := Odometer_Now.V_Max = 0;
      --  5.8.2.1 a): "the train speed" is the estimated speed, the one
      --  shown to the driver and used for the speed monitoring
      --  (3.13.10.2.1), not its upper bound V_max
      Below_Override :=
        Natural (Odometer_Now.V_Est) <= EVC_National_Values.V_NVALLOWOVTRP;
   end Update_Position;

   function Mode_Speed return EVC_Supervision_Input.Speed_Cms_T is
     (EVC_Procedures.Mode_Speed
        (Current_Mode, EVC_National_Values.Current.Values,
         EVC_Mission.SR_Speed));

   function SR_Distance return EVC_Odometry.Virtual_T is
     (EVC_Radio_Authority.SR_Distance_Of
        (EVC_Mission.SR_Distance, EVC_Mission.Loop_SR_After));

   function SR_Distance_Passed return Boolean is
     (SR_Distance.Active
      and then EVC_Odometry.Remaining_Estimated (SR_Distance) < 0);

   --  The frame position of the max safe front end the snapshot gives the
   --  supervision (EVC_Stored_Information's train frame)
   function Max_Front_X return EVC_Distances.Dist_T is
     (if EVC_Position.Status = EVC_Position.Valid
        and then EVC_Position.SOLR.Valid
      then EVC_Distances.Advance
             (EVC_Position.SOLR.X, EVC_Position.Orientation,
              EVC_Position.SOLR_Max_Safe_Front)
      else EVC_Position.Front_X);

   --  Of two frame positions, the nearer along sense S
   function Nearer (S : EVC_Distances.Sense_T; A, B : EVC_Distances.Dist_T)
     return EVC_Distances.Dist_T
   is (if S = EVC_Distances.Plus then EVC_Distances.Dist_T'Min (A, B)
       else EVC_Distances.Dist_T'Max (A, B));

   --  decision: the supervision reads one end of the SR distance against
   --  the estimated front end (3.6.7.3 a)) and against the max safe front
   --  end (3.6.7.3 b)); the end is the nearer along the orientation of
   --  the end placed by a) from the estimated front end and the end placed
   --  by b) from the max safe front end of the snapshot (its confidence
   --  interval against the SOLR, reset by a new one): the restrictive
   --  side of one end for two rules
   function SR_End return EVC_Distances.Dist_T is
     (Nearer (EVC_Position.Orientation,
              EVC_Distances.Advance
                (EVC_Position.Front_X, EVC_Position.Orientation,
                 EVC_Odometry.Remaining_Estimated (SR_Distance)),
              EVC_Distances.Advance
                (Max_Front_X, EVC_Position.Orientation,
                 EVC_Odometry.Remaining_Max_Safe (SR_Distance))));

   --  The juridical records of the stored information's events from the
   --  event From on: those of the cycle's Evaluate (From 1), or those a
   --  release from the transition buffer added after them, put before the
   --  next Evaluate clears them (each event put once)
   procedure Put_Stored_Events (From : Positive)
     with Global => (Input  => (Clock_Ms, EVC_Stored_Information.State),
                     In_Out => EVC_Outbox.Queue)
   is
   begin
      for I in From .. EVC_Stored_Information.Event_Count loop
         declare
            E : constant EVC_Stored_Information.Event_T :=
              EVC_Stored_Information.Event (I);
         begin
            Put_Event (JRU_Stored, E.Info, E.Change, E.Detail);
         end;
      end loop;
      --  the records dropped since the record From (those dropped before
      --  it put by the step that made them), as one record
      declare
         Made : constant Natural := EVC_Stored_Information.Records_Made;
         Seen : constant Natural :=
           Natural'Max (From - 1, EVC_Stored_Information.Max_Events);
      begin
         if Made > Seen then
            Put_Event (JRU_Stored, EVC_Stored_Information.Info_Records,
                       EVC_Stored_Information.Change_Lost,
                       EVC_Bytes.Byte (Natural'Min (Made - Seen, 255)));
         end if;
      end;
   end Put_Stored_Events;

   --  The juridical records of the position's events from the event From
   --  on: those a step after Update_Position added (a refused group's
   --  identity and its linking reaction, EVC_Position.Refuse_Taken), put
   --  by that step before the next Update clears them (each event put
   --  once: Update_Position puts those of the Update)
   procedure Put_Position_Events (From : Positive)
     with Global => (Input  => (Clock_Ms, EVC_Position.State),
                     In_Out => EVC_Outbox.Queue)
   is
   begin
      for I in From .. EVC_Position.Event_Count loop
         declare
            E : constant EVC_Position.Event_T := EVC_Position.Event (I);
         begin
            Put_Event (EVC_Position.Event_Code (E.Kind), E.B2, E.B3, E.B4);
         end;
      end loop;
   end Put_Position_Events;

   --  The two above: the stored information's events from Stored_From,
   --  then the position's from Position_From
   procedure Put_Step_Events (Stored_From, Position_From : Positive)
     with Global => (Input  => (Clock_Ms, EVC_Stored_Information.State,
                                EVC_Position.State),
                     In_Out => EVC_Outbox.Queue)
   is
   begin
      Put_Stored_Events (Stored_From);
      Put_Position_Events (Position_From);
   end Put_Step_Events;

   --  A.3.4.1.3 [1], [10]: a deletion beyond a location asked by the
   --  stored information applied at once to the stores of the other
   --  units, before they take the information of the cycle: the linking,
   --  the SH list and the reversing area, the RBC transition order whose
   --  border is beyond
   procedure Apply_Cut
     with Global => (Input    => Current_Mode,
                     Proof_In => EVC_Odometry.State,
                     In_Out   => (EVC_Stored_Information.State,
                                EVC_Position.State, EVC_Procedures.State,
                                EVC_Sessions.State, EVC_Radio.State,
                                EVC_Text_Messages.State)),
          Post => EVC_Position.Orientation = EVC_Position.Orientation'Old
                  and then EVC_Position.Manoeuvre_Orientation
                             = EVC_Position.Manoeuvre_Orientation'Old
                  and then EVC_Position.Active_Cab
                             = EVC_Position.Active_Cab'Old
                  and then EVC_Position.LRBG = EVC_Position.LRBG'Old
                  and then EVC_Position.Doubt_Over
                             = EVC_Position.Doubt_Over'Old
                  and then EVC_Position.Doubt_Under
                             = EVC_Position.Doubt_Under'Old
                  and then EVC_Position.Status = EVC_Position.Status'Old
                  and then EVC_Stored_Information."="
                             (EVC_Stored_Information.Built,
                              EVC_Stored_Information.Built'Old)
   is
   begin
      if EVC_Stored_Information.Cut_Due then
         EVC_Position.Delete_Linking_Beyond
           (EVC_Stored_Information.Cut_X,
            From => EVC_Stored_Information.Cut_Rank);
         EVC_Procedures.Delete_Beyond (EVC_Stored_Information.Cut_X,
                                       In_SH => Current_Mode = M_SH);
         EVC_Text_Messages.Delete_Pending_Beyond
           (EVC_Stored_Information.Cut_X,
            From => EVC_Stored_Information.Cut_Rank);
         if EVC_Position.Border_Beyond (EVC_Stored_Information.Cut_X) then
            EVC_Sessions.Delete_Prior_Order
              (From => EVC_Stored_Information.Cut_Rank);
            EVC_Position.Delete_Border;
         end if;
         EVC_Stored_Information.Cut_Taken;
      end if;
   end Apply_Cut;

   --  4.8.5.1, 4.8.5.3: the balise sets of EVC_Stored_Information and the
   --  radio sets of EVC_Radio_Authority are one transition buffer of
   --  three sets. The radio messages read from the port in this cycle
   --  stamped with its time; while the two hold more than three, the
   --  oldest of both deleted. Decision: a balise set is received at
   --  its group's first balise, a radio set in the cycle that read it;
   --  at the same time the radio set is the older (the port is read
   --  before the groups are evaluated)
   --  @req 4.8.5.1, 4.8.5.3
   procedure Bound_Transition_Buffer
     with Post => EVC_Stored_Information."="
                    (EVC_Stored_Information.Built,
                     EVC_Stored_Information.Built'Old)
   is
      Built_0 : constant EVC_Stored_Information.Built_T :=
        EVC_Stored_Information.Built
        with Ghost;
   begin
      EVC_Radio_Authority.Stamp_Buffered (Unsigned_64 (Clock_Ms));
      for I in 1 .. EVC_Radio_Authority.Buffer_Size loop
         pragma Loop_Invariant
           (EVC_Stored_Information."="
              (EVC_Stored_Information.Built, Built_0));
         exit when EVC_Radio_Authority.Buffered
                   <= EVC_Radio_Authority.Buffer_Size
                        - EVC_Stored_Information.Balise_Buffered;
         if EVC_Radio_Authority.Buffered = 0
           or else (EVC_Stored_Information.Balise_Buffered > 0
                    and then EVC_Stored_Information.Balise_Oldest_Ms
                               < EVC_Radio_Authority.Oldest_Buffered_Ms)
         then
            EVC_Stored_Information.Delete_Oldest_Balise_Set;
         else
            EVC_Radio_Authority.Delete_Oldest_Buffered;
         end if;
      end loop;
   end Bound_Transition_Buffer;

   --  5.17.2.2 A7 in the last cycle, with a Train Data set of the
   --  installation for the train configuration of the train interface
   --  (SUBSET-034 2.6.4.1: the bits 0 to 5 of its input): the set's
   --  Train Data (EVC_Train_Data; 3.18.3.4 by EVC_Sessions, 3.18.3.8 by
   --  the next Evaluate of the stored information), and Categories
   --  (3.18.3.7) when they changed the train category, axle load
   --  category, loading gauge or traction systems at standstill; without
   --  a set (2.6.4.4), the categories changed by the input's bit (D1).
   --  Decision: with a set, its comparison with the Train Data before
   --  decides 3.18.3.7, as it knows which data changed; the bit still
   --  decides the branch of D1 in EVC_Procedures
   --  @req 5.17.2.2 A7, 3.18.3.4, 3.18.3.7
   procedure Take_Train_Configuration (Categories : out Boolean)
     with Global => (Input  => (Config_Last, EVC_Procedures.State,
                                EVC_Config.State),
                     In_Out => EVC_Train_Data.State)
   is
      N       : constant Natural :=
        Natural (Config_Last) mod (EVC_Config.Configuration_Max + 1);
      I       : Natural;
      Changed : Boolean;
   begin
      Categories := EVC_Procedures.Train_Data_Categories_Changed;
      if EVC_Procedures.Train_Data_Changed_By_Interface
        and then EVC_Train_Data.Valid
      then
         I := EVC_Config.Set_Of_Configuration (N);
         if I > 0 then
            EVC_Train_Data.Take_Configuration_Set (I, Changed);
            Categories := Changed
              and then EVC_Procedures.Train_Data_Changed_At_Standstill;
            return;
         end if;
      end if;
      EVC_Train_Data.No_Configuration_Set;
   end Take_Train_Configuration;

   use type ETCS_Variables.NID_LOOP_T;

   --  3.4.5.2.1, 3.4.5.2.2: the loop message held for the cycle
   --  (EVC_Core.Inputs.Read_Loop_Messages) is accepted only when an EOLM
   --  is stored after the cycle's groups, the EOLM of this cycle
   --  counting, and the NID_LOOP of its header is the stored EOLM's;
   --  else its hold ends here, so that a reader after this step sees an
   --  accepted message only. Decision: the loop identity is NID_LOOP
   --  alone: the packet 134 carries no NID_C, its NID_LOOP is numbered
   --  within the country of the EOLM's group (7.5.1.89), and the
   --  header's NID_C is not compared (3.4.5.2.1 names the loop identity
   --  only; SUBSET-076 3170200 takes a message of another NID_C with the
   --  stored NID_LOOP)
   --  @req 3.4.5.2.1, 3.4.5.2.2
   procedure Judge_Loop_Message
     with Global => (Input  => EVC_Loop.State,
                     In_Out => EVC_Received.Store),
          Post   => (if EVC_Received.Has_Loop_Message
                     then EVC_Loop.Stored
                          and then EVC_Received.Loop_Header.NID_LOOP
                                   = EVC_Loop.NID_Loop)
   is
   begin
      if EVC_Received.Has_Loop_Message
        and then not (EVC_Loop.Stored
                      and then EVC_Received.Loop_Header.NID_LOOP
                               = EVC_Loop.NID_Loop)
      then
         EVC_Received.Drop_Loop_Message;
      end if;
   end Judge_Loop_Message;

   --  3.17.2.3, 3.17.2.6, 3.17.3.3: the system version of the loop
   --  message accepted by Judge_Loop_Message, taken before its packets
   --  are read; in level 1 only (3.17.3.6, 3.4.5: a loop serves level 1).
   --  The mismatch of 3.17.2.6: the national values in use were received
   --  from the trackside and none of their countries is the header's
   --  NID_C. Decision: the loop is not one of 3.18.2.4's balise groups,
   --  so the values themselves are kept (EVC_National_Values.Check_Country
   --  is not called); only the version follows the loop's country
   procedure Take_Loop_Version
     with Global => (Input  => (EVC_Received.Store, EVC_Levels.State,
                                EVC_National_Values.State),
                     In_Out => EVC_System_Version.State)
   is
      use type ETCS_Variables.NID_C_T;
      NV       : constant EVC_National_Values.Set_T :=
        EVC_National_Values.Current;
      C        : constant ETCS_Variables.NID_C_T :=
        EVC_Received.Loop_Header.NID_C;
      Mismatch : Boolean := NV.From_Trackside;
   begin
      if EVC_Received.Has_Loop_Message
        and then EVC_Modes."=" (EVC_Levels.Level, EVC_Modes.L1)
      then
         for I in 1 .. NV.Country_Count loop
            pragma Loop_Invariant (True);
            if NV.Countries (I) = C then
               Mismatch := False;
            end if;
         end loop;
         EVC_System_Version.Take_Loop
           (EVC_Received.Loop_Header.M_VERSION, Mismatch);
      end if;
   end Take_Loop_Version;

   --  The mode and the inputs of 4.8 and the SR distance for the stored
   --  information, as they are at the call (the version operated, read
   --  for its rules, may change within the step)
   function Stored_Context return EVC_Stored_Information.Mode_Context_T is
     ((Mode        => Current_Mode,
       Cab_Active  => EVC_Train_Inputs.Desk_Open,
       TRN_Valid   => EVC_Mission.TRN_Status = EVC_Mission.Valid,
       SR_Distance => Current_Mode = M_SR and then SR_Distance.Active,
       SR_End      => SR_End,
       TSR_Estimated => EVC_Core.Modes.Version_Rules.TSR_Estimated,
       ASP_Lower_Categories =>
         EVC_Core.Modes.Version_Rules.ASP_Lower_Categories,
       X1_Operated => EVC_System_Version.Operated = 1,
       Override_Active => EVC_Procedures.Override_Active));

   --  A shortened MA of a message refused as a whole for the room of a
   --  store, or left unstored by a limit of ours, since the last call of
   --  the stored information (Evaluate, then Take_Loop_Message): the
   --  service brake too, the stronger of a link's reaction and it.
   --  Decision: the user, 2026-12-17
   procedure React_To_Shortening is
   begin
      if EVC_Stored_Information.Shortening_Refused then
         EVC_Position.Refuse_Shortening;
      end if;
   end React_To_Shortening;

   --  3.16.3.1.1.2: the RBC of each radio message refused as a whole
   --  since the last Evaluate or Evaluate_Released (a profile store
   --  having no room for it) informed, once per message; 3.16.3.5.1: its
   --  own acknowledgement not sent
   procedure Report_Radio_Refusals is
   begin
      for I in EVC_Radio_Info.Index_T loop
         if EVC_Stored_Information.Radio_Refused (I)
           and then not EVC_Stored_Information.Radio_Refused_RIU (I)
         then
            declare
               use type EVC_Radio.Session_Ref_T;
               S : constant EVC_Radio.Session_Ref_T :=
                 (if EVC_Stored_Information.Radio_Refused_Accepting (I)
                  then EVC_Radio.Accepting else EVC_Radio.Supervising);
            begin
               if S /= EVC_Radio.No_Session then
                  EVC_Sessions.Take_Refused
                    (EVC_Radio.Session_T (S),
                     EVC_Stored_Information.Radio_Refused_Stamp (I));
               end if;
            end;
         end if;
      end loop;
   end Report_Radio_Refusals;

   --  3.16.1.4: the reactions to the messages of the cycle refused as a
   --  whole, a profile store having no room for them: a group's by
   --  EVC_Position (the LRBG kept), a radio message's RBC informed
   procedure React_To_Refusals is
   begin
      --  3.16.1.4: the reaction to a group's message refused as a whole,
      --  a profile store having no room for it (the LRBG kept)
      if EVC_Stored_Information.Group_Refused then
         EVC_Position.Refuse_Taken (EVC_Stored_Information.Refused_Group,
                                    EVC_Stored_Information.Refused_Linked);
      end if;
      Report_Radio_Refusals;
      React_To_Shortening;
      EVC_Stored_Information.Arm_Reaction_Shortening (Current_Mode);
   end React_To_Refusals;

   --  3.16.1.4: the reaction to a set of the balise transition buffer
   --  refused as a whole at its release, a profile store having no room
   --  for it. Decision (the user, 2026-12-14): the service brake of a
   --  group's refused message
   --  without its link's reaction (EVC_Position.Refuse_Taken, Linked
   --  False: the linking of that group was judged at its reception);
   --  and of a set or radio message whose shortened MA was refused or
   --  left unstored (React_To_Shortening, decision: the user,
   --  2026-12-17). Requested in the release itself, each after its own
   --  set or message (a later one of the release resets
   --  Shortening_Refused): EVC_Core.Tick runs the procedures, which
   --  command the brake of the cycle's requests (EVC_Procedures
   --  .Evaluate), after Release_Transition_Buffer, and the position
   --  clears the request only at the next Update_Position; armed here
   --  (Arm_Reaction_Shortening), the next Evaluate's Linking_Shortening
   --  withdraws the MA to a standing train
   procedure React_To_Released (Refused : Boolean) is
   begin
      if Refused then
         EVC_Position.Refuse_Taken (EVC_Stored_Information.Refused_Group,
                                    False);
      end if;
      React_To_Shortening;
      EVC_Stored_Information.Arm_Reaction_Shortening (Current_Mode);
   end React_To_Released;

   procedure Evaluate_Stored_Information is
      Frame : EVC_DMI_Port.Frame_Buffer_T;
      Last  : Natural;
      --  3.18.3.7 after the train interface's change (A7)
      TIU_Categories : Boolean;
      --  the first of the position's events of this step
      P0 : constant Positive := EVC_Position.Event_Count + 1;
      --  the position's part of the postcondition, asserted half way so
      --  that each half of the steps is proved apart
      Orientation_0 : constant EVC_Distances.Sense_T :=
        EVC_Position.Orientation with Ghost;
      Manoeuvre_0   : constant Boolean :=
        EVC_Position.Manoeuvre_Orientation with Ghost;
      Cab_0         : constant EVC_Position.Cab_T :=
        EVC_Position.Active_Cab with Ghost;
      LRBG_0        : constant EVC_Location.Anchor_T :=
        EVC_Position.LRBG with Ghost;
      Over_0        : constant EVC_Distances.Length_T :=
        EVC_Position.Doubt_Over with Ghost;
      Under_0       : constant EVC_Distances.Length_T :=
        EVC_Position.Doubt_Under with Ghost;
   begin
      Take_Train_Configuration (TIU_Categories);
      --  3.12.3: the text messages of the radio messages, while
      --  the origins of their LRBG are kept; 4.8.3: R [2] outside
      --  level 2 (a set of the transition buffer when level 2 is
      --  announced, taken at the release); 4.8.4 by the mode, a text
      --  rejected not kept
      EVC_Text_Messages.Take_Radio
        (Accepted => Acceptance_Context.Level_Valid
                     and then Acceptance_Context.Level = L2
                     and then Radio_Text_Mode (Acceptance_Context));
      --  3.18.4.6.2.1: the driver's adhesion choice
      EVC_Stored_Information.Take_Driver_Adhesion;
      --  the mode profile of the mode in use is no temporary
      --  EOA (3.12.4.7)
      EVC_Movement_Authority.Set_Mode_In_Use
        (case Current_Mode is
            when M_OS   => 0,
            when M_SH   => 1,
            when M_LS   => 2,
            when others => 3);
      --  the mode related speed restriction (3.11.7, Mode_Speed); the
      --  status of the special brakes for the speed restrictions to
      --  ensure a permitted braking distance (3.11.11.4); the mode and
      --  the inputs of 4.8 and the SR distance (in Trip, 4.8.4
      --  refuses the MA and the track description, 5.11.2.2 A035); the
      --  virtual limits of the last cycle (5.18.4.2, 5.18.8.3)
      --  the profile of the work area of the supervision (EVC_SDM.Step
      --  builds it anew before it reads it) as the work area of the PBD
      EVC_Stored_Information.Evaluate
        (Unsigned_64 (Clock_Ms),
         Mode_Speed,
         Work           => SDM_Work.Profile,
         Special_Active =>
           (EVC_Supervision_Input.Regenerative =>
              TIU_Now (Regenerative_Brake_Active),
            EVC_Supervision_Input.Eddy_Current =>
              TIU_Now (Eddy_Current_Brake_Active),
            EVC_Supervision_Input.Magnetic_Shoe =>
              TIU_Now (Magnetic_Shoe_Brake_Active),
            EVC_Supervision_Input.Electro_Pneumatic =>
              TIU_Now (EP_Brake_Active)),
         Additional     => TIU_Now (Additional_Brake_Active),
         Context        => Stored_Context,
         Virtual_Last   => SDM_Result.Virtual);
      pragma Assert (EVC_Stored_Information.Supervise_Of (Current_Mode));
      React_To_Refusals;

      --  3.18.3.7 a): after the Train Data entered in the last cycle, or
      --  changed by the train interface (5.17.2.2 A7)
      EVC_Stored_Information.Train_Data_Shortening
        (EVC_Mission.Categories_Changed or else TIU_Categories);
      --  3.4.5.1.4: the EOLM of the cycle's groups replaces the stored
      --  one; 3.4.5.1.6, 4.10.1.3: its deletion
      if EVC_Stored_Information.EOLM_Received then
         EVC_Loop.Take_EOLM (EVC_Stored_Information.Received_EOLM);
      end if;
      EVC_Loop.Evaluate (Current_Mode);
      Judge_Loop_Message;
      Take_Loop_Version;
      pragma Assert (EVC_Position.Orientation = Orientation_0
                     and then EVC_Position.Manoeuvre_Orientation
                                = Manoeuvre_0
                     and then EVC_Position.Active_Cab = Cab_0
                     and then EVC_Position.LRBG = LRBG_0
                     and then EVC_Position.Doubt_Over = Over_0
                     and then EVC_Position.Doubt_Under = Under_0);

      --  3.4.5.2.3: the packets of the loop message accepted, by the
      --  context of now
      EVC_Stored_Information.Take_Loop_Message
        (Unsigned_64 (Clock_Ms), Stored_Context);
      React_To_Shortening;
      EVC_Stored_Information.Arm_Reaction_Shortening (Current_Mode);
      Apply_Cut;
      --  3.18.3.7 b): the radio information held for a transition
      if (EVC_Mission.Categories_Changed or else TIU_Categories)
        and then EVC_Odometry.Standstill
      then
         EVC_Radio_Authority.Delete_Transition_Information;
      end if;
      Bound_Transition_Buffer;
      Put_Step_Events (1, P0);
      --  and again after the DMI's hello, the list as it is (a restarted
      --  DMI shows none)
      if EVC_Stored_Information.Track_Cond_Due or else DMI_Restarted then
         Track_Cond_Frame (EVC_Stored_Information.Track_Cond_Count,
                           EVC_Stored_Information.Track_Cond_List,
                           Frame, Last);
         EVC_Outbox.Put (DMI, Frame (1 .. Last));
      end if;
      --  3.15.10.3.1: the first Indication location of the last cycle's
      --  supervision, in Ceiling Speed monitoring only (3.15.10.1)
      EVC_Stored_Information.Set_Planning_Indication
        (SDM_Result.Active and then SDM_Result.Indication
           and then SDM_Result.Monitoring in EVC_SDM.CSM,
         Natural (EVC_Fixed.Num'Max
           (0, EVC_Fixed.Num'Min (SDM_Result.Indication_D, 6_553_400))));
      if EVC_Stored_Information.Planning_Due then
         Planning_Frame (EVC_Stored_Information.Planning, Frame, Last);
         if Last <= DMI_Max_Length then
            EVC_Outbox.Put (DMI, Frame (1 .. Last));
         end if;
      end if;
   end Evaluate_Stored_Information;

   procedure Release_Unit_Packets (Sets : Natural) is
      pragma Warnings
        (GNATprove, Off, """R"" is set by * but not used after*",
         Reason => "the reader of one packet is not used after it");
      R : ETCS_Bits.Reader (ETCS_Bits.Max_Bytes);
      K : ETCS_Catalogue.Packet_Kind_T;
      O0 : constant EVC_Distances.Sense_T := EVC_Position.Orientation;
      C0 : constant EVC_Position.Cab_T := EVC_Position.Active_Cab;
      L0 : constant EVC_Location.Anchor_T := EVC_Position.LRBG;
      DO0 : constant EVC_Distances.Length_T := EVC_Position.Doubt_Over;
      DU0 : constant EVC_Distances.Length_T := EVC_Position.Doubt_Under;
      M0 : constant Boolean := EVC_Position.Manoeuvre_Orientation;
      use type ETCS_Catalogue.Packet_Kind_T;
   begin
      for S in 1 .. Natural'Min (Sets,
                                 EVC_Stored_Information.Balise_Buffered)
      loop
         pragma Loop_Invariant
           (EVC_Position.Orientation = O0
            and then EVC_Position.Manoeuvre_Orientation = M0
            and then EVC_Position.Active_Cab = C0
            and then EVC_Position.LRBG = L0
            and then EVC_Position.Doubt_Over = DO0
            and then EVC_Position.Doubt_Under = DU0);
         for P in 1 .. EVC_Stored_Information.Balise_Set_Packets (S) loop
            pragma Loop_Invariant
              (EVC_Position.Orientation = O0
               and then EVC_Position.Manoeuvre_Orientation = M0
               and then EVC_Position.Active_Cab = C0
               and then EVC_Position.LRBG = L0
               and then EVC_Position.Doubt_Over = DO0
               and then EVC_Position.Doubt_Under = DU0);
            K := EVC_Stored_Information.Balise_Set_Kind (S, P);
            if K in ETCS_Catalogue.Track_P5 | ETCS_Catalogue.Track_P138
                  | ETCS_Catalogue.Track_P139
            then
               EVC_Stored_Information.Open_Balise_Packet (S, P, R);
               if K = ETCS_Catalogue.Track_P5 then
                  --  3.7.3.1 n), 8.4.1.3.1: a linking received as infill,
                  --  referred to the group the set's packet 136 names,
                  --  spliced into the stored linking; a set without a named
                  --  group keeps it out
                  if not EVC_Stored_Information.Balise_Set_Infill (S, P) then
                     EVC_Position.Take_Released_Linking
                       (R, EVC_Stored_Information.Balise_Set_Group (S),
                        EVC_Stored_Information.Balise_Set_Sense (S));
                  elsif EVC_Stored_Information.Balise_Set_Has_Named (S) then
                     EVC_Position.Take_Released_Infill_Linking
                       (R, EVC_Stored_Information.Balise_Set_Named (S),
                        EVC_Stored_Information.Balise_Set_Sense (S));
                  end if;
               else
                  EVC_Procedures.Take_Released
                    (K, R, EVC_Stored_Information.Balise_Set_X (S),
                     EVC_Stored_Information.Balise_Set_Sense (S));
               end if;
            end if;
         end loop;
      end loop;
   end Release_Unit_Packets;

   --  The oldest set of the balise transition buffer released: its
   --  packets of the other units, the set taken by the stores or refused
   --  as a whole, and the reaction to a refusal (React_To_Released)
   procedure Release_One_Set (Ctx : EVC_Stored_Information.Mode_Context_T)
   is
      Refused : Boolean;
   begin
      Release_Unit_Packets (1);
      EVC_Stored_Information.Release_Balise_Set
        (Unsigned_64 (Clock_Ms), Ctx, Refused);
      React_To_Released (Refused);
   end Release_One_Set;

   procedure Release_Transition_Buffer is
      First     : Positive;
      M_Status  : ETCS_Message.Status_T;
      S         : RTM_Session_T;
      Last      : Natural;
      Accepting : Boolean;
      Part      : Boolean;
      O0 : constant EVC_Distances.Sense_T := EVC_Position.Orientation;
      C0 : constant EVC_Position.Cab_T := EVC_Position.Active_Cab;
      L0 : constant EVC_Location.Anchor_T := EVC_Position.LRBG;
      DO0 : constant EVC_Distances.Length_T := EVC_Position.Doubt_Over;
      DU0 : constant EVC_Distances.Length_T := EVC_Position.Doubt_Under;
      M0 : constant Boolean := EVC_Position.Manoeuvre_Orientation;
      --  the first event of the releases, after those of the cycle's
      --  Evaluate already put (those dropped too); and of the position's
      E0 : constant Positive := EVC_Stored_Information.Records_Made + 1;
      P0 : constant Positive := EVC_Position.Event_Count + 1;

      Ctx      : constant EVC_Stored_Information.Mode_Context_T :=
        (Mode        => Current_Mode,
         Cab_Active  => EVC_Train_Inputs.Desk_Open,
         TRN_Valid   => EVC_Mission.TRN_Status = EVC_Mission.Valid,
         SR_Distance => Current_Mode = M_SR and then SR_Distance.Active,
         SR_End      => SR_End,
         TSR_Estimated => EVC_Core.Modes.Version_Rules.TSR_Estimated,
         ASP_Lower_Categories =>
           EVC_Core.Modes.Version_Rules.ASP_Lower_Categories,
         X1_Operated => EVC_System_Version.Operated = 1,
         Override_Active => EVC_Procedures.Override_Active);
   begin
      --  decision (the user, B8532): the information of the cycle that is
      --  not from a buffer (a group read in this cycle, the group whose
      --  own message carries the immediate order) was taken before this
      --  release (Update_Position, Evaluate_Stored_Information) and is
      --  the information in use at the moment the transition is effective
      --  (4.8.5.6 a)); 4.8.5.5 "at the same time" places it neither
      --  before nor after the released sets, so a released shortened MA
      --  deletes its linking beyond the new SvL (3.8.5.1.5), the
      --  restrictive side; the order of reception of the cycle
      --  (EVC_Position.Rank_T) is not used across the release
      --  (Next_Message before each set or message)
      --  4.8.5.5: the sets of balise groups kept for
      --  the transition to level 1 (4.8.3 [1]), released and taken in
      --  the cycle of the transition one by one in the sequence they have
      --  been received, each with its deletions before the next
      --  (4.8.5.6 a), b), 3.8.5.1.5)
      if EVC_Levels.Switched_To (L1) then
         for I in 1 .. 3 loop
            pragma Loop_Invariant
              (EVC_Position.Orientation = O0
               and then EVC_Position.Manoeuvre_Orientation = M0
               and then EVC_Position.Active_Cab = C0
               and then EVC_Position.LRBG = L0
               and then EVC_Position.Doubt_Over = DO0
               and then EVC_Position.Doubt_Under = DU0);
            exit when EVC_Stored_Information.Balise_Buffered = 0;
            EVC_Position.Next_Message;
            EVC_Sessions.Next_Message;
            EVC_Text_Messages.Next_Message;
            Release_One_Set (Ctx);
            Apply_Cut;
         end loop;
      end if;
      if not EVC_Levels.Switched_To (L2) then
         Put_Step_Events (E0, P0);
         return;
      end if;
      --  4.8.5.5 at the transition to level 2: the balise sets ([2]) and
      --  the radio messages kept for it released one by one in the
      --  sequence they have been received (Bound_Transition_Buffer), each
      --  judged in level 2 and taken before the next (4.8.5.6 a), b))
      if EVC_Radio_Authority.Buffered > 0 then
         EVC_Radio_Authority.Release_At_Transition;
      end if;
      for I in 1 .. 2 * EVC_Radio_Authority.Buffer_Size loop
         pragma Loop_Invariant
           (EVC_Position.Orientation = O0
            and then EVC_Position.Manoeuvre_Orientation = M0
            and then EVC_Position.Active_Cab = C0
            and then EVC_Position.LRBG = L0
            and then EVC_Position.Doubt_Over = DO0
            and then EVC_Position.Doubt_Under = DU0);
         exit when EVC_Stored_Information.Balise_Buffered = 0
           and then not EVC_Radio_Authority.Has_Released;
         --  4.8.5.6 a), b), 3.8.5.1.5: what was taken before this set or
         --  message is stored information for its deletions
         EVC_Position.Next_Message;
         EVC_Sessions.Next_Message;
         EVC_Text_Messages.Next_Message;
         if EVC_Stored_Information.Balise_Buffered > 0
           and then (not EVC_Radio_Authority.Has_Released
                     or else EVC_Radio_Authority.Buffered = 0
                     or else EVC_Stored_Information.Balise_Oldest_Ms
                               < EVC_Radio_Authority.Oldest_Buffered_Ms)
         then
            Release_One_Set (Ctx);
         else
            First := EVC_Radio_Info.Count + 1;
            Accepting := EVC_Radio_Authority.Released_Accepting;
            Part := EVC_Radio_Authority.Released_Part;
            EVC_Radio_Authority.Take_Released
              (S, Latched_RTM (1).Data, Last);
            EVC_Received.Receive_Message (Latched_RTM (1).Data (1 .. Last),
                                          M_Status, Message_Version (S));
            if M_Status = ETCS_Message.Accepted then
               --  4.8.2.1 c) exception 2: the Accepting RBC's; 4.8.5.2.1
               --  the set of a general message
               EVC_Radio_Authority.Take_Message (S, Unsigned_64 (Clock_Ms),
                                                 Accepting, Part);

               --  3.18.4.5.3: packet 140
               EVC_Mission.Take_RBC_TRN (Current_Mode);
            end if;
            --  the linking and the texts of the released set, taken in
            --  level 2
            EVC_Position.Take_Radio_Linking
              (EVC_Acceptance.Third_Filter (EVC_Acceptance.Linking,
                                            Acceptance_Context), First);
            EVC_Text_Messages.Take_Radio
              (First, Radio_Text_Mode (Acceptance_Context));
            EVC_Stored_Information.Evaluate_Released
              (First, Unsigned_64 (Clock_Ms), Ctx);
            Report_Radio_Refusals;
            --  the reaction of React_To_Released to its shortening
            React_To_Shortening;
            EVC_Stored_Information.Arm_Reaction_Shortening (Current_Mode);
         end if;
         Apply_Cut;
      end loop;
      Put_Step_Events (E0, P0);
   end Release_Transition_Buffer;

   procedure Take_Radio_Linking is
      C  : constant EVC_Acceptance.Context_T := Acceptance_Context;
      P0 : constant Positive := EVC_Position.Event_Count + 1;
   begin
      EVC_Position.Take_Radio_Linking
        (C.Level_Valid and then C.Level = L2
         and then EVC_Acceptance.Third_Filter (EVC_Acceptance.Linking, C));
      --  decision: the infill linking of a message 37 is not kept for a
      --  level 1 announced in level 2 (4.8.3 [1]), as its other infill
      --  information is not (no session with a radio infill unit there)
      EVC_Position.Take_Radio_Infill_Linking
        (EVC_Acceptance.Accepted (EVC_Acceptance.Linking,
                                  Acceptance_Context (Infill => True))
         and then not EVC_Acceptance.Stored
                        (EVC_Acceptance.Linking,
                         Acceptance_Context (Infill => True)));
      Put_Position_Events (P0);
   end Take_Radio_Linking;

   procedure Take_Radio_Geo is
      V : constant EVC_Acceptance.Radio_Verdict_T :=
        EVC_Acceptance.Radio_Geo_Verdict
          (Acceptance_Context,
           L2_Announced => EVC_Levels.Announced
                           and then EVC_Levels.Announced_Level = L2,
           --  4.8.5.4 c)
           Session_Up   => (for some S in EVC_Radio.Session_T =>
                              EVC_Radio.Established (S)));
   begin
      --  decision: a packet 79 stored for level 2 (4.8.3 [2]) is in the
      --  set of its general message in the transition buffer
      --  (EVC_Radio_Authority.Keep_Level_2_Part), taken from there at the
      --  release; Stored takes nothing here
      EVC_Position.Take_Radio_Geo
        (Accepted => EVC_Acceptance."=" (V, EVC_Acceptance.Radio_Accepted));
      --  3.4.2.3.3.6: message 45, judged by 4.8 at its reception
      EVC_Position.Take_Radio_Assignment;
   end Take_Radio_Geo;

   procedure Release_LS_Held is
   begin
      if not EVC_LS_Display.Order_Held then
         return;
      end if;
      if EVC_Levels.Switched_To (L2) then
         EVC_LS_Display.Release_Held
           (Take   => Current_Mode = M_LS
                      and then EVC_Radio_Authority.Emergency_Stops = 0,
            Now_Ms => Unsigned_64 (Clock_Ms));
      elsif not (EVC_Levels.Announced
                 and then EVC_Levels.Announced_Level = L2)
        or else not (for some S in EVC_Radio.Session_T =>
                       EVC_Radio.Established (S))
      then
         EVC_LS_Display.Release_Held (Take   => False,
                                      Now_Ms => Unsigned_64 (Clock_Ms));
      end if;
   end Release_LS_Held;

end EVC_Core.Stored;
