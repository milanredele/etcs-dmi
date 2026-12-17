--  ETCS on-board (EVC)
--  The train position, implementation.

pragma Unevaluated_Use_Of_Old (Allow);

with ETCS_Catalogue;
with EVC_Air_Gap;
with ETCS_Track_Packets.P5;
with ETCS_Track_Packets.P136;
with ETCS_Track_Packets.P79;
with EVC_Bytes;

package body EVC_Position
  with SPARK_Mode => On,
       Refined_State => (State => (Orient,
                                   Orient_Known,
                                   Cab_In,
                                   Pos_Status,
                                   Reported_Status,
                                   LRBG_A,
                                   Prev_A,
                                   SOLR_A,
                                   Recent,
                                   Recent_Next,
                                   Unlinked,
                                   Unlinked_Next,
                                   Seq_Counter,
                                   Links,
                                   Linking_New,
                                   Linking_Rank,
                                   Eval_Rank,
                                   Radio_Ranks,
                                   Pending_Rank,
                                   Passage,
                                   Pending,
                                   Pending_Stamp,
                                   Pending_Detected,
                                   Pending_N,
                                   Events,
                                   Event_N,
                                   Reaction_Flag,
                                   Reaction_Value,
                                   Unexpected_Flag,
                                   Missed_Flag,
                                   Missed_Last,
                                   Repos_Watch,
                                   Odo_Reported,
                                   Cold_Reported,
                                   Geo_Refs,
                                   Geo_Current,
                                   Geo_Value,
                                   Geo_Valid,
                                   Params_Stored,
                                   T_Cycloc_Ms,
                                   D_Cycloc,
                                   M_Loc,
                                   Locations,
                                   Border,
                                   Last_Report_Ms,
                                   Now_Seen,
                                   Last_Report_Travel,
                                   Immediate_Pending,
                                   Triggers,
                                   Last_Standstill,
                                   Last_Mode,
                                   Last_Level,
                                   Mode_Seen,
                                   Train_Length,
                                   Length_Known,
                                   Taken_List,
                                   Taken_N,
                                   Taken_Tels,
                                   Taken_Tel_N,
                                   Passage_Ms,
                                   Passage_Ignored,
                                   Previous_Ms,
                                   Antenna_Offset,
                                   Manoeuvre,
                                   Gamma,
                                   Accept_Linking,
                                   Accept_Infill_Linking,
                                   Accept_Geo,
                                   Check_Linking,
                                   Crossed_Link,
                                   Crossed_Ref,
                                   Crossed_Of,
                                   Crossed_Ms,
                                   Crossed_Wait_Ms,
                                   Held,
                                   Ignore_Groups))
