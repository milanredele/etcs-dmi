--  ETCS on-board (EVC)
--  The stored information kept over No Power: SUBSET-026 4.10 (the
--  column NP of its table: "to be revalidated", the data become
--  invalid; "unchanged") and 4.11 (their status when No Power is left).
--
--  What is kept (4.10, column NP):
--    - the train position, "to be revalidated" (EVC_Position.Keep: the
--      LRBG, the distance of the train from it, the confidence interval,
--      the train orientation);
--    - the ERTMS/ETCS level and the table of priority of the trackside
--      supported levels, "to be revalidated";
--    - the RBC contact information, "to be revalidated"
--      (EVC_Radio.RBC_Contact_T, written by EVC_Sessions);
--    - 3.5.6.2: the Radio Network type and GSM-R network identity
--      (EVC_Radio.Network);
--    - 3.17.2.9: the system version operated (EVC_System_Version; lost,
--      the highest supported one, 3.17.2.9.1);
--    - 3.18.2.7: the national values applicable (EVC_National_Values;
--      the set not yet applicable is deleted, 3.18.2.9);
--    - 3.15.9.5: the Virtual Balise Covers (EVC_VBC, the time left of
--      their periods and the room each takes, the driver's or
--      trackside's: EVC_VBC.VBC_Max of them);
--    - the EOLM information, "to be revalidated" (EVC_Loop.Keep: the
--      EOLM and its loop area, kept with the train position only);
--    - 4.11.1.4: the immediate or conditional level transition order
--      stored in SH, PS or SM and not evaluated when the power was lost
--      (EVC_Levels.Keep_Order), with its table of priority not yet
--      applicable ("unchanged"); the table of an announcement (its row
--      D in NP) is deleted with it by 5.10.2.10 b) (B10135, asked);
--    - the generic LS function marker, "unchanged" (EVC_LS_Display);
--  not kept: what 4.10 deletes in NP (Train Data, driver ID, train
--  running number, the MA and the track description, the radio system
--  used, the RBC/RIU system version, ...) or resets (the adhesion
--  factor, the track conditions: their defaults). Kept elsewhere, the
--  rows "unchanged" this unit does not hold: the accumulated
--  under/overestimation, the odometer's own counters (EVC_Ports, the
--  odometer port: accumulated since the odometer started, the on-board
--  takes their differences); the language used to display information
--  to the driver, the DMI's (the on-board has one language for its
--  texts); the ATO selector position, the ATO's (not on this on-board).
--
--  The store is written at the end of every cycle (Save, EVC_Core), so
--  that it holds the data of the last cycle before the power was lost,
--  and read at the power-up (Load, EVC_Core.Power_Up): a memory that
--  survives EVC_Core.Initialise; Erase is the empty store of a new
--  on-board (EVC_Core.Initialise). Over a loss of power it is kept by
--  the host, as an image of Image_Length bytes (Encode, Take): a header
--  (the magic "EVCK", the format version, a counter that grows with
--  every image taken, the length), the fields byte by byte, least
--  significant first (the same bytes on a big and a little endian
--  machine), and the CRC-32 of EVC_Config over all of it. The host keeps
--  two copies and gives both back before the power-up (Give): the valid
--  one with the newer counter is used (Choose), an image refused is as
--  none, the store then empty (the first power-up's statuses: nothing
--  kept, level and position unknown). The images taken go over the
--  copies in turn, the first over the copy not used (Take, Next_Copy),
--  numbered past both: a write cut leaves the copy in use whole. An
--  image of another format version is refused (there is no fleet of
--  older images to read).

with EVC_Bytes;   use EVC_Bytes;
with EVC_Levels;
with EVC_Loop;
with EVC_Modes;    use EVC_Modes;
with EVC_National_Values;
with EVC_Position;
with EVC_Radio;
with EVC_VBC;
with Interfaces;  use Interfaces;

--  @req 4.11.1.1, 4.11.1.3
package EVC_Retained
  with SPARK_Mode => On,
       Abstract_State => (State, Sequence),
       Initializes => (State, Sequence)
