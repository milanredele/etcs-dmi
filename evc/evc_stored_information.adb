--  ETCS on-board (EVC)
--  The stored information of the on-board, implementation.

pragma Unevaluated_Use_Of_Old (Allow);

with ETCS_Packet_Index;
with ETCS_Track_Packets.P2;
with ETCS_Track_Packets.P6;
with ETCS_Track_Packets.P3;
with ETCS_Track_Packets.P12;
with ETCS_Track_Packets.P49;
with ETCS_Track_Packets.P15;
with ETCS_Track_Packets.P16;
with ETCS_Track_Packets.P41;
with ETCS_Track_Packets.P42;
with ETCS_Track_Packets.P133;
with ETCS_Track_Packets.P45;
with ETCS_Track_Packets.P180;
with ETCS_Track_Packets.P131;
with ETCS_Track_Packets.P136;
with EVC_Linking;
with ETCS_Track_Packets.P46;
with ETCS_Track_Packets.P21;
with ETCS_Track_Packets.P27;
with ETCS_Track_Packets.P39;
with ETCS_Track_Packets.P40;
with ETCS_Track_Packets.P51;
with ETCS_Track_Packets.P52;
with ETCS_Track_Packets.P65;
with ETCS_Track_Packets.P66;
with ETCS_Track_Packets.P67;
with ETCS_Track_Packets.P68;
with ETCS_Track_Packets.P69;
with ETCS_Track_Packets.P70;
with ETCS_Track_Packets.P71;
with ETCS_Track_Packets.P80;
with ETCS_Track_Packets.P88;
with ETCS_Track_Packets.P90;
with ETCS_Track_Packets.P13;
with ETCS_Track_Packets.P134;
with ETCS_Track_Packets.P141;
with ETCS_Variables;         use ETCS_Variables;
with EVC_Acceptance;
with EVC_Air_Gap;
with EVC_Radio_Acceptance;
with EVC_Location;           use EVC_Location;
with EVC_Stored_Information.Balise_Buffer;

package body EVC_Stored_Information
  with SPARK_Mode => On,
       Refined_State => (State => (Snap, Sources, Steps, Ceiling,
                                   Failures, Msg_Count, Last_Orient,
                                   Orient_Seen, Events, Event_N, Cut,
                                   Short_Refused,
                                   Indicated, Indicated_N, Sent, Sent_N,
                                   Cond_Due, Plan, Plan_Due,
                                   Driver_Slippery, PBD_Last, PBD_Known,
                                   MA_Board, Profile_Overlap,
                                   Covered_Flag, Slippery_Flag, Ext, Tun,
                                   Radio_MA, Radio_SH, Radio_SH_N,
                                   Radio_SH_Ids, Timer_Deletion,
                                   Contact_Braking, Linking_Braking,
                                   Consist_Braking, Consist_Was,
                                   Consist_Loss, Proposal,
                                   Proposal_Origin, Proposal_Cover, Stop_Q,
                                   MA_Q, Ignored, Refused_G, Refused_Id,
                                   Refused_Lk, Refused_M,

                                   Group_Country, TAF_L2_New, TAF_L2_Loc,
                                   EOLM_New, EOLM_Got, Former_Length,
                                   Former_Behind,
                                   Balise_Buffer.State))
