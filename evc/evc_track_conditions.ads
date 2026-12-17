--  ETCS on-board (EVC)
--  Track conditions (SUBSET-026 3.12.1; packets 68, 39 and 67) and their
--  indication to the driver (5.18).
--
--  Storage. The track conditions of packet 68 are areas [start, end)
--  with their type M_TRACKCOND; the change of traction system of packet
--  39 a location with the voltage and the country of the traction
--  system; the big metal masses of packet 67 areas. Replacement
--  (3.7.3.1): packet 68 replaces the stored conditions of its types
--  from the start of its first element (g), or resumes the initial
--  states from D_TRACKINIT (Q_TRACKINIT 1, 3.7.3.2 c); packet 39 replaces
--  every stored change of traction system (e); packet 67 the big metal
--  masses from its first element (f). With no track condition stored
--  the initial states hold (3.12.1.6): nothing is indicated, no brake is
--  inhibited.
--
--  Evaluation (3.12.1.2.1): the start of an area against the max safe
--  front end, its end against the min safe rear end, except the end of
--  a powerless section against the min safe front end (3.12.1.2.1.3),
--  sound horn and radio hole against the estimated front end
--  (3.12.1.2.1.4; for the radio hole the estimated position of the
--  engine, 3.12.1.2.1.5, is taken as the estimated front end).
--
--  Indication (3.12.1.5 a, 5.18): the symbols of DMI 8.2.3.5 for the
--  area B3 to B5 (MSG_TRACK_COND) and the forthcoming orders of DMI
--  8.3.4 for the planning (MSG_PLANNING). The announcement starts at a
--  point C in rear of the start that the on-board chooses from "the
--  time necessary for performing the required actions and the current
--  train speed" (5.18.2.2.1): Announce_Time_Ms at the current speed, at
--  least Announce_Min_Cm; for the horn the 4 s of A.3.1. The symbols
--  after the end ("raise pantograph", "end of neutral section", "open
--  air conditioning intake", "new traction system") stay 5 s after the
--  min safe rear end passed it (A.3.1). Whether an order is executed
--  automatically or by the driver is application dependent (5.18.2.2.2):
--  Automatic below chooses; this on-board asks the driver. Not
--  indicated: station platforms, allowed current consumption and big
--  metal masses (3.12.1.5 a). The feet of the virtual SBD curves
--  (Virtual_Feet: D and G of the two nearest non stopping areas, the end
--  of the two nearest tunnel stopping areas) go in the snapshot; EVC_SDM
--  gives the locations of the SBI and of the Permitted limit at the
--  estimated speed, and the next cycle shows a non stopping area only
--  between SBID and SBIG (5.18.4.2; when the supervision gave nothing
--  for it, from point C to the min safe rear end leaving it) and reports
--  the nearest tunnel stopping area the train can stop in rear of the
--  end of (Tunnel_Indication, 5.18.8.3 to 5.18.8.5: MSG_STATUS tunnel,
--  announced with the distance to its start, then active). The enabling
--  of its display by the driver (5.18.8.2) is the DMI's (DMI 8.2.3.6:
--  the toggle, DR05), so the on-board reports the area whatever the
--  toggle.
--
--  Braking (3.13.2.3.4): the areas where a special brake is inhibited
--  (M_TRACKCOND 6, 7, 8, 10) and the powerless sections (3, 9, the kind
--  Powerless_Section: the supervision takes them as areas without the
--  regenerative brake when it needs the catenary, 3.12.1.3.3), from the
--  max safe front end at their start to the rear end leaving them.
--
--  The information for an external function of 3.12.1.5 b) and 5.20
--  (External below): for the
--  powerless sections (5.20.2, 5.20.3), the air tightness areas (5.20.4),
--  the special brake inhibitions (5.20.5) and the changes of traction
--  system (5.20.6), from the max safe front end at the point C of the
--  indication (5.18) to the min safe rear end leaving the area, the
--  remaining distances of SUBSET-034 2.3.4, 2.4.1, 2.4.2, 2.4.4 and
--  2.4.7 (positive in rear of the location, 5.20.1.2); and for the
--  station platforms (5.20.8, packet 69) and the changes of allowed
--  current consumption (5.20.7, packet 40), which are stored here
--  (3.7.3.1 o, p; 3.7.3.2 e), not indicated to the driver (3.12.1.5
--  a), their point C as the others' (5.20.7.3, 5.20.8.3).

