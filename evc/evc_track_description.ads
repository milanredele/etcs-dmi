--  ETCS on-board (EVC)
--  The track description the on-board stores (SUBSET-026 3.7, 3.11,
--  3.12.2, 3.12.5): static speed profile (packet 27), gradients (21),
--  axle load speed profile (51), the speed restriction to ensure a
--  permitted braking distance (52), temporary speed restrictions (65,
--  66), the default gradient for TSR (141), level crossings (88),
--  adhesion (71) and route suitability (70).
--
--  Every location is an offset from the origin of the group message
--  that gave it (EVC_Profiles), so that relocation (3.6.4.2.5) moves the
--  information with its reference. A profile of one message is a list
--  of elements [start, end) with a value; the last element of a
--  continuous profile is open ended unless the packet ends it
--  (3.6.3.2.2 d): V_STATIC 127, G_A 255.
--
--  Replacement (3.7.3.1): a new SSP, gradient profile or adhesion
--  information replaces the stored one from the start location of the
--  new information (a, b, l), a new ASP or PBD information from the
--  start of its first element (c, d): the stored elements beyond it go,
--  the element across it ends there (Cut_Beyond on the "estimated"
--  items). Its "min" and "max" items stay those of the two locations,
--  so that when a relocation by 3.6.4.2.5 b) or c) made them differ,
--  the envelope of the MRSP and of the gradients takes the lowest of
--  both over the distance between them: 3.7.3.1.1 to 3.7.3.1.4 follow
--  from Table 2a. New route suitability data of a type replaces all of
--  that type (h, i, j). A TSR replaces the one of the same identity
--  unless it is not revocable (3.11.5.9); an LX information replaces
--  the one of the same identity (3.12.5.3). Q_TRACKINIT resumes the
--  initial state from D_TRACKINIT (3.7.3.2 a, b, d).
--
--  The speed restriction to ensure a permitted braking distance (3.11.11,
--  packet 52): a section is an element [D_PBDSR, D_PBDSR + L_PBDSR) of
--  the store PBD, front end only (Table 2a: its end is a "min" item,
--  3.13.7.2), keeping its order (the permitted braking distance in Id,
--  cm, its gradient and brake: Stored_T); its Value, the speed V_PBD,
--  is computed by EVC_PBD in Compute_PBD, which the stored information
--  calls every cycle before the MRSP: the sections not computed yet, or
--  all of them when the inputs of the computation changed (3.11.11.3).
--  Until the first packet 52 (and beyond its sections) there is no
--  restriction (3.11.11.11).
--
--  Gaps in the continuous profiles, the SSP and the gradients (3.6.3.2.2
--  a, d: every value holds up to the next change; 3.6.4.2.6; 3.11.12.2:
--  the gradient profile gives a value for each location of the track it
--  covers). An element runs from the "max" item of its start to the
--  "min" item of its end; where a relocation by 3.6.4.2.5 c) put the
--  "max" item of a change ahead of its "min" item (the new reference
--  less accurate than the former one), the element before the change
--  and the one after it leave a gap. The gap lies inside the profile,
--  so it is covered: for the gradients it is not a location of
--  3.13.4.1.3, for the SSP the MRSP does not fall back to the maximum
--  train speed there. Table 2a places the change inside the gap:
--  - gradients, by the curve (the EBD: a change to a lower value at the
--    "max" item, to a higher one at the "min" item; the SBD and the GUI:
--    the "estimated" item), so that every curve reads one of the two
--    neighbouring gradients there;
--  - the SSP (3.13.7.2 with 3.11.2.2 a): a change to a lower speed at
--    its "max" item, the far end of the gap, a change to a higher speed
--    at its "min" item, the near end, so that read literally the higher
--    neighbour would hold over the gap (3.6.4.2.5.4: relocation c) does
--    not change what is compared with the min and max safe front ends).
--  The one gradient profile and the one MRSP of the snapshot take the
--  lower of the two neighbours over the whole gap (Add_Gaps, for both
--  profiles), never above what any curve or Table 2a reads there: the
--  safe side on a downhill and for the speed, as the rules 3.6.4.2.6
--  and 3.7.3.1.1 are where the elements overlap ("the lowest parts").
--  Where the rear end counts (Q_FRONT, 3.11.3.1.3) the element before
--  the change ends a train length later, and the gap, if any, begins
--  there. The start and the end of a profile are left as they are.
--
--  Train categories (3.11.3.2.3, 3.11.3.2.6): the speed of each SSP
--  element is chosen for the train when the packet is received (a change
--  of the categories at standstill deletes the SSP, A.3.4.1.2 j).
--  The ASP takes the speed of the train's axle load category (3.11.4.3);
--  an element without it restricts nothing.
--
--  Not here: the comparison of route suitability with the train data
--  and its reaction (3.12.2.3, 3.12.2.4), the inhibition of revocable
--  TSRs from balises by the RBC (3.11.5.12 to .14).

