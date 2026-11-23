--  ETCS on-board (EVC)
--  The acceptance of the information received from balise groups,
--  SUBSET-026 4.8: the first filter of Figure 3 by the level and the
--  origin (4.8.3, the rows "From RBC: No, non-infill") and the third
--  filter by the mode (4.8.4), as tables. The RBC information is
--  EVC_Radio_Acceptance's. The infill information of a balise group
--  (the packets after a packet 136 in their telegram, 8.4.1.4.4) is
--  judged by the rows "From RBC: No, Infill" (Context.Infill); its
--  location reference (3.9) is not taken by this on-board.
--
--  The information of a group message is evaluated in the order of
--  EVC_Stored_Information (the level transition orders first, 4.8.1.3);
--  each kind is accepted when both filters accept it in the Context of
--  that moment. The exceptions of the tables:
--    4.8.3 [1] "stored on-board if an order to switch to level 1 at a
--      further location has been received": Stored
--      (Level_Stores) is the third verdict of the first filter, in
--      levels 0, NTC and 2 with Context.L1_Announced, by the rows and
--      columns that carry [1]. EVC_Stored_Information keeps the packets
--      so judged in the transition buffer of 4.8.5 (its child
--      Balise_Buffer) and judges them again at the transition to level
--      1. Level_Accepts and Accepted still accept these cases: the
--      units that take a [1] packet themselves and keep no buffer take
--      it at once, as before (the linking, packet 5, in EVC_Position;
--      the reversing packets 138 and 139 in EVC_Procedures); the
--      stores ask Stored first.
--    4.8.3 [2] (level 2 at a further location): the RBC information
--      (EVC_Radio_Acceptance), and from a balise group the rows that
--      carry it in levels 0 and NTC (the Level Crossing information):
--      Stored with Context.L2_Announced, kept in the same buffer and
--      judged again at the transition to level 2.
--    4.8.3 [4] the SSP and gradient cover the MA: 3.7.2.3 in
--      EVC_Stored_Information.
--    4.8.3 [11] (conditional order): Context.Order_In_Message,
--      Context.Order_Pending.
--    4.8.3 [16] (level 2, unlinked group): Context.Unlinked_Group.
--    4.8.4 [1] in PT: level 1 rejected, level 2 the RBC's.
--    4.8.4 [2] a cab is active, [4] valid Train Data, [11] a valid train
--      running number (this on-board takes no train running number from
--      a balise group, 4.8.3: none is sent by balise).
--    4.8.4 [7] in SH, PS, SM only the immediate and conditional orders,
--      stored for later (EVC_Levels).
--    4.8.4 [13], [14]: SM authorisations, RBC information.
--  A level that is not valid (unknown, or invalid: 5.4.3.2 D2) is no
--  level of the tables: only what every level accepts is accepted.
--  The procedures (EVC_Procedures, EVC_Text_Messages)
--  filter the information they take with the same tables: the rows
--  "Danger for SH information", "Stop Shunting on desk opening", "Stop
--  if in SR mode", "Reversing Area Information", "Reversing Supervision
--  Information", "Plain / Fixed Text Information"; 4.8.3 [13] for the
--  danger for SH by Danger_Order_Accepts.

with EVC_Modes; use EVC_Modes;

--  @req 3.6.3.1.4, 3.8.2.4.1, 3.8.5.2.2, 4.3.1.6, 4.4.17.1.2, 4.8.2.1
--  @req 4.8.2.1 a), 4.8.2.1 b), 4.8.2.1 d), 4.8.2.1 e), 4.8.3.1.1 Table
--  @req 4.8.3.1.1 Table-footnote [4], 4.8.3.1.1 Table-footnote [11]
--  @req 4.8.3.1.1 Table-footnote [16], 4.8.4.2 Table
--  @req 4.8.4.2 Table-footnote [1], 4.8.4.2 Table-footnote [2]
--  @req 4.8.4.2 Table-footnote [4], 4.8.4.2 Table-footnote [7]
--  @req 4.8.4.2 Table-footnote [11], 5.10.1.8
package EVC_Acceptance
  with SPARK_Mode => On, Pure