is

   use type ETCS_Catalogue.Packet_Kind_T;
   use type EVC_Odometry.Cold_T;

   --  State

   --  3.6.2.2.2 c): the LRBGs last passed, with what the position report
   --  based on two balise groups needs (3.4.2.3.3)
   Max_Recent : constant := 8;
   type Recent_T is record
      A          : Anchor_T := (others => <>);
      Prev_Known : Boolean := False;
      Prev_Id    : Identity_T := (others => <>);
      --  the direction reference: from the previous LRBG towards A
      Dref       : Direction_T := Unknown;
      --  3.4.2.3.3.7: reported with different previous LRBGs
      Ambiguous  : Boolean := False;
   end record;
   subtype Recent_Index_T is Positive range 1 .. Max_Recent;
   type Recent_Array_T is array (Recent_Index_T) of Recent_T;
   --  (the elements of the cleared lists below: (others => No_X) is
   --  built in place, (others => (others => <>)) in a temporary on the
   --  stack)
   No_Recent : constant Recent_T := (others => <>);
   No_Anchor : constant Anchor_T := (others => <>);

   --  3.6.1.3: the last two unlinked groups passed are ORBGs
   type Unlinked_Array_T is array (1 .. 2) of Anchor_T;

   subtype Pending_Index_T is Positive range 1 .. Max_Pending;
   type Pending_T is array (Pending_Index_T) of ETCS_Telegram.Telegram_T;
   type Stamps_T is array (Pending_Index_T) of Unsigned_32;
   type Ranks_T is array (Pending_Index_T) of Rank_T;
   type Flags_T is array (Pending_Index_T) of Boolean;

   type Events_T is array (1 .. Max_Events) of Event_T;
   No_Event : constant Event_T := (others => <>);

   --  The identity "unknown" of an LRBG or a previous LRBG in a position
   --  report: NID_LRBG and NID_PRVLRBG 16777215 (7.5.1.90, 7.5.1.94), all
   --  24 bits set; NID_BG 16383 alone is for linking information only
   --  (7.5.1.85)
   Unknown_Reported : constant Identity_T := (NID_C => 1023, NID_BG => 16383);

   --  3.6.6: a track kilometre reference
   Max_Geo : constant := 32;
   type Geo_Ref_T is record
      Valid    : Boolean := False;
      Id       : Identity_T := (others => <>);
      --  D_POSOFF, along Sense from the location reference of the group
      Offset   : Length_T := 0;
      Sense    : Sense_T := Plus;
      --  Q_MPOSITION 1: counting upwards in the nominal direction
      Same     : Boolean := True;
      Value    : M_POSITION_T := 0;
      --  the reference group was passed
      Anchored : Boolean := False;
      Ref      : Anchor_T := (others => <>);
   end record;
   type Geo_Array_T is array (1 .. Max_Geo) of Geo_Ref_T;
   No_Geo_Ref : constant Geo_Ref_T := (others => <>);

   --  3.6.5.1.5 c): locations where to report
   Max_Locations : constant := 31;
   type Locations_T is array (1 .. Max_Locations) of Item_T;
   No_Item : constant Item_T := (others => <>);

   --  The installation: the antenna from the cab A end (Plus) and from
   --  the cab B end (Minus), cm (EVC_Config, Set_Antenna)
   type Offsets_T is array (Sense_T) of EVC_Config.Antenna_Offset_T;
   Antenna_Offset     : Offsets_T :=
     (Plus  => EVC_Config.Default.Antenna_To_Cab_A,
      Minus => EVC_Config.Default.Antenna_To_Cab_B);

   --  3.6.1.5.1, 4.4.21.1.7: Fixed, the orientation is that of the last
   --  Supervised Manoeuvre authorisation (Take_Cab keeps it); Moved, the
   --  train position was shifted to the other end of the consist: the
   --  front end is Reach from the antenna along the orientation (cm, the
   --  other side of the antenna when negative) and the confidence
   --  interval is widened by Over and Under (3.6.4.1.5, gamma 1)
   type Manoeuvre_T is record
      Fixed : Boolean := False;
      Moved : Boolean := False;
      Reach : Dist_T := 0;
      Over  : Length_T := 0;
      Under : Length_T := 0;
   end record;
   Manoeuvre          : Manoeuvre_T;

   --  3.6.4.1.5: the gamma terms before the first Supervised Manoeuvre
   --  authorisation (Stand-By without valid Train Data with the safe
   --  consist length, a Supervised Manoeuvre request), set by Set_Gamma;
   --  0 when gamma is 0. From the first authorisation the term is
   --  Manoeuvre's (Gamma_Over)
   type Gamma_T is record
      Over  : Length_T := 0;
      Under : Length_T := 0;
   end record;
   Gamma              : Gamma_T;

   --  packet 5 is accepted
   --  (4.8), the linking consistency is checked (3.4.4.2.1.1 b)
   Accept_Linking     : Boolean := True;
   --  4.8.4.1.1: a packet 5 after a packet 136 of its telegram is infill
   --  information, accepted in FS, AD and LS only
   Accept_Infill_Linking : Boolean := False;
   Check_Linking      : Boolean := True;
   --  3.16.2.3.1.1: the expected window (Crossed_Link, 0 none) whose end
   --  plus the margin the min safe antenna has passed, the cycle's time
   --  when it first did and the time it must stay beyond it; the window
   --  is the link Crossed_Of of the linking referred to Crossed_Ref, so
   --  that a new linking's window under the same index has its own wait
   Crossed_Link       : Natural range 0 .. EVC_Linking.Max_Links := 0;
   Crossed_Ref        : Identity_T := (others => <>);
   Crossed_Of         : EVC_Linking.Link_T := EVC_Linking.No_Link;
   Crossed_Ms         : Unsigned_64 := 0;
   Crossed_Wait_Ms    : Unsigned_64 := 0;
   --  decision (3.16.2.3.1 b) with 3.16.2.3.1.1 and 3.4.4.4.6 b), where
   --  3.4.4.4.5.1 would pass it): the window of the expected group whose
   --  end was reached when new linking information replaced the stored
   --  one, its reaction not yet requested, kept with what its reaction
   --  needs: its first and last possible locations against Ref along
   --  Sense, the link and its index, its wait (Started, from Ms for
   --  Wait_Ms) when it had begun
   type Held_Window_T is record
      Active  : Boolean := False;
      Ref     : Anchor_T := (others => <>);
      Sense   : Sense_T := Plus;
      First   : Dist_T := 0;
      Last    : Dist_T := 0;
      Link    : EVC_Linking.Link_T := EVC_Linking.No_Link;
      Index   : Natural := 0;
      Started : Boolean := False;
      Ms      : Unsigned_64 := 0;
      Wait_Ms : Unsigned_64 := 0;
   end record;
   No_Held            : constant Held_Window_T := (others => <>);
   --  decision (see Held_Window_T): two windows kept, a second linking
   --  taken while the first waits (3.16.2.3.1.1); the first slot holds
   --  the window kept earlier whenever both are active
   subtype Held_Index_T is Positive range 1 .. 2;
   type Held_Pair_T is array (Held_Index_T) of Held_Window_T;
   Held               : Held_Pair_T := (others => No_Held);
   --  packet 79 of a balise group is
   --  accepted (4.8.4.2, e.g. rejected in SH)
   Accept_Geo         : Boolean := True;
   --  3.14.3.6: the information of the
   --  groups read is ignored
   Ignore_Groups      : Boolean := False;

   Orient             : Sense_T := Plus;
   Orient_Known       : Boolean := False;
   Cab_In             : Cab_T := No_Cab;
   Pos_Status         : Status_T := Unknown;
   Reported_Status    : Status_T := Unknown;
   LRBG_A             : Anchor_T;
   Prev_A             : Anchor_T;
   SOLR_A             : Anchor_T;
   Recent             : Recent_Array_T;
   Recent_Next        : Recent_Index_T := 1;
   Unlinked           : Unlinked_Array_T;
   Unlinked_Next      : Positive range 1 .. 2 := 1;
   Seq_Counter        : Natural := 0;
   Links              : EVC_Linking.Linking_T;
   --  A linking was taken in the cycle (the information of its message)
   Linking_New        : Boolean := False;
   --  3.8.5.1.5: the rank of the group's message or radio message of the
   --  cycle it came from
   Linking_Rank       : Rank_T := No_Rank;
   --  the rank of the input that closes the passage being evaluated (the
   --  telegram of the group or of another group, or Rank_End), No_Rank
   --  outside Update
   Eval_Rank          : Rank_T := No_Rank;
   --  the ranks of the radio messages of the cycle (Note_Radio)
   Radio_Ranks        : Radio_Ranks_T := (others => No_Rank);
   --  the rank of each telegram waiting
   Pending_Rank       : Ranks_T := (others => No_Rank);
   Passage            : Passage_T;
   Pending            : Pending_T;
   Pending_Stamp      : Stamps_T := (others => 0);
   --  a balise detected without a decoded telegram (Receive_Detection)
   Pending_Detected   : Flags_T := (others => False);
   Pending_N          : Natural range 0 .. Max_Pending := 0;
   Events             : Events_T;
   Event_N            : Natural range 0 .. Max_Events := 0;
   Reaction_Flag      : Boolean := False;
   Reaction_Value     : Q_LINKREACTION_T := 2;
   Unexpected_Flag    : Boolean := False;
   Missed_Flag        : Boolean := False;
   --  3.16.2.7.1.1: the window of the last group announced by linking was
   --  passed without its group, and no balise was detected since
   Missed_Last        : Boolean := False;
   --  3.16.2.7.2.1: the watch for a second group meeting the criteria of
   --  the repositioning group received: its window's end against the SOLR
   --  it was announced from (held apart from the linking, which the group
   --  usually replaces, 3.16.2.7.2.3), the orientation it was expected in
   type Repos_Watch_T is record
      Active  : Boolean := False;
      Ref     : Anchor_T := No_Anchor;
      Sense   : Sense_T := Plus;
      Last    : Dist_T := 0;
      Nominal : Boolean := True;
      Id      : Identity_T := Unknown_Identity;
   end record;
   No_Watch           : constant Repos_Watch_T := (others => <>);
   Repos_Watch        : Repos_Watch_T := No_Watch;
   Odo_Reported       : Unsigned_8 := 0;
   Cold_Reported      : Boolean := False;
   Geo_Refs           : Geo_Array_T;
   Geo_Current        : Geo_Ref_T;
   Geo_Value          : Natural := 0;
   Geo_Valid          : Boolean := False;
   Params_Stored      : Boolean := False;
   T_Cycloc_Ms        : Unsigned_64 := 0;   -- 0: not periodically
   D_Cycloc           : Length_T := 0;      -- 0: not periodically
   M_Loc              : M_LOC_T := 2;
   Locations          : Locations_T;
   --  3.15.1.3.1 b), c): the RBC/RBC border, for the max safe front end
   --  (1) and the min safe rear end (2); 3.17.2.8 e): for the max safe
   --  front end of the engine (3)
   type Border_T is array (1 .. 3) of Item_T;
   Border             : Border_T := (others => No_Item);
   Last_Report_Ms     : Unsigned_64 := 0;
   --  the time of the last Update
   Now_Seen           : Unsigned_64 := 0;
   Last_Report_Travel : Length_T := 0;
   Immediate_Pending  : Boolean := False;
   Triggers           : Triggers_T := No_Triggers;
   Last_Standstill    : Boolean := True;
   Last_Mode          : Mode_T := M_NP;
   Last_Level         : Level_T := L0;
   Mode_Seen          : Boolean := False;
   Train_Length       : Length_T := 0;
   Length_Known       : Boolean := False;

   --  The groups taken into account in the last Update and the telegrams
   --  of their passages
   type Taken_Array_T is array (1 .. Max_Taken) of Taken_T;
   No_Taken : constant Taken_T := (others => <>);
   type Taken_Tels_T is
     array (1 .. Max_Taken_Telegrams) of ETCS_Telegram.Telegram_T;
   Taken_List  : Taken_Array_T;
   Taken_N     : Natural range 0 .. Max_Taken := 0;
   Taken_Tels  : Taken_Tels_T;
   Taken_Tel_N : Natural range 0 .. Max_Taken_Telegrams := 0;
   --  the Start_Ms of the open passage, and the time of the Update
   --  before the current one
   Passage_Ms  : Unsigned_64 := 0;
   --  3.14.3.6: a balise of the open passage was read while
   --  Ignore_Groups (decision: the group is read during the movement
   --  opposite to the authorised direction when any of its balises is)
   Passage_Ignored : Boolean := False;
   Previous_Ms : Unsigned_64 := 0;

   --  The latest passage of the group Id kept, 0 when none
   function Latest (Id : Identity_T) return Natural
     with Global => (Recent, Recent_Next),
          Post   => Latest'Result <= Max_Recent;

   --  The orientation of the group of A: its own, else the one the RBC
   --  assigned to the passages of the group kept (3.4.2.3.3.6,
   --  Assign_Coordinate_System)
   function Assigned (A : Anchor_T) return Direction_T
     with Global => (Recent, Recent_Next);

   --  Queries

   function Status return Status_T is (Pos_Status)
     with Refined_Global => Pos_Status;
   function Orientation return Sense_T is (Orient)
     with Refined_Global => Orient;
   function Orientation_Known return Boolean is (Orient_Known)
     with Refined_Global => Orient_Known;
   function Active_Cab return Cab_T is (Cab_In)
     with Refined_Global => Cab_In;
   function LRBG return Anchor_T is (LRBG_A)
     with Refined_Global => LRBG_A;
   function Previous_LRBG return Anchor_T is (Prev_A)
     with Refined_Global => Prev_A;
   function SOLR return Anchor_T is (SOLR_A)
     with Refined_Global => SOLR_A;
   function Unlinked_ORBG (I : Positive) return Anchor_T is (Unlinked (I))
     with Refined_Global => Unlinked;
   function Linking return EVC_Linking.Linking_T is (Links)
     with Refined_Global => Links;
   function Pending_Count return Natural is (Pending_N)
     with Refined_Global => Pending_N;
   function Passage_Open return Boolean is (Passage.Open)
     with Refined_Global => Passage;
   function Train_Length_Known return Boolean is (Length_Known)
     with Refined_Global => Length_Known;
   function Length_Of_Train return Length_T is (Train_Length)
     with Refined_Global => Train_Length;
   function Event_Count return Natural is (Event_N)
     with Refined_Global => Event_N;
   function Event (I : Positive) return Event_T is (Events (I))
     with Refined_Global => (Input => Events, Proof_In => Event_N);
   function Linking_Reaction_Requested return Boolean is (Reaction_Flag)
     with Refined_Global => Reaction_Flag;
   function Reaction return Q_LINKREACTION_T is (Reaction_Value)
     with Refined_Global => Reaction_Value;
   function Unexpected_Group_Found return Boolean is (Unexpected_Flag)
     with Refined_Global => Unexpected_Flag;
   function Missed_Group_Found return Boolean is (Missed_Flag)
     with Refined_Global => Missed_Flag;
   function Geo_Known return Boolean is (Geo_Valid)
     with Refined_Global => Geo_Valid;
   function Geo_Metres return Natural is (Geo_Value)
     with Refined_Global => Geo_Value;
   function Report_Triggers return Triggers_T is (Triggers)
     with Refined_Global => Triggers;
   function Report_Parameters_Stored return Boolean is (Params_Stored)
     with Refined_Global => Params_Stored;

   --  3.4.2.3.3.1: the LRBG has no co-ordinate system
   function Report_Kind return Report_Kind_T is
     (if LRBG_A.Valid and then Assigned (LRBG_A) = Unknown
      then Report_P1 else Report_P0)
     with Refined_Global => (LRBG_A, Recent, Recent_Next);

   function Front_Offset (S : Sense_T) return EVC_Config.Antenna_Offset_T
   is
     (Antenna_Offset (S))
     with Refined_Global => Antenna_Offset;

   function Front_X return Dist_T is
     (Advance (EVC_Odometry.Position, Orient,
               (if Manoeuvre.Moved then Manoeuvre.Reach
                else Antenna_Offset (Orient))))
     with Refined_Global => (Orient, Antenna_Offset, Manoeuvre,
                             EVC_Odometry.State);

   --  The frame position of the engine's estimated front end: its end
   --  along the orientation, the consist in front of it in Supervised
   --  Manoeuvre left out (4.4.21.1.7); Front_X when the front end is not
   --  shifted
   function Engine_Front_X return Dist_T is
     (Advance (EVC_Odometry.Position, Orient, Antenna_Offset (Orient)));

   --  Against an anchor, along the orientation
   function Front_From (A : Anchor_T) return Dist_T is
     (Estimated (A, Orient, Front_X))
     with Global => (Orient, Antenna_Offset, Manoeuvre, EVC_Odometry.State);

   --  The odometer's part of the confidence interval against an anchor
   --  (3.6.4.1.2: Q_LOCACC and the over- and under-reading amounts)
   function Over_From (A : Anchor_T) return Length_T is
     (EVC_Location.Doubt_Over
        (A, Orient, EVC_Odometry.Low, EVC_Odometry.High))
     with Global => (Orient, EVC_Odometry.State);

   function Under_From (A : Anchor_T) return Length_T is
     (EVC_Location.Doubt_Under
        (A, Orient, EVC_Odometry.Low, EVC_Odometry.High))
     with Global => (Orient, EVC_Odometry.State);

   function Gamma_Over return Length_T is
     (if Manoeuvre.Moved then Manoeuvre.Over else Gamma.Over)
     with Refined_Global => (Manoeuvre, Gamma);

   function Gamma_Under return Length_T is
     (if Manoeuvre.Moved then Manoeuvre.Under else Gamma.Under)
     with Refined_Global => (Manoeuvre, Gamma);

   function Estimated_Front return Dist_T is
     (if LRBG_A.Valid then Front_From (LRBG_A) else 0)
     with Refined_Global => (LRBG_A, Orient, Antenna_Offset, Manoeuvre,
                             EVC_Odometry.State);

   function Doubt_Over return Length_T is
     (if LRBG_A.Valid then Over_From (LRBG_A) else 0)
     with Refined_Global => (LRBG_A, Orient, EVC_Odometry.State);

   function Doubt_Under return Length_T is
     (if LRBG_A.Valid then Under_From (LRBG_A) else 0)
     with Refined_Global => (LRBG_A, Orient, EVC_Odometry.State);

   function Interval_Over return Length_T is
     (if LRBG_A.Valid then Add (Doubt_Over, Gamma_Over) else 0)
     with Refined_Global => (LRBG_A, Orient, Manoeuvre, Gamma,
                             EVC_Odometry.State);

   function Interval_Under return Length_T is
     (if LRBG_A.Valid then Add (Doubt_Under, Gamma_Under) else 0)
     with Refined_Global => (LRBG_A, Orient, Manoeuvre, Gamma,
                             EVC_Odometry.State);

   function Min_Safe_Front return Dist_T is
     (Min_Safe (Estimated_Front, Interval_Over))
     with Refined_Global => (LRBG_A, Orient, Antenna_Offset, Manoeuvre,
                             Gamma, EVC_Odometry.State);

   function Max_Safe_Front return Dist_T is
     (Max_Safe (Estimated_Front, Interval_Under))
     with Refined_Global => (LRBG_A, Orient, Antenna_Offset, Manoeuvre,
                             Gamma, EVC_Odometry.State);

   function SOLR_Estimated_Front return Dist_T is
     (if SOLR_A.Valid then Front_From (SOLR_A) else 0)
     with Refined_Global => (SOLR_A, Orient, Antenna_Offset, Manoeuvre,
                             EVC_Odometry.State);

   function SOLR_Min_Safe_Front return Dist_T is
     (Min_Safe (SOLR_Estimated_Front,
                (if SOLR_A.Valid then Add (Over_From (SOLR_A), Gamma_Over)
                 else 0)))
     with Refined_Global => (SOLR_A, Orient, Antenna_Offset, Manoeuvre,
                             Gamma, EVC_Odometry.State);

   function SOLR_Max_Safe_Front return Dist_T is
     (Max_Safe (SOLR_Estimated_Front,
                (if SOLR_A.Valid then Add (Under_From (SOLR_A), Gamma_Under)
                 else 0)))
     with Refined_Global => (SOLR_A, Orient, Antenna_Offset, Manoeuvre,
                             Gamma, EVC_Odometry.State);

   function Min_Safe_Rear return Dist_T is
     (if Length_Known then Diff (Min_Safe_Front, Train_Length)
      else Min_Safe_Front)
     with Refined_Global => (LRBG_A, Orient, Length_Known, Train_Length,
                             Antenna_Offset, Manoeuvre, Gamma,
                             EVC_Odometry.State);

   --  3.6.4.1.2: against the same anchor the interval only widens when
   --  the frame deviations grow
   procedure Lemma_Doubts_Grow (A : Anchor_T; S : Sense_T;
                                Low_1, High_1, Low_2, High_2 : Length_T)
     with Ghost,
          Global => null,
          Pre => Low_2 >= Low_1 and then High_2 >= High_1,
          Post => EVC_Location.Doubt_Over (A, S, Low_2, High_2)
                    >= EVC_Location.Doubt_Over (A, S, Low_1, High_1)
                  and then EVC_Location.Doubt_Under (A, S, Low_2, High_2)
                             >= EVC_Location.Doubt_Under
                                  (A, S, Low_1, High_1);

   procedure Lemma_Doubts_Grow (A : Anchor_T; S : Sense_T;
                                Low_1, High_1, Low_2, High_2 : Length_T)
   is
   begin
      pragma Assert (Growth (Low_2, A.Low) >= Growth (Low_1, A.Low));
      pragma Assert (Growth (High_2, A.High) >= Growth (High_1, A.High));
      pragma Assert (Rear_Growth (A, S, Low_2, High_2)
                     >= Rear_Growth (A, S, Low_1, High_1));
      pragma Assert (Front_Growth (A, S, Low_2, High_2)
                     >= Front_Growth (A, S, Low_1, High_1));
   end Lemma_Doubts_Grow;

   --  Events

   procedure Put_Event (Kind : Event_Kind_T; B2, B3, B4 : Unsigned_8)
   is
   begin
      if Event_N < Max_Events then
         Event_N := Event_N + 1;
         Events (Event_N) := (Kind => Kind, B2 => B2, B3 => B3, B4 => B4);
      end if;
   end Put_Event;

   procedure Put_Identity_Event (Kind : Event_Kind_T; Id : Identity_T)
   is
      C : constant Unsigned_64 := Code (Id);
   begin
      Put_Event (Kind, EVC_Bytes.Byte_Of (C, 0), EVC_Bytes.Byte_Of (C, 1),
                 EVC_Bytes.Byte_Of (C, 2));
   end Put_Identity_Event;

   --  3.16.2.3.1, 3.4.4.4.7: the reaction of link Index is requested
   procedure Request_Reaction (Value : Q_LINKREACTION_T;
                               Cause : Unsigned_8;
                               Index : Natural)
   is
   begin
      if not Reaction_Flag or else Value < Reaction_Value then
         Reaction_Value := Value;
      end if;
      Reaction_Flag := True;
      Put_Event (Linking_Reaction, Unsigned_8 (Value), Cause,
                 Unsigned_8 (Natural'Min (Index, 255)));
   end Request_Reaction;

   --  Relocation

   --  The linking distance from the group Id to link K of the chain,
   --  when both are in it and no repositioning lies between them
   procedure Link_Distance (Id    : Identity_T;
                            K     : EVC_Linking.Link_Count_T;
                            S     : Sense_T;
                            Known : out Boolean;
                            D     : out Dist_T)
   is
      I : EVC_Linking.Link_Count_T;
   begin
      Known := False;
      D := 0;
      if not Links.Stored or else K = 0 or else K > Links.Count
        or else S /= Links.Sense
      then
         return;
      end if;
      if Id = Links.Ref_Id then
         I := 0;
      else
         I := EVC_Linking.Find (Links, Id, 1);
         if I = 0 then
            return;
         end if;
      end if;
      if I < K and then not EVC_Linking.Repositioning_Between (Links, I, K)
      then
         Known := True;
         D := EVC_Linking.Distance (Links, K)
              - EVC_Linking.Distance (Links, I);
      end if;
   end Link_Distance;

   --  3.6.4.2.5: an item to the SOLR
   --  @req 3.6.4.2.5, 3.6.4.2.5 a)
   procedure Relocate_Item (Item : in out Item_T)
   is
      Known : Boolean;
      D     : Dist_T;
      K     : EVC_Linking.Link_Count_T := 0;
   begin
      if not Item.Valid or else not SOLR_A.Valid then
         return;
      end if;
      if Links.Stored and then SOLR_A.Id /= Links.Ref_Id then
         K := EVC_Linking.Find (Links, SOLR_A.Id, 1);
      end if;
      Link_Distance (Item.Ref.Id, K, Item.Sense, Known, D);
      Relocate (Item, SOLR_A, Known, D,
                EVC_Odometry.Low, EVC_Odometry.High);
   end Relocate_Item;

   --  3.6.4.2.2: A becomes the SOLR, every item follows (3.6.4.2.5)
   procedure Set_SOLR (A : Anchor_T; Link_Index : EVC_Linking.Link_Count_T)
     with Post => SOLR_A = A
   is
   begin
      SOLR_A := A;
      if Links.Stored and then Link_Index /= 0 then
         Links.Solr := Link_Index;
      end if;
      for I in Locations'Range loop
         pragma Loop_Invariant (SOLR_A = A);
         Relocate_Item (Locations (I));
      end loop;
      Relocate_Item (Border (1));
      Relocate_Item (Border (2));
      Relocate_Item (Border (3));
      --  the origins of the stored information likewise
      for I in EVC_Origins.Index_T loop
         pragma Loop_Invariant (SOLR_A = A);
         declare
            O : EVC_Origins.Origin_T := EVC_Origins.Get (I);
         begin
            if O.Used then
               Relocate_Item (O.Est);
               Relocate_Item (O.Min);
               Relocate_Item (O.Max);
               EVC_Origins.Put (I, O);
            end if;
         end;
      end loop;
   end Set_SOLR;

   --  LRBG

   --  The entry of the ring of the last passage of group Id, 0 for none.
   --  A group passed again after another one (the train came back, or
   --  passed it the other way) is in the ring twice, and the ring wraps:
   --  it is read from its oldest entry (Recent_Next) to its newest, the
   --  last match wins (3.6.1.3: the position in relation to a reference
   --  group is that of its last passage).
   function Latest (Id : Identity_T) return Natural
   is
      Found : Natural range 0 .. Max_Recent := 0;
      I     : Recent_Index_T := Recent_Next;
   begin
      for K in Recent_Index_T loop
         --  not unrolled by the proof, Found's range is its type's
         pragma Loop_Invariant (True);
         if Recent (I).A.Valid and then Recent (I).A.Id = Id then
            Found := I;
         end if;
         I := (if I = Max_Recent then 1 else I + 1);
      end loop;
      return Found;
   end Latest;

   function Assigned (A : Anchor_T) return Direction_T is
     (if A.Orientation /= Unknown or else Latest (A.Id) = 0
      then A.Orientation
      else Recent (Latest (A.Id)).A.Orientation);

   --  3.6.2.2.2 a): A, LRBG compliant, was passed. After it the LRBG is
   --  the group just passed.
   --  @req 3.4.2.3.3.4, 3.4.2.3.3.5, 3.4.2.3.3.7, 3.6.2.2.2
   procedure Set_LRBG (A : Anchor_T)
     with Pre => A.Valid,
          Post => LRBG_A.Valid
                  and then LRBG_A.Id = A.Id
                  and then LRBG_A.X = A.X
                  and then LRBG_A.Seq = A.Seq
   is
      New_A : Anchor_T := A;
      Entry_R : Recent_T;
   begin
      if LRBG_A.Valid and then LRBG_A.Id = A.Id then
         --  the same group again (3.4.2.3.3.5): the LRBG and the
         --  previous LRBG stay, a co-ordinate system given before stays
         if New_A.Orientation = Unknown then
            New_A.Orientation := Assigned (LRBG_A);
         end if;
         LRBG_A := New_A;
      else
         --  3.4.2.3.3.4: a single balise group passed in the direction
         --  opposite to the one the LRBG was passed in: no previous LRBG
         if A.Orientation = Unknown
           and then A.Crossing /= Unknown
           and then LRBG_A.Crossing /= Unknown
           and then A.Crossing /= LRBG_A.Crossing
         then
            Prev_A := (others => <>);
         else
            Prev_A := LRBG_A;
         end if;
         LRBG_A := New_A;
         Entry_R :=
           (A          => New_A,
            Prev_Known => Prev_A.Valid,
            Prev_Id    => Prev_A.Id,
            Dref       => (if not Prev_A.Valid or else Prev_A.X = New_A.X
                           then Unknown
                           elsif New_A.X > Prev_A.X then Plus
                           else Minus),
            Ambiguous  => False);
         --  3.4.2.3.3.7: the same group with another previous LRBG
         for I in Recent_Index_T loop
            --  not unrolled by the proof, nothing needed after the loop
            pragma Loop_Invariant (True);
            if Recent (I).A.Valid and then Recent (I).A.Id = A.Id
              and then (Recent (I).Ambiguous
                        or else Recent (I).Prev_Known /= Entry_R.Prev_Known
                        or else Recent (I).Prev_Id /= Entry_R.Prev_Id)
            then
               Entry_R.Ambiguous := True;
            end if;
         end loop;
         Recent (Recent_Next) := Entry_R;
         Recent_Next :=
           (if Recent_Next = Max_Recent then 1 else Recent_Next + 1);
      end if;
      Put_Identity_Event (New_LRBG, A.Id);
      --  3.6.5.1.4 j), 3.6.5.1.5 d)
      if not Params_Stored or else M_Loc = 1 then
         Triggers.LRBG_Passed := True;
      end if;
   end Set_LRBG;

   --  Linking windows

   type Window_Result_T is (Inside, Early, Late);

   --  The first and last possible locations of link E, against the SOLR
   --  along the linking (3.4.4.4.3.1, 3.4.4.4.4)
   --  @req 3.4.4.4.4
   function Window_First (E : EVC_Linking.Link_Index_T) return Dist_T
   is (if Links.Links (E).Known_Id
       then Diff (Links.Links (E).D
                    - EVC_Linking.Distance (Links, Links.Solr),
                  Links.Links (E).Locacc)
       --  repositioning: from the previous linked group on
       else EVC_Linking.Distance (Links, E - 1)
            - EVC_Linking.Distance (Links, Links.Solr))
     with Pre => E <= Links.Count;

   function Window_Last (E : EVC_Linking.Link_Index_T) return Dist_T
   is (Sum (Links.Links (E).D - EVC_Linking.Distance (Links, Links.Solr),
            Links.Links (E).Locacc))
     with Pre => E <= Links.Count;

   --  The safe antenna positions against the SOLR along the linking, at
   --  frame position X with the frame deviations Low, High
   procedure Antenna (X : Dist_T; Low, High : Length_T;
                      Min, Max : out Dist_T)
     with Post => Min <= Max
   is
      S   : constant Sense_T := Links.Sense;
      Est : constant Dist_T := Estimated (SOLR_A, S, X);
   begin
      Min := Min_Safe (Est, EVC_Location.Doubt_Over (SOLR_A, S, Low, High));
      Max := Max_Safe (Est, EVC_Location.Doubt_Under (SOLR_A, S, Low, High));
   end Antenna;

   --  @req 3.4.4.4.3, 3.4.4.4.3 1st bullet, 3.4.4.4.3 2nd bullet
   function Check_Window (E : EVC_Linking.Link_Index_T; R : Reading_T)
     return Window_Result_T
     with Pre => E <= Links.Count
   is
      Min, Max : Dist_T;
   begin
      Antenna (R.X, R.Low, R.High, Min, Max);
      if Max < Window_First (E) then
         return Early;
      elsif Min > Window_Last (E) then
         return Late;
      else
         return Inside;
      end if;
   end Check_Window;

   --  The end of the window of link E has been reached (plus the margin
   --  of 3.16.2.3.1.1 when Margin)
   function Window_Passed (E : EVC_Linking.Link_Index_T; Margin : Boolean)
     return Boolean
   is (Min_Safe
         (Estimated (SOLR_A, Links.Sense, EVC_Odometry.Position),
          EVC_Location.Doubt_Over (SOLR_A, Links.Sense,
                                   EVC_Odometry.Low, EVC_Odometry.High))
       > (if Margin then Sum (Window_Last (E), Missed_Margin_Cm)
          else Window_Last (E)))
     with Pre => E <= Links.Count;

   --  3.16.2.7.2.1 a): the min safe antenna position has left the window
   --  of the repositioning group watched
   function Repos_Window_Passed return Boolean
   is (Min_Safe
         (Estimated (Repos_Watch.Ref, Repos_Watch.Sense,
                     EVC_Odometry.Position),
          EVC_Location.Doubt_Over (Repos_Watch.Ref, Repos_Watch.Sense,
                                   EVC_Odometry.Low, EVC_Odometry.High))
       > Repos_Watch.Last);

   --  3.16.2.7.2.1: the repositioning group of link E, Id, received
   --  inside its window: the watch for a second one starts
   --  @req 3.16.2.7.2.1
   procedure Start_Repos_Watch (E : EVC_Linking.Link_Index_T;
                                Id : Identity_T)
     with Pre => E <= Links.Count
   is
   begin
      Repos_Watch := (Active  => True,
                      Ref     => SOLR_A,
                      Sense   => Links.Sense,
                      Last    => Window_Last (E),
                      Nominal => Links.Links (E).Nominal,
                      Id      => Id);
   end Start_Repos_Watch;

   --  3.4.4.4.6: stop supervising the window of the expected group
   --  @req 3.4.4.4.6, 3.4.4.4.6 a), 3.4.4.4.6 b), 3.4.4.4.6 c)
   procedure Next_Window
     with Post => Links.Count = Links.Count'Old
                  and then Links.Stored = Links.Stored'Old
   is
   begin
      if Links.Expected <= Links.Count then
         Links.Expected := Links.Expected + 1;
      end if;
   end Next_Window;

   --  3.16.2.3.1.1 a): the time beyond the margin for a group passed in
   --  its nominal direction, ms
   Nominal_Wait_Ms : constant := 100;

   --  3.16.2.3.1.1 b): Tn of SUBSET-036 4.2.9 for a group passed in
   --  reverse, ms: Tn = 100 + dt(n - 1), with dt(k) = 0 when the time
   --  t(k) between balises k and k + 1 of the cluster is at least
   --  100 + dt(k - 1), else 100 + dt(k - 1) - t(k). Decision: the group
   --  was not detected, so neither its balises nor its spacing are known:
   --  the worst case, the location reference the last of a group of 8
   --  balises (n = 8) 2.3 m apart (the smallest spacing of SUBSET-036
   --  5.x), passed at the odometer's max speed V; then t = 2.3 m / V,
   --  dt(k) = k (100 - t) and Tn = 100 + 7 (100 - t) ms, or 100 ms when
   --  t is 100 ms or more
   Min_Spacing_Cm : constant := 230;
   Cluster_Max    : constant := 8;
   function Reverse_Wait_Ms (V : Natural) return Unsigned_64
   is (if V = 0 or else Min_Spacing_Cm * 1000 / V >= 100
       then Nominal_Wait_Ms
       else Nominal_Wait_Ms
            + (Cluster_Max - 1)
              * Unsigned_64 (100 - Min_Spacing_Cm * 1000 / V))
     with Post => Reverse_Wait_Ms'Result <= 800;

   --  3.16.2.3.1 b): the location reference of link L (index E) not
   --  detected, its reaction requested; 3.16.2.7.1.1: no balise detected
   --  from the start of the window of the group missed before to the
   --  end of this one's, the service brake
   procedure React_Missed (L : EVC_Linking.Link_T; E : Natural) is
   begin
      Missed_Flag := True;
      Put_Identity_Event
        (Missed_Group, (if L.Known_Id then L.Id else Unknown_Identity));
      Request_Reaction (L.Reaction, Cause_Not_Detected, E);
      if Missed_Last then
         Request_Reaction (Q_LINKREACTION_Apply_Service_Brake,
                           Cause_Double_Missed, E);
      end if;
      Missed_Last := True;
   end React_Missed;

   --  The min safe antenna position against the reference of the held
   --  window K along its sense, at frame position X with the deviations
   --  Low, High
   function Held_Min (K : Held_Index_T; X : Dist_T; Low, High : Length_T)
     return Dist_T
   is (Min_Safe (Estimated (Held (K).Ref, Held (K).Sense, X),
                 EVC_Location.Doubt_Over (Held (K).Ref, Held (K).Sense,
                                          Low, High)));

   --  The window kept earlier in the first slot (see Held)
   procedure Compact_Held is
   begin
      if not Held (1).Active and then Held (2).Active then
         Held (1) := Held (2);
         Held (2) := No_Held;
      end if;
   end Compact_Held;

   --  decision: 3.16.2.3.1 b) and 3.16.2.3.1.1 leave open whether the
   --  reaction of a window waits for a group being passed. The reaction
   --  of a window is not delayed by the passage of a group of another
   --  identity; the time of 3.16.2.3.1.1 runs for a window also while
   --  the passage of its own group is open and the group's location
   --  reference has not been read in it. So it waits only while the open
   --  passage is the group of link L (its identity L's, or L of unknown
   --  identity: repositioning, any group may be it) and has read its
   --  location reference (N_PIG 0, or the balise duplicating it read
   --  alone, 3.4.2.2.1.1: Geometry, the group found if inside the
   --  window). A passage with no telegram read (balises detected, none
   --  decoded) has read no reference: the time runs, as with no passage
   function Passage_May_Be (L : EVC_Linking.Link_T) return Boolean
   is (Passage.Open
       and then Passage.Count >= 1
       and then (not L.Known_Id or else Passage.Id = L.Id)
       and then Geometry (Passage).Has_Reference);

   --  decision (see Held): the reaction of the held window K, due as with
   --  no new linking, once the min safe antenna has passed its last
   --  possible location plus the margin for the time of 3.16.2.3.1.1
   procedure Supervise_Held_Window (K : Held_Index_T; Now_Ms : Unsigned_64)
   is
   begin
      if not Held (K).Active
        or else Passage_May_Be (Held (K).Link)
        or else Held_Min (K, EVC_Odometry.Position, EVC_Odometry.Low,
                          EVC_Odometry.High)
                <= Sum (Held (K).Last, Missed_Margin_Cm)
      then
         return;
      end if;
      if not Held (K).Started then
         Held (K).Started := True;
         Held (K).Ms := Now_Ms;
         Held (K).Wait_Ms :=
           (if Held (K).Link.Nominal then Nominal_Wait_Ms
            else Reverse_Wait_Ms (Natural (EVC_Odometry.Speed_Max)));
      end if;
      if Now_Ms >= Held (K).Ms
        and then Now_Ms - Held (K).Ms >= Held (K).Wait_Ms
      then
         Held (K).Active := False;
         React_Missed (Held (K).Link, Held (K).Index);
      end if;
   end Supervise_Held_Window;

   --  @req 3.16.2.3.1 b), 3.16.2.3.1.1
   procedure Supervise_Held (Now_Ms : Unsigned_64) is
   begin
      for K in Held_Index_T loop
         pragma Loop_Invariant (True);
         Supervise_Held_Window (K, Now_Ms);
      end loop;
      Compact_Held;
   end Supervise_Held;

   --  3.16.2.3.1 b), 3.16.2.3.1.1: the expected groups whose windows
   --  were passed without their location reference; 3.16.2.7.1.1: two in
   --  a row without a balise detected between them, the service brake
   --  3.16.2.7.2.1 a): the watch of the repositioning group ends
   --  @req 3.16.2.3.1 b), 3.16.2.3.1.1, 3.16.2.3.1.1 a), 3.16.2.7.1.1
   --  @req 3.16.2.3.1.1 b), 3.16.2.7.2.1 a)
   procedure Supervise_Windows (Now_Ms : Unsigned_64)
   is
   begin
      --  3.16.2.7.2.1 a): any group being passed may be the repositioning
      --  group
      if Repos_Watch.Active and then not Passage.Open
        and then Repos_Window_Passed
      then
         Repos_Watch.Active := False;
      end if;
      if Check_Linking then
         Supervise_Held (Now_Ms);
      end if;
      for Step in 1 .. EVC_Linking.Max_Links loop
         exit when not Check_Linking or else not EVC_Linking.Checked (Links);
         declare
            use type EVC_Linking.Link_T;
            E : constant EVC_Linking.Link_Index_T := Links.Expected;
            L : constant EVC_Linking.Link_T := Links.Links (E);
         begin
            exit when Passage_May_Be (L);
            if not Window_Passed (E, Margin => True) then
               Crossed_Link := 0;
               exit;
            end if;
            --  3.16.2.3.1.1 a), b): beyond the margin for the time, from
            --  when this window's end plus the margin was passed
            if Crossed_Link /= E or else Crossed_Ref /= Links.Ref_Id
              or else Crossed_Of /= L
            then
               Crossed_Link := E;
               Crossed_Ref := Links.Ref_Id;
               Crossed_Of := L;
               Crossed_Ms := Now_Ms;
               Crossed_Wait_Ms :=
                 (if L.Nominal then Nominal_Wait_Ms
                  else Reverse_Wait_Ms (Natural (EVC_Odometry.Speed_Max)));
            end if;
            exit when Now_Ms < Crossed_Ms
              or else Now_Ms - Crossed_Ms < Crossed_Wait_Ms;
            Crossed_Link := 0;
            React_Missed (L, E);
            Next_Window;
         end;
      end loop;
   end Supervise_Windows;

   --  Geographical position (3.6.6)

   --  3.6.6.7: a reference group without co-ordinate system is ignored
   --  @req 3.6.6.4.2, 3.6.6.7
   procedure Anchor_Geo (A : Anchor_T)
   is
   begin
      for I in Geo_Refs'Range loop
         if Geo_Refs (I).Valid and then not Geo_Refs (I).Anchored
           and then Geo_Refs (I).Id = A.Id
         then
            if A.Orientation = Unknown then
               Geo_Refs (I).Valid := False;
            else
               Geo_Refs (I).Anchored := True;
               Geo_Refs (I).Ref := A;
            end if;
         end if;
      end loop;
   end Anchor_Geo;

   --  Packet 79 from the group A (3.6.6.3: it replaces the references
   --  not yet applicable; 3.6.6.4 b, c)
   --  @req 3.6.6.3
   procedure Take_Geo (P : ETCS_Track_Packets.P79.Packet_T;
                       A : Anchor_T;
                       S : Sense_T)
   is
      Scale   : constant Natural := Natural (P.Q_SCALE);
      Country : NID_C_T := A.Id.NID_C;
      N       : Natural := 0;

      procedure Put (New_Country : Boolean;
                     NID_C       : NID_C_T;
                     NID_BG      : NID_BG_T;
                     D_POSOFF    : D_POSOFF_T;
                     Q_MPOSITION : Q_MPOSITION_T;
                     M_POSITION  : M_POSITION_T)
        with Pre => Valid_Scale (Scale) and then N < Max_Geo,
             Post => N = N'Old + 1
      is
      begin
         if New_Country then
            Country := NID_C;
         end if;
         N := N + 1;
         Geo_Refs (N) :=
           (Valid    => True,
            Id       => (NID_C => Country, NID_BG => NID_BG),
            Offset   => Scaled (Natural (D_POSOFF), Scale),
            Sense    => S,
            Same     => Q_MPOSITION = 1,
            Value    => M_POSITION,
            Anchored => False,
            Ref      => (others => <>));
      end Put;
   begin
      if not Valid_Scale (Scale) then
         return;
      end if;
      Geo_Refs := (others => No_Geo_Ref);
      Put (P.Q_NEWCOUNTRY = 1, P.NID_C, P.NID_BG, P.D_POSOFF,
           P.Q_MPOSITION, P.M_POSITION);
      for K in 1 .. Natural (P.N_ITER) loop
         pragma Loop_Invariant (N = K);
         Put (P.Q_NEWCOUNTRY_List (K).Q_NEWCOUNTRY = 1,
              P.Q_NEWCOUNTRY_List (K).NID_C,
              P.Q_NEWCOUNTRY_List (K).NID_BG,
              P.Q_NEWCOUNTRY_List (K).D_POSOFF,
              P.Q_NEWCOUNTRY_List (K).Q_MPOSITION,
              P.Q_NEWCOUNTRY_List (K).M_POSITION);
      end loop;
      --  3.6.6.4 b): the group that sent the information
      Anchor_Geo (A);
   end Take_Geo;

   --  The geographical position against the reference G, m (negative
   --  below the track kilometre 0)
   --  @req 3.6.6.5
   function Geo_Of (G : Geo_Ref_T) return Cm_T
   is
      Km_X   : constant Dist_T := Advance (G.Ref.X, G.Sense, G.Offset);
      --  along the nominal direction of the reference group
      Nom    : constant Sense_T :=
        (if G.Ref.Orientation = Minus then Minus else Plus);
      Travel : constant Dist_T := Between (Nom, Km_X, Front_X);
   begin
      --  3.6.6.5, Figure 16
      return Cm_T (G.Value) + (if G.Same then Travel / 100
                               else -(Travel / 100));
   end Geo_Of;

   --  3.6.6.4.2, 3.6.6.9: the references that become applicable, the
   --  calculation from the applicable one
   --  @req 3.6.6.9, 3.6.6.9 a), 3.6.6.9 b), 3.6.6.9 c), 3.6.6.9.1
   procedure Update_Geo
   is
      V : Cm_T;
   begin
      for I in Geo_Refs'Range loop
         if Geo_Refs (I).Valid and then Geo_Refs (I).Anchored
           and then Between (Geo_Refs (I).Sense, Geo_Refs (I).Ref.X, Front_X)
                    >= Geo_Refs (I).Offset
         then
            --  3.6.6.9 a), 3.6.6.9.1: it replaces the applicable one
            Geo_Current := Geo_Refs (I);
            Geo_Refs (I).Valid := False;
         end if;
      end loop;
      if Geo_Current.Valid
        and then Geo_Current.Value = M_POSITION_No_More_Geographical_Position
      then
         --  3.6.6.9 b): told not to continue
         Geo_Current.Valid := False;
      end if;
      Geo_Valid := False;
      Geo_Value := 0;
      if Geo_Current.Valid then
         V := Geo_Of (Geo_Current);
         if V < 0 then
            --  3.6.6.9 c)
            Geo_Current.Valid := False;
         else
            Geo_Valid := True;
            Geo_Value := Natural (Cm_T'Min (V, Cm_T (Natural'Last)));
         end if;
      end if;
   end Update_Geo;

   --  3.6.6.4.1: the reference groups of a packet 79 received by radio
   --  that the on-board knows (the LRBG, the last groups passed) are
   --  anchored at once, the others when they are passed (Anchor_Geo of
   --  the passage)
   procedure Anchor_Known_Geo
   is
      Found : Natural;
   begin
      for I in Geo_Refs'Range loop
         pragma Loop_Invariant (True);
         if Geo_Refs (I).Valid and then not Geo_Refs (I).Anchored then
            if LRBG_A.Valid and then LRBG_A.Id = Geo_Refs (I).Id then
               Anchor_Geo (LRBG_A);
            else
               Found := Latest (Geo_Refs (I).Id);
               if Found /= 0 then
                  Anchor_Geo (Recent (Found).A);
               end if;
            end if;
         end if;
      end loop;
   end Anchor_Known_Geo;

   --  3.6.6.3, 3.6.6.4.1: a packet 79 received by radio, its distances
   --  along S (the train orientation at reception); decision: the
   --  country of a reference without Q_NEWCOUNTRY is the LRBG's, and
   --  without an LRBG the packet is not taken
   procedure Take_Radio_Packet (P : ETCS_Track_Packets.P79.Packet_T;
                                S : Sense_T)
   is
   begin
      if LRBG_A.Valid then
         Take_Geo (P, LRBG_A, S);
         Anchor_Known_Geo;
      end if;
   end Take_Radio_Packet;

   --  3.6.6.4.1, 4.8.3, 4.8.4.2
   procedure Take_Radio_Geo (Accepted : Boolean) is
      R  : ETCS_Bits.Reader (ETCS_Bits.Max_Bytes);
      P  : ETCS_Track_Packets.P79.Packet_T;
      OK : Boolean;
   begin
      if not Accepted then
         return;
      end if;
      for I in 1 .. EVC_Radio_Info.Count loop
         pragma Loop_Invariant (True);
         for J in 1 .. EVC_Radio_Info.Packet_Count (I) loop
            pragma Loop_Invariant (True);
            declare
               Sl : constant EVC_Radio_Info.Slot_T := EVC_Radio_Info.Slot (I);
               E  : constant ETCS_Packet_Index.Entry_T :=
                 EVC_Radio_Info.Packet_Entry (I, J);
            begin
               if E.Kind = ETCS_Catalogue.Track_P79 and then Sl.Origin /= 0
                 and then Valid_For (E.Q_DIR, Sl.G, Sl.T)
               then
                  EVC_Radio_Info.Open_Packet (I, J, R);
                  EVC_Air_Gap.Decode_79 (R, E.Layout, P, OK);
                  if OK then
                     Take_Radio_Packet (P, Sl.S);
                  end if;
               end if;
            end;
         end loop;
      end loop;
   end Take_Radio_Geo;

   --  End of a passage

   --  The group has packet 16 (repositioning) valid for T
   function Has_Repositioning (G, T : Direction_T) return Boolean
   is
   begin
      for I in 1 .. Passage.Count loop
         --  not unrolled by the proof, nothing needed after the loop
         pragma Loop_Invariant (True);
         for J in 1 .. Passage.Telegrams (I).Count loop
            if Passage.Telegrams (I).Index (J).Kind
                 = ETCS_Catalogue.Track_P16
              and then Valid_For (Passage.Telegrams (I).Index (J).Q_DIR, G, T)
            then
               return True;
            end if;
         end loop;
      end loop;
      return False;
   end Has_Repositioning;

   --  The linking New_L of the group A taken: 3.4.4.4.5.1, the first
   --  window whose end is not reached; the group is the reference of
   --  the linking and the SOLR (3.6.4.2.2 a); 3.7.3.1 m): the stored
   --  linking in rear of A kept
   --  3.4.4.4.5.1: the windows of a linking taken (by a group, by infill
   --  or by radio) that the train has already passed are not supervised:
   --  the expected group is the first whose window's end is not reached
   procedure Skip_Passed_Windows is
   begin
      for Step in 1 .. EVC_Linking.Max_Links loop
         pragma Loop_Invariant (True);
         exit when not EVC_Linking.Checked (Links)
           or else not Window_Passed (Links.Expected, Margin => False);
         Next_Window;
      end loop;
   end Skip_Passed_Windows;

   --  decision (see Held): the expected window of the stored linking
   --  whose end the train has reached and whose reaction is not yet
   --  requested, with its wait if it had begun (No_Held if none)
   function Passed_Window return Held_Window_T is
      use type EVC_Linking.Link_T;
      E       : EVC_Linking.Link_Index_T;
      Waiting : Boolean;
   begin
      if not Check_Linking or else not EVC_Linking.Checked (Links)
        or else not Window_Passed (Links.Expected, Margin => False)
      then
         return No_Held;
      end if;
      E := Links.Expected;
      Waiting := Crossed_Link = E and then Crossed_Ref = Links.Ref_Id
                 and then Crossed_Of = Links.Links (E);
      return (Active  => True,
              Ref     => SOLR_A,
              Sense   => Links.Sense,
              First   => Window_First (E),
              Last    => Window_Last (E),
              Link    => Links.Links (E),
              Index   => E,
              Started => Waiting,
              Ms      => (if Waiting then Crossed_Ms else 0),
              Wait_Ms => (if Waiting then Crossed_Wait_Ms else 0));
   end Passed_Window;

   --  decision (see Held): the window P passed of a linking replaced is
   --  kept beside one already kept (3.16.2.3.1 b), 3.16.2.3.1.1: each
   --  reaction due as with no new linking).
   --  decision: with two kept, the reaction of the one kept earlier, the
   --  first due, is requested now to keep P (restrictive information not
   --  dropped; the text bounds the windows kept nowhere, the pair is a
   --  bound of ours)
   procedure Hold (P : Held_Window_T) is
   begin
      if not P.Active then
         return;
      end if;
      if Held (1).Active and then Held (2).Active then
         Held (1).Active := False;
         React_Missed (Held (1).Link, Held (1).Index);
         Held (1) := Held (2);
         Held (2) := P;
      elsif Held (1).Active then
         Held (2) := P;
      else
         Held (1) := P;
      end if;
   end Hold;

   procedure Commit_Linking (A : Anchor_T; New_L : EVC_Linking.Linking_T)
   is
   begin
      Hold (Passed_Window);
      EVC_Linking.Replace (Links, New_L);
      Linking_New := True;
      Linking_Rank := Eval_Rank;
      Set_SOLR (A, 0);
      Skip_Passed_Windows;
   end Commit_Linking;

   --  3.7.3.1 n): the linking New_L received as infill information,
   --  referred to the group its packet 136 names, spliced into the stored
   --  linking from that group on, the SOLR kept (EVC_Linking.Replace_Infill)
   procedure Commit_Infill_Linking (New_L : EVC_Linking.Linking_T;
                                    Rank  : Rank_T)
   is
      P     : constant Held_Window_T := Passed_Window;
      Taken : Boolean;
   begin
      EVC_Linking.Replace_Infill (Links, New_L, Taken);
      if Taken then
         Hold (P);
         Linking_New := True;
         Linking_Rank := Rank;
         Skip_Passed_Windows;
      end if;
   end Commit_Infill_Linking;

   --  The group that the packet 136 at packet J of telegram I names
   --  (3.6.2.3.1), of the country of the sender unless Q_NEWCOUNTRY;
   --  OK is False when it cannot be decoded
   procedure Named_Group (I, J   : Positive;
                          Sender : Identity_T;
                          Id     : out Identity_T;
                          OK     : out Boolean)
     with Pre => I <= Passage.Count
                 and then J <= Passage.Telegrams (I).Count
   is
      pragma Warnings
        (GNATprove, Off, """R"" is set by ""*"" but not used after*",
         Reason => "the reader of one packet is not used after it");
      R : ETCS_Bits.Reader (ETCS_Bits.Max_Bytes);
      P : ETCS_Track_Packets.P136.Packet_T;
   begin
      ETCS_Telegram.Open_Packet (Passage.Telegrams (I), J, R);
      ETCS_Track_Packets.P136.Decode (R, P, OK);
      OK := OK and then ETCS_Track_Packets.P136.Valid (P);
      Id := (NID_C  => (if P.Has_NID_C then P.NID_C else Sender.NID_C),
             NID_BG => P.NID_BG);
   end Named_Group;

   --  The linking of the packet 5 at packet J of telegram I, referred to
   --  the group Sender, its distances along S; OK as From_Packet
   procedure Read_Linking (I, J   : Positive;
                           Sender : Identity_T;
                           S      : Sense_T;
                           L      : out EVC_Linking.Linking_T;
                           OK     : out Boolean)
     with Pre => I <= Passage.Count
                 and then J <= Passage.Telegrams (I).Count
   is
      pragma Warnings
        (GNATprove, Off, """R"" is set by ""*"" but not used after*",
         Reason => "the reader of one packet is not used after it");
      R : ETCS_Bits.Reader (ETCS_Bits.Max_Bytes);
      P : ETCS_Track_Packets.P5.Packet_T;
   begin
      ETCS_Telegram.Open_Packet (Passage.Telegrams (I), J, R);
      ETCS_Track_Packets.P5.Decode (R, P, OK);
      L := (others => <>);
      if OK then
         EVC_Linking.From_Packet (P, Sender, S, L, OK);
      end if;
   end Read_Linking;

   --  The packets 5 and 79 of the accepted group A valid for T; the
   --  sense of their distances is S. The last valid one of each counts.
   --  @req 3.4.4.4.5.1, 3.6.4.2.2.2, 3.7.3.1
   procedure Take_Packets (A : Anchor_T; T : Direction_T; S : Sense_T)
   is
      R      : ETCS_Bits.Reader (ETCS_Bits.Max_Bytes);
      OK     : Boolean;
      New_L  : EVC_Linking.Linking_T;
      Found  : Boolean := False;
      After_136 : Boolean;
      --  the linking received as infill and the group it is referred to,
      --  named by the last packet 136 of the message (8.4.1.4 not judged:
      --  the later replaces the earlier, as EVC_Stored_Information.
      --  Infill_Named for the other infill information)
      Infill_L  : EVC_Linking.Linking_T;
      Infill_Found : Boolean := False;
      Named     : Identity_T := A.Id;
      Named_OK  : Boolean := False;
   begin
      for I in 1 .. Passage.Count loop
         pragma Loop_Invariant (True);
         for J in 1 .. Passage.Telegrams (I).Count loop
            pragma Loop_Invariant (True);
            if Passage.Telegrams (I).Index (J).Kind
                 = ETCS_Catalogue.Track_P136
              and then Valid_For (Passage.Telegrams (I).Index (J).Q_DIR,
                                  A.Orientation, T)
            then
               Named_Group (I, J, A.Id, Named, Named_OK);
            end if;
         end loop;
      end loop;
      for I in 1 .. Passage.Count loop
         --  the packets after a packet 136 of the telegram are infill
         --  information (as EVC_Stored_Information.Infill_Packet)
         After_136 := False;
         for J in 1 .. Passage.Telegrams (I).Count loop
            declare
               E : constant ETCS_Packet_Index.Entry_T :=
                 Passage.Telegrams (I).Index (J);
            begin
               if Valid_For (E.Q_DIR, A.Orientation, T) then
                  if E.Kind = ETCS_Catalogue.Track_P136 then
                     After_136 := True;
                  end if;
                  if E.Kind = ETCS_Catalogue.Track_P5
                    and then (if After_136 then Accept_Infill_Linking
                                                  and then Named_OK
                              else Accept_Linking)
                  then
                     declare
                        L : EVC_Linking.Linking_T;
                     begin
                        Read_Linking
                          (I, J, (if After_136 then Named else A.Id), S,
                           L, OK);
                        if OK and then After_136 then
                           Infill_L := L;
                           Infill_Found := True;
                        elsif OK then
                           New_L := L;
                           Found := True;
                        end if;
                     end;
                  elsif E.Kind = ETCS_Catalogue.Track_P79
                    and then Accept_Geo
                  then
                     declare
                        P : ETCS_Track_Packets.P79.Packet_T;
                     begin
                        ETCS_Telegram.Open_Packet
                          (Passage.Telegrams (I), J, R);
                        EVC_Air_Gap.Decode_79 (R, E.Layout, P, OK);
                        if OK then
                           Take_Geo (P, A, S);
                        end if;
                     end;
                  end if;
               end if;
            end;
         end loop;
      end loop;
      if Found then
         Commit_Linking (A, New_L);
      end if;
      --  4.8.3: the infill linking is accepted at the passage in level 1
      --  only; in level 2 with level 1 announced it is kept
      --  in the transition buffer (R [1]) and released by
      --  Take_Released_Infill_Linking
      if Infill_Found then
         Commit_Infill_Linking (Infill_L, Eval_Rank);
      end if;
   end Take_Packets;

   --  The group A was taken into account: its origin for the stored
   --  information, referred to the SOLR (3.6.4.2.5: information of a
   --  group that is not the SOLR is relocated when it is evaluated), and
   --  the telegrams of its passage
   procedure Record_Taken (A             : Anchor_T;
                           T             : Direction_T;
                           S             : Sense_T;
                           Repositioning : Boolean)
     with Pre => Passage.Count >= 1,
          Post => SOLR_A = SOLR_A'Old and then LRBG_A = LRBG_A'Old
   is
      I : EVC_Origins.Count_T;
   begin
      if Taken_N = Max_Taken
        or else Taken_Tel_N + Passage.Count > Max_Taken_Telegrams
      then
         return;
      end if;
      EVC_Origins.Allocate (A, S, I);
      if I /= 0 and then SOLR_A.Valid and then SOLR_A.Id /= A.Id then
         declare
            O : EVC_Origins.Origin_T := EVC_Origins.Get (I);
         begin
            Relocate_Item (O.Est);
            Relocate_Item (O.Min);
            Relocate_Item (O.Max);
            EVC_Origins.Put (I, O);
         end;
      end if;
      Taken_N := Taken_N + 1;
      Taken_List (Taken_N) :=
        (Group    => A,
         T        => T,
         S        => S,
         Origin   => I,
         First    => Taken_Tel_N + 1,
         Count    => Passage.Count,
         Start_Ms => Passage_Ms,
         Repositioning => Repositioning,
         Rank     => Eval_Rank);
      for K in 1 .. Passage.Count loop
         pragma Loop_Invariant (Taken_Tel_N + Passage.Count - K + 1
                                <= Max_Taken_Telegrams);
         Taken_Tel_N := Taken_Tel_N + 1;
         Taken_Tels (Taken_Tel_N) := Passage.Telegrams (K);
      end loop;
   end Record_Taken;

   --  3.4.4.4.5, 3.4.2.3.2.2: the expected link E was met inside its
   --  window: the group is taken into account, compliant, the SOLR;
   --  the linking assigns its orientation when it has none
   procedure Accept_Link (E          : EVC_Linking.Link_Index_T;
                          Taken      : out Boolean;
                          Compliant  : out Boolean;
                          To_SOLR    : out Boolean;
                          Link_Index : out EVC_Linking.Link_Count_T;
                          Locacc     : out Length_T;
                          Orient_G   : in out Direction_T)
     with Pre => E <= Links.Count
   is
      L : constant EVC_Linking.Link_T := Links.Links (E);
   begin
      Taken := True;
      Compliant := True;
      To_SOLR := True;
      Link_Index := E;
      Locacc := L.Locacc;
      if Orient_G = Unknown then
         --  3.4.2.3.2.2: the linking assigns the co-ordinate system
         Orient_G := To_Direction
           (if L.Nominal then Links.Sense else Opposite (Links.Sense));
      end if;
      Next_Window;
   end Accept_Link;

   --  3.4.4.4.5, 3.4.4.4.7, 3.16.2.3.1: the group G against the expected
   --  link E (known identity): in its window, early or late
   procedure Against (E          : EVC_Linking.Link_Index_T;
                      G          : Geometry_T;
                      Taken      : in out Boolean;
                      Compliant  : in out Boolean;
                      To_SOLR    : in out Boolean;
                      Link_Index : in out EVC_Linking.Link_Count_T;
                      Locacc     : in out Length_T;
                      Orient_G   : in out Direction_T)
     with Pre => E <= Links.Count
   is
      L : constant EVC_Linking.Link_T := Links.Links (E);
   begin
      case Check_Window (E, G.Reference) is
         when Inside =>
            if G.Orientation /= Unknown
              and then Same (G.Orientation, Links.Sense) /= L.Nominal
            then
               --  3.4.4.4.7: rejected, and the train tripped
               Request_Reaction (0, Cause_Wrong_Direction, E);
               Next_Window;
            else
               Accept_Link (E, Taken, Compliant, To_SOLR, Link_Index, Locacc,
                            Orient_G);
            end if;
         when Early =>
            Request_Reaction (L.Reaction, Cause_Early, E);
            Next_Window;
         when Late =>
            Request_Reaction (L.Reaction, Cause_Not_Detected, E);
            Next_Window;
      end case;
   end Against;

   --  3.16.2.7.2.1 b), 3.16.2.7.2.2: a linked group Id read while the
   --  watch runs: one announced with known identity ends it; another one
   --  with the criteria of the repositioning group (orientation, packet 16
   --  valid for it) requests the service brake, the driver informed and
   --  the information shortened at standstill by the linking reaction's
   --  path. Decision: the repositioning group's own identity read again is
   --  not a second group; the watch runs on after a reaction
   --  @req 3.16.2.7.2.1 b), 3.16.2.7.2.2
   procedure Watch_Cross_Talk (Id : Identity_T;
                               G  : Geometry_T;
                               T  : Direction_T)
   is
   begin
      if not Repos_Watch.Active or else not Passage.Linked then
         null;
      elsif EVC_Linking.Find (Links, Id, 1) /= 0 then
         Repos_Watch.Active := False;
      elsif Id /= Repos_Watch.Id
        and then G.Orientation /= Unknown
        and then Has_Repositioning (G.Orientation, T)
        and then Same (G.Orientation, Repos_Watch.Sense) = Repos_Watch.Nominal
      then
         Request_Reaction (Q_LINKREACTION_Apply_Service_Brake,
                           Cause_Double_Repos, 0);
      end if;
   end Watch_Cross_Talk;

   --  decision (see Held): the group of the held window read, its
   --  location reference R against the window as with no new linking
   --  (3.4.4.4.3, 3.16.2.3.1 a), b)): the reaction in rear of it or
   --  beyond it, none inside it; the window is no longer kept.
   --  decision (3.4.4.4.5.1 makes the new linking's group the expected
   --  one, 3.4.4.4.7 speaks of the expected group): inside it, the group
   --  read against the orientation its kept link gave is checked by
   --  3.4.4.4.7 as with no new linking, the trip; the group is otherwise
   --  judged against the new linking as any group. Rejected: a reaction
   --  requested for the group, its message rejected (3.4.4.4.7,
   --  3.4.4.4.3.2)
   --  @req 3.4.4.4.7
   procedure Read_Held (Id : Identity_T; G : Geometry_T;
                        Rejected : out Boolean) is
      R   : constant Reading_T := G.Reference;
      Max : Dist_T;
   begin
      Rejected := False;
      for K in Held_Index_T loop
         pragma Loop_Invariant (True);
         if Held (K).Active and then Held (K).Link.Known_Id
           and then Held (K).Link.Id = Id
         then
            Held (K).Active := False;
            Max := Max_Safe (Estimated (Held (K).Ref, Held (K).Sense, R.X),
                             EVC_Location.Doubt_Under
                               (Held (K).Ref, Held (K).Sense,
                                R.Low, R.High));
            if Max < Held (K).First then
               Request_Reaction (Held (K).Link.Reaction, Cause_Early,
                                 Held (K).Index);
               Rejected := True;
            elsif Held_Min (K, R.X, R.Low, R.High) > Held (K).Last then
               Request_Reaction (Held (K).Link.Reaction, Cause_Not_Detected,
                                 Held (K).Index);
               Rejected := True;
            elsif G.Orientation /= Unknown
              and then Same (G.Orientation, Held (K).Sense)
                       /= Held (K).Link.Nominal
            then
               Request_Reaction (0, Cause_Wrong_Direction, Held (K).Index);
               Rejected := True;
            end if;
         end if;
      end loop;
      Compact_Held;
   end Read_Held;

   --  3.4.4.4 (the linking), 3.4.4.5.1, 3.6.4.2.2, 3.6.2.2.2 a), 3.6.4.1.3,
   --  3.16.2.3.1 c): the group Id read with the geometry G in the
   --  direction T, against the linking information: whether it is taken
   --  into account, compliant (the new LRBG) and the new SOLR, the link
   --  that announced it, its location accuracy and its orientation
   --  @req 3.4.4.4.6 a), 3.16.2.3.1, 3.16.2.3.1 a), 3.16.2.3.1 c)
   procedure Decide_Linking (Id         : Identity_T;
                             G          : Geometry_T;
                             T          : Direction_T;
                             Taken      : in out Boolean;
                             Compliant  : in out Boolean;
                             To_SOLR    : in out Boolean;
                             Link_Index : in out EVC_Linking.Link_Count_T;
                             Locacc     : in out Length_T;
                             Orient_G   : in out Direction_T)
     with Global => (Input  => (Check_Linking, Passage, SOLR_A),
                     In_Out => (Links, Events, Event_N, Reaction_Flag,
                                Reaction_Value, Unexpected_Flag,
                                Repos_Watch, Held))
   is
      Rejected, Unused : Boolean;
   begin
      Watch_Cross_Talk (Id, G, T);
      if not Check_Linking or else not EVC_Linking.Checked (Links) then
         --  3.4.4.5.1, 3.6.4.2.2 b), 3.6.2.2.2 a) second bullet; a window
         --  kept at a new linking is read as with no new linking, also
         --  when the new linking is no longer checked (cut, or passed):
         --  the group of a reaction requested there is rejected
         --  (3.4.4.4.7, 3.4.4.4.3.2), as Against rejects it
         if Check_Linking then
            Read_Held (Id, G, Rejected);
            if Rejected then
               return;
            end if;
         end if;
         Taken := True;
         Compliant := Passage.Linked;
         To_SOLR := True;
         if Links.Stored then
            --  decision (3.4.4.4.6 a), 3.4.4.2.1.1 b): a group read while
            --  the mode does not check the linking (SR) and announced at
            --  or after the expected one ends the supervision of the
            --  windows up to it, without a reaction, so that the check of
            --  a later mode (FS) supervises only the groups still ahead
            declare
               Ahead : constant EVC_Linking.Link_Count_T :=
                 EVC_Linking.Find (Links, Id, Links.Expected);
            begin
               if Ahead /= 0 then
                  Links.Expected := Ahead + 1;
               end if;
            end;
            Link_Index := EVC_Linking.Find (Links, Id, 1);
            if Link_Index /= 0 then
               --  3.6.4.1.3: announced by the linking stored
               Locacc := Links.Links (Link_Index).Locacc;
               if Orient_G = Unknown then
                  Orient_G := To_Direction
                    (if Links.Links (Link_Index).Nominal then Links.Sense
                     else Opposite (Links.Sense));
               end if;
            end if;
         end if;
      elsif not Passage.Linked then
         --  3.4.4.4.2.2: taken into account, an ORBG
         Taken := True;
      elsif SOLR_A.Valid and then Id = SOLR_A.Id then
         --  the SOLR read again: its window is no longer supervised
         null;
      else
         --  the group then judged against the new linking as any group:
         --  not announced there, it is rejected (3.4.4.4.2)
         Read_Held (Id, G, Unused);
         declare
            E : constant EVC_Linking.Link_Index_T := Links.Expected;
            L : constant EVC_Linking.Link_T := Links.Links (E);
         begin
            if not L.Known_Id then
               --  3.4.4.4.2.1
               if G.Orientation /= Unknown
                 and then Has_Repositioning (G.Orientation, T)
                 and then Same (G.Orientation, Links.Sense) = L.Nominal
               then
                  case Check_Window (E, G.Reference) is
                     when Inside =>
                        Start_Repos_Watch (E, Id);
                        Accept_Link (E, Taken, Compliant, To_SOLR, Link_Index,
                                     Locacc, Orient_G);
                     when Early =>
                        Request_Reaction (L.Reaction, Cause_Early, E);
                        Next_Window;
                     when Late =>
                        Request_Reaction (L.Reaction, Cause_Not_Detected, E);
                        Next_Window;
                  end case;
               else
                  Unexpected_Flag := True;
                  Put_Identity_Event (Unexpected_Group, Id);
               end if;
            elsif L.Id = Id then
               Against (E, G, Taken, Compliant, To_SOLR, Link_Index, Locacc,
                        Orient_G);
            elsif E < Links.Count
              and then Links.Links (E + 1).Known_Id
              and then Links.Links (E + 1).Id = Id
            then
               --  3.16.2.3.1 c), 3.4.4.4.6.1: the next one
               Request_Reaction (L.Reaction, Cause_Other_Group, E);
               Next_Window;
               Against (E + 1, G, Taken, Compliant, To_SOLR, Link_Index,
                        Locacc, Orient_G);
            elsif EVC_Linking.Find (Links, Id, E + 1) /= 0 then
               --  a group announced later still: c) for the expected one,
               --  and this one is not expected (3.4.4.4.3.2)
               Request_Reaction (L.Reaction, Cause_Other_Group, E);
               Next_Window;
            elsif EVC_Linking.Find (Links, Id, 1) /= 0 then
               --  announced before: its window is no longer supervised
               null;
            else
               --  3.4.4.4.2: not in the linking information
               Unexpected_Flag := True;
               Put_Identity_Event (Unexpected_Group, Id);
            end if;
         end;
      end if;
   end Decide_Linking;

   --  3.6.4.2.2, 3.6.1.4, 3.6.6.4.2: the group Id taken into account: it
   --  becomes the SOLR (To_SOLR), the LRBG (Compliant) or one of the
   --  unlinked groups of 3.6.2.2.2 c), its packets are taken and its
   --  passage recorded
   procedure Take_Group (Id         : Identity_T;
                         G          : Geometry_T;
                         T          : Direction_T;
                         S          : Sense_T;
                         Compliant  : Boolean;
                         To_SOLR    : Boolean;
                         Link_Index : EVC_Linking.Link_Count_T;
                         Locacc     : Length_T;
                         Orient_G   : Direction_T)
     with Pre => Passage.Count >= 1
   is
   begin
      if Seq_Counter < Natural'Last then
         Seq_Counter := Seq_Counter + 1;
      end if;
      declare
         A : constant Anchor_T :=
           (Valid       => True,
            Id          => Id,
            X           => G.Reference.X,
            Low         => G.Reference.Low,
            High        => G.Reference.High,
            Locacc      => Locacc,
            Orientation => Orient_G,
            Crossing    => G.Crossing,
            Linked      => Passage.Linked,
            Seq         => Seq_Counter);
         --  3.8.5.2.2: the link met announced an unknown group (read
         --  before the group's own linking replaces the table)
         Repositioning : constant Boolean :=
           Link_Index in 1 .. Links.Count
           and then not Links.Links (Link_Index).Known_Id;
      begin
         if To_SOLR then
            Set_SOLR (A, Link_Index);
         end if;
         if Compliant then
            Set_LRBG (A);
         else
            Unlinked (Unlinked_Next) := A;
            Unlinked_Next := (if Unlinked_Next = 1 then 2 else 1);
         end if;
         --  3.6.1.4
         Pos_Status := Valid;
         --  3.6.6.4.2: a geographical reference group detected
         Anchor_Geo (A);
         --  3.14.3.6: the group locates the
         --  train, its information is ignored
         if not Passage_Ignored then
            Take_Packets (A, T, S);
            Record_Taken (A, T, S, Repositioning);
         end if;
      end;
   end Take_Group;

   --  The passage is over: accept or reject its group (see the spec)
   --  @req 3.4.2.3.2.2, 3.4.4.4.2, 3.4.4.4.2.1, 3.4.4.4.2.1 a), 3.4.4.4.2.1 b)
   --  @req 3.4.4.4.2.1 c), 3.4.4.4.2.2, 3.4.4.4.3.2, 3.4.4.4.6.1, 3.4.4.4.7
   --  @req 3.4.4.5.1, 3.6.1.4, 3.6.2.2.2 a), 3.6.2.2.2 a) 1st bullet
   --  @req 3.6.2.2.2 a) 2nd bullet, 3.6.3.1.3, 3.6.3.1.3.1, 3.6.4.1.3
   --  @req 3.6.4.2.2, 3.6.4.2.2 a), 3.6.4.2.2 b)
   --  The reaction to the inconsistent message of the group Id of the
   --  passage, rejected (3.16.1.4): with linking checked, the reaction
   --  of the expected group when it is this one or its identity is
   --  unknown, none for another group (3.4.4.4.2); with linking not
   --  checked, the service brake unless packet 145 inhibits it, or the
   --  reaction of the last group announced. The service brake is a
   --  linking reaction of Q_LINKREACTION 1 (EVC_Procedures: "Balise read
   --  error", released at standstill). For an expected group of
   --  unknown identity, a group whose orientation its own balises give
   --  (Orientation, of the geometry) and which is crossed against the
   --  direction announced is surely not the expected one: no reaction
   --  (3.16.2.4.3.1 a); else the reaction (b). Decision: the error is
   --  recorded in both cases (3.16.1.4, the message rejected) and the
   --  window runs on in case a)
   --  @req 3.16.1.4, 3.16.2.4.1, 3.16.2.4.3, 3.16.2.4.3.1, 3.16.2.4.3.1 a)
   --  @req 3.16.2.4.3.1 b)
   --  @req 3.16.2.4.4, 3.16.2.4.4.1 b), 3.16.2.4.4.3, 3.16.2.4.4.4
   --  @req 3.16.2.5.1, 3.16.2.5.1.1, 3.16.2.5.3, 3.16.4.3
   procedure React_Inconsistent (Id : Identity_T; Orientation : Direction_T)
     with Global => (Input  => (Check_Linking, Passage),
                     In_Out => (Links, Events, Event_N, Reaction_Flag,
                                Reaction_Value))
   is
      K : EVC_Linking.Link_Count_T := 0;
   begin
      if not Passage.Linked then
         --  3.16.2.5.1, 3.16.2.5.1.1 b)
         Put_Identity_Event (Inconsistent_Unlinked, Id);
         if not Reaction_Inhibited (Passage) then
            Request_Reaction (Q_LINKREACTION_Apply_Service_Brake,
                              Cause_Inconsistent, 0);
         end if;
      elsif Check_Linking and then EVC_Linking.Checked (Links) then
         declare
            E : constant EVC_Linking.Link_Index_T := Links.Expected;
            L : constant EVC_Linking.Link_T := Links.Links (E);
         begin
            if not L.Known_Id
              and then Orientation /= Unknown
              and then Same (Orientation, Links.Sense) /= L.Nominal
            then
               --  3.16.2.4.3.1 a): surely not the expected group
               Put_Identity_Event (Inconsistent_Linked, Id);
            elsif not L.Known_Id or else L.Id = Id then
               Put_Identity_Event (Inconsistent_Linked, Id);
               Request_Reaction (L.Reaction, Cause_Inconsistent, E);
               Next_Window;
            elsif EVC_Linking.Find (Links, Id, 1) = 0 then
               --  3.4.4.4.2, 3.16.2.4.3: rejected, no reaction; the error
               --  recorded, not reported (3.16.4.3)
               Put_Identity_Event (Inconsistent_Not_Announced, Id);
            end if;
         end;
      else
         Put_Identity_Event (Inconsistent_Linked, Id);
         if Check_Linking and then Links.Stored and then Links.Count >= 1
         then
            K := EVC_Linking.Find (Links, Id, Links.Count);
         end if;
         if K /= 0 then
            --  3.16.2.4.4.4: the last group announced, its window no
            --  longer supervised (3.4.4.4.6 a)
            Request_Reaction (Links.Links (K).Reaction, Cause_Inconsistent,
                              K);
         elsif not Reaction_Inhibited (Passage) then
            Request_Reaction (Q_LINKREACTION_Apply_Service_Brake,
                              Cause_Inconsistent, 0);
         end if;
      end if;
   end React_Inconsistent;

   --  The passage of the group Id is over: its message judged, then the
   --  group against the linking and taken. A group read during a
   --  movement opposite to the authorised direction (Passage_Ignored) is
   --  judged neither for the consistency of its message (3.16.2.4,
   --  3.16.2.5) nor against the linking (3.16.2.3, 3.4.4.4): no
   --  reaction, no error recorded, the window of the expected group as
   --  it was. Decision: it still locates the train when its message is
   --  consistent and no check of the linking applies to it (unlinked, or
   --  the linking not checked), its information not taken (Take_Group)
   --  @req 3.14.3.6, 3.17.3.3
   procedure Evaluate (Mode : Mode_T)
     with Pre => Passage.Open and then Passage.Count >= 1,
          Post => not Passage.Open
   is
      G           : constant Geometry_T := Geometry (Passage);
      Id          : constant Identity_T := Passage.Id;
      --  3.16.2.4.4.1 a), 3.16.2.5.1.1 a), 1st bullet. Decision: the
      --  orientation of the group can still be evaluated from its balises
      --  read (3.4.2.2), from linking information naming it (3.4.2.3.2.2)
      --  or, in level 2, from the RBC's assignment after a position report
      --  on two groups (3.4.2.3.3.1); the train's own orientation gives
      --  none (3.4.2.3.1: a single balise has no co-ordinate system)
      Oriented    : constant Boolean :=
        G.Orientation /= Unknown
        or else (Links.Stored and then EVC_Linking.Find (Links, Id, 1) /= 0)
        or else Last_Level = L2;
      Taken      : Boolean := False;
      Compliant   : Boolean := False;
      To_SOLR     : Boolean := False;
      Orient_G    : Direction_T := G.Orientation;
      Link_Index  : EVC_Linking.Link_Count_T := 0;
      Locacc      : Length_T := Default_Locacc_Cm;
      --  the direction of the train for the validity of the packets
      --  (3.6.3.1.3, 3.6.3.1.3.1) and the sense of their distances
      T           : Direction_T;
      S           : Sense_T;
   begin
      Passage.Open := False;
      --  3.16.2.7.1.1: a balise detected
      Missed_Last := False;
      if Passage_Ignored then
         if not Consistent (Passage, Oriented)
           or else (Passage.Linked and then Check_Linking
                    and then EVC_Linking.Checked (Links))
         then
            return;
         end if;
      elsif not Consistent (Passage, Oriented) then
         React_Inconsistent (Id, G.Orientation);
         return;
      end if;
      if not G.Has_Reference then
         --  the group cannot be located; its window, if any, runs on
         return;
      end if;

      if Mode in M_SL | M_PS | M_SH then
         T := G.Crossing;
      else
         T := (if Orient_Known then To_Direction (Orient) else Unknown);
      end if;
      S := (if T = Minus then Minus
            elsif T = Plus then Plus
            else Orient);

      Decide_Linking (Id, G, T, Taken, Compliant, To_SOLR, Link_Index,
                      Locacc, Orient_G);

      if not Taken then
         return;
      end if;

      Take_Group (Id, G, T, S, Compliant, To_SOLR, Link_Index, Locacc,
                  Orient_G);
   end Evaluate;

   --  Report triggers (3.6.5.1.4, 3.6.5.1.5)

   --  3.6.5.1.5 c), 3.15.1.3.1 b), c): what Evaluate_Triggers and
   --  Evaluate_Border compare, as a distance still to run
   function Report_Location_To_Go (Front : Boolean) return Length_T is
      Low  : constant Length_T := EVC_Odometry.Low;
      High : constant Length_T := EVC_Odometry.High;
      Best : Length_T := Max_Cm;

      function To_Go (It : Item_T) return Length_T is
        (if Front then
            Clamp_Length
              (Diff (It.D, Max_Safe (Estimated (It.Ref, It.Sense, Front_X),
                                     EVC_Location.Doubt_Under
                                       (It.Ref, It.Sense, Low, High))))
         else
            Clamp_Length
              (Diff (It.D, Diff (Min_Safe
                                   (Estimated (It.Ref, It.Sense, Front_X),
                                    EVC_Location.Doubt_Over
                                      (It.Ref, It.Sense, Low, High)),
                                 Train_Length))));
   begin
      for I in Locations'Range loop
         pragma Loop_Invariant (True);
         if Locations (I).Valid
           and then (Locations (I).Kind = Max_Item) = Front
           and then (Front or else Length_Known)
         then
            Best := Length_T'Min (Best, To_Go (Locations (I)));
         end if;
      end loop;
      if Front and then Border (1).Valid then
         Best := Length_T'Min (Best, To_Go (Border (1)));
      elsif not Front and then Border (2).Valid and then Length_Known then
         Best := Length_T'Min (Best, To_Go (Border (2)));
      end if;
      return Best;
   end Report_Location_To_Go;

   --  3.16.2.2.1, 3.16.2.5.1 b): the passage of balises detected without
   --  a decoded telegram, none of the group read, is over: a group of
   --  unknown identity, unlinked, its message inconsistent. Decision: it
   --  ends when the train is Group_End_Cm beyond the last detection, as
   --  a passage over a group read (3.16.2.2.2 a); an expected group's
   --  window runs on (its identity cannot be told); none while the
   --  passage is ignored (3.14.3.6, as Evaluate)
   --  @req 3.16.2.2.1, 3.16.2.5.1 b)
   procedure Evaluate_Detected
     with Pre => Passage.Open and then Passage.Count = 0,
          Post => not Passage.Open
   is
   begin
      Passage.Open := False;
      --  3.16.2.7.1.1: a balise detected
      Missed_Last := False;
      if not Passage_Ignored then
         React_Inconsistent (Unknown_Identity, Unknown);
      end if;
   end Evaluate_Detected;

   --  3.15.1.3.1 b), c), 5.15.1.4: the RBC/RBC border passed by the max
   --  safe front end (1), by the min safe rear end (2), as the locations
   --  of packet 58 (Table 2a); 3.17.2.8 e): by the max safe front end of
   --  the engine (3), without a trigger; each once
   procedure Evaluate_Border is
      Low  : constant Length_T := EVC_Odometry.Low;
      High : constant Length_T := EVC_Odometry.High;

      --  The max safe end of front end X past the border item K
      function Max_Passed (K : Positive; X : Dist_T) return Boolean is
        (Border (K).Valid
         and then Max_Safe (Estimated (Border (K).Ref, Border (K).Sense, X),
                            EVC_Location.Doubt_Under
                              (Border (K).Ref, Border (K).Sense, Low, High))
                  >= Border (K).D)
        with Pre => K in Border'Range;
   begin
      if Max_Passed (1, Front_X) then
         Triggers.Border_Front := True;
         Border (1).Valid := False;
      end if;
      if Max_Passed (3, Engine_Front_X) then
         Border (3).Valid := False;
      end if;
      if Border (2).Valid and then Length_Known then
         declare
            It  : constant Item_T := Border (2);
            Est : constant Dist_T := Estimated (It.Ref, It.Sense, Front_X);
         begin
            if Diff (Min_Safe (Est, EVC_Location.Doubt_Over
                                      (It.Ref, It.Sense, Low, High)),
                     Train_Length) >= It.D
            then
               Triggers.Border_Rear := True;
               Border (2).Valid := False;
            end if;
         end;
      end if;
   end Evaluate_Border;

   procedure Evaluate_Triggers (Mode : Mode_T; Level : Level_T)
   is
      Standstill : constant Boolean := EVC_Odometry.Standstill;
   begin
      if Standstill and then not Last_Standstill then
         Triggers.Standstill_Reached := True;
      elsif Last_Standstill and then not Standstill then
         Triggers.Standstill_Left := True;
      end if;
      Last_Standstill := Standstill;
      if Mode_Seen then
         Triggers.Mode_Changed := Mode /= Last_Mode;
         Triggers.Level_Changed := Level /= Last_Level;
      end if;
      Last_Mode := Mode;
      Last_Level := Level;
      Mode_Seen := True;
      if Immediate_Pending then
         Triggers.Immediate := True;
         Immediate_Pending := False;
      end if;

      --  c): the max safe front end, the min safe rear end passed
      for I in Locations'Range loop
         if Locations (I).Valid then
            declare
               It   : constant Item_T := Locations (I);
               Est  : constant Dist_T :=
                 Estimated (It.Ref, It.Sense, Front_X);
               Low  : constant Length_T := EVC_Odometry.Low;
               High : constant Length_T := EVC_Odometry.High;
            begin
               if It.Kind = Max_Item then
                  if Max_Safe (Est, EVC_Location.Doubt_Under
                                      (It.Ref, It.Sense, Low, High))
                     >= It.D
                  then
                     Triggers.Location_Passed := True;
                     Locations (I).Valid := False;
                  end if;
               elsif Length_Known
                 and then Diff (Min_Safe (Est, EVC_Location.Doubt_Over
                                                 (It.Ref, It.Sense,
                                                  Low, High)),
                                Train_Length) >= It.D
               then
                  Triggers.Location_Passed := True;
                  Locations (I).Valid := False;
               end if;
            end;
         end if;
      end loop;
      Evaluate_Border;
   end Evaluate_Triggers;

   procedure Evaluate_Periods (Now_Ms : Unsigned_64)
   is
   begin
      --  a) and b)
      if T_Cycloc_Ms > 0 and then Now_Ms - Last_Report_Ms >= T_Cycloc_Ms
      then
         Triggers.Periodic_Time := True;
         Last_Report_Ms := Now_Ms;
      end if;
      if D_Cycloc > 0
        and then Growth (EVC_Odometry.Travelled, Last_Report_Travel)
                 >= D_Cycloc
      then
         Triggers.Periodic_Distance := True;
         Last_Report_Travel := EVC_Odometry.Travelled;
      end if;
   end Evaluate_Periods;

   --  For the stored information

   function Taken_Count return Natural is (Taken_N)
     with Refined_Global => Taken_N;

   function Taken (I : Positive) return Taken_T is (Taken_List (I))
     with Refined_Global => (Input => Taken_List, Proof_In => Taken_N);

   function Taken_Packet_Count (J : Positive) return Natural is
     (if J <= Taken_Tel_N then Taken_Tels (J).Count else 0)
     with Refined_Global => (Taken_Tels, Taken_Tel_N);

   function Taken_Entry (J, P : Positive) return ETCS_Packet_Index.Entry_T
   is (Taken_Tels (J).Index (P))
     with Refined_Global => (Input => Taken_Tels, Proof_In => Taken_Tel_N);

   function Taken_Version (J : Positive) return M_VERSION_T is
     (if J <= Taken_Tel_N then Taken_Tels (J).Header.M_VERSION else 0)
     with Refined_Global => (Taken_Tels, Taken_Tel_N);

   procedure Open_Taken_Packet (J, P : Positive;
                                R    : in out ETCS_Bits.Reader)
     with Refined_Global => (Input => Taken_Tels, Proof_In => Taken_Tel_N)
   is
   begin
      ETCS_Telegram.Open_Packet (Taken_Tels (J), P, R);
   end Open_Taken_Packet;

   --  Operations

   procedure Clear
   is
   begin
      EVC_Odometry.Clear;
      Antenna_Offset := (Plus  => EVC_Config.Default.Antenna_To_Cab_A,
                         Minus => EVC_Config.Default.Antenna_To_Cab_B);
      Manoeuvre := (others => <>);
      Gamma := (others => <>);
      Orient := Plus;
      Orient_Known := False;
      Cab_In := No_Cab;
      Pos_Status := Unknown;
      Reported_Status := Unknown;
      LRBG_A := (others => <>);
      Prev_A := (others => <>);
      SOLR_A := (others => <>);
      Recent := (others => No_Recent);
      Recent_Next := 1;
      Unlinked := (others => No_Anchor);
      Unlinked_Next := 1;
      Seq_Counter := 0;
      Links := (others => <>);
      Accept_Linking := True;
      Accept_Infill_Linking := False;
      Accept_Geo := True;
      Check_Linking := True;
      Crossed_Link := 0;
      Crossed_Ref := (others => <>);
      Crossed_Of := EVC_Linking.No_Link;
      Crossed_Ms := 0;
      Crossed_Wait_Ms := 0;
      Held := (others => No_Held);
      Ignore_Groups := False;
      Passage := (others => <>);
      Passage.Open := False;
      Pending := (others => ETCS_Telegram.No_Telegram);
      Pending_Stamp := (others => 0);
      Pending_Detected := (others => False);
      Pending_N := 0;
      Events := (others => No_Event);
      Event_N := 0;
      Reaction_Flag := False;
      Reaction_Value := 2;
      Unexpected_Flag := False;
      Missed_Flag := False;
      Missed_Last := False;
      Repos_Watch := No_Watch;
      Odo_Reported := 0;
      Cold_Reported := False;
      Geo_Refs := (others => No_Geo_Ref);
      Geo_Current := (others => <>);
      Geo_Value := 0;
      Geo_Valid := False;
      Params_Stored := False;
      T_Cycloc_Ms := 0;
      D_Cycloc := 0;
      M_Loc := 2;
      Border := (others => No_Item);
      Locations := (others => No_Item);
      Last_Report_Ms := 0;
      Now_Seen := 0;
      Last_Report_Travel := 0;
      Immediate_Pending := False;
      Triggers := No_Triggers;
      Last_Standstill := True;
      Last_Mode := M_NP;
      Last_Level := L0;
      Mode_Seen := False;
      Train_Length := 0;
      Length_Known := False;
      Taken_List := (others => No_Taken);
      Taken_N := 0;
      Linking_New := False;
      Linking_Rank := No_Rank;
      Eval_Rank := No_Rank;
      Radio_Ranks := (others => No_Rank);
      Pending_Rank := (others => No_Rank);
      Taken_Tels := (others => ETCS_Telegram.No_Telegram);
      Taken_Tel_N := 0;
      Passage_Ms := 0;
      Passage_Ignored := False;
      Previous_Ms := 0;
   end Clear;

   procedure Receive_Telegram (T : ETCS_Telegram.Telegram_T;
                               Stamp : Unsigned_32;
                               Rank : Rank_T := No_Rank)
   is
   begin
      if Pending_N < Max_Pending then
         Pending_N := Pending_N + 1;
         Pending (Pending_N) := T;
         Pending_Detected (Pending_N) := False;
         Pending_Stamp (Pending_N) := Stamp;
         Pending_Rank (Pending_N) := Rank;
      end if;
   end Receive_Telegram;

   procedure Refuse_Taken (Id : Identity_T; Linked : Boolean) is
      K : EVC_Linking.Link_Count_T := 0;
   begin
      if Linked then
         Put_Identity_Event (Inconsistent_Linked, Id);
         if Check_Linking and then Links.Stored and then Links.Count >= 1
         then
            K := EVC_Linking.Find (Links, Id, Links.Count);
         end if;
      else
         Put_Identity_Event (Inconsistent_Unlinked, Id);
      end if;
      if K /= 0 then
         Request_Reaction (Links.Links (K).Reaction, Cause_Inconsistent, K);
      else
         Request_Reaction (Q_LINKREACTION_Apply_Service_Brake,
                           Cause_Inconsistent, 0);
      end if;
   end Refuse_Taken;

   procedure Refuse_Shortening is
   begin
      if not (Reaction_Flag
              and then (for some I in 1 .. Event_N =>
                Events (I).Kind = Linking_Reaction
                and then Events (I).B2
                           = Unsigned_8 (Q_LINKREACTION_Apply_Service_Brake)
                and then Events (I).B3 = Cause_Inconsistent
                and then Events (I).B4 = 0))
      then
         Request_Reaction (Q_LINKREACTION_Apply_Service_Brake,
                           Cause_Inconsistent, 0);
      end if;
   end Refuse_Shortening;

   procedure Receive_Refused (H : ETCS_Telegram.Header_T;
                              Stamp : Unsigned_32;
                              Compliant : Boolean := False;
                              Rank : Rank_T := No_Rank)
   is
   begin
      if Pending_N < Max_Pending then
         Pending_N := Pending_N + 1;
         Pending (Pending_N) := ETCS_Telegram.No_Telegram;
         Pending (Pending_N).Header := H;
         Pending_Detected (Pending_N) := False;
         if Compliant then
            Pending (Pending_N).Bits := ETCS_Telegram.Short_Bits;
         end if;
         Pending_Stamp (Pending_N) := Stamp;
         Pending_Rank (Pending_N) := Rank;
      end if;
   end Receive_Refused;

   procedure Receive_Detection (Stamp : Unsigned_32) is
   begin
      if Pending_N < Max_Pending then
         Pending_N := Pending_N + 1;
         Pending (Pending_N) := ETCS_Telegram.No_Telegram;
         Pending_Detected (Pending_N) := True;
         Pending_Stamp (Pending_N) := Stamp;
         Pending_Rank (Pending_N) := No_Rank;
      end if;
   end Receive_Detection;

   --  3.16.2.2.2 c): the telegram I of the cycle, placed on the frame
   --  as it was when its balise was passed, opens, extends or closes the
   --  passage of its group; a passage of balises detected without a
   --  telegram is adopted by it (EVC_Balise_Groups.Detect)
   procedure Take_Telegram (Mode : Mode_T; I : Pending_Index_T) is
      T    : ETCS_Telegram.Telegram_T renames Pending (I);
      R    : constant Reading_T :=
        (N_PIG  => T.Header.N_PIG,
         M_DUP  => T.Header.M_DUP,
         X      => EVC_Odometry.To_Frame (Pending_Stamp (I)),
         Low    => EVC_Odometry.Low,
         High   => EVC_Odometry.High,
         Motion => EVC_Odometry.Last_Direction,
         --  Receive_Refused: the header alone, no bits
         Decoded => T.Bits /= 0);
      Kept : Count_T := 0;
   begin
      --  3.8.5.1.5, decision (the text names no moment of reception of a
      --  group's message): it is received when its passage is closed
      --  and judged (3.16.2.4), at the telegram that completes it or of
      --  another group (3.16.2.2.2 b), c)), here, or at the end of the
      --  cycle when the train went on beyond it (a), End_Cycle), not at
      --  its first telegram: its information is not used before
      Eval_Rank := Pending_Rank (I);
      if Passage.Open and then Passage.Count = 0 then
         --  the balises detected just before, of this group
         Kept := Passage.Detected;
         Passage.Open := False;
      elsif Passage.Open and then Passage.Id /= Identity (T.Header) then
         --  3.16.2.2.2 c): a balise of another group
         Evaluate (Mode);
      end if;
      if not Passage.Open then
         Start (Passage, T, R);
         Passage.Detected := Natural'Min (Kept, Max_Balises - 1);
         Passage_Ms := Previous_Ms;
         --  the balises detected just before count with it
         Passage_Ignored := Ignore_Groups
                            or else (Kept > 0 and then Passage_Ignored);
      else
         Passage_Ignored := Passage_Ignored or else Ignore_Groups;
         if Passage.Count < Max_Balises
           and then not Has (Passage, R.N_PIG)
         then
            Add (Passage, T, R);
         end if;
      end if;
      if Passage.Open and then Passage.Count >= 1
        and then Complete (Passage)
      then
         Evaluate (Mode);
      end if;
   end Take_Telegram;

   --  3.16.2.5.1 b): a balise detected at X without a decoded telegram,
   --  a balise of the passage open or a passage of its own
   procedure Take_Detection (X : Dist_T) is
   begin
      if not Passage.Open then
         Passage_Ms := Previous_Ms;
         Passage_Ignored := Ignore_Groups;
      else
         Passage_Ignored := Passage_Ignored or else Ignore_Groups;
      end if;
      Detect (Passage, X);
   end Take_Detection;

   --  3.16.2.2.2 c): the telegrams of the cycle, placed on the
   --  frame as it was when their balises were passed, open, extend or
   --  close the passage of their group; a passage closed is evaluated
   --  (3.4.4.4, 3.6.4.2). The frame, the orientation and the cab do not
   --  change; with no telegram, neither do the passage and the LRBG.
   procedure Take_Telegrams (Mode : Mode_T)
     with Post => Pending_N = 0
                  and then EVC_Odometry.Low = EVC_Odometry.Low'Old
                  and then EVC_Odometry.High = EVC_Odometry.High'Old
                  and then Orient = Orient'Old
                  and then Orient_Known = Orient_Known'Old
                  and then Cab_In = Cab_In'Old
                  and then (if Pending_N'Old = 0
                            then LRBG_A = LRBG_A'Old
                                 and then Passage.Open = Passage.Open'Old)
   is
      Low_0  : constant Length_T := EVC_Odometry.Low with Ghost;
      High_0 : constant Length_T := EVC_Odometry.High with Ghost;
   begin
      --  2. the telegrams of the cycle, placed on the frame as it was
      for I in 1 .. Pending_N loop
         pragma Loop_Invariant
           (EVC_Odometry.Low = Low_0 and then EVC_Odometry.High = High_0
            and then Orient = Orient'Loop_Entry
            and then Orient_Known = Orient_Known'Loop_Entry
            and then Cab_In = Cab_In'Loop_Entry);
         if Pending_Detected (I) then
            Take_Detection (EVC_Odometry.To_Frame (Pending_Stamp (I)));
         else
            Take_Telegram (Mode, I);
         end if;
      end loop;
      Pending_N := 0;
   end Take_Telegrams;

   --  The odometer sample of the cycle when Sampled, the odometer
   --  accuracy and a cold movement (3.15.8) recorded when they change;
   --  the frame deviations only grow (3.6.4.1.2)
   procedure Take_Odometer (Sampled : Boolean; Sample : Odometer_Sample_T)
     with Post => EVC_Odometry.Low >= EVC_Odometry.Low'Old
                  and then EVC_Odometry.High >= EVC_Odometry.High'Old
   is
      Odo_Code : Unsigned_8;
   begin
      if Sampled then
         EVC_Odometry.Apply (Sample);
      end if;
      Odo_Code := (if EVC_Odometry.Safety_Exceeded then 2
                   elsif EVC_Odometry.Impaired then 1 else 0);
      if Odo_Code /= Odo_Reported then
         Put_Event (Odometer_Accuracy, Odo_Code, 0, 0);
         Odo_Reported := Odo_Code;
      end if;
      --  3.15.8: a cold movement detected is recorded once (whether the
      --  information is available is EVC_Odometry.Cold; its use for the
   --  stored information, 4.11, is EVC_Core's Revalidate_Kept)
      if not Cold_Reported
        and then EVC_Odometry.Cold /= EVC_Odometry.Cold_Unknown
      then
         if EVC_Odometry.Cold = EVC_Odometry.Cold_Movement then
            Put_Event (Cold_Movement, 1, 0, 0);
         end if;
         Cold_Reported := True;
      end if;
   end Take_Odometer;

   --  The end of the cycle: 3.16.2.2.2 a), the passage closed when the
   --  train went on beyond its group; 3.16.2.3.1 b), the windows of the
   --  expected groups; the geographical position, the report triggers
   --  (3.6.5.1.4, 3.6.5.1.5) and the position status. The frame, the
   --  orientation, the cab and the telegrams waiting do not change; with
   --  no passage open, neither does the LRBG.
   procedure End_Cycle (Mode : Mode_T; Level : Level_T; Now_Ms : Unsigned_64)
     with Post => EVC_Odometry.Low = EVC_Odometry.Low'Old
                  and then EVC_Odometry.High = EVC_Odometry.High'Old
                  and then Orient = Orient'Old
                  and then Orient_Known = Orient_Known'Old
                  and then Cab_In = Cab_In'Old
                  and then Pending_N = Pending_N'Old
                  and then (if not Passage.Open'Old
                            then LRBG_A = LRBG_A'Old)
   is
   begin
      --  4. 3.16.2.2.2 a): the train went on beyond the group, after
      --  every input of the cycle
      if Passage.Open and then Passage.Count >= 1
        and then Abs_Dist (Diff (EVC_Odometry.Position,
                                 Geometry (Passage).Last_X))
                 > Group_End_Cm
      then
         Eval_Rank := Rank_End;
         Evaluate (Mode);
      elsif Passage.Open and then Passage.Count = 0
        and then Abs_Dist (Diff (EVC_Odometry.Position, Passage.Detected_X))
                 > Group_End_Cm
      then
         Evaluate_Detected;
      end if;
      --  no passage closed outside Update
      Eval_Rank := No_Rank;

      --  5. the windows of the expected groups, each held back while the
      --  open passage may be its own group
      Supervise_Windows (Now_Ms);

      --  6.
      Update_Geo;
      Evaluate_Triggers (Mode, Level);
      Evaluate_Periods (Now_Ms);
      if Pos_Status /= Reported_Status then
         Put_Event (Position_Status, Status_T'Pos (Pos_Status), 0, 0);
         Reported_Status := Pos_Status;
      end if;
   end End_Cycle;

   --  3.6.1.5 (SUBSET-034 2.5.1: one input per cab): the active cab
   --  defines the orientation; with none or both, the last one stays.
   --  3.6.6.4.3: a change of orientation deletes the announced
   --  geographical references.
   --  3.6.1.5.1: not while the orientation is a Supervised Manoeuvre's
   procedure Take_Cab (Cab_A_Active, Cab_B_Active : Boolean)
     with Post =>
            (if Manoeuvre.Fixed then Orient = Orient'Old)
            and then
            (if Cab_A_Active and then not Cab_B_Active
             then (Manoeuvre.Fixed or else Orient = Plus)
                  and then Orient_Known
                  and then Cab_In = Cab_A)
            and then
            (if Cab_B_Active and then not Cab_A_Active
             then (Manoeuvre.Fixed or else Orient = Minus)
                  and then Orient_Known
                  and then Cab_In = Cab_B)
            and then
            (if Cab_A_Active = Cab_B_Active
             then Orient = Orient'Old
                  and then Orient_Known = Orient_Known'Old
                  and then Cab_In = No_Cab)
   is
      New_Orient : Sense_T;
   begin
      if Cab_A_Active /= Cab_B_Active then
         New_Orient := (if Cab_A_Active then Plus else Minus);
         Cab_In := (if Cab_A_Active then Cab_A else Cab_B);
         if Manoeuvre.Fixed then
            New_Orient := Orient;
         end if;
         if Orient_Known and then New_Orient /= Orient then
            --  3.6.6.4.3: the announced references are deleted
            Geo_Refs := (others => No_Geo_Ref);
         end if;
         Orient := New_Orient;
         Orient_Known := True;
      else
         Cab_In := No_Cab;
      end if;
   end Take_Cab;

   procedure Update (Cab_A_Active : Boolean;
                     Cab_B_Active : Boolean;
                     Sampled      : Boolean;
                     Sample       : Odometer_Sample_T;
                     Mode         : Mode_T;
                     Level        : Level_T;
                     Now_Ms       : Unsigned_64)
   is
      Low_0      : constant Length_T := EVC_Odometry.Low with Ghost;
      High_0     : constant Length_T := EVC_Odometry.High with Ghost;
   begin
      Previous_Ms := Now_Seen;
      Now_Seen := Now_Ms;
      Taken_N := 0;
      Taken_Tel_N := 0;
      Linking_New := False;
      Linking_Rank := No_Rank;
      Event_N := 0;
      Reaction_Flag := False;
      Reaction_Value := 2;
      Unexpected_Flag := False;
      Missed_Flag := False;
      Triggers := No_Triggers;

      --  1. the orientation
      Take_Cab (Cab_A_Active, Cab_B_Active);

      --  2. the telegrams of the cycle
      Take_Telegrams (Mode);

      --  3. the odometer; its accuracy check in the modes of its row of
      --  the 4.5.2 Table only (3.6.8.5 to 3.6.8.7)
      EVC_Odometry.Set_Check (Odometer_Check_Mode (Mode));
      Take_Odometer (Sampled, Sample);

      --  4. to 6.
      End_Cycle (Mode, Level, Now_Ms);

      --  3.6.4.1.2: the frame deviations only grew in this cycle
      pragma Assert (EVC_Odometry.Low >= Low_0
                     and then EVC_Odometry.High >= High_0);
      Lemma_Doubts_Grow
        (LRBG_A, Orient, Low_0, High_0,
         EVC_Odometry.Low, EVC_Odometry.High);
   end Update;

   procedure Set_Antenna (To_Cab_A, To_Cab_B : EVC_Config.Antenna_Offset_T)
   is
   begin
      Antenna_Offset := (Plus => To_Cab_A, Minus => To_Cab_B);
   end Set_Antenna;

   procedure Set_Train_Length (Length : Length_T)
   is
   begin
      Train_Length := Length;
      Length_Known := True;
   end Set_Train_Length;

   procedure Unset_Train_Length
   is
   begin
      Length_Known := False;
   end Unset_Train_Length;

   function Manoeuvre_Orientation return Boolean is (Manoeuvre.Fixed)
     with Refined_Global => Manoeuvre;

   function Manoeuvre_Direction return Natural is
     (if not Manoeuvre.Fixed or else Cab_In = No_Cab then 0
      elsif Orient = (if Cab_In = Cab_A then Plus else Minus) then 1
      else 2)
     with Refined_Global => (Manoeuvre, Cab_In, Orient);

   --  The front end of the consist C along the orientation O: the far end
   --  of the consist in front of the engine when O is the side of the
   --  active cab, else of the consist in rear of it (which includes the
   --  engine, 3.18.3.2.4), from the active cab's end; Reach from the
   --  antenna along O, the confidence interval widened by the consist's
   --  minimum and maximum (3.6.4.1.5)
   function Consist_End (O : Sense_T; C : EVC_Train_Data.Consist_T)
     return Manoeuvre_T
     with Global => (Cab_In, Antenna_Offset),
          Post   => Consist_End'Result.Fixed and then Consist_End'Result.Moved
   is
      Cab_S : constant Sense_T :=
        (case Cab_In is
            when Cab_A  => Plus,
            when Cab_B  => Minus,
            when No_Cab => O);
   begin
      if O = Cab_S then
         return (Fixed => True, Moved => True,
                 Reach => Sum (Antenna_Offset (Cab_S), Metres (C.Front_Nom)),
                 Over  => Clamp_Length
                   (Metres (C.Front_Nom) - Metres (C.Front_Min)),
                 Under => Clamp_Length
                   (Metres (C.Front_Max) - Metres (C.Front_Nom)));
      else
         return (Fixed => True, Moved => True,
                 Reach => Diff (Metres (C.Rear_Nom), Antenna_Offset (Cab_S)),
                 Over  => Clamp_Length
                   (Metres (C.Rear_Nom) - Metres (C.Rear_Min)),
                 Under => Clamp_Length
                   (Metres (C.Rear_Max) - Metres (C.Rear_Nom)));
      end if;
   end Consist_End;

   function Turned_Front_X (C : EVC_Train_Data.Consist_T) return Dist_T is
     (Advance (EVC_Odometry.Position, EVC_Distances.Opposite (Orient),
               Consist_End (EVC_Distances.Opposite (Orient), C).Reach))
     with Refined_Global => (Orient, Cab_In, Antenna_Offset,
                             EVC_Odometry.State);

   procedure Shift_For_Manoeuvre (Opposite : Boolean;
                                  C        : EVC_Train_Data.Consist_T)
   is
      New_O : constant Sense_T := EVC_Distances.Opposite (Orient);
   begin
      if not Opposite then
         --  3.18.3.2.5.1: the first authorisation in the train
         --  orientation moves the front end to the far end of the consist
         --  in front of the engine; a later one keeps the front end
         if not Manoeuvre.Fixed then
            Manoeuvre := Consist_End (Orient, C);
         end if;
         return;
      end if;
      Manoeuvre := Consist_End (New_O, C);
      --  3.6.6.4.3: a change of orientation deletes the announced
      --  geographical references
      Geo_Refs := (others => No_Geo_Ref);
      Orient := New_O;
   end Shift_For_Manoeuvre;

   procedure End_Manoeuvre
   is
   begin
      Manoeuvre := (others => <>);
   end End_Manoeuvre;

   procedure Set_Gamma (On : Boolean; C : EVC_Train_Data.Consist_T)
   is
      E : constant Manoeuvre_T := Consist_End (Orient, C);
   begin
      if On then
         Gamma := (Over => E.Over, Under => E.Under);
      else
         Gamma := (others => <>);
      end if;
   end Set_Gamma;

   function Front_Shifted return Boolean is (Manoeuvre.Moved)
     with Refined_Global => Manoeuvre;

   procedure Set_Standby_Front (On : Boolean; C : EVC_Train_Data.Consist_T)
   is
      E : constant Manoeuvre_T := Consist_End (Orient, C);
   begin
      if Manoeuvre.Fixed then
         return;
      elsif On then
         Manoeuvre := (Fixed => False, Moved => True, Reach => E.Reach,
                       Over  => E.Over, Under => E.Under);
      else
         Manoeuvre := (others => <>);
      end if;
   end Set_Standby_Front;

   procedure Set_Report_Parameters
     (P   : ETCS_Track_Packets.P58.Packet_T;
      Ref : Identity_T;
      OK  : out Boolean)
   is
      Scale : constant Natural := Natural (P.Q_SCALE);
      A     : Anchor_T;
      D     : Length_T := 0;
   begin
      OK := False;
      if not Valid_Scale (Scale) or else P.M_LOC > 2 then
         return;
      end if;
      if LRBG_A.Valid and then LRBG_A.Id = Ref then
         A := LRBG_A;
      elsif SOLR_A.Valid and then SOLR_A.Id = Ref then
         A := SOLR_A;
      else
         --  3.6.2.2.2 c): one of the last LRBGs; its last passage
         declare
            Found : constant Natural := Latest (Ref);
         begin
            if Found = 0 then
               return;
            end if;
            A := Recent (Found).A;
         end;
      end if;
      OK := True;
      Params_Stored := True;
      T_Cycloc_Ms := (if P.T_CYCLOC = T_CYCLOC_Infinite then 0
                      else Unsigned_64 (P.T_CYCLOC) * 1000);
      D_Cycloc := (if P.D_CYCLOC = D_CYCLOC_The_Train_Has_Not then 0
                   else Scaled (Natural (P.D_CYCLOC), Scale));
      M_Loc := P.M_LOC;
      Immediate_Pending := P.M_LOC = 0;
      Last_Report_Ms := Now_Seen;
      Last_Report_Travel := EVC_Odometry.Travelled;
      Locations := (others => No_Item);
      for K in 1 .. Natural (P.N_ITER) loop
         pragma Loop_Invariant (D <= Cm_T (K - 1) * 32_767 * 1000);
         D := D + Scaled (Natural (P.D_LOC_List (K).D_LOC), Scale);
         --  Table 2a: "min" for the min safe rear end, "max" for the max
         --  safe front end
         Locations (K) :=
           (Valid        => True,
            Kind         => (if P.D_LOC_List (K).Q_LGTLOC = 1 then Max_Item
                             else Min_Item),
            Ref          => A,
            Sense        => Orient,
            D            => D,
            Last_C       => False,
            Last_C_Later => False);
         --  3.6.4.2.5: referred to the SOLR at once
         Relocate_Item (Locations (K));
      end loop;
   end Set_Report_Parameters;

   procedure Set_Border (Ref : Identity_T; D : Length_T; OK : out Boolean)
   is
      A : Anchor_T;
   begin
      OK := False;
      if LRBG_A.Valid and then LRBG_A.Id = Ref then
         A := LRBG_A;
      elsif SOLR_A.Valid and then SOLR_A.Id = Ref then
         A := SOLR_A;
      else
         declare
            Found : constant Natural := Latest (Ref);
         begin
            if Found = 0 then
               return;
            end if;
            A := Recent (Found).A;
         end;
      end if;
      OK := True;
      for K in Border'Range loop
         Border (K) :=
           (Valid        => True,
            Kind         => (if K = 2 then Min_Item else Max_Item),
            Ref          => A,
            Sense        => Orient,
            D            => D,
            Last_C       => False,
            Last_C_Later => False);
         Relocate_Item (Border (K));
      end loop;
   end Set_Border;

   procedure Delete_Border is
   begin
      Border := (others => No_Item);
      Triggers.Border_Front := False;
      Triggers.Border_Rear := False;
   end Delete_Border;

   procedure Report_Sent (Now_Ms : Unsigned_64)
   is
   begin
      Last_Report_Ms := Now_Ms;
      Last_Report_Travel := EVC_Odometry.Travelled;
   end Report_Sent;

   procedure Delete_Report_Parameters
   is
   begin
      Params_Stored := False;
      T_Cycloc_Ms := 0;
      D_Cycloc := 0;
      M_Loc := 2;
      Locations := (others => No_Item);
      Immediate_Pending := False;
   end Delete_Report_Parameters;

   procedure Radio_Origin (Id      : Identity_T;
                           Shifted : Boolean;
                           Shift   : Dist_T;
                           Origin  : out EVC_Origins.Count_T;
                           G, T    : out Direction_T;
                           S       : out Sense_T;
                           Reversed : Boolean := False)
   is
      A     : Anchor_T;
      Found : Natural;
      D     : Dist_T := 0;
   begin
      Origin := 0;
      S := (if Reversed then Opposite (Orientation) else Orientation);
      T := To_Direction (S);
      G := Unknown;
      if LRBG_A.Valid and then LRBG_A.Id = Id then
         A := LRBG_A;
      elsif SOLR_A.Valid and then SOLR_A.Id = Id then
         A := SOLR_A;
      else
         Found := Latest (Id);
         if Found = 0 then
            return;
         end if;
         A := Recent (Found).A;
      end if;
      G := Assigned (A);
      if Shifted then
         --  7.5.1.17: D_REF along the nominal direction of the group
         if A.Orientation = Unknown then
            return;
         end if;
         D := (if A.Orientation = T then Shift else -Shift);
      end if;
      EVC_Origins.Allocate (A, S, Origin);
      if Origin /= 0 then
         declare
            O : EVC_Origins.Origin_T := EVC_Origins.Get (Origin);
         begin
            O.Est.D := D;
            O.Min.D := D;
            O.Max.D := D;
            if SOLR_A.Valid and then SOLR_A.Id /= A.Id then
               Relocate_Item (O.Est);
               Relocate_Item (O.Min);
               Relocate_Item (O.Max);
            end if;
            O.Used := True;
            EVC_Origins.Put (Origin, O);
         end;
      end if;
   end Radio_Origin;

   function Radio_Valid_For (Id : Identity_T; Q_DIR : Q_DIR_T) return Boolean
   is
      G     : Direction_T := Unknown;
      Found : Natural;
   begin
      if LRBG_A.Valid and then LRBG_A.Id = Id then
         G := Assigned (LRBG_A);
      elsif SOLR_A.Valid and then SOLR_A.Id = Id then
         G := Assigned (SOLR_A);
      else
         Found := Latest (Id);
         if Found /= 0 then
            G := Recent (Found).A.Orientation;
         end if;
      end if;
      return G = Unknown or else To_Direction (Orientation) = Unknown
        or else Valid_For (Q_DIR, G, To_Direction (Orientation));
   end Radio_Valid_For;

   procedure Assign_Coordinate_System (Id      : Identity_T;
                                       Nominal : Boolean;
                                       OK      : out Boolean)
   is
      Found : Natural;
      G     : Direction_T;
   begin
      OK := False;
      for I in Recent_Index_T loop
         --  not unrolled by the proof, nothing needed after the loop
         pragma Loop_Invariant (True);
         if Recent (I).A.Valid and then Recent (I).A.Id = Id
           and then Recent (I).Ambiguous
         then
            --  3.4.2.3.3.8
            return;
         end if;
      end loop;
      --  the direction reference of the last report based on the group
      --  (3.4.2.3.3.6)
      Found := Latest (Id);
      if Found = 0 or else Recent (Found).Dref = Unknown then
         return;
      end if;
      G := (if Nominal then Recent (Found).Dref
            elsif Recent (Found).Dref = Plus then Minus
            else Plus);
      --  the orientation is the group's, every passage kept of it
      for I in Recent_Index_T loop
         --  not unrolled by the proof, nothing needed after the loop
         pragma Loop_Invariant (True);
         if Recent (I).A.Valid and then Recent (I).A.Id = Id then
            Recent (I).A.Orientation := G;
         end if;
      end loop;
      OK := True;
   end Assign_Coordinate_System;

   procedure Take_Radio_Assignment is
      pragma Warnings
        (GNATprove, Off, """OK"" is set by ""Assign_Coordinate_System""*",
         Reason => "a refusal is not recorded (the decision of the spec)");
      A  : constant EVC_Radio_Info.Assignment_T := EVC_Radio_Info.Assignment;
      OK : Boolean;
   begin
      if A.Valid then
         Assign_Coordinate_System (A.Id, A.Nominal, OK);
      end if;
   end Take_Radio_Assignment;

   procedure Keep (K : out Kept_Position_T)
   is
   begin
      K := (others => <>);
      if (LRBG_A.Valid or else SOLR_A.Valid) and then Pos_Status /= Unknown
      then
         declare
            R : constant Anchor_T :=
              (if LRBG_A.Valid then LRBG_A else SOLR_A);
         begin
            K.Known := True;
            K.Ref := R;
            K.Unlinked := not LRBG_A.Valid;
            K.Ref.Locacc := Length_T'Max (Add (Over_From (R), Gamma_Over),
                                          Add (Under_From (R), Gamma_Under));
            K.Away := Diff (EVC_Odometry.Position, R.X);
            K.Orient := Orient;
            K.Orient_Known := Orient_Known;
         end;
      end if;
   end Keep;

   procedure Restore (K : Kept_Position_T)
   is
      A : Anchor_T := K.Ref;
   begin
      if K.Known and then K.Ref.Valid then
         A.X := Diff (EVC_Odometry.Position, K.Away);
         A.Low := EVC_Odometry.Low;
         A.High := EVC_Odometry.High;
         if not K.Unlinked then
            LRBG_A := A;
         end if;
         SOLR_A := A;
         Orient := K.Orient;
         Orient_Known := K.Orient_Known;
         Pos_Status := Invalid;
      end if;
   end Restore;

   procedure Revalidate
   is
   begin
      if Pos_Status = Invalid then
         Pos_Status := Valid;
      end if;
   end Revalidate;

   procedure Invalidate
   is
   begin
      if Pos_Status /= Unknown then
         Pos_Status := Invalid;
      end if;
   end Invalidate;

   procedure Delete_Position
   is
   begin
      Pos_Status := Unknown;
      LRBG_A := (others => <>);
      Prev_A := (others => <>);
      SOLR_A := (others => <>);
      Recent := (others => No_Recent);
      Unlinked := (others => No_Anchor);
   end Delete_Position;

   procedure Set_Linking_Context (Accept_Info, Check : Boolean;
                                  Accept_P79 : Boolean := True;
                                  Ignore_Info : Boolean := False;
                                  Accept_Infill : Boolean := False) is
   begin
      Accept_Linking := Accept_Info;
      Accept_Infill_Linking := Accept_Infill;
      Accept_Geo := Accept_P79;
      Ignore_Groups := Ignore_Info;
      Check_Linking := Check;
   end Set_Linking_Context;

   procedure Take_Released_Linking (R     : in out ETCS_Bits.Reader;
                                    Group : Identity_T;
                                    S     : Sense_T)
   is
      P  : ETCS_Track_Packets.P5.Packet_T;
      L  : EVC_Linking.Linking_T;
      OK : Boolean;
      K  : EVC_Linking.Link_Count_T := 0;
   begin
      ETCS_Track_Packets.P5.Decode (R, P, OK);
      if not OK then
         return;
      end if;
      EVC_Linking.From_Packet (P, Group, S, L, OK);
      if not OK or else not SOLR_A.Valid then
         return;
      end if;
      if SOLR_A.Id /= Group then
         K := EVC_Linking.Find (L, SOLR_A.Id, 1);
         if K = 0 then
            return;
         end if;
      end if;
      Hold (Passed_Window);
      Links := L;
      Links.Solr := K;
      Links.Expected := K + 1;
      Skip_Passed_Windows;
      --  3.8.5.1.5: a shortened MA released with it deletes only what
      --  was stored before (Delete_Linking_Beyond)
      Linking_New := True;
   end Take_Released_Linking;

   procedure Take_Released_Infill_Linking (R     : in out ETCS_Bits.Reader;
                                           Named : Identity_T;
                                           S     : Sense_T)
   is
      P  : ETCS_Track_Packets.P5.Packet_T;
      L  : EVC_Linking.Linking_T;
      OK : Boolean;
   begin
      ETCS_Track_Packets.P5.Decode (R, P, OK);
      if OK then
         EVC_Linking.From_Packet (P, Named, S, L, OK);
      end if;
      if OK then
         Commit_Infill_Linking (L, No_Rank);
      end if;
   end Take_Released_Infill_Linking;

   --  3.4.4.1.1, 4.8.1.6, 4.8.4
   procedure Take_Radio_Linking (Accepted : Boolean; First : Positive := 1)
   is
      R  : ETCS_Bits.Reader (ETCS_Bits.Max_Bytes);
      P  : ETCS_Track_Packets.P5.Packet_T;
      L  : EVC_Linking.Linking_T;
      O  : EVC_Origins.Origin_T;
      OK : Boolean;
      K  : EVC_Linking.Link_Count_T;
      After_136 : Boolean;
   begin
      if not Accepted or else not SOLR_A.Valid then
         return;
      end if;
      for I in First .. EVC_Radio_Info.Count loop
         pragma Loop_Invariant (True);
         --  a packet 5 after a packet 136 is infill information
         --  (Take_Radio_Infill_Linking)
         After_136 := False;
         for J in 1 .. EVC_Radio_Info.Packet_Count (I) loop
            pragma Loop_Invariant (True);
            declare
               Sl : constant EVC_Radio_Info.Slot_T := EVC_Radio_Info.Slot (I);
               E  : constant ETCS_Packet_Index.Entry_T :=
                 EVC_Radio_Info.Packet_Entry (I, J);
            begin
               if E.Kind = ETCS_Catalogue.Track_P136
                 and then Valid_For (E.Q_DIR, Sl.G, Sl.T)
               then
                  After_136 := True;
               end if;
               if E.Kind = ETCS_Catalogue.Track_P5 and then Sl.Origin /= 0
                 and then not After_136
                 and then Valid_For (E.Q_DIR, Sl.G, Sl.T)
               then
                  O := EVC_Origins.Get (Sl.Origin);
                  EVC_Radio_Info.Open_Packet (I, J, R);
                  ETCS_Track_Packets.P5.Decode (R, P, OK);
                  if OK and then O.Est.Valid
                    and then O.Est.Ref.Id = SOLR_A.Id
                  then
                     EVC_Linking.From_Packet (P, SOLR_A.Id, Sl.S, L, OK);
                     K := 0;
                     if OK and then O.Est.D /= 0 then
                        K := EVC_Linking.Find (L, SOLR_A.Id, 1);
                        OK := K /= 0;
                     end if;
                     if OK then
                        Hold (Passed_Window);
                        Links := L;
                        Linking_New := True;
                        Linking_Rank := Radio_Ranks (I);
                        Links.Solr := K;
                        Links.Expected := K + 1;
                        Skip_Passed_Windows;
                     end if;
                  end if;
               end if;
            end;
         end loop;
      end loop;
   end Take_Radio_Linking;

   --  3.7.3.1 n), 3.9.3.15
   procedure Take_Radio_Infill_Linking (Accepted : Boolean) is
      pragma Warnings
        (GNATprove, Off, """R"" is set by ""*"" but not used after*",
         Reason => "the reader of one packet is not used after it");
      R        : ETCS_Bits.Reader (ETCS_Bits.Max_Bytes);
      P        : ETCS_Track_Packets.P5.Packet_T;
      L        : EVC_Linking.Linking_T;
      OK       : Boolean;
      Named    : Identity_T;
      Named_OK : Boolean;
      Link_J   : Natural;
   begin
      if not Accepted then
         return;
      end if;
      for I in 1 .. EVC_Radio_Info.Count loop
         pragma Loop_Invariant (True);
         Named := (others => <>);
         Named_OK := False;
         Link_J := 0;
         for J in 1 .. EVC_Radio_Info.Packet_Count (I) loop
            pragma Loop_Invariant
              (Link_J <= EVC_Radio_Info.Packet_Count (I));
            declare
               Sl : constant EVC_Radio_Info.Slot_T := EVC_Radio_Info.Slot (I);
               E  : constant ETCS_Packet_Index.Entry_T :=
                 EVC_Radio_Info.Packet_Entry (I, J);
               X  : ETCS_Track_Packets.P136.Packet_T;
            begin
               if Sl.Origin /= 0 and then Valid_For (E.Q_DIR, Sl.G, Sl.T)
               then
                  if E.Kind = ETCS_Catalogue.Track_P136 then
                     EVC_Radio_Info.Open_Packet (I, J, R);
                     ETCS_Track_Packets.P136.Decode (R, X, OK);
                     if OK and then ETCS_Track_Packets.P136.Valid (X) then
                        Named :=
                          (NID_C  =>
                             (if X.Has_NID_C then X.NID_C
                              else EVC_Origins.Get (Sl.Origin)
                                     .Est.Ref.Id.NID_C),
                           NID_BG => X.NID_BG);
                        Named_OK := True;
                     end if;
                  elsif E.Kind = ETCS_Catalogue.Track_P5 and then Named_OK
                  then
                     Link_J := J;
                  end if;
               end if;
            end;
         end loop;
         if Link_J /= 0 and then Links.Stored
           and then EVC_Linking.Find (Links, Named, Links.Expected) /= 0
         then
            EVC_Radio_Info.Open_Packet (I, Link_J, R);
            ETCS_Track_Packets.P5.Decode (R, P, OK);
            if OK then
               EVC_Linking.From_Packet
                 (P, Named, EVC_Radio_Info.Slot (I).S, L, OK);
            end if;
            if OK then
               Commit_Infill_Linking (L, Radio_Ranks (I));
            end if;
         end if;
      end loop;
   end Take_Radio_Infill_Linking;

   procedure Delete_Linking is
   begin
      Links := (others => <>);
      Held := (others => No_Held);
   end Delete_Linking;

   procedure Next_Message is
   begin
      Linking_New := False;
      Linking_Rank := No_Rank;
      Eval_Rank := No_Rank;
   end Next_Message;

   procedure Set_Radio_Ranks (R : Radio_Ranks_T) is
   begin
      Radio_Ranks := R;
   end Set_Radio_Ranks;

   function Radio_Rank (I : EVC_Radio_Info.Index_T) return Rank_T is
     (Radio_Ranks (I));

   procedure Delete_Linking_Beyond (X : Dist_T; From : Rank_T) is
      Est  : Dist_T;
      Keep : EVC_Linking.Link_Count_T;
   begin
      if not Links.Stored or else not SOLR_A.Valid
        or else (Linking_New
                 and then (From = No_Rank or else Linking_Rank = No_Rank
                           or else Linking_Rank >= From))
      then
         return;
      end if;
      Est := Estimated (SOLR_A, Links.Sense, X);
      Keep := Links.Count;
      for I in reverse 1 .. Links.Count loop
         pragma Loop_Invariant (Keep = I);
         exit when I <= Links.Solr
           or else Links.Links (I).D
                   - EVC_Linking.Distance (Links, Links.Solr) <= Est;
         Keep := I - 1;
      end loop;
      if Keep = 0 then
         --  no link left: no linking
         Links := (others => <>);
         return;
      end if;
      Links.Links (Keep + 1 .. EVC_Linking.Max_Links) :=
        (others => EVC_Linking.No_Link);
      Links.Count := Keep;
      if Links.Expected > Keep + 1 then
         Links.Expected := Keep + 1;
      end if;
   end Delete_Linking_Beyond;

   function Border_Beyond (X : Dist_T) return Boolean is
     (Border (1).Valid
      and then Estimated (Border (1).Ref, Border (1).Sense, X)
               < Border (1).D);

   function Engine_Short_Of_Border return Boolean is
     (Border (3).Valid and then not Border (1).Valid)
     with Refined_Global => Border;

   procedure Delete_Geo
   is
   begin
      Geo_Refs := (others => No_Geo_Ref);
      Geo_Current := (others => <>);
      Geo_Value := 0;
      Geo_Valid := False;
   end Delete_Geo;

   --  Position report (3.6.5.1.2)

   --  The resolution (Q_SCALE) at which the three distances fit, and a
   --  distance at it: rounded down for the estimated distance, up for
   --  the confidence interval
   function Scale_For (D, Over, Under : Length_T) return Natural is
     (if D <= 327_660 and then Over <= 327_660 and then Under <= 327_660
      then 0
      elsif D <= 3_276_600 and then Over <= 3_276_600
        and then Under <= 3_276_600
      then 1
      else 2);

   function Unit (Q_SCALE : Natural) return Cm_T is
     (case Q_SCALE is when 0 => 10, when 1 => 100, when others => 1000);

   function Down (D : Length_T; Q_SCALE : Natural) return Natural is
     (Natural (Cm_T'Min (D / Unit (Q_SCALE), 32_767)));

   function Up (D : Length_T; Q_SCALE : Natural) return Natural is
     (Natural (Cm_T'Min ((D + Unit (Q_SCALE) - 1) / Unit (Q_SCALE),
                         32_767)));

   --  7.5.1.? M_MODE of the modes, M_LEVEL of the levels
   function M_Mode_Of (Mode : Mode_T) return M_MODE_T is
     (case Mode is
         when M_FS => 0,  when M_OS => 1,  when M_SR => 2,  when M_SH => 3,
         when M_UN => 4,  when M_SL => 5,  when M_SB | M_NP => 6,
         when M_TR => 7,  when M_PT => 8,  when M_SF => 9,  when M_IS => 10,
         when M_NL => 11, when M_LS => 12, when M_SN => 13, when M_RV => 14,
         when M_PS => 15, when M_AD => 16, when M_SM => 17);

   function M_Level_Of (Level : Level_T) return M_LEVEL_T is
     (case Level is
         when L0 => 0, when NTC => 1, when L1 => 2, when L2 => 3);

   --  V_TRAIN (7.5.1.172): 5 km/h steps, 127 at standstill
   function V_Train_Of return V_TRAIN_T is
     (if EVC_Odometry.Standstill then V_TRAIN_Standstill
      else V_TRAIN_T (Natural'Min
                        (Natural (EVC_Odometry.Speed) * 36 / 5000, 120)))
     with Global => EVC_Odometry.State;

   --  Q_ values of a direction D against the reference direction G
   function Q_Of (D, G : Direction_T) return Natural is
     (if D = Unknown or else G = Unknown then 2
      elsif D = G then 1
      else 0);

   --  The common part of the two reports, against the direction
   --  reference G (the LRBG orientation, or for packet 1 the direction
   --  from the previous LRBG); the estimated front end moved by Ahead
   --  along the orientation and its confidence interval the odometer's
   --  part with the gamma terms Term_Over and Term_Under (3.6.4.1.5:
   --  those in force, or the consist's of Consist_Report)
   procedure Fill (G         : Direction_T;
                   Ahead     : Dist_T;
                   Term_Over, Term_Under : Length_T;
                   Q_SCALE   : out Q_SCALE_T;
                   D_LRBG    : out D_LRBG_T;
                   Q_DIRLRBG : out Q_DIRLRBG_T;
                   Q_DLRBG   : out Q_DLRBG_T;
                   Over      : out L_DOUBTOVER_T;
                   Under     : out L_DOUBTUNDER_T;
                   Q_DIRTRAIN : out Q_DIRTRAIN_T)
   is
      Est : constant Dist_T := Sum (Estimated_Front, Ahead);
      O   : constant Length_T := Add (Doubt_Over, Term_Over);
      U   : constant Length_T := Add (Doubt_Under, Term_Under);
      Q   : constant Natural := Scale_For (Abs_Dist (Est), O, U);
      --  the estimated front end on the nominal side of G
      Side : constant Direction_T :=
        (if Est >= 0 then To_Direction (Orient)
         else To_Direction (Opposite (Orient)));
   begin
      Q_SCALE := Q_SCALE_T (Q);
      D_LRBG := D_LRBG_T (Down (Abs_Dist (Est), Q));
      Over := L_DOUBTOVER_T (Up (O, Q));
      Under := L_DOUBTUNDER_T (Up (U, Q));
      Q_DIRLRBG := Q_DIRLRBG_T
        (Q_Of ((if Orient_Known then To_Direction (Orient) else Unknown), G));
      Q_DLRBG := Q_DLRBG_T (Q_Of (Side, G));
      Q_DIRTRAIN := Q_DIRTRAIN_T (Q_Of (EVC_Odometry.Last_Direction, G));
   end Fill;

   --  Packet 0 with the estimated front end moved by Ahead and the
   --  gamma terms Term_Over and Term_Under (Fill)
   function Report_With (Mode       : Mode_T;
                         Level      : Level_T;
                         Ahead      : Dist_T;
                         Term_Over  : Length_T;
                         Term_Under : Length_T)
     return ETCS_Train_Packets.P0.Packet_T
     with Global => (LRBG_A, Orient, Orient_Known, Antenna_Offset,
                     Manoeuvre, Recent, Recent_Next, EVC_Odometry.State)
   is
      P : ETCS_Train_Packets.P0.Packet_T;
   begin
      P.M_MODE := M_Mode_Of (Mode);
      P.M_LEVEL := M_Level_Of (Level);
      P.Has_NID_NTC := Level = NTC;
      P.V_TRAIN := V_Train_Of;
      P.Q_INTEGRITY := 0;
      if not LRBG_A.Valid then
         --  3.6.2.2.2.1: LRBG "unknown"
         P.Q_SCALE := 1;
         P.NID_C := Unknown_Reported.NID_C;
         P.NID_BG := Unknown_Reported.NID_BG;
         P.D_LRBG := D_LRBG_Unknown_Or_Greater_Than;
         P.Q_DIRLRBG := 2;
         P.Q_DLRBG := 2;
         P.L_DOUBTOVER := L_DOUBTOVER_Unknown_Or_Greater_Than;
         P.L_DOUBTUNDER := L_DOUBTUNDER_Unknown_Or_Greater_Than;
         P.Q_DIRTRAIN := 2;
      else
         P.NID_C := LRBG_A.Id.NID_C;
         P.NID_BG := LRBG_A.Id.NID_BG;
         Fill (Assigned (LRBG_A), Ahead, Term_Over, Term_Under,
               P.Q_SCALE, P.D_LRBG, P.Q_DIRLRBG, P.Q_DLRBG,
               P.L_DOUBTOVER, P.L_DOUBTUNDER, P.Q_DIRTRAIN);
      end if;
      return P;
   end Report_With;

   function Position_Report (Mode : Mode_T; Level : Level_T)
     return ETCS_Train_Packets.P0.Packet_T
   is (Report_With (Mode, Level, 0, Gamma_Over, Gamma_Under));

   function Consist_Report (Mode  : Mode_T;
                            Level : Level_T;
                            C     : EVC_Train_Data.Consist_T)
     return ETCS_Train_Packets.P0.Packet_T
   is
      E : constant Manoeuvre_T := Consist_End (Orient, C);
   begin
      if Manoeuvre.Moved then
         return Report_With (Mode, Level, 0, Gamma_Over, Gamma_Under);
      end if;
      return Report_With (Mode, Level,
                          Diff (E.Reach, Antenna_Offset (Orient)),
                          E.Over, E.Under);
   end Consist_Report;

   function Position_Report_2 (Mode : Mode_T; Level : Level_T)
     return ETCS_Train_Packets.P1.Packet_T
   is
      P : ETCS_Train_Packets.P1.Packet_T;
      --  3.4.2.3.3.2: the direction reference, from the previous LRBG
      --  towards the LRBG; 3.4.2.3.3.3: unknown without previous LRBG
      Dref : constant Direction_T :=
        (if not Prev_A.Valid or else Prev_A.X = LRBG_A.X then Unknown
         elsif LRBG_A.X > Prev_A.X then Plus
         else Minus);
   begin
      P.M_MODE := M_Mode_Of (Mode);
      P.M_LEVEL := M_Level_Of (Level);
      P.Has_NID_NTC := Level = NTC;
      P.V_TRAIN := V_Train_Of;
      P.Q_INTEGRITY := 0;
      P.NID_C := (if LRBG_A.Valid then LRBG_A.Id.NID_C
                  else Unknown_Reported.NID_C);
      P.NID_BG := (if LRBG_A.Valid then LRBG_A.Id.NID_BG
                   else Unknown_Reported.NID_BG);
      P.NID_C_PRVLRBG := (if Prev_A.Valid then Prev_A.Id.NID_C
                          else Unknown_Reported.NID_C);
      P.NID_BG_PRVLRBG := (if Prev_A.Valid then Prev_A.Id.NID_BG
                           else Unknown_Reported.NID_BG);
      Fill (Dref, 0, Gamma_Over, Gamma_Under,
            P.Q_SCALE, P.D_LRBG, P.Q_DIRLRBG, P.Q_DLRBG,
            P.L_DOUBTOVER, P.L_DOUBTUNDER, P.Q_DIRTRAIN);
      return P;
   end Position_Report_2;

   function Linking_Distance (From, To : Identity_T) return Group_Distance_T
   is
      R : Group_Distance_T;
      K : EVC_Linking.Link_Count_T := 0;
   begin
      if Links.Stored and then To /= Links.Ref_Id then
         K := EVC_Linking.Find (Links, To, 1);
      end if;
      Link_Distance (From, K, Orient, R.Known, R.D);
      return R;
   end Linking_Distance;

end EVC_Position;
