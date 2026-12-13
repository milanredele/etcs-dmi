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
--    - the language used to display information to the driver,
--      "unchanged": the on-board keeps it, the DMI's box having no store
--      (the user's decision of 2026-12-11; EVC_Core.Language, the last
--      MSG_DRIVER_DATA kind 10 the on-board took);
--  not kept: what 4.10 deletes in NP (Train Data, driver ID, train
--  running number, the MA and the track description, the radio system
--  used, the RBC/RIU system version, ...) or resets (the adhesion
--  factor, the track conditions: their defaults). Kept elsewhere, the
--  rows "unchanged" this unit does not hold: the accumulated
--  under/overestimation, the odometer's own counters (EVC_Ports, the
--  odometer port: accumulated since the odometer started, the on-board
--  takes their differences); the ATO selector position, the ATO's (not
--  on this on-board).
--
--  Besides 4.10: the mark of System Failure (Mark_Failure, from
--  EVC_Core.Enter_Failure when the mode becomes SF) or of Isolation
--  (Save with the mode IS, Mark_Isolation when a failed on-board is
--  isolated), one of the two at most (Mark_T), so that a reset of the
--  chip with the power on leaves neither mode (4.6.2: SF is left to NP
--  by [29] "NOT powered" or to IS by [1] only; 4.4.3.1.3: no transition
--  from IS); EVC_Core.Power_Up honours it at a reset and drops it after
--  a power-off (Start_T, the host's; for IS the user's decision), and
--  reads an image with a mark, as any at a reset, as after a cold
--  movement (4.11.1.3: nothing of it revalidated); the mark of a fault
--  memorised in Passive Shunting (Mark_Fault, 4.4.20.1.10), a mark of
--  the same component that holds no mode, so that such an image is
--  read so too and the fault is not kept; whether the position
--  and the level were valid when kept (4.11.1.1: only what No Power set
--  invalid is revalidated).
--
--  The store is written at the end of every cycle and at the power-up
--  (Save, EVC_Core), so that it holds the data of the last cycle before
--  the power was lost, and the host can write the power-up's image
--  before the first cycle; read at the power-up (Load,
--  EVC_Core.Power_Up): a memory that
--  survives EVC_Core.Initialise; Erase is the empty store of a new
--  on-board (EVC_Core.Initialise). Over a loss of power it is kept by
--  the host, as an image of Image_Length bytes (Encode, Take): a header
--  (the magic "EVCK", the format version, a counter that grows with
--  every image taken, the length), the fields byte by byte, least
--  significant first (the same bytes on a big and a little endian
--  machine), and the CRC-32 of EVC_Config over all of it. The host keeps
--  two copies and gives both back before the power-up (Give): the valid
--  one with the newer counter is used (Choose), an image refused is as
--  none, the store then empty: a store damaged, at a reset with the
--  power on as after the power was off, since a board's installation
--  writes Installation_Image into both copies
--  (EVC_Core.Power_Up_Damaged: System Failure once, the store left
--  holding an image with nothing kept and the mark, a new on-board at
--  the next power-up). The images taken go over the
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

   --  The language used to display information to the driver: the ISO
   --  639-1 code of MSG_DRIVER_DATA kind 10 (dmi_protocol.ads), its
   --  first letter in the low byte; No_Language before the driver
   --  selected one (the DMI shows its default, DMI 5.5.1.1)
   subtype Language_T is Unsigned_16;
   No_Language : constant Language_T := 0;

   --  Which start of the host this is: a power-up after the power was
   --  off, or a reset of the chip with the power on (a watchdog's
   --  expiry, any other reset); the host knows it (the chip's reset
   --  cause on the board, the PC on the bench)
   type Start_T is (Power_Was_Off, Reset_With_Power);

   --  The mark of a mode that a reset with the power on does not leave
   --  (4.6.2, PDF page 48: System Failure is left to NP by [29] "NOT
   --  powered" or to IS by [1]; 4.4.3.1.3: no transition from Isolation
   --  is specified, the table has no cell from IS): the on-board entered
   --  System Failure (4.4.5.1.1), or Isolation; held over a reset with
   --  the power on, cleared by a power-up after the power was off (for
   --  Isolation the user's decision of 2026-12-12, not a transition of
   --  the table). Fault_Mark: a safety critical fault memorised in
   --  Sleeping, Non Leading or Passive Shunting (4.4.6.1.6, 4.4.15.1.5,
   --  4.4.20.1.10: the mode goes on, the fault handled when it is left),
   --  not a mode held over a reset; from an image of Passive Shunting the
   --  order of 4.11.1.4 is still evaluated (PS is what was left to No
   --  Power); the fault is not kept over No Power (the user's decision of
   --  2026-12-13, Sleeping and Non Leading as Passive Shunting). An image
   --  with any mark is read at the power-up as after a cold movement
   --  (EVC_Core.Power_Up). One component of four values: the marks are
   --  never set together
   type Mark_T is (No_Mark, Failure_Mark, Isolation_Mark, Fault_Mark);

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
      --  4.10 column NP (unchanged): the language the driver selected
      --  @req 4.10.1.3 Table
      Language      : Language_T := No_Language;
      --  the mode SF or IS, held over a reset with the power on (Mark_T)
      --  @req 4.4.5.1.2
      Mark          : Mark_T := No_Mark;
      --  4.11.1.1: the train position and the level were valid when kept,
      --  so that No Power sets them invalid and "no cold movement" may
      --  make them valid again (the RBC contact's is RBC.Valid)
      --  @req 4.11.1.1
      Position_Valid : Boolean := False;
      Level_Valid    : Boolean := False;
   end record;

   --  The empty store
   procedure Erase
     with Global => (Output => State),
          Post => not Saved;

   function Saved return Boolean
     with Global => State;

   procedure Save (K : Kept_T)
     with Global => (Output => State),
          Post => Saved = K.Saved and then Mark = K.Mark;

   procedure Load (K : out Kept_T)
     with Global => (Input => State),
          Post => K.Saved = Saved and then K.Mark = Mark;

   --  The mark in the store
   function Mark return Mark_T
     with Global => State;

   --  The mark of System Failure, of Isolation in the store
   function Failure_Marked return Boolean is (Mark = Failure_Mark)
     with Global => State;
   function Isolation_Marked return Boolean is (Mark = Isolation_Mark)
     with Global => State;

   --  The on-board entered System Failure: the mark set, the rest of the
   --  store as the last cycle left it (Save is not called while failed)
   procedure Mark_Failure
     with Global => (In_Out => State),
          Post => Saved = Saved'Old and then Failure_Marked;

   --  A failed on-board entered Isolation (4.6.2 SF to IS by [1]): the
   --  mark of Isolation in place of System Failure's, the rest of the
   --  store as the last cycle left it
   procedure Mark_Isolation
     with Global => (In_Out => State),
          Post => Saved = Saved'Old and then Isolation_Marked;

   --  A safety critical fault memorised in Passive Shunting
   --  (4.4.20.1.10): the mark of it, the rest of the store as the last
   --  cycle left it
   procedure Mark_Fault
     with Global => (In_Out => State),
          Post => Saved = Saved'Old and then Mark = Fault_Mark;

   --  The image of the store

   Image_Version : constant := 5;
   --  the magic (4), the version (2), the counter (4), the length (2)
   Header_Length : constant := 12;
   --  the fields of Kept_T as Encode writes them: the covers 22 bytes
   --  each, the rest 829
   Body_Length   : constant := 829 + 22 * EVC_VBC.VBC_Max;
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

   --  The image a board's installation writes into both copies: the
   --  store empty (Kept_T's defaults: nothing saved, no mark), numbered
   --  0, valid by its CRC; with it in the store, no valid image at a
   --  start means a damaged store (Board_Executive), so an installed
   --  board never meets that case undamaged
   procedure Installation_Image (Image : out Image_T)
     with Global => null;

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
