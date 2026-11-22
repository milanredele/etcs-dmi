--  ETCS on-board (EVC)
--  Phase E5, the system version of the RBC (e5/version): the part of
--  SUBSET-026 chapter 6 and 3.17 the radio needs (EVC_System_Version,
--  EVC_Sessions.Take_Version / Send_159).

package EVC_Test_Version is

   --  3.5.3.7 d), 3.17.3.7, 6.4.2: an RBC of 2.1, 1.1 and 2.3 is
   --  compatible: 159 with the envelope (7.4.3.3), the operated X
   --  (3.17.2.8 b); 6.5.2.2.2: no acknowledgement awaited from 2.1 or
   --  1.1, awaited from 2.3 (3.5.3.7.4); X = 0: 154, the driver informed,
   --  the session terminated, the version last operated kept
   procedure Scenario_Version_Negotiation;

   --  3.17.2.9: the operated version kept over No Power; 3.17.2.9.1:
   --  lost, the highest supported one
   procedure Scenario_Version_Retained;

   --  3.17.2.3, 3.17.2.5, 3.17.2.6, 3.17.2.7, 3.17.2.8 d): the operated
   --  version in relation to the balise groups, their orders (packet 2)
   procedure Scenario_Version_Balise_Groups;

   --  3.17.2.6, 3.17.3.4.1: the country check against an immediate set of
   --  national values in the same group message
   procedure Scenario_Version_Country_Set;

   --  6.6.1.1, 6.6.2, 6.6.4: the rules of chapter 6 by the operated X and
   --  the supervising RBC (EVC_System_Version.Rules_Of): 1.1 ordered by
   --  a group, an RBC of 2.1 and of 2.3 supervising, 3.0 everywhere;
   --  6.6.3.4.1.2: no acknowledgement awaited from an RBC of 1.1
   procedure Scenario_Version_Rules;

   --  3.17.3.5 c), 6.6.3.1: a group of 1.0 read by its version, the
   --  packets of the layout of 4.0.0 taken, the older layouts not
   procedure Scenario_Version_Telegram_Read;

   --  6.6.2.1.3, 6.6.4.1.2: in FS a TSR relocated across a group starts
   --  and ends at its estimated location with X = 2 ordered by a group,
   --  at its max start and min end with X = 3 (3.6.4.2.4 Table 2a)
   procedure Scenario_Version_TSR;

   --  6.6.2.1.4, 6.6.4.1.3: the ASP of every axle load category up to
   --  the train's, the lowest speed, with X = 2 ordered by the group that
   --  carries it; with X = 3 the train's category alone (3.11.4.3)
   procedure Scenario_Version_ASP;

   --  6.6.5.2.2, 6.6.3.2.3 [18]: a packet 70 of a telegram of 2.1 in its
   --  layout of X = 2 (M_AXLELOADCAT) reaches the route suitability as
   --  the packet 70 of 4.0.0 with the same data in a telegram of 3.0
   procedure Scenario_Version_Route_Suitability;

   --  6.6.2.1.1: with X = 1 the driver's acknowledgement of a text ends
   --  its display whatever its end condition
   procedure Scenario_Version_Text_Ack;

   --  7.3.3.4, 3.17.3.11 a), 3.17.3.5 b): a packet number of no version
   --  and an untranslated older layout reject their message
   procedure Scenario_Version_Rejections;

   --  6.6.5.2.5 .. 6.6.5.2.7: the packets 45 and 245 of X = 2 as the
   --  packet 45 of the current version
   procedure Scenario_Version_Network;

   --  6.6.3.2.3 [1a], [1b], [2]: a packet 3 in the layout of X = 1 gives
   --  the set in use as the same data in the layout of 4.0.0 does, the
   --  values X = 1 does not have kept or at their defaults
   procedure Scenario_Version_National_Values;

   --  6.6.3.2.3 [3]: a packet 27 in the layout of X = 1 gives the SSP
   --  and the MRSP that its translation in the layout of 4.0.0 gives, the
   --  "other specific" categories replacing the "Cant Deficiency" SSP or
   --  not by {1}
   procedure Scenario_Version_SSP;

   --  6.6.3.2.3 [7]: a packet 80 in the layout of X = 1 gives the mode
   --  profile of the same packet of 4.0.0 with Q_MAMODE 1
   procedure Scenario_Version_Mode_Profile;

   --  6.6.5.2.3, 6.6.5.2.4, 6.6.3.2.3 [22]: the packets 72 and 76 of a
   --  telegram of 2.0 or 2.1 shown as the packets 73 and 74 of 3.0, their
   --  levels in the coding before 4.0.0 (6.5.1.5.27.4); 6.5.2.3.10.1: a
   --  packet 73 of a telegram of 2.2 in that coding
   procedure Scenario_Version_Level_Text;

   --  6.6.3.2.3 [6], [22]: the packet 72 of a telegram of 1.0 shown as
   --  the packet 73 of 3.0 with Q_CONFTEXTDISPLAY and Q_TEXTREPORT 0 and
   --  its levels by [22]
   procedure Scenario_Version_Text_X1;

   --  6.5.2.3.9.2, 6.6.5.2.3, 6.6.3.2.3 [22]: a packet 73 of a message
   --  of an RBC of 2.2 read with its levels in the coding before 4.0.0
   --  (6.5.1.5.27.4), that of an RBC of 3.0 by 7.5.1.66
   procedure Scenario_Version_Radio_Level_Text;

   --  6.5.2.3.1.1.2, 6.5.2.3.1.2.1: a message 24 of an RBC of 2.1 with its
   --  plain text packet 72 received in level 1 with level 2 announced:
   --  kept in the transition buffer (4.8.3 [2]) and its text shown at the
   --  level 2 entry (4.8.5.5)
   procedure Scenario_Version_Radio_Text;

   --  6.6.5.2.1, 6.6.3.2.3 [21]: M_LEVELTR 4 of the older versions
   --  (6.5.1.5.27.5) in the packets 41 and 46 of a group of 2.1 and of an
   --  RBC of 2.2 executed as 3 of 3.0; in a group of 3.0 refused
   procedure Scenario_Version_Level_Transition;

   --  8.4.1.4 not judged: two packets 2 in one telegram, the later taken
   procedure Scenario_Version_Order_Twice;

   --  6.6.3.4.4, 6.6.3.4.5 [1], 6.6.5.3.6, 6.6.5.3.7 [1], 6.6.5.5.6 [1]:
   --  the position report to an RBC of 1.0, 1.1, 2.0, 2.1 in the layout of
   --  M_MODE in 4 bits, its mode translated ([1a]), the level 2 as 3
   --  ([1b]), the standstill as 0 km/h ([1c]) also to 2.2; 2.3 and 3.0 as
   --  elaborated
   procedure Scenario_Version_Position_Report;

   --  6.6.3.4.5 [3], [3a] .. [3e]: the packet 11 to an RBC of 1.0 and 1.1
   --  in the layout of X = 1, the train running number in it, NC_TRAIN
   --  of both category sets, M_AXLELOAD of the axle load category, no
   --  loading gauge and no traction system; to 2.0 and 3.0 the packet of
   --  4.0.0 (the rows 12911 of 6.6.5.3.6 .. 6.6.5.6.2: unchanged)
   procedure Scenario_Version_Train_Data;

   --  8.4.1.4 not judged: two sets of national values applicable now in
   --  one telegram, the later one decides the country check of 3.17.2.6
   procedure Scenario_Version_Country_Set_Twice;

   --  6.6.3.4.5 [1b] {1}: the level 2 reported to an RBC of 1.0 to 2.3
   --  as 4 when its table of levels was ordered with M_LEVELTR 4 above 3
   procedure Scenario_Version_Level_Origin;

   --  6.6.3.2.3 [13], [19]: a packet 39 of X = 1 stored as the packet 39
   --  of 4.0.0 with M_VOLTAGE and NID_CTRACTION by the table of [13],
   --  ignored for an M_TRACTION the table does not list (the rest of the
   --  group's message used) or beside a packet 239 in the group's
   --  message; a packet 239 stored as a packet 39
   procedure Scenario_Version_Traction;

   --  3.16.1.1.1 for a translated older layout: a value its version does
   --  not define (M_AXLELOADCAT 13 in a packet 70 of 2.1) makes the
   --  group's message inconsistent, as in the layout of 4.0.0
   procedure Scenario_Version_Spare_Value;

   --  the end of mission to an RBC of 1.0, 2.0, 2.1, 2.2 in the layout of
   --  the 150 without Q_DESK (6.6.3.4.5 [8] and the footnotes of the
   --  tables after it), to 2.3 and 3.0 with it; its packet 0 in the
   --  layout of the version
   procedure Scenario_Version_End_Of_Mission;

   --  6.6.3.4.1.1, 6.6.3.4.5 [6], 6.6.5.3.2, 6.6.5.3.7 [2]: the session
   --  established report (159) to an RBC of 1.0, 1.1, 2.0 with the packet
   --  3 of the on-board's telephone numbers of the configuration, to 2.1,
   --  2.2, 2.3, 3.0 with the packet 2 of the supported versions; the
   --  fields of 3.0, the message read in the layout of the RBC's version
   procedure Scenario_Version_Session_Established;

   --  3.17.2.8 d), 3.17.2.8.2: a group of 2.0 read in level 2 SR that
   --  orders level 1 at once, "now" or at null distance (SUBSET-023): its
   --  version order to 1.0 executed (3.17.2.5) and its packet 137 judged
   --  by the rules of X = 1 (6.6.2.2.1: the trip) under an RBC of 2.3;
   --  without an order its X 2 operated at once (3.17.2.3) under an RBC
   --  of 1.1, the DMI told in that cycle
   procedure Scenario_Version_Leave_Level_2;

   --  6.5.1.5.27.3, 6.5.1.5.27.2, 6.5.1.5.34.1, 6.5.1.5.35.2, 6.5.2.3.6.1,
   --  6.5.2.3.8.2, 6.5.2.3.9.2: the packets 0, 1 and 11 the on-board
   --  writes for an RBC of each version (EVC_Air_Gap.Encode_0, Encode_1,
   --  Encode_11), every mode, level and speed and the train categories,
   --  read back from that RBC's version by the tables of that version
   --  (ETCS_Packet_Index.Scan): never a value its version does not define
   procedure Scenario_Version_Sent_Values;

   --  6.6.3.2.3 [8], [9], [17]: the track conditions of a group of 1.0 or
   --  1.1 (a packet 68 with M_TRACKCOND 1 or 2, a packet 206 beside it or
   --  alone) stored as those of a group of 3.0; of 2.0 unchanged
   procedure Scenario_Version_Track_Conditions;

   --  6.6.3.2.3 [14]: the geographical position of a packet 79 of 1.0 as
   --  that of 3.0, M_POSITION 1048575 as 16777215
   procedure Scenario_Version_Geo_Position;

   --  6.6.3.2.3 [11], [12], [18]: the route suitability of a group of 1.0
   --  or 1.1: a packet 70 of X = 1 rejected but for its Q_TRACKINIT 1 and
   --  its traction systems by the table of [13], none beside a packet
   --  207; the packet 207 as a packet 70, its axle load category as the
   --  categories up to it
   procedure Scenario_Version_Suitability_X1;

   --  6.6.3.2.3 [4], [5]: the axle load speed profile of a group of 1.0
   --  (a packet 51 with M_AXLELOAD) stored as that of a group of 3.0 with
   --  the categories of the table of [5]; Q_TRACKINIT 1 as D_TRACKINIT 0
   procedure Scenario_Version_ASP_X1;

   --  6.6.3.2.3 [20]: the packet 44 of 1.0, NID_XUSER 13 and 39 as 102
   --  with NID_NTC 28 and 11; a telegram of 1.0 that carries it is used
   procedure Scenario_Version_User_Data_X1;

   --  6.6.3.2.3 [10]: NID_OPERATIONAL of a packet 140 from an RBC of 1.1
   --  with its F digits shifted to the right; of 3.0 left adjusted
   procedure Scenario_Version_TRN_X1;

   --  6.6.3.2.3 [23]: the packet 45 of X = 1, its Q_NETWORKTYPE from
   --  NID_MN and the applicable table of priority or the operated level,
   --  a table of the same message deciding; by balise and by radio
   procedure Scenario_Version_Network_X1;
end EVC_Test_Version;
