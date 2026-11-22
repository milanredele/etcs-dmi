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
--  A packet of a translated layout holding a value its version does
--  not define makes its message inconsistent (3.16.1.1.1): the scan
--  judges an older layout by the tables of its version, so no reader
--  gets one; the OK false of a Decode for such a value is a defence.
--
--  No state: functions of a layout and of the bits received.

with ETCS_Bits;
with ETCS_Catalogue;
with ETCS_Packet_Index;
with ETCS_Track_Packets.P3;
with ETCS_Track_Packets.P3_V1_0;
with ETCS_Track_Packets.P27;
with ETCS_Track_Packets.P27_V1_0;
with ETCS_Track_Packets.P39;
with ETCS_Track_Packets.P41;
with ETCS_Track_Packets.P44;
with ETCS_Track_Packets.P46;
with ETCS_Track_Packets.P51;
with ETCS_Track_Packets.P68;
with ETCS_Track_Packets.P79;
with ETCS_Track_Packets.P45;
with ETCS_Track_Packets.P70;
with ETCS_Track_Packets.P80;
with ETCS_Track_Packets.P80_V1_0;
with ETCS_Track_Packets.P70_V2_0;
with ETCS_Track_Packets.P72_V1_0;
with ETCS_Track_Packets.P73;
with ETCS_Track_Packets.P74;
with ETCS_Train_Packets.P0;
with ETCS_Train_Packets.P1;
with ETCS_Train_Packets.P11;
with ETCS_Variables;
with EVC_National_Values;

--  @req 6.6.3.1.2, 6.6.3.2.3 Table, 6.6.5.1.2
package EVC_Air_Gap
  with SPARK_Mode => On