pragma Unevaluated_Use_Of_Old (Allow);

with ETCS_Track_Packets.P39;
with ETCS_Track_Packets.P40;
with ETCS_Track_Packets.P67;
with ETCS_Track_Packets.P68;
with ETCS_Track_Packets.P69;
with EVC_Distances;         use EVC_Distances;
with EVC_Profiles;          use EVC_Profiles;
with EVC_Supervision_Input; use EVC_Supervision_Input;
with Interfaces;            use Interfaces;

--  @req 3.6.1.6, 3.6.3.2.3, 3.6.3.2.3 a), 3.6.3.2.3 b), 3.6.3.2.3 c)
--  @req 3.6.4.2.4, 3.6.4.2.4 Table 2a, 3.7.3.1, 3.12.1.6, A.3.1 Table
--  @req 5.18.4.2, 5.18.4.2 a), 5.18.4.2 b), 5.18.4.2 c), 5.18.8.3, 5.18.8.3 a)
--  @req 5.18.8.3 b), 5.18.8.4, 5.18.8.5, 5.18.8.5 1st bullet
--  @req 5.18.8.5 2nd bullet
package EVC_Track_Conditions
  with SPARK_Mode => On,
       Abstract_State => State,
       Initializes => State
is

   --  5.18.2.2.2: orders executed automatically (True) or by the driver
   Automatic : constant Boolean := False;

   Announce_Time_Ms : constant := 10_000;
   Announce_Min_Cm  : constant := 10_000;
   Horn_Time_Ms     : constant := 4_000;   -- A.3.1
   After_End_Ms     : constant := 5_000;   -- A.3.1

   --  The capacity of each store, SUBSET-040 4.3.2.1's minimum memorised
   --  on board, twice (the user's decision of 2026-12-14): l) 20 track
   --  conditions (the passed ones kept over a reverse movement, A.3.5.1)
   Condition_Capacity : constant := 40;
   --  j) 1 change of traction system: the one kept until passed and the
   --  next
   Traction_Capacity  : constant := 2;
   --  k) 5 big metal masses
   BMM_Capacity       : constant := 10;
   --  t) 5 station platforms
   Platform_Capacity  : constant := 10;
   --  u) 1 change of allowed current consumption
   Current_Capacity   : constant := 2;

   subtype Condition_Store_T is Store_T (Condition_Capacity);
   subtype Traction_Store_T is Store_T (Traction_Capacity);
   subtype BMM_Store_T is Store_T (BMM_Capacity);
   subtype Platform_Store_T is Store_T (Platform_Capacity);
   subtype Current_Store_T is Store_T (Current_Capacity);

   --  Value: M_TRACKCOND; Id: the number of the condition on the DMI
   function Conditions return Condition_Store_T
     with Global => State;
   --  Value: M_VOLTAGE * 1024 + NID_CTRACTION, at Start
   function Traction_Changes return Traction_Store_T
     with Global => State;
   function Big_Metal_Masses return BMM_Store_T
     with Global => State;
   --  Its sense, count and element I without its copy (the result of a
   --  function returning a Store_T, near 7 KB, is built on the stack of
   --  its caller)
   function BMM_Sense return Sense_T
     with Global => State,
          Post => BMM_Sense'Result = Big_Metal_Masses.Sense;
   function BMM_Count return Natural
     with Global => State,
          Post => BMM_Count'Result = Big_Metal_Masses.Count;
   function BMM_Item (I : Positive) return Stored_T
     with Global => State,
          Pre  => I <= BMM_Capacity,
          Post => BMM_Item'Result = Big_Metal_Masses.List (I);

   --  3.15.7.5, 3.12.1.3 9th bullet: a big metal mass applies at the
   --  balise antenna, Offset behind the front end along the orientation;
   --  3.12.1.2.1.2: its start against the max safe antenna position, its
   --  end against the min safe one. Decision: compared in the store's
   --  sense whichever way the train moves (the interval of the antenna
   --  overlaps the area), so that a mass passed backwards applies too
   --  @req 3.12.1.2.1.2, 3.15.7.5
   function BMM_At_Antenna (T      : Origin_Table_T;
                            Train  : Train_Frame_T;
                            Offset : Length_T) return Boolean
     with Global => State,
          Post => (if BMM_At_Antenna'Result
                   then Train.Valid and then BMM_Count > 0);

   --  the station platforms
   --  (packet 69; Value: M_PLATFORM * 4 + Q_PLATFORM) and the changes of
   --  allowed current consumption (packet 40; Value: M_CURRENT, at Start)
   function Platforms return Platform_Store_T
     with Global => State;
   function Current_Changes return Current_Store_T
     with Global => State;

   --  3.5.4.4, 3.5.7.5 Table 2 [7], 3.12.1.2.1.5:
   --  the engine overlaps an announced radio hole (M_TRACKCOND 4), its
   --  start and end at their estimated locations. Decision: the engine's
   --  front and rear ends are both taken as the estimated front end, as
   --  in Evaluate (the on-board knows no engine length; 3.12.1.2.1.5.1:
   --  the radio antennas are on the engine)
   function Overlaps_Radio_Hole (T : Origin_Table_T; Train : Train_Frame_T)
     return Boolean
     with Global => State,
          Post => (if Overlaps_Radio_Hole'Result
                   then Train.Valid and then Conditions.Count > 0);

   --  Overlaps_Radio_Hole at the last Evaluate (the train of that cycle),
   --  for the session half (EVC_Sessions through EVC_Radio.Context_T)
   --  @req 3.5.4.4
   function Engine_In_Radio_Hole return Boolean
     with Global => State;

   procedure Clear
     with Global => (Output => State),
          Post => Conditions.Count = 0 and then Traction_Changes.Count = 0
                  and then Big_Metal_Masses.Count = 0
                  and then Platforms.Count = 0
                  and then Current_Changes.Count = 0;

   --  @req 3.7.3.1 g), 3.7.3.2 c)
   --  @req 3.6.3.2.4, 3.6.3.2.4 a), 3.6.3.2.4 b), 3.6.3.2.4 c)
   procedure Take_Conditions (P : ETCS_Track_Packets.P68.Packet_T;
                              M : Message_T;
                              T : Origin_Table_T)
     with Global => (In_Out => State);

   --  @req 3.7.3.1 e)
   procedure Take_Traction (P : ETCS_Track_Packets.P39.Packet_T;
                            M : Message_T)
     with Global => (In_Out => State);

   --  @req 3.7.3.1 f)
   procedure Take_Big_Metal_Masses (P : ETCS_Track_Packets.P67.Packet_T;
                                    M : Message_T;
                                    T : Origin_Table_T)
     with Global => (In_Out => State);

   --  packet 69 (3.7.3.1 o, from
   --  the start of its first element; 3.7.3.2 e, Q_TRACKINIT 1, the
   --  initial state from D_TRACKINIT) and packet 40 (3.7.3.1 p, all the
   --  stored ones)
   --  @req 3.7.3.1 o), 3.7.3.1 p), 3.7.3.2, 3.7.3.2 e)
   procedure Take_Platforms (P : ETCS_Track_Packets.P69.Packet_T;
                             M : Message_T;
                             T : Origin_Table_T)
     with Global => (In_Out => State);

   procedure Take_Current (P : ETCS_Track_Packets.P40.Packet_T;
                           M : Message_T)
     with Global => (In_Out => State);

   --  What a message would leave in the stores of this unit that its
   --  packets cut and append to, counted before it is taken
   --  (EVC_Profiles.Need_T); the traction system and the current
   --  consumption replace their store with one element
   type Needs_T is record
      Conditions, BMM, Platforms : Need_T;
   end record;

   --  The packets of a message per store of this unit that a packet
   --  cuts and appends to, counted from the index of its packets
   type Packets_T is record
      Conditions, BMM, Platforms : Natural := 0;
   end record;

   --  Every such store has room for the packets K of a message whatever
   --  they bring (EVC_Profiles.Room_For)
   function Room_For (K : Packets_T) return Boolean
     with Global => State;

   --  Each as the Take_ of its packet
   procedure Need_Conditions (P : ETCS_Track_Packets.P68.Packet_T;
                              M : Message_T; T : Origin_Table_T;
                              N : in out Needs_T);
   procedure Need_BMM (P : ETCS_Track_Packets.P67.Packet_T; M : Message_T;
                       T : Origin_Table_T; N : in out Needs_T);
   procedure Need_Platforms (P : ETCS_Track_Packets.P69.Packet_T;
                             M : Message_T; T : Origin_Table_T;
                             N : in out Needs_T);

   --  The message Msg of the needs N leaves no element of these stores
   --  without room
   function Fits (N : Needs_T; T : Origin_Table_T; Msg : Natural)
                  return Boolean
     with Global => State;

   --  3.8.5.1.5: the needs N counted after the deletion of a shortened
   --  MA of the same message from the frame position X (Delete_Beyond,
   --  run before its packets are taken): the stores the message brings
   --  something to cut there too
   --  @req 3.8.5.1.5
   procedure Need_Deletion (N : in out Needs_T; X : Dist_T)
     with Global => null;

   --  A.3.4.1.3 [1], [10]: the track conditions are reset beyond X
   procedure Delete_Beyond (T          : Origin_Table_T;
                            X          : Dist_T;
                            To         : Location_T;
                            Before_Msg : Natural)
     with Global => (In_Out => State);

   procedure Delete_Behind (T : Origin_Table_T; Rear : Dist_T;
                            Keep : Length_T)
     with Global => (In_Out => State);

   procedure Mark (Marks : in out Origin_Marks_T)
     with Global => State;

   --  4.10: entering a mode resets (to the initial
   --  states: nothing stored) the track conditions of its rows: Rest,
   --  every track condition but the sound horn, the non stopping and the
   --  tunnel stopping areas (M_TRACKCOND 0 to 2) and the big metal
   --  masses, with the changes of traction system, the station platforms
   --  and the changes of allowed current consumption;
   --  Horn, those three; BMM, the big metal masses
   --  @req 4.10.1.3, 4.10.1.3 a), 4.10.1.3 b), 4.10.1.3 c), 4.10.1.3 d)
   --  @req 4.10.1.3 e), 4.10.1.3 Table, 4.10.1.3 Table-footnote [1]
   procedure Reset (Rest, Horn, BMM : Boolean)
     with Global => (In_Out => State),
          Post => (if BMM then Big_Metal_Masses.Count = 0)
                  and then (if Rest then Traction_Changes.Count = 0
                                         and then Platforms.Count = 0
                                         and then Current_Changes.Count = 0)
                  and then (if Rest and then Horn
                            then Conditions.Count = 0);

   --  Indication and braking

   --  One symbol in B3 to B5: the number of the condition, the symbol
   --  (TC01 .. TC37 as 1 .. 37, the LX as 38: MSG_TRACK_COND)
   Max_Indications : constant := 16;
   type Indication_T is record
      Id   : Natural range 0 .. 255 := 0;
      Kind : Natural range 0 .. 38 := 0;
   end record;
   type Indication_Array is array (1 .. Max_Indications) of Indication_T;
   type Indications_T is record
      Count : Natural range 0 .. Max_Indications := 0;
      List  : Indication_Array;
   end record;

   --  One forthcoming order in the planning: the symbol (PL01 .. PL36 as
   --  1 .. 36) at a frame position ("estimated" item)
   Max_Orders : constant := 32;
   type Order_T is record
      Symbol : Natural range 0 .. 40 := 0;
      At_X   : Dist_T := 0;
   end record;
   type Order_Array is array (1 .. Max_Orders) of Order_T;
   type Orders_T is record
      Count : Natural range 0 .. Max_Orders := 0;
      List  : Order_Array;
   end record;

   --  The indications and orders of now; notes when the min safe rear
   --  end passes the end of a condition (for the 5 s of A.3.1)
   --  Last, the virtual limits the supervision found in the
   --  last cycle (5.18.4.2)
   --  @req 3.12.1.2.1, 3.12.1.2.1.3, 3.12.1.2.1.4, 3.12.1.2.1.5, 3.12.1.5
   --  @req 3.12.1.5 a), 5.18.2.2, 5.18.2.2.1, 5.18.2.2.2
   --  @req 5.18.2.2.2 1st bullet, 5.18.2.2.2 2nd bullet, 5.18.2.3
   --  @req 5.18.2.3 1st bullet, 5.18.2.3 2nd bullet, 5.18.2.5
   --  @req 5.18.2.5 1st bullet, 5.18.2.5 2nd bullet, 5.18.2.5.1
   --  @req 5.18.2.5.1 1st bullet, 5.18.2.5.1 2nd bullet, 5.18.2.6, 5.18.3.2
   --  @req 5.18.3.2.1, 5.18.3.2.2, 5.18.3.2.2 1st bullet
   --  @req 5.18.3.2.2 2nd bullet, 5.18.3.3, 5.18.3.3 1st bullet
   --  @req 5.18.3.3 2nd bullet, 5.18.3.4, 5.18.3.4 1st bullet
   --  @req 5.18.3.4 2nd bullet, 5.18.3.4.1, 5.18.3.4.1 1st bullet
   --  @req 5.18.3.4.1 2nd bullet, 5.18.3.5, 5.18.4.3, 5.18.4.4
   --  @req 5.18.4.4 1st bullet, 5.18.4.4 2nd bullet, 5.18.5.2, 5.18.5.3
   --  @req 5.18.6.2, 5.18.6.2.1, 5.18.6.2.2, 5.18.6.2.2 1st bullet
   --  @req 5.18.6.2.2 2nd bullet, 5.18.6.3, 5.18.6.3 1st bullet
   --  @req 5.18.6.3 2nd bullet, 5.18.6.4, 5.18.6.4 1st bullet
   --  @req 5.18.6.4 2nd bullet, 5.18.6.4.1, 5.18.6.4.1 1st bullet
   --  @req 5.18.6.4.1 2nd bullet, 5.18.6.5, 5.18.7.3, 5.18.7.3.1
   --  @req 5.18.7.3.1 1st bullet, 5.18.7.3.1 2nd bullet, 5.18.7.3.2, 5.18.7.4
   --  @req 5.18.7.4 1st bullet, 5.18.7.4 2nd bullet, 5.18.7.5, 5.18.9.2
   --  @req 5.18.9.2.1, 5.18.9.3, 5.18.10.2, 5.18.10.3, 5.18.10.4
   --  @req 5.18.10.4 1st bullet, 5.18.10.4 2nd bullet, 5.18.10.5
   --  @req 5.18.10.5 1st bullet, 5.18.10.5 2nd bullet, 5.18.10.6
   procedure Evaluate (T      : Origin_Table_T;
                       Train  : Train_Frame_T;
                       Now_Ms : Unsigned_64;
                       Ind    : out Indications_T;
                       Orders : out Orders_T;
                       Last   : Virtual_Limits_T := (others => <>))
     with Global => (In_Out => State);

   --  the feet of the virtual SBD
   --  curves for the next supervision (see the header)
   procedure Virtual_Feet (T     : Origin_Table_T;
                           Train : Train_Frame_T;
                           Feet  : out Virtual_Feet_T)
     with Global => State;

   --  5.18.8.3 to 5.18.8.5: the tunnel stopping area reported (State 0
   --  none, 1 active, 2 announced, as MSG_STATUS tunnel; Distance_M the
   --  distance from the estimated front end to its start when announced)
   type Tunnel_T is record
      State      : Natural range 0 .. 2 := 0;
      Distance_M : Natural range 0 .. 99_999 := 0;
   end record;

   --  @req 5.18.8.3, 5.18.8.3 a), 5.18.8.3 b), 5.18.8.4, 5.18.8.5
   --  @req 5.18.8.5 1st bullet, 5.18.8.5 2nd bullet
   procedure Tunnel_Indication (T      : Origin_Table_T;
                                Train  : Train_Frame_T;
                                Last   : Virtual_Limits_T;
                                Tunnel : out Tunnel_T)
     with Global => State;

   --  The information for an external function (3.12.1.5 b, 5.20,
   --  SUBSET-034)

   --  The kinds of information, SUBSET-034: 1 powerless section with
   --  pantograph to be lowered (2.4.2), 2 powerless section with main
   --  power switch to be switched off (2.4.7), 3 air tightness area
   --  (2.4.4), 4 regenerative, 5 eddy current for service braking, 6
   --  eddy current for emergency braking, 7 magnetic shoe brake
   --  inhibition area (2.3.4), 8 change of traction system (2.4.1), 9
   --  change of allowed current consumption (2.4.10), 10 station
   --  platform (2.4.6)
   Ext_Pantograph   : constant := 1;
   Ext_Main_Switch  : constant := 2;
   Ext_Air_Tight    : constant := 3;
   Ext_Regenerative : constant := 4;
   Ext_Eddy_Service : constant := 5;
   Ext_Eddy_Emergency : constant := 6;
   Ext_Magnetic_Shoe  : constant := 7;
   Ext_Traction     : constant := 8;
   Ext_Current      : constant := 9;
   Ext_Platform     : constant := 10;

   --  One item: its kind, the number of the condition (as on the DMI;
   --  a change of traction system 128 + its place, a change of allowed
   --  current consumption 160, a station platform 192 + its place), the
   --  remaining distance (cm, 5.20.1.2: positive in rear) from the train
   --  end concerned to the start (or the location of the change) and to
   --  the end, each when it is generated; Value, for a change of
   --  traction system M_VOLTAGE * 1024 + NID_CTRACTION, for a change of
   --  allowed current consumption M_CURRENT, for a station platform
   --  M_PLATFORM * 4 + Q_PLATFORM (the nominal height, the side
   --  relative to the sense of the track description, which is the
   --  train orientation's when the information was received); Phase, the
   --  start not reached (0), reached (1), the end passed by the train end
   --  of To_End (2), as kept over a reverse movement (A.3.5.1) where the
   --  distances follow the train
   Max_External : constant := 8;
   type External_Item_T is record
      Kind      : Natural range 0 .. 10 := 0;
      Id        : Natural range 0 .. 255 := 0;
      Has_Start : Boolean := False;
      To_Start  : Dist_T := 0;
      Has_End   : Boolean := False;
      To_End    : Dist_T := 0;
      Value     : Natural range 0 .. 65_535 := 0;
      Phase     : Natural range 0 .. 2 := 0;
   end record;
   type External_Array is array (1 .. Max_External) of External_Item_T;
   type External_T is record
      Count : Natural range 0 .. Max_External := 0;
      List  : External_Array;
   end record;

   --  5.20.2 to 5.20.6: the items generated now, the nearest first
   --  @req 3.12.1.5, 3.12.1.5 b), 5.20.1.2, 5.20.2.2, 5.20.2.3
   --  @req 5.20.2.3 1st bullet, 5.20.2.3 2nd bullet, 5.20.2.4, 5.20.2.5
   --  @req 5.20.2.8, 5.20.3.2, 5.20.3.3, 5.20.3.3 1st bullet
   --  @req 5.20.3.3 2nd bullet, 5.20.3.4, 5.20.3.5, 5.20.3.8, 5.20.4.2
   --  @req 5.20.4.3, 5.20.4.3 1st bullet, 5.20.4.3 2nd bullet, 5.20.4.4
   --  @req 5.20.4.5, 5.20.4.7, 5.20.5.3, 5.20.5.4, 5.20.5.4 1st bullet
   --  @req 5.20.5.4 2nd bullet, 5.20.5.5, 5.20.5.6, 5.20.5.8, 5.20.6.2
   --  @req 5.20.6.3, 5.20.6.3 1st bullet, 5.20.6.3 2nd bullet, 5.20.6.4
   --  @req 5.20.6.6, 5.20.7.2, 5.20.7.3, 5.20.7.4, 5.20.7.4 1st bullet
   --  @req 5.20.7.4 2nd bullet, 5.20.7.5, 5.20.7.7, 5.20.8.2, 5.20.8.3
   --  @req 5.20.8.4, 5.20.8.4 1st bullet, 5.20.8.4 2nd bullet
   --  @req 5.20.8.4 3rd bullet, 5.20.8.4 4th bullet, 5.20.8.5, 5.20.8.6
   --  @req 5.20.8.9
   procedure External (T     : Origin_Table_T;
                       Train : Train_Frame_T;
                       Info  : out External_T)
     with Global => State;

   --  3.13.2.3.4: the areas of lost braking along Ahead, frame
   --  positions; the Finish of an area is where the min safe front end
   --  is when the area ends: its end moved by the train Length for an
   --  inhibition (3.12.1.2.1, the min safe rear end), its end itself for
   --  a powerless section (3.12.1.2.1.3)
   --  @req 3.13.2.3.4.1, 3.12.1.2.1, 3.12.1.2.1.3
   procedure Inhibitions (T      : Origin_Table_T;
                          Ahead  : Sense_T;
                          Length : Length_T;
                          Areas  : out Inhibition_Areas_T)
     with Global => State;

end EVC_Track_Conditions;