pragma Unevaluated_Use_Of_Old (Allow);

with ETCS_Track_Packets.P21;
with ETCS_Track_Packets.P27;
with ETCS_Track_Packets.P51;
with ETCS_Track_Packets.P52;
with ETCS_Track_Packets.P65;
with ETCS_Track_Packets.P66;
with ETCS_Track_Packets.P70;
with ETCS_Track_Packets.P71;
with ETCS_Track_Packets.P88;
with ETCS_Track_Packets.P141;
with ETCS_Variables;        use ETCS_Variables;
with EVC_Distances;         use EVC_Distances;
with EVC_PBD;
with EVC_Profile;
with EVC_Profiles;          use EVC_Profiles;
with EVC_Supervision_Input; use EVC_Supervision_Input;
with EVC_Train_Data;

--  @req 3.6.3.2.3, 3.6.3.2.3 a), 3.6.3.2.3 b), 3.6.3.2.3 c), 3.6.4.2.4
--  @req 3.6.4.2.4 Table 2a, 3.7.3.1, 3.11.1.2, 3.12.2.10, A.3.1 Table
package EVC_Track_Description
  with SPARK_Mode => On,
       Abstract_State => State,
       Initializes => State
is

   --  A.3.1: information more than this in rear of the min safe rear end
   --  is deleted
   Keep_In_Rear : constant Length_T := 30_000;

   --  The capacity of each store, SUBSET-040 4.3.2.1's minimum memorised
   --  on board, twice where the stored information of an older message
   --  is kept beside a new one until passed (the user's decision of
   --  2026-12-14): d) 50 locations with a change of the SSP, one element
   --  a section from a change
   SSP_Capacity      : constant := 100;
   --  f) 50 changes of gradient
   Gradient_Capacity : constant := 100;
   --  o) 30 segments of the axle load speed profile, the values of p)
   --  folded to the train's category
   ASP_Capacity      : constant := 60;
   --  e) 30 temporary speed restrictions, and the ten packets 65 a
   --  message may append before its packets 66 revoke
   TSR_Capacity      : constant := 40;
   --  q) 10 adhesion profiles (the default not stored)
   Adhesion_Capacity : constant := 20;
   --  s) 16 speed restrictions to ensure a permitted braking distance
   PBD_Capacity      : constant := 32;

   subtype SSP_Store_T is Store_T (SSP_Capacity);
   subtype Gradient_Store_T is Store_T (Gradient_Capacity);
   subtype ASP_Store_T is Store_T (ASP_Capacity);
   subtype TSR_Store_T is Store_T (TSR_Capacity);
   subtype Adhesion_Store_T is Store_T (Adhesion_Capacity);
   subtype PBD_Store_T is Store_T (PBD_Capacity);

   function SSP return SSP_Store_T
     with Global => State;
   function Gradients return Gradient_Store_T
     with Global => State;
   function ASP return ASP_Store_T
     with Global => State;
   --  Id: NID_TSR
   function TSR return TSR_Store_T
     with Global => State;
   --  Value 0: a slippery rail area
   function Adhesion_Store return Adhesion_Store_T
     with Global => State;
   --  The sections of the speed restriction to ensure a permitted braking
   --  distance: Value V_PBD (cm/s) once Noted, Id the permitted braking
   --  distance (cm), Gradient, Service
   function PBD return PBD_Store_T
     with Global => State;

   --  The counts of three stores, without their copy: the result of a
   --  function above (a Store_T, near 7 KB) is built on the stack of its
   --  caller, which the on-board avoids (they are for the contracts and
   --  the tests)
   function SSP_Count return Natural
     with Global => State,
          Post => SSP_Count'Result = SSP.Count;
   function Gradients_Count return Natural
     with Global => State,
          Post => Gradients_Count'Result = Gradients.Count;
   function TSR_Count return Natural
     with Global => State,
          Post => TSR_Count'Result = TSR.Count;

   --  3.11.12.5, 3.11.12.6: the default gradient for TSR
   function Default_Gradient_Known return Boolean
     with Global => State;
   function Default_Gradient return Gradient_T
     with Global => State;

   --  Level crossings (packet 88); the bound the user's of 2026-12-18,
   --  twice SUBSET-040 4.3.2.1 v) as the profile stores'
   Max_LX : constant := 20;
   type LX_T is record
      Used          : Boolean := False;
      Id            : NID_LX_T := 0;
      Start         : Location_T := (others => <>);
      Finish        : Location_T := (others => <>);
      Protected_LX  : Boolean := True;
      Speed         : Speed_Cms_T := 0;       -- V_LX, not protected
      Stop_Required : Boolean := False;
      Stop_Length   : Length_T := 0;          -- L_STOPLX
      Msg           : Natural := 0;
      --  the supervision of
      --  its start as temporary EOA and SvL substituted by its speed
      --  restriction, from Released_From (a frame position: 5.16.2.1 the
      --  estimated front end, 5.16.3.2 the location of the Permitted
      --  speed supervision limit for V_LX); the driver informed of its
      --  status (5.16.1.4)
      Released      : Boolean := False;
      Released_From : Dist_T := 0;
      Indicated     : Boolean := False;
   end record;
   type LX_Array_T is array (1 .. Max_LX) of LX_T;
   No_LX : constant LX_T := (others => <>);

   function LX return LX_Array_T
     with Global => State;
   --  LX (I) without the copy of LX
   function LX_Item (I : Positive) return LX_T
     with Global => State,
          Pre  => I <= Max_LX,
          Post => LX_Item'Result = LX (I);
   function LX_Sense return Sense_T
     with Global => State;

   --  Route suitability data (packet 70): at a location, a type
   --  (Q_SUITABILITY 0 loading gauge, 1 axle load, 2 traction system)
   --  and its value (M_LINEGAUGE, M_LINEAXLELOADCAT, M_VOLTAGE)
   Max_Suitability : constant := 32;
   type Suitability_T is record
      Used     : Boolean := False;
      At_Loc   : Location_T := (others => <>);
      Kind     : Natural range 0 .. 2 := 0;
      Value    : Natural range 0 .. 65_535 := 0;
      Traction : NID_CTRACTION_T := 0;
      Msg      : Natural := 0;
   end record;
   type Suitability_Array_T is array (1 .. Max_Suitability) of Suitability_T;
   No_Suitability : constant Suitability_T := (others => <>);

   function Suitability return Suitability_Array_T
     with Global => State;

   --  bit K of V, K below 16 (false for a K beyond)
   type Bit_Values_T is array (0 .. 15) of Positive;
   Bit_Value : constant Bit_Values_T :=
     (1, 2, 4, 8, 16, 32, 64, 128, 256, 512, 1024, 2048, 4096, 8192,
      16384, 32768);
   function Bit (V : Natural; K : Natural) return Boolean
   is (K <= 15 and then (V / Bit_Value (K)) mod 2 = 1);

   --  3.12.2.3: the route suitability data S is not met by the Train
   --  Data C: a) the train's loading gauge (M_LOADINGGAUGE 1 .. 4, bit
   --  0 .. 3 of M_LINEGAUGE; 0, a train fitting none of the profiles,
   --  is in no list), c) its axle load category (bit M_AXLELOADCAT of
   --  M_LINEAXLELOADCAT), b) the traction system (M_VOLTAGE) not among
   --  those the engine accepts (bit M_VOLTAGE of Voltages); 3.12.2.3.1:
   --  bit 0 of Voltages, an engine able to run on a line not fitted with
   --  any traction system, is never unsuitable for the traction system.
   --  Decision: NID_CTRACTION is not compared, the traction systems of
   --  the Train Data have none (the configuration gives M_VOLTAGE only)
   --  @req 3.12.2.3, 3.12.2.3 a), 3.12.2.3 b), 3.12.2.3 c), 3.12.2.3.1
   function Unsuitable (S : Suitability_T;
                        C : EVC_Train_Data.Categories_T) return Boolean
   is (S.Used
       and then
         (case S.Kind is
             when 0 =>
               not (C.Loading_Gauge in 1 .. 4
                    and then Bit (S.Value, Natural (C.Loading_Gauge) - 1)),
             when 1 =>
               not Bit (S.Value, Natural (C.Axle_Load)),
             when others =>
               not Bit (C.Voltages, 0)
               and then not Bit (C.Voltages, S.Value)));

   --  3.12.2.4: an unsuitability of Kind (Q_SUITABILITY) exists among
   --  the route suitability data stored, for the system status message
   --  of each (the driver informed about all unsuitabilities)
   --  @req 3.12.2.4
   function Unsuitable_Kind (Kind : Natural;
                             C    : EVC_Train_Data.Categories_T)
                             return Boolean
     with Global => State;

   --  3.12.2.4: the closest location of an unsuitability, both the
   --  temporary EOA and SvL with no release speed (Found False when
   --  none); kept until the min safe rear end Rear has passed it, so
   --  that its passage by the min safe front end is an EOA passed (the
   --  trip of 4.6.3 [12], [16])
   --  @req 3.12.2.4
   procedure Suitability_Target (T     : Origin_Table_T;
                                 Ahead : Sense_T;
                                 Rear  : Dist_T;
                                 C     : EVC_Train_Data.Categories_T;
                                 Found : out Boolean;
                                 EOA   : out Dist_T)
     with Global => State;

   --  Information that found no room in its store, since Clear
   function Lost return Natural
     with Global => State;

   --  What a message would leave in the stores of this unit, counted
   --  packet by packet before it is taken (EVC_Profiles.Need_T): the
   --  TSRs by the identities of its packets 65 (TSR_New: each replaces
   --  the one of its identity, 3.11.5.9; N.TSR.Added counts the non
   --  revocable ones, NID_TSR 255). A packet 66 counts nothing: it is
   --  taken after every packet 65 of its message (the order of
   --  EVC_Stored_Information), so the TSRs it revokes, one of the
   --  message's own too, still hold their place when the message's
   --  are appended
   type TSR_Ids_T is array (ETCS_Variables.NID_TSR_T range 0 .. 254)
     of Boolean
     with Pack;
   --  The level crossings by the identities of its packets 88 (LX_New:
   --  each replaces the one of its identity, 3.12.5.3; N.LX the sense,
   --  a store of the other sense emptied); the route suitability data
   --  by the types its packets 70 bring (Suit_Kinds: each replaces the
   --  data of its type of earlier messages, 3.7.3.1 h) to j); N.Suit
   --  counts the data appended)
   type LX_Ids_T is array (NID_LX_T) of Boolean
     with Pack;
   type Suit_Kinds_T is array (0 .. 2) of Boolean;
   --  Modes: the most mode profiles a packet 80 of the message brings
   --  (counted by the caller, judged by it against the store of
   --  EVC_Movement_Authority, not by Fits)
   type Needs_T is record
      SSP, Gradients, ASP, PBD, Adhesion, TSR, LX, Suit : Need_T;
      TSR_New    : TSR_Ids_T := (others => False);
      LX_New     : LX_Ids_T := (others => False);
      Suit_Kinds : Suit_Kinds_T := (others => False);
      Modes      : Natural := 0;
   end record;

   --  The packets of a message per store of this unit, counted from the
   --  index of its packets without a decode; Modes its packets 80 (32
   --  mode profiles a packet: never judged without the decode)
   type Packets_T is record
      SSP, Gradients, ASP, PBD, Adhesion, TSR, LX, Suit, Modes : Natural
        := 0;
   end record;

   --  Every store of this unit has room for the packets K of a message
   --  whatever they bring (EVC_Profiles.Room_For); a message with a
   --  packet 80 is counted by its decode
   function Room_For (K : Packets_T) return Boolean
     with Global => State;

   --  Each as the Take_ of its packet: where it cuts its store, what it
   --  appends
   procedure Need_SSP (P : ETCS_Track_Packets.P27.Packet_T; M : Message_T;
                       T : Origin_Table_T; N : in out Needs_T);
   procedure Need_Gradients (P : ETCS_Track_Packets.P21.Packet_T;
                             M : Message_T; T : Origin_Table_T;
                             N : in out Needs_T);
   procedure Need_ASP (P    : ETCS_Track_Packets.P51.Packet_T;
                       M    : Message_T;
                       T    : Origin_Table_T;
                       Axle : M_AXLELOADCAT_T;
                       Lower : Boolean;
                       N    : in out Needs_T);
   procedure Need_PBD (P : ETCS_Track_Packets.P52.Packet_T; M : Message_T;
                       T : Origin_Table_T; N : in out Needs_T);
   procedure Need_TSR (P : ETCS_Track_Packets.P65.Packet_T; M : Message_T;
                       N : in out Needs_T);
   procedure Need_Adhesion (P : ETCS_Track_Packets.P71.Packet_T;
                            M : Message_T; T : Origin_Table_T;
                            N : in out Needs_T);
   --  @req 3.12.5.3
   procedure Need_LX (P : ETCS_Track_Packets.P88.Packet_T; M : Message_T;
                      N : in out Needs_T);
   --  @req 3.7.3.1 h)
   procedure Need_Suitability (P : ETCS_Track_Packets.P70.Packet_T;
                               M : Message_T; N : in out Needs_T);

   --  The message Msg of the needs N leaves no element of these stores
   --  without room
   function Fits (N : Needs_T; T : Origin_Table_T; Msg : Natural)
                  return Boolean
     with Global => State;

   --  3.8.5.1.5: the needs N counted after the deletion of a shortened
   --  MA of the same message from the frame position X (Delete_Beyond,
   --  run before its packets are taken): the stores it cuts (gradients,
   --  SSP, ASP, PBD) cut there too, the route suitability data at or
   --  beyond X go; TSRs, level crossings and the adhesion unchanged.
   --  A store the message brings nothing to is not judged (as in Fits)
   --  @req 3.8.5.1.5
   procedure Need_Deletion (N : in out Needs_T; X : Dist_T)
     with Global => null;

   --  Reception: packets of a group message M (M.Origin /= 0)

   procedure Clear
     with Global => (Output => State),
          Post => SSP.Count = 0 and then Gradients.Count = 0
                  and then ASP.Count = 0 and then TSR.Count = 0
                  and then PBD.Count = 0
                  and then not Default_Gradient_Known;

   --  The speed of an SSP element for the train (3.11.3.2.3, 3.11.3.2.6)
   type Diff_T is record
      Q_DIFF : Q_DIFF_T := 0;
      NC     : Natural range 0 .. 15 := 0;   -- NC_CDDIFF or NC_DIFF
      V_DIFF : V_DIFF_T := 0;
   end record;
   type Diff_Array is array (1 .. 31) of Diff_T;

   --  @req 3.11.3.2.3
   function Train_Speed (V_STATIC : V_STATIC_T;
                         N        : Natural;
                         Diffs    : Diff_Array;
                         C        : EVC_Train_Data.Categories_T)
     return Speed_Cms_T
     with Pre => N <= 31;

   --  @req 3.7.3.1 a)
   --  @req 3.6.3.2.2, 3.6.3.2.2 a), 3.6.3.2.2 b), 3.6.3.2.2 c)
   --  @req 3.6.3.2.2 d), 3.6.3.2.2 e)
   procedure Take_SSP (P : ETCS_Track_Packets.P27.Packet_T;
                       M : Message_T;
                       T : Origin_Table_T;
                       C : EVC_Train_Data.Categories_T)
     with Global => (In_Out => State);

   --  @req 3.7.3.1 b)
   --  @req 3.6.3.2.2, 3.6.3.2.2 a), 3.6.3.2.2 b), 3.6.3.2.2 c)
   --  @req 3.6.3.2.2 d), 3.6.3.2.2 e)
   procedure Take_Gradients (P : ETCS_Track_Packets.P21.Packet_T;
                             M : Message_T;
                             T : Origin_Table_T)
     with Global => (In_Out => State);

   --  What a packet 27 or 21 gives the store, along its message: Present
   --  when at least one element (a scale the store takes, the first value
   --  not the end of the profile); its elements, contiguous, from First to
   --  Last (offsets from the reference of the message), or with no end
   --  when Open (3.6.3.2.2 d)). Take_SSP and Take_Gradients take a packet
   --  by its extent
   type Extent_T is record
      Present : Boolean := False;
      First   : Dist_T := 0;
      Last    : Dist_T := 0;
      Open    : Boolean := False;
   end record;

   function SSP_Extent (P : ETCS_Track_Packets.P27.Packet_T) return Extent_T;
   function Gradient_Extent (P : ETCS_Track_Packets.P21.Packet_T)
     return Extent_T;

   --  3.7.2.3: the elements of extent E of the message M alone cover From
   --  .. To (frame positions, "estimated" items), as Covered judges the
   --  store holding them alone
   --  @req 3.7.2.3
   function Extent_Covers (E        : Extent_T;
                           M        : Message_T;
                           T        : Origin_Table_T;
                           From, To : Dist_T) return Boolean
   is (E.Present and then M.Origin /= 0
       and then Element_Covers
                  (M.Sense, T,
                   (Start  => At_Offset (M, E.First),
                    Finish => At_Offset (M, E.Last),
                    Open   => E.Open,
                    others => <>),
                   From, To));

   --  The ASP of packet 51 for the train's axle load category Axle; with
   --  Lower (EVC_System_Version.Rules_T.ASP_Lower_Categories) the lowest
   --  speed of the categories up to Axle
   --  @req 3.7.3.1 c), 3.7.3.2 b), 3.11.4.3
   --  @req 3.6.3.2.4, 3.6.3.2.4 a), 3.6.3.2.4 b), 3.6.3.2.4 c)
   --  @req 6.6.2.1.4, 6.6.4.1.3
   procedure Take_ASP (P    : ETCS_Track_Packets.P51.Packet_T;
                       M    : Message_T;
                       T    : Origin_Table_T;
                       Axle : M_AXLELOADCAT_T;
                       Lower : Boolean := False)
     with Global => (In_Out => State);

   --  3.11.11.2, 3.7.3.1 d), 3.7.3.2 a)
   --  @req 3.7.3.1 d), 3.7.3.2 a), 7.4.2.13.1, 7.5.1.19.1, 7.5.1.19.2
   --  @req 7.5.1.37.1, 7.5.1.49.1, 7.5.1.126.1
   procedure Take_PBD (P : ETCS_Track_Packets.P52.Packet_T;
                       M : Message_T;
                       T : Origin_Table_T)
     with Global => (In_Out => State);

   --  3.11.11.3: V_PBD of the sections not computed yet (every section
   --  with All_Sections: the inputs changed), from the inputs I; Computed
   --  the number of sections computed. Work: a work area for the
   --  profile of a section, overwritten (EVC_PBD.Restrict)
   --  @req 3.11.11.3
   procedure Compute_PBD (I            : EVC_PBD.Inputs_T;
                          All_Sections : Boolean;
                          Work         : in out EVC_Profile.Profile_T;
                          Computed     : out Natural)
     with Global => (In_Out => State),
          Post => (for all K in 1 .. PBD.Count => PBD.List (K).Noted);

   --  @req 3.11.5.7, 3.11.5.9
   procedure Take_TSR (P : ETCS_Track_Packets.P65.Packet_T;
                       M : Message_T;
                       T : Origin_Table_T)
     with Global => (In_Out => State);

   --  3.11.5.5, 3.11.5.8: the TSRs of the identity go, at once and
   --  without delay for the train length; a non revocable one (NID_TSR
   --  255) stays
   --  @req 3.11.5.5, 3.11.5.8
   procedure Revoke_TSR (P       : ETCS_Track_Packets.P66.Packet_T;
                         Revoked : out Natural)
     with Global => (In_Out => State),
          Post => TSR.Count = TSR.Count'Old - Revoked;

   --  @req 3.11.12.6
   procedure Take_Default_Gradient (P : ETCS_Track_Packets.P141.Packet_T)
     with Global => (In_Out => State),
          Post => Default_Gradient_Known;

   --  @req 3.12.5.3
   procedure Take_LX (P : ETCS_Track_Packets.P88.Packet_T;
                      M : Message_T;
                      T : Origin_Table_T)
     with Global => (In_Out => State);

   --  @req 3.7.3.1 l)
   procedure Take_Adhesion (P : ETCS_Track_Packets.P71.Packet_T;
                            M : Message_T;
                            T : Origin_Table_T)
     with Global => (In_Out => State);

   --  @req 3.7.3.1 h), 3.7.3.1 i), 3.7.3.1 j), 3.7.3.2 d)
   procedure Take_Suitability (P : ETCS_Track_Packets.P70.Packet_T;
                               M : Message_T;
                               T : Origin_Table_T)
     with Global => (In_Out => State);

   --  Deletion

   --  A.3.4.1.3 [1] and [10]: the gradients, the SSP, the ASP, the PBD
   --  information and the route suitability data of the messages before
   --  Before_Msg, from the frame position X (the location To) on; TSRs,
   --  level crossings, the adhesion and the default gradient are
   --  unchanged
   procedure Delete_Beyond (T          : Origin_Table_T;
                            X          : Dist_T;
                            To         : Location_T;
                            Before_Msg : Natural)
     with Global => (In_Out => State);

   --  A.3.1: what ends more than Keep_In_Rear behind the min safe rear
   --  end Rear
   procedure Delete_Behind (T : Origin_Table_T; Rear : Dist_T)
     with Global => (In_Out => State);

   --  3.11.5.10: the orientation changed, every TSR is deleted
   procedure Delete_TSRs
     with Global => (In_Out => State),
          Post => TSR.Count = 0;

   procedure Mark (Marks : in out Origin_Marks_T)
     with Global => State;

   --  what entering a mode deletes (4.10), each kind
   --  with the modes of its row: the SSP, the ASP, the gradients and the
   --  level crossings (Track); the speed restrictions to ensure a
   --  permitted braking distance; the route suitability data; the TSRs
   --  and the default gradient for TSR; the adhesion from trackside
   --  (reset: no reduced adhesion)
   type Deletion_T is record
      Track       : Boolean := False;
      PBD         : Boolean := False;
      Suitability : Boolean := False;
      TSR         : Boolean := False;
      Adhesion    : Boolean := False;
   end record;

   --  @req 4.10.1.3, 4.10.1.3 a), 4.10.1.3 b), 4.10.1.3 c), 4.10.1.3 d)
   --  @req 4.10.1.3 e), 4.10.1.3 Table, 4.10.1.3 Table-footnote [1]
   --  @req 5.11.2.2 A035
   procedure Delete (What : Deletion_T)
     with Global => (In_Out => State),
          Post => (if What.Track then SSP.Count = 0
                                      and then Gradients.Count = 0
                                      and then ASP.Count = 0)
                  and then (if What.TSR then TSR.Count = 0
                                             and then not
                                               Default_Gradient_Known)
                  and then (if What.PBD then PBD.Count = 0);

   --  For the snapshot

   --  The speed restrictions (SSP, ASP, TSR, LX not protected, PBD SR:
   --  3.11.2 a, b, c, i, k) as elements along Ahead, their end moved by
   --  Length where the rear end counts (3.11.3.1.3, 3.11.4.6, 3.11.5.3;
   --  the PBD SR by the front end only, Table 2a), with the gaps a
   --  relocation leaves between two SSP elements filled with the lower
   --  one (see the header)
   --  Only_TSR: the TSRs alone, for the modes in
   --  which the other restrictions are not in the MRSP (4.5.2: SR, UN)
   --  TSR_Estimated: a TSR from its estimated start to its estimated end
   --  (EVC_System_Version.Rules_T.TSR_Estimated, in FS or OS)
   --  @req 3.11.2.4, 3.13.7.2, 4.4.10.1.2, 4.4.10.1.3
   --  @req 6.6.2.1.3, 6.6.4.1.2
   procedure Speed_Elements (T        : Origin_Table_T;
                             Ahead    : Sense_T;
                             Length   : Length_T;
                             E        : in out Elements_T;
                             Only_TSR : Boolean := False;
                             TSR_Estimated : Boolean := False)
     with Global => State,
          Post => E.Count >= E.Count'Old;

   --  3.13.4.1.3 a): a TSR, as an element of Speed_Elements, overlaps
   --  [From, To) along Ahead with a speed at most V (a step of the MRSP
   --  of that speed is then due to a TSR)
   function TSR_Limits (T      : Origin_Table_T;
                        Ahead  : Sense_T;
                        Length : Length_T;
                        From   : Cm_T;
                        To     : Cm_T;
                        V      : Value_T;
                        TSR_Estimated : Boolean := False) return Boolean
     with Global => State;

   --  The gradient profile as elements along Ahead (signed per mille),
   --  with the gaps a relocation leaves between two of them filled with
   --  the lower one (see the header)
   --  @req 3.13.4.1.3, 3.13.4.1.3 b)
   procedure Gradient_Elements (T     : Origin_Table_T;
                                Ahead : Sense_T;
                                E     : in out Elements_T)
     with Global => State;

   --  3.13.2.3.5: the slippery rail areas, frame positions
   procedure Adhesion_Areas (T     : Origin_Table_T;
                             Ahead : Sense_T;
                             Areas : in out Adhesion_T)
     with Global => State;

   --  3.18.4.6.2.3: a slippery rail area of the trackside's adhesion
   --  profile reaches the train, from its start passed by the max safe
   --  front end (its "max" location item, 3.6.4.2.4) until the estimated
   --  front end passes its end with the train length added (3.13.5.3, the
   --  "min" location item); frame positions along Ahead. Decision: the
   --  driver's indication follows the estimated front end at the end of
   --  the area (no clause names the train's end for it)
   function Slippery (T         : Origin_Table_T;
                      Ahead     : Sense_T;
                      Max_Front : Dist_T;
                      Est_Front : Dist_T;
                      Length    : Length_T) return Boolean
     with Global => State;

   --  4.6.3 [69] (EVC_Procedures): the estimated front end Est (a frame
   --  position) is in rear of the start of the SSP or of the gradient
   --  profile stored on board
   function Before_Profiles (T : Origin_Table_T; Est : Dist_T)
     return Boolean
     with Global => State;

   --  3.7.2.3: the SSP and the gradients cover From .. To (frame
   --  positions along Ahead)
   --  @req 3.7.2.3
   function Covered (T : Origin_Table_T; Ahead : Sense_T; From, To : Dist_T)
     return Boolean
     with Global => State;

   --  3.12.5.8: the start of the nearest level crossing not protected,
   --  a temporary EOA and SvL (Found False when none); 5.16: until the
   --  min safe front end Front has passed its end (a start passed
   --  without the substitution is an EOA passed, the trip of 4.6.3
   --  [12], {9}), not once its supervision is substituted by
   --  its speed restriction (Released); Index its place in LX.
   --  Not limited to the MA, on purpose: the temporary EOA is distinct
   --  from the EOA of the MA (3.12.2.5) and the supervision takes the
   --  closer of the two (3.13.1.5, EVC_SDM.Supervised_Targets), so a
   --  level crossing beyond the EOA waits for an MA that reaches it; one
   --  beyond an LOA is supervised (3.7.2.2.1: the track description
   --  beyond an LOA counts for the supervision); an MA shortened keeps
   --  the level crossings (A.3.4, "Level Crossing information": U)
   --  @req 3.12.5.8
   procedure LX_Target (T     : Origin_Table_T;
                        Ahead : Sense_T;
                        Front : Dist_T;
                        Found : out Boolean;
                        EOA   : out Dist_T;
                        SvL   : out Dist_T;
                        Index : out Natural)
     with Global => State,
          Post => Index <= Max_LX and then (if Found then Index >= 1);

   --  the level crossing I
   --  is released (5.16.2.1, 5.16.3.2: its speed restriction from From,
   --  a frame position, instead of its start as temporary EOA and SvL),
   --  and the driver is informed of its status (5.16.1.4 b); Indicate_LX
   --  the driver is informed (5.16.1.4 a). Nothing when I is not a level
   --  crossing not protected.
   --  @req 5.16.1.2, 5.16.1.3, A.3.5.1 11th bullet
   procedure Release_LX (I : Positive; From : Dist_T)
     with Global => (In_Out => State),
          Pre => I <= Max_LX;
   procedure Indicate_LX (I : Positive)
     with Global => (In_Out => State),
          Pre => I <= Max_LX;

end EVC_Track_Description;