is

   use type ETCS_Catalogue.Layout_T;
   use type ETCS_Catalogue.Packet_Kind_T;
   use type ETCS_Variables.M_AXLELOADCAT_T;
   use type ETCS_Variables.Q_NETWORKTYPE_T;
   use type ETCS_Variables.M_MODE_T;
   use type ETCS_Variables.V_TRAIN_T;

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

   --  X = 1

   --  6.5.1.5.34.2: the special value of NID_MN of X = 1 (BCD 901999)
   X1_Special_MN : constant ETCS_Variables.NID_MN_T := 16#90_1999#;

   --  6.6.3.2.3 [23]: what the level transition orders (packets 41, 46)
   --  of the message of a packet 45 of X = 1 say of level 2: none read,
   --  the table of the last one including level 2 or not. Decision (the
   --  user, 2026-11-22): the message is evaluated as a whole, a table it
   --  brings is the applicable one, wherever it stands in the message and
   --  whatever its distance
   type Own_Table_T is (No_Order, With_Level_2, Without_Level_2);

   --  The order that R reads (a packet 41 when P41, else 46, decoded as
   --  Decode_41, Decode_46): what its table says of level 2 (No_Order
   --  when not decoded or holding a spare value) and its direction Q_DIR;
   --  the caller keeps the last one valid for the train's direction
   procedure Order_Level_2 (R     : in out ETCS_Bits.Reader;
                            P41   : Boolean;
                            Found : out Own_Table_T;
                            Q_DIR : out ETCS_Variables.Q_DIR_T);

   --  What the message of a packet 45 gives it: the type of its packet
   --  245 of 2.3 (6.6.5.2.6, No_245_Network_Type when none) and, for a
   --  packet 45 of X = 1, whether level 2 is in the applicable table of
   --  priority, or, no table applicable, the operated level (6.6.3.2.3
   --  [23])
   type Network_Context_T is record
      Type_245 : ETCS_Variables.Q_NETWORKTYPE_T := No_245_Network_Type;
      Level_2  : Boolean := False;
   end record;

   --  6.6.3.2.3 [23]: level 2 by the message's own table, else by
   --  In_Force (EVC_Levels.Level_2_Supported)
   function Level_2_Of (Own : Own_Table_T; In_Force : Boolean) return Boolean
   is (case Own is
          when No_Order        => In_Force,
          when With_Level_2    => True,
          when Without_Level_2 => False);

   --  6.6.3.2.3 [23]: Q_NETWORKTYPE 1 with the GSM-R network stored
   --  on-board, the order of a packet 45 of X = 1 as Order_Type gives it
   --  to EVC_Sessions.Take_Network_Order (beyond the 2 bits of the field)
   Type_1_Stored_MN : constant := 4;

   --  The Q_NETWORKTYPE that a packet 45 decoded by Decode_45 orders:
   --  Type_1_Stored_MN for type 1 without NID_MN (X = 1)
   function Order_Type (P : ETCS_Track_Packets.P45.Packet_T) return Natural
   is (if P.Q_NETWORKTYPE = 1 and then not P.Has_NID_MN
       then Type_1_Stored_MN else Natural (P.Q_NETWORKTYPE));

   --  The packet 45 that R reads in the layout L of its index entry: the
   --  current layout as it is; a packet 45 of X = 2 with the type C.Type_245
   --  of the 245 of its message (No_245_Network_Type when it has none); a
   --  packet 245 of 2.3 of type 0 as a packet 45 of type 0, OK false for
   --  one of type 1 or 2 (its type is in the 45); a packet 45 of X = 1 by
   --  6.6.3.2.3 [23]: NID_MN X1_Special_MN gives type 1 without NID_MN
   --  (the network stored on-board, Order_Type) when C.Level_2, else type
   --  0, another NID_MN type 2 with it; OK false for another layout or a
   --  packet of X = 1 or 2 holding a value its version does not define
   --  @req 6.6.5.2.5, 6.6.5.2.6, 6.6.5.2.7, 6.6.3.2.3 Table-footnote [23]
   procedure Decode_45 (R  : in out ETCS_Bits.Reader;
                        L  : ETCS_Catalogue.Layout_T;
                        C  : Network_Context_T;
                        P  : out ETCS_Track_Packets.P45.Packet_T;
                        OK : out Boolean);

   --  X = 1

   --  6.6.3.2.3 [1a], [1b], [2]: the packet 3 of the layout of X = 1
   --  (6.5.1.5.4) as the packet 3 of the current version, the variables
   --  it has as received. Q_NVLOCACC and V_NVLIMSUPERV, which X = 2
   --  introduced, at their defaults of A.3.2 (12 m, 100 km/h: [1a]; with
   --  X = 2 or 3 operated the values in use replace them, Kept_Of); the
   --  national values for braking curves, which it does not have, at
   --  zero, the values in use replacing them ([2]: a packet 203 is not
   --  translated, a message carrying one is rejected as a whole). Its
   --  countries: X = 1 lists the national areas as N_ITER, NID_C (k),
   --  without the first NID_C of 4.0.0; the first of the list becomes
   --  NID_C. Decision: a list of none (N_ITER 0, which the corpus holds)
   --  names no area the checks of 3.18.2.4 and 3.18.2.10 could judge;
   --  the set is taken for Country, the country of the balise group read
   --  last (the group that carries it).
   procedure To_Current (O       : ETCS_Track_Packets.P3_V1_0.Packet_T;
                         Country : ETCS_Variables.NID_C_T;
                         P       : out ETCS_Track_Packets.P3.Packet_T);

   --  6.6.3.2.3 [1b], [2]: what the set in use keeps of a set received in
   --  the layout L: nothing for the current layout; for that of X = 1
   --  the braking values ([2]) and, with X = 2 or 3 operated (not
   --  X1_Operated), Q_NVLOCACC and V_NVLIMSUPERV ([1b])
   --  @req 6.6.3.2.3 Table-footnote [1b], 6.6.3.2.3 Table-footnote [2]
   function Kept_Of (L : ETCS_Catalogue.Layout_T; X1_Operated : Boolean)
                     return EVC_National_Values.Kept_T
   is (if L = ETCS_Catalogue.Track_P3_V1_0
       then (Limits => not X1_Operated, Braking => True)
       else (others => False));

   --  The packet 3 that R reads in the layout L of its index entry: the
   --  current layout as it is, that of X = 1 translated (To_Current); OK
   --  false for another layout and for a packet of X = 1 holding a value
   --  its version does not define
   --  @req 6.6.3.2.3 Table-footnote [1a]
   procedure Decode_3 (R       : in out ETCS_Bits.Reader;
                       L       : ETCS_Catalogue.Layout_T;
                       Country : ETCS_Variables.NID_C_T;
                       P       : out ETCS_Track_Packets.P3.Packet_T;
                       OK      : out Boolean);

   --  X = 1, packet 27

   --  6.6.3.2.3 [3]: the specific SSP category NC_DIFF of X = 1 (the 14
   --  categories of 6.5.1.5.34, cant deficiency and "other specific"
   --  mixed) as the variables of 4.0.0: Q_DIFF 0 with the cant
   --  deficiency NC_CDDIFF (7.5.1.82.1), or an "other specific" NC_DIFF
   --  (7.5.1.83) whose Q_DIFF {1} gives (Other true). Defined false for
   --  the spare values 14 and 15. The columns of the table are the same
   --  with X = 1 and with X = 2 or 3 operated ("U [3]" in both)
   type Category_Of_T is record
      Defined   : Boolean := False;
      Other     : Boolean := False;
      NC_CDDIFF : ETCS_Variables.NC_CDDIFF_T := 0;
      NC_DIFF   : ETCS_Variables.NC_DIFF_T := 0;
   end record;
   type Category_Table_T is
     array (ETCS_Variables.NC_DIFF_T) of Category_Of_T;
   Category_Of : constant Category_Table_T :=
     (0  => (True, False, 9, 0),
      1  => (True, False, 0, 0),
      2  => (True, False, 1, 0),
      3  => (True, False, 2, 0),
      4  => (True, False, 3, 0),
      5  => (True, False, 4, 0),
      6  => (True, False, 5, 0),
      7  => (True, False, 7, 0),
      8  => (True, False, 10, 0),
      9  => (True, True, 0, 0),
      10 => (True, True, 0, 1),
      11 => (True, True, 0, 2),
      12 => (True, False, 8, 0),
      13 => (True, False, 6, 0),
      14 | 15 => (others => <>));

   --  The packet 27 of X = 1 as that of 4.0.0, for a train of the "Cant
   --  Deficiency" category Train_CD: each specific SSP by Category_Of;
   --  {1}: an "other specific" SSP of a part does not replace the "Cant
   --  Deficiency" SSP (Q_DIFF 2) when that part gives a "Cant Deficiency"
   --  SSP of a category lower than or equal to Train_CD, else it replaces
   --  it (Q_DIFF 1). Decision: "is received" is read per part of the
   --  profile (the list of the part's own N_ITER), the part being what
   --  the selection of 3.11.3.2.3 and 3.11.3.2.6 is made for. A spare
   --  NC_DIFF gives the cant deficiency NC_CDDIFF 0 (Undefined_27 tells)
   procedure To_Current (O        : ETCS_Track_Packets.P27_V1_0.Packet_T;
                         Train_CD : ETCS_Variables.NC_CDTRAIN_T;
                         P        : out ETCS_Track_Packets.P27.Packet_T);

   --  Whether the packet 27 of X = 1 holds an NC_DIFF that 6.5.1.5.34
   --  does not define, in the items its N_ITER counts
   function Undefined_27 (O : ETCS_Track_Packets.P27_V1_0.Packet_T)
                          return Boolean;

   --  The packet 27 that R reads in the layout L of its index entry: the
   --  current layout as it is, that of X = 1 translated (To_Current) for
   --  a train of the "Cant Deficiency" category Train_CD (the Train Data,
   --  3.11.3.3.2); OK false for another layout, for a packet of X = 1
   --  with an NC_DIFF its version does not define, and for one whose
   --  translation holds a value the tables of 4.0.0 do not define (the
   --  other variables have the tables of 4.0.0 in X = 1: 6.5.1.5 replaces
   --  only those of NC_DIFF and NC_TRAIN)
   --  @req 6.6.3.2.3 Table-footnote [3]
   procedure Decode_27 (R        : in out ETCS_Bits.Reader;
                        L        : ETCS_Catalogue.Layout_T;
                        Train_CD : ETCS_Variables.NC_CDTRAIN_T;
                        P        : out ETCS_Track_Packets.P27.Packet_T;
                        OK       : out Boolean);

   --  X = 1, packet 80

   --  6.6.3.2.3 [7]: the packet 80 of X = 1 (6.5.1.5.18, no Q_MAMODE) as
   --  that of 4.0.0, Q_MAMODE 1 in the profile and in each of its items
   function To_Current (O : ETCS_Track_Packets.P80_V1_0.Packet_T)
                        return ETCS_Track_Packets.P80.Packet_T;

   --  The packet 80 that R reads in the layout L of its index entry: the
   --  current layout as it is, that of X = 1 translated (To_Current); OK
   --  false for another layout and for a packet of X = 1 with an M_MAMODE
   --  its version does not define (6.5.1.5.28: 0 On Sight, 1 Shunting,
   --  2 and 3 spare); the other variables have the tables of 4.0.0
   --  (P80.Valid of the translation)
   --  @req 6.6.3.2.3 Table-footnote [7]
   procedure Decode_80 (R  : in out ETCS_Bits.Reader;
                        L  : ETCS_Catalogue.Layout_T;
                        P  : out ETCS_Track_Packets.P80.Packet_T;
                        OK : out Boolean);

   --  X = 1, packet 203

   --  6.6.3.2.3 [16]: the packet 203 of X = 1 (6.5.1.5.22) that R reads,
   --  as a packet 3 holding its national values for braking curves (the
   --  others at their initial values), which EVC_National_Values
   --  .Append_Braking appends to the set of the packet 3 of its message.
   --  OK false for a value its version does not define: chapter 6
   --  replaces the table of none of its variables (6.5.1.5.26 to .35),
   --  so they are judged by those of 4.0.0 (the generated Valid)
   --  @req 6.6.3.2.3 Table-footnote [16]
   procedure Decode_203 (R  : in out ETCS_Bits.Reader;
                         P  : out ETCS_Track_Packets.P3.Packet_T;
                         OK : out Boolean);

   --  X = 2, the text packets

   use type ETCS_Variables.M_LEVELTEXTDISPLAY_T;

   --  6.5.1.5.27.4: a code of M_LEVELTEXTDISPLAY in the coding before
   --  4.0.0, which 6.5.2.3.10.1 gives the balise telegrams of 2.0 to 2.3
   --  (0 .. 5; 6, 7 spare)
   function Old_Level_Text_Valid
     (C : ETCS_Variables.M_LEVELTEXTDISPLAY_T) return Boolean
   is (C <= 5);

   --  6.6.3.2.3 [22]: that code as the code of 7.5.1.66: 0 .. 3 the
   --  same, 4 (level 2, formerly level 3) 3, 5 (no level) 4
   --  @req 6.6.3.2.3 Table-footnote [22]
   function Level_Text_Of (C : ETCS_Variables.M_LEVELTEXTDISPLAY_T)
     return ETCS_Variables.M_LEVELTEXTDISPLAY_T
   is (case C is
          when 0 .. 3 => C,
          when 4      => 3,
          when others => 4)
     with Pre => Old_Level_Text_Valid (C);

   --  6.5.2.3.1.1.4: a code of M_MODETEXTDISPLAY that 2.0 and 2.1 define
   --  (3 and 5 spare there: no Automatic Driving, no Supervised
   --  Manoeuvre)
   function Old_Mode_Text_Valid
     (C : ETCS_Variables.M_MODETEXTDISPLAY_T) return Boolean
   is (C not in 3 | 5);

   --  The packet 73 that R reads in the layout L of its index entry: the
   --  current layout as it is, its levels in the coding before 4.0.0
   --  translated when Old_Coding (a telegram of X = 2, 6.5.2.3.10.1);
   --  the packet 72 of 2.0, 2.1 (6.5.2.3.1.1.2) as the packet 73 with its
   --  levels translated (6.6.5.2.3); the packet 72 of 1.0, 1.1 by
   --  To_Current with its levels by [22] (6.6.3.2.3); OK false for
   --  another layout and for a code its version does not define
   --  @req 6.6.5.2.3
   procedure Decode_73 (R          : in out ETCS_Bits.Reader;
                        L          : ETCS_Catalogue.Layout_T;
                        Old_Coding : Boolean;
                        P          : out ETCS_Track_Packets.P73.Packet_T;
                        OK         : out Boolean);

   --  The packet 74 the same way, the packet 76 of 2.0, 2.1
   --  (6.5.2.3.1.1.3) as the packet 74 (6.6.5.2.4)
   --  @req 6.6.5.2.4
   procedure Decode_74 (R          : in out ETCS_Bits.Reader;
                        L          : ETCS_Catalogue.Layout_T;
                        Old_Coding : Boolean;
                        P          : out ETCS_Track_Packets.P74.Packet_T;
                        OK         : out Boolean);

   --  X = 1, packet 72

   use type ETCS_Variables.NID_PACKET_T;
   use type ETCS_Variables.Q_TEXTCONFIRM_T;
   use type ETCS_Variables.Q_CONFTEXTDISPLAY_T;
   use type ETCS_Variables.Q_TEXTREPORT_T;

   --  6.6.3.2.3 [6]: the packet 72 of 1.0, 1.1 (6.5.1.5.15) as the packet
   --  73, the same in both columns of the table (by the layout received):
   --  NID_PACKET 73; Q_CONFTEXTDISPLAY and Q_TEXTREPORT, which the layout
   --  lacks, present and 0 where Q_TEXTCONFIRM is not 0 (7.4.2.23: the
   --  acknowledgement ends the display, no acknowledgement reported), so
   --  NID_TEXTMESSAGE, NID_C and NID_RBC are absent (0); every other
   --  variable as received, the levels still in the coding of
   --  6.5.1.5.27.4, which Decode_73 translates by [22] for this layout
   --  whatever the sender
   --  @req 6.6.3.2.3 Table-footnote [6]
   procedure To_Current (O : ETCS_Track_Packets.P72_V1_0.Packet_T;
                         P : out ETCS_Track_Packets.P73.Packet_T)
     with Post => P.NID_PACKET = 73
                  and then P.Has_Q_CONFTEXTDISPLAY = (O.Q_TEXTCONFIRM /= 0)
                  and then P.Q_CONFTEXTDISPLAY = 0
                  and then P.Q_TEXTREPORT = 0
                  and then not P.Has_NID_TEXTMESSAGE
                  and then P.M_LEVELTEXTDISPLAY = O.M_LEVELTEXTDISPLAY
                  and then P.M_LEVELTEXTDISPLAY_2 = O.M_LEVELTEXTDISPLAY_2;

   --  the older versions, M_LEVELTR

   use type ETCS_Variables.M_LEVELTR_T;

   --  6.6.3.2.3 [21], by analogy for X = 2 (6.6.5.2.1): a code of
   --  M_LEVELTR in the table of 6.5.1.5.27.5 (1.0 to 2.3, 6.5.2.3.9.2,
   --  6.5.2.3.10.1, 6.5.2.3.11.1) as the code of 7.5.1.67: 0 .. 3 the
   --  same, 4 (level 2, formerly level 3) 3; a spare code (5 .. 7) kept,
   --  for the packet's Valid to refuse
   --  @req 6.6.3.2.3 Table-footnote [21]
   function Level_Tr_Of (C : ETCS_Variables.M_LEVELTR_T)
     return ETCS_Variables.M_LEVELTR_T
   is (if C = 4 then 3 else C);

   --  The packet 41 that R reads, every M_LEVELTR of its table of
   --  priority by Level_Tr_Of. Decision: [21] is applied whatever the
   --  version of the sender, which is not known at every site (a radio
   --  message's version stays with its session): the code 4 is spare in
   --  7.5.1.67, so ETCS_Packet_Index.Scan lets it reach a reader only
   --  from a sender of 1.0 to 2.3, judged by that version's table
   --  (Values_Translated); 0 .. 3 mean the same in both tables. Above_3:
   --  the code 4 comes before any code 3 in the table as received, the
   --  origin of a level 2 that 6.6.3.4.5 {1} reports to an RBC of 1.0 to
   --  2.3 (EVC_Levels.Priority_Table_T)
   --  @req 6.6.5.2.1
   procedure Decode_41 (R       : in out ETCS_Bits.Reader;
                        P       : out ETCS_Track_Packets.P41.Packet_T;
                        Above_3 : out Boolean;
                        OK      : out Boolean)
     with Post => P.M_LEVELTR /= 4
                  and then (for all I in P.M_LEVELTR_List'Range =>
                              P.M_LEVELTR_List (I).M_LEVELTR /= 4);

   --  The packet 46 the same way (6.6.5.2.1)
   procedure Decode_46 (R  : in out ETCS_Bits.Reader;
                        P       : out ETCS_Track_Packets.P46.Packet_T;
                        Above_3 : out Boolean;
                        OK      : out Boolean)
     with Post => P.M_LEVELTR /= 4
                  and then (for all I in P.M_LEVELTR_List'Range =>
                              P.M_LEVELTR_List (I).M_LEVELTR /= 4);

   --  to an RBC of X = 1, packets 0 and 1

   --  What is sent to an RBC or RIU of an older version is elaborated
   --  as for one of 3.0, then translated by the table of its version
   --  (6.6.3.4.4, 6.6.5.3.6, 6.6.5.4.5, 6.6.5.5.5, 6.6.5.6.2). Version
   --  is the M_VERSION code of the session (Known: agreed by message
   --  32); before it is known, and for 3.0, the packet goes as it is
   --  (the message 155, sent before, carries none).

   --  The versions whose packets 0 and 1 have M_MODE in 4 bits: 1.0,
   --  1.1, 2.0, 2.1 (6.6.3.4.5 [1], 6.6.5.3.7 [1], 6.6.5.4.6 [1])
   function Four_Bit_Mode (Version : ETCS_Variables.M_VERSION_T)
     return Boolean is (Version in 16 | 17 | 32 | 33);

   --  Whether the mode M has a code in the tables [1a] of 6.6.3.4.5 and
   --  6.6.5.3.7, which stop at 16. Decision: Supervised Manoeuvre (17)
   --  is not reported to an RBC of 1.0 .. 2.1 (its session ends after
   --  the session established report, 6.6.3.4.1.3, 6.6.5.4.3), and a
   --  value a table does not define is not sent (the packet fails)
   function Mode_Sendable (M : ETCS_Variables.M_MODE_T) return Boolean is
     (M <= ETCS_Variables.M_MODE_Automatic_Driving);

   --  M_MODE in 4 bits, [1a]: to X = 1 (6.6.3.4.5) Passive Shunting (15)
   --  as Shunting (3); to 2.0, 2.1 (6.6.5.3.7) 15 kept; Automatic
   --  Driving (16) as Full Supervision (0) to both; the others unchanged
   --  @req 6.6.3.4.5 Table-footnote [1a], 6.6.5.3.7 Table-footnote [1a]
   function Old_Mode (M       : ETCS_Variables.M_MODE_T;
                      Version : ETCS_Variables.M_VERSION_T)
     return ETCS_Variables.M_MODE_V1_0_T
   is (if M = ETCS_Variables.M_MODE_Passive_Shunting
       then (if Version in 16 | 17
             then ETCS_Variables.M_MODE_V1_0_Shunting
             else ETCS_Variables.M_MODE_V1_0_Passive_Shunting)
       elsif M <= ETCS_Variables.M_MODE_Reversing
       then ETCS_Variables.M_MODE_V1_0_T (M)
       else ETCS_Variables.M_MODE_V1_0_Full_Supervision)
     with Pre => Mode_Sendable (M);

   --  V_TRAIN, [1c] of 6.6.3.4.5 (by analogy [1c] of 6.6.5.3.7, [1b] of
   --  6.6.5.5.6): the standstill (127) sent as 0 km/h to 1.0 .. 2.2
   --  @req 6.6.3.4.5 Table-footnote [1c], 6.6.5.3.7 Table-footnote [1c]
   --  @req 6.6.5.5.6 Table-footnote [1b]
   function Old_Speed (V       : ETCS_Variables.V_TRAIN_T;
                       Version : ETCS_Variables.M_VERSION_T)
     return ETCS_Variables.V_TRAIN_T
   is (if V = ETCS_Variables.V_TRAIN_Standstill
         and then Version in 16 | 17 | 32 .. 34
       then 0
       else V);

   --  Packet 0 to a session of the M_VERSION code Version: by the layout
   --  of 1.0 .. 2.1 with its mode and speed translated, by that of 3.0
   --  with the speed translated for 2.2, unchanged for 2.3 and 3.0.
   --  M_LEVEL by [1b] to 1.0 .. 2.3: the level 2 as 4 when the stored
   --  table of priority was ordered with M_LEVELTR 4 above 3 ({1}, read
   --  from EVC_Levels.Table), else as 3. OK false when the writer fails or
   --  the mode has no code in the version (Mode_Sendable)
   --  @req 6.6.3.4.4, 6.6.3.4.5 Table, 6.6.3.4.5 Table-footnote [1]
   --  @req 6.6.3.4.5 Table-footnote [1b], 6.6.5.3.6, 6.6.5.3.7 Table
   --  @req 6.6.5.3.7 Table-footnote [1], 6.6.5.3.7 Table-footnote [1b]
   --  @req 6.6.5.4.5, 6.6.5.4.6 Table, 6.6.5.4.6 Table-footnote [1]
   --  @req 6.6.5.5.5, 6.6.5.5.6 Table, 6.6.5.5.6 Table-footnote [1]
   --  @req 6.6.5.5.6 Table-footnote [1a], 6.6.5.6.2, 6.6.5.6.3 Table
   --  @req 6.6.5.6.3 Table-footnote [1], 6.6.5.6.3 Table-footnote [1a]
   procedure Encode_0 (P       : ETCS_Train_Packets.P0.Packet_T;
                       Known   : Boolean;
                       Version : ETCS_Variables.M_VERSION_T;
                       W       : in out ETCS_Bits.Writer;
                       OK      : out Boolean)
     with Post => (if OK then not ETCS_Bits.Failed (W));

   --  Packet 1 the same way
   procedure Encode_1 (P       : ETCS_Train_Packets.P1.Packet_T;
                       Known   : Boolean;
                       Version : ETCS_Variables.M_VERSION_T;
                       W       : in out ETCS_Bits.Writer;
                       OK      : out Boolean)
     with Post => (if OK then not ETCS_Bits.Failed (W));

   --  to an RBC of X = 1, packet 11

   use type ETCS_Variables.NC_TRAIN_T;

   --  The versions whose packet 11 has the layout of X = 1: 1.0, 1.1
   --  (6.6.3.4.5 [3]; the rows 12911 of 6.6.5.3.6 .. 6.6.5.6.2: U)
   function Old_Train_Data (Version : ETCS_Variables.M_VERSION_T)
     return Boolean is (Version in 16 | 17);

   --  The bit of NC_TRAIN of X = 1 (6.5.1.5.34.1) for the cant deficiency
   --  category CD of 4.0.0 (7.5.1.82.2), [3b]: 80 .. 180 mm (0 .. 5) the
   --  bits 1 .. 6, 210 mm (6) bit 13, 225 mm (7) bit 7, 245 mm (8) bit
   --  12, 275 mm (9) bit 0, 300 mm (10) bit 8; a spare one none
   function CD_Bit (CD : ETCS_Variables.NC_CDTRAIN_T)
     return ETCS_Variables.NC_TRAIN_T
   is (case CD is
          when 0 => 2#10#,
          when 1 => 2#100#,
          when 2 => 2#1000#,
          when 3 => 2#1_0000#,
          when 4 => 2#10_0000#,
          when 5 => 2#100_0000#,
          when 6 => 2#10_0000_0000_0000#,
          when 7 => 2#1000_0000#,
          when 8 => 2#1_0000_0000_0000#,
          when 9 => 2#1#,
          when 10 => 2#1_0000_0000#,
          when others => 0);

   --  NC_TRAIN to an RBC of X = 1, [3b]: the bit of the cant deficiency
   --  category CD, and of the other international categories Other
   --  (7.5.1.84) the freight train braked in P, in G and the passenger
   --  train (bits 0, 1, 2) as the bits 9, 10, 11; its spare bits none
   --  ("Other values": no bit set)
   --  @req 6.6.3.4.5 Table-footnote [3b]
   function Old_Categories (CD    : ETCS_Variables.NC_CDTRAIN_T;
                            Other : ETCS_Variables.NC_TRAIN_T)
     return ETCS_Variables.NC_TRAIN_T
   is (CD_Bit (CD) + (Other mod 8) * 2#10_0000_0000#);

   --  Whether the axle load category C has a value in the table [3d]
   --  (0 .. 12 of 7.5.1.62). Decision: a spare category is not
   --  sent (a value the older table does not define is not sent: the
   --  packet fails)
   function Axle_Sendable (C : ETCS_Variables.M_AXLELOADCAT_T)
     return Boolean is (C <= 12);

   --  M_AXLELOAD of X = 1 (6.5.1.5.27, 0.5 t) for the axle load category
   --  C, [3d]: A 16 t, HS17 17 t, B1 and B2 18 t, C2 .. C4 20 t, D2 ..
   --  D4XL 22.5 t, the two E categories (11, 12) 25 t
   --  @req 6.6.3.4.5 Table-footnote [3d]
   function Old_Axle_Load (C : ETCS_Variables.M_AXLELOADCAT_T)
     return ETCS_Variables.M_AXLELOAD_T
   is (case C is
          when 0 => 32,
          when 1 => 34,
          when 2 | 3 => 36,
          when 4 .. 6 => 40,
          when 7 .. 10 => 45,
          when others => 50)
     with Pre => Axle_Sendable (C);

   --  Packet 11 to a session of the M_VERSION code Version: to 1.0 and
   --  1.1 by the layout of X = 1 (6.6.3.4.5 [3]): NID_OPERATIONAL the
   --  train running number TRN ([3a]: the caller gives FFFF FFFF,
   --  "Unknown" in 6.5.1.5.34.3, when none is stored), NC_TRAIN by
   --  Old_Categories ([3b]), M_LOADINGGAUGE 0 ([3c]), M_AXLELOAD by
   --  Old_Axle_Load ([3d]), no traction system ([3e]), N_AXLE not in
   --  that layout, the rest copied; to 2.0 .. 3.0, and while the version
   --  is not known, as it is. OK false when the writer fails or the axle
   --  load category has no value in [3d] (Axle_Sendable)
   --  @req 6.6.3.4.5 Table-footnote [3], 6.6.3.4.5 Table-footnote [3a]
   --  @req 6.6.3.4.5 Table-footnote [3c], 6.6.3.4.5 Table-footnote [3e]
   procedure Encode_11 (P       : ETCS_Train_Packets.P11.Packet_T;
                        Known   : Boolean;
                        Version : ETCS_Variables.M_VERSION_T;
                        TRN     : ETCS_Variables.NID_OPERATIONAL_T;
                        W       : in out ETCS_Bits.Writer;
                        OK      : out Boolean)
     with Post => (if OK then not ETCS_Bits.Failed (W));

   --  X = 1, packets 39 and 239

   --  The traction system of 4.0.0 that a value of M_TRACTION of X = 1
   --  (6.5.1.5.33) is read as; Listed false for a value the table of
   --  6.6.3.2.3 [13] does not list (none of them is spare: every value
   --  is valid in the layout, the packet is ignored)
   type Traction_Of_T is record
      Listed        : Boolean := False;
      M_VOLTAGE     : ETCS_Variables.M_VOLTAGE_T := 0;
      NID_CTRACTION : ETCS_Variables.NID_CTRACTION_T := 0;
   end record;

   --  The table of 6.6.3.2.3 [13], cell by cell from its page (60 of
   --  SUBSET-026-6): M_TRACTION 0 is M_VOLTAGE 0 with no NID_CTRACTION
   type Traction_Table_T is
     array (ETCS_Variables.M_TRACTION_T) of Traction_Of_T;
   Traction_Table : constant Traction_Table_T :=
     (0  => (True, 0, 0),
      1  => (True, 3, 10),
      2  => (True, 1, 12),
      3  => (True, 1, 13),
      5  => (True, 4, 14),
      6  => (True, 4, 1),
      7  => (True, 1, 2),
      8  => (True, 1, 3),
      11 => (True, 2, 19),
      12 => (True, 2, 20),
      13 => (True, 2, 21),
      15 => (True, 2, 22),
      26 => (True, 1, 11),
      31 => (True, 1, 18),
      32 => (True, 3, 15),
      33 => (True, 3, 16),
      34 => (True, 1, 17),
      41 => (True, 2, 4),
      42 => (True, 2, 5),
      43 => (True, 2, 6),
      44 => (True, 2, 7),
      45 => (True, 2, 8),
      46 => (True, 2, 9),
      others => (others => <>));

   --  The packet 39 that R reads in the layout L of its index entry: the
   --  current layout as it is; that of X = 1 with M_VOLTAGE and
   --  NID_CTRACTION by Traction_Table, OK false (the packet ignored, the
   --  rest of its message used) for an M_TRACTION the table does not
   --  list or when With_239, a packet 239 of X = 1 being in the same
   --  message ([13]); a packet 239 of X = 1 as a packet 39 ([19], the
   --  same variables); OK false for another layout. The values: the
   --  tables of M_VOLTAGE and NID_CTRACTION are those of 4.0.0 (P39.Valid
   --  of the result)
   --  @req 6.6.3.2.3 Table-footnote [13], 6.6.3.2.3 Table-footnote [19]
   procedure Decode_39 (R        : in out ETCS_Bits.Reader;
                        L        : ETCS_Catalogue.Layout_T;
                        With_239 : Boolean;
                        P        : out ETCS_Track_Packets.P39.Packet_T;
                        OK       : out Boolean);

   --  to an older RBC, packet 4

   --  Whether the error E is reported by packet 4 to a session of the
   --  M_VERSION code Version (Known False: not yet known, as to 3.0): to
   --  1.0 and 1.1 not the codes 7 .. 10 (6.6.3.4.5 [2]), to 2.0 and 2.1
   --  not 9, 10 (6.6.5.3.7 [3], 6.6.5.4.6 [2]): "the packet shall be
   --  deleted", decision: the packet alone, the message 136 that carries
   --  it is sent without it (its position report stays due); to 2.2 ..
   --  3.0 every code (6.6.5.5.6, 6.6.5.6.3: U)
   --  @req 6.6.3.4.5 Table-footnote [2], 6.6.5.3.7 Table-footnote [3]
   --  @req 6.6.5.4.6 Table-footnote [2]
   function Error_Sendable (E       : ETCS_Variables.M_ERROR_T;
                            Known   : Boolean;
                            Version : ETCS_Variables.M_VERSION_T)
     return Boolean is
     (not Known
      or else (if Version in 16 | 17 then E in 0 .. 6
               elsif Version in 32 | 33 then E in 0 .. 8
               else True));

   --  M_ERROR E to that session: to 1.0 and 1.1 the safety critical
   --  fault (6) as 7, its code in the table of X = 1 (6.6.3.4.5 [2],
   --  6.5.1.5.27.1, where 6 is the non safety critical failure); the
   --  others, and to the other versions, unchanged
   function Old_Error (E       : ETCS_Variables.M_ERROR_T;
                       Known   : Boolean;
                       Version : ETCS_Variables.M_VERSION_T)
     return ETCS_Variables.M_ERROR_T is
     (if Known and then Version in 16 | 17 and then E in 6 then 7 else E)
     with Pre => Error_Sendable (E, Known, Version);

   --  to an older RBC, message 147

   --  Q_EMERGENCYSTOP Q (7.5.1.107) of the acknowledgement 147 to a
   --  session of the M_VERSION code Version (Known False: not yet known,
   --  as to 3.0): to 1.0 and 1.1 by the table of 6.6.3.4.5 [5], in the
   --  values of X = 1 (6.5.1.5.34.4: 0 accepted, 1 rejected, 2 not
   --  relevant): both acceptances (0 with, 1 without an update of the
   --  EOA/LOA, 3.10.2.2 b)) as 0, the unconditional stop (2) as 2, the
   --  rejection (3, 3.10.2.2 a)) as 1; to 2.0 .. 3.0 unchanged
   --  (6.6.5.3.7 .. 6.6.5.6.3: U)
   --  @req 6.6.3.4.5 Table-footnote [5]
   function Old_Stop (Q       : ETCS_Variables.Q_EMERGENCYSTOP_T;
                      Known   : Boolean;
                      Version : ETCS_Variables.M_VERSION_T)
     return ETCS_Variables.Q_EMERGENCYSTOP_T is
     (if not Known or else Version not in 16 | 17 then Q
      elsif Q in 0 | 1 then 0
      elsif Q in 2 then 2
      else 1)
     with Post => (if Known and then Version in 16 | 17
                   then Old_Stop'Result in 0 .. 2);

   --  X = 1, packets 206 and 68

   --  The packet 68 that R reads in the layout L of its index entry, X1
   --  when its sender is of X = 1 (the layout of the packet 68 is that of
   --  4.0.0 in every version: no table of 6.5.1.5 replaces it): from
   --  another sender as it is; from a sender of X = 1, OK false (the
   --  packet ignored, the rest of its message used) when With_206, a
   --  packet 206 of X = 1 being in the same message ([9]), else
   --  M_TRACKCOND 1 and 2 (non stopping area, bridge and other reasons,
   --  6.5.1.5.31) set to 0 in the first element and in each element of
   --  the iteration ([8]); a packet 206 of X = 1 as a packet 68 ([17]:
   --  M_TRACKCONDBC, 6.5.1.5.32, has the table of M_TRACKCOND in 4.0.0);
   --  OK false for another layout. The values: Scan judged those of a
   --  sender of X = 1 by the tables of its version
   --  (ETCS_Packet_Index.Values_Translated), the 206 by P68.Valid here
   --  @req 6.6.3.2.3 Table-footnote [8], 6.6.3.2.3 Table-footnote [9]
   --  @req 6.6.3.2.3 Table-footnote [17]
   procedure Decode_68 (R        : in out ETCS_Bits.Reader;
                        L        : ETCS_Catalogue.Layout_T;
                        X1       : Boolean;
                        With_206 : Boolean;
                        P        : out ETCS_Track_Packets.P68.Packet_T;
                        OK       : out Boolean);

   --  X = 1, packet 79

   --  M_POSITION C of X = 1 (20 bits, 6.5.1.5.30) in the field of 4.0.0
   --  (24 bits, 7.5.1.76): 1048575, "no more geographical position
   --  calculation after this reference", as 16777215, the same special
   --  value of 4.0.0 ([14]); every other value unchanged
   function Position_Of (C : ETCS_Variables.M_POSITION_V1_0_T)
     return ETCS_Variables.M_POSITION_T is
     (if ETCS_Variables."="
           (C, ETCS_Variables.M_POSITION_V1_0_No_More_Geographical_Position)
      then ETCS_Variables.M_POSITION_No_More_Geographical_Position
      else ETCS_Variables.M_POSITION_T (C));

   --  The packet 79 that R reads in the layout L of its index entry: the
   --  current layout as it is; that of X = 1 (6.5.1.5.17, the variables
   --  of 4.0.0 with M_POSITION in 20 bits) with each M_POSITION by
   --  Position_Of ([14]); OK false for another layout. The values: the
   --  scan judged them by the tables of X = 1, and every value of
   --  6.5.1.5.30 is one of 7.5.1.76 after Position_Of
   --  @req 6.6.3.2.3 Table-footnote [14]
   procedure Decode_79 (R  : in out ETCS_Bits.Reader;
                        L  : ETCS_Catalogue.Layout_T;
                        P  : out ETCS_Track_Packets.P79.Packet_T;
                        OK : out Boolean);

   --  X = 1, packets 70 and 207

   --  Whether L is a layout of the route suitability of X = 1 that
   --  Decode_70_X1 reads (6.5.1.5.14, 6.5.1.5.24)
   function Suitability_X1 (L : ETCS_Catalogue.Layout_T) return Boolean is
     (L = ETCS_Catalogue.Track_P70_V1_0
      or else L = ETCS_Catalogue.Track_P207_V1_0);

   --  The packet 70 that R reads in the layout L of X = 1 of its index
   --  entry. A packet 70 of X = 1 (6.5.1.5.14: an axle load or a
   --  traction system by element) is rejected (the action R of
   --  6.6.3.2.3 b): OK false, its data not used, the rest of its message
   --  used; no clause asks to tell the driver or the RBC) when With_207,
   --  a packet 207 of X = 1 being in the same message, and otherwise but
   --  for two exceptions: Q_TRACKINIT 1 taken as it is ([11]); its
   --  elements of the traction system whose M_TRACTION the table of [13]
   --  lists, taken with M_VOLTAGE and NID_CTRACTION by Traction_Table
   --  ([12]), the others (the axle loads, a traction system [13] does not
   --  list) left out, their distances added to the next element taken;
   --  OK false when none is taken. Decision: a traction element [13] does
   --  not list is "other route suitability information" left out, as
   --  [13] ignores the packet 39 that carries one; OK false (a defence)
   --  when a distance so added exceeds D_SUITABILITY. A packet 207 of
   --  X = 1 (6.5.1.5.24, the layout of the packet 70 of X = 2) as a
   --  packet 70, M_AXLELOADCAT by Line_Of ([18]); OK false for another
   --  layout. The values: the scan judged those of X = 1 by the tables
   --  of its version, the result by P70.Valid
   --  @req 6.6.3.2.3 Table-footnote [11], 6.6.3.2.3 Table-footnote [12]
   --  @req 6.6.3.2.3 Table-footnote [18]
   procedure Decode_70_X1 (R        : in out ETCS_Bits.Reader;
                           L        : ETCS_Catalogue.Layout_T;
                           With_207 : Boolean;
                           P        : out ETCS_Track_Packets.P70.Packet_T;
                           OK       : out Boolean);

   --  X = 1, packet 51

   --  6.6.3.2.3 [5]: the axle load M_AXLELOAD of X = 1 (6.5.1.5.27: 0 ..
   --  80 in 0.5 t, 126 above 40 t) as the code of M_AXLELOADCAT
   --  (7.5.1.62): up to 16 t (32) 0, category A; up to 17 t (34) 1,
   --  HS17; up to 18 t (36) 2, B1; up to 20 t (40) 4, C2; up to 22.5 t
   --  (45) 7, D2; up to 40 t (80) or above 40 t 11, the category of 40 t;
   --  a spare code (81 .. 125, 127, which the scan refuses) as 127,
   --  spare, so that P51.Valid fails
   --  @req 6.6.3.2.3 Table-footnote [5]
   function Axle_Category_Of (C : ETCS_Variables.M_AXLELOAD_T)
     return ETCS_Variables.M_AXLELOADCAT_T is
     (if Natural (C) <= 32 then 0
      elsif Natural (C) <= 34 then 1
      elsif Natural (C) <= 36 then 2
      elsif Natural (C) <= 40 then 4
      elsif Natural (C) <= 45 then 7
      elsif Natural (C) <= 80 or else Natural (C) = 126 then 11
      else 127);

   --  The packet 51 that R reads in the layout L of its index entry: the
   --  current layout as it is; that of X = 1 (6.5.1.5.10) with
   --  Q_TRACKINIT 1 as D_TRACKINIT 0 ([4]), else with each M_AXLELOAD as
   --  M_AXLELOADCAT by Axle_Category_Of ([5]); OK false for another
   --  layout. Decision (the stack: no second record of the packet's 31
   --  by 31 elements on the deepest path): with Q_TRACKINIT 0 the bits of
   --  X = 1 are those of the layout of 4.0.0 (M_AXLELOAD and
   --  M_AXLELOADCAT both of 7 bits at the same places), so they are
   --  decoded by P51.Decode and translated in place; with Q_TRACKINIT 1
   --  the packet is its 26 bits of header, read here. The values: the
   --  scan judged them by the tables of X = 1, the result by P51.Valid
   --  @req 6.6.3.2.3 Table-footnote [4]
   procedure Decode_51 (R  : in out ETCS_Bits.Reader;
                        L  : ETCS_Catalogue.Layout_T;
                        P  : out ETCS_Track_Packets.P51.Packet_T;
                        OK : out Boolean);

   --  X = 1, packet 44

   --  The packet 44 that R reads in the layout L of its index entry: the
   --  current layout as it is; that of X = 1 (6.5.1.5.9: NID_XUSER and
   --  the data, no NID_NTC) with NID_XUSER 13 as 102 with NID_NTC 28 and
   --  39 as 102 with NID_NTC 11 ([20]), any other NID_XUSER kept; the
   --  data and L_PACKET as received; OK false for another layout. The
   --  packet is data for applications outside ETCS: no reader of the
   --  on-board takes it (the national systems are out of its scope), so
   --  this is the translation a reader would use; a frame of two records
   --  of the packet (1 KiB of data each), not on any path of the cycle
   --  @req 6.6.3.2.3 Table-footnote [20]
   procedure Decode_44 (R  : in out ETCS_Bits.Reader;
                        L  : ETCS_Catalogue.Layout_T;
                        P  : out ETCS_Track_Packets.P44.Packet_T;
                        OK : out Boolean);

   --  X = 1, packet 140

   --  NID_OPERATIONAL of X = 1 (6.5.1.5.34.3: a digit F at any of its 8
   --  digits) as of 3.0 (7.5.1.92): the digits other than F in their
   --  order, left adjusted, then the digits F ([10]); FFF12345 and
   --  12F345FF become 12345FFF, a value already left adjusted (FFFF FFFF
   --  too) is kept
   --  @req 6.6.3.2.3 Table-footnote [10]
   function TRN_Of_X1 (Code : ETCS_Variables.NID_OPERATIONAL_T)
     return ETCS_Variables.NID_OPERATIONAL_T;

end EVC_Air_Gap;
