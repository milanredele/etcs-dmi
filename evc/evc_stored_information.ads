--  ETCS on-board (EVC)
--  The stored information of the on-board and the snapshot it hands to
--  the supervision (SUBSET-026 3.7, 3.8.4, 3.11, 3.12, 3.13.7): the
--  third step of the cycle, "evaluate stored information" (EVC_Core).
--
--  Evaluate, the third step of the cycle, writes State in this order:
--    1. the train orientation changed: the TSRs go (3.11.5.10);
--    2. the balise groups the position took into account in this cycle
--       (EVC_Position.Taken), each a message evaluated in its order:
--       the filters of 4.8 (EVC_Acceptance, the mode of the Context and
--       the level of EVC_Levels) first, the level transition orders (41,
--       46) before the rest (4.8.1.3: an immediate order switches the
--       level at once), the country of the national values (3.18.2.10),
--       then the packets valid for the train (3.6.3.1.3): 3, 27, 21, 51,
--       52, 65, 66, 141, 68, 39, 67, 70, 71, 88, the MA (12) and the mode
--       profile of an MA accepted (80). The stores replace what the new
--       information replaces (3.7.3.1) before the MA of the message is
--       evaluated; the deletion a shortened MA asks applies to the
--       earlier messages only (3.8.5.1.5); an MA whose SvL the SSP and
--       the gradients do not cover from the estimated front end is not
--       accepted (3.7.2.3);
--    3. the timers of the MA (3.8.4) and the deletions they ask (A.3.4);
--    4. national values waiting for their location (3.18.2.3);
--    5. what lies more than 300 m in rear of the min safe rear end
--       (A.3.1), and the origins nothing refers to any more;
--    6. the snapshot (Current), read by the supervision in the fourth
--       step: the train, the Train Data, the national values, the PBD
--       sections computed (3.11.11.3), the MRSP with its TSR flags, the
--       gradient profile with its coverage and the default gradient for
--       TSR (3.13.4.1.3), the MA, the braking inhibitions, the powerless
--       sections, the adhesion, the temporary EOA and SvL, Supervise (an
--       MA, valid Train Data and a mode of TSR_Mode) and Extra (the
--       on-board configuration, A_NVMAXREDADHn, the trip margin of
--       3.13.9.4.8.2, the SR distance of the Context; the rest:
--       EVC_Supervision_Input); the functions of the mode (4.5.2 Figure
--       1, EVC_Modes: Track_Speed_Mode, MA_Mode, TSR_Mode,
--       Train_Speed_Mode) choose what goes in;
--    7. the track conditions and the planning for the DMI, the records
--       for the juridical recording (Event).
--
--  The MRSP (3.13.7): the lower envelope (EVC_Profiles.Envelope) of the
--  SSP, the ASP, the TSRs, the LX speed restrictions, the PBD speed
--  restrictions (EVC_Track_Description), the signalling related speed
--  restriction (3.11.6, from its reception on), under the ceiling of the
--  maximum train speed (3.11.8) and of the caller's Mode_Speed (3.11.7,
--  3.11.10). The positions are those of Table 2a ("max" item at a start,
--  "min" item at an end) with the train length where the rear end
--  counts, so that V_MRSP of 3.13.7.2, the lowest over the confidence
--  interval of the front end, is what the supervision reads from it.
--  Evaluate's postcondition states what the SRS asks: the MRSP is sorted
--  in the sense Ahead and never above any of its sources at any position
--  (MRSP_Sources), and the SvL of the MA is never before its EOA.

pragma Unevaluated_Use_Of_Old (Allow);

with EVC_VBC;
with ETCS_Bits;
with ETCS_Variables;
with ETCS_Catalogue;
with EVC_System_Version;
with EVC_Balise_Groups;
with EVC_Braking;
with EVC_Config;
with EVC_DMI_Port;
with EVC_Driver_Requests;
with EVC_Distances;          use EVC_Distances;
with EVC_Levels;
with EVC_Modes;
with EVC_LS_Display;
with EVC_Location;
with EVC_Loop;
with EVC_Mission;
with EVC_Movement_Authority;
with EVC_National_Values;
with EVC_Odometry;
with EVC_Origins;
with EVC_PBD;
with EVC_Ports;
with EVC_Profile;
with EVC_Position;
with EVC_Profiles;           use EVC_Profiles;
with EVC_Radio_Info;
with EVC_Received;
with EVC_Sessions;
with EVC_Supervision_Input;  use EVC_Supervision_Input;
with EVC_Track_Conditions;
with EVC_Text_Messages;
with EVC_Track_Description;
with EVC_Train_Data;
with Interfaces;             use Interfaces;

--  @req 3.5.3.4 b), 3.5.6.1 c), 3.6.3.1.3, 3.6.3.1.4, 3.6.4.2.4
--  @req 3.6.4.2.4 Table 2a, 3.8.5.1.5, 3.11.1.1, 3.11.11.3, 3.13.2.2.13.1
--  @req 3.13.2.3.2.1, 3.13.2.3.3.1, 3.13.4.1.3 a), A.3.6.1.1, A.3.6.2.1
--  @req A.3.6.2.1 1st bullet, A.3.6.2.1 2nd bullet, A.3.6.2.1 3rd bullet
--  @req A.3.6.2.1 4th bullet, A.3.6.2.1 5th bullet, 4.4.6.1.3, 4.4.19.1.4
--  @req 4.8.1.3, 4.8.1.3.1, 4.8.1.3.1 1), 4.8.1.3.1 2), 4.8.5.6 a), 4.8.5.6 c)
--  @req 5.16.1.5
package EVC_Stored_Information
  with SPARK_Mode => On,
       Abstract_State => State,
       Initializes => State
