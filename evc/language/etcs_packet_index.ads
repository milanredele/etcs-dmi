--  ETCS on-board (EVC)
--  The index of the packets of a telegram or a radio message.
--
--  A telegram (SUBSET-026 8.4.2) or a radio message (8.4.4) is kept as
--  its bits plus an index: for every packet its NID_PACKET, kind, first
--  bit and length. The bits stay where they are; a packet is decoded on
--  demand from them into its record, on the stack (doc/EVC-PLAN.md §2,
--  the memory model of the codec).
--
--  Scan reads the header of the next packet (7.3.3.2), checks that the
--  packet is complete, that a known packet decodes in exactly its
--  L_PACKET bits and that its variables hold values of 7.5, or of the
--  table chapter 6 gives the variable in the sender's version (by
--  ETCS_Catalogue.Check with the version), not spare ones (3.16.1.1.1:
--  the use of a spare value is not compliant), and
--  passes over it; an unknown packet is passed over by its L_PACKET
--  (7.3.3.4 leaves the reaction to the caller). Packet 0
--  of the track to train direction has no L_PACKET (7.3.3.5): its length
--  is what it decodes to. Packet 255 of that direction ends the string
--  (7.4.2.39), in every version (6.5.1.5.1: X = 1 lists no packet 255
--  but exempts it from the structure).
--
--  A packet is read by its layout in the system version of the sender
--  (6.5.1.5, 6.5.2.3: the packet lists and the tables that replace
--  those of chapter 7): a packet the version does not list is unknown;
--  one in a layout of an older version decodes in exactly its L_PACKET
--  bits by that layout and holds values of the tables of its version
--  (the Valid of the layout: a variable keeps the width of 4.0.0 with
--  another table, 6.5.1.5.27.4: M_LEVELTEXTDISPLAY 5 in packet 72 of
--  X = 1), or the message is inconsistent (3.16.1.1.1), as with a
--  spare value in the layout of 4.0.0.

pragma Unevaluated_Use_Of_Old (Allow);

with ETCS_Bits;      use ETCS_Bits;
with ETCS_Catalogue; use ETCS_Catalogue;
with ETCS_Variables; use ETCS_Variables;

package ETCS_Packet_Index
  with SPARK_Mode => On