is

   use type ETCS_Catalogue.Packet_Kind_T;
   use type ETCS_Catalogue.Layout_T;
   use type EVC_Radio_Info.Action_T;
   use type EVC_Position.Status_T;
   use type EVC_Ports.Movement_T;
   use type EVC_DMI_Port.Track_Cond_Entry_T;
   use type EVC_PBD.Inputs_T;

   type Event_Array is array (1 .. Max_Events) of Event_T;
   --  the element of a cleared list: (others => No_Event) is built in
   --  place, (others => (others => <>)) in a temporary on the stack
   No_Event : constant Event_T := (others => <>);

   Snap            : Snapshot_T;
   Sources         : Elements_T;
   Steps           : Steps_T :=
     (Count => 1, List => (others => (Start => Axis_Start, Value => 0)));
   Ceiling         : Value_T := 0;
   Failures        : Natural := 0;
   Msg_Count       : Natural := 0;
   Last_Orient     : Sense_T := Plus;
   Orient_Seen     : Boolean := False;
   Events          : Event_Array;
   --  the records the cycle made: the first Max_Events in Events
   Event_N         : Natural range 0 .. Max_Made := 0;
   --  A.3.4.1.3 [1], [10]: the last deletion beyond a location asked by
   --  Apply, not yet applied to the stores of the other units; RIU: not
   --  yet to the orders of packets 133 (Reach_RIU_Order); Message: the
   --  rank of the group's message or radio message of the cycle that
   --  asked it (Take_Group_Cut, Take_Radio_Cut), No_Rank for another
   --  source
   type Cut_T is record
      Due     : Boolean := False;
      X       : Dist_T := 0;
      RIU     : Boolean := False;
      Rank    : EVC_Position.Rank_T := EVC_Position.No_Rank;
   end record;
   Cut             : Cut_T;
   Indicated       : EVC_DMI_Port.Track_Cond_List_T;
   Indicated_N     : Natural range 0 .. EVC_DMI_Port.Max_Track_Cond := 0;
   Sent            : EVC_DMI_Port.Track_Cond_List_T;
   Sent_N          : Natural range 0 .. EVC_DMI_Port.Max_Track_Cond := 0;
   Cond_Due        : Boolean := False;
   Plan            : EVC_DMI_Port.Planning_T;
   Plan_Due        : Boolean := False;
   Driver_Slippery : Boolean := False;
   --  3.11.11.3: the inputs of the last computation of the speed
   --  restrictions to ensure a permitted braking distance
   PBD_Last        : EVC_PBD.Inputs_T;
   PBD_Known       : Boolean := False;
   --  the facts of 4.6.3 of the last Evaluate
   MA_Board        : Boolean := False;
   Profile_Overlap : Boolean := False;
   Covered_Flag    : Boolean := False;
   Slippery_Flag   : Boolean := False;
   --  an MA by radio was accepted in the last Evaluate
   Radio_MA        : Boolean := False;
   --  4.4.8.1.8: the list of balise groups for the SH area that came
   --  with it (packet 49)
   type Radio_SH_Ids_T is
     array (1 .. Max_Radio_SH) of EVC_Balise_Groups.Identity_T;
   Radio_SH        : Boolean := False;
   Radio_SH_N      : Natural range 0 .. Max_Radio_SH := 0;
   Radio_SH_Ids    : Radio_SH_Ids_T := (others => (others => <>));
   --  3.8.6.1 b): the shortened MA proposed in the cycle
   --  (message 9), as the supervision sees it, not stored; the origin of
   --  its message, kept while the RBC's request is answered
   Proposal        : Movement_Authority_T := (others => <>);
   Proposal_Origin : EVC_Origins.Count_T := 0;
   --  3.7.2.3: the profiles cover the proposal of
   --  the cycle (True when there is none)
   Proposal_Cover  : Boolean := True;
   --  3.10.2.2: the outcome of the conditional emergency stop
   --  of each radio message of the cycle (Q_EMERGENCYSTOP, 7.5.1.107: 0
   --  accepted with a new EOA, 1 accepted without, 3 rejected; 4 none)
   type Stop_Q_T is array (EVC_Radio_Info.Index_T) of Stop_Outcome_T;
   Stop_Q          : Stop_Q_T := (others => 4);
   --  4.6.3 [81]: the MA of each radio message of the cycle accepted
   type MA_Q_T is array (EVC_Radio_Info.Index_T) of Boolean;
   MA_Q            : MA_Q_T := (others => False);
   --  the radio message of the cycle not taken (Ignore_Radio_Message), 0
   --  none
   Ignored         : EVC_Radio_Info.Count_T := 0;
   --  the last group of the cycle whose message was refused as a whole
   --  (Group_Refused)
   Refused_G       : Boolean := False;
   Refused_Id      : EVC_Balise_Groups.Identity_T := (others => <>);
      Refused_Lk      : Boolean := False;
   --  the radio messages of the cycle refused as a whole, each by its
   --  place in EVC_Radio_Info (Radio_Refused): its RBC informed once
   --  per message, its own acknowledgement withdrawn
   type Refusal_T is record
      Refused, Accepting, RIU : Boolean := False;
      Stamp                   : ETCS_Variables.T_TRAIN_T := 0;
   end record;
   type Refusals_T is array (EVC_Radio_Info.Index_T) of Refusal_T;
   Refused_M       : Refusals_T := (others => (others => <>));
   --  a message of the step refused as a whole carried an MA that would
   --  shorten the stored one, or such an MA was left unstored by a limit
   --  of ours or after its deletion ran (Shortening_Refused)
   Short_Refused   : Boolean := False;

   --  the track description was deleted by a timer of the MA
   --  or by the contact supervision (A.3.4.1.2 i) in the last Evaluate
   --  (A.3.4.1.2 c, d, e, n; 3.8.2.5.1)
   Timer_Deletion  : Boolean := False;

   --  3.18.3.8: the train length of the last Evaluate with the length
   --  known (0: none yet)
   Former_Length : Length_T := 0;
   --  and the max safe consist length behind of the last Evaluate without
   --  valid Train Data with the safe consist length (0: none)
   Former_Behind : Length_T := 0;
   --  the service brake of T_NVCONTACT (EVC_Sessions.Service_Brake) seen
   --  commanded in an earlier Evaluate, the train not yet at standstill
   Contact_Braking : Boolean := False;
   --  the service brake of a linking reaction (EVC_Position, 3.16.2.6.2,
   --  3.16.2.7.1.1) commanded in an earlier Evaluate, the train not yet at
   --  standstill
   Linking_Braking : Boolean := False;
   --  4.4.21.1.12: the service brake of the safe consist length lost,
   --  until the shortening at standstill; its availability last cycle
   Consist_Braking : Boolean := False;
   Consist_Was     : Boolean := False;
   --  4.4.21.1.12: the safe consist length lost in this cycle's Evaluate
   Consist_Loss    : Boolean := False;
   --  3.8.2.4: the information "track ahead free up
   --  to the level 2 transition location" accepted in the last Evaluate
   --  and the group it names (3.8.2.4.2); the country of the group
   --  being taken (Q_NEWCOUNTRY 0)
   TAF_L2_New      : Boolean := False;
   TAF_L2_Loc      : EVC_Balise_Groups.Identity_T := (others => <>);
   Group_Country   : NID_C_T := 0;
   --  3.4.5.1: the EOLM of a group accepted in the last Evaluate, for
   --  EVC_Loop
   EOLM_New        : Boolean := False;
   EOLM_Got        : EVC_Loop.EOLM_T := (others => <>);
   --  5.20: the information for an external function of the last cycle
   Ext             : EVC_Track_Conditions.External_T;
   --  5.18.8: the tunnel stopping area reported
   Tun             : EVC_Track_Conditions.Tunnel_T;

   --  Queries

   function Cut_Due return Boolean is (Cut.Due)
     with Refined_Global => Cut;
   function Cut_X return Dist_T is (Cut.X)
     with Refined_Global => Cut;
   function Cut_Rank return EVC_Position.Rank_T is (Cut.Rank)
     with Refined_Global => Cut;

   procedure Cut_Taken
     with Refined_Global => (In_Out => Cut, Proof_In => Snap)
   is
   begin
      Cut.Due := False;
   end Cut_Taken;

   function Group_Refused return Boolean is (Refused_G);
   function Refused_Group return EVC_Balise_Groups.Identity_T is
     (Refused_Id);
   function Refused_Linked return Boolean is (Refused_Lk);
   function Shortening_Refused return Boolean is (Short_Refused);

   function Radio_Refused (I : EVC_Radio_Info.Index_T) return Boolean is
     (Refused_M (I).Refused);
   function Radio_Refused_Accepting (I : EVC_Radio_Info.Index_T)
                                     return Boolean is
     (Refused_M (I).Accepting);
   function Radio_Refused_RIU (I : EVC_Radio_Info.Index_T) return Boolean is
     (Refused_M (I).RIU);
   function Radio_Refused_Stamp (I : EVC_Radio_Info.Index_T)
                                 return ETCS_Variables.T_TRAIN_T is
     (Refused_M (I).Stamp);

   --  The group G of the cycle by Take_Group; a deletion it asks is the
   --  group's message's (3.8.5.1.5, its rank), else the one asked before
   --  is asked again
   procedure Take_Group_Message (G      : Positive;
                                 T      : in out Origin_Table_T;
                                 Train  : Train_Frame_T;
                                 Ctx    : Mode_Context_T;
                                 Now_Ms : Unsigned_64)
     with Pre => G <= EVC_Position.Taken_Count;

   --  After the radio message I was taken with the deletion Was asked
   --  before it set aside: a deletion asked by I is I's (3.8.5.1.5, the
   --  linking of an earlier message deleted with the stored one), else
   --  Was is asked again
   procedure Take_Radio_Cut (I : EVC_Radio_Info.Index_T; Was : Cut_T)
     with Global => (Input => EVC_Position.State, In_Out => Cut)
   is
   begin
      if Cut.Due then
         Cut.Rank := EVC_Position.Radio_Rank (I);
      else
         Cut := Was;
      end if;
   end Take_Radio_Cut;

   function Event_Count return Natural is
     (Natural'Min (Event_N, Max_Events))
     with Refined_Global => Event_N;
   function Records_Made return Natural is (Event_N)
     with Refined_Global => Event_N;
   function Event (I : Positive) return Event_T is (Events (I))
     with Refined_Global => (Input => Events, Proof_In => Event_N);
   function Current return Snapshot_T is (Snap)
     with Refined_Global => Snap;

   procedure Get_Current (S : out Snapshot_T)
     with Refined_Global => Snap
   is
   begin
      S := Snap;
   end Get_Current;

   function Built_For (M : EVC_Modes.Mode_T; V : Speed_Cms_T) return Boolean
   is
   begin
      return Supervise_Of (M) and then Current.Mode_Speed = V;
   end Built_For;

   function Built_With_Steps (M : EVC_Modes.Mode_T;
                              V : Speed_Cms_T) return Boolean
   is
   begin
      return Current.MRSP.Count = MRSP_Steps.Count and then Built_For (M, V);
   end Built_With_Steps;

   function MRSP_Sources return Elements_T is (Sources)
     with Refined_Global => Sources;
   function MRSP_Steps return Steps_T is (Steps)
     with Refined_Global => Steps;
   function MRSP_Ceiling return Value_T is (Ceiling)
     with Refined_Global => Ceiling;
   function Envelope_Failures return Natural is (Failures)
     with Refined_Global => Failures;
   function Messages return Natural is (Msg_Count)
     with Refined_Global => Msg_Count;
   function Track_Cond_Due return Boolean is (Cond_Due)
     with Refined_Global => Cond_Due;
   function Track_Cond_Count return Natural is (Indicated_N)
     with Refined_Global => Indicated_N;
   function Track_Cond_List return EVC_DMI_Port.Track_Cond_List_T is
     (Indicated)
     with Refined_Global => Indicated;
   function Planning_Due return Boolean is (Plan_Due)
     with Refined_Global => Plan_Due;
   function Planning return EVC_DMI_Port.Planning_T is (Plan)
     with Refined_Global => Plan;
   function PBD_Inputs return EVC_PBD.Inputs_T is (PBD_Last)
     with Refined_Global => PBD_Last;
   function Consist_Brake return Boolean is (Consist_Braking)
     with Refined_Global => Consist_Braking;

   function Consist_Lost return Boolean is (Consist_Loss)
     with Refined_Global => Consist_Loss;
   function MA_On_Board return Boolean is (MA_Board)
     with Refined_Global => MA_Board;
   function Mode_Profile_Overlap return Boolean is (Profile_Overlap)
     with Refined_Global => Profile_Overlap;
   function Radio_MA_Accepted return Boolean is (Radio_MA);
   function Radio_SH_Given return Boolean is (Radio_SH);
   function Radio_SH_Count return Natural is (Radio_SH_N);
   function Radio_SH_Item (I : Positive) return EVC_Balise_Groups.Identity_T
   is (Radio_SH_Ids (I));
   function Proposal_Covered return Boolean is (Proposal_Cover)
     with Refined_Global => Proposal_Cover;
   function Stop_Outcome (I : EVC_Radio_Info.Index_T) return Stop_Outcome_T
   is (Stop_Q (I));
   function MA_Of (I : EVC_Radio_Info.Index_T) return Boolean is (MA_Q (I));
   function MA_Timer_Deletion return Boolean is (Timer_Deletion);
   function TAF_L2_Received return Boolean is (TAF_L2_New);
   function TAF_L2_Location return EVC_Balise_Groups.Identity_T is
     (TAF_L2_Loc);
   function EOLM_Received return Boolean is (EOLM_New);
   function Received_EOLM return EVC_Loop.EOLM_T is (EOLM_Got);
   function Train_Covered return Boolean is (Covered_Flag)
     with Refined_Global => Covered_Flag;

   function Slippery_Rail return Boolean is
     (Driver_Slippery or else Slippery_Flag)
     with Refined_Global => (Driver_Slippery, Slippery_Flag);

   procedure Record_Event (Info, Change, Detail : Natural)
     with Global => (In_Out => (Events, Event_N))
   is
   begin
      if Event_N < Max_Events then
         Event_N := Event_N + 1;
         Events (Event_N) := (Info   => Unsigned_8 (Info mod 256),
                              Change => Unsigned_8 (Change mod 256),
                              Detail => Unsigned_8 (Detail mod 256));
      elsif Event_N < Max_Made then
         --  dropped, counted
         Event_N := Event_N + 1;
      end if;
   end Record_Event;

   --  The message of number Msg refused as a whole with a shortened MA,
   --  or its shortened MA left unstored by a limit of ours or after its
   --  deletion ran: recorded, for the reaction (Shortening_Refused)
   procedure Note_Shortening (Msg : Natural)
     with Global => (Output => Short_Refused,
                     In_Out => (Events, Event_N))
   is
   begin
      Short_Refused := True;
      Record_Event (Info_MA, Change_Short_Refused, Msg);
   end Note_Shortening;

   procedure Clear is
   begin
      EVC_Origins.Clear;
      EVC_Track_Description.Clear;
      EVC_Movement_Authority.Clear;
      EVC_Track_Conditions.Clear;
      EVC_National_Values.Clear;
      EVC_Train_Data.Clear;
      Snap := (others => <>);
      Sources := (Count => 0, List => (others => (others => <>)),
                  Lost => 0);
      Steps := (Count => 1,
                List => (others => (Start => Axis_Start, Value => 0)));
      Ceiling := 0;
      Failures := 0;
      Msg_Count := 0;
      Last_Orient := Plus;
      Orient_Seen := False;
      Events := (others => No_Event);
      Event_N := 0;
      Cut := (others => <>);
      Indicated := (others => EVC_DMI_Port.No_Track_Cond);
      Indicated_N := 0;
      Sent := (others => EVC_DMI_Port.No_Track_Cond);
      Sent_N := 0;
      Cond_Due := False;
      Plan := (others => <>);
      Plan_Due := False;
      Driver_Slippery := False;
      PBD_Last := (others => <>);
      PBD_Known := False;
      MA_Board := False;
      Profile_Overlap := False;
      Covered_Flag := False;
      Slippery_Flag := False;
      Radio_MA := False;
      Radio_SH := False;
      Radio_SH_N := 0;
      Radio_SH_Ids := (others => (others => <>));
      Timer_Deletion := False;
      Former_Length := 0;
      Former_Behind := 0;
      Contact_Braking := False;
      Linking_Braking := False;
      Consist_Braking := False;
      Consist_Was := False;
      Consist_Loss := False;
      TAF_L2_New := False;
      TAF_L2_Loc := (others => <>);
      Group_Country := 0;
      EOLM_New := False;
      EOLM_Got := (others => <>);
      Proposal := (others => <>);
      Proposal_Origin := 0;
      Proposal_Cover := True;
      Stop_Q := (others => 4);
      MA_Q := (others => False);
      Ignored := 0;
      Refused_G := False;
      Refused_Id := (others => <>);
            Refused_Lk := False;
      Refused_M := (others => (others => <>));
      Short_Refused := False;
      Ext := (Count => 0, List => (others => (others => <>)));
      Tun := (others => <>);
      Balise_Buffer.Clear;
   end Clear;

   function External_Info return EVC_Track_Conditions.External_T is (Ext)
     with Refined_Global => Ext;
   function Tunnel return EVC_Track_Conditions.Tunnel_T is (Tun)
     with Refined_Global => Tun;

   procedure Set_Driver_Slippery (Slippery : Boolean) is
   begin
      Driver_Slippery := Slippery;
   end Set_Driver_Slippery;

   procedure Take_Driver_Adhesion
     with Refined_Global => (In_Out => Driver_Slippery,
                             Input  => (EVC_Driver_Requests.State,
                                        EVC_National_Values.State))
   is
   begin
      if not EVC_National_Values.Q_NVDRIVER_ADHES then
         Driver_Slippery := False;
      elsif EVC_Driver_Requests.Selected (EVC_Driver_Requests.Adhesion)
      then
         Driver_Slippery :=
           EVC_Driver_Requests.Argument (EVC_Driver_Requests.Adhesion) = 1;
      end if;
   end Take_Driver_Adhesion;

   function Driver_Slippery_Rail return Boolean is (Driver_Slippery)
     with Refined_Global => Driver_Slippery;

   --  The train in the frame

   function Train_Frame return Train_Frame_T
     with Global => (EVC_Position.State, EVC_Odometry.State,
                     EVC_Train_Data.State)
   is
      Solr   : constant EVC_Location.Anchor_T := EVC_Position.SOLR;
      S      : constant Sense_T := EVC_Position.Orientation;
      Front  : constant Dist_T := EVC_Position.Front_X;
      Length : constant Length_T := EVC_Train_Data.Data.Length;
      --  the train orientation is the active cab's (3.6.1.7)
      Same   : constant Boolean :=
        (case EVC_Position.Active_Cab is
            when EVC_Position.Cab_A  => S = Plus,
            when EVC_Position.Cab_B  => S = Minus,
            when EVC_Position.No_Cab => True);
      R      : Train_Frame_T;
   begin
      R.Valid := EVC_Position.Status = EVC_Position.Valid and then Solr.Valid;
      R.Sense := S;
      R.Est_Front := Front;
      if R.Valid then
         R.Min_Front :=
           Advance (Solr.X, S, EVC_Position.SOLR_Min_Safe_Front);
         R.Max_Front :=
           Advance (Solr.X, S, EVC_Position.SOLR_Max_Safe_Front);
      else
         R.Min_Front := Front;
         R.Max_Front := Front;
      end if;
      R.Length := Length;
      R.Min_Rear := Advance (R.Min_Front, Opposite (S), Length);
      R.Speed := Natural (EVC_Odometry.Speed);
      R.Standstill := EVC_Odometry.Standstill;
      if R.Valid then
         R.Ref_X := Solr.X;
         R.Ref_Locacc := Solr.Locacc;
      end if;
      R.Consist_Rear := R.Min_Rear;
      --  3.18.3.8: no valid Train Data (nor the default ones of Supervised
      --  Manoeuvre, whose length is the safe consist's) but the safe
      --  consist length
      if not EVC_Train_Data.Valid and then not EVC_Train_Data.Manoeuvre_Set
        and then EVC_Train_Data.Consist_Available
      then
         R.Behind := EVC_Train_Data.Consist_Behind (Same);
         R.Consist_Rear :=
           Advance (R.Min_Front, Opposite (S),
                    EVC_Train_Data.Consist_Train_Length (Same));
      end if;
      return R;
   end Train_Frame;

   --  A.3.4.1.3, the row "Radio Infill Area information", [1], [10]: the
   --  orders of packets 133 not executed whose location is at or beyond
   --  the location X of the deletion
   procedure Delete_RIU_Orders (T : Origin_Table_T; X : Dist_T)
     with Global => (In_Out => EVC_Sessions.State)
   is
   begin
      for I in EVC_Sessions.RIU_Order_Index_T loop
         pragma Loop_Invariant (True);
         if EVC_Sessions.RIU_Order_Placed (I) then
            declare
               S : constant Sense_T := EVC_Sessions.RIU_Order_Sense (I);
            begin
               if A (S, Frame (T, EVC_Sessions.RIU_Order_At (I),
                               Estimated_Item)) >= A (S, X)
               then
                  EVC_Sessions.Delete_RIU_Order (I);
               end if;
            end;
         end if;
      end loop;
   end Delete_RIU_Orders;

   --  The deletions an MA operation asks for

   --  A.3.4.1.3: of the messages before Before, from the frame position
   --  X (the location To) on, the gradients, SSP, ASP, route
   --  suitability, mode profile and signalling related speed restriction
   --  deleted, the track conditions reset; TSRs, level crossings,
   --  adhesion and national values in use unchanged
   procedure Delete_Stored (T      : Origin_Table_T;
                            X      : Dist_T;
                            To     : Location_T;
                            Before : Natural)
     with Global => (In_Out => (EVC_Track_Description.State,
                                EVC_Movement_Authority.State,
                                EVC_Track_Conditions.State,
                                EVC_Text_Messages.State,
                                EVC_National_Values.State),
                     Output => Cut)
   is
   begin
      EVC_Track_Description.Delete_Beyond (T, X, To, Before);
      EVC_Movement_Authority.Delete_Beyond (T, X, To, Before);
      EVC_Track_Conditions.Delete_Beyond (T, X, To, Before);
      --  [8], [13]: the location based texts beyond the same location
      EVC_Text_Messages.Delete_Beyond (X);
      --  the linking, the SH list, the reversing area and the RBC
      --  transition order are the other units' (Cut_X)
      Cut := (Due => True, X => X, RIU => True,
              Rank => EVC_Position.No_Rank);
      --  [1], [10]: the national values not yet applicable, due at a
      --  location beyond the same location, of a message before Before
      --  (3.8.5.1.5: a set of the shortened MA's own message is not
      --  stored before it; Apply runs after its packet 3 is taken)
      if EVC_National_Values.Pending
        and then EVC_National_Values.Pending_Msg < Before
      then
         declare
            L : constant Location_T := EVC_National_Values.Pending_At;
            S : constant Sense_T :=
              (if L.Origin /= 0 and then T (L.Origin).Used
               then T (L.Origin).Sense else Plus);
         begin
            if A (S, Frame (T, L, Estimated_Item)) >= A (S, X) then
               EVC_National_Values.Delete_Pending;
            end if;
         end;
      end if;
   end Delete_Stored;

   --  @req 3.7.3.3, 3.10.2.2 b) last sentence, A.3.4.1.3 Table-footnote [1]
   --  @req A.3.4.1.3 Table-footnote [7], A.3.4.1.3 Table-footnote [8]
   --  @req A.3.4.1.3 Table-footnote [9], A.3.4.1.3 Table-footnote [10]
   --  @req A.3.4.1.3 Table-footnote [11], A.3.4.1.3 Table-footnote [12]
   --  @req A.3.4.1.3 Table-footnote [13]
   procedure Apply (T : Origin_Table_T;
                    O : EVC_Movement_Authority.Outcome_T)
     with Global => (In_Out => (EVC_Track_Description.State,
                                EVC_Movement_Authority.State,
                                EVC_Track_Conditions.State,
                                EVC_Text_Messages.State,
                                EVC_National_Values.State,
                                Events, Event_N, Cut))
   is
   begin
      if O.Shortened then
         Record_Event (Info_MA, Change_Shortened, 0);
      end if;
      if O.Section_Expired /= 0 then
         Record_Event (Info_MA, Change_Section, O.Section_Expired);
      end if;
      if O.End_Expired then
         Record_Event (Info_MA, Change_End, 0);
      end if;
      if O.Overlap_Expired then
         Record_Event (Info_MA, Change_Overlap, 0);
      end if;
      if O.LOA_Expired then
         Record_Event (Info_MA, Change_LOA, 0);
      end if;
      if O.Delete then
         Delete_Stored (T, O.Delete_X, O.Delete_To, O.Delete_Before);
      end if;
   end Apply;

   --  The packets of a group message

   subtype Reader_T is ETCS_Bits.Reader (ETCS_Bits.Max_Bytes);

   --  The order in which the packets of a message are evaluated: the
   --  level transition orders first (4.8.1.3)
   type Order_Kind_T is
     (K41, K46, K3, K27, K21, K51, K52, K65, K66, K141, K68, K39, K67, K70,
      K71, K88, K12,
      --  the level 2 MA of a radio message (messages 3, 33)
      K15,
      K80,
      --  the repositioning information (3.8.5.2.2), after
      --  the MA it updates
      K16,
      --  the station platforms, the allowed current
      --  consumption (track conditions, 5.18, 5.20)
      K69, K40,
      --  the session management order (3.5.2.6.1); the order of the
      --  radio infill area information after the network order of its
      --  message (4.8.3 [15])
      K42, K45, K133,
      --  the RBC transition order (3.15.1.3)
      K131,
      --  the LSSMA display toggle order and the generic LS
      --  function marker (4.4.19.1.4), after the mode profile
      K180, K181,
      --  track ahead free up to the level 2 transition
      --  location (3.8.2.4), after the level transition order (4.8.3 [9])
      K90,
      --  the End Of Loop Marker (3.4.5.1)
      K134);

   function Kind_Of (K : Order_Kind_T) return ETCS_Catalogue.Packet_Kind_T is
     (case K is
         when K41  => ETCS_Catalogue.Track_P41,
         when K46  => ETCS_Catalogue.Track_P46,
         when K3   => ETCS_Catalogue.Track_P3,
         when K27  => ETCS_Catalogue.Track_P27,
         when K21  => ETCS_Catalogue.Track_P21,
         when K51  => ETCS_Catalogue.Track_P51,
         when K52  => ETCS_Catalogue.Track_P52,
         when K65  => ETCS_Catalogue.Track_P65,
         when K66  => ETCS_Catalogue.Track_P66,
         when K141 => ETCS_Catalogue.Track_P141,
         when K68  => ETCS_Catalogue.Track_P68,
         when K39  => ETCS_Catalogue.Track_P39,
         when K67  => ETCS_Catalogue.Track_P67,
         when K70  => ETCS_Catalogue.Track_P70,
         when K71  => ETCS_Catalogue.Track_P71,
         when K88  => ETCS_Catalogue.Track_P88,
         when K16  => ETCS_Catalogue.Track_P16,
         when K12  => ETCS_Catalogue.Track_P12,
         when K15  => ETCS_Catalogue.Track_P15,
         when K80  => ETCS_Catalogue.Track_P80,
         when K69  => ETCS_Catalogue.Track_P69,
         when K40  => ETCS_Catalogue.Track_P40,
         when K42  => ETCS_Catalogue.Track_P42,
         when K45  => ETCS_Catalogue.Track_P45,
         when K133 => ETCS_Catalogue.Track_P133,
         when K131 => ETCS_Catalogue.Track_P131,
         when K180 => ETCS_Catalogue.Track_P180,
         when K181 => ETCS_Catalogue.Track_P181,
         when K90  => ETCS_Catalogue.Track_P90,
         when K134 => ETCS_Catalogue.Track_P134);

   --  4.8: the kind of information of a packet (K12: the MA; its
   --  V_MAIN is the signalling related speed restriction)
   function Info_Of (K : Order_Kind_T) return EVC_Acceptance.Info_T is
     (case K is
         when K41  => EVC_Acceptance.Level_Order,
         when K46  => EVC_Acceptance.Conditional_Order,
         when K3   => EVC_Acceptance.National_Values,
         when K27  => EVC_Acceptance.International_SSP,
         when K21  => EVC_Acceptance.Gradient_Profile,
         when K51  => EVC_Acceptance.Axle_Load_Profile,
         when K52  => EVC_Acceptance.Braking_Distance,
         when K65  => EVC_Acceptance.TSR,
         when K66  => EVC_Acceptance.TSR_Revocation,
         when K141 => EVC_Acceptance.Default_Gradient,
         when K68 | K39 | K69 | K40 => EVC_Acceptance.Track_Conditions,
         when K67  => EVC_Acceptance.Big_Metal_Masses,
         when K70  => EVC_Acceptance.Route_Suitability,
         when K71  => EVC_Acceptance.Adhesion,
         when K88  => EVC_Acceptance.Level_Crossing,
         when K12 | K15 | K80 => EVC_Acceptance.Movement_Authority,
         when K16 => EVC_Acceptance.Repositioning,
         --  the Radio Network transition order is
         --  filtered as the session management (4.8.3, 4.8.4: its
         --  own rows are left to EVC_Acceptance)
         when K42 => EVC_Acceptance.Session_Management,
         --  4.8.3 / 4.8.4: its own rows
         when K45 => EVC_Acceptance.Network_Order,
         when K133 => EVC_Acceptance.Radio_Infill_Area,
         when K131 => EVC_Acceptance.RBC_Transition_Order,
         when K180 => EVC_Acceptance.LSSMA_Toggle,
         when K181 => EVC_Acceptance.Generic_LS_Marker,
         when K90  => EVC_Acceptance.Track_Ahead_Free_L2,
         when K134 => EVC_Acceptance.EOLM);

   --  The NID_PACKET of a kind (the record of a rejection)
   function NID_Of (K : Order_Kind_T) return Natural is
     (case K is
         when K41 => 41, when K46 => 46, when K3 => 3, when K27 => 27,
         when K21 => 21, when K51 => 51, when K52 => 52, when K65 => 65,
         when K66 => 66, when K141 => 141, when K68 => 68, when K39 => 39,
         when K67 => 67, when K70 => 70, when K71 => 71, when K88 => 88,
         when K12 => 12, when K15 => 15, when K80 => 80, when K16 => 16,
         when K69 => 69,
         when K40 => 40, when K42 => 42, when K45 => 45, when K133 => 133,
         when K131 => 131, when K180 => 180, when K181 => 181,
         when K90 => 90, when K134 => 134);

   --  The context of 4.8 of a packet of a group: the mode and the inputs
   --  of the cycle, the level as it is now (an immediate order of the
   --  message may have changed it)
   function Acceptance (Ctx              : Mode_Context_T;
                        Linked           : Boolean;
                        Order_In_Message : Boolean;
                        Infill           : Boolean := False)
     return EVC_Acceptance.Context_T
   is (EVC_Acceptance.Context_T'
         (Mode             => Ctx.Mode,
          Level_Valid      => EVC_Levels.Valid,
          Level            => EVC_Levels.Level,
          Cab_Active       => Ctx.Cab_Active,
          Train_Data_Valid => EVC_Train_Data.Valid,
          TRN_Valid        => Ctx.TRN_Valid,
          L1_Announced     => EVC_Levels.L1_Announced,
          L2_Announced     => EVC_Levels.Announced
                              and then EVC_Modes."="
                                         (EVC_Levels.Announced_Level,
                                          EVC_Modes.L2),
          Order_In_Message => Order_In_Message,
          Order_Pending    => EVC_Levels.Order_Pending,
          Unlinked_Group   => not Linked,
          Infill           => Infill))
     with Global => (EVC_Levels.State, EVC_Train_Data.State);

   --  4.8.1.3.1: the level before the level transition orders of the
   --  message were taken (Take_Group)
   type Prior_T is record
      Valid : Boolean := False;
      Level : EVC_Modes.Level_T := EVC_Modes.L0;
   end record;

   --  4.8.1.3.1: the context of information I of a message whose
   --  immediate or conditional order changed the level from Prior. Step
   --  1: it is judged in the level before the order, as if the order
   --  were for a further location (the new level announced); what that
   --  accepts is accepted and not judged again. Step 2: the rest is
   --  judged in the new level, as the transition buffer released at once
   --  would judge it. Decision: what step 1 rejects without a [1] or [2]
   --  exception is judged in the new level too (on the side of the
   --  information the trackside meant for the new level).
   --  @req 4.8.1.3.1, 4.8.1.3.1 1), 4.8.1.3.1 2)
   function Message_Acceptance (I                : EVC_Acceptance.Info_T;
                                Ctx              : Mode_Context_T;
                                Linked           : Boolean;
                                Order_In_Message : Boolean;
                                Prior            : Prior_T;
                                Infill           : Boolean)
     return EVC_Acceptance.Context_T
     with Global => (EVC_Levels.State, EVC_Train_Data.State)
   is
      Now : constant EVC_Acceptance.Context_T :=
        Acceptance (Ctx, Linked, Order_In_Message, Infill);
      Before : EVC_Acceptance.Context_T := Now;
   begin
      if Prior.Valid = Now.Level_Valid
        and then EVC_Modes."=" (Prior.Level, Now.Level)
      then
         return Now;
      end if;
      Before.Level_Valid := Prior.Valid;
      Before.Level := Prior.Level;
      Before.L1_Announced :=
        Now.Level_Valid and then EVC_Modes."=" (Now.Level, EVC_Modes.L1);
      Before.L2_Announced :=
        Now.Level_Valid and then EVC_Modes."=" (Now.Level, EVC_Modes.L2);
      if EVC_Acceptance.Accepted (I, Before)
        and then not EVC_Acceptance.Stored (I, Before)
      then
         return Before;
      end if;
      return Now;
   end Message_Acceptance;

   --  The context of the levels of a packet 41 or 46
   function Levels_Context (Ctx    : Mode_Context_T;
                            Train  : Train_Frame_T;
                            Now_Ms : Unsigned_64)
     return EVC_Levels.Context_T
   is ((Mode           => Ctx.Mode,
        Standstill     => Train.Standstill,
        Position_Valid => Train.Valid,
        Est_Front      => Train.Est_Front,
        Max_Front      => Train.Max_Front,
        Now_Ms         => Now_Ms));

   --  The kinds of the packets of one store (Take_Packet)
   subtype Level_Kind_T is Order_Kind_T
     with Static_Predicate => Level_Kind_T in K41 | K46;
   subtype Speed_Kind_T is Order_Kind_T
     with Static_Predicate => Speed_Kind_T in K27 | K51 | K52 | K65 | K66
                                            | K88;
   subtype Description_Kind_T is Order_Kind_T
     with Static_Predicate => Description_Kind_T in K21 | K141 | K70 | K71;
   subtype Condition_Kind_T is Order_Kind_T
     with Static_Predicate => Condition_Kind_T in K68 | K39 | K67 | K69
                                                | K40;
   subtype MA_Kind_T is Order_Kind_T
     with Static_Predicate => MA_Kind_T in K12 | K15 | K80 | K16;

   --  5.10: the level transition order (41) and the conditional level
   --  transition order (46), to EVC_Levels
   procedure Take_Level_Packet (K      : Level_Kind_T;
                                R      : in out Reader_T;
                                M      : Message_T;
                                Ctx    : Mode_Context_T;
                                Train  : Train_Frame_T;
                                Now_Ms : Unsigned_64)
     with Global => (In_Out => EVC_Levels.State)
   is
      OK : Boolean;
   begin
      case K is
         when K41 =>
            declare
               X       : ETCS_Track_Packets.P41.Packet_T;
               Above_3 : Boolean;
            begin
               EVC_Air_Gap.Decode_41 (R, X, Above_3, OK);
               if OK then
                  EVC_Levels.Take_Order
                    (X, M, Levels_Context (Ctx, Train, Now_Ms), Above_3);
               end if;
            end;
         when K46 =>
            declare
               X       : ETCS_Track_Packets.P46.Packet_T;
               Above_3 : Boolean;
            begin
               EVC_Air_Gap.Decode_46 (R, X, Above_3, OK);
               if OK then
                  EVC_Levels.Take_Conditional
                    (X, Levels_Context (Ctx, Train, Now_Ms), Above_3);
               end if;
            end;
      end case;
   end Take_Level_Packet;

   --  3.18.2: the national values (3), to EVC_National_Values
   --  (No_Inline, as Take_Speed_Packet and Take_MA_Packet: the packet
   --  decoded, up to 6 KB, is on the stack only while it is taken, not in
   --  the frame of Take_Group with the packets of the other kinds); in
   --  the layout L of its sender's version (EVC_Air_Gap.Decode_3, a set
   --  of X = 1 without a country taken for that of the group read last,
   --  the values it does not have kept as EVC_Air_Gap.Kept_Of says)
   procedure Take_National_Packet (R           : in out Reader_T;
                                   M           : Message_T;
                                   L           : ETCS_Catalogue.Layout_T;
                                   X1_Operated : Boolean)
     with No_Inline,
          Global => (In_Out => (EVC_National_Values.State, Events,
                                Event_N),
                     Input  => Group_Country)
   is
      OK : Boolean;
      X  : ETCS_Track_Packets.P3.Packet_T;
   begin
      if L = ETCS_Catalogue.Track_P203_V1_0 then
         --  6.6.3.2.3 [16]: to the set of the packet 3 of its message
         EVC_Air_Gap.Decode_203 (R, X, OK);
         if OK and then M.Msg > 0 then
            EVC_National_Values.Append_Braking (X, M.Msg);
         end if;
         return;
      end if;
      EVC_Air_Gap.Decode_3 (R, L, Group_Country, X, OK);
      --  3.18.2.3: now, or at D_VALIDNV ("estimated" item),
      --  which needs the origin of the message
      if OK and then X.Q_SCALE <= 2
        and then (X.D_VALIDNV = 32_767 or else M.Origin /= 0)
      then
         EVC_National_Values.Receive
           (X,
            Immediate   => X.D_VALIDNV = 32_767,
            At_Location =>
              At_Offset (M, Scaled (Natural (X.D_VALIDNV),
                                    Natural (X.Q_SCALE))),
            Kept        => EVC_Air_Gap.Kept_Of (L, X1_Operated),
            Msg         => M.Msg);
         Record_Event (Info_National_Values, Change_Stored, M.Msg);
      end if;
   end Take_National_Packet;

   --  The speed restrictions of the track description: the SSP (27,
   --  3.11.3), the ASP (51, 3.11.4), the speed restrictions to ensure a
   --  permitted braking distance (52, 3.11.11), the TSRs and their
   --  revocation (65, 66, 3.11.5), the level crossings (88, 3.11.9,
   --  3.12.5), to EVC_Track_Description
   --  A, Inhibited: the context of a balise group's packet and the
   --  inhibition of its revocable TSRs (4.8.3 [8]); False by radio;
   --  L the layout of the packet (a packet 27 of X = 1 translated for
   --  the train's "Cant Deficiency" category, EVC_Air_Gap.Decode_27)
   procedure Take_Speed_Packet (K         : Speed_Kind_T;
                                R         : in out Reader_T;
                                M         : Message_T;
                                T         : Origin_Table_T;
                                A         : EVC_Acceptance.Context_T;
                                Inhibited : Boolean;
                                Lower     : Boolean;
                                L         : ETCS_Catalogue.Layout_T)
     with No_Inline,
          Global => (In_Out => (EVC_Track_Description.State,
                                Events, Event_N),
                     Input  => EVC_Train_Data.State)
   is
      OK : Boolean;
   begin
      case K is
         when K27 =>
            declare
               X : ETCS_Track_Packets.P27.Packet_T;
            begin
               EVC_Air_Gap.Decode_27
                 (R, L, EVC_Train_Data.Categories.Cant_Deficiency, X, OK);
               if OK then
                  EVC_Track_Description.Take_SSP
                    (X, M, T, EVC_Train_Data.Categories);
                  Record_Event (Info_SSP, Change_Stored, M.Msg);
               end if;
            end;
         when K51 =>
            declare
               X : ETCS_Track_Packets.P51.Packet_T;
            begin
               EVC_Air_Gap.Decode_51 (R, L, X, OK);
               if OK then
                  EVC_Track_Description.Take_ASP
                    (X, M, T, EVC_Train_Data.Categories.Axle_Load, Lower);
                  Record_Event (Info_ASP, Change_Stored, M.Msg);
               end if;
            end;
         when K52 =>
            declare
               X : ETCS_Track_Packets.P52.Packet_T;
            begin
               ETCS_Track_Packets.P52.Decode (R, X, OK);
               if OK then
                  --  3.11.11.3: computed in this cycle (Build)
                  EVC_Track_Description.Take_PBD (X, M, T);
                  Record_Event (Info_PBD, Change_Stored, M.Msg);
               end if;
            end;
         when K65 =>
            declare
               X : ETCS_Track_Packets.P65.Packet_T;
            begin
               ETCS_Track_Packets.P65.Decode (R, X, OK);
               if OK
                 and then EVC_Acceptance.Revocable_TSR_Rejected
                            (A, Inhibited, Natural (X.NID_TSR))
               then
                  Record_Event (Info_TSR, Change_Rejected,
                                Natural (X.NID_TSR));
               elsif OK then
                  EVC_Track_Description.Take_TSR (X, M, T);
                  Record_Event (Info_TSR, Change_Stored,
                                Natural (X.NID_TSR));
               end if;
            end;
         when K66 =>
            declare
               X : ETCS_Track_Packets.P66.Packet_T;
               N : Natural;
            begin
               ETCS_Track_Packets.P66.Decode (R, X, OK);
               if OK then
                  EVC_Track_Description.Revoke_TSR (X, N);
                  if N > 0 then
                     Record_Event (Info_TSR, Change_Deleted,
                                   Natural (X.NID_TSR));
                  end if;
               end if;
            end;
         when K88 =>
            declare
               X : ETCS_Track_Packets.P88.Packet_T;
            begin
               ETCS_Track_Packets.P88.Decode (R, X, OK);
               if OK then
                  EVC_Track_Description.Take_LX (X, M, T);
                  Record_Event (Info_Level_Crossing, Change_Stored,
                                Natural (X.NID_LX));
               end if;
            end;
      end case;
   end Take_Speed_Packet;

   --  The rest of the track description: the gradients (21, 3.11.12),
   --  the default gradient for TSR (141, 3.11.12.5), the route
   --  suitability (70, 3.12.2; of X = 2 and X = 1 by EVC_Air_Gap,
   --  With_207 a packet 207 of X = 1 in its message), the adhesion (71,
   --  3.18.4.6), to EVC_Track_Description; L the layout of the packet
   procedure Take_Description_Packet (K        : Description_Kind_T;
                                      R        : in out Reader_T;
                                      M        : Message_T;
                                      T        : Origin_Table_T;
                                      L        : ETCS_Catalogue.Layout_T;
                                      With_207 : Boolean)
     with Global => (In_Out => (EVC_Track_Description.State,
                                Events, Event_N))
   is
      OK : Boolean;
   begin
      case K is
         when K21 =>
            declare
               X : ETCS_Track_Packets.P21.Packet_T;
            begin
               ETCS_Track_Packets.P21.Decode (R, X, OK);
               if OK then
                  EVC_Track_Description.Take_Gradients (X, M, T);
                  Record_Event (Info_Gradients, Change_Stored, M.Msg);
               end if;
            end;
         when K141 =>
            declare
               X : ETCS_Track_Packets.P141.Packet_T;
            begin
               ETCS_Track_Packets.P141.Decode (R, X, OK);
               if OK then
                  EVC_Track_Description.Take_Default_Gradient (X);
                  Record_Event (Info_Default_Gradient, Change_Stored, M.Msg);
               end if;
            end;
         when K70 =>
            declare
               X : ETCS_Track_Packets.P70.Packet_T;
            begin
               if EVC_Air_Gap.Suitability_X1 (L) then
                  EVC_Air_Gap.Decode_70_X1 (R, L, With_207, X, OK);
               else
                  EVC_Air_Gap.Decode_70 (R, L, X, OK);
               end if;
               if OK then
                  EVC_Track_Description.Take_Suitability (X, M, T);
                  Record_Event (Info_Route_Suitability, Change_Stored,
                                M.Msg);
               end if;
            end;
         when K71 =>
            declare
               X : ETCS_Track_Packets.P71.Packet_T;
            begin
               ETCS_Track_Packets.P71.Decode (R, X, OK);
               if OK then
                  EVC_Track_Description.Take_Adhesion (X, M, T);
                  Record_Event (Info_Adhesion, Change_Stored, M.Msg);
               end if;
            end;
      end case;
   end Take_Description_Packet;

   --  3.12.1, 5.18, 5.20: the track conditions (68), the change of
   --  traction system (39), the big metal masses (67), the station
   --  platforms (69), the allowed current consumption (40), to
   --  EVC_Track_Conditions; the packets 39 and 68 in the layout L of their
   --  sender's version (EVC_Air_Gap.Decode_39, With_239 a packet 239 of
   --  X = 1 in its message; EVC_Air_Gap.Decode_68, X1 a sender of X = 1,
   --  With_206 a packet 206 of X = 1 in its message)
   procedure Take_Condition_Packet (K        : Condition_Kind_T;
                                    R        : in out Reader_T;
                                    M        : Message_T;
                                    T        : Origin_Table_T;
                                    L        : ETCS_Catalogue.Layout_T;
                                    With_239 : Boolean;
                                    X1       : Boolean;
                                    With_206 : Boolean)
     with Global => (In_Out => (EVC_Track_Conditions.State,
                                Events, Event_N))
   is
      OK : Boolean;
   begin
      case K is
         when K68 =>
            declare
               X : ETCS_Track_Packets.P68.Packet_T;
            begin
               EVC_Air_Gap.Decode_68 (R, L, X1, With_206, X, OK);
               if OK then
                  EVC_Track_Conditions.Take_Conditions (X, M, T);
                  Record_Event (Info_Track_Conditions, Change_Stored, M.Msg);
               end if;
            end;
         when K39 =>
            declare
               X : ETCS_Track_Packets.P39.Packet_T;
            begin
               EVC_Air_Gap.Decode_39 (R, L, With_239, X, OK);
               if OK then
                  EVC_Track_Conditions.Take_Traction (X, M);
                  Record_Event (Info_Traction, Change_Stored, M.Msg);
               end if;
            end;
         when K67 =>
            declare
               X : ETCS_Track_Packets.P67.Packet_T;
            begin
               ETCS_Track_Packets.P67.Decode (R, X, OK);
               if OK then
                  EVC_Track_Conditions.Take_Big_Metal_Masses (X, M, T);
                  Record_Event (Info_Big_Metal_Masses, Change_Stored, M.Msg);
               end if;
            end;
         when K69 =>
            declare
               X : ETCS_Track_Packets.P69.Packet_T;
            begin
               ETCS_Track_Packets.P69.Decode (R, X, OK);
               if OK then
                  EVC_Track_Conditions.Take_Platforms (X, M, T);
                  Record_Event (Info_Platforms, Change_Stored, M.Msg);
               end if;
            end;
         when K40 =>
            declare
               X : ETCS_Track_Packets.P40.Packet_T;
            begin
               ETCS_Track_Packets.P40.Decode (R, X, OK);
               if OK then
                  EVC_Track_Conditions.Take_Current (X, M);
                  Record_Event (Info_Current, Change_Stored, M.Msg);
               end if;
            end;
      end case;
   end Take_Condition_Packet;

   --  3.7.2.3, 3.7.2.3.1: the MA X of the message M, accepted when the
   --  SSP and the gradients cover it up to its SvL from the estimated
   --  front end (EVC_Movement_Authority.Accept_MA: 3.8.5.1, the timers),
   --  with the deletions it asks (Apply); an infill MA (Infill) only when
   --  it can be joined to the stored one (Joinable, 3.8.5.1 b))
   --  @req 3.8.5.1.4
   procedure Store_MA (X           : EVC_Movement_Authority.MA_T;
                       M           : Message_T;
                       T           : Origin_Table_T;
                       Train       : Train_Frame_T;
                       MA_Accepted : in out Boolean;
                       Infill      : Boolean)
     with Global => (In_Out => (EVC_Track_Description.State,
                                EVC_Movement_Authority.State,
                                EVC_Track_Conditions.State,
                                EVC_Text_Messages.State,
                                EVC_National_Values.State,
                                Events, Event_N, Cut, Short_Refused))
   is
      O : EVC_Movement_Authority.Outcome_T;
   begin
      if X.Present
        and then Train.Valid
        and then (not Infill
                  or else EVC_Movement_Authority.Joinable (X, T))
        and then EVC_Track_Description.Covered
                   (T, X.Sense, Train.Est_Front,
                    Frame (T, EVC_Movement_Authority.SvL_Location (X),
                           Estimated_Item))
      then
         EVC_Movement_Authority.Accept_MA (X, T, Train, M.Start_Ms, O,
                                           Infill);
         Record_Event (Info_MA, Change_Stored, M.Msg);
         Apply (T, O);
         MA_Accepted := True;
      else
         Record_Event (Info_MA, Change_Rejected, M.Msg);
         --  an infill MA that would shorten, refused by Joinable (a
         --  decision of ours, not the text's): not ignored. Decision:
         --  the user, 2026-12-17 (Shortening_Refused)
         if X.Present and then Infill
           and then not EVC_Movement_Authority.Joinable (X, T)
           and then EVC_Movement_Authority.Shortens (X, T)
         then
            Note_Shortening (M.Msg);
         end if;
      end if;
   end Store_MA;

   --  Packet 15 as a packet 12 without signalling related speed
   --  restriction (the same variables, 7.4.2.4 and 7.4.2.5)
   function To_P12 (X : ETCS_Track_Packets.P15.Packet_T)
     return ETCS_Track_Packets.P12.Packet_T
   is
      Y : ETCS_Track_Packets.P12.Packet_T;
   begin
      Y.Q_DIR := X.Q_DIR;
      Y.L_PACKET := X.L_PACKET;
      Y.Q_SCALE := X.Q_SCALE;
      Y.V_EMA := X.V_EMA;
      Y.T_EMA := X.T_EMA;
      Y.N_ITER := X.N_ITER;
      for I in X.L_SECTION_List'Range loop
         pragma Loop_Invariant (True);
         Y.L_SECTION_List (I) :=
           (L_SECTION             => X.L_SECTION_List (I).L_SECTION,
            Q_SECTIONTIMER        => X.L_SECTION_List (I).Q_SECTIONTIMER,
            Has_T_SECTIONTIMER    =>
              X.L_SECTION_List (I).Has_T_SECTIONTIMER,
            T_SECTIONTIMER        => X.L_SECTION_List (I).T_SECTIONTIMER,
            D_SECTIONTIMERSTOPLOC =>
              X.L_SECTION_List (I).D_SECTIONTIMERSTOPLOC);
      end loop;
      Y.L_ENDSECTION := X.L_ENDSECTION;
      Y.Q_SECTIONTIMER := X.Q_SECTIONTIMER;
      Y.Has_T_SECTIONTIMER := X.Has_T_SECTIONTIMER;
      Y.T_SECTIONTIMER := X.T_SECTIONTIMER;
      Y.D_SECTIONTIMERSTOPLOC := X.D_SECTIONTIMERSTOPLOC;
      Y.Q_ENDTIMER := X.Q_ENDTIMER;
      Y.Has_T_ENDTIMER := X.Has_T_ENDTIMER;
      Y.T_ENDTIMER := X.T_ENDTIMER;
      Y.D_ENDTIMERSTARTLOC := X.D_ENDTIMERSTARTLOC;
      Y.Q_DANGERPOINT := X.Q_DANGERPOINT;
      Y.Has_D_DP := X.Has_D_DP;
      Y.D_DP := X.D_DP;
      Y.V_RELEASEDP := X.V_RELEASEDP;
      Y.Q_OVERLAP := X.Q_OVERLAP;
      Y.Has_D_STARTOL := X.Has_D_STARTOL;
      Y.D_STARTOL := X.D_STARTOL;
      Y.T_OL := X.T_OL;
      Y.D_OL := X.D_OL;
      Y.V_RELEASEOL := X.V_RELEASEOL;
      return Y;
   end To_P12;

   --  3.8, 3.11.6, 3.12.4: the MA with its signalling related speed
   --  restriction (12) and the mode profile of an MA accepted (80), to
   --  EVC_Movement_Authority; the deletions an accepted MA asks (Apply)
   --  7.4.2.18: the mode profile X has a Limited Supervision section
   function Has_LS_Section (X : ETCS_Track_Packets.P80.Packet_T)
     return Boolean
   is (X.M_MAMODE = ETCS_Variables.M_MAMODE_Limited_Supervision
       or else (for some I in 1 .. Natural (X.N_ITER) =>
                  X.D_MAMODE_List (I).M_MAMODE
                             = ETCS_Variables.M_MAMODE_Limited_Supervision));

   --  @req 4.4.19.1.4.8, 4.8.3.1.1 Table, 3.11.6.5, 3.11.6.2
   procedure Take_MA_Packet (K           : MA_Kind_T;
                             R           : in out Reader_T;
                             M           : Message_T;
                             T           : Origin_Table_T;
                             Train       : Train_Frame_T;
                             A           : EVC_Acceptance.Context_T;
                             MA_Accepted : in out Boolean;
                             From_Balise : Boolean;
                             L           : ETCS_Catalogue.Layout_T)
     with No_Inline,
          Global => (In_Out => (EVC_Track_Description.State,
                                EVC_Movement_Authority.State,
                                EVC_Track_Conditions.State,
                                EVC_Text_Messages.State,
                                EVC_National_Values.State,
                                EVC_LS_Display.State,
                                Events, Event_N, Cut, Short_Refused))
   is
      OK : Boolean;
   begin
      case K is
         when K12 =>
            declare
               X     : ETCS_Track_Packets.P12.Packet_T;
               Speed : Boolean;
               Taken : Boolean := False;
            begin
               ETCS_Track_Packets.P12.Decode (R, X, OK);
               --  4.8.3 [18], 3.11.6.5: an infill restriction of zero is
               --  rejected (not a trip order)
               Speed := OK and then EVC_Acceptance.Accepted
                                      (EVC_Acceptance.Signalling_Speed, A)
                 and then not (A.Infill and then X.V_MAIN = 0);
               --  3.11.6.2: taken as soon as received
               if Speed and then not A.Infill then
                  EVC_Movement_Authority.Take_V_Main (X);
                  if X.V_MAIN = 0 then
                     Record_Event (Info_Signalling_Speed, Change_Trip, 0);
                  else
                     Record_Event (Info_Signalling_Speed, Change_Stored,
                                   Natural (X.V_MAIN));
                  end if;
               end if;
               if OK and then EVC_Acceptance.Accepted
                                (EVC_Acceptance.Movement_Authority, A)
               then
                  --  3.8.5.1 b): an infill MA from the next main
                  --  signal's group on
                  Store_MA (EVC_Movement_Authority.From_Packet (X, M), M, T,
                            Train, Taken, A.Infill);
                  MA_Accepted := MA_Accepted or else Taken;
               end if;
               --  3.11.6.2, 3.8.5.1.1: the value of an infill MA from the
               --  location reference of the next main signal's group (the
               --  origin of M), the one in force kept in rear of it.
               --  Decision: with its infill MA accepted, as the rest of
               --  the MA's information (3.8.5.1.1)
               --  (Speed holds no infill V_MAIN of zero)
               if Speed and then A.Infill and then Taken then
                  EVC_Movement_Authority.Take_Infill_V_Main
                    (X, At_Offset (M, 0));
                  Record_Event (Info_Signalling_Speed, Change_Stored,
                                Natural (X.V_MAIN));
               end if;
            end;
         when K15 =>
            --  3.8.1, 3.8.5.1: the level 2 MA, packet 12
            --  without V_MAIN (a radio message carries no signalling
            --  related speed restriction); the timers start at the time
            --  stamp of the message (M.Start_Ms, 3.8.4.2.1 a, 3.8.4.3.1 a)
            declare
               X        : ETCS_Track_Packets.P15.Packet_T;
               Accepted : Boolean := False;
            begin
               ETCS_Track_Packets.P15.Decode (R, X, OK);
               if OK then
                  Store_MA (EVC_Movement_Authority.From_Packet (To_P12 (X),
                                                                M),
                            M, T, Train, Accepted, False);
                  --  3.11.6.3.1: a level 2 MA accepted ends the V_MAIN
                  --  of level 1
                  if Accepted then
                     EVC_Movement_Authority.Drop_V_Main;
                     MA_Accepted := True;
                  end if;
               end if;
            end;
         when K80 =>
            declare
               X : ETCS_Track_Packets.P80.Packet_T;
            begin
               EVC_Air_Gap.Decode_80 (R, L, X, OK);
               --  3.7.1.1 b): with the MA it belongs to
               if OK and then MA_Accepted then
                  EVC_Movement_Authority.Take_Mode_Profile (X, M);
                  Record_Event (Info_Mode_Profile, Change_Stored, M.Msg);
                  --  4.4.19.1.4.8: a Limited Supervision mode
                  --  profile deletes the generic LS function marker; a
                  --  packet 181 of the same group is taken after the
                  --  profile (Order_Kind_T) and stores it again, so the
                  --  marker goes only when the group has none. Decision:
                  --  "received" is the profile taken with its MA (3.7.1.1)
                  --  (balise group messages only)
                  if From_Balise and then Has_LS_Section (X) then
                     EVC_LS_Display.Delete_Marker;
                  end if;
               end if;
            end;
         when K16 =>
            --  3.8.5.2.2: L_SECTION from the group's
            --  location reference (Take_Group passes the packet only at
            --  the group that linking announced as unknown)
            declare
               X : ETCS_Track_Packets.P16.Packet_T;
            begin
               ETCS_Track_Packets.P16.Decode (R, X, OK);
               if OK and then Train.Valid
                 and then Valid_Scale (Natural (X.Q_SCALE))
               then
                  EVC_Movement_Authority.Reposition
                    (T, Train.Est_Front,
                     At_Offset (M, Scaled (Natural (X.L_SECTION),
                                           Natural (X.Q_SCALE))));
               end if;
            end;
      end case;
   end Take_MA_Packet;

   --  3.5.2.6.1: the session management order of packet 42
   --  to the session half (Q_SLEEPSESSION, the sleeping trains, is not
   --  modelled)
   procedure Take_Session_Packet (R : in out Reader_T)
     with Global => (In_Out => EVC_Sessions.State)
   is
      X  : ETCS_Track_Packets.P42.Packet_T;
      OK : Boolean;
   begin
      ETCS_Track_Packets.P42.Decode (R, X, OK);
      if OK then
         EVC_Sessions.Take_Order
           (Establish => X.Q_RBC = 1,
            RBC       => (NID_C => X.NID_C, NID_RBC => X.NID_RBC),
            Radio     => X.NID_RADIO,
            Trackside => True);
      end if;
   end Take_Session_Packet;

   --  3.9.3.5: the order of packet 133 to establish a session with an
   --  RIU (Q_RIU 1, a balise group's: 7.4.2.29) to the session half,
   --  placed at reception at D_INFILL from the group (7.5.1.8) along the
   --  sense of its message; Q_RIU 0, the order to terminate the session
   --  with that RIU, placed the same way (3.9.3.16)
   procedure Take_RIU_Packet (R           : in out Reader_T;
                              M           : Message_T;
                              From_Balise : Boolean)
     with Global => (In_Out => EVC_Sessions.State)
   is
      X  : ETCS_Track_Packets.P133.Packet_T;
      OK : Boolean;
   begin
      ETCS_Track_Packets.P133.Decode (R, X, OK);
      if OK and then From_Balise and then X.Q_RIU = 0 and then M.Origin /= 0
        and then Valid_Scale (Natural (X.Q_SCALE))
      then
         EVC_Sessions.Take_RIU_Order
           (RIU       => (NID_C   => X.NID_C,
                          NID_RBC => ETCS_Variables.NID_RBC_T (X.NID_RIU)),
            Radio     => X.NID_RADIO,
            At_Loc    => At_Offset (M, Scaled (Natural (X.D_INFILL),
                                               Natural (X.Q_SCALE))),
            Sense     => M.Sense,
            Establish => False);
      end if;
      if OK and then From_Balise and then X.Q_RIU = 1 and then M.Origin /= 0
        and then Valid_Scale (Natural (X.Q_SCALE))
      then
         EVC_Sessions.Take_RIU_Order
           (RIU    => (NID_C   => X.NID_C,
                       NID_RBC => ETCS_Variables.NID_RBC_T (X.NID_RIU)),
            Radio  => X.NID_RADIO,
            At_Loc => At_Offset (M, Scaled (Natural (X.D_INFILL),
                                            Natural (X.Q_SCALE))),
            Sense  => M.Sense);
         EVC_Sessions.Take_Infill_Area
           ((NID_C   => X.NID_C,
             NID_RBC => ETCS_Variables.NID_RBC_T (X.NID_RIU)),
            (NID_C => X.NID_C_2, NID_BG => X.NID_BG));
      end if;
   end Take_RIU_Packet;

   --  3.5.6.1 c), 3.5.6.5: the Radio Network
   --  transition order of packet 45 to the session half, read in its
   --  layout L with what its message gives it, C (EVC_Air_Gap.Decode_45)
   --  @req 6.6.3.2.3 Table-footnote [23]
   procedure Take_Network_Packet (R : in out Reader_T;
                                  L : ETCS_Catalogue.Layout_T;
                                  C : EVC_Air_Gap.Network_Context_T)
     with Global => (In_Out => EVC_Sessions.State)
   is
      X  : ETCS_Track_Packets.P45.Packet_T;
      OK : Boolean;
   begin
      EVC_Air_Gap.Decode_45 (R, L, C, X, OK);
      if OK and then ETCS_Track_Packets.P45.Valid (X) then
         EVC_Sessions.Take_Network_Order
           (EVC_Air_Gap.Order_Type (X), X.NID_MN);
      end if;
   end Take_Network_Packet;

   --  3.15.1.3: the RBC transition order to the session
   --  half, its border referred to the LRBG when the half applies it
   --  (the group just read; EVC_Sessions.Handover)
   procedure Take_Transition_Packet (R : in out Reader_T)
     with Global => (In_Out => EVC_Sessions.State)
   is
      X  : ETCS_Track_Packets.P131.Packet_T;
      OK : Boolean;
   begin
      ETCS_Track_Packets.P131.Decode (R, X, OK);
      if OK and then X.Q_SCALE <= 2 then
         EVC_Sessions.Take_Transition
           (RBC   => (NID_C => X.NID_C, NID_RBC => X.NID_RBC),
            Radio => X.NID_RADIO,
            Ref   => EVC_Balise_Groups.Unknown_Identity,
            D     => EVC_Distances.Scaled (Natural (X.D_RBCTR),
                                           Natural (X.Q_SCALE)));
      end if;
   end Take_Transition_Packet;

   --  3.8.2.4: track ahead free up to the level 2
   --  transition location, for the MA request of EVC_Radio_Authority;
   --  the group's own country when Q_NEWCOUNTRY is 0 (7.4.2.21)
   --  @req 3.8.2.4.1
   procedure Take_TAF_Packet (R : in out Reader_T)
     with Global => (In_Out => (TAF_L2_New, TAF_L2_Loc),
                     Input  => Group_Country)
   is
      X  : ETCS_Track_Packets.P90.Packet_T;
      OK : Boolean;
   begin
      ETCS_Track_Packets.P90.Decode (R, X, OK);
      if OK and then ETCS_Track_Packets.P90.Valid (X) then
         TAF_L2_New := True;
         TAF_L2_Loc := (NID_C  => (if X.Has_NID_C then X.NID_C
                                   else Group_Country),
                        NID_BG => X.NID_BG);
      end if;
   end Take_TAF_Packet;

   --  3.4.5.1: the EOLM of a balise group (packet 134, 7.4.2.30) for
   --  EVC_Loop, its loop area from the group's location reference to
   --  D_LOOP + L_LOOP along the sense of its message (3.4.5.1.5), the
   --  loop identity in the country of the group (7.5.1.89)
   procedure Take_EOLM_Packet (R : in out Reader_T; M : Message_T)
     with Global => (In_Out => (EOLM_New, EOLM_Got),
                     Input  => Group_Country)
   is
      X  : ETCS_Track_Packets.P134.Packet_T;
      OK : Boolean;
   begin
      ETCS_Track_Packets.P134.Decode (R, X, OK);
      if OK and then ETCS_Track_Packets.P134.Valid (X)
        and then M.Origin /= 0 and then Valid_Scale (Natural (X.Q_SCALE))
      then
         EOLM_New := True;
         EOLM_Got :=
           (NID_C     => Group_Country,
            NID_LOOP  => X.NID_LOOP,
            Q_SSCODE  => X.Q_SSCODE,
            Q_LOOPDIR => X.Q_LOOPDIR,
            Start_At  => At_Offset (M, 0),
            End_At    =>
              At_Offset (M, Scaled (Natural (X.D_LOOP) + Natural (X.L_LOOP),
                                    Natural (X.Q_SCALE))),
            Sense     => M.Sense,
            --  set by Take_Group
            Group_Dir => Unknown,
            Group     => (others => <>),
            Group_Seq => 0);
      end if;
   end Take_EOLM_Packet;

   --  4.8.4.2 [9], [10]: the train position confidence interval
   --  overlaps the LS area of a mode profile of message Msg, and that
   --  area is the furthest the interval overlaps within the profile
   --  (the areas against the interval as in 3.12.4.5 / 3.12.4.6: the
   --  start against the max safe front end, the end against the min
   --  safe front end); with Not_In_OS_Ack ([10]), the estimated front
   --  end is not inside an OS acknowledgement area of the profile
   --  @req 4.8.4.2 Table-footnote [9], 4.8.4.2 Table-footnote [10]
   function LS_Area_Furthest (T             : Origin_Table_T;
                              Train         : Train_Frame_T;
                              Msg           : Natural;
                              Not_In_OS_Ack : Boolean) return Boolean
     with Global => (Input => EVC_Movement_Authority.State)
   is
      S    : constant Sense_T := EVC_Movement_Authority.MA_Sense;
      Mn   : constant Dist_T := A (S, Train.Min_Front);
      Mx   : constant Dist_T := A (S, Train.Max_Front);
      Est  : constant Dist_T := A (S, Train.Est_Front);
      Best : Dist_T := -Max_Cm;
      LS   : Boolean := False;
   begin
      if not Train.Valid then
         return False;
      end if;
      for I in 1 .. EVC_Movement_Authority.Max_Mode_Profiles loop
         --  not unrolled by the proof, nothing needed after the loop
         pragma Loop_Invariant (True);
         declare
            P  : constant EVC_Movement_Authority.Mode_Profile_T :=
              EVC_Movement_Authority.Mode_Profile (I);
            St : constant Dist_T := A (S, Frame (T, P.Start, Max_Item));
         begin
            if P.Used and then P.Msg = Msg then
               if Mx >= St
                 and then (P.Open
                           or else Mn < A (S, Frame (T, P.Finish,
                                                     Min_Item)))
                 and then St > Best
               then
                  Best := St;
                  LS := P.Mode = 2;
               end if;
               if Not_In_OS_Ack and then P.Mode = 0
                 and then Est > A (S, Frame (T, P.Ack_Start,
                                             Estimated_Item))
                 and then Est < A (S, Frame (T, P.Start, Estimated_Item))
               then
                  return False;
               end if;
            end if;
         end;
      end loop;
      return LS;
   end LS_Area_Furthest;

   --  4.4.19.1.4.2 to 4.4.19.1.4.5: the LSSMA display
   --  toggle order of packet 180 to EVC_LS_Display, its delay timer
   --  started at Start_Ms (a: the time stamp of the radio message, b:
   --  the passage of the first balise of the group, c: the level
   --  transition when Released from the transition buffer, ; a
   --  toggle off order is R, not R [1], outside level 1 in 4.8.3: one
   --  released is rejected, decision: the buffer keeps packet 180
   --  whole, its qualifier read here); 4.8.3 [5]: the toggle on order of
   --  an RBC rejected when Stopped, an emergency stop accepted and not
   --  revoked at its reception (the toggle off order: A); 4.8.4: the toggle
   --  off order in LS only, the toggle on order in the modes of its row
   --  (outside LS with its exceptions [9] [10]: LS_Area_Furthest
   --  over the mode profiles of the same message M, taken before it);
   --  7.4.2.37.4: packet 181 stores the generic LS function marker
   procedure Take_LS_Packet (K        : Order_Kind_T;
                             R        : in out Reader_T;
                             M        : Message_T;
                             T        : Origin_Table_T;
                             Train    : Train_Frame_T;
                             Start_Ms : Unsigned_64;
                             Released : Boolean;
                             A        : EVC_Acceptance.Context_T;
                             Now_Ms   : Unsigned_64;
                             Stopped  : Boolean := False)
     with Global => (Input  => EVC_Movement_Authority.State,
                     In_Out => (EVC_LS_Display.State, Events, Event_N)),
          Pre => K in K180 | K181
   is
      X  : ETCS_Track_Packets.P180.Packet_T;
      OK : Boolean;
   begin
      if K = K181 then
         EVC_LS_Display.Take_Marker;
         return;
      end if;
      ETCS_Track_Packets.P180.Decode (R, X, OK);
      if not OK or else not ETCS_Track_Packets.P180.Valid (X) then
         return;
      end if;
      if not EVC_Acceptance.Third_Filter (EVC_Acceptance.LSSMA_Toggle, A)
        or else (X.Q_LSSMA = ETCS_Variables.Q_LSSMA_Toggle_Off
                 and then (Released
                           or else EVC_Modes."/=" (A.Mode, EVC_Modes.M_LS)))
        or else (X.Q_LSSMA = ETCS_Variables.Q_LSSMA_Toggle_On and then Stopped)
        or else (X.Q_LSSMA = ETCS_Variables.Q_LSSMA_Toggle_On
                 and then EVC_Modes."/=" (A.Mode, EVC_Modes.M_LS)
                 and then not LS_Area_Furthest
                                (T, Train, M.Msg,
                                 Not_In_OS_Ack => EVC_Modes."="
                                                    (A.Mode, EVC_Modes.M_OS)))
      then
         Record_Event (Info_Group, Change_Filtered, 180);
         return;
      end if;
      EVC_LS_Display.Take_Order
        (On       => X.Q_LSSMA = ETCS_Variables.Q_LSSMA_Toggle_On,
         Delay_S  => (if X.Has_T_LSSMA then Natural (X.T_LSSMA) else 0),
         Start_Ms => Start_Ms,
         Now_Ms   => Now_Ms);
   end Take_LS_Packet;

   --  4.8.3, the rows "LSSMA display toggle on /
   --  off order, From RBC: Yes": in levels 0, NTC and 1 the toggle on
   --  order is R [2], kept for the transition when level 2 is announced
   --  (EVC_LS_Display.Hold_Order; judged in the mode of the transition,
   --  EVC_Core.Release_LS_Held), the toggle off order is R
   --  @req 4.8.3.1.1 Table-footnote [2]
   procedure Hold_LS_Packet (R : in out Reader_T)
     with Global => (Input  => EVC_Levels.State,
                     In_Out => (EVC_LS_Display.State, Events, Event_N))
   is
      L2_Announced : constant Boolean :=
        EVC_Levels.Announced
        and then EVC_Modes."=" (EVC_Levels.Announced_Level, EVC_Modes.L2);
      X  : ETCS_Track_Packets.P180.Packet_T;
      OK : Boolean;
   begin
      ETCS_Track_Packets.P180.Decode (R, X, OK);
      if OK and then ETCS_Track_Packets.P180.Valid (X)
        and then X.Q_LSSMA = ETCS_Variables.Q_LSSMA_Toggle_On
        and then L2_Announced
      then
         EVC_LS_Display.Hold_Order
           (if X.Has_T_LSSMA then Natural (X.T_LSSMA) else 0);
      else
         Record_Event (Info_Group, Change_Filtered, 180);
      end if;
   end Hold_LS_Packet;

   --  The packet of kind K that R reads to its store
   procedure Dispatch (K           : Order_Kind_T;
                       R           : in out Reader_T;
                       M           : Message_T;
                       T           : Origin_Table_T;
                       Train       : Train_Frame_T;
                       A           : EVC_Acceptance.Context_T;
                       MA_Accepted : in out Boolean;
                       Ctx         : Mode_Context_T;
                       Now_Ms      : Unsigned_64;
                       From_Balise : Boolean := True;
                       Inhibited   : Boolean := False;
                       Layout      : ETCS_Catalogue.Layout_T :=
                         ETCS_Catalogue.Current;
                       Network     : EVC_Air_Gap.Network_Context_T :=
                         (others => <>);
                       With_239    : Boolean := False;
                       X1          : Boolean := False;
                       With_206    : Boolean := False;
                       With_207    : Boolean := False;
                       Stopped     : Boolean := False)
     with Global => (In_Out => (EVC_Track_Description.State,
                                EVC_Movement_Authority.State,
                                EVC_Track_Conditions.State,
                                EVC_Text_Messages.State,
                                EVC_National_Values.State,
                                EVC_Levels.State, EVC_Sessions.State,
                                EVC_LS_Display.State,
                                Events, Event_N, Cut, Short_Refused,
                                TAF_L2_New,
                                TAF_L2_Loc, EOLM_New, EOLM_Got),
                     Input  => (EVC_Train_Data.State, Group_Country))
   is
   begin
      case K is
         when K41 | K46 =>
            Take_Level_Packet (K, R, M, Ctx, Train, Now_Ms);
         when K3 =>
            Take_National_Packet (R, M, Layout, Ctx.X1_Operated);
         when K27 | K51 | K52 | K65 | K66 | K88 =>
            Take_Speed_Packet (K, R, M, T, A, Inhibited,
                               Ctx.ASP_Lower_Categories, Layout);
         when K21 | K141 | K70 | K71 =>
            Take_Description_Packet (K, R, M, T, Layout, With_207);
         when K68 | K39 | K67 | K69 | K40 =>
            Take_Condition_Packet (K, R, M, T, Layout, With_239, X1,
                                   With_206);
         when K12 | K15 | K80 | K16 =>
            Take_MA_Packet (K, R, M, T, Train, A, MA_Accepted,
                            From_Balise, Layout);
         when K42 =>
            Take_Session_Packet (R);
         when K45 =>
            Take_Network_Packet (R, Layout, Network);
         when K133 =>
            Take_RIU_Packet (R, M, From_Balise);
         when K131 =>
            Take_Transition_Packet (R);
         when K180 | K181 =>
            Take_LS_Packet (K, R, M, T, Train, M.Start_Ms, False, A,
                            Now_Ms, Stopped);
         when K90 =>
            --  a balise group's packet (7.4.2.21: not in a radio message)
            if From_Balise then
               Take_TAF_Packet (R);
            end if;
         when K134 =>
            --  3.4.5.1.1: transmitted only by balise groups
            if From_Balise then
               Take_EOLM_Packet (R, M);
            end if;
      end case;
   end Dispatch;

   --  8.4.1.4.4: packet P of taken telegram J is infill information, a
   --  packet 136 valid for the train's direction coming before it in the
   --  telegram ("which part of that telegram is to be considered as part
   --  of the infill information"; 8.4.1.3.1: the packets following it)
   function Infill_Packet (J, P : Positive; Tk : EVC_Position.Taken_T)
     return Boolean
   is (for some Q in 1 .. P - 1 =>
         EVC_Position.Taken_Entry (J, Q).Kind = ETCS_Catalogue.Track_P136
         and then EVC_Position.Valid_For
                    (EVC_Position.Taken_Entry (J, Q).Q_DIR,
                     Tk.Group.Orientation, Tk.T))
     with Global => EVC_Position.State,
          Pre    => P <= EVC_Position.Taken_Packet_Count (J);

   --  6.6.5.2.6, 6.6.3.2.3 [23]: what the packets 45 of taken telegram J
   --  take from the telegrams of its group (its message): the type of a
   --  packet 245 of 2.3, the table of a packet 41 or 46 valid for the
   --  train's direction (EVC_Air_Gap.Network_Context_T)
   procedure Taken_Network_Type (J : Positive;
                                 C : out EVC_Air_Gap.Network_Context_T)
     with Global => (EVC_Position.State, EVC_Levels.State)
   is
      pragma Warnings
        (GNATprove, Off, """R"" is set by ""*"" but not used after*",
         Reason => "the reader of one packet is not used after it");
      R   : Reader_T;
      use type EVC_Air_Gap.Own_Table_T;
      Own : EVC_Air_Gap.Own_Table_T := EVC_Air_Gap.No_Order;
      F   : EVC_Air_Gap.Own_Table_T;
      D   : ETCS_Variables.Q_DIR_T;
   begin
      C := (others => <>);
      for I in 1 .. EVC_Position.Taken_Count loop
         pragma Loop_Invariant (True);
         declare
            Tk : constant EVC_Position.Taken_T := EVC_Position.Taken (I);
         begin
            if J in Tk.First .. Tk.First + Tk.Count - 1 then
               for Q in Tk.First .. Tk.First + Tk.Count - 1 loop
                  pragma Loop_Invariant (True);
                  for P in 1 .. EVC_Position.Taken_Packet_Count (Q) loop
                     pragma Loop_Invariant (True);
                     if EVC_Position.Taken_Entry (Q, P).Layout
                       = ETCS_Catalogue.Track_P245_V2_3
                     then
                        EVC_Position.Open_Taken_Packet (Q, P, R);
                        EVC_Air_Gap.Network_Type_Of_245 (R, C.Type_245);
                     elsif EVC_Position.Taken_Entry (Q, P).Kind
                       in ETCS_Catalogue.Track_P41 | ETCS_Catalogue.Track_P46
                     then
                        EVC_Position.Open_Taken_Packet (Q, P, R);
                        EVC_Air_Gap.Order_Level_2
                          (R, EVC_Position.Taken_Entry (Q, P).Kind
                                = ETCS_Catalogue.Track_P41, F, D);
                        if EVC_Position.Valid_For
                             (D, Tk.Group.Orientation, Tk.T)
                          and then F /= EVC_Air_Gap.No_Order
                        then
                           Own := F;
                        end if;
                     end if;
                  end loop;
               end loop;
            end if;
         end;
      end loop;
      C.Level_2 :=
        EVC_Air_Gap.Level_2_Of (Own, EVC_Levels.Level_2_Supported);
   end Taken_Network_Type;

   --  6.6.3.2.3 [9], [13]: whether a packet in the layout L (a packet 206
   --  or 239 of X = 1) is in the radio message I
   function Radio_Has (I : EVC_Radio_Info.Index_T;
                       L : ETCS_Catalogue.Layout_T) return Boolean is
     (for some P in 1 .. EVC_Radio_Info.Packet_Count (I) =>
        EVC_Radio_Info.Packet_Entry (I, P).Layout = L)
     with Global => EVC_Radio_Info.State,
          Pre    => I <= EVC_Radio_Info.Count;

   --  Which of the packets 206, 207 and 239 of X = 1 the radio message I
   --  carries
   type Old_Present_T is record
      P206, P207, P239 : Boolean := False;
   end record;

   function Radio_Old (I : EVC_Radio_Info.Index_T) return Old_Present_T is
     ((P206 => Radio_Has (I, ETCS_Catalogue.Track_P206_V1_0),
       P207 => Radio_Has (I, ETCS_Catalogue.Track_P207_V1_0),
       P239 => Radio_Has (I, ETCS_Catalogue.Track_P239_V1_0)))
     with Global => EVC_Radio_Info.State,
          Pre    => I <= EVC_Radio_Info.Count;

   --  6.6.5.2.6, 6.6.3.2.3 [23]: the same for the packets 45 of the radio
   --  message I, its orders valid for the direction G, T of its slot
   procedure Radio_Network_Type (I : EVC_Radio_Info.Index_T;
                                 C : out EVC_Air_Gap.Network_Context_T)
     with Global => (EVC_Radio_Info.State, EVC_Levels.State),
          Pre    => I <= EVC_Radio_Info.Count
   is
      pragma Warnings
        (GNATprove, Off, """R"" is set by ""*"" but not used after*",
         Reason => "the reader of one packet is not used after it");
      R   : Reader_T;
      use type EVC_Air_Gap.Own_Table_T;
      Own : EVC_Air_Gap.Own_Table_T := EVC_Air_Gap.No_Order;
      F   : EVC_Air_Gap.Own_Table_T;
      D   : ETCS_Variables.Q_DIR_T;
   begin
      C := (others => <>);
      for P in 1 .. EVC_Radio_Info.Packet_Count (I) loop
         pragma Loop_Invariant (True);
         if EVC_Radio_Info.Packet_Entry (I, P).Layout
           = ETCS_Catalogue.Track_P245_V2_3
         then
            EVC_Radio_Info.Open_Packet (I, P, R);
            EVC_Air_Gap.Network_Type_Of_245 (R, C.Type_245);
         elsif EVC_Radio_Info.Packet_Entry (I, P).Kind
           in ETCS_Catalogue.Track_P41 | ETCS_Catalogue.Track_P46
         then
            EVC_Radio_Info.Open_Packet (I, P, R);
            EVC_Air_Gap.Order_Level_2
              (R, EVC_Radio_Info.Packet_Entry (I, P).Kind
                    = ETCS_Catalogue.Track_P41, F, D);
            if EVC_Position.Valid_For (D, EVC_Radio_Info.Slot (I).G,
                                       EVC_Radio_Info.Slot (I).T)
              and then F /= EVC_Air_Gap.No_Order
            then
               Own := F;
            end if;
         end if;
      end loop;
      C.Level_2 :=
        EVC_Air_Gap.Level_2_Of (Own, EVC_Levels.Level_2_Supported);
   end Radio_Network_Type;

   --  6.6.5.2.6, 6.6.3.2.3 [23]: the same for the packets 45 of the set S
   --  of the transition buffer (the packets of one group's message, valid
   --  for the train's direction when kept); a level transition order of
   --  the group taken at reception and not kept in the set has made its
   --  table the applicable one by the release
   procedure Set_Network_Type (S : Positive;
                               C : out EVC_Air_Gap.Network_Context_T)
     with Global => (Balise_Buffer.State, EVC_Levels.State),
          Pre    => S <= Balise_Buffer.Count
   is
      pragma Warnings
        (GNATprove, Off, """R"" is set by ""*"" but not used after*",
         Reason => "the reader of one packet is not used after it");
      pragma Warnings
        (GNATprove, Off, """D"" is set by ""*"" but not used after*",
         Reason => "the set holds the packets valid for the direction");
      R   : Reader_T;
      use type EVC_Air_Gap.Own_Table_T;
      Own : EVC_Air_Gap.Own_Table_T := EVC_Air_Gap.No_Order;
      F   : EVC_Air_Gap.Own_Table_T;
      D   : ETCS_Variables.Q_DIR_T;
   begin
      C := (others => <>);
      for P in 1 .. Balise_Buffer.Info (S).Count loop
         pragma Loop_Invariant (True);
         if Balise_Buffer.Layout (S, P) = ETCS_Catalogue.Track_P245_V2_3 then
            Balise_Buffer.Open (S, P, R);
            EVC_Air_Gap.Network_Type_Of_245 (R, C.Type_245);
         elsif Balise_Buffer.Kind (S, P)
           in ETCS_Catalogue.Track_P41 | ETCS_Catalogue.Track_P46
         then
            Balise_Buffer.Open (S, P, R);
            EVC_Air_Gap.Order_Level_2
              (R, Balise_Buffer.Kind (S, P) = ETCS_Catalogue.Track_P41, F, D);
            if F /= EVC_Air_Gap.No_Order then
               Own := F;
            end if;
         end if;
      end loop;
      C.Level_2 :=
        EVC_Air_Gap.Level_2_Of (Own, EVC_Levels.Level_2_Supported);
   end Set_Network_Type;

   --  6.6.3.2.3 [9], [13]: whether a packet in the layout L (a packet 206
   --  or 239 of X = 1) is among the telegrams of the group of taken
   --  telegram J (its message)
   function Taken_Has (J : Positive;
                       L : ETCS_Catalogue.Layout_T) return Boolean
     with Global => EVC_Position.State
   is
   begin
      for I in 1 .. EVC_Position.Taken_Count loop
         pragma Loop_Invariant (True);
         declare
            Tk : constant EVC_Position.Taken_T := EVC_Position.Taken (I);
         begin
            if J in Tk.First .. Tk.First + Tk.Count - 1 then
               for Q in Tk.First .. Tk.First + Tk.Count - 1 loop
                  pragma Loop_Invariant (True);
                  for P in 1 .. EVC_Position.Taken_Packet_Count (Q) loop
                     pragma Loop_Invariant (True);
                     if EVC_Position.Taken_Entry (Q, P).Layout = L then
                        return True;
                     end if;
                  end loop;
               end loop;
            end if;
         end;
      end loop;
      return False;
   end Taken_Has;

   --  4.8: the filters, then the packet to its store; M the message the
   --  packet is located by (its infill message for infill information),
   --  Set_Origin the origin of the group's set of the transition buffer
   --  (the group's own message)
   --  @req 3.7.2.3, 4.8.2.1, 4.8.2.1 a), 4.8.2.1 b), 4.8.2.1 d), 4.8.2.1 e)
   --  @req 4.8.3.1.1 Table, 4.8.3.1.1 Table-footnote [4]
   --  @req 4.8.3.1.1 Table-footnote [11], 4.8.3.1.1 Table-footnote [16]
   --  @req 4.8.4.2 Table, 4.8.4.2 Table-footnote [1]
   --  @req 4.8.4.2 Table-footnote [2], 4.8.4.2 Table-footnote [4]
   --  @req 4.8.4.2 Table-footnote [7], 4.8.4.2 Table-footnote [11]
   procedure Take_Packet (K           : Order_Kind_T;
                          J, P        : Positive;
                          M           : Message_T;
                          T           : Origin_Table_T;
                          Train       : Train_Frame_T;
                          MA_Accepted : in out Boolean;
                          Ctx         : Mode_Context_T;
                          Linked      : Boolean;
                          Has_41      : Boolean;
                          Now_Ms      : Unsigned_64;
                          Set_Open    : in out Boolean;
                          Prior       : Prior_T;
                          Infill      : Boolean;
                          Set_Origin  : EVC_Origins.Count_T)
     with Global => (In_Out => (EVC_Track_Description.State,
                                EVC_Movement_Authority.State,
                                EVC_Track_Conditions.State,
                                EVC_Text_Messages.State,
                                EVC_National_Values.State,
                                EVC_Levels.State, EVC_Sessions.State,
                                EVC_LS_Display.State,
                                Events, Event_N, Cut, Short_Refused,
                                Balise_Buffer.State,
                                TAF_L2_New, TAF_L2_Loc, EOLM_New, EOLM_Got),
                     Input  => (EVC_Position.State, EVC_Train_Data.State,
                                EVC_Radio_Info.State, Group_Country)),
          Pre => P <= EVC_Position.Taken_Packet_Count (J)
   is
      pragma Warnings
        (GNATprove, Off, """R"" is set by ""*"" but not used after*",
         Reason => "the reader of one packet is not used after it");
      R  : Reader_T;
      A  : constant EVC_Acceptance.Context_T :=
        Message_Acceptance (Info_Of (K), Ctx, Linked, Has_41, Prior,
                            Infill);
      Network : EVC_Air_Gap.Network_Context_T;
   begin
      --  4.8.3 [1], 4.8.5.1: level 1 information in
      --  level 0 or 2 with level 1 announced, kept in the group's set of
      --  the transition buffer (the speed of a packet 12 with its MA)
      if EVC_Acceptance.Stored (Info_Of (K), A) then
         if not Set_Open then
            Balise_Buffer.New_Set ((Origin   => Set_Origin,
                                    Sense    => M.Sense,
                                    Start_Ms => M.Start_Ms,
                                    Linked   => Linked,
                                    Has_41   => Has_41,
                                    Count    => 0,
                                    --  set by Keep_Unit_Packets
                                    Group    => (others => <>),
                                    For_Level =>
                                      EVC_Levels.Announced_Level,
                                    X1       =>
                                      EVC_Position.Taken_Version (J)
                                        in 16 .. 17));
            Set_Open := True;
         end if;
         EVC_Position.Open_Taken_Packet (J, P, R);
         if Infill then
            Balise_Buffer.Add_Infill_Packet
              (Kind_Of (K), R, EVC_Position.Taken_Entry (J, P).Layout);
         else
            Balise_Buffer.Add_Packet (Kind_Of (K), R,
                                      EVC_Position.Taken_Entry (J, P).Layout);
         end if;
         return;
      end if;
      --  4.4.19.1.4.8: the marker of a group whose mode profile
      --  went to the transition buffer goes there too (and is taken now,
      --  4.8.3 "A"), so that the profile released does not delete it
      if K = K181 and then Set_Open then
         EVC_Position.Open_Taken_Packet (J, P, R);
         Balise_Buffer.Add_Packet (Kind_Of (K), R);
      end if;
      --  4.8: the first and the third filter (the signalling related
      --  speed restriction of a packet 12 apart from its MA; the mode
      --  profile with its MA)
      if not EVC_Acceptance.Accepted (Info_Of (K), A)
        and then not (K = K12
                      and then EVC_Acceptance.Accepted
                                 (EVC_Acceptance.Signalling_Speed, A))
      then
         if K /= K80 then
            Record_Event (Info_Group, Change_Filtered, NID_Of (K));
         end if;
         return;
      end if;
      if K = K45 then
         Taken_Network_Type (J, Network);
      end if;
      EVC_Position.Open_Taken_Packet (J, P, R);
      Dispatch (K, R, M, T, Train, A, MA_Accepted, Ctx, Now_Ms,
                Inhibited => EVC_Radio_Info.TSR_Inhibited,
                Layout    => EVC_Position.Taken_Entry (J, P).Layout,
                Network   => Network,
                With_239  => K = K39
                  and then Taken_Has (J, ETCS_Catalogue.Track_P239_V1_0),
                X1        => EVC_Position.Taken_Version (J) in 16 .. 17,
                With_206  => K = K68
                  and then Taken_Has (J, ETCS_Catalogue.Track_P206_V1_0),
                With_207  => K = K70
                  and then Taken_Has (J, ETCS_Catalogue.Track_P207_V1_0));
   end Take_Packet;

   --  4.8.3 [1]: the packets a unit takes itself
   --  (the linking, packet 5, by EVC_Position; the reversing area and
   --  supervision, 138 and 139, by EVC_Procedures) of the group Tk read
   --  in level 0 or 2 with level 1 announced, kept in the group's set like
   --  the stores' packets. Decision: the units do not take them then
   --  (EVC_Core gives them the same verdict, EVC_Acceptance.Stored); at
   --  the transition EVC_Core hands them over (Balise_Set_* below) before
   --  Release_Balise_Set deletes each set; Evaluate deletes them with
   --  the stores' ones when level 1 is no longer announced (4.8.5.4 a).
   --  A packet after a packet 136 is kept as infill information
   --  (Balise_Buffer.Add_Infill_Packet), and the set with the group
   --  Named its infill information is referred to
   procedure Keep_Unit_Packets (Tk       : EVC_Position.Taken_T;
                                M        : Message_T;
                                Ctx      : Mode_Context_T;
                                Has_41   : Boolean;
                                Open     : Boolean;
                                Named    : Balise_Buffer.Named_T)
     with Global => (In_Out => Balise_Buffer.State,
                     Input  => (EVC_Position.State, EVC_Levels.State,
                                EVC_Train_Data.State))
   is
      pragma Warnings
        (GNATprove, Off, """R"" is set by ""*"" but not used after*",
         Reason => "the reader of one packet is not used after it");
      R : Reader_T;
      I : EVC_Acceptance.Info_T;
      --  the group's set, opened by Take_Packet or here
      Set_Open : Boolean := Open;
   begin
      for J in Tk.First .. Tk.First + Tk.Count - 1 loop
         pragma Loop_Invariant (True);
         for P in 1 .. EVC_Position.Taken_Packet_Count (J) loop
            pragma Loop_Invariant (True);
            declare
               E : constant ETCS_Packet_Index.Entry_T :=
                 EVC_Position.Taken_Entry (J, P);
            begin
               I := (if E.Kind = ETCS_Catalogue.Track_P5
                     then EVC_Acceptance.Linking
                     elsif E.Kind = ETCS_Catalogue.Track_P138
                     then EVC_Acceptance.Reversing_Area
                     else EVC_Acceptance.Reversing_Supervision);
               if E.Kind in ETCS_Catalogue.Track_P5
                          | ETCS_Catalogue.Track_P138
                          | ETCS_Catalogue.Track_P139
                 and then EVC_Position.Valid_For
                            (E.Q_DIR, Tk.Group.Orientation, Tk.T)
                 --  4.8.3: a packet after a packet 136 (Infill_Packet)
                 --  judged by its Infill sub-row: R in level 0 and NTC
                 and then EVC_Acceptance.Stored
                            (I, Acceptance (Ctx, Tk.Group.Linked, Has_41,
                                            Infill_Packet (J, P, Tk)))
               then
                  if not Set_Open then
                     Balise_Buffer.New_Set ((Origin   => M.Origin,
                                             Sense    => M.Sense,
                                             Start_Ms => M.Start_Ms,
                                             Linked   => Tk.Group.Linked,
                                             Has_41   => Has_41,
                                             Count    => 0,
                                             Group    => Tk.Group.Id,
                                             For_Level =>
                                               EVC_Levels.Announced_Level,
                                             X1        =>
                                               EVC_Position.Taken_Version
                                                 (J) in 16 .. 17));
                     Set_Open := True;
                  end if;
                  EVC_Position.Open_Taken_Packet (J, P, R);
                  if Infill_Packet (J, P, Tk) then
                     Balise_Buffer.Add_Infill_Packet (E.Kind, R);
                  else
                     Balise_Buffer.Add_Packet (E.Kind, R);
                  end if;
               end if;
            end;
         end loop;
      end loop;
      if Set_Open then
         Balise_Buffer.Set_Group (Tk.Group.Id);
         Balise_Buffer.Set_Named (Named);
      end if;
   end Keep_Unit_Packets;

   --  Listed when the group message Tk carries a set of national values
   --  applicable immediately (packet 3, D_VALIDNV "now", valid for the
   --  direction of the train) whose countries or regions include NID_C:
   --  the country check of 3.17.2.6 is judged against that set, read
   --  before the other information of the message (3.17.3.4.1). Decision:
   --  8.4.1.4 is not judged (a trackside rule, 9.4.8): of two such
   --  packets the later counts, as Take_National_Packet takes them in
   --  order and the last immediate set taken is the set in use. No_Inline:
   --  the decoded packet, up to 6 KB, stays out of the frame of Take_Group.
   --  @req 3.17.2.6
   procedure Immediate_Set_Lists (Tk     : EVC_Position.Taken_T;
                                  NID_C  : NID_C_T;
                                  Listed : out Boolean)
     with No_Inline,
          Global => (Input => EVC_Position.State)
   is
   begin
      Listed := False;
      for J in Tk.First .. Tk.First + Tk.Count - 1 loop
         pragma Loop_Invariant (True);
         for P in 1 .. EVC_Position.Taken_Packet_Count (J) loop
            pragma Loop_Invariant (True);
            declare
               E  : constant ETCS_Packet_Index.Entry_T :=
                 EVC_Position.Taken_Entry (J, P);
            begin
               if E.Kind = ETCS_Catalogue.Track_P3
                 and then EVC_Position.Valid_For
                            (E.Q_DIR, Tk.Group.Orientation, Tk.T)
               then
                  --  the reader and the packet cleared for a packet 3 only
                  declare
                     R  : Reader_T;
                     X  : ETCS_Track_Packets.P3.Packet_T;
                     OK : Boolean;
                  begin
                     EVC_Position.Open_Taken_Packet (J, P, R);
                     EVC_Air_Gap.Decode_3 (R, E.Layout, NID_C, X, OK);
                     if OK and then X.Q_SCALE <= 2
                       and then X.D_VALIDNV = 32_767
                     then
                        Listed := X.NID_C = NID_C;
                        for I in 1 .. Natural (X.N_ITER) loop
                           pragma Loop_Invariant (True);
                           if X.NID_C_List (I) = NID_C then
                              Listed := True;
                           end if;
                        end loop;
                     end if;
                  end;
               end if;
            end;
         end loop;
      end loop;
   end Immediate_Set_Lists;

   --  The operated system version after the balise group message Tk
   --  (3.17.2.3, 3.17.2.5, 3.17.2.6): the highest X of its telegrams and
   --  the system version order (packet 2) valid for the direction of the
   --  train; Mismatch the country check of 3.17.2.6 (the group's NID_C not
   --  among those of the national values in use). Decision: of two orders
   --  for one direction the later in balise and packet order is taken
   --  (8.4.1.4 is a trackside rule, 9.4.8, not judged: the later of two
   --  packets replaces the earlier)
   --  @req 3.17.2.3, 3.17.2.5, 3.17.2.6
   procedure Take_Version (Tk : EVC_Position.Taken_T; Mismatch : Boolean)
     with Global => (In_Out => EVC_System_Version.State,
                     Input  => EVC_Position.State)
   is
      Group_X : Natural := 0;
      Ordered : Boolean := False;
      Order   : M_VERSION_T := 0;
   begin
      for J in Tk.First .. Tk.First + Tk.Count - 1 loop
         pragma Loop_Invariant (True);
         --  3.17.2.3: only the telegrams not ignored as per Table 17;
         --  one of an X the on-board does not read (3.17.3.5 a, d, e:
         --  outside the envelope) is kept for its group's consistency
         --  with its header alone (EVC_Position.Receive_Refused) and
         --  does not count
         if EVC_System_Version.Major (EVC_Position.Taken_Version (J))
              in EVC_System_Version.Major_T
         then
            Group_X := Natural'Max
              (Group_X,
               EVC_System_Version.Major (EVC_Position.Taken_Version (J)));
         end if;
         for P in 1 .. EVC_Position.Taken_Packet_Count (J) loop
            pragma Loop_Invariant (True);
            declare
               E : constant ETCS_Packet_Index.Entry_T :=
                 EVC_Position.Taken_Entry (J, P);
            begin
               if E.Kind = ETCS_Catalogue.Track_P2
                 and then EVC_Position.Valid_For
                            (E.Q_DIR, Tk.Group.Orientation, Tk.T)
               then
                  --  the reader and the packet cleared for a packet 2 only
                  declare
                     R  : Reader_T;
                     X  : ETCS_Track_Packets.P2.Packet_T;
                     OK : Boolean;
                  begin
                     EVC_Position.Open_Taken_Packet (J, P, R);
                     ETCS_Track_Packets.P2.Decode (R, X, OK);
                     if OK and then ETCS_Track_Packets.P2.Valid (X) then
                        Ordered := True;
                        Order := X.M_VERSION;
                     end if;
                  end;
               end if;
            end;
         end loop;
      end loop;
      EVC_System_Version.Take_Balise_Group
        (Group_X, Ordered, Order, Mismatch);
   end Take_Version;

   --  The context Ctx of the cycle, unless the operated X is no longer
   --  X_Before; then (3.17.2.5: an order executed at once) with the rules
   --  of the TSRs and the ASP of the X now operated (6.6.2.1.3,
   --  6.6.2.1.4: by the X alone, whatever the RBC) and whether X = 1 is
   --  operated (6.6.3.2.3 [1a], [1b])
   function Version_Context (Ctx      : Mode_Context_T;
                             X_Before : EVC_System_Version.Major_T)
     return Mode_Context_T
     with Global => EVC_System_Version.State,
          Post   => EVC_Modes."=" (Version_Context'Result.Mode, Ctx.Mode)
   is
      R : EVC_System_Version.Rules_T;
      C : Mode_Context_T := Ctx;
   begin
      if EVC_System_Version.Operated /= X_Before then
         R := EVC_System_Version.Rules_Of
                (EVC_System_Version.Operated, False, 0);
         C.TSR_Estimated := R.TSR_Estimated;
         C.ASP_Lower_Categories := R.ASP_Lower_Categories;
         C.X1_Operated := EVC_System_Version.Operated = 1;
      end if;
      return C;
   end Version_Context;

   --  Take_Version for the group Tk, and Ctx_G the context of the group's
   --  other packets: Ctx, the context of the cycle, unless the group
   --  changed the operated X; then (3.17.2.5: the order executed at once)
   --  the rules of the TSRs and the ASP of the X now operated (6.6.2.1.3,
   --  6.6.2.1.4: by the X alone, whatever the RBC) and whether X = 1 is
   --  operated for the national values of the group (6.6.3.2.3 [1a], [1b])
   --  @req 6.6.2.1.4
   procedure Take_Version_Context (Tk       : EVC_Position.Taken_T;
                                   Mismatch : Boolean;
                                   Ctx      : Mode_Context_T;
                                   Ctx_G    : out Mode_Context_T)
     with Global => (In_Out => EVC_System_Version.State,
                     Input  => EVC_Position.State)
   is
      X_Before : constant EVC_System_Version.Major_T :=
        EVC_System_Version.Operated;
   begin
      Take_Version (Tk, Mismatch);
      Ctx_G := Version_Context (Ctx, X_Before);
   end Take_Version_Context;

   --  The Virtual Balise Cover orders of the balise group message Tk
   --  (packet 6, 7.4.2.2.1, valid for the direction of the train): the
   --  covers of another country deleted first (3.15.9.5 d), the group a
   --  consistent message), then each order set (3.15.9.4, the period
   --  from now, 3.15.9.6) or removed (3.15.9.5 a), in the order of the
   --  message. Decision: packet 6 is in no table of 4.8 (4.8.2.3), so it
   --  is taken in every mode and level, at the reception of the group,
   --  also when the transition buffer holds the rest of the message.
   --  @req 3.15.9.4, 3.15.9.5 a), 3.15.9.5 d), 3.15.9.6
   procedure Take_VBC_Orders (Tk : EVC_Position.Taken_T)
     with Global => (In_Out => EVC_VBC.State,
                     Input  => EVC_Position.State)
   is
   begin
      EVC_VBC.Check_Country (Tk.Group.Id.NID_C);
      for J in Tk.First .. Tk.First + Tk.Count - 1 loop
         pragma Loop_Invariant (True);
         for P in 1 .. EVC_Position.Taken_Packet_Count (J) loop
            pragma Loop_Invariant (True);
            declare
               E  : constant ETCS_Packet_Index.Entry_T :=
                 EVC_Position.Taken_Entry (J, P);
               R  : Reader_T;
               X  : ETCS_Track_Packets.P6.Packet_T;
               OK : Boolean;
            begin
               if E.Kind = ETCS_Catalogue.Track_P6
                 and then EVC_Position.Valid_For
                            (E.Q_DIR, Tk.Group.Orientation, Tk.T)
               then
                  EVC_Position.Open_Taken_Packet (J, P, R);
                  ETCS_Track_Packets.P6.Decode (R, X, OK);
                  if OK and then ETCS_Track_Packets.P6.Valid (X) then
                     if X.Q_VBCO = 1 then
                        EVC_VBC.Order (X.NID_C, X.NID_VBCMK, X.T_VBC);
                     else
                        EVC_VBC.Remove (X.NID_C, X.NID_VBCMK);
                     end if;
                  end if;
               end if;
            end;
         end loop;
      end loop;
   end Take_VBC_Orders;

   --  3.6.2.3.1, 3.8.4.6.3: the next main signal's group that the
   --  message of Tk names in its packet 136 valid for the direction, of
   --  the country of the group unless Q_NEWCOUNTRY (Valid False without
   --  one). Decision: the message's infill information is referred to one
   --  group; each telegram's own packet 136 marks its part (Infill_Packet,
   --  8.4.1.4.4), the packets 136 of a group having one content. 8.4.1.4
   --  and 8.4.1.4.4 are not judged (trackside rules, 9.4.8): of two packets
   --  136 for one direction, in one telegram or in two, the later names
   --  the group, as EVC_Position.Take_Packets for the infill linking
   procedure Infill_Named (Tk : EVC_Position.Taken_T;
                           G  : out Balise_Buffer.Named_T)
     with Global => EVC_Position.State
   is
   begin
      G := (others => <>);
      for J in Tk.First .. Tk.First + Tk.Count - 1 loop
         pragma Loop_Invariant (True);
         for P in 1 .. EVC_Position.Taken_Packet_Count (J) loop
            pragma Loop_Invariant (True);
            if EVC_Position.Taken_Entry (J, P).Kind
                 = ETCS_Catalogue.Track_P136
              and then EVC_Position.Valid_For
                         (EVC_Position.Taken_Entry (J, P).Q_DIR,
                          Tk.Group.Orientation, Tk.T)
            then
               declare
                  pragma Warnings
                    (GNATprove, Off,
                     """R"" is set by ""*"" but not used after*",
                     Reason => "the reader of one packet is not used after");
                  X  : ETCS_Track_Packets.P136.Packet_T;
                  R  : Reader_T;
                  OK : Boolean;
               begin
                  EVC_Position.Open_Taken_Packet (J, P, R);
                  ETCS_Track_Packets.P136.Decode (R, X, OK);
                  if OK and then ETCS_Track_Packets.P136.Valid (X) then
                     G := (Valid => True,
                           Id    => (NID_C  => (if X.Has_NID_C then X.NID_C
                                                else Tk.Group.Id.NID_C),
                                     NID_BG => X.NID_BG));
                  else
                     G := (others => <>);
                  end if;
               end;
            end if;
         end loop;
      end loop;
   end Infill_Named;

   --  8.4.1.3.1, 3.6.2.3.1: the origin of the infill information of the
   --  group message M (the packets after its packet 136): the location
   --  reference of the group Named (the balise group at the next main
   --  signal), placed by the stored linking at its distance from the
   --  group the message's origin is referred to (the SOLR or the infill
   --  group itself), as a relocation by the linking would place it
   --  (3.6.4.2.5 a)); at that group itself when it is Named (a set of the
   --  transition buffer released after the next main signal's group was
   --  passed). EVC_Position relocates it with the other origins when a
   --  group becomes the SOLR, onto the location of the next main signal's
   --  group when that group is passed. The new origin is added to T. I is
   --  0 without a named group, when the linking does not locate the named
   --  group ahead of that reference in the message's sense, or when the
   --  table is full
   --  @req 8.4.1.3.1, 3.8.4.6.4
   procedure Infill_Origin (Named : Balise_Buffer.Named_T;
                            M     : Message_T;
                            T     : in out Origin_Table_T;
                            I     : out EVC_Origins.Count_T)
     with Global => (In_Out => EVC_Origins.State,
                     Input  => EVC_Position.State)
   is
      L    : constant EVC_Linking.Linking_T := EVC_Position.Linking;
      Ref  : Anchor_T;
      S    : Sense_T;
      Base : EVC_Linking.Link_Count_T := 0;
      K    : EVC_Linking.Link_Count_T;
      O    : EVC_Origins.Origin_T;
      D    : Dist_T := 0;
   begin
      I := 0;
      if not Named.Valid or else M.Origin = 0
        or else not EVC_Origins.Is_Used (M.Origin)
      then
         return;
      end if;
      Ref := EVC_Origins.Get (M.Origin).Est.Ref;
      S := EVC_Origins.Get (M.Origin).Est.Sense;
      if EVC_Balise_Groups."/=" (Ref.Id, Named.Id) then
         if not L.Stored or else S /= L.Sense then
            return;
         end if;
         if EVC_Balise_Groups."/=" (Ref.Id, L.Ref_Id) then
            Base := EVC_Linking.Find (L, Ref.Id, 1);
            if Base = 0 then
               return;
            end if;
         end if;
         K := EVC_Linking.Find (L, Named.Id, Base + 1);
         if K = 0 or else EVC_Linking.Repositioning_Between (L, Base, K)
         then
            return;
         end if;
         D := EVC_Linking.Distance (L, K) - EVC_Linking.Distance (L, Base);
      end if;
      EVC_Origins.Allocate (Ref, S, I);
      if I = 0 then
         return;
      end if;
      O := EVC_Origins.Get (I);
      O.Est.D := D;
      O.Min.D := D;
      O.Max.D := D;
      EVC_Origins.Put (I, O);
      T (I) := (Used  => True,
                Sense => S,
                Est   => Advance (Ref.X, S, D),
                Min   => Advance (Ref.X, S, D),
                Max   => Advance (Ref.X, S, D));
   end Infill_Origin;

   --  8.4.1.3.1: the message Infill_M of the infill information of the
   --  group message M of Tk, located from the group Named
   procedure Infill_Message (Tk       : EVC_Position.Taken_T;
                             M        : Message_T;
                             T        : in out Origin_Table_T;
                             Named    : out Balise_Buffer.Named_T;
                             Infill_M : out Message_T)
     with Global => (In_Out => EVC_Origins.State,
                     Input  => EVC_Position.State)
   is
   begin
      Infill_M := M;
      Infill_Named (Tk, Named);
      Infill_Origin (Named, M, T, Infill_M.Origin);
   end Infill_Message;

   --  3.17.2.8.2: the level transition orders of the group message Tk,
   --  taken first (4.8.1.3), take the on-board out of level 2 at once
   --  (an order "now", at null distance or conditional): the RBC's X no
   --  longer governs, the group's own X and order are judged (3.17.2.3,
   --  3.17.2.5, 3.17.2.6) and Ctx_G becomes the context of the X then
   --  operated for the group's other packets, taken after this.
   --  Decision: the level packets are read by the version of their
   --  telegram (EVC_Air_Gap.Decode_41, Decode_46), not by the operated
   --  one, so their evaluation stands; what the new X changes in the
   --  other packets' evaluation is in Ctx_G and in the version rules of
   --  the cycle's later steps (the packet 137 by EVC_Procedures)
   --  @req 3.17.2.8.2
   procedure Leave_Level_2 (Tk       : EVC_Position.Taken_T;
                            Prior    : Prior_T;
                            Mismatch : Boolean;
                            Ctx      : Mode_Context_T;
                            Ctx_G    : in out Mode_Context_T)
     with Global => (In_Out => EVC_System_Version.State,
                     Input  => (EVC_Position.State, EVC_Levels.State))
   is
   begin
      if Prior.Valid
        and then EVC_Modes."=" (Prior.Level, EVC_Modes.L2)
        and then EVC_Levels.Leaves_At_Once (EVC_Modes.L2)
        and then EVC_System_Version.By_RBC
      then
         EVC_System_Version.Release;
         Take_Version_Context (Tk, Mismatch, Ctx, Ctx_G);
      end if;
   end Leave_Level_2;

   --  The EOLM read from the taken group Tk: 3.6.3.1.1 c), the loop's
   --  orientation refers to the group's; the group and its order of
   --  reception, for the reference of the loop's non-infill information
   procedure Complete_EOLM (Tk : EVC_Position.Taken_T)
     with Global => (Input => EOLM_New, In_Out => EOLM_Got)
   is
   begin
      if EOLM_New and then EOLM_Got.Start_At.Origin = Tk.Origin then
         EOLM_Got.Group_Dir := Tk.Group.Orientation;
         EOLM_Got.Group := Tk.Group.Id;
         EOLM_Got.Group_Seq := Tk.Group.Seq;
      end if;
   end Complete_EOLM;

   --  The packets of the kinds that cut and fill a profile store (a
   --  revocation, packet 66, frees its place only after them), and the
   --  mode profiles of EVC_Movement_Authority's store
   function Store_Kind (K : Order_Kind_T) return Boolean is
     (K in K27 | K21 | K51 | K52 | K65 | K71 | K68 | K67 | K69 | K88 | K70
           | K80);

   --  The kind of order of a packet that cuts or fills a profile store,
   --  K41 (no store's) for any other: the counts of a message go over
   --  its packets once, not once per kind
   function Store_Order (P : ETCS_Catalogue.Packet_Kind_T)
                         return Order_Kind_T
   is
     (case P is
         when ETCS_Catalogue.Track_P27 => K27,
         when ETCS_Catalogue.Track_P21 => K21,
         when ETCS_Catalogue.Track_P51 => K51,
         when ETCS_Catalogue.Track_P52 => K52,
         when ETCS_Catalogue.Track_P65 => K65,
         when ETCS_Catalogue.Track_P71 => K71,
         when ETCS_Catalogue.Track_P68 => K68,
         when ETCS_Catalogue.Track_P67 => K67,
         when ETCS_Catalogue.Track_P69 => K69,
         when ETCS_Catalogue.Track_P88 => K88,
         when ETCS_Catalogue.Track_P70 => K70,
         when ETCS_Catalogue.Track_P80 => K80,
         when others                   => K41)
     with Post => Store_Order'Result = K41
                  or else (Store_Kind (Store_Order'Result)
                           and then Kind_Of (Store_Order'Result) = P);

   --  One more packet of the store kind K in the counts D and C
   procedure Count_Packet (K : Order_Kind_T;
                           D : in out EVC_Track_Description.Packets_T;
                           C : in out EVC_Track_Conditions.Packets_T)
   is
      procedure Plus (X : in out Natural) is
      begin
         if X < Natural'Last then
            X := X + 1;
         end if;
      end Plus;
   begin
      case K is
         when K27    => Plus (D.SSP);
         when K21    => Plus (D.Gradients);
         when K51    => Plus (D.ASP);
         when K52    => Plus (D.PBD);
         when K65    => Plus (D.TSR);
         when K71    => Plus (D.Adhesion);
         when K68    => Plus (C.Conditions);
         when K67    => Plus (C.BMM);
         when K69    => Plus (C.Platforms);
         when K88    => Plus (D.LX);
         when K70    => Plus (D.Suit);
         when others => null;
      end case;
   end Count_Packet;

   --  The first count of the mode profiles: the packet 80 in R, decoded
   --  alone, fits the store whatever the message's MA (its profiles
   --  beside every one stored now, the room of an infill MA and the
   --  least; every packet 80 of the message, of either direction or
   --  acceptance, so at least those Judge_Room would count). Fit left
   --  False by a packet that does not decode or fit so: the message is
   --  then judged by the full decode
   procedure Modes_Fit_Alone (R   : in out Reader_T;
                              L   : ETCS_Catalogue.Layout_T;
                              Fit : in out Boolean)
     with No_Inline,
          Global => (Input => EVC_Movement_Authority.State)
   is
      X  : ETCS_Track_Packets.P80.Packet_T;
      OK : Boolean;
   begin
      EVC_Air_Gap.Decode_80 (R, L, X, OK);
      Fit := Fit and then OK
        and then EVC_Movement_Authority.Mode_Profiles_Fit
                   (EVC_Movement_Authority.Mode_Profiles_Of (X), True);
   end Modes_Fit_Alone;

   --  The same of the level crossings' and the route suitability
   --  data's packets (stores of places, not of EVC_Profiles)
   procedure Need_Slot_Packet (K        : Order_Kind_T;
                               R        : in out Reader_T;
                               M        : Message_T;
                               L        : ETCS_Catalogue.Layout_T;
                               With_207 : Boolean;
                               D        : in out EVC_Track_Description.Needs_T)
     with No_Inline
   is
      OK : Boolean;
   begin
      if K = K88 then
         declare
            X : ETCS_Track_Packets.P88.Packet_T;
         begin
            ETCS_Track_Packets.P88.Decode (R, X, OK);
            if OK then
               EVC_Track_Description.Need_LX (X, M, D);
            end if;
         end;
      elsif K = K70 then
         declare
            X : ETCS_Track_Packets.P70.Packet_T;
         begin
            if EVC_Air_Gap.Suitability_X1 (L) then
               EVC_Air_Gap.Decode_70_X1 (R, L, With_207, X, OK);
            else
               EVC_Air_Gap.Decode_70 (R, L, X, OK);
            end if;
            if OK then
               EVC_Track_Description.Need_Suitability (X, M, D);
            end if;
         end;
      end if;
   end Need_Slot_Packet;

   --  What the packet of kind K in R would leave in its store, as its
   --  Take_ would take it (the decoders of Dispatch; a TSR refused by
   --  the filter of 3.11.5.7 counts nothing). No_Inline: the decoded
   --  packet stays out of the frame of Take_Group
   procedure Need_Description_Packet (K         : Order_Kind_T;
                          R         : in out Reader_T;
                          M         : Message_T;
                          T         : Origin_Table_T;
                          A         : EVC_Acceptance.Context_T;
                          Lower     : Boolean;
                          L         : ETCS_Catalogue.Layout_T;
                          With_207  : Boolean;
                          D         : in out EVC_Track_Description.Needs_T)
     with No_Inline,
          Global => (Input => (EVC_Train_Data.State, EVC_Radio_Info.State))
   is
      OK : Boolean;
   begin
      case K is
         when K27 =>
            declare
               X : ETCS_Track_Packets.P27.Packet_T;
            begin
               EVC_Air_Gap.Decode_27
                 (R, L, EVC_Train_Data.Categories.Cant_Deficiency, X, OK);
               if OK then
                  EVC_Track_Description.Need_SSP (X, M, T, D);
               end if;
            end;
         when K21 =>
            declare
               X : ETCS_Track_Packets.P21.Packet_T;
            begin
               ETCS_Track_Packets.P21.Decode (R, X, OK);
               if OK then
                  EVC_Track_Description.Need_Gradients (X, M, T, D);
               end if;
            end;
         when K51 =>
            declare
               X : ETCS_Track_Packets.P51.Packet_T;
            begin
               EVC_Air_Gap.Decode_51 (R, L, X, OK);
               if OK then
                  EVC_Track_Description.Need_ASP
                    (X, M, T, EVC_Train_Data.Categories.Axle_Load, Lower, D);
               end if;
            end;
         when K52 =>
            declare
               X : ETCS_Track_Packets.P52.Packet_T;
            begin
               ETCS_Track_Packets.P52.Decode (R, X, OK);
               if OK then
                  EVC_Track_Description.Need_PBD (X, M, T, D);
               end if;
            end;
         when K65 =>
            declare
               X : ETCS_Track_Packets.P65.Packet_T;
            begin
               ETCS_Track_Packets.P65.Decode (R, X, OK);
               if OK
                 and then not EVC_Acceptance.Revocable_TSR_Rejected
                                (A, EVC_Radio_Info.TSR_Inhibited,
                                 Natural (X.NID_TSR))
               then
                  EVC_Track_Description.Need_TSR (X, M, D);
               end if;
            end;
         when K71 =>
            declare
               X : ETCS_Track_Packets.P71.Packet_T;
            begin
               ETCS_Track_Packets.P71.Decode (R, X, OK);
               if OK then
                  EVC_Track_Description.Need_Adhesion (X, M, T, D);
               end if;
            end;
         when K88 | K70 =>
            Need_Slot_Packet (K, R, M, L, With_207, D);
         when K80 =>
            declare
               X : ETCS_Track_Packets.P80.Packet_T;
            begin
               EVC_Air_Gap.Decode_80 (R, L, X, OK);
               if OK then
                  D.Modes := Natural'Max
                    (D.Modes, EVC_Movement_Authority.Mode_Profiles_Of (X));
               end if;
            end;
         when others =>
            null;
      end case;
   end Need_Description_Packet;

   --  The same of the track conditions' packets
   procedure Need_Condition_Packet
     (K        : Order_Kind_T;
      R        : in out Reader_T;
      M        : Message_T;
      T        : Origin_Table_T;
      L        : ETCS_Catalogue.Layout_T;
      X1       : Boolean;
      With_206 : Boolean;
      C        : in out EVC_Track_Conditions.Needs_T)
     with No_Inline
   is
      OK : Boolean;
   begin
      case K is
         when K68 =>
            declare
               X : ETCS_Track_Packets.P68.Packet_T;
            begin
               EVC_Air_Gap.Decode_68 (R, L, X1, With_206, X, OK);
               if OK then
                  EVC_Track_Conditions.Need_Conditions (X, M, T, C);
               end if;
            end;
         when K67 =>
            declare
               X : ETCS_Track_Packets.P67.Packet_T;
            begin
               ETCS_Track_Packets.P67.Decode (R, X, OK);
               if OK then
                  EVC_Track_Conditions.Need_BMM (X, M, T, C);
               end if;
            end;
         when K69 =>
            declare
               X : ETCS_Track_Packets.P69.Packet_T;
            begin
               ETCS_Track_Packets.P69.Decode (R, X, OK);
               if OK then
                  EVC_Track_Conditions.Need_Platforms (X, M, T, C);
               end if;
            end;
         when others =>
            null;
      end case;
   end Need_Condition_Packet;

   --  What the packet of kind K in R would leave in its store
   procedure Need_Packet (K         : Order_Kind_T;
                          R         : in out Reader_T;
                          M         : Message_T;
                          T         : Origin_Table_T;
                          A         : EVC_Acceptance.Context_T;
                          Lower     : Boolean;
                          L         : ETCS_Catalogue.Layout_T;
                          X1        : Boolean;
                          With_206  : Boolean;
                          With_207  : Boolean;
                          D         : in out EVC_Track_Description.Needs_T;
                          C         : in out EVC_Track_Conditions.Needs_T)
   is
   begin
      if K in K68 | K67 | K69 then
         Need_Condition_Packet (K, R, M, T, L, X1, With_206, C);
      else
         Need_Description_Packet (K, R, M, T, A, Lower, L, With_207, D);
      end if;
   end Need_Packet;

   --  A.3.4.1.3 [1], 3.8.5.1.5: the deletion that a shortened MA of a
   --  message orders, of the information stored before that message:
   --  from the frame position X, the location To, of the messages before
   --  Before (EVC_Movement_Authority.Shortens, Deletion_X); Infill: an
   --  MA of the message is an infill MA (its mode profiles join those
   --  kept, 3.12.4.3.1)
   type Deletion_T is record
      Due    : Boolean := False;
      X      : Dist_T := 0;
      To     : Location_T := (others => <>);
      Before : Natural := 0;
      Infill : Boolean := False;
   end record;

   --  The room of the profile stores for a message: as counted, only
   --  after the deletion of its shortened MA (3.8.5.1.5), none
   type Room_T is (Room_Fits, Room_After_Deletion, Room_None);

   --  The MA of the packet P (12 or 15, read by R) of the message M as
   --  Take_MA_Packet decodes it with the context A: Del its deletion when
   --  Accept_MA would judge it a shortening (a packet 12 accepted by the
   --  MA's row of 4.8.3; a packet 15 judged by its message's filters
   --  before). No_Inline: the MA decoded lives in this frame only
   procedure Need_MA (P   : ETCS_Catalogue.Packet_Kind_T;
                      R   : in out Reader_T;
                      M   : Message_T;
                      T   : Origin_Table_T;
                      A   : EVC_Acceptance.Context_T;
                      Del : in out Deletion_T)
     with No_Inline,
          Global => (Input => EVC_Movement_Authority.State)
   is
      procedure Judge (X : EVC_Movement_Authority.MA_T) is
         Infill : constant Boolean :=
           Del.Infill or else (X.Present and then A.Infill);
      begin
         if X.Present and then EVC_Movement_Authority.Shortens (X, T) then
            Del := (Due    => True,
                    X      => EVC_Movement_Authority.Deletion_X (X, T),
                    To     => EVC_Movement_Authority.SvL_Location (X),
                    Before => X.Msg,
                    Infill => Infill);
         end if;
         Del.Infill := Infill;
      end Judge;

      OK : Boolean;
   begin
      if ETCS_Catalogue."=" (P, ETCS_Catalogue.Track_P12) then
         declare
            X : ETCS_Track_Packets.P12.Packet_T;
         begin
            ETCS_Track_Packets.P12.Decode (R, X, OK);
            if OK and then EVC_Acceptance.Accepted
                             (EVC_Acceptance.Movement_Authority, A)
            then
               Judge (EVC_Movement_Authority.From_Packet (X, M));
            end if;
         end;
      else
         declare
            X : ETCS_Track_Packets.P15.Packet_T;
         begin
            ETCS_Track_Packets.P15.Decode (R, X, OK);
            if OK then
               Judge (EVC_Movement_Authority.From_Packet (To_P12 (X), M));
            end if;
         end;
      end if;
   end Need_MA;

   --  The room of the stores for the needs D and C of the message Msg;
   --  when it has none and carries a shortening Del, counted again after
   --  its deletion (3.8.5.1.5: the deletion applies to what was stored
   --  before the message, before any replacement): D and C cut there
   --  (Need_Deletion), the second count on the same pair. Its mode
   --  profiles (D.Modes) fit the store of EVC_Movement_Authority or the
   --  message has no room, before and after the deletion (decision: the
   --  profiles kept at an infill are counted before the deletion, the
   --  restrictive side)
   --  @req 3.8.5.1.5, 3.12.4.3
   procedure Judge_Room (D    : in out EVC_Track_Description.Needs_T;
                         C    : in out EVC_Track_Conditions.Needs_T;
                         T    : Origin_Table_T;
                         Msg  : Natural;
                         Del  : Deletion_T;
                         Room : out Room_T)
     with Global => (Input => (EVC_Track_Description.State,
                               EVC_Track_Conditions.State,
                               EVC_Movement_Authority.State))
   is
   begin
      if not EVC_Movement_Authority.Mode_Profiles_Fit (D.Modes, Del.Infill)
      then
         Room := Room_None;
      elsif EVC_Track_Description.Fits (D, T, Msg)
        and then EVC_Track_Conditions.Fits (C, T, Msg)
      then
         Room := Room_Fits;
      elsif Del.Due then
         EVC_Track_Description.Need_Deletion (D, Del.X);
         EVC_Track_Conditions.Need_Deletion (C, Del.X);
         Room := (if EVC_Track_Description.Fits (D, T, Msg)
                    and then EVC_Track_Conditions.Fits (C, T, Msg)
                  then Room_After_Deletion else Room_None);
      else
         Room := Room_None;
      end if;
   end Judge_Room;
   pragma Warnings
     (GNATprove, Off,
      """*"" is set by ""Judge_Room"" but not used after the call",
      Reason => "the needs are counted again in place by its second count");

   --  The message Msg of the room Room: none, recorded (Change_No_Room,
   --  byte 4 Detail), with a shortening Del noted too (Note_Shortening);
   --  only after the deletion, the deletion Del run before any of its
   --  packets is taken (3.8.5.1.5)
   procedure Act_On_Room (T      : Origin_Table_T;
                          Msg    : Natural;
                          Room   : Room_T;
                          Del    : Deletion_T;
                          Detail : Natural)
   is
   begin
      if Room = Room_None then
         Record_Event (Info_Group, Change_No_Room, Detail);
         if Del.Due then
            Note_Shortening (Msg);
         end if;
      elsif Room = Room_After_Deletion then
         Delete_Stored (T, Del.X, Del.To, Del.Before);
      end if;
   end Act_On_Room;

   --  The message Msg taken after the deletion of its shortened MA ran
   --  first (Room) with that MA not stored (Accepted False): noted
   procedure Note_Unstored (Room : Room_T; Accepted : Boolean; Msg : Natural)
   is
   begin
      if Room = Room_After_Deletion and then not Accepted then
         Note_Shortening (Msg);
      end if;
   end Note_Unstored;

   --  The first count of the message of the taken group Tk: every store
   --  packet of it has room whatever it brings (no decode but of the
   --  packets 80, Modes_Fit_Alone)
   procedure Group_Room_Undecoded (Tk : EVC_Position.Taken_T;
                                   Fit : out Boolean)
   is
      DK : EVC_Track_Description.Packets_T;
      CK : EVC_Track_Conditions.Packets_T;
   begin
      Fit := True;
      for J in Tk.First .. Tk.First + Tk.Count - 1 loop
         pragma Loop_Invariant (True);
         for P in 1 .. EVC_Position.Taken_Packet_Count (J) loop
            pragma Loop_Invariant (True);
            declare
               E : constant ETCS_Packet_Index.Entry_T :=
                 EVC_Position.Taken_Entry (J, P);
               K : constant Order_Kind_T := Store_Order (E.Kind);
               R : Reader_T;
            begin
               Count_Packet (K, DK, CK);
               if K = K80 and then Fit then
                  EVC_Position.Open_Taken_Packet (J, P, R);
                  Modes_Fit_Alone (R, E.Layout, Fit);
               end if;
            end;
         end loop;
      end loop;
      Fit := Fit and then EVC_Track_Description.Room_For (DK)
        and then EVC_Track_Conditions.Room_For (CK);
   end Group_Room_Undecoded;

   --  The message of the taken group Tk leaves room in every profile
   --  store: its packets that Take_Group would give a store (valid for
   --  the direction, accepted by the filters of 4.8 with the context
   --  Ctx and not kept in the transition buffer), counted after its own
   --  cuts and replacements (EVC_Profiles.Need_T). The context is the
   --  group's before Take_Version_Context, which may change the X
   --  operated and with it the rule of the ASP's categories (6.6.2.1.4):
   --  when a telegram of another X or a packet 2 may change it, the
   --  lower categories are counted too (the larger count, a message
   --  never taken beyond the room counted). Without room, its MA
   --  accepted by the same filters is judged (Need_MA): Room as
   --  Judge_Room, acted on (Act_On_Room)
   procedure Group_Room (Tk       : EVC_Position.Taken_T;
                         M        : Message_T;
                         Infill_M : Message_T;
                         T        : Origin_Table_T;
                         Ctx      : Mode_Context_T;
                         Has_41   : Boolean;
                         Prior    : Prior_T;
                         Room     : out Room_T)
   is
      D     : EVC_Track_Description.Needs_T;
      C     : EVC_Track_Conditions.Needs_T;
      Lower : Boolean := Ctx.ASP_Lower_Categories;
      Del   : Deletion_T;
      Fit   : Boolean;
   begin
      Group_Room_Undecoded (Tk, Fit);
      if Fit then
         Room := Room_Fits;
         return;
      end if;
      for J in Tk.First .. Tk.First + Tk.Count - 1 loop
         pragma Loop_Invariant (True);
         if EVC_System_Version.Major (EVC_Position.Taken_Version (J))
              /= EVC_System_Version.Operated
           or else (for some P in 1 .. EVC_Position.Taken_Packet_Count (J)
                      => EVC_Position.Taken_Entry (J, P).Kind
                           = ETCS_Catalogue.Track_P2)
         then
            Lower := True;
         end if;
      end loop;
      for J in Tk.First .. Tk.First + Tk.Count - 1 loop
         pragma Loop_Invariant (True);
         for P in 1 .. EVC_Position.Taken_Packet_Count (J) loop
            pragma Loop_Invariant (True);
            declare
               E : constant ETCS_Packet_Index.Entry_T :=
                 EVC_Position.Taken_Entry (J, P);
               MA : constant Boolean :=
                 ETCS_Catalogue."=" (E.Kind, ETCS_Catalogue.Track_P12);
               K  : constant Order_Kind_T :=
                 (if MA then K12 else Store_Order (E.Kind));
            begin
               if (MA or else Store_Kind (K))
                 and then EVC_Position.Valid_For
                            (E.Q_DIR, Tk.Group.Orientation, Tk.T)
               then
                  declare
                     Inf : constant Boolean := Infill_Packet (J, P, Tk);
                     A   : constant EVC_Acceptance.Context_T :=
                       Message_Acceptance (Info_Of (K), Ctx,
                                           Tk.Group.Linked, Has_41, Prior,
                                           Inf);
                     R   : Reader_T;
                  begin
                     if not EVC_Acceptance.Stored (Info_Of (K), A)
                       and then EVC_Acceptance.Accepted (Info_Of (K), A)
                     then
                        EVC_Position.Open_Taken_Packet (J, P, R);
                        if MA then
                           Need_MA (E.Kind, R,
                                    (if Inf then Infill_M else M), T, A,
                                    Del);
                        else
                           Need_Packet
                             (K, R, (if Inf then Infill_M else M), T, A,
                              Lower, E.Layout,
                              EVC_Position.Taken_Version (J) in 16 .. 17,
                              K = K68 and then Taken_Has
                                (J, ETCS_Catalogue.Track_P206_V1_0),
                              K = K70 and then Taken_Has
                                (J, ETCS_Catalogue.Track_P207_V1_0),
                              D, C);
                        end if;
                     end if;
                  end;
               end if;
            end;
         end loop;
      end loop;
      Judge_Room (D, C, T, M.Msg, Del, Room);
      Act_On_Room (T, M.Msg, Room, Del, 0);
   end Group_Room;

   --  4.8.3 [11]: a level transition order (packet 41) in the message of
   --  the group G of the position's last Update
   procedure Find_41 (G : Positive; Has_41 : out Boolean)
     with Global => (Input => EVC_Position.State),
          Pre    => G <= EVC_Position.Taken_Count
   is
      Tk : constant EVC_Position.Taken_T := EVC_Position.Taken (G);
   begin
      Has_41 := False;
      for J in Tk.First .. Tk.First + Tk.Count - 1 loop
         for P in 1 .. EVC_Position.Taken_Packet_Count (J) loop
            if EVC_Position.Taken_Entry (J, P).Kind
                 = ETCS_Catalogue.Track_P41
            then
               Has_41 := True;
            end if;
         end loop;
      end loop;
   end Find_41;

   --  Group G of the position's last Update, as message number Msg_Count
   --  (No_Inline: GCC inlines a subprogram called once, and the decoded
   --  packets of the parts below, up to 6 KB, would stay in the frame of
   --  Evaluate while the snapshot is built and the PBD computed)
   procedure Take_Group (G      : Positive;
                         T      : in out Origin_Table_T;
                         Train  : Train_Frame_T;
                         Ctx    : Mode_Context_T;
                         Now_Ms : Unsigned_64)
     with No_Inline,
          Global => (In_Out => (EVC_Track_Description.State,
                                EVC_Movement_Authority.State,
                                EVC_Track_Conditions.State,
                                EVC_Text_Messages.State,
                                EVC_National_Values.State,
                                EVC_Levels.State, EVC_Sessions.State,
                                EVC_LS_Display.State,
                                Events, Event_N, Cut, Short_Refused, Msg_Count,
                                Balise_Buffer.State, TAF_L2_New,
                                TAF_L2_Loc, EOLM_New, EOLM_Got,
                                EVC_System_Version.State,
                                EVC_VBC.State, EVC_Origins.State,
                                Refused_G, Refused_Id, Refused_Lk),
                     Output => Group_Country,
                     Input  => (EVC_Position.State, EVC_Train_Data.State,
                                EVC_Radio_Info.State)),
          Pre => G <= EVC_Position.Taken_Count
   is
      Tk          : constant EVC_Position.Taken_T := EVC_Position.Taken (G);
      M           : Message_T;
      --  8.4.1.3.1: the message of its infill information
      Infill_M    : Message_T;
      --  3.6.2.3.1: the group its infill information is referred to
      Named       : Balise_Buffer.Named_T;
      Reverted    : Boolean;
      Listed      : Boolean;
      MA_Accepted : Boolean := False;
      --  4.8.5.1: the group's set of the transition buffer is opened
      Set_Open    : Boolean := False;
      --  4.8.3 [11]: a level transition order in the message
      Has_41      : Boolean;
      --  4.8.1.3.1: the level before the orders of the message
      Prior       : constant Prior_T :=
        (Valid => EVC_Levels.Valid, Level => EVC_Levels.Level);
      --  the context of the group's packets (Take_Version_Context)
      Ctx_G       : Mode_Context_T;
      Room        : Room_T;
   begin
      Find_41 (G, Has_41);
      if Msg_Count < Natural'Last - 1 then
         Msg_Count := Msg_Count + 1;
      end if;
      M := (Origin   => Tk.Origin,
            Sense    => Tk.S,
            Msg      => Msg_Count,
            Start_Ms => Tk.Start_Ms);
      Infill_Message (Tk, M, T, Named, Infill_M);
      Group_Country := Tk.Group.Id.NID_C;
      --  3.16.1.1, 3.16.1.4: refused as a whole when a store has no
      --  room for what it brings, its packets not taken (Group_Refused),
      --  a shortened MA in it noted (Shortening_Refused); 3.8.5.1.5: the
      --  room counted after the deletion of a shortened MA, which then
      --  runs first
      Group_Room (Tk, M, Infill_M, T, Ctx, Has_41, Prior, Room);
      if Room = Room_None then
         Refused_G := True;
         Refused_Id := Tk.Group.Id;
         Refused_Lk := Tk.Group.Linked;
         return;
      end if;
      --  3.17.3.4.1: an immediate set of the message first
      Immediate_Set_Lists (Tk, Tk.Group.Id.NID_C, Listed);
      --  3.18.2.4, 3.18.2.10
      EVC_National_Values.Check_Country (Tk.Group.Id.NID_C, Reverted);
      if Reverted then
         Record_Event (Info_National_Values, Change_Defaults, 0);
      end if;
      --  3.15.9.5 d), the Virtual Balise Cover orders
      Take_VBC_Orders (Tk);
      --  3.17.2.6: no mismatch when that set lists the group's country
      Take_Version_Context (Tk, Reverted and then not Listed, Ctx, Ctx_G);
      if Tk.Origin = 0 then
         Record_Event (Info_Group, Change_No_Origin, 0);
      end if;
      for K in Order_Kind_T loop
         for J in Tk.First .. Tk.First + Tk.Count - 1 loop
            for P in 1 .. EVC_Position.Taken_Packet_Count (J) loop
               declare
                  E : constant ETCS_Packet_Index.Entry_T :=
                    EVC_Position.Taken_Entry (J, P);
               begin
                  if E.Kind = Kind_Of (K)
                    and then EVC_Position.Valid_For
                               (E.Q_DIR, Tk.Group.Orientation, Tk.T)
                    --  3.8.5.2.2: only at the group linking announced
                    and then (K /= K16 or else Tk.Repositioning)
                  then
                     --  3.8.4.6.4, 3.6.2.3.1: the next main signal's
                     --  group not located by the linking, the infill
                     --  message has no origin (0). Decision: its location
                     --  based information is not kept, the MA or any
                     --  other, as for a group without an origin; the
                     --  filters of 4.8 judge it still
                     if Infill_Packet (J, P, Tk) then
                        Take_Packet (K, J, P, Infill_M, T, Train,
                                     MA_Accepted, Ctx_G, Tk.Group.Linked,
                                     Has_41, Now_Ms, Set_Open, Prior, True,
                                     M.Origin);
                     else
                        Take_Packet (K, J, P, M, T, Train, MA_Accepted,
                                     Ctx_G, Tk.Group.Linked, Has_41, Now_Ms,
                                     Set_Open, Prior, False, M.Origin);
                     end if;
                  end if;
               end;
            end loop;
         end loop;
         if K = K46 then
            Leave_Level_2 (Tk, Prior, Reverted and then not Listed, Ctx,
                           Ctx_G);
         end if;
      end loop;
      Complete_EOLM (Tk);
      Keep_Unit_Packets (Tk, M, Ctx_G, Has_41, Set_Open, Named);
      Note_Unstored (Room, MA_Accepted, M.Msg);
   end Take_Group;

   procedure Take_Group_Message (G      : Positive;
                                 T      : in out Origin_Table_T;
                                 Train  : Train_Frame_T;
                                 Ctx    : Mode_Context_T;
                                 Now_Ms : Unsigned_64)
   is
      Was : constant Cut_T := Cut;
   begin
      Cut.Due := False;
      Take_Group (G, T, Train, Ctx, Now_Ms);
      --  3.8.5.1.5: an RBC transition order of the group's message
      EVC_Sessions.Rank_Order (EVC_Position.Taken (G).Rank);
      if Cut.Due then
         Cut.Rank := EVC_Position.Taken (G).Rank;
      else
         Cut := Was;
      end if;
   end Take_Group_Message;

   --  The groups of the position's last Update, in their order
   procedure Take_Groups (T      : in out Origin_Table_T;
                          Train  : Train_Frame_T;
                          Ctx    : Mode_Context_T;
                          Now_Ms : Unsigned_64)
   is
   begin
      Refused_G := False;
      for G in 1 .. EVC_Position.Taken_Count loop
         pragma Loop_Invariant (True);
         Take_Group_Message (G, T, Train, Ctx, Now_Ms);
      end loop;
   end Take_Groups;

   --  The set S holds a packet of the layout L
   function Set_Has (S : Positive; L : ETCS_Catalogue.Layout_T)
                     return Boolean
   is (for some P in 1 .. Balise_Buffer.Info (S).Count =>
         ETCS_Catalogue."=" (Balise_Buffer.Layout (S, P), L))
     with Pre => S <= Balise_Buffer.Count;

   --  The set S of the balise transition buffer leaves room in every
   --  profile store: its packets that Take_Balise_Set would give a store
   --  (accepted with the context A_Own, or A_Infill for its infill
   --  packets located by Infill_M), counted as Group_Room counts
   procedure Set_Room (S        : Positive;
                       T        : Origin_Table_T;
                       M_Own    : Message_T;
                       Infill_M : Message_T;
                       A_Own    : EVC_Acceptance.Context_T;
                       A_Infill : EVC_Acceptance.Context_T;
                       Lower    : Boolean;
                       X1       : Boolean;
                       With_206 : Boolean;
                       With_207 : Boolean;
                       Room     : out Room_T)
     with Pre => S <= Balise_Buffer.Count
   is
      D   : EVC_Track_Description.Needs_T;
      C   : EVC_Track_Conditions.Needs_T;
      DK  : EVC_Track_Description.Packets_T;
      CK  : EVC_Track_Conditions.Packets_T;
      Del : Deletion_T;
      Fit : Boolean := True;
   begin
      --  room for every store packet of the set: no decode but of the
      --  packets 80
      for P in 1 .. Balise_Buffer.Info (S).Count loop
         pragma Loop_Invariant (True);
         declare
            K : constant Order_Kind_T :=
              Store_Order (Balise_Buffer.Kind (S, P));
            R : Reader_T;
         begin
            Count_Packet (K, DK, CK);
            if K = K80 and then Fit then
               Balise_Buffer.Open (S, P, R);
               Modes_Fit_Alone (R, Balise_Buffer.Layout (S, P), Fit);
            end if;
         end;
      end loop;
      if Fit and then EVC_Track_Description.Room_For (DK)
        and then EVC_Track_Conditions.Room_For (CK)
      then
         Room := Room_Fits;
         return;
      end if;
      for P in 1 .. Balise_Buffer.Info (S).Count loop
         pragma Loop_Invariant (True);
         declare
            MA  : constant Boolean :=
              ETCS_Catalogue."=" (Balise_Buffer.Kind (S, P),
                                  ETCS_Catalogue.Track_P12);
            K   : constant Order_Kind_T :=
              (if MA then K12 else Store_Order (Balise_Buffer.Kind (S, P)));
            Inf : constant Boolean := Balise_Buffer.Infill (S, P);
            A   : constant EVC_Acceptance.Context_T :=
              (if Inf then A_Infill else A_Own);
            R   : Reader_T;
         begin
            if (MA or else Store_Kind (K))
              and then EVC_Acceptance.Accepted (Info_Of (K), A)
            then
               Balise_Buffer.Open (S, P, R);
               if MA then
                  Need_MA (ETCS_Catalogue.Track_P12, R,
                           (if Inf then Infill_M else M_Own), T, A, Del);
               else
                  Need_Packet (K, R, (if Inf then Infill_M else M_Own), T,
                               A, Lower, Balise_Buffer.Layout (S, P), X1,
                               K = K68 and then With_206,
                               K = K70 and then With_207, D, C);
               end if;
            end if;
         end;
      end loop;
      Judge_Room (D, C, T, M_Own.Msg, Del, Room);
      Act_On_Room (T, M_Own.Msg, Room, Del, 2);
   end Set_Room;

   --  4.8.5.6 b): the set S of the balise transition
   --  buffer judged like a new group message in the level now, its
   --  packets taken in the order of Take_Group; its infill packets
   --  (Balise_Buffer.Infill) by the Infill sub-rows of 4.8.3 and located
   --  from the next main signal's group (8.4.1.3.1, Infill_Origin, the
   --  new origin added to T). Decision: that group is placed by the
   --  linking stored at the release, not at the reception: the linking
   --  of level 1 the same buffer kept is taken first (EVC_Core.Stored.
   --  Release_Unit_Packets), and in level 2 the linking stored at the
   --  reception is the RBC's or none. The only path of a
   --  released balise packet: the hook of 4.4.19.1.4.2 c) (the LSSMA
   --  toggle order, packet 180, stored here starts its timer at the
   --  transition) is a branch of this loop for its kind
   --  @req 4.4.19.1.4.2 c), 4.8.5.6
   procedure Take_Balise_Set (S      : Positive;
                              T      : in out Origin_Table_T;
                              Train  : Train_Frame_T;
                              Ctx    : Mode_Context_T;
                              Now_Ms : Unsigned_64;
                              Fits   : out Boolean)
     with Global => (In_Out => (EVC_Track_Description.State,
                                EVC_Movement_Authority.State,
                                EVC_Track_Conditions.State,
                                EVC_Text_Messages.State,
                                EVC_National_Values.State,
                                EVC_Levels.State, EVC_Sessions.State,
                                EVC_LS_Display.State,
                                Events, Event_N, Cut, Short_Refused, Msg_Count,
                                TAF_L2_New, TAF_L2_Loc, EOLM_New, EOLM_Got,
                                EVC_Origins.State, Refused_Id),
                     Input  => (EVC_Train_Data.State, Balise_Buffer.State,
                                EVC_Radio_Info.State,
                                Group_Country, EVC_Position.State)),
          Pre => S <= Balise_Buffer.Count
   is
      I           : constant Balise_Buffer.Set_Info_T :=
        Balise_Buffer.Info (S);
      Named       : constant Balise_Buffer.Named_T := Balise_Buffer.Named (S);
      A_Own       : constant EVC_Acceptance.Context_T :=
        Acceptance (Ctx, I.Linked, I.Has_41);
      A_Infill    : constant EVC_Acceptance.Context_T :=
        Acceptance (Ctx, I.Linked, I.Has_41, Infill => True);
      A           : EVC_Acceptance.Context_T;
      M_Own       : Message_T;
      Infill_M    : Message_T;
      M           : Message_T;
      R           : Reader_T;
      MA_Accepted : Boolean := False;
      Network     : EVC_Air_Gap.Network_Context_T;
      --  6.6.3.2.3 [9], [13]: a packet 206, 239 of X = 1 in the group's
      --  message
      With_239    : constant Boolean :=
        Set_Has (S, ETCS_Catalogue.Track_P239_V1_0);
      With_206    : constant Boolean :=
        Set_Has (S, ETCS_Catalogue.Track_P206_V1_0);
      With_207    : constant Boolean :=
        Set_Has (S, ETCS_Catalogue.Track_P207_V1_0);
      Room        : Room_T;
   begin
      Set_Network_Type (S, Network);
      if Msg_Count < Natural'Last - 1 then
         Msg_Count := Msg_Count + 1;
      end if;
      M_Own := (Origin   => I.Origin,
                Sense    => I.Sense,
                Msg      => Msg_Count,
                Start_Ms => I.Start_Ms);
      Infill_M := M_Own;
      Infill_Origin (Named, M_Own, T, Infill_M.Origin);
      --  3.16.1.1, 3.16.1.4: refused as a whole when a store has no room
      --  for what it brings, as the group's message would have been, a
      --  shortened MA in it noted; 3.8.5.1.5: the room counted after the
      --  deletion of a shortened MA, which then runs first
      Set_Room (S, T, M_Own, Infill_M, A_Own, A_Infill,
                Ctx.ASP_Lower_Categories, I.X1, With_206, With_207, Room);
      Fits := Room /= Room_None;
      if not Fits then
         Refused_Id := I.Group;
         return;
      end if;
      for K in Order_Kind_T loop
         pragma Loop_Invariant (True);
         for P in 1 .. I.Count loop
            pragma Loop_Invariant (True);
            if Balise_Buffer.Kind (S, P) = Kind_Of (K) then
               if Balise_Buffer.Infill (S, P) then
                  A := A_Infill;
                  M := Infill_M;
               else
                  A := A_Own;
                  M := M_Own;
               end if;
               if EVC_Acceptance.Accepted (Info_Of (K), A)
                 or else (K = K12
                          and then EVC_Acceptance.Accepted
                                     (EVC_Acceptance.Signalling_Speed, A))
               then
                  Balise_Buffer.Open (S, P, R);
                  if K = K180 then
                     --  4.4.19.1.4.2 c): the timer from the release
                     Take_LS_Packet (K, R, M, T, Train, Now_Ms, True, A,
                                     Now_Ms);
                  else
                     Dispatch (K, R, M, T, Train, A, MA_Accepted, Ctx,
                               Now_Ms,
                               Layout   => Balise_Buffer.Layout (S, P),
                               Network  => Network,
                               With_239 => With_239,
                               X1       => I.X1,
                               With_206 => With_206,
                               With_207 => With_207);
                  end if;
               elsif K /= K80 then
                  Record_Event (Info_Group, Change_Filtered, NID_Of (K));
               end if;
            end if;
         end loop;
      end loop;
      --  the set named for the reaction to a shortened MA left unstored
      --  (Release_Balise_Set)
      Note_Unstored (Room, MA_Accepted, M_Own.Msg);
      Refused_Id := (if Short_Refused then I.Group else Refused_Id);
   end Take_Balise_Set;

   --  The radio message I of the cycle (EVC_Radio_Info), as
   --  message number Msg_Count: its packets valid for the train
   --  (3.6.3.1.3, the directions of EVC_Position.Radio_Origin) in the
   --  order of Order_Kind_T, referred to its origin (the LRBG it names,
   --  3.6.2.2.2 c). The filters of 4.8 for radio information are the
   --  session half's verdict on the message (EVC_Sessions.Take_Message):
   --  every packet of a message passed is taken, but an MA after an
   --  accepted emergency stop (3.10.2.4: Slot.MA_Allowed False) is
   --  rejected. Radio_MA: an MA of it accepted.
   --  3.8.6.1 b): the proposed shortened MA of the radio
   --  message I (message 9, packet 15 valid for the train) to Proposal,
   --  for the supervision of the cycle; nothing of it is stored (its
   --  packets are taken when the request is granted, 3.8.6.1 b)
   --  @req 3.7.2.3, 3.8.6.1 b)
   procedure Take_Proposal (I     : EVC_Radio_Info.Index_T;
                            T     : Origin_Table_T;
                            M     : Message_T;
                            Train : Train_Frame_T)
     with Global => (Input  => (EVC_Radio_Info.State,
                                EVC_Track_Description.State),
                     In_Out => (Proposal, Proposal_Origin, Proposal_Cover)),
          Pre => I <= EVC_Radio_Info.Count
   is
      pragma Warnings
        (GNATprove, Off, """R"" is set by ""Decode"" but not used after*",
         Reason => "the reader of one packet is not used after it");
      Sl : constant EVC_Radio_Info.Slot_T := EVC_Radio_Info.Slot (I);
      R  : Reader_T;
      X  : ETCS_Track_Packets.P15.Packet_T;
      OK : Boolean;
   begin
      for P in 1 .. EVC_Radio_Info.Packet_Count (I) loop
         pragma Loop_Invariant (True);
         declare
            E : constant ETCS_Packet_Index.Entry_T :=
              EVC_Radio_Info.Packet_Entry (I, P);
         begin
            if E.Kind = ETCS_Catalogue.Track_P15
              and then EVC_Position.Valid_For (E.Q_DIR, Sl.G, Sl.T)
              and then Sl.Origin /= 0
            then
               EVC_Radio_Info.Open_Packet (I, P, R);
               ETCS_Track_Packets.P15.Decode (R, X, OK);
               if OK then
                  EVC_Movement_Authority.Authority_Of
                    (EVC_Movement_Authority.From_Packet (To_P12 (X), M),
                     T, 0, Proposal);
                  Proposal_Origin := Sl.Origin;
                  --  3.7.2.3, 3.7.2.3.1: the
                  --  proposal is an MA: not accepted unless the SSP and
                  --  gradients cover it from the estimated front end to
                  --  its SvL; message 9 brings neither (8.4.4.4.1: only
                  --  packets 49, 80), so the stored ones decide. Not
                  --  covered: not taken, and no decision of 3.8.6.1 b)
                  --  (EVC_Radio_Authority.Judge_Shortening; SUBSET-076
                  --  4080407_01 step 109: the stored SSP ends before the
                  --  proposed LOA)
                  Proposal_Cover := Proposal.Present and then Train.Valid
                    and then EVC_Track_Description.Covered
                               (T, Sl.S, Train.Est_Front, Proposal.SvL);
                  if not Proposal_Cover then
                     Proposal := (others => <>);
                  end if;
               end if;
            end if;
         end;
      end loop;
   end Take_Proposal;

   --  3.10.2.2: the conditional emergency stop of the radio
   --  message I: rejected when the min safe front end has passed its
   --  stop location (a), also without a position or a known location
   --  reference; else accepted, the EOA and SvL by the stop location (b,
   --  EVC_Movement_Authority.Conditional_Stop) and the deletions beyond
   --  the new SvL (A.3.4.1.2 a)
   --  @req 3.10.2.2, 3.10.2.2 a), 4.8.5.7
   procedure Take_Stop (I     : EVC_Radio_Info.Index_T;
                        T     : Origin_Table_T;
                        Train : Train_Frame_T)
     with Global => (Input  => EVC_Radio_Info.State,
                     In_Out => (EVC_Track_Description.State,
                                EVC_Movement_Authority.State,
                                EVC_Track_Conditions.State,
                                EVC_Text_Messages.State,
                                EVC_National_Values.State,
                                Events, Event_N, Cut, Stop_Q)),
          Pre => I <= EVC_Radio_Info.Count
   is
      Sl      : constant EVC_Radio_Info.Slot_T := EVC_Radio_Info.Slot (I);
      Stop    : constant Location_T :=
        (Origin => Sl.Origin, Offset => Sl.Stop_D);
      Updated : Boolean;
      O       : EVC_Movement_Authority.Outcome_T;
   begin
      if Sl.Origin = 0 or else not Train.Valid
        or else A (Train.Sense, Train.Min_Front)
                > A (Train.Sense, Frame (T, Stop, Estimated_Item))
      then
         Stop_Q (I) := 3;
         return;
      end if;
      EVC_Movement_Authority.Conditional_Stop (T, Stop, Updated, O);
      Apply (T, O);
      Stop_Q (I) := (if Updated then 0 else 1);
   end Take_Stop;

   --  Packet 49 of the radio message I whose MA was accepted: the list of
   --  balise groups for the SH area the order of its mode profile comes
   --  with (7.4.2.12; the country of the LRBG unless an item gives
   --  another)
   --  @req 4.4.8.1.1 b)
   procedure Take_Radio_SH_List (I : EVC_Radio_Info.Index_T)
     with Global => (Input  => (EVC_Radio_Info.State, EVC_Position.State),
                     In_Out => (Radio_SH, Radio_SH_N, Radio_SH_Ids)),
          Pre => I <= EVC_Radio_Info.Count
   is
      pragma Warnings
        (GNATprove, Off, """R"" is set by ""Decode"" but not used after*",
         Reason => "the reader of one packet is not used after it");
      Sl : constant EVC_Radio_Info.Slot_T := EVC_Radio_Info.Slot (I);
      R  : Reader_T;
      X  : ETCS_Track_Packets.P49.Packet_T;
      OK : Boolean;
      C  : NID_C_T;
   begin
      for P in 1 .. EVC_Radio_Info.Packet_Count (I) loop
         pragma Loop_Invariant (True);
         if EVC_Radio_Info.Packet_Entry (I, P).Kind
              = ETCS_Catalogue.Track_P49
           and then EVC_Position.Valid_For
                      (EVC_Radio_Info.Packet_Entry (I, P).Q_DIR, Sl.G, Sl.T)
         then
            EVC_Radio_Info.Open_Packet (I, P, R);
            ETCS_Track_Packets.P49.Decode (R, X, OK);
            if OK then
               C := EVC_Position.LRBG.Id.NID_C;
               Radio_SH := True;
               Radio_SH_N := 0;
               Radio_SH_Ids := (others => (others => <>));
               for J in 1 .. Natural (X.N_ITER) loop
                  pragma Loop_Invariant (Radio_SH_N <= J - 1);
                  if X.Q_NEWCOUNTRY_List (J).Q_NEWCOUNTRY = 1 then
                     C := X.Q_NEWCOUNTRY_List (J).NID_C;
                  end if;
                  Radio_SH_N := Radio_SH_N + 1;
                  Radio_SH_Ids (Radio_SH_N) :=
                    (NID_C  => C,
                     NID_BG => X.Q_NEWCOUNTRY_List (J).NID_BG);
               end loop;
            end if;
         end if;
      end loop;
   end Take_Radio_SH_List;

   --  4.8.3, From RBC: a packet of a radio message on a row R [2] not
   --  taken outside level 2 (EVC_Radio_Acceptance.Packet_Filter):
   --  rejected, or stored (4.8.5.1: its message is a set of information
   --  in the transition buffer, EVC_Radio_Authority.Keep_Level_2_Part,
   --  taken at the release); Order: a level transition order in the
   --  same message. Then 4.8.3 [3] and [17] for the packet alone, in the
   --  context of its message Sl (EVC_Radio_Acceptance.Packet_Rejected).
   --  The packet 180 of an RIU is on the rows "From RBC: No" (LS_Way)
   function Radio_Not_Taken (P     : ETCS_Catalogue.Packet_Kind_T;
                             A     : EVC_Acceptance.Context_T;
                             Order : Boolean;
                             Sl    : EVC_Radio_Info.Slot_T) return Boolean
   is (not (ETCS_Catalogue."=" (P, ETCS_Catalogue.Track_P180)
            and then Sl.From_RIU)
       and then
       (EVC_Radio_Acceptance."/="
         (EVC_Radio_Acceptance.Packet_Filter
            (P, A.Level_Valid, A.Level,
             L2_Announced     =>
               EVC_Levels.Announced
               and then EVC_Modes."=" (EVC_Levels.Announced_Level,
                                       EVC_Modes.L2),
             Order_In_Message => Order),
          EVC_Radio_Acceptance.Accepted)
       or else EVC_Radio_Acceptance.Packet_Rejected
                 (P, Sl.Train_Data_Unacked, Sl.Consist_Unacked)))
     with Global => EVC_Levels.State;

   --  4.8.3 for the packet 180 of a radio message of the slot Sl in the
   --  context A. From an RIU (4.8.3.1.1, From RBC: No, as a balise
   --  group's): taken in level 1, else rejected. From an RBC: rejected
   --  from the Accepting RBC (4.8.2.1 c) exception 2), held outside
   --  level 2 ([2], Hold_LS_Packet), else taken by its row
   type LS_Way_T is (LS_Filtered, LS_Held, LS_Taken);
   function LS_Way (Sl : EVC_Radio_Info.Slot_T;
                    A  : EVC_Acceptance.Context_T) return LS_Way_T
   is (if Sl.From_RIU
       then (if A.Level_Valid and then EVC_Modes."=" (A.Level, EVC_Modes.L1)
             then LS_Taken else LS_Filtered)
       elsif Sl.From_Accepting then LS_Filtered
       elsif A.Level_Valid and then EVC_Modes."=" (A.Level, EVC_Modes.L2)
       then LS_Taken
       else LS_Held);

   --  8.4.1.3.1: packet P of the radio message I is infill information, a
   --  packet 136 coming before it (the message 37 of a radio infill unit,
   --  8.7.15: the only radio message with a packet 136, 8.4.4.4.1)
   function Radio_Infill_Packet (I : EVC_Radio_Info.Index_T; P : Positive)
     return Boolean
   is (for some Q in 1 .. P - 1 =>
         EVC_Radio_Info.Packet_Entry (I, Q).Kind = ETCS_Catalogue.Track_P136)
     with Global => EVC_Radio_Info.State,
          Pre    => I <= EVC_Radio_Info.Count
                    and then P <= EVC_Radio_Info.Packet_Count (I);

   --  3.9.3.14, 3.8.4.6.3, 3.6.2.3.1: the origin O of the infill
   --  information of the radio message I (the packets after its packet
   --  136 valid for the direction), the next main signal's group the
   --  packet names (of the country of the message's LRBG unless
   --  Q_NEWCOUNTRY) placed by the stored linking from the LRBG, as for an
   --  infill balise group (Infill_Origin); added to T. O is 0 without a
   --  packet 136, when the linking does not locate the named group, and
   --  when that group is no longer ahead among the linked groups not yet
   --  read or missed (3.9.3.15: the new infill information related to it
   --  is ignored once it is read or missed)
   --  @req 3.9.3.14, 3.9.3.15
   procedure Radio_Infill_Origin (I : EVC_Radio_Info.Index_T;
                                  T : in out Origin_Table_T;
                                  O : out EVC_Origins.Count_T)
     with No_Inline,
          Global => (In_Out => EVC_Origins.State,
                     Input  => (EVC_Position.State, EVC_Radio_Info.State)),
          Pre    => I <= EVC_Radio_Info.Count
   is
      Sl    : constant EVC_Radio_Info.Slot_T := EVC_Radio_Info.Slot (I);
      L     : constant EVC_Linking.Linking_T := EVC_Position.Linking;
      Named : Balise_Buffer.Named_T := (others => <>);
   begin
      O := 0;
      if Sl.Origin = 0 or else not EVC_Origins.Is_Used (Sl.Origin) then
         return;
      end if;
      for P in 1 .. EVC_Radio_Info.Packet_Count (I) loop
         pragma Loop_Invariant (True);
         if EVC_Radio_Info.Packet_Entry (I, P).Kind
              = ETCS_Catalogue.Track_P136
           and then EVC_Position.Valid_For
                      (EVC_Radio_Info.Packet_Entry (I, P).Q_DIR, Sl.G, Sl.T)
         then
            declare
               pragma Warnings
                 (GNATprove, Off,
                  """R"" is set by ""*"" but not used after*",
                  Reason => "the reader of one packet is not used after");
               X  : ETCS_Track_Packets.P136.Packet_T;
               R  : Reader_T;
               OK : Boolean;
            begin
               EVC_Radio_Info.Open_Packet (I, P, R);
               ETCS_Track_Packets.P136.Decode (R, X, OK);
               if OK and then ETCS_Track_Packets.P136.Valid (X) then
                  Named :=
                    (Valid => True,
                     Id    => (NID_C  =>
                                 (if X.Has_NID_C then X.NID_C
                                  else EVC_Origins.Get (Sl.Origin)
                                         .Est.Ref.Id.NID_C),
                               NID_BG => X.NID_BG));
               end if;
            end;
         end if;
      end loop;
      if Named.Valid and then L.Stored
        and then EVC_Linking.Find (L, Named.Id, L.Expected) /= 0
      then
         Infill_Origin (Named,
                        (Origin   => Sl.Origin, Sense => Sl.S, Msg => 0,
                         Start_Ms => Sl.Start_Ms),
                        T, O);
      end if;
   end Radio_Infill_Origin;

   --  @req 3.8.5.1, 3.10.2.4, 4.8.2.1 c)
   --  @req 4.8.3.1.1 Table-footnote [3], 4.8.3.1.1 Table-footnote [17]
   --  @req 4.8.3.1.1 Table-footnote [5]
   --  The radio message I leaves room in every profile store: its
   --  packets that Take_Radio would give a store (Group_Room), or of
   --  its radio infill area information those Take_Radio_Infill would
   --  (Infill); without room its MA (packet 15, or the infill MA of
   --  packet 12) is judged: Room and Del as Judge_Room
   procedure Radio_Need (I      : EVC_Radio_Info.Index_T;
                         M      : Message_T;
                         T      : Origin_Table_T;
                         A      : EVC_Acceptance.Context_T;
                         Order  : Boolean;
                         Lower  : Boolean;
                         P206   : Boolean;
                         P207   : Boolean;
                         Infill : Boolean;
                         Room   : out Room_T;
                         Del    : out Deletion_T)
     with Global => (Input => (EVC_Train_Data.State,
                               EVC_Radio_Info.State, EVC_Levels.State,
                               EVC_Track_Description.State,
                               EVC_Track_Conditions.State,
                               EVC_Movement_Authority.State)),
          Pre => I <= EVC_Radio_Info.Count
   is
      Sl : constant EVC_Radio_Info.Slot_T := EVC_Radio_Info.Slot (I);
      D  : EVC_Track_Description.Needs_T;
      C  : EVC_Track_Conditions.Needs_T;
      DK : EVC_Track_Description.Packets_T;
      CK : EVC_Track_Conditions.Packets_T;
      Fit : Boolean := True;
   begin
      Del := (others => <>);
      --  room for every store packet of the message: no decode but of
      --  the packets 80
      for P in 1 .. EVC_Radio_Info.Packet_Count (I) loop
         pragma Loop_Invariant (True);
         declare
            E : constant ETCS_Packet_Index.Entry_T :=
              EVC_Radio_Info.Packet_Entry (I, P);
            K : constant Order_Kind_T := Store_Order (E.Kind);
            R : Reader_T;
         begin
            Count_Packet (K, DK, CK);
            if K = K80 and then Fit then
               EVC_Radio_Info.Open_Packet (I, P, R);
               Modes_Fit_Alone (R, E.Layout, Fit);
            end if;
         end;
      end loop;
      if Fit and then EVC_Track_Description.Room_For (DK)
        and then EVC_Track_Conditions.Room_For (CK)
      then
         Room := Room_Fits;
         return;
      end if;
      for P in 1 .. EVC_Radio_Info.Packet_Count (I) loop
         pragma Loop_Invariant (True);
         declare
            E  : constant ETCS_Packet_Index.Entry_T :=
              EVC_Radio_Info.Packet_Entry (I, P);
            MA : constant Boolean :=
              E.Kind in ETCS_Catalogue.Track_P15
              or else (Infill and then E.Kind in ETCS_Catalogue.Track_P12);
            K  : constant Order_Kind_T := Store_Order (E.Kind);
            R  : Reader_T;
         begin
            if (MA or else Store_Kind (K))
              and then EVC_Position.Valid_For (E.Q_DIR, Sl.G, Sl.T)
              and then (if Infill then Radio_Infill_Packet (I, P)
                        else not (Sl.Level_2_Part
                                  and then not EVC_Radio_Acceptance
                                                 .Level_2_Row (E.Kind))
                             and then not Radio_Not_Taken
                                            (E.Kind, A, Order, Sl))
            then
               EVC_Radio_Info.Open_Packet (I, P, R);
               if MA then
                  Need_MA (E.Kind, R, M, T, A, Del);
               else
                  Need_Packet (K, R, M, T, A, Lower, E.Layout,
                               Sl.X1_Sender, K = K68 and then P206,
                               K = K70 and then P207, D, C);
               end if;
            end if;
         end;
      end loop;
      Judge_Room (D, C, T, M.Msg, Del, Room);
   end Radio_Need;

   --  3.16.1.1, 3.16.1.4, 3.16.3.1.1.2: the radio message I is refused
   --  as a whole when a store has no room for what it brings (Radio_Need,
   --  with the message number Take_Radio gives it): not taken, the RBC
   --  informed (Radio_Refused), a shortened MA in it noted
   --  (Shortening_Refused); 3.8.5.1.5: the room counted after the
   --  deletion of a shortened MA, which then runs here, first (Room
   --  Room_After_Deletion); a request to shorten the MA and a
   --  conditional emergency stop carry no profile. Infill: the message of
   --  a radio infill unit (packet 136) located at the origin O, refused
   --  the same way (an RIU is not informed)
   procedure Radio_Room (I      : EVC_Radio_Info.Index_T;
                         T      : Origin_Table_T;
                         Ctx    : Mode_Context_T;
                         Infill : Boolean;
                         O      : EVC_Origins.Count_T;
                         Room   : out Room_T)
     with Pre => I <= EVC_Radio_Info.Count
   is
      Del   : Deletion_T;
      Sl    : constant EVC_Radio_Info.Slot_T := EVC_Radio_Info.Slot (I);
      M     : constant Message_T :=
        (Origin   => (if Infill then O else Sl.Origin), Sense => Sl.S,
         Msg      => (if Msg_Count < Natural'Last - 1 then Msg_Count + 1
                      else Msg_Count),
         Start_Ms => Sl.Start_Ms);
      Order : constant Boolean :=
        (for some P in 1 .. EVC_Radio_Info.Packet_Count (I) =>
           EVC_Radio_Info.Packet_Entry (I, P).Kind
             in ETCS_Catalogue.Track_P41 | ETCS_Catalogue.Track_P46);
   begin
      if not Infill
        and then Sl.Action in EVC_Radio_Info.Shortening
                            | EVC_Radio_Info.Conditional_Stop
      then
         Room := Room_Fits;
         return;
      end if;
      Radio_Need (I, M, T, Acceptance (Ctx, True, False, Infill => Infill),
                  Order, Ctx.ASP_Lower_Categories, Radio_Old (I).P206,
                  Radio_Old (I).P207, Infill, Room, Del);
      if Room = Room_None then
         Refused_M (I) := (Refused   => True,
                           Accepting => Sl.From_Accepting,
                           RIU       => Sl.From_RIU,
                           Stamp     => Sl.Stamp);
      end if;
      Act_On_Room (T, M.Msg, Room, Del, 1);
   end Radio_Room;

   procedure Take_Radio (I      : EVC_Radio_Info.Index_T;
                         T      : Origin_Table_T;
                         Train  : Train_Frame_T;
                         Ctx    : Mode_Context_T;
                         Now_Ms : Unsigned_64)
     with No_Inline,
          Global => (In_Out => (EVC_Track_Description.State,
                                EVC_Movement_Authority.State,
                                EVC_Track_Conditions.State,
                                EVC_Text_Messages.State,
                                EVC_National_Values.State,
                                EVC_Levels.State, EVC_Sessions.State,
                                EVC_LS_Display.State,
                                Events, Event_N, Cut, Short_Refused,
                                Msg_Count, Radio_MA,
                                Proposal, Proposal_Origin, Proposal_Cover,
                                Stop_Q, MA_Q, TAF_L2_New, TAF_L2_Loc,
                                EOLM_New, EOLM_Got, Radio_SH, Radio_SH_N,
                                Radio_SH_Ids),
                      Input  => (EVC_Radio_Info.State, EVC_Train_Data.State,
                                EVC_Position.State, Group_Country)),
          Pre => I <= EVC_Radio_Info.Count
   is
      pragma Warnings
        (GNATprove, Off, """R"" is set by ""Dispatch"" but not used after*",
         Reason => "the reader of one packet is not used after it");
      Sl          : constant EVC_Radio_Info.Slot_T := EVC_Radio_Info.Slot (I);
      M           : Message_T;
      MA_Accepted : Boolean := False;
      R           : Reader_T;
      A           : constant EVC_Acceptance.Context_T :=
        Acceptance (Ctx, True, False);
      --  4.8.1.3.1: a level transition order in the same message
      Order       : constant Boolean :=
        (for some P in 1 .. EVC_Radio_Info.Packet_Count (I) =>
           EVC_Radio_Info.Packet_Entry (I, P).Kind
             in ETCS_Catalogue.Track_P41 | ETCS_Catalogue.Track_P46);
      Network     : EVC_Air_Gap.Network_Context_T;
      Old         : constant Old_Present_T := Radio_Old (I);
   begin
      Radio_Network_Type (I, Network);
      if Msg_Count < Natural'Last - 1 then
         Msg_Count := Msg_Count + 1;
      end if;
      M := (Origin => Sl.Origin, Sense => Sl.S, Msg => Msg_Count,
            Start_Ms => Sl.Start_Ms);
      if Sl.Origin = 0 then
         Record_Event (Info_Group, Change_No_Origin, 0);
      end if;
      if Sl.Action = EVC_Radio_Info.Shortening then
         Take_Proposal (I, T, M, Train);
         return;
      end if;
      if Sl.Action = EVC_Radio_Info.Conditional_Stop then
         Take_Stop (I, T, Train);
         return;
      end if;

      for K in Order_Kind_T loop
         for P in 1 .. EVC_Radio_Info.Packet_Count (I) loop
            declare
               E : constant ETCS_Packet_Index.Entry_T :=
                 EVC_Radio_Info.Packet_Entry (I, P);
            begin
               if E.Kind = Kind_Of (K)
                 and then EVC_Position.Valid_For (E.Q_DIR, Sl.G, Sl.T)
               then
                  if Sl.Level_2_Part
                    and then not EVC_Radio_Acceptance.Level_2_Row (E.Kind)
                  then
                     --  4.8.5.2.1: taken at the reception of the message
                     null;
                  elsif K = K15 and then not Sl.MA_Allowed then
                     Record_Event (Info_MA, Change_Rejected, M.Msg);
                  elsif (K = K131 and then Sl.From_Accepting)
                    or else (K = K180 and then LS_Way (Sl, A) = LS_Filtered)
                  then
                     --  4.8.2.1 c) exception 2 (the RBC
                     --  transition order); the packet 180 by LS_Way
                     Record_Event (Info_Group, Change_Filtered, NID_Of (K));
                  elsif K = K180 and then LS_Way (Sl, A) = LS_Held then
                     --  4.8.3 [2]
                     EVC_Radio_Info.Open_Packet (I, P, R);
                     Hold_LS_Packet (R);
                  elsif Radio_Not_Taken (E.Kind, A, Order, Sl) then
                     --  4.8.3, From RBC: R [2] outside level 2 (Stored:
                     --  the set kept in the transition buffer, 4.8.5.1);
                     --  [3], [17]: the packet rejected; the other packets
                     --  of its message judged by their rows
                     Record_Event (Info_Group, Change_Filtered, NID_Of (K));
                  elsif K /= K12 then
                     EVC_Radio_Info.Open_Packet (I, P, R);
                     --  not from a balise, not inhibited; 4.8.3 [5]: the
                     --  emergency stops of 3.10.2.4 (MA_Allowed), on the
                     --  rows From RBC only (an RIU's is From RBC No,
                     --  4.8.3.1.1, without [5])
                     Dispatch (K, R, M, T, Train, A, MA_Accepted, Ctx,
                               Now_Ms, False, False, E.Layout, Network,
                               Old.P239, Sl.X1_Sender, Old.P206, Old.P207,
                               Stopped => not Sl.MA_Allowed
                                          and then not Sl.From_RIU);
                  end if;
               end if;
            end;
         end loop;
      end loop;
      if MA_Accepted then
         Radio_MA := True;
         MA_Q (I) := True;
         Take_Radio_SH_List (I);
      end if;
   end Take_Radio;

   --  3.9.3.14, 3.8.4.6.5 c), 8.4.1.3.1: the message 37 of a radio
   --  infill unit in slot I, its packets after the packet 136 (all its
   --  others, 8.7.15) judged by the Infill sub-rows of 4.8.3 (4.8.3.1.1:
   --  the information of an RIU is on the rows "From RBC: No") and of
   --  4.8.4 (4.8.4.1.1), placed from the next main signal's group (the
   --  origin O, Radio_Infill_Origin), the timers of the infill MA started
   --  at the time stamp (the slot's Start_Ms). Without O (3.8.4.6.4,
   --  3.9.3.15) nothing is taken. The infill MA is level 1 information
   --  (3.9.3.9): not the radio MA of Radio_MA_Accepted
   --  @req 3.8.4.6.5 c), 3.9.3.9, 3.9.3.14, 3.12.4.3.1 c)
   procedure Take_Radio_Infill (I      : EVC_Radio_Info.Index_T;
                                T      : Origin_Table_T;
                                Train  : Train_Frame_T;
                                Ctx    : Mode_Context_T;
                                Now_Ms : Unsigned_64;
                                O      : EVC_Origins.Count_T;
                                First  : Boolean)
     with No_Inline,
          Pre => I <= EVC_Radio_Info.Count
   is
      pragma Warnings
        (GNATprove, Off, """R"" is set by ""Dispatch"" but not used after*",
         Reason => "the reader of one packet is not used after it");
      Sl          : constant EVC_Radio_Info.Slot_T := EVC_Radio_Info.Slot (I);
      M           : Message_T;
      MA_Accepted : Boolean := False;
      R           : Reader_T;
      A           : constant EVC_Acceptance.Context_T :=
        Acceptance (Ctx, True, False, Infill => True);
      Network     : EVC_Air_Gap.Network_Context_T;
      Old         : constant Old_Present_T := Radio_Old (I);
   begin
      if Msg_Count < Natural'Last - 1 then
         Msg_Count := Msg_Count + 1;
      end if;
      M := (Origin => O, Sense => Sl.S, Msg => Msg_Count,
            Start_Ms => Sl.Start_Ms);
      if O = 0 then
         Record_Event (Info_MA, Change_Rejected, M.Msg);
         return;
      end if;
      Radio_Network_Type (I, Network);
      for K in Order_Kind_T loop
         pragma Loop_Invariant (True);
         for P in 1 .. EVC_Radio_Info.Packet_Count (I) loop
            pragma Loop_Invariant (True);
            if EVC_Radio_Info.Packet_Entry (I, P).Kind = Kind_Of (K)
              and then EVC_Position.Valid_For
                         (EVC_Radio_Info.Packet_Entry (I, P).Q_DIR,
                          Sl.G, Sl.T)
              and then Radio_Infill_Packet (I, P)
            then
               EVC_Radio_Info.Open_Packet (I, P, R);
               Dispatch (K, R, M, T, Train, A, MA_Accepted, Ctx, Now_Ms,
                         False, False,
                         EVC_Radio_Info.Packet_Entry (I, P).Layout, Network,
                         Old.P239, Sl.X1_Sender, Old.P206, Old.P207);
            end if;
         end loop;
      end loop;
      --  3.12.4.3.1 c): with the mode profiles of the infill MA ignored,
      --  its list of balise groups for the SH area is ignored too
      if MA_Accepted
        and then not EVC_Movement_Authority.Infill_Profiles_Ignored
      then
         Take_Radio_SH_List (I);
      end if;
      --  First: its deletion ran first, its MA not stored (Store_MA)
      Note_Unstored ((if First then Room_After_Deletion else Room_Fits),
                     MA_Accepted, M.Msg);
   end Take_Radio_Infill;

   --  The radio message I of the cycle: a message 37 of a radio infill
   --  unit by Take_Radio_Infill, its origin added to T; any other by
   --  Take_Radio; a deletion it asks is I's (Take_Radio_Cut)
   procedure Take_Radio_Message (I      : EVC_Radio_Info.Index_T;
                                 T      : in out Origin_Table_T;
                                 Train  : Train_Frame_T;
                                 Ctx    : Mode_Context_T;
                                 Now_Ms : Unsigned_64)
     with Pre => I <= EVC_Radio_Info.Count
   is
      O    : EVC_Origins.Count_T;
      Was  : constant Cut_T := Cut;
      Room : Room_T;
   begin
      Cut.Due := False;
      MA_Q (I) := False;
      if (for some P in 1 .. EVC_Radio_Info.Packet_Count (I) =>
            EVC_Radio_Info.Packet_Entry (I, P).Kind
              = ETCS_Catalogue.Track_P136)
      then
         Radio_Infill_Origin (I, T, O);
         Radio_Room (I, T, Ctx, True, O, Room);
         if Room /= Room_None then
            Take_Radio_Infill (I, T, Train, Ctx, Now_Ms, O,
                               Room = Room_After_Deletion);
         end if;
      else
         Radio_Room (I, T, Ctx, False, 0, Room);
         if Room /= Room_None then
            Take_Radio (I, T, Train, Ctx, Now_Ms);
            Note_Unstored (Room, MA_Q (I), Msg_Count);
         end if;
      end if;
      Take_Radio_Cut (I, Was);
   end Take_Radio_Message;

   --  The radio messages of the cycle, each by Take_Radio_Message but the
   --  one Ignore_Radio_Message named, whose MA is not accepted
   procedure Take_Radio_Messages (T      : in out Origin_Table_T;
                                  Train  : Train_Frame_T;
                                  Ctx    : Mode_Context_T;
                                  Now_Ms : Unsigned_64)
   is
   begin
      --  the refusals of this cycle's messages only: the RBC is informed
      --  once per message refused (3.16.3.1.1.2)
      Refused_M := (others => (others => <>));
      Radio_MA := False;
      Radio_SH := False;
      Radio_SH_N := 0;
      Proposal := (others => <>);
      Proposal_Origin := 0;
      Proposal_Cover := True;
      Stop_Q := (others => 4);
      for I in 1 .. EVC_Radio_Info.Count loop
         pragma Loop_Invariant (True);
         if I = Ignored then
            MA_Q (I) := False;
         else
            Take_Radio_Message (I, T, Train, Ctx, Now_Ms);
         end if;
      end loop;
      Ignored := 0;
   end Take_Radio_Messages;

   function Turned_MA_Accepted (I     : EVC_Radio_Info.Index_T;
                                Front : Dist_T) return Boolean
   is
      Sl     : constant EVC_Radio_Info.Slot_T := EVC_Radio_Info.Slot (I);
      T      : constant Origin_Table_T := Origin_Table;
      M      : constant Message_T :=
        (Origin => Sl.Origin, Sense => Sl.S, Msg => 0,
         Start_Ms => Sl.Start_Ms);
      A      : constant EVC_Acceptance.Context_T :=
        Acceptance ((others => <>), True, False);
      Order  : constant Boolean :=
        (for some P in 1 .. EVC_Radio_Info.Packet_Count (I) =>
           EVC_Radio_Info.Packet_Entry (I, P).Kind
             in ETCS_Catalogue.Track_P41 | ETCS_Catalogue.Track_P46);
      R      : Reader_T;
      OK     : Boolean;
      Has_MA : Boolean := False;
      SvL    : Dist_T := 0;
      SSP_E  : EVC_Track_Description.Extent_T;
      Grad_E : EVC_Track_Description.Extent_T;
   begin
      if Sl.Origin = 0 or else not Sl.MA_Allowed or else Sl.Level_2_Part
        or else Sl.Action /= EVC_Radio_Info.Packets
        or else not Train_Frame.Valid
      then
         return False;
      end if;
      for P in 1 .. EVC_Radio_Info.Packet_Count (I) loop
         pragma Loop_Invariant (True);
         declare
            E : constant ETCS_Packet_Index.Entry_T :=
              EVC_Radio_Info.Packet_Entry (I, P);
         begin
            if EVC_Position.Valid_For (E.Q_DIR, Sl.G, Sl.T)
              and then E.Kind in ETCS_Catalogue.Track_P15
                               | ETCS_Catalogue.Track_P21
                               | ETCS_Catalogue.Track_P27
              and then not Radio_Not_Taken (E.Kind, A, Order, Sl)
            then
               EVC_Radio_Info.Open_Packet (I, P, R);
               case E.Kind is
                  when ETCS_Catalogue.Track_P15 =>
                     declare
                        X : ETCS_Track_Packets.P15.Packet_T;
                     begin
                        ETCS_Track_Packets.P15.Decode (R, X, OK);
                        if OK then
                           declare
                              MA : constant EVC_Movement_Authority.MA_T :=
                                EVC_Movement_Authority.From_Packet
                                  (To_P12 (X), M);
                           begin
                              Has_MA := MA.Present and then MA.Sense = Sl.S;
                              SvL := Frame
                                (T, EVC_Movement_Authority.SvL_Location (MA),
                                 Estimated_Item);
                           end;
                        end if;
                     end;
                  when ETCS_Catalogue.Track_P27 =>
                     declare
                        X : ETCS_Track_Packets.P27.Packet_T;
                     begin
                        EVC_Air_Gap.Decode_27
                          (R, E.Layout,
                           EVC_Train_Data.Categories.Cant_Deficiency, X, OK);
                        if OK then
                           SSP_E := EVC_Track_Description.SSP_Extent (X);
                        end if;
                     end;
                  when others =>
                     declare
                        X : ETCS_Track_Packets.P21.Packet_T;
                     begin
                        ETCS_Track_Packets.P21.Decode (R, X, OK);
                        if OK then
                           Grad_E :=
                             EVC_Track_Description.Gradient_Extent (X);
                        end if;
                     end;
               end case;
            end if;
         end;
      end loop;
      return Has_MA
        and then EVC_Track_Description.Extent_Covers (SSP_E, M, T, Front, SvL)
        and then EVC_Track_Description.Extent_Covers
                   (Grad_E, M, T, Front, SvL);
   end Turned_MA_Accepted;

   procedure Ignore_Radio_Message (I : EVC_Radio_Info.Index_T) is
   begin
      Ignored := I;
   end Ignore_Radio_Message;

   --  The part of a loop message a packet is in (3.4.5.2.3)

   --  8.4.1.3.1: packet P of the held loop message is infill information,
   --  a packet 136 valid for the train coming before it (G: the loop's
   --  orientation, Tr: the train's)
   function Loop_Infill_Packet (P : Positive; G, Tr : Direction_T)
     return Boolean
   is (for some Q in 1 .. P - 1 =>
         EVC_Received.Loop_Packet (Q).Kind = ETCS_Catalogue.Track_P136
         and then EVC_Position.Valid_For
                    (EVC_Received.Loop_Packet (Q).Q_DIR, G, Tr))
     with Global => EVC_Received.Store,
          Pre    => P <= EVC_Received.Loop_Packet_Count;

   --  The held loop message has a packet of kind K
   function Loop_Has (K : ETCS_Catalogue.Packet_Kind_T) return Boolean
   is (for some Q in 1 .. EVC_Received.Loop_Packet_Count =>
         EVC_Received.Loop_Packet (Q).Kind = K)
     with Global => EVC_Received.Store;

   --  The held loop message has a packet of the layout Lay
   function Loop_Has_Layout (Lay : ETCS_Catalogue.Layout_T) return Boolean
   is (for some Q in 1 .. EVC_Received.Loop_Packet_Count =>
         ETCS_Catalogue."=" (EVC_Received.Loop_Packet (Q).Layout, Lay))
     with Global => EVC_Received.Store;

   --  3.6.2.3.1, 3.8.4.6.3, 3.6.3.1.1 c): the origin O of the infill
   --  information of the held loop message (the packets after its packet
   --  136 valid for the loop's orientation G and the train's Tr): the
   --  next main signal's group the 136 names (of the country of the loop
   --  message's header unless Q_NEWCOUNTRY) placed by the stored linking
   --  from the LRBG, as for an infill balise group (Infill_Origin); S
   --  the sense of its distances; added to T. O is 0 without such a
   --  packet 136, when the linking does not locate the named group
   --  (3.8.4.6.4), and when that group is no longer ahead among the
   --  linked groups not yet read or missed (3.9.2.11: new infill
   --  information from the loop is ignored once it is read or missed).
   --  Base: the origin of the LRBG the message is referred to, Name the
   --  group the 136 names (for a set of the transition buffer)
   --  @req 3.9.2.11
   procedure Loop_Infill_Origin (G, Tr : Direction_T;
                                 T      : in out Origin_Table_T;
                                 O      : out EVC_Origins.Count_T;
                                 S      : out Sense_T;
                                 Base   : out EVC_Origins.Count_T;
                                 Name   : out Balise_Buffer.Named_T)
     with No_Inline,
          Global => (In_Out => EVC_Origins.State,
                     Input  => (EVC_Position.State, EVC_Odometry.State,
                                EVC_Received.Store))
   is
      L      : constant EVC_Linking.Linking_T := EVC_Position.Linking;
      Named  : Balise_Buffer.Named_T := (others => <>);
      Ref    : EVC_Origins.Count_T;
      pragma Warnings
        (GNATprove, Off, """Ref_*"" is set by ""Radio_Origin"" but not used*",
         Reason => "the orientations of the LRBG: the loop's are used");
      Ref_G  : Direction_T;
      Ref_T  : Direction_T;
   begin
      O := 0;
      S := Plus;
      Base := 0;
      Name := (others => <>);
      for P in 1 .. EVC_Received.Loop_Packet_Count loop
         pragma Loop_Invariant (True);
         if EVC_Received.Loop_Packet (P).Kind = ETCS_Catalogue.Track_P136
           and then EVC_Position.Valid_For
                      (EVC_Received.Loop_Packet (P).Q_DIR, G, Tr)
         then
            declare
               pragma Warnings
                 (GNATprove, Off,
                  """R"" is set by ""*"" but not used after*",
                  Reason => "the reader of one packet is not used after");
               X  : ETCS_Track_Packets.P136.Packet_T;
               R  : Reader_T;
               OK : Boolean;
            begin
               EVC_Received.Open_Loop_Packet (P, R);
               ETCS_Track_Packets.P136.Decode (R, X, OK);
               if OK and then ETCS_Track_Packets.P136.Valid (X) then
                  Named :=
                    (Valid => True,
                     Id    => (NID_C  =>
                                 (if X.Has_NID_C then X.NID_C
                                  else EVC_Received.Loop_Header.NID_C),
                               NID_BG => X.NID_BG));
               end if;
            end;
         end if;
      end loop;
      if not Named.Valid or else not L.Stored
        or else EVC_Linking.Find (L, Named.Id, L.Expected) = 0
      then
         return;
      end if;
      EVC_Position.Radio_Origin (EVC_Position.LRBG.Id, False, 0, Ref,
                                 Ref_G, Ref_T, S);
      if Ref /= 0 then
         Infill_Origin (Named,
                        (Origin => Ref, Sense => S, Msg => 0, Start_Ms => 0),
                        T, O);
      end if;
      if O /= 0 then
         Base := Ref;
         Name := Named;
      end if;
   end Loop_Infill_Origin;

   --  3.4.5.2.3 a), 3.6.3.1.1 c): the origin O of the non-infill
   --  information of the held loop message (the packets before its
   --  packet 136, or all without one) and S the sense of its distances.
   --  Decision (the user's): SUBSET-026 gives the orientation of loop
   --  information (3.6.3.1.1 c), 3.6.2.3.1.2, 8.4.1.3.2) and no location
   --  reference for what is not infill (3.6.2.1.1 balise, 3.6.2.2.1
   --  radio, 3.6.2.3.1 infill); it is referred to the location reference
   --  of the group that gave the stored EOLM, with the loop's orientation
   --  (the loop area is measured from that group, 3.4.5.1.5, the loop's
   --  orientation refers to it, 3.4.5.1.3; SUBSET-044 5.2.1: the location
   --  references of a train are given by the EOLMs), whatever group is
   --  the LRBG at the reception. O is the EOLM's own reference, kept and
   --  relocated to the SOLR with it (3.6.4.2.5); after a change of the
   --  train orientation its distances run the other way, and O is then
   --  the group's reference found as for a radio message naming it
   --  (Radio_Origin: the LRBG, the SOLR or one of the last LRBGs); 0 when
   --  it is neither (not taken)
   procedure Loop_Other_Origin (O : out EVC_Origins.Count_T;
                                S : out Sense_T)
     with No_Inline,
          Global => (In_Out => EVC_Origins.State,
                     Input  => (EVC_Position.State, EVC_Odometry.State,
                                EVC_Loop.State))
   is
      E : constant EVC_Loop.EOLM_T := EVC_Loop.Current;
      pragma Warnings
        (GNATprove, Off, """Ref_*"" is set by ""Radio_Origin"" but not used*",
         Reason => "the orientations of the group: the loop's are used");
      Ref_G : Direction_T;
      Ref_T : Direction_T;
   begin
      O := 0;
      S := Plus;
      if not EVC_Loop.Stored then
         return;
      elsif E.Start_At.Origin /= 0
        and then EVC_Origins.Is_Used (E.Start_At.Origin)
        and then E.Sense = EVC_Position.Orientation
      then
         O := E.Start_At.Origin;
         S := E.Sense;
      elsif E.Group_Seq /= 0 then
         EVC_Position.Radio_Origin (E.Group, False, 0, O, Ref_G, Ref_T, S);
      end if;
   end Loop_Other_Origin;

   --  4.8.3 [1]: the non-infill information of the held loop message
   --  may be kept in the one set of the transition buffer its message
   --  opens: the set is referred to Base, the LRBG at the reception,
   --  when the message has an infill part (0 otherwise), and the
   --  non-infill information to the group that gave the EOLM; one set
   --  holds one reference, so both parts share it only when that group
   --  is the LRBG (otherwise the non-infill part is not kept: a gap)
   function Loop_Other_Held (Base : EVC_Origins.Count_T) return Boolean is
     (Base = 0
      or else (EVC_Loop.Stored and then EVC_Position.LRBG.Valid
               and then EVC_Balise_Groups."="
                          (EVC_Position.LRBG.Id, EVC_Loop.Current.Group)
               and then EVC_Position.LRBG.Seq = EVC_Loop.Current.Group_Seq))
     with Global => (EVC_Position.State, EVC_Loop.State);

   --  4.8.3 [1], 4.8.5.1: the packet P of kind K of the held loop message
   --  kept in the message's set of the transition buffer (opened by the
   --  first, Set_Open), as a group's: the set referred to Base, the LRBG
   --  the message is referred to, with the sense S, the time of the
   --  reception Now_Ms, the group Name its 136 names; Infill: the packet
   --  is infill information. Released and judged like a group's set at
   --  the transition (Take_Balise_Set: its infill from the named group;
   --  an infill linking by EVC_Position.Take_Released_Infill_Linking)
   --  @req 4.8.3.1.1 Table-footnote [1]
   procedure Keep_Loop_Packet (K        : ETCS_Catalogue.Packet_Kind_T;
                               P        : Positive;
                               Infill   : Boolean;
                               Set_Open : in out Boolean;
                               Base     : EVC_Origins.Count_T;
                               S        : Sense_T;
                               Name     : Balise_Buffer.Named_T;
                               Now_Ms   : Unsigned_64)
     with Global => (In_Out => Balise_Buffer.State,
                     Input  => (EVC_Received.Store, EVC_Position.State,
                                EVC_Levels.State)),
          Pre => P <= EVC_Received.Loop_Packet_Count
   is
      pragma Warnings
        (GNATprove, Off, """R"" is set by ""*"" but not used after*",
         Reason => "the reader of one packet is not used after it");
      R : Reader_T;
   begin
      if not Set_Open then
         Balise_Buffer.New_Set
           ((Origin    => Base,
             Sense     => S,
             Start_Ms  => Now_Ms,
             Linked    => True,
             Has_41    => False,
             Count     => 0,
             Group     => EVC_Position.LRBG.Id,
             For_Level => EVC_Levels.Announced_Level,
             X1        => EVC_Received.Loop_Header.M_VERSION in 16 .. 17));
         if Name.Valid then
            Balise_Buffer.Set_Named (Name);
         end if;
         Set_Open := True;
      end if;
      EVC_Received.Open_Loop_Packet (P, R);
      if Infill then
         Balise_Buffer.Add_Infill_Packet
           (K, R, EVC_Received.Loop_Packet (P).Layout);
      else
         Balise_Buffer.Add_Packet
           (K, R, EVC_Received.Loop_Packet (P).Layout);
      end if;
   end Keep_Loop_Packet;

   --  The packet P of kind K of the held loop message: its infill or
   --  non-infill information judged by the sub-rows of 4.8.3 its context
   --  A names (4.8.3.1.1: the information of a loop is on the rows "From
   --  RBC: No") and by 4.8.4 (4.8.4.1.1 for infill), then to its store
   --  located by M (the next main signal's group for infill, the
   --  reference of Loop_Other_Origin otherwise); nothing without an
   --  origin, recorded for a non-infill packet (Change_No_Origin with its
   --  NID_PACKET; the infill part's is recorded by the caller);
   --  information that 4.8.3 [1] stores is kept by the caller
   --  (Keep_Loop_Packet), not taken here
   procedure Take_Loop_Packet (K           : Order_Kind_T;
                               P           : Positive;
                               M           : Message_T;
                               T           : Origin_Table_T;
                               Train       : Train_Frame_T;
                               A           : EVC_Acceptance.Context_T;
                               MA_Accepted : in out Boolean;
                               Ctx         : Mode_Context_T;
                               Now_Ms      : Unsigned_64)
     with Pre => P <= EVC_Received.Loop_Packet_Count
   is
      pragma Warnings
        (GNATprove, Off, """R"" is set by ""Dispatch"" but not used after*",
         Reason => "the reader of one packet is not used after it");
      I : constant EVC_Acceptance.Info_T := Info_Of (K);
      R : Reader_T;
   begin
      if M.Origin = 0 then
         --  the infill part's is recorded once for the message
         if not A.Infill then
            Record_Event (Info_Group, Change_No_Origin, NID_Of (K));
         end if;
         return;
      end if;
      if EVC_Acceptance.Stored (I, A)
        or else not (EVC_Acceptance.Accepted (I, A)
                     or else (K = K12
                              and then EVC_Acceptance.Accepted
                                (EVC_Acceptance.Signalling_Speed, A)))
      then
         if K /= K80 then
            Record_Event (Info_Group, Change_Filtered, NID_Of (K));
         end if;
         return;
      end if;
      EVC_Received.Open_Loop_Packet (P, R);
      Dispatch (K, R, M, T, Train, A, MA_Accepted, Ctx, Now_Ms,
                From_Balise => False,
                Layout      => EVC_Received.Loop_Packet (P).Layout,
                With_239    => K = K39
                  and then Loop_Has_Layout (ETCS_Catalogue.Track_P239_V1_0),
                X1          => EVC_Received.Loop_Header.M_VERSION in 16 .. 17,
                With_206    => K = K68
                  and then Loop_Has_Layout (ETCS_Catalogue.Track_P206_V1_0),
                With_207    => K = K70
                  and then Loop_Has_Layout
                             (ETCS_Catalogue.Track_P207_V1_0));
   end Take_Loop_Packet;

   --  3.7.3.1 n), 3.8.4.6.4: the linking of the held loop message, its
   --  last packet 5 after a packet 136 valid for the loop's orientation G
   --  and the train's Tr (infill information; of two the later, as for an
   --  infill balise group), taken as an infill balise group's
   --  (EVC_Position.Take_Released_Infill_Linking: spliced into the stored
   --  linking from the group Name the 136 names, its distances along S)
   --  when the linking row of 4.8.3 and 4.8.4 accepts it in the context
   --  A; what 4.8.3 [1] stores kept in the message's set of the
   --  transition buffer (Keep_Loop_Packet, the set open when Set_Open).
   --  The caller has located Name by the stored linking
   --  (Loop_Infill_Origin)
   --  @req 3.7.3.1 n)
   procedure Take_Loop_Linking (G, Tr     : Direction_T;
                                A         : EVC_Acceptance.Context_T;
                                Set_Open  : Boolean;
                                Base      : EVC_Origins.Count_T;
                                S         : Sense_T;
                                Name      : Balise_Buffer.Named_T;
                                Now_Ms    : Unsigned_64)
     with Global => (In_Out => (Balise_Buffer.State, EVC_Position.State),
                     Input  => (EVC_Received.Store, EVC_Levels.State,
                                EVC_Odometry.State)),
          Post => EVC_Position.LRBG = EVC_Position.LRBG'Old
                  and then EVC_Position.Orientation
                             = EVC_Position.Orientation'Old
                  and then EVC_Position.Manoeuvre_Orientation
                             = EVC_Position.Manoeuvre_Orientation'Old
                  and then EVC_Position.Active_Cab
                             = EVC_Position.Active_Cab'Old
                  and then EVC_Position.Doubt_Over
                             = EVC_Position.Doubt_Over'Old
                  and then EVC_Position.Doubt_Under
                             = EVC_Position.Doubt_Under'Old
   is
      pragma Warnings
        (GNATprove, Off, """*"" is set by ""*"" but not used after*",
         Reason => "the reader of one packet and the set's mark of the "
                   & "last packet the message keeps are not used after");
      R    : Reader_T;
      Open : Boolean := Set_Open;
      P    : Natural := 0;
   begin
      for J in 1 .. EVC_Received.Loop_Packet_Count loop
         pragma Loop_Invariant (P <= EVC_Received.Loop_Packet_Count);
         if EVC_Received.Loop_Packet (J).Kind = ETCS_Catalogue.Track_P5
           and then Loop_Infill_Packet (J, G, Tr)
         then
            P := J;
         end if;
      end loop;
      if P = 0 then
         return;
      elsif EVC_Acceptance.Stored (EVC_Acceptance.Linking, A) then
         Keep_Loop_Packet (ETCS_Catalogue.Track_P5, P, True, Open, Base,
                           S, Name, Now_Ms);
      elsif EVC_Acceptance.Accepted (EVC_Acceptance.Linking, A)
        and then Name.Valid
      then
         EVC_Received.Open_Loop_Packet (P, R);
         EVC_Position.Take_Released_Infill_Linking (R, Name.Id, S);
      end if;
   end Take_Loop_Linking;

   --  The anchor A is the main signal's group of the SR distance S of a
   --  loop, read after the LRBG S was referred to
   function Read_After (A : EVC_Location.Anchor_T;
                        S : EVC_Mission.Loop_SR_T) return Boolean
   is (A.Valid and then A.Seq > S.Seq
       and then Natural (A.Id.NID_C) = S.Main_C
       and then Natural (A.Id.NID_BG) = S.Main_BG);

   --  The anchor A is the group of country C and identity BG
   function Is_Group (A  : EVC_Location.Anchor_T;
                      C  : ETCS_Variables.NID_C_T;
                      BG : ETCS_Variables.NID_BG_T) return Boolean
   is (A.Valid and then A.Id.NID_C = C and then A.Id.NID_BG = BG);

   --  4.4.11.1.3.1 c): the packet P, a packet 13 of the held loop
   --  message, accepted by 4.8.3 and 4.8.4 with [6] (level 1, SR, not
   --  under override: EVC_Acceptance.Loop_SR_Accepted): its distance for
   --  the reference group that is the LRBG (of the country of the loop
   --  message's header unless Q_NEWCOUNTRY), counted from the LRBG's
   --  location reference, to EVC_Mission as the SR distance in force,
   --  supervised from here with the under-reading of the confidence
   --  interval against the LRBG at the reception counted for the max safe
   --  front end (EVC_Odometry.Start_Referred); the
   --  LRBG among none of its reference groups: nothing taken. 4.4.11.1.6.7:
   --  once the main signal's group of the SR distance last taken from the
   --  same loop is read, a new one from that loop is ignored
   --  @req 4.4.11.1.6.7
   procedure Take_Loop_SR (P : Positive; Ctx : Mode_Context_T)
     with Pre => P <= EVC_Received.Loop_Packet_Count
   is
      pragma Warnings
        (GNATprove, Off, """R"" is set by ""*"" but not used after*",
         Reason => "the reader of one packet is not used after it");
      L       : constant EVC_Location.Anchor_T := EVC_Position.LRBG;
      Old     : constant EVC_Mission.Loop_SR_T := EVC_Mission.Loop_SR;
      Loop_Id : constant Natural :=
        Natural (EVC_Received.Loop_Header.NID_LOOP);
      C0      : constant ETCS_Variables.NID_C_T :=
        EVC_Received.Loop_Header.NID_C;
      X       : ETCS_Track_Packets.P13.Packet_T;
      R       : Reader_T;
      OK      : Boolean;
      D       : Natural := 0;
      Found   : Boolean := False;
   begin
      if not EVC_Acceptance.Loop_SR_Accepted
               (Acceptance (Ctx, True, False), Ctx.Override_Active)
      then
         Record_Event (Info_Group, Change_Filtered, 13);
         return;
      end if;
      if not L.Valid
        or else (Old.Given and then Old.NID_Loop = Loop_Id
                 and then (Read_After (L, Old)
                           or else Read_After
                                     (EVC_Position.Previous_LRBG, Old)))
      then
         return;
      end if;
      EVC_Received.Open_Loop_Packet (P, R);
      ETCS_Track_Packets.P13.Decode (R, X, OK);
      if not OK or else not ETCS_Track_Packets.P13.Valid (X)
        or else not Valid_Scale (Natural (X.Q_SCALE))
      then
         return;
      end if;
      if Is_Group (L, (if X.Has_NID_C_2 then X.NID_C_2 else C0), X.NID_BG_2)
      then
         D := Natural (X.D_SR);
         Found := True;
      end if;
      for K in 1 .. Natural (X.N_ITER) loop
         pragma Loop_Invariant (D <= 32767);
         if not Found
           and then Is_Group
                      (L,
                       (if X.Q_NEWCOUNTRY_List (K).Has_NID_C
                        then X.Q_NEWCOUNTRY_List (K).NID_C else C0),
                       X.Q_NEWCOUNTRY_List (K).NID_BG)
         then
            D := Natural (X.Q_NEWCOUNTRY_List (K).D_SR);
            Found := True;
         end if;
      end loop;
      if not Found then
         return;
      end if;
      EVC_Mission.Take_Loop_SR
        ((Given    => True,
          NID_Loop => Loop_Id,
          Main_C   => Natural (if X.Has_NID_C then X.NID_C else C0),
          Main_BG  => Natural (X.NID_BG),
          Seq      => L.Seq),
         (if D = Natural (ETCS_Variables.D_SR_Infinite)
          then (others => <>)
          else EVC_Odometry.Start_Referred
                 (Clamp_Length
                    (Diff (Scaled (D, Natural (X.Q_SCALE)),
                           EVC_Position.Estimated_Front)),
                  EVC_Position.Orientation,
                  EVC_Position.Interval_Under)),
         Ctx.Mode);
   end Take_Loop_SR;

   --  The SR distances of the held loop message (packet 13: its row of
   --  4.8.3 has no Infill sub-row, it is judged by its own row wherever
   --  it is), those valid for the train
   procedure Take_Loop_SRs (G, Tr : Direction_T; Ctx : Mode_Context_T) is
   begin
      for P in 1 .. EVC_Received.Loop_Packet_Count loop
         pragma Loop_Invariant (True);
         if EVC_Received.Loop_Packet (P).Kind = ETCS_Catalogue.Track_P13
           and then EVC_Position.Valid_For
                      (EVC_Received.Loop_Packet (P).Q_DIR, G, Tr)
         then
            Take_Loop_SR (P, Ctx);
         end if;
      end loop;
   end Take_Loop_SRs;

   --  The held loop message leaves room in every profile store: its
   --  packets that Take_Loop_Message would give a store, the infill ones
   --  located by M with the context A, the others by M_Other with
   --  A_Other, counted as Radio_Need counts; without room its MA judged
   --  (Need_MA): Room as Judge_Room, acted on (Act_On_Room). Without
   --  room the message is ignored as a whole (3.16.1.1, 3.16.1.4;
   --  3.16.2 and 3.16.3 give no reaction of a loop message): with no
   --  reaction, as a radio infill
   --  message is, when it carries no shortened MA, else with the service
   --  brake (Shortening_Refused). Decision: the user, 2026-12-17
   --  @req 3.16.1.4
   procedure Loop_Room (G, Tr       : Direction_T;
                        M, M_Other  : Message_T;
                        T           : Origin_Table_T;
                        A, A_Other  : EVC_Acceptance.Context_T;
                        Lower       : Boolean;
                        Room        : out Room_T)
   is
      D   : EVC_Track_Description.Needs_T;
      C   : EVC_Track_Conditions.Needs_T;
      DK  : EVC_Track_Description.Packets_T;
      CK  : EVC_Track_Conditions.Packets_T;
      Del : Deletion_T;
      Fit : Boolean := True;
   begin
      --  room for every store packet of the message: no decode but of
      --  the packets 80
      for P in 1 .. EVC_Received.Loop_Packet_Count loop
         pragma Loop_Invariant (True);
         declare
            E : constant ETCS_Packet_Index.Entry_T :=
              EVC_Received.Loop_Packet (P);
            K : constant Order_Kind_T := Store_Order (E.Kind);
            R : Reader_T;
         begin
            Count_Packet (K, DK, CK);
            if K = K80 and then Fit then
               EVC_Received.Open_Loop_Packet (P, R);
               Modes_Fit_Alone (R, E.Layout, Fit);
            end if;
         end;
      end loop;
      if Fit and then EVC_Track_Description.Room_For (DK)
        and then EVC_Track_Conditions.Room_For (CK)
      then
         Room := Room_Fits;
         return;
      end if;
      for P in 1 .. EVC_Received.Loop_Packet_Count loop
         pragma Loop_Invariant (True);
         declare
            E   : constant ETCS_Packet_Index.Entry_T :=
              EVC_Received.Loop_Packet (P);
            MA  : constant Boolean := E.Kind in ETCS_Catalogue.Track_P12;
            K   : constant Order_Kind_T :=
              (if MA then K12 else Store_Order (E.Kind));
            Inf : constant Boolean := Loop_Infill_Packet (P, G, Tr);
            Ctx : constant EVC_Acceptance.Context_T :=
              (if Inf then A else A_Other);
            R   : Reader_T;
         begin
            if (MA or else Store_Kind (K))
              and then EVC_Position.Valid_For (E.Q_DIR, G, Tr)
              and then (if Inf then M.Origin else M_Other.Origin) /= 0
              and then EVC_Acceptance.Accepted (Info_Of (K), Ctx)
              and then not EVC_Acceptance.Stored (Info_Of (K), Ctx)
            then
               EVC_Received.Open_Loop_Packet (P, R);
               if MA then
                  Need_MA (E.Kind, R, (if Inf then M else M_Other), T, Ctx,
                           Del);
               else
                  Need_Packet
                    (K, R, (if Inf then M else M_Other), T, Ctx, Lower,
                     E.Layout,
                     EVC_Received.Loop_Header.M_VERSION in 16 .. 17,
                     K = K68 and then Loop_Has_Layout
                                        (ETCS_Catalogue.Track_P206_V1_0),
                     K = K70 and then Loop_Has_Layout
                                        (ETCS_Catalogue.Track_P207_V1_0),
                     D, C);
               end if;
            end if;
         end;
      end loop;
      Judge_Room (D, C, T, M_Other.Msg, Del, Room);
      Act_On_Room (T, M_Other.Msg, Room, Del, 1);
   end Loop_Room;

   --  3.4.5.2.3, 3.8.4.6.5 b): the held loop message, its packets valid
   --  for the train (by the loop's orientation, 3.6.3.1.1 c)) in the
   --  order of the kinds, each by its part (Take_Loop_Packet), read by
   --  the layouts of the message's version; the infill information
   --  located from the next main signal's group (Loop_Infill_Origin), the
   --  timers of an infill MA started at the reception of the loop message
   --  (the cycle's time, Now_Ms); the non-infill information judged on
   --  the Non-infill rows of 4.8.3 and located by Loop_Other_Origin
   --  @req 3.8.4.6.5 b)
   --  @req 3.17.3.6 b)
   procedure Take_Loop_Message (Now_Ms  : Unsigned_64;
                                Context : Mode_Context_T)
   is
      T     : Origin_Table_T := Origin_Table;
      Train : constant Train_Frame_T := Train_Frame;
      G     : constant Direction_T := EVC_Loop.Loop_Orientation;
      Tr    : constant Direction_T :=
        (if EVC_Position.Orientation_Known
         then To_Direction (EVC_Position.Orientation) else Unknown);
      A     : constant EVC_Acceptance.Context_T :=
        Acceptance (Context, True, False, Infill => True);
      A_Other : constant EVC_Acceptance.Context_T :=
        Acceptance (Context, True, False);
      O     : EVC_Origins.Count_T := 0;
      S     : Sense_T := Plus;
      M     : Message_T;
      O_Other : EVC_Origins.Count_T := 0;
      S_Other : Sense_T := Plus;
      M_Other : Message_T;
      M_Held  : Message_T;
      MA_Accepted : Boolean := False;
      Base     : EVC_Origins.Count_T := 0;
      Name     : Balise_Buffer.Named_T := (others => <>);
      Set_Open : Boolean := False;
      Room     : Room_T;
   begin
      Short_Refused := False;
      if not EVC_Received.Has_Loop_Message or else not EVC_Loop.Stored then
         return;
      end if;
      if Msg_Count < Natural'Last - 1 then
         Msg_Count := Msg_Count + 1;
      end if;
      if Loop_Has (ETCS_Catalogue.Track_P136) then
         Loop_Infill_Origin (G, Tr, T, O, S, Base, Name);
         if O = 0 then
            Record_Event (Info_MA, Change_Rejected, Msg_Count);
         end if;
      end if;
      M := (Origin => O, Sense => S, Msg => Msg_Count, Start_Ms => Now_Ms);
      if (for some P in 1 .. EVC_Received.Loop_Packet_Count =>
            not Loop_Infill_Packet (P, G, Tr)
            and then EVC_Position.Valid_For
                       (EVC_Received.Loop_Packet (P).Q_DIR, G, Tr)
            and then (for some K in Order_Kind_T =>
                        EVC_Received.Loop_Packet (P).Kind = Kind_Of (K)))
      then
         Loop_Other_Origin (O_Other, S_Other);
      end if;
      M_Other := (Origin => O_Other, Sense => S_Other, Msg => Msg_Count,
                  Start_Ms => Now_Ms);
      M_Held := (Origin => (if Loop_Other_Held (Base) then O_Other else 0),
                 Sense => S_Other, Msg => Msg_Count, Start_Ms => Now_Ms);
      Loop_Room (G, Tr, M, M_Other, T, A, A_Other,
                 Context.ASP_Lower_Categories, Room);
      if Room = Room_None then
         return;
      end if;
      for K in Order_Kind_T loop
         pragma Loop_Invariant (True);
         for P in 1 .. EVC_Received.Loop_Packet_Count loop
            pragma Loop_Invariant (True);
            if EVC_Received.Loop_Packet (P).Kind = Kind_Of (K)
              and then EVC_Position.Valid_For
                         (EVC_Received.Loop_Packet (P).Q_DIR, G, Tr)
            then
               if Loop_Infill_Packet (P, G, Tr)
                 and then M.Origin /= 0
                 and then EVC_Acceptance.Stored (Info_Of (K), A)
               then
                  Keep_Loop_Packet (Kind_Of (K), P, True, Set_Open, Base, S,
                                    Name, Now_Ms);
               elsif not Loop_Infill_Packet (P, G, Tr)
                 and then M_Held.Origin /= 0
                 and then EVC_Acceptance.Stored (Info_Of (K), A_Other)
               then
                  Keep_Loop_Packet (Kind_Of (K), P, False, Set_Open,
                                    (if Base /= 0 then Base else O_Other),
                                    (if Base /= 0 then S else S_Other),
                                    Name, Now_Ms);
               elsif Loop_Infill_Packet (P, G, Tr) then
                  Take_Loop_Packet (K, P, M, T, Train, A, MA_Accepted,
                                    Context, Now_Ms);
               elsif EVC_Acceptance.Stored (Info_Of (K), A_Other) then
                  Take_Loop_Packet (K, P, M_Held, T, Train, A_Other,
                                    MA_Accepted, Context, Now_Ms);
               else
                  Take_Loop_Packet (K, P, M_Other, T, Train, A_Other,
                                    MA_Accepted, Context, Now_Ms);
               end if;
            end if;
         end loop;
      end loop;
      --  the infill linking (packet 5 after the 136)
      if M.Origin /= 0 then
         Take_Loop_Linking (G, Tr, A, Set_Open, Base, S, Name, Now_Ms);
      end if;
      Take_Loop_SRs (G, Tr, Context);
      Note_Unstored (Room, MA_Accepted, Msg_Count);
   end Take_Loop_Message;

   --  The snapshot

   --  km/h, rounded, from cm/s
   function Kmh (Cms : Natural) return Natural is
     ((Natural'Min (Cms, 30_000) * 9 + 125) / 250);

   --  A distance ahead of From to X along S, m, 0 behind, at most Max
   function Metres_Ahead (S : Sense_T; From, X : Dist_T; Max : Natural)
     return Natural
   is (if A (S, X) <= A (S, From) then 0
       else Natural (Cm_T'Min (Diff (A (S, X), A (S, From)) / 100,
                               Cm_T (Max))))
     with Pre => Max <= 2**16;

   --  The value of the gradient envelope where no element of the
   --  gradient profile is (3.13.4.1.3), above every gradient
   Uncovered : constant Value_T := Gradient_T'Last + 1;

   --  What the planning shows of a gradient step: where the profile
   --  gives nothing, the default gradient for TSR or 0, as before the
   --  supervision distinguished the targets
   function Shown (V : Value_T; Default_G : Gradient_T) return Integer is
     (if V = Uncovered then Default_G else V);

   --  The parts of Build, in their order. What they pass: the snapshot
   --  and the other state of the package are written in place (a
   --  component of Snap is an "out" or "in out" parameter, passed by
   --  reference), the tables of the other units are read in place, the
   --  copies Build makes once (the Train Data, the national values, the
   --  configuration, the MA) are "in" parameters, passed by reference.

   --  The train, the Train Data, the national values and the mode
   --  related speed (3.11.7); the adhesion (3.18.4.6, 3.13.2.3.5) and
   --  what 3.13 and 3.14 read beyond them (EVC_Supervision_Input): the
   --  configuration (3.13.2.2.6 to 3.13.2.2.8), the use of A_NVMAXREDADHn
   --  (3.13.6.2.1.6), the SR distance (4.4.11.1.3 b); the trip margin at
   --  0 (Build_Trip_Margin)
   procedure Build_Train (T             : Origin_Table_T;
                          Train         : Train_Frame_T;
                          Ahead         : Sense_T;
                          Data          : Train_Data_T;
                          NV            : National_Values_T;
                          Mode_Speed    : Speed_Cms_T;
                          Configuration : EVC_Config.Config_T;
                          Ctx           : Mode_Context_T)
     with Global => (In_Out => Snap,
                     Input  => (Driver_Slippery, EVC_Odometry.State,
                                EVC_Track_Description.State,
                                EVC_National_Values.State,
                                EVC_Config.State)),
          Post => Snap.Train.Ahead = Ahead
                  and then Snap.Mode_Speed = Mode_Speed
   is
      Movement : constant EVC_Ports.Movement_T := EVC_Odometry.Movement;
      Towards  : constant Sense_T :=
        (if Movement = EVC_Ports.Towards_Cab_B then Minus else Plus);
   begin
      --  the train
      Snap.Train :=
        (Position_Valid   => Train.Valid,
         Ahead            => Ahead,
         Est_Front        => Train.Est_Front,
         Max_Safe_Front   => Train.Max_Front,
         Min_Safe_Front   => Train.Min_Front,
         Speed            => Speed_Cms_T (Natural'Min (Train.Speed,
                                                       Speed_Cms_T'Last)),
         Speed_Max        =>
           Speed_Cms_T (Natural'Min (Natural (EVC_Odometry.Speed_Max),
                                     Speed_Cms_T'Last)),
         Standstill       => Train.Standstill,
         Moving_Ahead     => Movement in EVC_Ports.Towards_Cab_A
                                       | EVC_Ports.Towards_Cab_B
                             and then Towards = Ahead,
         Moving_Backwards => Movement in EVC_Ports.Towards_Cab_A
                                       | EVC_Ports.Towards_Cab_B
                             and then Towards /= Ahead);
      Snap.Train_Data := Data;
      Snap.National := NV;
      Snap.Mode_Speed := Mode_Speed;

      --  the adhesion, and what 3.13 and 3.14 read beyond
      --  (EVC_Supervision_Input): the configuration, the use of
      --  A_NVMAXREDADHn, the trip margin (below); the others at their
      --  defaults
      Snap.Adhesion := (Count => 0, Areas => (others => (0, 0)),
                        Driver_Slippery => Driver_Slippery);
      EVC_Track_Description.Adhesion_Areas (T, Ahead, Snap.Adhesion);
      --  (component by component: an aggregate that reads a parameter
      --  or calls a function is built in a temporary, 2 KB, and copied)
      Snap.Extra := (others => <>);
      Snap.Extra.Config := Configuration.Supervision;
      --  a gamma train: the reaction times, the correction factors, the
      --  normal service sets, the rotating mass and the models by
      --  combination of the installation (3.18.3.2 c), read in place; a
      --  train of the conversion model: Kn+, Kn- and the normal service
      --  sets of its installation, which give its guidance curve
      --  (3.13.6.4.2 b), e), 3.13.8.5.2)
      if Data.Model = Gamma then
         EVC_Config.Gamma_Extra (Snap.Extra.Train);
      else
         EVC_Config.Lambda_Extra (Snap.Extra.Train);
      end if;
      Snap.Extra.National.Redadh_Use :=
        EVC_National_Values.Current.Redadh_Use;
      --  4.4.11.1.3 b)
      Snap.Extra.SR_Distance := Ctx.SR_Distance;
      Snap.Extra.SR_End := Ctx.SR_End;
   end Build_Train;

   --  3.11.11.3: the speed restrictions to ensure a permitted braking
   --  distance received are computed, and all of them again when an
   --  input of the computation changed (the Train Data, the national
   --  values, the status of the special brakes, the driver's slippery
   --  rail, the antenna of the active cab), before the MRSP (No_Inline:
   --  its inputs, 7 KB, are not in the frame of Build for the parts after
   --  it)
   procedure Build_PBD (Train          : Train_Frame_T;
                        Special_Active : EVC_Braking.Brakes_T;
                        Additional     : Boolean;
                        Configuration  : EVC_Config.Config_T;
                        Work           : in out EVC_Profile.Profile_T)
     with No_Inline,
          Global => (In_Out => (EVC_Track_Description.State,
                                PBD_Last, PBD_Known, Events, Event_N),
                     Input  => Snap)
   is
      I       : EVC_PBD.Inputs_T;
      Changed : Boolean;
      N       : Natural;
   begin
      EVC_PBD.Get_Inputs
        (Snap, Special_Active, Additional,
         Natural (Length_T'Min
                    (EVC_Config.Front_Offset (Configuration, Train.Sense),
                     EVC_PBD.Antenna_T'Last)),
         I);
      Changed := not PBD_Known or else I /= PBD_Last;
      EVC_Track_Description.Compute_PBD (I, Changed, Work, N);
      if Changed and then N > 0 then
         Record_Event (Info_PBD, Change_Recalculated, N);
      end if;
      PBD_Last := I;
      PBD_Known := True;
   end Build_PBD;

   --  The sources of the MRSP (3.13.7): the speed restrictions, the
   --  signalling related one (3.11.6.2: from its reception on, 3.11.6.3:
   --  until a new one is received; deleted with the MA, A.3.4, or ended
   --  at a location by a shortening); 4.5.2: the SSP, the ASP, the LX
   --  and the PBD speed restrictions in the modes with an MA (and SM),
   --  the TSRs also in SR and UN, the signalling related one in FS, AD,
   --  LS and OS. The signalling related speed restriction applies in
   --  those modes whether an MA is present or not, and whatever the
   --  orientation of the train: it has no location of its own but its
   --  end. In those modes an MA is always on board (they are entered
   --  with one, 4.6.3, and EVC_Movement_Authority.Delete_MA deletes the
   --  MA and the restriction together on leaving them); a V_MAIN without
   --  an MA comes from a packet 12 whose MA was rejected (4.8.3 [4],
   --  4.8.4 [11]) in a mode without an MA, where it does not apply
   procedure Build_Speed_Sources (T        : Origin_Table_T;
                                  Ahead    : Sense_T;
                                  Length   : Length_T;
                                  Mode     : EVC_Modes.Mode_T;
                                  TSR_Estimated : Boolean)
     with Global => (Output => Sources,
                     Input  => (EVC_Track_Description.State,
                                EVC_Movement_Authority.State))
   is
   begin
      Sources := (Count => 0, List => (others => (others => <>)),
                  Lost => 0);
      if EVC_Modes.Track_Speed_Mode (Mode) then
         EVC_Track_Description.Speed_Elements
           (T, Ahead, Length, Sources, TSR_Estimated => TSR_Estimated);
      elsif EVC_Modes.TSR_Mode (Mode) then
         EVC_Track_Description.Speed_Elements
           (T, Ahead, Length, Sources, Only_TSR => True);
      end if;
      if EVC_Modes.MA_Mode (Mode) then
         declare
            Finish : constant Dist_T :=
              (if EVC_Movement_Authority.V_Main_Open then Max_Cm
               else A (Ahead, Frame (T, EVC_Movement_Authority.V_Main_Finish,
                                     Min_Item)));
            Infill : constant Boolean :=
              EVC_Movement_Authority.V_Main_Infill_Known;
         begin
            --  3.11.6.2: with an infill value, the one in force up to its
            --  location reference (its farthest reading), the infill one
            --  from it (its nearest reading) on
            if EVC_Movement_Authority.V_Main_Known then
               Add (Sources, Axis_Start,
                    (if Infill
                     then Dist_T'Min
                            (Finish,
                             A (Ahead,
                                Frame (T,
                                       EVC_Movement_Authority
                                         .V_Main_Infill_Start,
                                       Min_Item)))
                     else Finish),
                    EVC_Movement_Authority.V_Main);
            end if;
            if Infill then
               Add (Sources,
                    A (Ahead, Frame (T,
                                     EVC_Movement_Authority
                                       .V_Main_Infill_Start,
                                     Max_Item)),
                    Finish, EVC_Movement_Authority.V_Main_Infill);
            end if;
         end;
      end if;
   end Build_Speed_Sources;

   --  The MRSP (3.13.7): the envelope of its sources under the maximum
   --  train speed (3.11.8) and the mode related speed, as segments along
   --  Ahead with the steps due to a TSR (3.13.4.1.3 a)
   procedure Build_MRSP (T          : Origin_Table_T;
                         Ahead      : Sense_T;
                         Length     : Length_T;
                         Max_Speed  : Speed_Cms_T;
                         Mode       : EVC_Modes.Mode_T;
                         Mode_Speed : Speed_Cms_T;
                         TSR_Estimated : Boolean;
                         MRSP       : in out Speed_Profile_T)
     with Global => (Output => (Steps, Ceiling),
                     In_Out => (Sources, Failures),
                     Input  => EVC_Track_Description.State),
          Post => MRSP.Count = Steps.Count
                  and then MRSP.Count >= 1
                  and then Sorted (Steps)
                  and then Below (Steps, Sources, 0, Ceiling)
                  and then (for all K in 1 .. MRSP.Count =>
                              A (Ahead, MRSP.Segments (K).Start)
                                = Steps.List (K).Start
                              and then MRSP.Segments (K).Speed
                                         = Steps.List (K).Value)
   is
      Checked   : Boolean;
      TSR_Flags : Segment_Flags_T := (others => False);
   begin
      Ceiling := Value_T (Speed_Cms_T'Min
        ((if EVC_Modes.Train_Speed_Mode (Mode) then Max_Speed
          else No_Speed_Limit),
         Mode_Speed));
      Envelope (Sources, Default => No_Speed_Limit, Floor => 0,
                Ceiling => Ceiling, Capacity => Max_Speed_Segments,
                P => Steps, Checked => Checked);
      if not Checked and then Failures < Natural'Last then
         Failures := Failures + 1;
      end if;
      MRSP.Count := Steps.Count;
      for K in 1 .. Steps.Count loop
         pragma Loop_Invariant
           (MRSP.Count = Steps.Count
            and then (for all K2 in 1 .. K - 1 =>
                        A (Ahead, MRSP.Segments (K2).Start)
                          = Steps.List (K2).Start
                        and then MRSP.Segments (K2).Speed
                                   = Steps.List (K2).Value));
         MRSP.Segments (K) :=
           (Start => A (Ahead, Steps.List (K).Start),
            Speed => Speed_Cms_T (Steps.List (K).Value));
         --  3.13.4.1.3 a): the step is due to a TSR
         TSR_Flags (K) :=
           EVC_Track_Description.TSR_Limits
             (T, Ahead, Length, Steps.List (K).Start,
              Step_End (Steps, K), Steps.List (K).Value, TSR_Estimated);
      end loop;
      MRSP.TSR := TSR_Flags;
   end Build_MRSP;

   --  The gradients (3.11.12): the lowest where elements overlap; where
   --  none is, the segment is not covered (3.13.4.1.3: the supervision
   --  takes the default gradient for TSR, 3.11.12.5, for a target due to
   --  a TSR, else 0); G_Steps the envelope along Ahead, for the planning
   --  (No_Inline: its elements, near 10 KB, are on the stack only while
   --  it runs, not in the frame of Build while the PBD is computed)
   procedure Build_Gradients (T             : Origin_Table_T;
                              Ahead         : Sense_T;
                              Default_Known : Boolean;
                              Default_G     : Gradient_T;
                              Gradients     : in out Gradient_Profile_T;
                              G_Steps       : out Steps_T)
     with No_Inline,
          Global => (In_Out => Failures,
                     Input  => EVC_Track_Description.State),
          Post => Sorted (G_Steps)
                  and then Gradients.Count >= 1
                  and then (for all K in 1 .. Gradients.Count - 1 =>
                              A (Ahead, Gradients.Segments (K).Start)
                                < A (Ahead, Gradients.Segments (K + 1).Start))
   is
      Grad_Src  : Elements_T;
      Checked   : Boolean;
      Covered_F : Gradient_Flags_T := (others => True);
   begin
      Grad_Src := (Count => 0, List => (others => (others => <>)),
                   Lost => 0);
      EVC_Track_Description.Gradient_Elements (T, Ahead, Grad_Src);
      pragma Warnings
        (GNATprove, Off, """Grad_Src"" is set by ""Envelope"" but not used*",
         Reason => "only the steps of the gradients are kept");
      Envelope (Grad_Src, Default => Uncovered, Floor => -255,
                Ceiling => Uncovered, Capacity => Max_Gradient_Segments,
                P => G_Steps, Checked => Checked);
      if not Checked and then Failures < Natural'Last then
         Failures := Failures + 1;
      end if;
      Gradients.Count := G_Steps.Count;
      for K in 1 .. G_Steps.Count loop
         pragma Loop_Invariant
           (Gradients.Count = G_Steps.Count
            and then (for all K2 in 1 .. K - 1 =>
                        A (Ahead, Gradients.Segments (K2).Start)
                          = G_Steps.List (K2).Start));
         Covered_F (K) := G_Steps.List (K).Value /= Uncovered;
         Gradients.Segments (K) :=
           (Start    => A (Ahead, G_Steps.List (K).Start),
            Gradient => (if Covered_F (K)
                         then Gradient_T (G_Steps.List (K).Value) else 0));
      end loop;
      Gradients.Covered := Covered_F;
      Gradients.Has_Default_TSR := Default_Known;
      Gradients.Default_TSR := Default_G;
   end Build_Gradients;

   --  The MA (3.8.4; 4.5.2: monitored in the modes with an MA), the
   --  areas of lost braking (3.13.2.3.4), and Supervise (4.5.2: the
   --  MRSP is supervised with its curves in the modes of TSR_Mode, with
   --  valid Train Data or, 4.4.21.1.8 and 4.4.21.3.1, the default Train
   --  Data of Supervised Manoeuvre)
   --  @req 4.4.21.1.8
   procedure Build_MA (T           : Origin_Table_T;
                       Ahead       : Sense_T;
                       V_NVREL     : Speed_Cms_T;
                       Length      : Length_T;
                       Mode        : EVC_Modes.Mode_T;
                       With_MA     : Boolean;
                       MA_R        : out Movement_Authority_T;
                       MA          : out Movement_Authority_T;
                       Inhibitions : out Inhibition_Areas_T;
                       Supervise   : out Boolean)
     with Global => (Input => (EVC_Movement_Authority.State,
                               EVC_Track_Conditions.State,
                               EVC_Train_Data.State)),
          Pre  => (if EVC_Movement_Authority.MA.Present
                   then Ahead = EVC_Movement_Authority.MA.Sense),
          Post => (if MA.Present
                   then A (Ahead, MA.SvL) >= A (Ahead, MA.EOA))
                  and then Supervise
                             = (Curve_Mode (Mode)
                                and then (EVC_Train_Data.Valid
                                          or else
                                          EVC_Train_Data.Manoeuvre_Set))
   is
   begin
      EVC_Movement_Authority.Authority (T, V_NVREL, MA_R);
      if not With_MA then
         MA_R := (others => <>);
      end if;
      MA := MA_R;
      EVC_Track_Conditions.Inhibitions (T, Ahead, Length, Inhibitions);
      Supervise := EVC_Modes.TSR_Mode (Mode)
        and then (EVC_Train_Data.Valid or else EVC_Train_Data.Manoeuvre_Set);
   end Build_MA;

   --  4.6.3 [10], [25], [31], [32]: an MA, the SSP and the gradients on
   --  board; the train position confidence interval overlaps a mode
   --  profile. 4.4.9.1.4: SSP and gradient known for the whole length of
   --  the train, from its min safe rear end to its estimated front end.
   --  3.18.4.6.2.3: a trackside slippery rail area reaches the train
   procedure Build_Mode_Conditions (T     : Origin_Table_T;
                                    Train : Train_Frame_T;
                                    Ahead : Sense_T)
     with Global => (Output => (MA_Board, Profile_Overlap, Covered_Flag,
                                Slippery_Flag),
                     Input  => (EVC_Movement_Authority.State,
                                EVC_Track_Description.State))
   is
   begin
      MA_Board := EVC_Movement_Authority.MA_Present
                  and then EVC_Track_Description.SSP_Count > 0
                  and then EVC_Track_Description.Gradients_Count > 0;
      Profile_Overlap :=
        Train.Valid
        and then EVC_Movement_Authority.Mode_Profile_Overlap
                   (T, Train.Min_Front, Train.Max_Front);
      Slippery_Flag :=
        Train.Valid
        and then EVC_Track_Description.Slippery
                   (T, Ahead, Train.Max_Front, Train.Est_Front,
                    Train.Length);
      Covered_Flag :=
        Train.Valid
        and then EVC_Track_Description.Covered
                   (T, Ahead, Train.Min_Rear, Train.Est_Front);
   end Build_Mode_Conditions;

   --  The trip margin of 3.13.9.4.8.2 (2 Q_LOCACC of the SOLR + 10 m
   --  + 10 % of the distance from it to the EOA; beta, the Supervised
   --  Manoeuvre term, is not in it)
   procedure Build_Trip_Margin (Train       : Train_Frame_T;
                                Ahead       : Sense_T;
                                MA_R        : Movement_Authority_T;
                                Trip_Margin : in out Length_T)
     with Global => null
   is
   begin
      if MA_R.Present and then Train.Valid then
         declare
            D : constant Dist_T :=
              Diff (A (Ahead, MA_R.EOA), A (Ahead, Train.Ref_X));
         begin
            Trip_Margin :=
              Add (Add (Train.Ref_Locacc, Train.Ref_Locacc),
                   Add (1_000, (if D > 0 then D / 10 else 0)));
         end;
      end if;
   end Build_Trip_Margin;

   --  The temporary EOA and SvL: the nearest (3.12.2.5) of the mode
   --  profile's (3.12.4), the level crossing's (3.12.5.8) and the route
   --  unsuitability's (3.12.2.4); 5.16: the level crossing of the
   --  temporary EOA
   --  @req 3.12.2.4, 3.13.1.5
   procedure Build_Temporary (T         : Origin_Table_T;
                              Train     : Train_Frame_T;
                              Ahead     : Sense_T;
                              With_MA   : Boolean;
                              Temporary : out Temporary_Target_T;
                              LX        : out LX_Approach_T)
     with Global => (Input => (EVC_Movement_Authority.State,
                               EVC_Track_Description.State,
                               EVC_Train_Data.State))
   is
      F1, F2, F3 : Boolean;
      E3       : Dist_T;
      E1, E2   : Dist_T;
      S1, S2   : Dist_T;
      Has_SvL  : Boolean;
      LX_I     : Natural;
   begin
      Temporary := (others => <>);
      LX := (others => <>);
      EVC_Movement_Authority.Mode_Profile_Target
        (T, Train.Est_Front, F1, E1, Has_SvL, S1);
      EVC_Track_Description.LX_Target
        (T, Ahead, Train.Min_Front, F2, E2, S2, LX_I);
      if not With_MA then
         null;
      elsif F1 and then (not F2 or else A (Ahead, E1) <= A (Ahead, E2)) then
         Temporary := (Present => True, EOA => E1,
                       Has_SvL => Has_SvL, SvL => S1);
      elsif F2 then
         Temporary := (Present => True, EOA => E2,
                       Has_SvL => True, SvL => S2);
         --  5.16: the level crossing of the temporary EOA
         declare
            X : constant EVC_Track_Description.LX_T :=
              EVC_Track_Description.LX_Item (LX_I);
         begin
            LX :=
              (Present   => True,
               Index     => LX_I,
               Speed     => X.Speed,
               Stop      => X.Stop_Required,
               Stop_From =>
                 Advance (Frame (T, X.Start, Estimated_Item),
                          Opposite (Ahead), X.Stop_Length));
         end;
      end if;
      --  3.12.2.4: the closest unsuitable location, when closer (the
      --  level crossing's approach of 5.16 then does not apply)
      EVC_Track_Description.Suitability_Target
        (T, Ahead, Train.Min_Rear, EVC_Train_Data.Categories, F3, E3);
      if With_MA and then F3
        and then (not Temporary.Present
                  or else A (Ahead, E3) < A (Ahead, Temporary.EOA))
      then
         Temporary := (Present => True, EOA => E3,
                       Has_SvL => True, SvL => E3);
         LX := (others => <>);
      end if;
   end Build_Temporary;

   --  The track conditions (3.12.1, 5.18): their indications and the
   --  orders for the planning; 5.18.4.2, 5.18.8: the virtual
   --  SBD curves for the supervision of this cycle, the tunnel stopping
   --  area of the last; 5.20: the information for an external function
   procedure Build_Track_Conditions (T            : Origin_Table_T;
                                     Train        : Train_Frame_T;
                                     Now_Ms       : Unsigned_64;
                                     Virtual_Last : Virtual_Limits_T;
                                     Orders       : out
                                       EVC_Track_Conditions.Orders_T;
                                     Virtual      : out Virtual_Feet_T)
     with Global => (Output => (Indicated, Indicated_N, Tun, Ext),
                     In_Out => EVC_Track_Conditions.State)
   is
      Ind : EVC_Track_Conditions.Indications_T;
   begin
      EVC_Track_Conditions.Evaluate (T, Train, Now_Ms, Ind, Orders,
                                     Virtual_Last);
      EVC_Track_Conditions.Virtual_Feet (T, Train, Virtual);
      EVC_Track_Conditions.Tunnel_Indication (T, Train, Virtual_Last, Tun);
      Indicated := (others => EVC_DMI_Port.No_Track_Cond);
      Indicated_N := 0;
      for I in 1 .. Ind.Count loop
         exit when Indicated_N = EVC_DMI_Port.Max_Track_Cond;
         --  not unrolled by the proof (up to Max_Indications iterations)
         pragma Loop_Invariant (Indicated_N < EVC_DMI_Port.Max_Track_Cond);
         Indicated_N := Indicated_N + 1;
         Indicated (Indicated_N) :=
           (Id   => Unsigned_8 (Ind.List (I).Id),
            Kind => Unsigned_8 (Ind.List (I).Kind));
      end loop;
      EVC_Track_Conditions.External (T, Train, Ext);
   end Build_Track_Conditions;

   --  5.16.1.4, 5.16.1.5: a level crossing not protected whose
   --  status the driver is informed of, while the min safe front end is
   --  in rear of its end (LX01, the symbol 38 of MSG_TRACK_COND; the
   --  numbers 232 .. 251, apart from those of EVC_Track_Conditions)
   procedure Build_LX_Indications (T     : Origin_Table_T;
                                   Train : Train_Frame_T;
                                   Ahead : Sense_T)
     with Global => (In_Out => (Indicated, Indicated_N),
                     Input  => EVC_Track_Description.State)
   is
   begin
      if Train.Valid and then EVC_Track_Description.LX_Sense = Ahead then
         declare
            --  the level crossings read in place, not copied
            function L (I : Positive) return EVC_Track_Description.LX_T
            is (EVC_Track_Description.LX_Item (I))
              with Pre => I <= EVC_Track_Description.Max_LX;
         begin
            for I in 1 .. EVC_Track_Description.Max_LX loop
               exit when Indicated_N = EVC_DMI_Port.Max_Track_Cond;
               --  not unrolled by the proof (20 iterations, the range of L)
               pragma Loop_Invariant
                 (Indicated_N < EVC_DMI_Port.Max_Track_Cond);
               if L (I).Used and then not L (I).Protected_LX
                 and then L (I).Indicated
                 and then A (Ahead, Train.Min_Front)
                            < A (Ahead, Frame (T, L (I).Finish, Min_Item))
               then
                  Indicated_N := Indicated_N + 1;
                  Indicated (Indicated_N) :=
                    (Id => Unsigned_8 (231 + I), Kind => 38);
               end if;
            end loop;
         end;
      end if;
   end Build_LX_Indications;

   --  MSG_TRACK_COND (5.18) when the indications changed
   procedure Build_Track_Cond_Due
     with Global => (Output => Cond_Due,
                     In_Out => (Sent, Sent_N),
                     Input  => (Indicated, Indicated_N))
   is
   begin
      Cond_Due := False;
      if Indicated_N /= Sent_N then
         Cond_Due := True;
      else
         for I in 1 .. Indicated_N loop
            --  not unrolled by the proof, nothing needed after the loop
            pragma Loop_Invariant (True);
            if Indicated (I) /= Sent (I) then
               Cond_Due := True;
            end if;
         end loop;
      end if;
      if Cond_Due then
         Sent := Indicated;
         Sent_N := Indicated_N;
      end if;
   end Build_Track_Cond_Due;

   --  The planning (ERA_ERTMS_015560 8.3), distances from the estimated
   --  front end Front: the distance to the EOA, the ceiling speed at the
   --  train (the lowest of the MRSP over the confidence interval of its
   --  front end, 3.13.7.2), the gradient at the front
   procedure Plan_Head (Train     : Train_Frame_T;
                        Ahead     : Sense_T;
                        Front     : Dist_T;
                        MA_M      : Natural;
                        G_Steps   : Steps_T;
                        Default_G : Gradient_T)
     with Global => (In_Out => Plan, Input => Steps),
          Pre  => MA_M <= 65_534 and then Sorted (Steps)
                  and then Sorted (G_Steps)
   is
   begin
      Plan.MA_Dist := Unsigned_16 (MA_M);
      Plan.Ceiling := Unsigned_16
        (Natural'Min (Kmh (Natural'Max (0, Lowest
           (Steps, A (Ahead, Train.Min_Front),
            A (Ahead, Train.Max_Front)))), 400));
      Plan.Gradient_Count := 1;
      Plan.Gradients (1) :=
        (Start => 0,
         Value => Integer'Max
           (-128, Integer'Min
              (127, Shown (Value_At (G_Steps, A (Ahead, Front)),
                           Default_G))));
   end Plan_Head;

   --  The planning (ERA_ERTMS_015560 8.3): the changes of the gradient
   --  ahead of Front, up to 32 km and before the EOA (3.15.10.4: within
   --  the MA and up to the first target at zero speed; decision: a
   --  change at the EOA starts an element beyond it and is not shown)
   --  @req 3.15.10.3, 3.15.10.4
   procedure Plan_Gradients (Ahead     : Sense_T;
                             Front     : Dist_T;
                             EOA       : Dist_T;
                             G_Steps   : Steps_T;
                             Default_G : Gradient_T)
     with Global => (In_Out => Plan)
   is
   begin
      for K in 2 .. G_Steps.Count loop
         exit when Plan.Gradient_Count
                     = EVC_DMI_Port.Max_Planning_Gradients;
         if G_Steps.List (K).Start > A (Ahead, Front)
           and then G_Steps.List (K).Start < A (Ahead, EOA)
           and then Metres_Ahead (Ahead, Front,
                                  A (Ahead, G_Steps.List (K).Start),
                                  65_535) <= 32_000
         then
            Plan.Gradient_Count := Plan.Gradient_Count + 1;
            Plan.Gradients (Plan.Gradient_Count) :=
              (Start => Unsigned_16
                 (Metres_Ahead (Ahead, Front,
                                A (Ahead, G_Steps.List (K).Start),
                                32_000)),
               Value => Integer'Max
                 (-128, Integer'Min
                    (127, Shown (G_Steps.List (K).Value, Default_G))));
         end if;
      end loop;
   end Plan_Gradients;

   --  The planning (ERA_ERTMS_015560 8.3): the MRSP ahead of the train
   --  up to the EOA (frame position EOA), then the EOA or the LOA (3.8.3)
   --  with its speed, End_M metres ahead; a decrease from the max safe
   --  front end, an increase from the min safe one, as the ceiling speed
   --  supervision takes them (3.13.7.2, Plan_Head)
   --  @req 3.15.10.2
   procedure Plan_Speeds (Train     : Train_Frame_T;
                          Ahead     : Sense_T;
                          EOA       : Dist_T;
                          MA_M      : Natural;
                          LOA_Speed : Speed_Cms_T)
     with Global => (In_Out => Plan, Input => Steps),
          Pre    => (for all K in 1 .. Steps.Count =>
                       Steps.List (K).Value >= 0)
   is
   begin
      for K in 2 .. Steps.Count loop
         exit when Plan.Speed_Count
                     >= EVC_DMI_Port.Max_Planning_Speeds - 1;
         declare
            F : constant Dist_T :=
              (if Steps.List (K).Value < Steps.List (K - 1).Value
               then Train.Max_Front else Train.Min_Front);
            D : constant Natural :=
              Metres_Ahead (Ahead, F, A (Ahead, Steps.List (K).Start),
                            65_535);
         begin
            if Steps.List (K).Start > A (Ahead, F)
              and then Steps.List (K).Start < A (Ahead, EOA)
              and then D <= 32_000
            then
               Plan.Speed_Count := Plan.Speed_Count + 1;
               Plan.Speeds (Plan.Speed_Count) :=
                 (Dist  => Unsigned_16 (D),
                  Speed => Unsigned_16
                    (Natural'Min (Kmh (Steps.List (K).Value), 400)));
            end if;
         end;
      end loop;
      if MA_M <= 32_000
        and then Plan.Speed_Count < EVC_DMI_Port.Max_Planning_Speeds
      then
         Plan.Speed_Count := Plan.Speed_Count + 1;
         Plan.Speeds (Plan.Speed_Count) :=
           (Dist  => Unsigned_16 (MA_M),
            Speed => Unsigned_16
              (Natural'Min (Kmh (LOA_Speed), 400)));
      end if;
   end Plan_Speeds;

   --  The planning symbols of the end of a track condition (PL3, PL4,
   --  PL7, PL8, PL18, PL20 of ERA_ERTMS_015560 8.3.4, the PL_End of
   --  EVC_Track_Conditions: the end of a powerless section, of the main
   --  power switch off, of the air tightness)
   function End_Order (Symbol : Natural) return Boolean is
     (Symbol in 3 | 4 | 7 | 8 | 18 | 20);

   --  The planning symbols of the sound horn (PL24) and of the radio hole
   --  (PL10), supervised by the estimated front end on the estimated item
   --  (Table 2a: 5.18.9.2, 5.18.5.2)
   function Estimated_Order (Symbol : Natural) return Boolean is
     (Symbol in 10 | 24);

   --  The planning (ERA_ERTMS_015560 8.3): the orders of the track
   --  conditions ahead (3.12.1, 5.18), up to 32 km and before the EOA
   --  (3.15.10.4, as Plan_Gradients); each from the front end its
   --  supervision takes (3.15.10.2, Table 2a) to the location item
   --  EVC_Track_Conditions gives: a start from the max safe front end, an
   --  end from the min safe one, the horn and the radio hole from the
   --  estimated one. Decision: the end of a condition, supervised by the
   --  min safe rear end (5.18.2.5, 5.18.6.4), is shown from the min safe
   --  front end: the planning's distances are from the train front (DMI
   --  8.3), where the condition ends on the track
   --  @req 3.15.10.2, 3.15.10.4
   procedure Plan_Orders (Train  : Train_Frame_T;
                          Ahead  : Sense_T;
                          EOA    : Dist_T;
                          Orders : EVC_Track_Conditions.Orders_T)
     with Global => (In_Out => Plan)
   is
   begin
      for I in 1 .. Orders.Count loop
         exit when Plan.Order_Count = EVC_DMI_Port.Max_Planning_Orders;
         declare
            Sym : constant Natural := Orders.List (I).Symbol;
            D : constant Natural :=
              Metres_Ahead (Ahead,
                            (if End_Order (Sym) then Train.Min_Front
                             elsif Estimated_Order (Sym) then Train.Est_Front
                             else Train.Max_Front),
                            Orders.List (I).At_X, 65_535);
         begin
            if D <= 32_000
              and then A (Ahead, Orders.List (I).At_X) < A (Ahead, EOA)
            then
               Plan.Order_Count := Plan.Order_Count + 1;
               Plan.Orders (Plan.Order_Count) :=
                 (Symbol => Unsigned_8 (Orders.List (I).Symbol),
                  Dist   => Unsigned_16 (D));
            end if;
         end;
      end loop;
   end Plan_Orders;

   --  The planning (ERA_ERTMS_015560 8.3) for MSG_PLANNING: due when the
   --  MRSP is supervised (Supervise), an MA is and the position is valid;
   --  the EOA the closer of the MA's and the temporary one (Temporary)
   --  @req 3.15.10.1, 3.15.10.2, 3.15.10.4, 3.15.10.5
   procedure Build_Planning (Train     : Train_Frame_T;
                             Ahead     : Sense_T;
                             Supervise : Boolean;
                             MA_R      : Movement_Authority_T;
                             G_Steps   : Steps_T;
                             Default_G : Gradient_T;
                             Orders    : EVC_Track_Conditions.Orders_T;
                             Temporary : Temporary_Target_T)
     with Global => (Output => (Plan, Plan_Due), Input => Steps),
          Pre  => Sorted (Steps) and then Sorted (G_Steps)
                  and then (for all K in 1 .. Steps.Count =>
                              Steps.List (K).Value >= 0)
   is
   begin
      Plan := (others => <>);
      Plan_Due := Supervise and then MA_R.Present and then Train.Valid;
      if Plan_Due then
         declare
            Front : constant Dist_T := Train.Est_Front;
            --  3.15.10.5: the closest of the temporary EOA and the EOA
            Closer : constant Boolean :=
              Temporary.Present
              and then A (Ahead, Temporary.EOA) < A (Ahead, MA_R.EOA);
            EOA   : constant Dist_T :=
              (if Closer then Temporary.EOA else MA_R.EOA);
            LOA_Speed : constant Speed_Cms_T :=
              (if Closer then 0 else MA_R.LOA_Speed);
            --  3.15.10.2: an EOA from the estimated front end, an LOA
            --  (an EBD based target) from the max safe one
            MA_M  : constant Natural :=
              Metres_Ahead (Ahead, (if LOA_Speed > 0
                                    then Train.Max_Front else Front),
                            EOA, 65_534);
         begin
            Plan_Head (Train, Ahead, Front, MA_M, G_Steps, Default_G);
            --  the gradient at the front, then its changes ahead
            Plan_Gradients (Ahead, Front, EOA, G_Steps, Default_G);
            --  the MRSP ahead up to the EOA, then the EOA or the LOA
            Plan_Speeds (Train, Ahead, EOA, MA_M, LOA_Speed);
            --  the orders of the track conditions ahead
            Plan_Orders (Train, Ahead, EOA, Orders);
         end;
      end if;
   end Build_Planning;

   --  The first Indication location of the planning, in metres
   --  (No_Distance: none)
   --  @req 3.15.10.3.1
   procedure Set_Planning_Indication (Present : Boolean; Dist_Cm : Natural)
     with Refined_Global => (In_Out   => Plan, Input => Plan_Due,
                             Proof_In => Snap)
   is
   begin
      if Plan_Due and then Present then
         Plan.Indication_Dist := Unsigned_16 (Natural'Min (Dist_Cm / 100,
                                                          65_534));
      else
         Plan.Indication_Dist := EVC_DMI_Port.No_Distance;
      end if;
   end Set_Planning_Indication;

   --  6. and 7. of Evaluate: the snapshot, the indications of the track
   --  conditions and the planning, from the stores; the parts above in
   --  their order (No_Inline: its locals, the inputs of the PBD and the
   --  gradient steps among them, are not in the frame of Evaluate while
   --  the groups are taken)
   --  @req 3.7.3.1.2, 3.11.8.1, 4.5.2.1, 4.5.2.2 Table
   --  @req 4.5.2.2 Table-footnote {2}, 4.5.2.2 Table-footnote {4}
   procedure Build (T              : Origin_Table_T;
                    Train          : Train_Frame_T;
                    Mode_Speed     : Speed_Cms_T;
                    Now_Ms         : Unsigned_64;
                    Special_Active : EVC_Braking.Brakes_T;
                    Additional     : Boolean;
                    Ctx            : Mode_Context_T;
                    Virtual_Last   : Virtual_Limits_T;
                    Work           : in out EVC_Profile.Profile_T)
     with No_Inline,
          Global => (Output => (Sources, Steps, Ceiling, Indicated,
                                Indicated_N, Cond_Due, Plan, Plan_Due,
                                MA_Board, Profile_Overlap, Covered_Flag,
                               Slippery_Flag,
                                Ext, Tun),
                     In_Out => (Snap, Failures, Sent, Sent_N,
                                EVC_Track_Conditions.State,
                                EVC_Track_Description.State,
                                PBD_Last, PBD_Known, Events, Event_N),
                     Input  => (Driver_Slippery, EVC_Odometry.State,
                                EVC_Train_Data.State,
                                EVC_National_Values.State,
                                EVC_Movement_Authority.State,
                                EVC_Config.State)),
          Post => Snap.MRSP.Count = Steps.Count
                  and then Sorted (Steps)
                  and then Below (Steps, Sources, 0, Ceiling)
                  and then (for all K in 1 .. Snap.MRSP.Count =>
                              A (Snap.Train.Ahead,
                                 Snap.MRSP.Segments (K).Start)
                                = Steps.List (K).Start
                              and then Snap.MRSP.Segments (K).Speed
                                         = Steps.List (K).Value)
                  and then (if Snap.MA.Present
                            then A (Snap.Train.Ahead, Snap.MA.SvL)
                                   >= A (Snap.Train.Ahead, Snap.MA.EOA))
                  and then Snap.Gradients.Count >= 1
                  and then (for all K in 1 .. Snap.Gradients.Count - 1 =>
                              A (Snap.Train.Ahead,
                                 Snap.Gradients.Segments (K).Start)
                                < A (Snap.Train.Ahead,
                                     Snap.Gradients.Segments (K + 1).Start))
                  and then Built
                             = Built_T'(Supervise  =>
                                          Curve_Mode (Ctx.Mode)
                                          and then
                                            (EVC_Train_Data.Valid
                                             or else
                                             EVC_Train_Data.Manoeuvre_Set),
                                        Mode_Speed => Mode_Speed,
                                        Has_MRSP   => True)
   is
      --  (the MA is not copied, EVC_Movement_Authority.MA_Present)
      MA_Present : constant Boolean := EVC_Movement_Authority.MA_Present;
      MA_Sense   : constant Sense_T := EVC_Movement_Authority.MA_Sense;
      --  the installation configuration (EVC_Config)
      Configuration : constant EVC_Config.Config_T := EVC_Config.Current;
      Ahead    : constant Sense_T :=
        (if MA_Present then MA_Sense else Train.Sense);
      Data     : constant Train_Data_T := EVC_Train_Data.Data;
      NV       : constant National_Values_T :=
        EVC_National_Values.Current.Values;
      G_Steps  : Steps_T;
      Default_Known : constant Boolean :=
        EVC_Track_Description.Default_Gradient_Known;
      Default_G : constant Gradient_T :=
        (if Default_Known then EVC_Track_Description.Default_Gradient
         else 0);
      Orders   : EVC_Track_Conditions.Orders_T;
      MA_R     : Movement_Authority_T;
      --  4.5.2 Figure 1 (EVC_Modes)
      Mode     : constant EVC_Modes.Mode_T := Ctx.Mode;
      With_MA  : constant Boolean :=
        EVC_Modes.MA_Mode (Mode) or else EVC_Modes."=" (Mode, EVC_Modes.M_SM);
      --  6.6.2.1.3: the TSR row of Table 2a replaced in FS and OS
      TSR_Estimated : constant Boolean :=
        Ctx.TSR_Estimated
        and then (EVC_Modes."=" (Mode, EVC_Modes.M_FS)
                  or else EVC_Modes."=" (Mode, EVC_Modes.M_OS));
   begin
      Build_Train (T, Train, Ahead, Data, NV, Mode_Speed, Configuration, Ctx);
      Build_PBD (Train, Special_Active, Additional, Configuration, Work);
      Build_Speed_Sources (T, Ahead, Data.Length, Mode, TSR_Estimated);
      Build_MRSP (T, Ahead, Data.Length, Data.Max_Speed, Mode, Mode_Speed,
                  TSR_Estimated, Snap.MRSP);
      Build_Gradients (T, Ahead, Default_Known, Default_G, Snap.Gradients,
                       G_Steps);
      Build_MA (T, Ahead, NV.V_NVREL, Data.Length, Mode, With_MA, MA_R,
                Snap.MA, Snap.Inhibitions, Snap.Supervise);
      Build_Mode_Conditions (T, Train, Ahead);
      Build_Trip_Margin (Train, Ahead, MA_R, Snap.Extra.Trip_Margin);
      Build_Temporary (T, Train, Ahead, With_MA, Snap.Temporary, Snap.LX);
      Build_Track_Conditions (T, Train, Now_Ms, Virtual_Last, Orders,
                              Snap.Virtual);
      Build_LX_Indications (T, Train, Ahead);
      Build_Track_Cond_Due;
      Build_Planning (Train, Ahead, Snap.Supervise, MA_R, G_Steps,
                      Default_G, Orders, Snap.Temporary);
   end Build;

   --  3.16.3.4.5 b): the service brake of the supervision of the safe
   --  radio connection initiated and no new message until standstill:
   --  the location based information shortened to the current position
   --  (A.3.4.1.2 i), and a deletion of A.3.4 that asks for an MA
   --  (3.8.2.5.1, MA_Timer_Deletion). Decision: the service brake seen
   --  commanded in an earlier cycle and the train at standstill now; a
   --  service brake ended while moving was released by a new message
   --  (3.14.1.7), one never seen (the train at standstill already when
   --  T_NVCONTACT passes) shortens nothing
   --  @req 3.16.3.4.5 b), 3.8.2.5.1
   procedure Contact_Shortening (T     : Origin_Table_T;
                                 Train : Train_Frame_T)
     with Global => (Input  => (EVC_Sessions.Contact, EVC_Odometry.State),
                     In_Out => (Contact_Braking, Timer_Deletion,
                                EVC_Track_Description.State,
                                EVC_Movement_Authority.State,
                                EVC_Track_Conditions.State,
                                EVC_Text_Messages.State,
                                EVC_National_Values.State,
                                Events, Event_N, Cut))
   is
      O : EVC_Movement_Authority.Outcome_T;
   begin
      if Contact_Braking and then EVC_Odometry.Standstill then
         EVC_Movement_Authority.Shorten_To_Train (Train, O);
         Apply (T, O);
         Timer_Deletion := True;
      end if;
      Contact_Braking := EVC_Sessions.Service_Brake
                         and then not EVC_Odometry.Standstill;
   end Contact_Shortening;

   --  The balise group message consistency reaction (3.16.2.4.4,
   --  3.16.2.5.1) requested in this cycle: the service brake of cause
   --  Cause_Inconsistent without a link (EVC_Position.React_Inconsistent)
   function Message_Reaction return Boolean
     with Global => EVC_Position.State
   is
      use type EVC_Position.Event_Kind_T;
   begin
      for I in 1 .. EVC_Position.Event_Count loop
         pragma Loop_Invariant (True);
         declare
            E : constant EVC_Position.Event_T := EVC_Position.Event (I);
         begin
            if E.Kind = EVC_Position.Linking_Reaction
              and then E.B2 = Unsigned_8 (Q_LINKREACTION_Apply_Service_Brake)
              and then E.B3 = EVC_Position.Cause_Inconsistent
              and then E.B4 = 0
            then
               return True;
            end if;
         end;
      end loop;
      return False;
   end Message_Reaction;

   --  3.16.2.6.2, 3.16.2.7.1.1: the service brake of a linking reaction
   --  (EVC_Position.Reaction 1) and the train at standstill since: the
   --  location based information shortened to the current position as
   --  for 3.16.3.4.5 b) (A.3.4.1.2 i), and an MA requested (3.8.2.5.1:
   --  g), h), l) and m) are not among its exceptions). The brake is
   --  commanded in the modes of EVC_Procedures.Evaluate:
   --  EVC_Modes.Linking_Check_Mode for a linking reaction,
   --  EVC_Modes.Message_Reaction_Mode for an inconsistent message
   --  (Message_Reaction).
   --  The brake requested in an earlier cycle and the train at
   --  standstill now, also a request made while the train stood
   --  (3.16.2.4.4.2: "when the train has reached standstill", no
   --  exception for a train already standing; the user, 2026-12-18). The
   --  service brake of an inconsistent message is such a reaction
   --  (EVC_Position.React_Inconsistent), shortened here: A.3.4.1.2 g)
   --  and m) share the column of h) and i) in Table A.3.4
   --  @req 3.16.2.6.2, 3.16.2.4.4.2, 3.16.2.5.2, 3.8.2.5.1
   procedure Linking_Shortening (T     : Origin_Table_T;
                                 Train : Train_Frame_T;
                                 Mode  : EVC_Modes.Mode_T)
     with Global => (Input  => (EVC_Position.State, EVC_Odometry.State),
                     In_Out => (Linking_Braking, Timer_Deletion,
                                EVC_Track_Description.State,
                                EVC_Movement_Authority.State,
                                EVC_Track_Conditions.State,
                                EVC_Text_Messages.State,
                                EVC_National_Values.State,
                                Events, Event_N, Cut),
                     Proof_In => Snap)
   is
      O : EVC_Movement_Authority.Outcome_T;
   begin
      if Linking_Braking and then EVC_Odometry.Standstill then
         EVC_Movement_Authority.Shorten_To_Train (Train, O);
         Apply (T, O);
         Timer_Deletion := True;
         Linking_Braking := False;
      end if;
      Arm_Reaction_Shortening (Mode);
   end Linking_Shortening;

   procedure Arm_Reaction_Shortening (Mode : EVC_Modes.Mode_T)
     with Refined_Global => (Input    => EVC_Position.State,
                             In_Out   => Linking_Braking,
                             Proof_In => Snap)
   is
   begin
      if EVC_Position.Linking_Reaction_Requested
        and then EVC_Position.Reaction = Q_LINKREACTION_Apply_Service_Brake
        and then (EVC_Modes.Linking_Check_Mode (Mode)
                  or else (EVC_Modes.Message_Reaction_Mode (Mode)
                           and then Message_Reaction))
      then
         Linking_Braking := True;
      end if;
   end Arm_Reaction_Shortening;

   --  4.4.21.1.12: the safe consist length of the external source (TIU
   --  input 15) becomes unavailable in SM, or in SB with the default
   --  Train Data of Supervised Manoeuvre: the location based information
   --  shortened to the current position at once at standstill, else the
   --  service brake (Consist_Brake, EVC_Procedures) and the shortening at
   --  standstill, which releases the brake (3.14.1.7.6); an MA requested
   --  (3.8.2.5.1: A.3.4.1.2 o) is not among its exceptions).
   --  Decision: the modes are those of 4.4.21 (SM) and SB once the SM's
   --  default Train Data are set (EVC_Train_Data.Manoeuvre_Set): the
   --  only states in which the consist is the train's length
   --  @req 4.4.21.1.12, 3.14.1.7.6
   procedure Consist_Shortening (T     : Origin_Table_T;
                                 Train : Train_Frame_T;
                                 Mode  : EVC_Modes.Mode_T)
     with Global => (Input  => (EVC_Train_Data.State, EVC_Odometry.State),
                     Output => Consist_Loss,
                     In_Out => (Consist_Braking, Consist_Was, Timer_Deletion,
                                EVC_Track_Description.State,
                                EVC_Movement_Authority.State,
                                EVC_Track_Conditions.State,
                                EVC_Text_Messages.State,
                                EVC_National_Values.State,
                                Events, Event_N, Cut))
   is
      use type EVC_Modes.Mode_T;
      Now  : constant Boolean := EVC_Train_Data.Consist_Available;
      Lost : constant Boolean :=
        Consist_Was and then not Now
        and then (Mode = EVC_Modes.M_SM
                  or else (Mode = EVC_Modes.M_SB
                           and then EVC_Train_Data.Manoeuvre_Set));
      O    : EVC_Movement_Authority.Outcome_T;
   begin
      Consist_Was := Now;
      Consist_Loss := Lost;
      if Lost and then not EVC_Odometry.Standstill then
         Consist_Braking := True;
      elsif (Lost or else Consist_Braking) and then EVC_Odometry.Standstill
      then
         EVC_Movement_Authority.Shorten_To_Train (Train, O);
         Apply (T, O);
         Timer_Deletion := True;
         Consist_Braking := False;
      end if;
   end Consist_Shortening;

   --  The shortenings at standstill after a service brake: of the contact
   --  supervision (3.16.3.4.5 b), of a linking reaction (3.16.2.6.2) and
   --  of the safe consist length lost (4.4.21.1.12)
   procedure Brake_Shortenings (T     : Origin_Table_T;
                                Train : Train_Frame_T;
                                Mode  : EVC_Modes.Mode_T)
     with Global => (Input  => (EVC_Sessions.Contact,
                                EVC_Position.State,
                                EVC_Odometry.State, EVC_Train_Data.State),
                     Output => Consist_Loss,
                     In_Out => (Contact_Braking, Linking_Braking,
                                Consist_Braking, Consist_Was,
                                Timer_Deletion,
                                EVC_Track_Description.State,
                                EVC_Movement_Authority.State,
                                EVC_Track_Conditions.State,
                                EVC_Text_Messages.State,
                                EVC_National_Values.State,
                                Events, Event_N, Cut),
                     Proof_In => Snap)
   is
   begin
      Contact_Shortening (T, Train);
      Linking_Shortening (T, Train, Mode);
      Consist_Shortening (T, Train, Mode);
   end Brake_Shortenings;

   --  3.18.3.8: the train length of the valid Train Data increased: the
   --  track description in rear of the former min safe rear end is
   --  unknown. Decision: what ends behind it is deleted, the profiles
   --  (EVC_Track_Description) and the track conditions alike, as A.3.1
   --  deletes behind the train without its 300 m (the Rear given to
   --  Delete_Behind is shifted ahead by Keep_In_Rear for that). Without
   --  valid Train Data with the safe consist length, the same for its max
   --  length opposite to the orientation (Behind of the frame). Decision:
   --  two former lengths, each compared with the last of its own source
   --  (a change of source is no increase: the Train Data's validation or
   --  the consist's arrival is a new length, not a longer one), the
   --  consist's kept while it is unavailable as its values are
   --  (3.18.3.2.5). Then A.3.1: what ends more than 300 m behind the
   --  train deleted
   --  @req 3.18.3.8
   procedure Delete_Behind_Former (T : Origin_Table_T; Train : Train_Frame_T)
     with Global => (In_Out => (Former_Length, Former_Behind,
                                EVC_Track_Description.State,
                                EVC_Movement_Authority.State,
                                EVC_Track_Conditions.State))
   is
      Keep : constant Length_T := EVC_Track_Description.Keep_In_Rear;
   begin
      if Train.Valid and then Train.Length > 0 then
         if Former_Length > 0 and then Train.Length > Former_Length then
            declare
               Rear : constant Dist_T :=
                 A (Train.Sense,
                    Sum (A (Train.Sense, Train.Min_Rear),
                         Clamp (Train.Length - Former_Length + Keep)));
            begin
               EVC_Track_Description.Delete_Behind (T, Rear);
               EVC_Track_Conditions.Delete_Behind (T, Rear, Keep);
            end;
         end if;
         Former_Length := Train.Length;
      end if;
      --  3.18.3.8 second case: the max safe consist length opposite to
      --  the orientation increased, from the min safe rear end of 3.6.1.7
      if Train.Valid and then Train.Behind > 0 then
         if Former_Behind > 0 and then Train.Behind > Former_Behind then
            declare
               Rear : constant Dist_T :=
                 A (Train.Sense,
                    Sum (A (Train.Sense, Train.Consist_Rear),
                         Clamp (Train.Behind - Former_Behind + Keep)));
            begin
               EVC_Track_Description.Delete_Behind (T, Rear);
               EVC_Track_Conditions.Delete_Behind (T, Rear, Keep);
            end;
         end if;
         Former_Behind := Train.Behind;
      end if;
      if Train.Valid then
         EVC_Track_Description.Delete_Behind (T, Train.Min_Rear);
         EVC_Movement_Authority.Delete_Behind (T, Train.Min_Rear, Keep);
         EVC_Track_Conditions.Delete_Behind (T, Train.Min_Rear, Keep);
      end if;
   end Delete_Behind_Former;

   --  3.9.3.5: the location of the order of a packet 133 placed, reached
   --  by the estimated front end (decision: as the level transition
   --  location of 5.10.3); the origin it refers to kept while it waits
   --  @req 3.9.3.5
   procedure Reach_RIU_Order (T     : Origin_Table_T;
                              Train : Train_Frame_T;
                              Marks : in out Origin_Marks_T)
     with Global => (In_Out => (EVC_Sessions.State, Cut))
   is
   begin
      if Cut.RIU then
         Delete_RIU_Orders (T, Cut.X);
         Cut.RIU := False;
      end if;
      for I in EVC_Sessions.RIU_Order_Index_T loop
         pragma Loop_Invariant (True);
         if EVC_Sessions.RIU_Order_Placed (I) then
            declare
               L : constant Location_T := EVC_Sessions.RIU_Order_At (I);
               S : constant Sense_T := EVC_Sessions.RIU_Order_Sense (I);
            begin
               if Train.Valid
                 and then A (S, Train.Est_Front)
                          >= A (S, Frame (T, L, Estimated_Item))
               then
                  EVC_Sessions.RIU_Order_Reached (I);
               else
                  Mark (L, Marks);
               end if;
            end;
         end if;
      end loop;
   end Reach_RIU_Order;

   --  The origins of the information held for a location: the national
   --  values waiting for theirs (3.18.2.3), the loop area of the stored
   --  EOLM and of the one of this cycle (3.4.5.1.5)
   procedure Mark_Held (Marks : in out Origin_Marks_T)
     with Global => (Input => (EVC_National_Values.State, EVC_Loop.State,
                               EOLM_New, EOLM_Got))
   is
   begin
      if EVC_National_Values.Pending then
         Mark (EVC_National_Values.Pending_At, Marks);
      end if;
      EVC_Loop.Mark (Marks);
      if EOLM_New then
         Mark (EOLM_Got.Start_At, Marks);
      end if;
   end Mark_Held;

   procedure Evaluate (Now_Ms         : Unsigned_64;
                       Mode_Speed     : Speed_Cms_T;
                       Work           : in out EVC_Profile.Profile_T;
                       Special_Active : EVC_Braking.Brakes_T :=
                         (others => False);
                       Additional     : Boolean := False;
                       Context        : Mode_Context_T := (others => <>);
                       Virtual_Last   : Virtual_Limits_T :=
                         (others => <>))
   is
      --  the origins of the infill information added by Take_Group
      T     : Origin_Table_T := Origin_Table;
      Train : constant Train_Frame_T := Train_Frame;
      O     : EVC_Movement_Authority.Outcome_T;
      Marks : Origin_Marks_T := (others => False);
      --  the X operated before the groups of the cycle
      X_0   : constant EVC_System_Version.Major_T :=
        EVC_System_Version.Operated;
   begin
      Event_N := 0;
      Short_Refused := False;
      TAF_L2_New := False;
      EOLM_New := False;

      --  1. 3.11.5.10
      if EVC_Position.Orientation_Known then
         if Orient_Seen and then EVC_Position.Orientation /= Last_Orient
           and then EVC_Track_Description.TSR_Count > 0
         then
            EVC_Track_Description.Delete_TSRs;
            Record_Event (Info_TSR, Change_Orientation, 0);
         end if;
         Last_Orient := EVC_Position.Orientation;
         Orient_Seen := True;
      end if;

      --  2. the groups of the cycle; 4.8.5.4 a): the
      --  balise transition buffer deleted when the level its sets are
      --  kept for is no longer announced (the order deleted or replaced
      --  by one to another level; at the transition the buffer was
      --  released before)
      if Balise_Buffer.Count > 0
        and then not (EVC_Levels.Announced
                      and then EVC_Modes."="
                                 (EVC_Levels.Announced_Level,
                                  Balise_Buffer.Info (1).For_Level))
      then
         Balise_Buffer.Delete_All;
      end if;
      Take_Groups (T, Train, Context, Now_Ms);
      --  then the radio messages of the cycle
      Take_Radio_Messages (T, Train, Context, Now_Ms);

      --  3. the timers of the MA
      EVC_Movement_Authority.Supervise (T, Train, Now_Ms, O);
      Apply (T, O);
      Timer_Deletion := O.Delete
                        and then (O.Section_Expired /= 0 or else O.End_Expired
                                  or else O.Overlap_Expired
                                  or else O.LOA_Expired);
      Brake_Shortenings (T, Train, Context.Mode);

      --  4. 3.18.2.3: the national values waiting for their location
      if EVC_National_Values.Pending and then Train.Valid then
         declare
            L : constant Location_T := EVC_National_Values.Pending_At;
            S : constant Sense_T :=
              (if L.Origin /= 0 and then T (L.Origin).Used
               then T (L.Origin).Sense else Train.Sense);
         begin
            if A (S, Train.Est_Front)
               >= A (S, Frame (T, L, Estimated_Item))
            then
               EVC_National_Values.Apply_Pending;
               Record_Event (Info_National_Values, Change_Applicable, 0);
            end if;
         end;
      end if;

      Reach_RIU_Order (T, Train, Marks);

      --  5. A.3.1: behind the train; the origins no longer used
      Delete_Behind_Former (T, Train);
      EVC_Track_Description.Mark (Marks);
      EVC_Movement_Authority.Mark (Marks);
      EVC_Track_Conditions.Mark (Marks);
      EVC_Levels.Mark (Marks);
      --  the origins of the sets of the transition
      --  buffer
      for S in 1 .. Balise_Buffer.Count loop
         pragma Loop_Invariant (True);
         if Balise_Buffer.Info (S).Origin /= 0 then
            Marks (Balise_Buffer.Info (S).Origin) := True;
         end if;
      end loop;
      --  the origin of a proposed MA, taken once granted
      if Proposal_Origin /= 0 then
         Marks (Proposal_Origin) := True;
      end if;
      Mark_Held (Marks);
      for I in EVC_Origins.Index_T loop
         if EVC_Origins.Is_Used (I) and then not Marks (I) then
            EVC_Origins.Release (I);
         end if;
      end loop;

      --  6., 7. (3.17.2.5: by the X operated since an order of the cycle)
      Build (T, Train, Mode_Speed, Now_Ms, Special_Active, Additional,
             Version_Context (Context, X_0), Virtual_Last, Work);
      --  3.13.11.8: T_MAR of the MA request parameters
      Snap.Extra.T_MAR := Time_Ms_T (EVC_Radio_Info.T_MAR_Ms);
      Snap.Extra.MAR_Known := EVC_Radio_Info.MAR_Known;
      --  3.8.6.1 b): the proposed shortened MA
      Snap.Extra.Proposal := Proposal;
      pragma Assert (Built_For (Context.Mode, Mode_Speed));
   end Evaluate;

   --  4.8.5.5, 4.8.5.6
   procedure Evaluate_Released (First   : Positive;
                                Now_Ms  : Unsigned_64;
                                Context : Mode_Context_T)
   is
      T     : constant Origin_Table_T := Origin_Table;
      Train : constant Train_Frame_T := Train_Frame;
      Room  : Room_T;
   begin
      Refused_M := (others => (others => <>));
      Short_Refused := False;
      for I in First .. EVC_Radio_Info.Count loop
         pragma Loop_Invariant (True);
         declare
            Was : constant Cut_T := Cut;
         begin
            Cut.Due := False;
            MA_Q (I) := False;
            --  the room of the radio path (Radio_Room), its refusal
            --  reported by EVC_Core.Stored after the release
            Radio_Room (I, T, Context, False, 0, Room);
            if Room /= Room_None then
               Take_Radio (I, T, Train, Context, Now_Ms);
               Note_Unstored (Room, MA_Q (I), Msg_Count);
            end if;
            Take_Radio_Cut (I, Was);
         end;
      end loop;
      --  4.8.5.6 a), c): the mode machine of this cycle judges the
      --  released information (4.6.3 [25], the level switches to 2 with
      --  the MA, SSP and gradient on-board), not the conditions built
      --  before the release
      Build_Mode_Conditions
        (T, Train,
         (if EVC_Movement_Authority.MA_Present
          then EVC_Movement_Authority.MA_Sense else Train.Sense));
   end Evaluate_Released;

   function Balise_Buffered return Natural is (Balise_Buffer.Count)
     with Refined_Global => Balise_Buffer.State;

   function Balise_Set_Packets (S : Positive) return Natural is
     (Balise_Buffer.Info (S).Count)
     with Refined_Global => Balise_Buffer.State;

   function Balise_Set_Kind (S, P : Positive)
     return ETCS_Catalogue.Packet_Kind_T
   is (Balise_Buffer.Kind (S, P))
     with Refined_Global => Balise_Buffer.State;

   function Balise_Set_Group (S : Positive)
     return EVC_Balise_Groups.Identity_T
   is (Balise_Buffer.Info (S).Group)
     with Refined_Global => Balise_Buffer.State;

   function Balise_Set_Sense (S : Positive) return Sense_T is
     (Balise_Buffer.Info (S).Sense)
     with Refined_Global => Balise_Buffer.State;

   function Balise_Set_Infill (S, P : Positive) return Boolean is
     (Balise_Buffer.Infill (S, P))
     with Refined_Global => Balise_Buffer.State;

   function Balise_Set_Has_Named (S : Positive) return Boolean is
     (Balise_Buffer.Named (S).Valid)
     with Refined_Global => Balise_Buffer.State;

   function Balise_Set_Named (S : Positive)
     return EVC_Balise_Groups.Identity_T
   is (Balise_Buffer.Named (S).Id)
     with Refined_Global => Balise_Buffer.State;

   --  the origin's estimated position (its offset 0), the frame
   --  position 0 when the origin is no longer known
   function Balise_Set_X (S : Positive) return Dist_T is
     (Frame (Origin_Table,
             (Origin => Balise_Buffer.Info (S).Origin, Offset => 0),
             Estimated_Item))
     with Refined_Global => (Balise_Buffer.State, EVC_Origins.State);

   procedure Open_Balise_Packet (S, P : Positive;
                                 R    : in out ETCS_Bits.Reader)
     with Refined_Global => Balise_Buffer.State
   is
   begin
      Balise_Buffer.Open (S, P, R);
   end Open_Balise_Packet;

   function Balise_Oldest_Ms return Unsigned_64 is
     (Balise_Buffer.Info (1).Start_Ms)
     with Refined_Global => Balise_Buffer.State;

   procedure Delete_Oldest_Balise_Set
     with Refined_Global => (In_Out   => Balise_Buffer.State,
                             Proof_In => Snap)
   is
   begin
      Balise_Buffer.Delete_Oldest;
   end Delete_Oldest_Balise_Set;

   --  4.8.5.5, 4.8.5.6
   procedure Release_Balise_Set (Now_Ms  : Unsigned_64;
                                 Context : Mode_Context_T;
                                 Refused : out Boolean)
     with Refined_Global =>
            (In_Out => (EVC_Track_Description.State,
                        EVC_Movement_Authority.State,
                        EVC_Track_Conditions.State,
                        EVC_Text_Messages.State,
                        EVC_National_Values.State,
                        EVC_Levels.State, EVC_Sessions.State,
                        EVC_LS_Display.State,
                        Events, Event_N, Cut, Msg_Count,
                        Balise_Buffer.State,
                        TAF_L2_New, TAF_L2_Loc, EOLM_New, EOLM_Got,
                        EVC_Origins.State, Refused_Id),
             Output => (MA_Board, Profile_Overlap, Covered_Flag,
                        Slippery_Flag, Short_Refused),
             Input  => (EVC_Position.State, EVC_Radio_Info.State,
                        EVC_Odometry.State, EVC_Train_Data.State,
                        Group_Country))
   is
      T     : Origin_Table_T := Origin_Table;
      Train : constant Train_Frame_T := Train_Frame;
      Fits  : Boolean;
   begin
      Short_Refused := False;
      Take_Balise_Set (1, T, Train, Context, Now_Ms, Fits);
      --  a shortened MA of the set left unstored: the reaction of a
      --  refused set (decision: the user, 2026-12-17)
      Refused := not Fits or else Short_Refused;
      Balise_Buffer.Delete_Oldest;
      Build_Mode_Conditions
        (T, Train,
         (if EVC_Movement_Authority.MA_Present
          then EVC_Movement_Authority.MA_Sense else Train.Sense));
   end Release_Balise_Set;

   procedure Train_Data_Shortening (Changed : Boolean) is
      O : EVC_Movement_Authority.Outcome_T;
   begin
      if Changed and then EVC_Odometry.Standstill then
         EVC_Movement_Authority.Shorten_To_Train (Train_Frame, O);
         Apply (EVC_Profiles.Origin_Table, O);
         --  3.8.2.5.1: j) is not among the exceptions, an MA requested
         Timer_Deletion := True;
      end if;
   end Train_Data_Shortening;

end EVC_Stored_Information;
