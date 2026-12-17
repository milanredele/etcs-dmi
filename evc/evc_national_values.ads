--  ETCS on-board (EVC)
--  The National Values (SUBSET-026 3.18.2, packet 3 of 7.4.2.3, the
--  default values of A.3.2).
--
--  The store keeps the whole set of the packet in on-board units: the
--  part the supervision reads (National_Values_T of
--  EVC_Supervision_Input) and the rest (T_NVCONTACT and its reaction,
--  M_NVDERUN, Q_NVLOCACC), with the countries or regions (NID_C) it
--  was received for. Until a set is received, and whenever the one in
--  use is found invalid, every value is its default of A.3.2 (3.18.2.5).
--
--  Reception (3.18.2.3): a set given with D_VALIDNV "now" applies at
--  once; otherwise it waits, as the one set not yet applicable, until
--  the estimated front end reaches its location (the "estimated"
--  location item of Table 2a) and then overwrites the values in use
--  whatever their countries (3.18.2.8.1). A new set received deletes
--  the one not yet applicable (3.18.2.9 first bullet).
--
--  Countries (3.18.2.4, 3.18.2.5 second bullet, 3.18.2.10): the NID_C of
--  every balise group taken into account is compared with the
--  countries of the set in use; a group of another country makes the
--  set invalid, and the defaults apply until a set is received again.
--  The values a set of X = 1 keeps from the set in use (6.6.3.2.3 [1b],
--  [2]) keep the countries of the set they came from and are judged by
--  them.
--
--  Conversions: speeds of 5 km/h steps to cm/s rounded down, distances
--  with Q_SCALE to cm, times to ms, the factors (M_NVKVINT 0.02,
--  M_NVKRINT, M_NVKTINT and M_NVAVADH 0.05) to thousandths, the
--  decelerations (0.05 m/s²) to mm/s²; "no maximum deceleration"
--  (A_NVMAXREDADHx 61 to 63) is Decel_Mms2_T'Last, with the special
--  value kept in Redadh_Use for what the DMI displays, an infinite
--  D_NVROLL, D_NVSTFF or T_NVCONTACT the largest value of its type. The
--  steps of Kv_int and Kr_int keep the first Max_Kv_Steps (the SRS
--  allows five, 3.13.2.3.7.11.1 and .12.1).
--
--  No Power (3.18.2.7, 3.18.2.9): the set in use is kept (Keep, Restore,
--  EVC_Retained), the one not yet applicable is lost.
--
--  Not here: the subsets of 3.18.2.6 by system version (one set of
--  4.0.0), Q_NVLOCACC in the position (a constant there).

pragma Unevaluated_Use_Of_Old (Allow);

with ETCS_Track_Packets.P3;
with ETCS_Variables;        use ETCS_Variables;
with EVC_Distances;         use EVC_Distances;
with EVC_Profiles;          use EVC_Profiles;
with EVC_Supervision_Input; use EVC_Supervision_Input;

--  @req A.3.5.1, A.3.5.1 1st bullet, A.3.5.1 2nd bullet
package EVC_National_Values
  with SPARK_Mode => On,
       Abstract_State => State,
       Initializes => State