is

   --  The kinds of information of the tables that this on-board takes
   --  from balise groups (the packets in brackets)
   type Info_T is
     (National_Values,        -- 3
      Linking,                -- 5
      Signalling_Speed,       -- 12 (V_MAIN)
      Movement_Authority,     -- 12, with the mode profile 80
      Gradient_Profile,       -- 21
      International_SSP,      -- 27
      Axle_Load_Profile,      -- 51
      Level_Order,            -- 41
      Conditional_Order,      -- 46
      TSR,                    -- 65
      TSR_Revocation,         -- 66
      Default_Gradient,       -- 141
      Route_Suitability,      -- 70
      Adhesion,               -- 71
      Geographical_Position,  -- 79
      Track_Conditions,       -- 68, 39 (excluding big metal masses)
      Big_Metal_Masses,       -- 67
      Braking_Distance,       -- 52
      Level_Crossing,         -- 88
      --  3.8.5.2.2
      Repositioning,          -- 16
      --  the procedures
      Danger_For_SH,          -- 132
      Stop_SH_On_Desk,        -- 135
      Stop_If_In_SR,          -- 137
      Reversing_Area,         -- 138
      Reversing_Supervision,  -- 139
      Text_Message,           -- 72, 76 (73, 74 of 7.4.2)
      --  from a balise group
      Session_Management,     -- 42
      --  from a balise group
      RBC_Transition_Order,   -- 131
      --  from a balise group
      Network_Order,          -- 45
      --  the radio infill area information, an order to establish a
      --  session with an RIU (3.9.3.5)
      Radio_Infill_Area,      -- 133
      --  4.4.19.1.4 (the toggle off order of packet 180
      --  is narrowed to LS by EVC_Stored_Information, 4.8.4)
      Generic_LS_Marker,      -- 181
      LSSMA_Toggle,           -- 180
      --  3.8.2.4: track ahead free up to the level 2
      --  transition location
      Track_Ahead_Free_L2,    -- 90
      --  from an RIU (message 24): the session management with a
      --  neighbouring RIU (3.9.3.6)
      RIU_Session_Order,      -- 143
      --  3.4.5.1: the End Of Loop Marker
      EOLM,                   -- 134
      --  4.4.11.1.3.1 c): the SR distance from a loop
      SR_Distance_Loop);      -- 13

   --  @req 4.8.3.1.1 Table-footnote [9]
   type Context_T is record
      Mode             : Mode_T := M_SB;
      --  the level of the on-board, when its status is valid
      Level_Valid      : Boolean := False;
      Level            : Level_T := L0;
      Cab_Active       : Boolean := False;
      Train_Data_Valid : Boolean := False;
      TRN_Valid        : Boolean := False;
      --  4.8.3 [1]: an order to switch to level 1 at a further location
      --  was received and is not executed yet
      L1_Announced     : Boolean := False;
      --  4.8.3 [9]: a level 2 transition order is stored on board
      L2_Announced     : Boolean := False;
      --  4.8.3 [11]: a level transition order is in the same message;
      --  a previous order announced a transition still to be executed
      Order_In_Message : Boolean := False;
      Order_Pending    : Boolean := False;
      --  4.8.3 [16]: the group is marked as unlinked
      Unlinked_Group   : Boolean := False;
      --  4.8.3, the rows "From RBC: No, Infill": the information follows
      --  a packet 136 in its balise telegram (8.4.1.4.4)
      Infill           : Boolean := False;
   end record;

   --  4.8.3: the kinds whose row has an Infill sub-row (the other rows
   --  leave it empty: such information is judged by its non-infill row).
   --  The row "Data to be used by applications outside ERTMS/ETCS"
   --  (packet 44, 7.4.2.11) has one too but is no kind here: the
   --  on-board takes no packet 44 (3.15.6.5: the data are passed to
   --  applications outside ERTMS/ETCS, none on this on-board)
   function Has_Infill_Row (I : Info_T) return Boolean is
     (I in Linking | Signalling_Speed | Movement_Authority
         | Gradient_Profile | International_SSP | Axle_Load_Profile
         | Level_Order | TSR | Route_Suitability | Adhesion
         | Track_Conditions | Big_Metal_Masses | Braking_Distance
         | Level_Crossing | Reversing_Area | Reversing_Supervision);

   --  4.8.3, the Infill sub-rows: each reads R, R, A, R [1] in levels 0,
   --  NTC, 1 and 2 (the signalling related speed restriction A [18] in
   --  level 1: [18], a restriction of zero rejected, is applied on the
   --  value by EVC_Stored_Information.Take_MA_Packet). The packets the
   --  units take themselves (5, 138, 139) are kept for level 1 by
   --  EVC_Stored_Information.Keep_Unit_Packets with this flag (in levels
   --  1 and 2 both sub-rows agree). Decision: the [1] of the level
   --  transition order's sub-row is not taken (an order is not kept in
   --  the transition buffer): rejected in level 2.
   --  @req 4.8.3.1.1 Table
   function Infill_Accepts (I : Info_T; L : Level_T; C : Context_T)
     return Boolean
   is (L = L1
       or else (L = L2 and then C.L1_Announced and then I /= Level_Order));

   --  4.8.3: the first filter in the level L
   function Level_Accepts (I : Info_T; L : Level_T; C : Context_T)
     return Boolean
   is (if C.Infill and then Has_Infill_Row (I) then Infill_Accepts (I, L, C)
       else
       (case I is
          when National_Values | Big_Metal_Masses => True,
          when Linking | Signalling_Speed | Movement_Authority
             | Gradient_Profile | International_SSP | Axle_Load_Profile
             | Route_Suitability | Track_Conditions | Braking_Distance =>
             L = L1 or else C.L1_Announced,
          --  rejected in level 2 without the exception [1]
          when Adhesion =>
             L = L1 or else (L /= L2 and then C.L1_Announced),
          when Level_Order =>
             not (L = L2 and then C.Unlinked_Group),
          when Conditional_Order =>
             not C.Order_In_Message and then not C.Order_Pending
             and then not (L = L2 and then C.Unlinked_Group),
          when TSR | TSR_Revocation | Default_Gradient
             | Geographical_Position | Text_Message =>
             L /= NTC or else C.L1_Announced or else C.L2_Announced,
          when Level_Crossing =>
             L in L1 | L2 or else C.L1_Announced or else C.L2_Announced,
          --  R R A R, no exception
          when Repositioning => L = L1,
          --  R R A A: no exception [1]
          when Stop_If_In_SR => L in L1 | L2,
          when Danger_For_SH | Stop_SH_On_Desk => True,
          --  every level; the exceptions [14] [15] of the table are
          when Session_Management => True,
          --  4.8.3: level 2 only ([15], the radio network, not modelled)
          when RBC_Transition_Order => L = L2,
          --  4.8.3: the Radio Network transition order in every level
          when Network_Order => True,
          --  4.8.3: R R A [15] R [1] (the exception [15] in
          --  EVC_Sessions.Take_RIU_Order)
          when Radio_Infill_Area =>
             L = L1 or else (L = L2 and then C.L1_Announced),
          --  4.8.3: the marker in every level, the
          --  toggle orders from balises in level 1 ([1])
          when Generic_LS_Marker => True,
          when LSSMA_Toggle => L = L1 or else C.L1_Announced,
          when Reversing_Area | Reversing_Supervision =>
             L = L1 or else C.L1_Announced,
          --  4.8.3: A [9] A [9] A [9] R
          when Track_Ahead_Free_L2 => L /= L2 and then C.L2_Announced,
          --  4.8.3: R R A [15] R (the exception [15] in
          --  EVC_Sessions.Apply_RIU_Order)
          when RIU_Session_Order => L = L1,
          --  4.8.3: A A A A
          when EOLM => True,
          --  4.8.3 "SR distance information from loop": R R A R
          when SR_Distance_Loop => L = L1));

   --  4.8.3 [13]: the danger for SH information in level 0 or NTC is
   --  rejected unless its group also gives an immediate level transition
   --  order to level 1 or 2 (L12_Now); with the level unknown, as in
   --  level 0
   --  @req 4.8.3.1.1 Table-footnote [13]
   function Danger_Order_Accepts (C : Context_T; L12_Now : Boolean)
     return Boolean
   is (L12_Now or else (C.Level_Valid and then C.Level in L1 | L2));

   --  4.8.3 [8], the row Temporary Speed Restriction from a balise group
   --  in level 2 (A [8]): a revocable TSR (NID_TSR not 255, 7.5.1.99) is
   --  rejected while the inhibition of revocable TSRs from balises in
   --  level 2 is stored (Inhibited, EVC_Radio_Info.TSR_Inhibited)
   --  @req 4.8.3.1.1 Table-footnote [8]
   function Revocable_TSR_Rejected (C         : Context_T;
                                    Inhibited : Boolean;
                                    NID_TSR   : Natural) return Boolean
   is (Inhibited and then C.Level_Valid and then C.Level = L2
       and then NID_TSR /= 255);

   --  4.8.3 for the on-board: in its level when valid, else in every
   --  level
   function First_Filter (I : Info_T; C : Context_T) return Boolean is
     (if C.Level_Valid then Level_Accepts (I, C.Level, C)
      else (for all L in Level_T => Level_Accepts (I, L, C)));

   --  4.8.4: the third filter in the mode of C; infill information only
   --  in the columns FS, AD and LS, rejected in every other mode (also an
   --  infill MA, 3.8.4.6.2)
   --  @req 4.8.4.1.1, 3.8.4.6.2
   function Third_Filter (I : Info_T; C : Context_T) return Boolean
   is ((not C.Infill or else C.Mode in M_FS | M_AD | M_LS)
       and then
       (case C.Mode is
          when M_NP | M_SF | M_IS => False,    -- NR
          when M_SB =>
             C.Cab_Active                                       -- [2]
             and then
             (case I is
                 when National_Values | Level_Order | Conditional_Order
                    | Geographical_Position | Text_Message
                    | Session_Management | Network_Order
                    | Generic_LS_Marker | Track_Ahead_Free_L2 => True,
                 when Movement_Authority =>
                    C.Train_Data_Valid and then C.TRN_Valid,     -- [4][11]
                 when Danger_For_SH | Stop_SH_On_Desk | Stop_If_In_SR
                    | LSSMA_Toggle | Repositioning | Radio_Infill_Area
                    | RIU_Session_Order
                    | EOLM | SR_Distance_Loop =>
                    False,
                 when others => C.Train_Data_Valid),             -- [4]
          when M_PS =>
             I in National_Values | Level_Order | Conditional_Order
                | Big_Metal_Masses | Stop_SH_On_Desk
                | Session_Management | RBC_Transition_Order      -- [7] [8]
                | Network_Order | Generic_LS_Marker,
          when M_SH =>
             I in National_Values | Level_Order | Conditional_Order
                | Big_Metal_Masses | Danger_For_SH
                | Session_Management | RBC_Transition_Order      -- [7] [8]
                | Network_Order | Generic_LS_Marker,
          when M_SM =>
             I not in Signalling_Speed | Movement_Authority
                    | Route_Suitability | Braking_Distance
                    | Danger_For_SH | Stop_SH_On_Desk | Stop_If_In_SR
                    | Reversing_Area | Reversing_Supervision
                    | LSSMA_Toggle | Repositioning | Track_Ahead_Free_L2
                    | Radio_Infill_Area | RIU_Session_Order
                    | SR_Distance_Loop,
          when M_FS | M_AD | M_LS | M_OS | M_UN | M_SN =>
             I not in Danger_For_SH | Stop_SH_On_Desk | Stop_If_In_SR
                    | SR_Distance_Loop
             and then not (C.Mode in M_UN | M_SN
                           and then I in RBC_Transition_Order
                                       | Repositioning
                                       | Radio_Infill_Area
                                       | RIU_Session_Order),
          when M_SR =>
             I not in Danger_For_SH | Stop_SH_On_Desk | Repositioning,
          when M_SL =>
             I in National_Values | Level_Order | Conditional_Order
                | Big_Metal_Masses | Session_Management
                | RBC_Transition_Order | Network_Order
                | Generic_LS_Marker | EOLM,
          when M_NL =>
             I in National_Values | Linking | Level_Order
                | Conditional_Order | Geographical_Position
                | Track_Conditions | Big_Metal_Masses
                | Session_Management | RBC_Transition_Order
                | Network_Order | Generic_LS_Marker | EOLM,
          when M_TR =>
             I in National_Values | Level_Order | Conditional_Order
                | TSR | TSR_Revocation | Default_Gradient
                | Geographical_Position | Track_Conditions
                | Big_Metal_Masses | Text_Message | Session_Management
                | RBC_Transition_Order | Network_Order
                | Generic_LS_Marker | Track_Ahead_Free_L2 | EOLM,
          --  [1]: every information of these tables is marked [1] in PT,
          --  rejected in level 1 (in level 2 the RBC's), but
          --  the track ahead free up to the level 2 transition location
          --  ("A")
          when M_PT => I = Track_Ahead_Free_L2,
          when M_RV =>
             I in National_Values | Reversing_Area | Reversing_Supervision
                | Text_Message | Session_Management | Network_Order
                | Generic_LS_Marker | EOLM));

   function Accepted (I : Info_T; C : Context_T) return Boolean is
     (First_Filter (I, C) and then Third_Filter (I, C));

   --  4.8.3 and 4.8.4 for the SR distance from a loop (level 1, SR), and
   --  the footnote [6] of its row in SR, "rejected if override is
   --  active", which 5.8.3.8 says too: "As long as the Override function
   --  is active, new SR distance information received from Euroloop
   --  shall be rejected"
   --  @req 4.8.4.2 Table-footnote [6], 5.8.3.8
   function Loop_SR_Accepted (C : Context_T; Override_Active : Boolean)
     return Boolean
   is (Accepted (SR_Distance_Loop, C) and then not Override_Active);

   --  4.8.3 [1] "stored onboard if an order to switch
   --  to level 1 at a further location has been received", in the level
   --  L (0, NTC or 2), by the rows and columns that carry it (Adhesion
   --  and Level Crossing not in level 2: R and A there; TSR, its
   --  revocation, the default gradient, packet 79 and the texts only in
   --  NTC; the infill information in level 2 only, the level transition
   --  order apart). Every case is one Level_Accepts accepts (the
   --  exception taken at once by the units that keep no buffer, see the
   --  header). 4.8.3 [2] "stored onboard if an order to switch to level
   --  2 at a further location has been received", in levels 0 and NTC
   --  (C.L2_Announced), the rows from a balise group that carry it: the
   --  Level Crossing information in both; TSR, its revocation, the
   --  default gradient, packet 79 and the texts in NTC (no infill row
   --  carries it)
   --  @req 4.4.19.1.4.2 c), 4.8.3.1.1 Table-footnote [1]
   --  @req 4.8.3.1.1 Table-footnote [2]
   function Level_Stores (I : Info_T; L : Level_T; C : Context_T)
     return Boolean
   is ((C.L1_Announced and then L /= L1
        and then
        (if C.Infill and then Has_Infill_Row (I)
         then L = L2 and then I /= Level_Order
         else
        (case I is
            when Linking | Signalling_Speed | Movement_Authority
               | Gradient_Profile | International_SSP | Axle_Load_Profile
               | Route_Suitability | Track_Conditions | Braking_Distance
               | Reversing_Area | Reversing_Supervision => True,
            --  the LSSMA toggle on order, R [1] in
            --  levels 0, NTC and 2 (the off order, R there, is kept with it
            --  as one packet 180 and rejected at the release)
            when LSSMA_Toggle => True,
            --  the radio infill area information: R [1] in level 2 only
            when Radio_Infill_Area => L = L2,
            when Adhesion | Level_Crossing => L /= L2,
            when TSR | TSR_Revocation | Default_Gradient
               | Geographical_Position | Text_Message => L = NTC,
            when others => False)))
       or else
       (C.L2_Announced and then L in L0 | NTC
        and then not (C.Infill and then Has_Infill_Row (I))
        and then
        (case I is
            when Level_Crossing => True,
            when TSR | TSR_Revocation | Default_Gradient
               | Geographical_Position | Text_Message => L = NTC,
            when others => False)));

   --  4.8.3, 4.8.5.1: the first filter's third verdict, "stored in the
   --  transition buffer" (the third filter applies when the set is
   --  released, 4.8.5.6 b)
   --  @req 4.8.3.1.1 Table, 4.8.5.1, 5.10.1.7
   function Stored (I : Info_T; C : Context_T) return Boolean is
     (C.Level_Valid and then Level_Stores (I, C.Level, C));

   --  the packet 79 of a radio message.
   --  4.8.3, the row "Geographical Position, From RBC: Yes": A in level
   --  2; R [2] in levels 0, NTC and 1, stored (4.8.5) when an order to
   --  switch to level 2 at a further location has been received
   --  (L2_Announced). 4.8.4.2: the mode column of the row, the same for
   --  both origins (Third_Filter); decision: in PT ([1], level 2 after
   --  the recognition of the exit from TR) rejected, as for a group.
   type Radio_Verdict_T is (Radio_Rejected, Radio_Accepted, Radio_Stored);

   --  4.8.5.4 c): without an established
   --  session (Session_Up False) rejected, so that the packet kept for
   --  the transition is deleted with the session that gave it (decision:
   --  the on-board keeps one packet 79, from the only RBC it talks to
   --  before the transition; no message arrives without a session)
   --  @req 4.8.3.1.1 Table-footnote [2], 4.8.4.2 Table
   function Radio_Geo_Verdict (C            : Context_T;
                               L2_Announced : Boolean;
                               Session_Up   : Boolean := True)
     return Radio_Verdict_T
   is (if not Session_Up then Radio_Rejected
       elsif C.Level_Valid and then C.Level = L2 then
         (if Third_Filter (Geographical_Position, C) then Radio_Accepted
          else Radio_Rejected)
       elsif L2_Announced then Radio_Stored
       else Radio_Rejected);

end EVC_Acceptance;
