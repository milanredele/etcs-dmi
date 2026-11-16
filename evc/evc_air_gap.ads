--  ETCS on-board (EVC)
--  The air gap data of the older system versions (SUBSET-026 6.6.3,
--  6.6.5): what a telegram or a radio message of system version X = 1
--  or X = 2 carries is used as if it had been elaborated by the current
--  chapters 7 and 8 (6.6.3.1.2, 6.6.5.1.2).
--
--  The language reads a packet by the layout its sender's version gives
--  it (ETCS_Catalogue.Layout). A packet in an older layout whose
--  translation is built carries in the index the kind of the packet of
--  the current version it becomes (ETCS_Packet_Index.Translated_Kind,
--  set by the scan) with its Layout still saying how its bits are laid
--  out; a reader finds it by that kind as it finds the packet of the
--  current version, and decodes it here (Decode_70 ...), which reads the
--  bits by the layout and returns the record of the current version.
--  Decision: the kind is set by the scan from a table of the language
--  rather than rewritten in the index after it, one assignment at the
--  end of ETCS_Packet_Index.Scan for telegrams and messages alike and
--  no loop over an index to prove; the table is the one list of the
--  translations built, read by Translated below.
--
--  A message that carries a packet in an older layout that is not
--  translated cannot be used in part: the whole message is rejected
--  (3.17.3.5 b), 3.16.1.1), by the units that receive it (Translated).
--  Decision: a packet of a translated layout holding a value its
--  version does not define is not taken by its reader (OK false): the
--  scan checks an older layout for its structure only, its values
--  being those of its own version's tables.
--
--  No state: functions of a layout and of the bits received.

with ETCS_Bits;
with ETCS_Catalogue;
with ETCS_Packet_Index;
with ETCS_Track_Packets.P45;
with ETCS_Track_Packets.P70;
with ETCS_Track_Packets.P70_V2_0;
with ETCS_Variables;

package EVC_Air_Gap
  with SPARK_Mode => On
is

   use type ETCS_Catalogue.Layout_T;
   use type ETCS_Catalogue.Packet_Kind_T;
   use type ETCS_Variables.M_AXLELOADCAT_T;
   use type ETCS_Variables.Q_NETWORKTYPE_T;

   --  Whether a packet received in the layout L reaches its readers as
   --  the packet of the current version: the current layout itself; an
   --  older layout when its translation is built
   function Translated (L : ETCS_Catalogue.Layout_T) return Boolean is
     (L = ETCS_Catalogue.Current
      or else ETCS_Packet_Index.Translated_Kind (L) /= ETCS_Catalogue.Unknown);

   --  6.6.3.2.3 [18]: the maximum axle load category of the line (the
   --  13 codes of 7.5.1.62, sorted in ascending order) as the categories
   --  it admits, the bits 0 to 12 of M_LINEAXLELOADCAT up to its own; 0
   --  (spare) for a spare code
   type Line_Categories_T is
     array (ETCS_Variables.M_AXLELOADCAT_T range 0 .. 12)
       of ETCS_Variables.M_LINEAXLELOADCAT_T;
   Line_Categories : constant Line_Categories_T :=
     (1, 3, 7, 15, 31, 63, 127, 255, 511, 1023, 2047, 4095, 8191);
   function Line_Of (C : ETCS_Variables.M_AXLELOADCAT_T)
                     return ETCS_Variables.M_LINEAXLELOADCAT_T
   is (if C <= 12 then Line_Categories (C) else 0);

   --  6.6.5.2.2: the packet 70 of the layout of X = 2 as the packet 70 of
   --  the current version, M_AXLELOADCAT by [18] of 6.6.3.2.3, the other
   --  variables as received
   --  @req 6.6.5.2.2
   function To_Current (O : ETCS_Track_Packets.P70_V2_0.Packet_T)
                        return ETCS_Track_Packets.P70.Packet_T;

   --  The packet 70 that R reads in the layout L of its index entry: the
   --  current layout as it is, that of X = 2 translated (To_Current); OK
   --  false for another layout and for a packet of X = 2 holding a value
   --  its version does not define
   procedure Decode_70 (R  : in out ETCS_Bits.Reader;
                        L  : ETCS_Catalogue.Layout_T;
                        P  : out ETCS_Track_Packets.P70.Packet_T;
                        OK : out Boolean);

   --  X = 2

   --  6.6.5.2.7: the Q_NETWORKTYPE that the packets 45 of X = 2 of a
   --  message take when it has no packet 245 of type 1 or 2
   No_245_Network_Type : constant ETCS_Variables.Q_NETWORKTYPE_T := 2;

   --  6.6.5.2.6: the packet 245 of 2.3 that R reads gives its type to the
   --  packets 45 of its message (T) when it is 1 or 2; T unchanged for a
   --  245 of type 0 (a packet 45 of its own, Decode_45) or not decoded.
   --  Each reader finds the 245 over its own message (the telegrams of
   --  the group, the radio message, the set of the transition buffer)
   --  before it decodes the 45
   procedure Network_Type_Of_245 (R : in out ETCS_Bits.Reader;
                                  T : in out ETCS_Variables.Q_NETWORKTYPE_T);

   --  The packet 45 that R reads in the layout L of its index entry: the
   --  current layout as it is; a packet 45 of X = 2 with the type T of
   --  the 245 of its message (No_245_Network_Type when it has none); a
   --  packet 245 of 2.3 of type 0 as a packet 45 of type 0, OK false for
   --  one of type 1 or 2 (its type is in the 45) and for another layout
   --  or a packet of X = 2 holding a value its version does not define
   --  @req 6.6.5.2.5, 6.6.5.2.6, 6.6.5.2.7
   procedure Decode_45 (R  : in out ETCS_Bits.Reader;
                        L  : ETCS_Catalogue.Layout_T;
                        T  : ETCS_Variables.Q_NETWORKTYPE_T;
                        P  : out ETCS_Track_Packets.P45.Packet_T;
                        OK : out Boolean);

end EVC_Air_Gap;
