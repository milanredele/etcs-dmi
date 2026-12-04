--  ETCS on-board (EVC)
--  The End Of Loop Marker (EOLM) information of SUBSET-026 3.4.5.1: the
--  EOLM of the last balise group that gave one, its loop area, and its
--  deletion once the loop antenna has left the area.
--
--  One EOLM at a time (3.4.5.1.4): a new one replaces the stored one.
--  Its loop area runs from the location reference of the group that
--  gave it to D_LOOP + L_LOOP further, along the sense of the group's
--  distances (3.4.5.1.5). Its two ends are location items of the
--  group's origin (EVC_Origins), relocated with it whenever a group
--  becomes the SOLR (3.6.4.2.5); Table 2a of 3.6.4.2.4 makes the start
--  a "max" item and the end a "min" item. The loop antenna is the one
--  of the configuration (EVC_Config.Loop_To_Front): its min and max
--  safe positions are those of the front end less its distance to the
--  front end (3.4.5.1.6).
--
--  Entry points in the cycle, in order:
--    Mark       EVC_Stored_Information.Evaluate: the origin of the
--               stored EOLM kept (reads State)
--    Take_EOLM  EVC_Core.Stored, after EVC_Stored_Information.Evaluate,
--               with the EOLM of a group accepted (4.8.3, 4.8.4) in the
--               cycle: writes State
--    Evaluate   EVC_Core.Stored, next: the deletion by the loop antenna
--               (3.4.5.1.6) and in the modes whose entry deletes the
--               EOLM (4.10.1.3: PS, SH): writes State
--  Clear at the start of the on-board (EVC_Core); over No Power, Keep
--  (EVC_Core.Modes.Save_Retained), Hold (EVC_Core.Power_Up) and
--  Revalidate (EVC_Core.Modes.Revalidate_Kept); the accessors are for
--  the reader of the loop messages (3.4.5.1.3, 3.4.5.2).

pragma Unevaluated_Use_Of_Old (Allow);

with ETCS_Variables;
with EVC_Balise_Groups;
with EVC_Distances; use EVC_Distances;
with EVC_Modes;
with EVC_Profiles;  use EVC_Profiles;
with EVC_Config;
with EVC_Location;
with EVC_Origins;
with EVC_Position;
with EVC_Odometry;

package EVC_Loop
  with SPARK_Mode => On,
       Abstract_State => State,
       Initializes => State