is

   Max_Countries : constant := 32;

   type Countries_T is array (1 .. Max_Countries) of NID_C_T;

   --  The countries of a part of the set in use that an earlier set
   --  left (Kept_T, 6.6.3.2.3 [1b], [2]: applicable "with their country
   --  identifier(s) previously stored"): Own, the part has the
   --  countries of the set (received with it, or at its defaults);
   --  else the Count countries of the set it was received with
   --  @req 6.6.3.2.3 Table-footnote [1b], 6.6.3.2.3 Table-footnote [2]
   type Part_Countries_T is record
      Own       : Boolean := True;
      Count     : Natural range 0 .. Max_Countries := 0;
      Countries : Countries_T := (others => 0);
   end record;

   type Set_T is record
      Values           : National_Values_T;
      --  T_NVCONTACT and its reaction (0 trip, 1 service brake, 2 none)
      M_NVCONTACT      : Natural range 0 .. 2 := 2;
      T_NVCONTACT      : Time_Ms_T := Time_Ms_T'Last;
      M_NVDERUN        : Boolean := True;
      Q_NVLOCACC       : Length_T := 1_200;
      --  the use of A_NVMAXREDADH1 .. 3: a limit, or the special value
      --  61, 62 or 63 of 7.5.0.1 to 7.5.0.3 (no maximum deceleration and
      --  what is displayed in CSM); A.3.2 gives limits
      Redadh_Use       : Redadh_Uses_T := (others => Limit);
      --  received from the trackside (not the defaults), for these
      --  countries or regions
      From_Trackside   : Boolean := False;
      Country_Count    : Natural range 0 .. Max_Countries := 0;
      Countries        : Countries_T := (others => 0);
      --  the countries of Q_NVLOCACC with V_NVLIMSUPERV, and of the
      --  national values for braking curves (Kept_T)
      Limits_Of        : Part_Countries_T;
      Braking_Of       : Part_Countries_T;
   end record;

   --  A.3.2
   function Kmh_To_Cms (Kmh : Natural) return Speed_Cms_T is
     (Speed_Cms_T (Natural'Min (Kmh, 1_000) * 250 / 9))
     with Pre => Kmh <= 1_000;

   --  The defaults of A.3.2 (T_NVCONTACT, M_NVCONTACT, M_NVDERUN and
   --  Q_NVLOCACC are the defaults of Set_T)
   --  @req A.3.2, A.3.2 Table
   Default_Values : constant National_Values_T :=
     (M_NVEBCL           => 9,
      Q_NVGUIPERM        => False,
      Q_NVSBTSMPERM      => True,
      Q_NVINHSMICPERM    => False,
      Q_NVEMRRLS         => False,          -- only at standstill
      Q_NVSBFBPERM       => False,
      V_NVREL            => 1_111,          -- 40 km/h
      D_NVROLL           => 200,            -- 2 m
      V_NVALLOWOVTRP     => 0,
      V_NVSUPOVTRP       => 833,            -- 30 km/h
      D_NVOVTRP          => 20_000,         -- 200 m
      T_NVOVTRP          => 60_000,         -- 60 s
      D_NVPOTRP          => 20_000,         -- 200 m
      V_NVSHUNT          => 833,            -- 30 km/h
      V_NVSTFF           => 1_111,          -- 40 km/h
      V_NVONSIGHT        => 833,            -- 30 km/h
      V_NVLIMSUPERV      => 2_777,          -- 100 km/h
      V_NVUNFIT          => 2_777,          -- 100 km/h
      D_NVSTFF           => Max_Cm,         -- no default: no limit
      M_NVAVADH          => 0,
      A_NVMAXREDADH1     => 1_000,          -- 1.0 m/s²
      A_NVMAXREDADH2     => 700,
      A_NVMAXREDADH3     => 700,
      Q_NVDRIVER_ADHES   => False,
      --  one step each, valid for every speed and length (A.3.2 note)
      Kv_Int_Fresh       => (Count => 1, Steps => (others => (0, 700))),
      Kv_Int_Passenger   => (Count => 1, Steps => (others => (0, 700))),
      Kr_Int             => (Count => 1, Steps => (others => (0, 900))),
      Kt_Int             => 1_100,
      Kv_Int_Passenger_B => (Count => 1, Steps => (others => (0, 700))),
      A_NVP12            => 0,
      A_NVP23            => 0);

   --  @req 3.18.2.5, 3.18.2.5 1st bullet
   Default_Set : constant Set_T := (Values => Default_Values, others => <>);

   --  The set in use, read by the supervisions at every cycle (the
   --  snapshot of EVC_Stored_Information): a supervision with a time or
   --  a distance keeps its start and takes the value of the set in use
   --  @req 3.18.2.2, 3.18.2.11
   function Current return Set_T
     with Global => State;

   --  A set is waiting for its location, which is Pending_At
   function Pending return Boolean
     with Global => State;
   function Pending_At return Location_T
     with Global => State;
   --  The message the waiting set came with (Receive's Msg), so that a
   --  shortened MA deletes it only when it came before that MA's message
   --  (3.8.5.1.5)
   function Pending_Msg return Natural
     with Global => State;

   --  V_NVALLOWOVTRP of the set in use
   function V_NVALLOWOVTRP return Speed_Cms_T is
     (Current.Values.V_NVALLOWOVTRP)
     with Global => State;
   function M_NVDERUN return Boolean is (Current.M_NVDERUN)
     with Global => State;
   function Q_NVDRIVER_ADHES return Boolean is
     (Current.Values.Q_NVDRIVER_ADHES)
     with Global => State;

   --  The set of a packet 3 (conversions above)
   function From_Packet (P : ETCS_Track_Packets.P3.Packet_T) return Set_T
     with Post => From_Packet'Result.From_Trackside;

   --  Power-up: the defaults, nothing waiting
   procedure Clear
     with Global => (Output => State),
          Post => Current = Default_Set and then not Pending;

   --  The values of a set received that the set in use keeps when the
   --  set becomes applicable: a packet 3 of X = 1 does not have them
   --  (6.6.3.2.3 [1b], [2]; EVC_Air_Gap.Kept_Of). Limits: Q_NVLOCACC and
   --  V_NVLIMSUPERV; Braking: the national values for braking curves
   --  (Q_NVGUIPERM, Q_NVSBFBPERM, Q_NVINHSMICPERM, M_NVAVADH, M_NVEBCL,
   --  A_NVP12, A_NVP23, the Kv_int, Kr_int and Kt_int, A_NVMAXREDADH1 to
   --  3). The values kept keep the countries of the set they came from
   --  (Set_T.Limits_Of, Braking_Of), judged at every group like those of
   --  the set (Check_Country); values kept from the defaults are the
   --  defaults in every country.
   type Kept_T is record
      Limits  : Boolean := False;
      Braking : Boolean := False;
   end record;

   --  The set S with the values K keeps taken from In_Use
   function Merged (S : Set_T; In_Use : Set_T; K : Kept_T) return Set_T
     with Post => Merged'Result.From_Trackside = S.From_Trackside;

   --  A packet 3 of a group message: applicable now, or at At_Location;
   --  either way the set not yet applicable is replaced; the values
   --  Kept those of the set in use when it becomes applicable
   --  @req 3.18.2.3, 3.18.2.9, 3.18.2.9 1st bullet
   --  (Msg: the message it came with, 0 for none, for Append_Braking)
   procedure Receive (P           : ETCS_Track_Packets.P3.Packet_T;
                      Immediate   : Boolean;
                      At_Location : Location_T;
                      Kept        : Kept_T := (others => False);
                      Msg         : Natural := 0)
     with Global => (In_Out => State),
          Post => (if Immediate
                   then not Pending and then Current.From_Trackside
                   else Pending and then Pending_At = At_Location);

   --  6.6.3.2.3 [16]: the national values for braking curves of P (a
   --  packet 203 of X = 1, EVC_Air_Gap.Decode_203) appended to the set of
   --  the packet 3 of the message Msg, whose D_VALIDNV and countries then
   --  apply to them: to the set received last when it came with Msg (in
   --  use or waiting), else kept for the packet 3 of Msg read after it.
   --  Decision: a 203 in a message without a packet 3 is not used ([16]
   --  gives it no D_VALIDNV and no country but those of that packet 3)
   --  @req 6.6.3.2.3 Table-footnote [16]
   procedure Append_Braking (P : ETCS_Track_Packets.P3.Packet_T;
                             Msg : Positive)
     with Global => (In_Out => State),
          Post => Pending = Pending'Old;

   --  The set waiting becomes the one in use, whatever the countries of
   --  the one it replaces
   --  @req 3.18.2.8.1
   procedure Apply_Pending
     with Global => (In_Out => State),
          Post => not Pending;

   --  A.3.4.1.3 column k (the desk closed during the
   --  start of mission): the set not yet applicable is deleted
   --  @req A.3.4.1.3, A.3.4.1.3 a), A.3.4.1.3 b), A.3.4.1.3 c), A.3.4.1.3 d)
   --  @req A.3.4.1.3 Table
   procedure Delete_Pending
     with Global => (In_Out => State),
          Post => not Pending and then Current = Current'Old;

   --  No Power: the set in use, for the store kept over it (EVC_Retained)
   --  @req 3.18.2.7
   procedure Keep (S : out Set_T)
     with Global => (Input => State),
          Post => S = Current;

   --  Power-up after No Power: the set kept is the one in use again, the
   --  one not yet applicable was deleted with the power (3.18.2.9 second
   --  bullet: Clear before)
   --  @req 3.18.2.7, 3.18.2.9 2nd bullet
   procedure Restore (S : Set_T)
     with Global => (In_Out => State),
          Post => Current = S and then not Pending;

   --  A balise group of the country NID_C was read: Reverted when the set
   --  in use was not for it and its values are the defaults again
   --  (3.18.2.10); a part kept from an earlier set is judged by its own
   --  countries (Part_Countries_T): it stays applicable in them, and a
   --  group of another country sets it to its defaults
   --  @req 3.18.2.4, 3.18.2.5 2nd bullet, 3.18.2.10
   procedure Check_Country (NID_C : NID_C_T; Reverted : out Boolean)
     with Global => (In_Out => State),
          Post => (if Reverted then not Current.From_Trackside);

end EVC_National_Values;