is

   use type EVC_Location.Anchor_T;
   use type EVC_Position.Cab_T;

   --  Juridical recording (EVC_Ports: event 32, stored information)

   JRU_Event : constant := EVC_Ports.JRU_Stored_Information;

   --  The information (byte 2 of the record)
   Info_National_Values   : constant := 1;
   Info_SSP               : constant := 2;
   Info_Gradients         : constant := 3;
   Info_ASP               : constant := 4;
   Info_TSR               : constant := 5;
   Info_Default_Gradient  : constant := 6;
   Info_MA                : constant := 7;
   Info_Signalling_Speed  : constant := 8;
   Info_Track_Conditions  : constant := 9;
   Info_Traction          : constant := 10;
   Info_Big_Metal_Masses  : constant := 11;
   Info_Route_Suitability : constant := 12;
   Info_Mode_Profile      : constant := 13;
   Info_Level_Crossing    : constant := 14;
   Info_Adhesion          : constant := 15;
   Info_Group             : constant := 16;
   --  the speed restriction to ensure a permitted braking distance
   Info_PBD               : constant := 17;
   --  the station platforms (packet 69), the allowed current
   --  consumption (packet 40)
   Info_Platforms         : constant := 18;
   Info_Current           : constant := 19;

   --  The change (byte 3); byte 4 a detail
   Change_Stored     : constant := 1;   -- the message number mod 256
   Change_Deleted    : constant := 2;   -- TSR: the NID_TSR revoked
   Change_Rejected   : constant := 3;   -- MA: not covered (3.7.2.3)
   Change_Section    : constant := 4;   -- MA: the section timed out
   Change_End        : constant := 5;   -- MA: End Section time-out
   Change_Overlap    : constant := 6;   -- MA: overlap time-out
   Change_LOA        : constant := 7;   -- MA: LOA speed time-out
   Change_Shortened  : constant := 8;   -- MA shortened (3.8.5.1.3/4)
   Change_Applicable : constant := 9;   -- national values in use
   Change_Defaults   : constant := 10;  -- national values: defaults
   Change_Trip       : constant := 11;  -- V_MAIN 0, trip order
   --  a group whose information could not be kept (no origin; byte 4
   --  0), or a non-infill packet of a loop message (byte 4 its
   --  NID_PACKET)
   Change_No_Origin  : constant := 12;
   --  an information rejected by the filters of 4.8
   --  (byte 2 Info_Group, byte 4 its NID_PACKET)
   Change_Filtered   : constant := 15;
   --  a message refused as a whole: a store has no room for what it
   --  brings (byte 2 Info_Group, byte 4 0)
   Change_No_Room    : constant := 16;
   --  an MA that would shorten the stored one (3.8.5.1.3, 3.8.5.1.4)
   --  refused with its message, or left unstored by a limit of ours or
   --  after its deletion ran (byte 2 Info_MA, byte 4 the message number)
   Change_Short_Refused : constant := 17;
   --  the TSRs deleted with the orientation (3.11.5.10)
   Change_Orientation : constant := 13;
   --  PBD: every section computed again, an input changed (3.11.11.3;
   --  byte 4 the number of sections mod 256)
   Change_Recalculated : constant := 14;

   type Event_T is record
      Info   : Unsigned_8 := 0;
      Change : Unsigned_8 := 0;
      Detail : Unsigned_8 := 0;
   end record;

   --  The records a cycle keeps: the bound proposed to the user on
   --  2026-12-18 (the most a cycle made: 9 over the SUBSET-076 corpus,
   --  20 in evc_test, 3 in evc_fuzz; 32 keeps 3.5 times the corpus' most
   --  and the 20 of a group filling the TSR store, 96 B)
   Max_Events : constant := 32;
   Max_Made   : constant := 65_535;

   --  The records of a cycle beyond Max_Events: their number put to the
   --  JRU after the cycle's records as one record of its own (event 32,
   --  byte 2 Info_Records, byte 3 Change_Lost, byte 4 the number, 255
   --  for 255 or more: SUBSET-027 message 255, EVC_JRU_Messages)
   Info_Records : constant := 20;
   Change_Lost  : constant := 18;

   --  A.3.4.1.3 [1], [10]: a deletion of the stored information beyond
   --  the frame position Cut_X (the new SvL or the max safe front end) was
   --  asked and is not yet applied to the stores of the other units: the
   --  linking, the list of balise groups for the SH area, the reversing
   --  area and the RBC transition order (EVC_Core.Stored); the last one
   --  asked counts
   --  @req A.3.4.1.3 Table-footnote [1], A.3.4.1.3 Table-footnote [10]
   function Cut_Due return Boolean
     with Global => State;
   function Cut_X return Dist_T
     with Global => State;
   --  3.8.5.1.5: the rank in its cycle of the group's message or radio
   --  message whose information asked it (EVC_Position.Rank_T), No_Rank
   --  for another source (the timers of the MA)
   function Cut_Rank return EVC_Position.Rank_T
     with Global => State;

   function Event_Count return Natural
     with Global => State,
          Post => Event_Count'Result <= Max_Events
                  and then Event_Count'Result <= Records_Made;
   --  The records the cycle made, those beyond Max_Events dropped
   --  (saturating at Max_Made, never wrapping): Records_Made less
   --  Event_Count is the cycle's count of dropped records
   function Records_Made return Natural
     with Global => State,
          Post => Records_Made'Result <= Max_Made;
   function Event (I : Positive) return Event_T
     with Global => State,
          Pre => I <= Event_Count;

   --  The snapshot and what it was built from

   --  The configuration of this on-board (3.13.2.2.6 to 3.13.2.2.8,
   --  Snapshot_T.Extra.Config) is the installation's, data loaded by
   --  EVC_Core.Configure: EVC_Config.Current.Supervision

   function Current return Snapshot_T
     with Global => State;

   --  The snapshot into S. The on-board takes it this way, into its own
   --  storage: the result of Current is built on the stack of its caller
   --  (over 11 KB), Current is for the contracts and the tests
   procedure Get_Current (S : out Snapshot_T)
     with Global => State,
          Post => S = Current;

   --  The modes with the speed and distance monitoring (4.5.2, Figure 1,
   --  the row "Monitor speed and distance based on MRSP"): with its
   --  braking curves in SM, FS, AD, LS, SR, OS and UN, the ceiling speed
   --  only ({4}) in SH and RV; in no other (NP, SB, PS, SL, NL, TR, PT;
   --  SF and IS not relevant, 4.5.1.5; SN's mark is for a national system
   --  behind an STM, {3}, not taken)
   --  @req 4.5.2.2 Table, 4.5.2.2 Table-footnote {4}
   function Curve_Mode (M : EVC_Modes.Mode_T) return Boolean is
     (M in EVC_Modes.M_SM | EVC_Modes.M_FS | EVC_Modes.M_AD
         | EVC_Modes.M_LS | EVC_Modes.M_SR | EVC_Modes.M_OS
         | EVC_Modes.M_UN)
     with Ghost;
   function Ceiling_Mode (M : EVC_Modes.Mode_T) return Boolean is
     (M in EVC_Modes.M_SH | EVC_Modes.M_RV)
     with Ghost;

   --  The snapshot supervises the MRSP with its braking curves
   --  (Snapshot_T.Supervise) exactly in a mode M of Curve_Mode, with
   --  Train Data to supervise with: valid ones, or the default ones of
   --  Supervised Manoeuvre (4.4.21.3.1); and its MRSP has an element
   --  (3.13.7: the envelope of the sources under the ceiling covers the
   --  whole axis, EVC_Profiles.Envelope)
   function Supervise_Of (M : EVC_Modes.Mode_T) return Boolean is
     (Current.Supervise
        = (Curve_Mode (M)
           and then (EVC_Train_Data.Valid
                     or else EVC_Train_Data.Manoeuvre_Set))
      and then Current.MRSP.Count >= 1)
     with Ghost,
          Global => (State, EVC_Train_Data.State);

   --  The snapshot as the mode M and its mode related speed restriction
   --  V make it (Supervise_Of, Snapshot_T.Mode_Speed); defined by its
   --  Post, not unfolded: a check naming it is one VC
   function Built_For (M : EVC_Modes.Mode_T; V : Speed_Cms_T) return Boolean
     with Ghost,
          Global => (State, EVC_Train_Data.State),
          Post   => Built_For'Result
                      = (Supervise_Of (M) and then Current.Mode_Speed = V);

   --  What Built_For reads of the snapshot, for the frame conditions of
   --  the operations the core calls after Evaluate in its cycle
   type Built_T is record
      Supervise  : Boolean := False;
      Mode_Speed : Speed_Cms_T := 0;
      Has_MRSP   : Boolean := False;
   end record
     with Ghost;
   function Built return Built_T is
     (Built_T'(Supervise  => Current.Supervise,
               Mode_Speed => Current.Mode_Speed,
               Has_MRSP   => Current.MRSP.Count >= 1))
     with Ghost,
          Global => State;

   --  The deletion beyond Cut_X applied by the other units
   procedure Cut_Taken
     with Global => (In_Out => State),
          Post => not Cut_Due and then Built = Built'Old;

   --  The sources of the MRSP along Ahead, its steps along Ahead, and its
   --  ceiling (EVC_Profiles)
   function MRSP_Sources return Elements_T
     with Global => State;
   function MRSP_Steps return Steps_T
     with Global => State;
   function MRSP_Ceiling return Value_T
     with Global => State;

   --  The envelopes whose check failed (none expected), since Clear
   function Envelope_Failures return Natural
     with Global => State;

   --  The groups evaluated since Clear (the number of the last message)
   function Messages return Natural
     with Global => State;

   --  For the DMI

   --  The indications of the track conditions changed in the cycle:
   --  MSG_TRACK_COND is due (never before the first one)
   function Track_Cond_Due return Boolean
     with Global => State;
   function Track_Cond_Count return Natural
     with Global => State,
          Post => Track_Cond_Count'Result <= EVC_DMI_Port.Max_Track_Cond;
   function Track_Cond_List return EVC_DMI_Port.Track_Cond_List_T
     with Global => State;

   --  MSG_PLANNING is due: an MA is supervised and the position is valid
   function Planning_Due return Boolean
     with Global => State;
   function Planning return EVC_DMI_Port.Planning_T
     with Global => State;

   --  The planning's first Indication location (3.15.10.1, 3.15.10.3.1):
   --  Present when the supervision is in Ceiling Speed monitoring with an
   --  Indication location, Dist_Cm its remaining distance as the
   --  supervision computed it (3.13.10.3.8, 3.13.10.3.8.1); set after
   --  Evaluate, kept until the next one
   procedure Set_Planning_Indication (Present : Boolean; Dist_Cm : Natural)
     with Global => (In_Out => State),
          Post   => Built = Built'Old;

   --  Operations

   --  Power-up: nothing stored (the Train Data: the default train)
   procedure Clear
     with Global => (Output => (State, EVC_Origins.State,
                                EVC_Track_Description.State,
                                EVC_Movement_Authority.State,
                                EVC_Track_Conditions.State,
                                EVC_National_Values.State,
                                EVC_Train_Data.State)),
          Post => not Current.MA.Present and then not Current.Supervise
                  and then Event_Count = 0 and then not Track_Cond_Due
                  and then not Planning_Due;

   --  The driver's "slippery rail" (3.18.4.6)
   procedure Set_Driver_Slippery (Slippery : Boolean)
     with Global => (In_Out => State);

   --  The driver's adhesion choice of the cycle (DMI action 9, 0 non
   --  slippery, 1 slippery rail) taken when the national value
   --  Q_NVDRIVER_ADHES permits it; reset to non slippery when it does not
   --  (3.18.4.6.2.1, 3.18.4.6.3)
   --  @req 3.18.4.6.2, 3.18.4.6.2.1, 3.18.4.6.3
   procedure Take_Driver_Adhesion
     with Global => (In_Out => State,
                     Input  => (EVC_Driver_Requests.State,
                                EVC_National_Values.State));

   --  3.18.4.6.2.3: the adhesion factor selected by the driver is
   --  "slippery rail" (the driver is informed, MSG_STATUS)
   --  @req 3.18.4.6.2.3
   function Driver_Slippery_Rail return Boolean
     with Global => State;

   --  For the procedures

   --  5.20: the information for an external function of the last
   --  cycle (EVC_Track_Conditions.External), for the train interface
   function External_Info return EVC_Track_Conditions.External_T
     with Global => State;

   --  5.18.8: the tunnel stopping area reported (MSG_STATUS)
   function Tunnel return EVC_Track_Conditions.Tunnel_T
     with Global => State;

   --  The inputs of the speed restrictions to ensure a permitted braking
   --  distance in the last cycle (EVC_PBD)
   function PBD_Inputs return EVC_PBD.Inputs_T
     with Global => State;

   --  The mode of the on-board (4.5.2, 4.8) and what
   --  the conditions of 4.6.3 read of the stored information

   --  What the cycle tells the stored information besides the time: the
   --  mode (the functions of 4.5.2 Figure 1, EVC_Modes; the filter of
   --  4.8.4), the inputs of the exceptions of 4.8.4 (a cab active, a
   --  valid train running number), the SR distance (4.4.11.1.3 b, a
   --  frame position), the antenna, the version rules of the TSRs and
   --  the ASP (EVC_System_Version.Rules_T, 6.6.2.1.3, 6.6.2.1.4)... The
   --  default: FS, every information accepted and used.
   type Mode_Context_T is record
      Mode        : EVC_Modes.Mode_T := EVC_Modes.M_FS;
      Cab_Active  : Boolean := True;
      TRN_Valid   : Boolean := True;
      SR_Distance : Boolean := False;
      SR_End      : Dist_T := 0;
      TSR_Estimated : Boolean := False;
      ASP_Lower_Categories : Boolean := False;
      --  6.6.3.2.3 [1a]: X = 1 is operated (a packet 3 of X = 1 gives the
      --  defaults of Q_NVLOCACC and V_NVLIMSUPERV, not the values in use)
      X1_Operated : Boolean := False;
      --  5.8.3.8, 4.8.4 [6]: the Override function is active
      Override_Active : Boolean := False;
   end record;

   --  4.6.3 [10], [25], [31], [32]: "MA + SSP + gradient are on-board"
   --  (an MA is accepted only when SSP and gradients cover it, 3.7.2.3)
   --  and the train position confidence interval overlaps a mode
   --  profile, as of the last Evaluate
   --  4.4.21.1.12: the service brake of the safe consist length lost
   --  while moving, until the shortening at standstill (3.14.1.7.6)
   --  @req 4.4.21.1.12, 3.14.1.7.6
   function Consist_Brake return Boolean
     with Global => State;

   --  4.4.21.1.12: the safe consist length of the external source became
   --  unavailable in the last Evaluate (the modes of Consist_Brake),
   --  standstill or not: the driver is informed of it
   --  @req 4.4.21.1.12
   function Consist_Lost return Boolean
     with Global => State;
   function MA_On_Board return Boolean
     with Global => State;
   function Mode_Profile_Overlap return Boolean
     with Global => State;
   --  4.4.9.1.4: the SSP and the gradients cover the whole length of the
   --  train (from the min safe rear end to the estimated front end, the
   --  Train Data's length), as of the last Evaluate
   --  @req 4.4.9.1.4, 4.4.12.1.7
   function Train_Covered return Boolean
     with Global => State;

   --  3.18.4.6.2.3: the adhesion factor is "slippery rail", by the
   --  driver's selection or by a trackside slippery rail area reaching
   --  the train (as of the last Evaluate)
   --  @req 3.18.4.6.2.3
   function Slippery_Rail return Boolean
     with Global => State;

   --  An MA received by radio (EVC_Radio_Info) was accepted
   --  in the last Evaluate
   --  3.10.2.2: the outcome of the conditional emergency stop
   --  of the radio message I of the cycle (EVC_Radio_Info), as
   --  Q_EMERGENCYSTOP (7.5.1.107): 0 accepted with a new EOA, 1 accepted
   --  without, 3 rejected; 4 when the message has none
   subtype Stop_Outcome_T is Natural range 0 .. 4;
   function Stop_Outcome (I : EVC_Radio_Info.Index_T) return Stop_Outcome_T
     with Global => State;

   --  4.8.3 [4], 4.6.3 [81]: the MA of the radio message of the cycle
   --  in the slot I of EVC_Radio_Info accepted in the last Evaluate (the
   --  verdict on the MA of that message, not of the cycle's others)
   function MA_Of (I : EVC_Radio_Info.Index_T) return Boolean
     with Global => State;

   --  5.21.2.2 A050 before A075, 3.7.2.3.2, 4.8.3 [4], [5]: the MA of
   --  the radio message in the slot I, a Supervised Manoeuvre
   --  authorisation in the direction opposite to the train orientation,
   --  is accepted from the estimated front end Front of the new
   --  orientation by the SSP and gradient of that message alone (the
   --  stored ones are deleted with the turn, 3.7.3.4 b)): its reference
   --  group known, no emergency stop, the train position valid, its
   --  packets 15, 27 and 21 for the train and not filtered (4.8.3 [3],
   --  [17]) as Evaluate takes them, their extents (EVC_Track_Description)
   --  covering the MA to its supervised location
   --  @req 3.7.2.3
   function Turned_MA_Accepted (I     : EVC_Radio_Info.Index_T;
                                Front : Dist_T) return Boolean
     with Global => (EVC_Radio_Info.State, EVC_Origins.State,
                     EVC_Position.State, EVC_Odometry.State,
                     EVC_Train_Data.State, EVC_Levels.State),
          Pre    => I in 1 .. EVC_Radio_Info.Count;

   --  3.6.3.1.3; decision of the user (2026-12-10): a Supervised
   --  Manoeuvre authorisation in the opposite direction whose MA is
   --  rejected is rejected whole; the radio message in the slot I is not
   --  taken by the next Evaluate (MA_Of (I) False)
   procedure Ignore_Radio_Message (I : EVC_Radio_Info.Index_T)
     with Global => (In_Out => State);

   --  @req 3.8.2.3.2 a)
   function Radio_MA_Accepted return Boolean
     with Global => State;

   --  3.16.1.1, 3.16.1.4: the message of a group of the last Evaluate
   --  refused as a whole, a profile store having no room for what it
   --  brings (the user's rule: restrictive information is never dropped
   --  silently; decision: the user, 2026-12-14): its identity and
   --  whether it is linked, for
   --  the reaction (EVC_Position.Refuse_Taken)
   function Group_Refused return Boolean
     with Global => State;
   function Refused_Group return EVC_Balise_Groups.Identity_T
     with Global => State;
   function Refused_Linked return Boolean
     with Global => State;
   --  A message refused as a whole for the room of a store carried an MA
   --  that would shorten the stored one (3.8.5.1.3, 3.8.5.1.4; the room
   --  counted after its deletion, 3.8.5.1.5), or such an MA was left
   --  unstored by a limit of ours (an infill MA not Joinable) or after
   --  its deletion ran: since the last Evaluate, Take_Loop_Message,
   --  Release_Balise_Set or Evaluate_Released, whichever ran last (the
   --  reaction requested after each). Decision: the user,
   --  2026-12-17: a shortening is never ignored, the reaction is the
   --  service brake (EVC_Position.Refuse_Shortening)
   function Shortening_Refused return Boolean
     with Global => State;

   --  3.16.2.4.4.2, 3.16.2.5.2, 3.16.2.6.2: the service brake of a linking
   --  or message consistency reaction requested in this cycle, in a mode
   --  that commands it: armed so that the location based information is
   --  shortened when the train has reached standstill, the train moving
   --  or already standing (3.16.2.4.4.2 has no exception for a train at
   --  standstill: the user, 2026-12-18); a train standing is shortened
   --  by the next Evaluate, after the cycle that commands the brake
   --  (a refused shortening too: the user, 2026-12-17). Evaluate
   --  arms the requests made before it (Linking_Shortening); EVC_Core
   --  .Stored calls it after the reactions it requests itself, after
   --  Evaluate (a message refused for the room of a store, its shortened
   --  MA left unstored; a set or radio message of the transition buffer
   --  refused at its release), which the position's next Update clears
   --  before the next Evaluate could see them
   procedure Arm_Reaction_Shortening (Mode : EVC_Modes.Mode_T)
     with Global => (Input  => EVC_Position.State,
                     In_Out => State),
          Post   => Built = Built'Old;
   --  the same of each radio message of the last Evaluate, by its place
   --  I in EVC_Radio_Info, not taken: whether from the accepting RBC of
   --  a handover, whether from an RIU (no RBC to inform)
   function Radio_Refused (I : EVC_Radio_Info.Index_T) return Boolean
     with Global => State;
   function Radio_Refused_Accepting (I : EVC_Radio_Info.Index_T)
                                     return Boolean
     with Global => State;
   function Radio_Refused_RIU (I : EVC_Radio_Info.Index_T) return Boolean
     with Global => State;
   --  its time stamp (T_TRAIN: one message a session has, 3.16.3.3.3)
   function Radio_Refused_Stamp (I : EVC_Radio_Info.Index_T)
                                 return ETCS_Variables.T_TRAIN_T
     with Global => State;

   --  4.4.8.1.8: the list of balise groups for the SH area (packet 49)
   --  sent by radio together with an MA accepted in the last Evaluate
   --  (messages 3 and 33, the order to SH by the mode profile); Given
   --  False: none came with it
   Max_Radio_SH : constant := 32;
   function Radio_SH_Given return Boolean
     with Global => State;
   function Radio_SH_Count return Natural
     with Global => State,
          Post => Radio_SH_Count'Result <= Max_Radio_SH;
   function Radio_SH_Item (I : Positive) return EVC_Balise_Groups.Identity_T
     with Global => State,
          Pre => I <= Radio_SH_Count;

   --  3.7.2.3, 3.7.3.1 a) b): the SSP and the
   --  gradients cover the shortened MA proposed in the last Evaluate
   --  (message 9) up to its SvL; False: the proposal was not taken
   function Proposal_Covered return Boolean
     with Global => State;

   --  3.8.2.5.1: a timer of the MA deleted track description
   --  in the last Evaluate (A.3.4.1.2 c, d, e, n), or the service brake of
   --  the safe radio connection at standstill (i, 3.16.3.4.5 b)
   --  @req 3.8.2.5.1
   function MA_Timer_Deletion return Boolean
     with Global => State;

   --  3.8.2.4.1: the information "track ahead free up
   --  to the level 2 transition location" (packet 90) was accepted from
   --  a balise group in the last Evaluate; 3.8.2.4.2: the identity of
   --  the level 2 transition location group it gives
   function TAF_L2_Received return Boolean
     with Global => State;
   function TAF_L2_Location return EVC_Balise_Groups.Identity_T
     with Global => State;

   --  3.4.5.1: the EOLM of a balise group accepted (4.8.3, 4.8.4) in the
   --  last Evaluate (the last one of the cycle's groups), for EVC_Loop
   function EOLM_Received return Boolean
     with Global => State;
   function Received_EOLM return EVC_Loop.EOLM_T
     with Global => State;

   --  The snapshot's MRSP has the count of MRSP_Steps, and the snapshot
   --  is Built_For M and V; defined by its Post: one VC where it is
   --  checked
   function Built_With_Steps (M : EVC_Modes.Mode_T;
                              V : Speed_Cms_T) return Boolean
     with Ghost,
          Global => (State, EVC_Train_Data.State),
          Post   => Built_With_Steps'Result
                      = (Current.MRSP.Count = MRSP_Steps.Count
                         and then Built_For (M, V));

   --  One cycle (see above). Mode_Speed: the mode related speed limit
   --  (No_Speed_Limit when none); Special_Active and Additional:
   --  the status of the special brakes and of the additional brake on
   --  the train interface (SUBSET-034 2.3.6, 2.3.7), which the braking
   --  model of the speed restrictions to ensure a permitted braking
   --  distance depends on (3.11.11.4, 3.13.6.2.1)
   --  Virtual_Last, the virtual limits the supervision found
   --  in the last cycle for the indication of the track conditions
   --  (EVC_Track_Conditions, 5.18.4.2, 5.18.8.3)
   --  Work: a work area for the profile of a section of the speed
   --  restrictions to ensure a permitted braking distance (EVC_PBD.
   --  Restrict), its content overwritten; the core lends the profile of
   --  the work area of the supervision, which EVC_SDM.Step builds anew
   --  before it reads it (one cycle at a time: the two never overlap)
   --  @req 3.11.5.10, 3.13.7.2, 4.8.5.4 a)
   procedure Evaluate (Now_Ms         : Unsigned_64;
                       Mode_Speed     : Speed_Cms_T;
                       Work           : in out EVC_Profile.Profile_T;
                       Special_Active : EVC_Braking.Brakes_T :=
                         (others => False);
                       Additional     : Boolean := False;
                       Context        : Mode_Context_T := (others => <>);
                       Virtual_Last   : Virtual_Limits_T :=
                         (others => <>))
     with Global => (In_Out => (State, EVC_Origins.State,
                                EVC_Track_Description.State,
                                EVC_Movement_Authority.State,
                                EVC_Track_Conditions.State,
                                EVC_Text_Messages.State,
                                EVC_National_Values.State,
                                EVC_Levels.State, EVC_Sessions.State,
                                EVC_LS_Display.State,
                                EVC_System_Version.State,
                                EVC_VBC.State),
                     Input  => (EVC_Position.State, EVC_Odometry.State,
                                EVC_Train_Data.State, EVC_Config.State,
                                EVC_Radio_Info.State, EVC_Loop.State,
                                EVC_Sessions.Contact)),
          Post =>
            --  3.13.7: sorted in the sense Ahead, never above a source
            --  3.11.7 (Mode_Speed), 4.5.2 (Supervise_Of) by the mode
            Built_With_Steps (Context.Mode, Mode_Speed)
            and then Sorted (MRSP_Steps)
            and then Below (MRSP_Steps, MRSP_Sources, 0, MRSP_Ceiling)
            and then (for all K in 1 .. Current.MRSP.Count =>
                        A (Current.Train.Ahead,
                           Current.MRSP.Segments (K).Start)
                          = MRSP_Steps.List (K).Start
                        and then Current.MRSP.Segments (K).Speed
                                   = MRSP_Steps.List (K).Value)
            and then (for all K in 1 .. Current.MRSP.Count - 1 =>
                        A (Current.Train.Ahead,
                           Current.MRSP.Segments (K).Start)
                          < A (Current.Train.Ahead,
                               Current.MRSP.Segments (K + 1).Start))
            --  3.8.4.5: the SvL is never before the EOA
            and then (if Current.MA.Present
                      then A (Current.Train.Ahead, Current.MA.SvL)
                             >= A (Current.Train.Ahead, Current.MA.EOA))
            --  3.11.12: the gradient profile sorted in the sense Ahead
            and then Current.Gradients.Count >= 1
            and then (for all K in 1 .. Current.Gradients.Count - 1 =>
                        A (Current.Train.Ahead,
                           Current.Gradients.Segments (K).Start)
                          < A (Current.Train.Ahead,
                               Current.Gradients.Segments (K + 1).Start));

   --  4.8.5.5 "at the same time": the radio messages put in
   --  EVC_Radio_Info after Evaluate in this cycle, from the index First
   --  on (the transition buffer released at the transition to level 2,
   --  after the levels), taken as Evaluate takes the cycle's radio
   --  messages, before the procedures and the mode machine of the cycle.
   --  The snapshot (Current) is not built again: the next cycle's; the
   --  conditions of the mode machine (4.6.3 [25]: MA_On_Board) are, so
   --  the mode of the transition comes from the released information.
   --  @req 4.8.5.5, 4.8.5.6
   procedure Evaluate_Released (First   : Positive;
                                Now_Ms  : Unsigned_64;
                                Context : Mode_Context_T)
     with Global => (In_Out => (State, EVC_Track_Description.State,
                                EVC_Movement_Authority.State,
                                EVC_Track_Conditions.State,
                                EVC_Text_Messages.State,
                                EVC_National_Values.State,
                                EVC_Levels.State, EVC_Sessions.State,
                                EVC_LS_Display.State),
                     Input  => (EVC_Origins.State, EVC_Position.State,
                                EVC_Odometry.State, EVC_Train_Data.State,
                                EVC_Radio_Info.State));

   --  3.4.5.2.3: the loop message the cycle holds (EVC_Received, held
   --  after EVC_Core.Stored judged its loop identity, 3.4.5.2.1), after
   --  Evaluate, its packets dispatched by the part they are in: the
   --  packets after a packet 136 valid for the train, infill information
   --  (3.4.5.2.3 b)), taken as an infill balise group's from the next
   --  main signal's group the 136 names; every other packet, non-infill
   --  information (3.4.5.2.3 a)), taken on the Non-infill rows of 4.8.3
   --  from the location reference of the group that gave the stored EOLM
   --  (the text gives none for it: the user's decision); what 4.8.3 [1]
   --  stores (level 2 with level 1 announced) kept as a set of the
   --  transition buffer. As for Evaluate_Released,
   --  the snapshot is the next cycle's. Context: the mode and the inputs
   --  of 4.8 at the call
   procedure Take_Loop_Message (Now_Ms  : Unsigned_64;
                                Context : Mode_Context_T)
     with Global => (In_Out => (State, EVC_Origins.State,
                                EVC_Track_Description.State,
                                EVC_Movement_Authority.State,
                                EVC_Track_Conditions.State,
                                EVC_Text_Messages.State,
                                EVC_National_Values.State,
                                EVC_Levels.State, EVC_Sessions.State,
                                EVC_LS_Display.State, EVC_Mission.State,
                                EVC_Position.State),
                     Input  => (EVC_Odometry.State,
                                EVC_Train_Data.State,
                                EVC_Received.Store, EVC_Loop.State,
                                EVC_Radio_Info.State)),
          Post => Built = Built'Old
                  and then EVC_Position.LRBG = EVC_Position.LRBG'Old
                  and then EVC_Position.Orientation
                             = EVC_Position.Orientation'Old
                  and then EVC_Position.Manoeuvre_Orientation
                             = EVC_Position.Manoeuvre_Orientation'Old
                  and then EVC_Position.Active_Cab
                             = EVC_Position.Active_Cab'Old
                  and then EVC_Position.Doubt_Over
                             = EVC_Position.Doubt_Over'Old
                  and then EVC_Position.Doubt_Under
                             = EVC_Position.Doubt_Under'Old;

   --  the sets of the balise transition buffer (4.8.3
   --  [1], 4.8.5.1: level 1 information of groups read in level 0 or 2
   --  with level 1 announced; [2]: the level crossing of groups read in
   --  level 0 with level 2 announced), deleted by Evaluate when the level
   --  they are kept for is no longer announced (4.8.5.4 a)
   function Balise_Buffered return Natural
     with Global => State,
          Post => Balise_Buffered'Result <= 3;

   --  the sets read by EVC_Core at the transition
   --  to level 1, before Release_Balise_Set, for the packets the units
   --  take themselves (5 by EVC_Position, 138 and 139 by EVC_Procedures):
   --  the packets of set S, the kind of its packet P, the group, the
   --  sense of its distances and the estimated frame position of its
   --  location reference now; Open_Balise_Packet gives the packet in R
   function Balise_Set_Packets (S : Positive) return Natural
     with Global => State,
          Pre => S <= Balise_Buffered;
   function Balise_Set_Kind (S, P : Positive)
     return ETCS_Catalogue.Packet_Kind_T
     with Global => State,
          Pre => S <= Balise_Buffered and then P <= Balise_Set_Packets (S);
   function Balise_Set_Group (S : Positive)
     return EVC_Balise_Groups.Identity_T
     with Global => State,
          Pre => S <= Balise_Buffered;
   function Balise_Set_Sense (S : Positive) return Sense_T
     with Global => State,
          Pre => S <= Balise_Buffered;
   --  8.4.1.3.1: the packet P of the set S is infill information,
   --  referred to the group Balise_Set_Named (S) when
   --  Balise_Set_Has_Named (S) (the group its packet 136 names)
   function Balise_Set_Infill (S, P : Positive) return Boolean
     with Global => State,
          Pre => S <= Balise_Buffered and then P <= Balise_Set_Packets (S);
   function Balise_Set_Has_Named (S : Positive) return Boolean
     with Global => State,
          Pre => S <= Balise_Buffered;
   function Balise_Set_Named (S : Positive)
     return EVC_Balise_Groups.Identity_T
     with Global => State,
          Pre => S <= Balise_Buffered;
   function Balise_Set_X (S : Positive) return Dist_T
     with Global => (State, EVC_Origins.State),
          Pre => S <= Balise_Buffered;
   procedure Open_Balise_Packet (S, P : Positive;
                                 R    : in out ETCS_Bits.Reader)
     with Global => State,
          Pre => S <= Balise_Buffered and then P <= Balise_Set_Packets (S);

   --  4.8.5.1, 4.8.5.3, 4.8.5.5: the time the oldest set's group was read
   --  (its first balise), the reception the radio sets of
   --  EVC_Radio_Authority are ordered against in the one transition
   --  buffer of both
   function Balise_Oldest_Ms return Unsigned_64
     with Global => State,
          Pre => Balise_Buffered > 0;

   --  4.8.5.3: the oldest set deleted, replaced by a newer radio set
   procedure Delete_Oldest_Balise_Set
     with Global => (In_Out => State),
          Pre  => Balise_Buffered > 0,
          Post => Balise_Buffered = Balise_Buffered'Old - 1
                  and then Built = Built'Old;

   --  4.8.5.5, 4.8.5.6 at the transition to the level the sets are kept
   --  for (level 1, or level 2 for the rows of 4.8.3 [2]): the oldest set
   --  released and judged like a new group in the new level, the stores
   --  updated; the others kept. The caller releases the sets one by one
   --  in the order received (to level 2 each when it comes before the
   --  oldest radio set). As Evaluate_Released, the snapshot is the next
   --  cycle's. Refused: the set refused as a whole, a profile store
   --  having no room for it (3.16.1.4): nothing of it taken, the group
   --  it came from in Refused_Group
   procedure Release_Balise_Set (Now_Ms  : Unsigned_64;
                                 Context : Mode_Context_T;
                                 Refused : out Boolean)
     with Global => (In_Out => (State, EVC_Track_Description.State,
                                EVC_Movement_Authority.State,
                                EVC_Track_Conditions.State,
                                EVC_Text_Messages.State,
                                EVC_National_Values.State,
                                EVC_Levels.State, EVC_Sessions.State,
                                EVC_LS_Display.State, EVC_Origins.State),
                     Input  => (EVC_Position.State, EVC_Radio_Info.State,
                                EVC_Odometry.State, EVC_Train_Data.State)),
          Pre  => Balise_Buffered > 0,
          Post => Balise_Buffered = Balise_Buffered'Old - 1;

   --  3.18.3.7 a): the Train Data regarding train category, axle load
   --  category, loading gauge or traction system changed (Changed:
   --  EVC_Mission.Categories_Changed) and the train at standstill: the
   --  location based information shortened to the current position of
   --  the train (A.3.4.1.2 j). Decision: the same shortening as for i),
   --  the safe radio connection's brake (A.3.4.1.3 gives j) and i) the
   --  same column entries); an MA requested (3.8.2.5.1)
   --  @req 3.18.3.7, 3.18.3.7 a), 3.8.2.5.1
   procedure Train_Data_Shortening (Changed : Boolean)
     with Global => (In_Out => (State, EVC_Track_Description.State,
                                EVC_Movement_Authority.State,
                                EVC_Track_Conditions.State,
                                EVC_Text_Messages.State,
                                EVC_National_Values.State),
                     Input  => (EVC_Origins.State, EVC_Position.State,
                                EVC_Odometry.State, EVC_Train_Data.State)),
          Post => Built = Built'Old;

end EVC_Stored_Information;