is

   --  @req 3.5.6.2
   type Kept_T is record
      --  something was saved since the store was erased
      Saved       : Boolean := False;
      Level_Known : Boolean := False;
      Level       : Level_T := L0;
      Table       : EVC_Levels.Priority_Table_T;
      --  4.11.1.4: the level transition order stored in SH, PS or SM and
      --  not evaluated when the power was lost
      --  @req 4.11.1.4
      Order       : EVC_Levels.Kept_Order_T;
      Position    : EVC_Position.Kept_Position_T;
      --  the RBC contact information (EVC_Radio.RBC_Contact_T: the
      --  type and its writer, EVC_Sessions, are EVC_Radio's); EVC_Core
      --  saves EVC_Radio.Contact here and restores it at the power-up
      RBC         : EVC_Radio.RBC_Contact_T;
      --  3.5.6.2: the Radio Network type and GSM-R
      --  network identity last received (EVC_Radio.Network)
      Network     : EVC_Radio.Network_T;
      --  3.17.2.9: the X of the system version operated
      Version_Known : Boolean := False;
      --  @req 3.17.2.9
      Operated_X    : Natural := 0;
      --  3.18.2.7: the national values applicable (the defaults when
      --  none was received)
      --  @req 3.18.2.7
      National      : EVC_National_Values.Set_T :=
        EVC_National_Values.Default_Set;
      --  3.15.9.5: the Virtual Balise Covers, applicable again
      --  @req 3.15.9.5
      VBC           : EVC_VBC.Kept_T;
      --  4.10 column NP, 4.11.1.1: the EOLM information, to be
      --  revalidated
      EOLM          : EVC_Loop.Kept_EOLM_T;
      --  4.10 column NP (unchanged): the generic LS function marker
      --  (4.4.19.1.4.1, EVC_LS_Display.Marker_Stored)
      --  @req 4.10.1.3 Table
      LS_Marker     : Boolean := False;
   end record;

   --  The empty store
   procedure Erase
     with Global => (Output => State),
          Post => not Saved;

   function Saved return Boolean
     with Global => State;

   procedure Save (K : Kept_T)
     with Global => (Output => State),
          Post => Saved = K.Saved;

   procedure Load (K : out Kept_T)
     with Global => (Input => State),
          Post => K.Saved = Saved;

   --  The image of the store

   Image_Version : constant := 2;
   --  the magic (4), the version (2), the counter (4), the length (2)
   Header_Length : constant := 12;
   --  the fields of Kept_T as Encode writes them: the covers 22 bytes
   --  each, the rest 824
   Body_Length   : constant := 824 + 22 * EVC_VBC.VBC_Max;
   Image_Length  : constant := Header_Length + Body_Length + 4;
   subtype Image_T is Byte_Array (1 .. Image_Length);

   --  K as an image numbered Counter
   procedure Encode (K : Kept_T; Counter : Unsigned_32; Image : out Image_T)
     with Global => null;

   --  The header and the CRC of an image hold: its length, the magic,
   --  the version, the length field and the CRC-32 over the rest
   function Valid (Bytes : Byte_Array) return Boolean
     with Global => null;

   --  The counter of an image
   function Counter_Of (Bytes : Byte_Array) return Unsigned_32
     with Global => null,
          Pre => Bytes'Length = Image_Length;

   --  K from an image; OK False when its header, its CRC or one of its
   --  fields does not hold (K is then not to be used)
   procedure Decode (Bytes : Byte_Array; K : in out Kept_T; OK : out Boolean)
     with Global => null,
          Post => (if OK then Valid (Bytes));

   --  Of two copies, which to use
   type Copy_T is (None, First, Second);

   --  The counter A is newer than B: by at most half of the counter's
   --  range ahead, so that the counter may wrap
   function Newer (A, B : Unsigned_32) return Boolean is
     (A - B in 1 .. 2**31 - 1);

   --  The valid copy with the newer counter, First when both are equal;
   --  None when neither is valid
   function Choose (A, B : Byte_Array) return Copy_T
     with Global => null,
          Post => (case Choose'Result is
                     when None   => not Valid (A) and then not Valid (B),
                     when First  => Valid (A),
                     when Second => Valid (B));

   subtype Slot_T is Copy_T range First .. Second;

   --  The copy the next image taken overwrites
   function Next_Copy return Slot_T
     with Global => Sequence;

   --  The image of the store, numbered one past the last image taken or
   --  given; Copy, the copy the host overwrites with it: the copies in
   --  turn, so that the other copy stays as it was
   procedure Take (Image : out Image_T; Copy : out Copy_T)
     with Global => (Input => State, In_Out => Sequence),
          Post => Copy = Next_Copy'Old and then Next_Copy /= Copy;

   --  The store from the copy Choose names; when it is refused, the
   --  other copy if valid; else the store empty (Used None). The counter
   --  continues past the newest copy with a right CRC given, refused or
   --  not, and the next image goes over the copy not used: a write cut
   --  leaves the copy in use whole
   procedure Give (A, B : Byte_Array; Used : out Copy_T)
     with Global => (Output => State, In_Out => Sequence),
          Post => (if Used = None then not Saved)
                  and then (if Used /= None then Next_Copy /= Used);

end EVC_Retained;