is

   type Entry_T is record
      NID    : NID_PACKET_T := 0;
      Kind   : Packet_Kind_T := Unknown;
      --  Q_DIR of a track to train packet with the standard header, 0
      --  otherwise
      Q_DIR  : Q_DIR_T := 0;
      Offset : Bit_Count := 0;   -- its first bit in the string
      Length : Bit_Count := 0;   -- its bits
      --  its layout in the system version of the sender (ETCS_Catalogue
      --  .Layout): Current, read in the layout of 4.0.0 by the package of
      --  Kind; a layout of an older version, Kind then the packet of
      --  4.0.0 it is read as (Translated_Kind), Unknown while it is not
      --  translated, so that no reader of 4.0.0 takes it; Not_In_Version,
      --  Kind Unknown
      Layout : Layout_T := Current;
   end record;
   No_Entry : constant Entry_T := (others => <>);

   --  The packet of 4.0.0 that a packet received in the older layout L
   --  is read as once the on-board translates that layout (EVC_Air_Gap,
   --  SUBSET-026 6.6.3.2, 6.6.5.2): its reader finds it by this kind and
   --  decodes it by its layout; Unknown for a layout not translated. The
   --  one list of the translations built.
   function Translated_Kind (L : Layout_T) return Packet_Kind_T is
     (case L is
         when Track_P70_V2_0 => Track_P70,
         when Track_P45_V2_0 | Track_P245_V2_3 => Track_P45,
         --  Q_NETWORKTYPE incorporated by 6.6.3.2.3 [23]
         when Track_P45_V1_0 => Track_P45,
         when Track_P3_V1_0  => Track_P3,
         when Track_P27_V1_0 => Track_P27,
         when Track_P80_V1_0 => Track_P80,
         --  appended to the packet 3 of its message (6.6.3.2.3 [16])
         when Track_P203_V1_0 => Track_P3,
         when Track_P72_V2_0 => Track_P73,
         when Track_P76_V2_0 => Track_P74,
         when Track_P72_V1_0 => Track_P73,
         --  M_TRACTION by 6.6.3.2.3 [13]; the 239 read as a 39 ([19])
         when Track_P39_V1_0 | Track_P239_V1_0 => Track_P39,
         --  the Virtual Balise Cover marker (6.6.3.2.3 [15]: NID_PACKET
         --  0, Q_DIR and L_PACKET deleted): no reader decodes it,
         --  EVC_VBC.Covered reads its bits before the telegram is parsed
         when Track_P200_V1_0 => Track_P0,
         --  the track condition of 1.0 and 1.1 read as a packet 68
         --  (6.6.3.2.3 [17])
         when Track_P206_V1_0 => Track_P68,
         --  M_POSITION in 20 bits (6.6.3.2.3 [14])
         when Track_P79_V1_0 => Track_P79,
         --  the route suitability of 1.0 and 1.1: the packet 70 by
         --  6.6.3.2.3 [11], [12], the 207 read as a 70 ([18])
         when Track_P70_V1_0 | Track_P207_V1_0 => Track_P70,
         --  M_AXLELOAD as M_AXLELOADCAT (6.6.3.2.3 [4], [5])
         when Track_P51_V1_0 => Track_P51,
         --  NID_XUSER 13 and 39 as 102 with NID_NTC (6.6.3.2.3 [20]):
         --  data for applications outside ETCS, no reader
         when Track_P44_V1_0 => Track_P44,
         when others         => Unknown);

   type Scan_Result_T is
     (Scanned,       -- a packet: E describes it, R is after it
      End_Of_Data,   -- packet 255 (track to train) at E.Offset
      Truncated,     -- the header or the packet goes past the limit
      Bad_Length,    -- L_PACKET shorter than the header
      Undecodable,   -- a known packet that does not decode in L_PACKET
      --  a known packet, or one in an older layout, with a value its
      --  version does not define (3.16.1.1.1)
      Invalid_Value);

   --  The level coding of the text packets 73 and 74 before 4.0.0
   --  (6.5.1.5.27.4: 4 level 2 formerly level 3, 5 no level) from a
   --  Sender of the M_VERSION code Version: the balise telegrams and loop
   --  messages of 2.0 to 2.3 (6.5.2.3.10.1) and the messages of an RBC of
   --  2.0 to 2.3 (6.5.2.3.9.2); an RIU of 2.x keeps 7.5.1.66
   --  (6.5.2.3.11.1 names 6.5.1.5.27.3 and 27.5 only)
   function Old_Level_Coding (Version : Natural;
                              Sender  : Sender_T) return Boolean is
     (Version in 32 .. 35 and then Sender /= RIU);

   --  A packet in the layout of 4.0.0 from a Sender (7.3.3.10) of the
   --  M_VERSION code Version whose values the on-board translates from
   --  the tables chapter 6 gives in that version (EVC_Air_Gap): Scan
   --  judges it by those tables (ETCS_Catalogue.Check with the version),
   --  any other by the tables of 7.5, so that a value of an older version
   --  reaches no reader untranslated (as an untranslated layout, 3.17.3.5
   --  b)). A line is added with each translation
   function Values_Translated (Kind    : Packet_Kind_T;
                               Version : Natural;
                               Sender  : Sender_T) return Boolean is
     (case Kind is
         when Track_P73 | Track_P74 => Old_Level_Coding (Version, Sender),
         --  M_LEVELTR (6.5.1.5.27.5) by EVC_Air_Gap.Level_Tr_Of: X = 1
         --  and 2.0 to 2.3, from any sender (6.5.2.3.9.2, 6.5.2.3.10.1,
         --  6.5.2.3.11.1)
         when Track_P41 | Track_P46 => Version in 16 .. 35,
         --  what the on-board sends, read back from an RBC of 2.2 or 2.3
         --  (the layout of 4.0.0): M_LEVEL (6.5.2.3.9.2), V_TRAIN
         --  (6.5.2.3.8.2) and M_MODE (6.5.2.3.6.1) by EVC_Air_Gap.Encode_0
         --  and Encode_1
         when Train_P0 | Train_P1   => Version in 16 .. 35,
         --  the error report to an RBC or RIU of 1.0 to 2.1: M_ERROR
         --  (6.5.1.5.27.1, 6.5.2.3.5.1) by EVC_Air_Gap.Old_Error
         when Train_P4              => Version in 16 .. 33,
         --  M_TRACKCOND of X = 1 (6.5.1.5.31) by EVC_Air_Gap.Decode_68
         when Track_P68             => Version in 16 .. 17,
         --  NID_OPERATIONAL of X = 1 (6.5.1.5.34.3, an F at any digit) by
         --  EVC_Air_Gap.TRN_Of_X1 at EVC_Mission.Take_RBC_TRN
         when Track_P140            => Version in 16 .. 17,
         when others                => False);

   --  The version by whose tables Scan judges a packet of 4.0.0's layout:
   --  that of the sender where its values are translated, else 3.0 (48)
   function Judged_Version (Kind    : Packet_Kind_T;
                            Version : Natural;
                            Sender  : Sender_T) return Natural is
     (if Values_Translated (Kind, Version, Sender) then Version else 48);

   --  The packet at the reader in this direction, of a Sender of the
   --  M_VERSION code Version (7.5.1.79): a balise telegram by default
   --  @req 3.16.1.1.1
   procedure Scan (Direction : Direction_T;
                   Version   : Natural;
                   R         : in out Reader;
                   E         : out Entry_T;
                   Result    : out Scan_Result_T;
                   Sender    : Sender_T := Balise)
     with Post => E.Offset = Position (R)'Old
                  and then Limit (R) = Limit (R)'Old
                  and then
                  (if Result = End_Of_Data then E.Offset + 8 <= Limit (R))
                  and then
                  (if Result = Scanned
                   then not Failed (R)
                        and then E.Length > 0
                        and then E.Offset + E.Length = Position (R));

end ETCS_Packet_Index;