is

   --  The EOLM of a group (packet 134, 7.4.2.30): the loop identity in
   --  the country of the group (7.5.1.89), the key of the spread spectrum
   --  (Q_SSCODE), the loop's orientation against the group's (Q_LOOPDIR,
   --  3.4.5.1.3), and its loop area
   type EOLM_T is record
      NID_C     : ETCS_Variables.NID_C_T := 0;
      NID_LOOP  : ETCS_Variables.NID_LOOP_T := 0;
      Q_SSCODE  : ETCS_Variables.Q_SSCODE_T := 0;
      Q_LOOPDIR : ETCS_Variables.Q_LOOPDIR_T := 0;
      --  the location reference of the group, and D_LOOP + L_LOOP from
      --  it along Sense
      Start_At  : Location_T := (others => <>);
      End_At    : Location_T := (others => <>);
      Sense     : Sense_T := Plus;
      --  the orientation of the group, a direction on the axis
      Group_Dir : Direction_T := Unknown;
      --  the group and the order of its reception (EVC_Location.Anchor_T)
      Group     : EVC_Balise_Groups.Identity_T := (others => <>);
      Group_Seq : Natural := 0;
   end record;

   --  An EOLM is stored
   function Stored return Boolean
     with Global => State;

   --  The stored EOLM (the default one when none is)
   function Current return EOLM_T
     with Global => State;

   --  The key, the loop identity with its country and the loop's
   --  orientation of the stored EOLM
   function Key return ETCS_Variables.Q_SSCODE_T is (Current.Q_SSCODE)
     with Global => State;
   function NID_Loop return ETCS_Variables.NID_LOOP_T is (Current.NID_LOOP)
     with Global => State;
   function Country return ETCS_Variables.NID_C_T is (Current.NID_C)
     with Global => State;
   function Loop_Direction return ETCS_Variables.Q_LOOPDIR_T is
     (Current.Q_LOOPDIR)
     with Global => State;

   --  3.6.3.1.1 c), 3.6.2.3.1.2: the loop's orientation (its nominal
   --  direction) on the axis: the orientation of the EOLM's group, the
   --  opposite one with Q_LOOPDIR 0 (7.5.1.118); unknown with the group's
   function Loop_Orientation return Direction_T is
     (case Current.Group_Dir is
         when Unknown => Unknown,
         when Plus    =>
           (if ETCS_Variables."=" (Current.Q_LOOPDIR, 1) then Plus else Minus),
         when Minus   =>
           (if ETCS_Variables."=" (Current.Q_LOOPDIR, 1) then Minus else Plus))
     with Global => State;

   --  The min safe loop antenna position has passed the start of the
   --  loop area of the stored EOLM (3.4.5.1.6)
   function In_Area return Boolean
     with Global => State,
          Post => (if In_Area'Result then Stored);

   procedure Clear
     with Global => (Output => State),
          Post => not Stored and then not In_Area;

   --  3.4.5.1.4: E replaces the stored EOLM; its area not entered yet
   --  @req 3.4.5.1.4
   procedure Take_EOLM (E : EOLM_T)
     with Global => (Output => State),
          Post => Stored and then Current = E and then not In_Area;

   --  3.4.5.1.6: the EOLM deleted once the min safe loop antenna has
   --  passed the start of its area and the loop antenna is outside it
   --  (the min safe position past the end, the max safe one before the
   --  start, along the area); 4.10.1.3: deleted in PS and SH (their
   --  entry deletes it; 4.8.4 rejects the EOLM there); deleted when its
   --  origin is gone (its location cannot be evaluated)
   --  @req 3.4.5.1.6
   procedure Evaluate (Mode : EVC_Modes.Mode_T)
     with Global => (In_Out => State,
                     Input  => (EVC_Origins.State, EVC_Position.State,
                                EVC_Odometry.State, EVC_Config.State)),
          Post => (if Stored then Stored'Old and then Current = Current'Old);

   --  The origin the stored EOLM refers to (EVC_Stored_Information)
   procedure Mark (Marks : in out Origin_Marks_T)
     with Global => State;

   --  The EOLM kept over No Power (4.10 column NP: "to be revalidated";
   --  EVC_Retained holds it): the EOLM, the three location items of its
   --  origin, all referred to the kept train position's reference, and
   --  whether its area was entered
   type Kept_EOLM_T is record
      Known   : Boolean := False;
      E       : EOLM_T := (others => <>);
      Items   : EVC_Origins.Origin_T := (others => <>);
      Entered : Boolean := False;
   end record;

   --  The stored EOLM for EVC_Retained, Known only when the three items
   --  of its origin are referred to Ref, the reference of the train
   --  position kept (EVC_Position.Keep: the LRBG, or the SOLR). Decision:
   --  the EOLM is kept with the position only: its area's ends are
   --  location items, which survive No Power only as distances from the
   --  group the kept position is referred to
   procedure Keep (Ref : EVC_Location.Anchor_T; K : out Kept_EOLM_T)
     with Global => (Input => (State, EVC_Origins.State));

   --  At the power-up: no EOLM stored, the kept one held as invalid
   --  (4.11.1.1: invalid until the cold movement detection says)
   procedure Hold (K : Kept_EOLM_T)
     with Global => (Output => State),
          Post => not Stored and then not In_Area;

   --  4.11.1.1, 4.11.1.3: once the cold movement detection is known, the
   --  held EOLM stored again when No_Cold (no cold movement), its origin
   --  a new one at Ref (the kept reference restored as the SOLR,
   --  EVC_Position.Restore) with its items' distances; deleted ("unknown")
   --  otherwise; nothing held after
   --  @req 4.11.1.1
   procedure Revalidate (No_Cold : Boolean; Ref : EVC_Location.Anchor_T)
     with Global => (In_Out => (State, EVC_Origins.State));

end EVC_Loop;
