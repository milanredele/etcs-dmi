with EVC_Test_Support;  use EVC_Test_Support;
with ETCS_Track_Packets.P41;
with ETCS_Track_Packets.P136;
with ETCS_Track_Packets.P5;
with ETCS_Track_Packets.P46;
with ETCS_Variables;
with EVC_Bytes;
with EVC_Core;
with EVC_JRU_Messages;
with EVC_DMI_Port;
with EVC_Brake_Commands;
with EVC_Config;
with EVC_Mission;
with EVC_Movement_Authority;
with EVC_Levels;
with EVC_Outbox;
with EVC_Position;
with EVC_Radio;
with EVC_Retained;
with EVC_Train_Data;
with EVC_Modes;
with EVC_Ports;
with EVC_Stored_Information;
with EVC_Transition_Conditions;
with Interfaces;
with Sim_Telegrams;

package body EVC_Test_Modes is

   package SI renames EVC_Stored_Information;
   package TP41 renames ETCS_Track_Packets.P41;
   package TP46 renames ETCS_Track_Packets.P46;

   use type EVC_Bytes.Byte_Array;
   use type ETCS_Variables.M_LEVELTR_T;
   use EVC_Modes;
   use EVC_Ports;
   use Interfaces;

   ---------------------------------------------------------------------
   --  Phase E4, modes and levels (e4/modes): the mode machine of 4.6, the
   --  start of mission of 5.4 in levels 0, 1, NTC (and 2 without a
   --  radio), the level transitions of 5.10, the acceptance of 4.8, the
   --  data of 4.10 and A.3.4, the DMI of 4.7. Every scenario drives the
   --  on-board through its ports (the DMI's frames of
   --  common/dmi_protocol.ads, the TIU inputs, the odometer, the
   --  telegrams of Telegram_X) and checks what it outputs.
   ---------------------------------------------------------------------


   --  MSG_MODE_LEVEL of the last Take, payload byte N: 1 mode, 2 level,
   --  3 mode to acknowledge, 4 level announced, 5 its acknowledgement
   --  asked; 16#FFFF# when there is none
   function ML (N : Positive) return Natural is
      I : constant Natural := Find_DMI (EVC_DMI_Port.MSG_MODE_LEVEL);
   begin
      return (if I = 0 then 16#FFFF# else Byte_At (I, 5 + N));
   end ML;

   --  The DMI codes (dmi_protocol.ads, DMI 13.3 Table 60, 8.2.3.2)
   SB_Code : constant := 1;
   FS_Code : constant := 2;
   SR_Code : constant := 7;
   UN_Code : constant := 9;
   TR_Code : constant := 11;
   SN_Code : constant := 12;
   NL_Code : constant := 14;
   SF_Code : constant := 15;
   SL_Code : constant := 16;
   IS_Code : constant := 17;
   No_Code : constant := 16#FF#;
   L0_Code  : constant := 2;
   NTC_Code : constant := 3;
   L1_Code  : constant := 4;
   L2_Code  : constant := 5;

   --  The mode of the last JRU record of event 1 (EVC_Modes.Mode_T'Pos):
   --  the mode in every mode, also in PS, which the DMI does not show
   function JRU_Mode return Natural is (JRU_Last (1, 2));

   --  The DMI's frames to the on-board
   function Action (Code : Natural; Arg : Natural := 0) return Byte_Array is
     (Frame (EVC_DMI_Port.MSG_DRIVER_ACTION,
             (Byte (Code), Byte (Arg mod 256), Byte (Arg / 256))));

   function Ack_Of (Kind : Natural; Id : Natural := 0) return Byte_Array is
     (Frame (EVC_DMI_Port.MSG_DRIVER_ACTION,
             (2, Byte (Kind), 0, Byte (Id mod 256), Byte (Id / 256))));

   function Text_Entry (Kind : Natural; Text : String) return Byte_Array is
      R : Byte_Array (1 .. 2 + Text'Length);
   begin
      R (1) := Byte (Kind);
      R (2) := Byte (Text'Length);
      for I in Text'Range loop
         R (3 + I - Text'First) := Character'Pos (Text (I));
      end loop;
      return Frame (EVC_DMI_Port.MSG_DRIVER_DATA, R);
   end Text_Entry;

   --  MSG_DRIVER_DATA kind 2 (DMI Table 40): length m, brake percentage,
   --  maximum speed km/h, NC_CDTRAIN 130 mm, a passenger train, axle
   --  load A, not airtight, loading gauge G1
   function Train_Entry (Length_M, Percent, Kmh : Natural)
     return Byte_Array
   is (Frame (EVC_DMI_Port.MSG_DRIVER_DATA,
              Byte_Array'(1 => 2)
              & U16 (Unsigned_16 (Length_M)) & U16 (Unsigned_16 (Percent))
              & U16 (Unsigned_16 (Kmh)) & Byte_Array'(1 => 2)
              & U16 (4) & Byte_Array'(0, 0, 1)));

   --  MSG_DRIVER_DATA kind 3: the SR speed limit and distance
   function SR_Entry (Kmh, Distance_M : Natural) return Byte_Array is
     (Frame (EVC_DMI_Port.MSG_DRIVER_DATA,
             Byte_Array'(1 => 3) & U16 (Unsigned_16 (Kmh))
             & U16 (Unsigned_16 (Distance_M))));

   --  A TIU input (EVC_Ports): signal, value
   procedure Signal (S : TIU_Signal_T; On : Boolean) is
   begin
      Input (TIU, (Byte (TIU_Signal_T'Pos (S) + 1), (if On then 1 else 0)));
   end Signal;

   --  Packet 41: an order to the levels L (M_LEVELTR, the first of the
   --  highest priority) at D_M m from the group, or now, with an
   --  acknowledgement area Ack_M m long
   type Level_List is array (Positive range <>) of ETCS_Variables.M_LEVELTR_T;
   Order_Now : constant Integer := -1;

   function Order_41 (L : Level_List; D_M : Integer; Ack_M : Natural := 0)
     return TP41.Packet_T
   is
      P : TP41.Packet_T;
   begin
      P.Q_DIR := 1;
      P.Q_SCALE := 1;
      P.D_LEVELTR :=
        (if D_M = Order_Now
         then ETCS_Variables.D_LEVELTR_Now_The_Level_Transition
         else ETCS_Variables.D_LEVELTR_T (D_M));
      P.M_LEVELTR := L (L'First);
      P.Has_NID_NTC := L (L'First) = 1;
      P.NID_NTC := 0;
      P.L_ACKLEVELTR := ETCS_Variables.L_ACKLEVELTR_T (Ack_M);
      P.N_ITER := ETCS_Variables.N_ITER_T (L'Length - 1);
      for I in 1 .. L'Length - 1 loop
         P.M_LEVELTR_List (I) :=
           (M_LEVELTR    => L (L'First + I),
            Has_NID_NTC  => L (L'First + I) = 1,
            NID_NTC      => 0,
            L_ACKLEVELTR => ETCS_Variables.L_ACKLEVELTR_T (Ack_M));
      end loop;
      return P;
   end Order_41;

   --  Packet 46: the conditional order to the levels L
   function Order_46 (L : Level_List) return TP46.Packet_T is
      P : TP46.Packet_T;
   begin
      P.Q_DIR := 1;
      P.M_LEVELTR := L (L'First);
      P.Has_NID_NTC := L (L'First) = 1;
      P.NID_NTC := 0;
      P.N_ITER := ETCS_Variables.N_ITER_T (L'Length - 1);
      for I in 1 .. L'Length - 1 loop
         P.M_LEVELTR_List (I) :=
           (M_LEVELTR   => L (L'First + I),
            Has_NID_NTC => L (L'First + I) = 1,
            NID_NTC     => 0);
      end loop;
      return P;
   end Order_46;

   Lv_0 : constant ETCS_Variables.M_LEVELTR_T :=
     ETCS_Variables.M_LEVELTR_Level_0;
   Lv_1 : constant ETCS_Variables.M_LEVELTR_T :=
     ETCS_Variables.M_LEVELTR_Level_1;
   Lv_2 : constant ETCS_Variables.M_LEVELTR_T :=
     ETCS_Variables.M_LEVELTR_Level_2;

   --  A new track as Start_X, the on-board after its power-up in Stand
   --  By (4.4.7.1.2), cab A active unless Cab is False: no mission data,
   --  no valid level (nothing is kept over No Power)
   procedure Start_E4 (Cab : Boolean := True) is
   begin
      EVC_Core.Initialise;
      Reset_Capture;
      Forget;
      Track_N := 0;
      Train_Cm := 0;
      Odo_D := 0;
      Odo_Over := 0;
      Odo_Under := 0;
      Error_Per_Mille := 0;
      Bound_Per_Mille := 20;
      Speed_Cms := 1000;
      Cold_Byte := 0;
      Cold_Distance := 0;
      Extras := (others => (others => <>));
      Country := (others => 123);
      TC_Length := 0;
      TC_Frames := 0;
      Plan_Length := 0;
      Plan_Frames := 0;
      SI_Seen := (others => (others => 0));
      SI_Detail := (others => (others => 0));
      E4_Seen := (others => (others => 0));
      E4_B3 := (others => (others => 0));
      E4_B4 := (others => (others => 0));
      SS_Seen := (others => 0);
      SS_Ended := (others => 0);
      Last_Brake := 0;
      Last_TIU := 0;
      JRU_Actions := (others => 0);
      JRU_Cabs := 0;
      JRU_Cab_Last := 0;
      JRU_TCs := (others => 0);
      JRU_TC_Phase := (others => 0);
      if Cab then
         Signal (Cab_A_Active, True);
      end if;
      Sample (0);
      Cycle_X;
   end Start_E4;

   --  One standing cycle after an input
   procedure Send (Bytes : Byte_Array) is
   begin
      Input (DMI, Bytes);
      Stand_X (100);
   end Send;

   --  The driver's start of mission at standstill (5.4.3.2), a step a
   --  cycle: the driver ID (S1), the level (S2, its DMI code), the Train
   --  Data (S12), the train running number (S13), 'Start' (S20)
   procedure Driver_SoM (Level_Code : Natural) is
   begin
      Send (Text_Entry (0, "1234"));
      Send (Action (11, Level_Code));
      Send (Train_Entry (200, 135, 160));
      Send (Text_Entry (1, "5678"));
      Send (Action (5));
   end Driver_SoM;

   --  The start of mission to its mode: the proposal acknowledged
   procedure Mission (Level_Code : Natural) is
   begin
      Start_E4;
      Driver_SoM (Level_Code);
      Send (Ack_Of (1));
   end Mission;

   --  A group at At_M m with an SSP of 100 km/h, a flat gradient and an
   --  MA of Lengths (m) from it
   procedure Group_With_MA (NID : Natural; At_M : Integer_64;
                            Lengths : Nat_List) is
   begin
      Add_Group (Group (NID, At_M));
      Carry (Track_N, 0, SSP ((1 => (0, 100, True))));
      Carry (Track_N, 0, Grad ((1 => (0, 0))));
      Carry (Track_N, 1, MA_Of (Lengths));
   end Group_With_MA;

   --  4.6.2 Figure 2 as data: a list of conditions exactly where the
   --  table has a priority, only identifiers of 4.6.3 (not 55, 57, 64,
   --  absent in 4.0.0); the transitions of the modes and levels half
   procedure Scenario_E4_Tables is
      Bad : Natural := 0;
   begin
      for F in Mode_T loop
         for T in Mode_T loop
            declare
               L : constant Condition_List_T := Conditions (F, T);
               Any : Boolean := False;
            begin
               for I in L'Range loop
                  if L (I) /= 0 then
                     Any := True;
                     if L (I) in 55 | 57 | 64 then
                        Bad := Bad + 1;
                     end if;
                  end if;
               end loop;
               if Any /= Transition_Exists (F, T) then
                  Bad := Bad + 1;
               end if;
            end;
         end loop;
      end loop;
      Check (Bad = 0,
             "4.6.2: the conditions of 4.6.3 exactly where Figure 2 has a "
             & "transition, none of 55, 57, 64 (absent in 4.0.0)");
      Check (Transition_Exists (M_SB, M_SR) and then Transition_Exists
               (M_FS, M_UN) and then not Transition_Exists (M_IS, M_SB)
             and then Transitions (M_NP, M_IS) < Transitions (M_NP, M_SB),
             "4.6.2: SB -> SR, FS -> UN; nothing leaves IS (4.4.3.1.3); "
             & "NP -> IS before NP -> SB (4.6.1.4)");
   end Scenario_E4_Tables;

   --  SUBSET-027 4.2.4.38 and 4.2.4.11 (EVC_JRU_Records): the cab status
   --  received from the train interface, recorded at the first input and
   --  when it changes; the driver's actions no other event records, with
   --  their M_DRIVERACTIONS (SUBSET-076 5040300: 'Train data' pressed is
   --  20, the speed information toggled on 27, off 25), and not those
   --  that have their own event ('Start' is event 41, not 19)
   procedure Scenario_E5P_JRU_Records is
   begin
      Start_E4;
      Check (JRU_Cabs = 1 and then JRU_Cab_Last = 1,
             "JRU 38: cab A active recorded once (SUBSET-027 4.2.4.38)");
      Signal (Cab_A_Active, True);
      Stand_X (100);
      Check (JRU_Cabs = 1, "JRU 38: the same status again is not recorded");
      Send (Action (21));
      Send (Action (1, 1));
      Send (Action (1, 0));
      Send (Action (9, 1));
      Check (JRU_Actions (20) = 1 and then JRU_Actions (27) = 1
             and then JRU_Actions (25) = 1 and then JRU_Actions (32) = 1,
             "JRU 11: Train Data Entry requested (20), show (27) and hide "
             & "(25) the supervision limits, slippery rail (32)");
      Send (Action (5));
      Check (JRU_Actions (19) = 0 and then E4_Seen (41, 5) = 1,
             "JRU 11: 'Start' keeps its own event 41 (no code 19)");
      Signal (Cab_A_Active, False);
      Stand_X (100);
      Check (JRU_Cabs = 2 and then JRU_Cab_Last = 0,
             "JRU 38: the cab closed recorded (M_CAB_A_STATUS 0)");
   end Scenario_E5P_JRU_Records;

   --  The last JRU record of the last Take that is the message NID, 0
   --  when none
   function JRU_Message (NID : Natural) return Natural is
      Found : Natural := 0;
   begin
      for I in 1 .. Rec_Count loop
         if Recs (I).Port = JRU and then JRU_NID (I) = NID then
            Found := I;
         end if;
      end loop;
      return Found;
   end JRU_Message;

   --  Bits bits Offset bits into the complementary variables of the JRU
   --  record I
   function Body_Field (I : Positive; Offset : Natural; Bits : Positive)
     return Natural
   is
      P : constant EVC_Bytes.Byte_Array :=
        Out_Buf (Recs (I).First .. Recs (I).Last);
   begin
      return Natural (EVC_JRU_Messages.Get_Bits
        (P, EVC_JRU_Messages.Body_Bit (P) + Offset, Bits));
   end Body_Field;

   --  SUBSET-027 4.2.4.2, .49, .25, .3: the Train Data, the train running
   --  number and the SR speed and distance the driver enters, and the
   --  emergency brake command of a trip, with their complementary
   --  variables; their view stays the event 41 of EVC_Ports
   procedure Scenario_E5P_JRU_Bodies is
      I  : Natural;
      EB : Natural := 0;
   begin
      Start_E4;
      Send (Text_Entry (0, "1234"));
      Send (Action (11, L1_Code));
      Send (Train_Entry (200, 135, 160));
      I := JRU_Message (2);
      Check (I /= 0 and then Body_Field (I, 0, 7) = 32
             and then Body_Field (I, 26, 12) = 200
             and then Body_Field (I, 57, 1) = 0
             and then Body_Field (I, 58, 8) = 135
             and then E4_Seen (41, 3) = 1,
             "JRU 2: the Train Data, V_MAXTRAIN 160 km/h, L_TRAIN 200 m, "
             & "lambda with 135 % (SUBSET-027 4.2.4.2)");
      Send (Text_Entry (1, "5678"));
      I := JRU_Message (49);
      Check (I /= 0 and then Body_Field (I, 0, 16) = 16#5678#
             and then Body_Field (I, 16, 16) = 16#FFFF#
             and then E4_Seen (41, 2) = 1,
             "JRU 49: NID_OPERATIONAL 5678 in BCD, F after the digits "
             & "(SUBSET-027 4.2.4.49)");
      Send (Action (5));
      Send (Ack_Of (1));
      Send (SR_Entry (30, 150));
      I := JRU_Message (25);
      Check (I /= 0 and then Body_Field (I, 0, 17) = 150
             and then Body_Field (I, 17, 10) = 30
             and then E4_Seen (41, 11) = 1,
             "JRU 25: D_SR 150 m, V_SR 30 km/h (SUBSET-027 4.2.4.25)");
      Speed_Cms := 500;
      while Train_Cm < 30_000 and then ML (1) /= TR_Code loop
         Step_X (500);
         I := JRU_Message (3);
         if I /= 0 and then Body_Field (I, 0, 1) = 1 then
            EB := EB + 1;
         end if;
      end loop;
      Check (EB = 1,
             "JRU 3: M_BRAKE_COMMAND_STATE 1 once at the trip "
             & "(SUBSET-027 4.2.4.3)");
   end Scenario_E5P_JRU_Bodies;

   --  SUBSET-027 4.2.4.30, .31, .32, .39, .51, .24, .48 (EVC_JRU_Records):
   --  the sleeping, passive shunting and non leading inputs and the
   --  direction controller recorded when first known and when they
   --  change (non leading as event 132), the state permitting remote
   --  shunting on entering and leaving SH, the RBC contact and the GSM-R
   --  network the driver entered (RBC contact as event 124)
   procedure Scenario_JRU_Inputs is
      N : Natural;
   begin
      Start_E4;
      N := JRU_Seen (30);
      Signal (Sleeping_Requested, True);
      Stand_X (100);
      Check (JRU_Seen (30) = N + 1 and then JRU_Last (30, 2) = 1,
             "JRU 30: M_SLEEPING 1 recorded (SUBSET-027 4.2.4.30)");
      Signal (Sleeping_Requested, True);
      Stand_X (100);
      Check (JRU_Seen (30) = N + 1,
             "JRU 30: the same input again is not recorded");
      Signal (Passive_Shunting_Permitted, False);
      Signal (Non_Leading_Permitted, True);
      Stand_X (100);
      Check (JRU_Last (31, 2) = 0 and then JRU_Last (132, 2) = 1,
             "JRU 31, 32 (event 132): M_PASSIVE_SHUNTING 0, M_NON_LEADING "
             & "1 recorded (4.2.4.31, 4.2.4.32)");
      Input (TIU, (Byte (TIU_Signal_T'Pos (Direction_Controller) + 1), 1));
      Stand_X (100);
      Check (JRU_Last (39, 2) = 2,
             "JRU 39: the controller forward, M_DIRECTION_CONTROLLER 10 "
             & "(4.2.4.39)");
      Input (TIU, (Byte (TIU_Signal_T'Pos (Direction_Controller) + 1), 2));
      Stand_X (100);
      Check (JRU_Last (39, 2) = 1,
             "JRU 39: reverse, M_DIRECTION_CONTROLLER 01");
      N := JRU_Seen (51);
      EVC_Core.Set_Mode_For_Test (M_SH, EVC_Core.Level);
      Stand_X (100);
      Check (JRU_Seen (51) = N + 1 and then JRU_Last (51, 2) = 1,
             "JRU 51: in SH M_REMOTE_SHUNTING_STATE 1 (4.2.4.51, "
             & "SUBSET-026 4.4.8.1.4)");
      EVC_Core.Set_Mode_For_Test (M_SB, EVC_Core.Level);
      Stand_X (100);
      Check (JRU_Seen (51) = N + 2 and then JRU_Last (51, 2) = 0,
             "JRU 51: SH left, M_REMOTE_SHUNTING_STATE 0");
      Send (Frame (EVC_DMI_Port.MSG_DRIVER_DATA,
                   (5, 0, 16#2C#, 16#41#, 0, 0, 2, 16#31#, 16#32#,
                    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)));
      Check (JRU_Last (124, 2) = 3 and then JRU_Last (124, 3) = 1
             and then JRU_Last (124, 4) = 16#2C#,
             "JRU 24 (event 124): Q_RBCENTRY 3, NID_RBC 300 (4.2.4.24) "
             & Integer'Image (JRU_Last (124, 2)));
      Check (JRU_Field (124, 2, 10) = 1 and then JRU_Field (124, 12, 14) = 300
             and then JRU_Field (124, 26, 16) = 16#12FF#
             and then JRU_Field (124, 42, 16) = 16#FFFF#,
             "SUBSET-027 4.2.4.24: the message 24 with NID_C 1, NID_RBC 300 "
             & "and NID_RADIO 12 padded with F");
      Send (Text_Entry (4, "1234"));
      Check (JRU_Last (48, 2) = 16#12# and then JRU_Last (48, 3) = 16#34#
             and then JRU_Last (48, 4) = 16#FF#,
             "JRU 48: NID_MN 1234 left adjusted, F filled (4.2.4.48)");
   end Scenario_JRU_Inputs;

   --  SUBSET-027 4.2.4.11 (EVC_Levels.Evaluate): the driver's selection of
   --  the level in force (SUBSET-026 5.4.3.2 S2, 5.10.3.15.1) is recorded
   --  like a selection that switches the level, event 40 kind 1 cause 0
   procedure Scenario_JRU_Level_Again is
      N : Natural;
   begin
      Start_E4;
      Input (DMI, Frame (EVC_DMI_Port.MSG_DRIVER_ACTION, (11, 4, 0)));
      Stand_X (200);
      N := JRU_Seen (40);
      Check (N >= 1 and then JRU_Last (40, 2) = 1,
             "JRU 40: the driver's level 1 recorded as switched");
      Input (DMI, Frame (EVC_DMI_Port.MSG_DRIVER_ACTION, (11, 4, 0)));
      Stand_X (200);
      Check (JRU_Seen (40) = N + 1 and then JRU_Last (40, 2) = 1
             and then JRU_Last (40, 4) = 0,
             "JRU 40: level 1 selected again recorded, kind 1, cause 0 "
             & "(SUBSET-027 4.2.4.11)" & Natural'Image (JRU_Seen (40) - N));
   end Scenario_JRU_Level_Again;

   --  5.4.3.2 in level 1: S0, S1, S2, S12, S13, S20, S24; 4.6.3 [8]; the
   --  mission (5.4.6.1); SR (4.4.11); FS on the first MA (4.6.3 [32]).
   --  The steps in the order of SUBSET-076 5040300_01 (SV30): cab A,
   --  driver ID, level 1, Train Data, train running number, 'Start', SR
   --  acknowledged
   procedure Scenario_E4_SoM_Level_1 is
   begin
      Start_E4;
      Check (ML (1) = SB_Code and then ML (2) = 0 and then ML (3) = No_Code
             and then Onboard_Field (6) = 2 and then Onboard_Field (1) = 0,
             "SoM: Stand By, level unknown, the start of mission engaged "
             & "with the desk open (4.4.7.1.2, 5.4.3.2 S0, D2)");
      Send (Action (5));
      Check (ML (3) = No_Code and then E4_Seen (41, 5) = 1
             and then E4_B3 (41, 5) = 0,
             "SoM: 'Start' without the mission data is refused (5.4.3.2 "
             & "S20, 5.4.5.3 h)");
      Send (Text_Entry (1, "12A"));
      Check (Onboard_Field (1) / 8 mod 2 = 0 and then E4_Seen (41, 4) = 1
             and then E4_B3 (41, 4) = 1,
             "SoM: a train running number of other than 1 to 8 digits is "
             & "refused (A.3.11, 7.5.1.98)");
      Send (Train_Entry (200, 300, 160));
      Check (Onboard_Field (1) / 2 mod 2 = 0 and then E4_Seen (41, 4) = 2
             and then E4_B3 (41, 4) = 2,
             "SoM: Train Data with a brake percentage of 300 are refused "
             & "(A.3.11)");
      Driver_SoM (L1_Code);
      Check (Onboard_Field (1) = 1 + 2 + 4 + 8 and then ML (2) = L1_Code,
             "SoM: the driver ID, the Train Data, level 1, the train "
             & "running number valid (5.4.3.2 S1, S2, S12, S13; MSG_ONBOARD)");
      Check (ML (1) = SB_Code and then ML (3) = SR_Code
             and then E4_Seen (41, 6) = 1
             and then E4_B3 (41, 6) = Mode_T'Pos (M_SR),
             "SoM: 'Start' in level 1 asks to acknowledge SR (5.4.3.2 S20 "
             & "c, S24; 4.7.2 'Ackn of Staff Resp. mode')");
      Send (Ack_Of (1));
      Check (ML (1) = SR_Code and then ML (3) = No_Code
             and then Onboard_Field (6) = 0
             and then E4_Seen (41, 9) = 1
             and then E4_B3 (41, 9) = Mode_T'Pos (M_SR)
             and then JRU_Mode = Mode_T'Pos (M_SR),
             "SoM: SR acknowledged, the mission starts in SR (4.6.3 [8], "
             & "5.4.6.1), the start of mission ends (5.4.3.2.1)");
      --  the supervision runs before the mode machine (doc/EVC-PLAN.md
      --  §2): the ceiling of the new mode from the next cycle on
      Stand_X (100);
      Check (Speed_Frame.V_Perm = 40,
             "SR: the SR mode speed limit is V_NVSTFF, 40 km/h (4.4.11.1.3 "
             & "a, 4.4.11.1.6.2), got" & Img (Speed_Frame.V_Perm));
      Group_With_MA (10, 100, (500, 400));
      Run_X (11_000);
      Stand_X (100);
      Check (ML (1) = FS_Code and then Plan_Frames > 0
             and then Speed_Frame.V_Perm = 100,
             "FS at the MA of level 1 with its SSP and gradients (4.6.3 "
             & "[32], 4.4.9.1.1), the planning shown (4.7.2)");
      Check (E4_Seen (41, 10) = 0 and then Last_TIU / 256 mod 2 = 0,
             "SR -> FS ends no mission (5.5.2)");
      Check (SS_Seen (6) = 1 and then SS_Ended (6) = 0,
             "FS: SSP and gradient from the group on, not for the whole "
             & "train: 'Entering FS' (4.4.9.1.4, MSG_SYSTEM_STATUS 6)");
      Run_X (30_000);
      Check (SS_Ended (6) = 0, "FS: 'Entering FS' while the rear end is "
             & "in rear of the group");
      Run_X (35_000);
      Check (SS_Ended (6) = 1 and then ML (1) = FS_Code,
             "FS: 'Entering FS' ends once SSP and gradient are known for "
             & "the whole length of the train, 200 m (4.4.9.1.4)");
   end Scenario_E4_SoM_Level_1;

   --  3.18.3.3.1, 3.14.1.5: after the start of mission (UN, level 0) the
   --  driver selects 'Train data' (DMI action 21); a movement while the
   --  Train Data are modified commands the emergency brake, released at
   --  standstill after the acknowledgement (DMI kind 5); the entered
   --  Train Data end the modification, a movement then brakes nothing
   procedure Scenario_Train_Data_Movement is
   begin
      Mission (L0_Code);
      Send (Action (21));
      Check (EVC_Core.Mode = EVC_Modes.M_UN
             and then EVC_Mission.Modifying_Train_Data
             and then not Cmd.EB,
             "Train Data movement: 'Train data' selected in UN, the "
             & "modification watched (3.18.3.3.1)");
      Run_X (Train_Cm + 300, 100);
      Check (Cmd.EB
             and then Cmd.Reasons (EVC_Brake_Commands.Data_Entry_Movement),
             "Train Data movement: a movement commands the brake "
             & "(3.18.3.3.1)");
      Check (SS_Seen (9) = 1 and then SS_Ended (9) = 0,
             "Train Data movement: 'Runaway movement' shown (3.18.3.3.1, "
             & "DMI system status messages: entry 9 started by 3.18.3.3.1)");
      Input (DMI, Ack_Of (5));
      Run_X (Train_Cm + 100, 100);
      Check (Cmd.EB, "Train Data movement: no release while moving "
             & "(3.14.1.5)");
      Stand_X (300);
      Check (Cmd.EB and then Cmd.Ack_Required,
             "Train Data movement: at standstill the acknowledgement is "
             & "asked (3.14.1.9)");
      Send (Ack_Of (5));
      Check (not Cmd.EB
             and then not Cmd.Reasons
                            (EVC_Brake_Commands.Data_Entry_Movement),
             "Train Data movement: released at standstill after the "
             & "acknowledgement (3.14.1.5)");
      Check (SS_Ended (9) = 1,
             "Train Data movement: 'Runaway movement' ended with the "
             & "release (3.14.1.5)");
      Send (Train_Entry (200, 135, 160));
      Run_X (Train_Cm + 300, 100);
      Check (not EVC_Mission.Modifying_Train_Data and then not Cmd.EB,
             "Train Data movement: the entered Train Data end the "
             & "modification, a movement brakes nothing");
   end Scenario_Train_Data_Movement;

   --  3.18.3.3.1, B220: the Train data window left without the data (DMI
   --  driver action 22) ends the modification: a movement then brakes
   --  nothing
   procedure Scenario_Train_Data_Left is
   begin
      Mission (L0_Code);
      Send (Action (21));
      Check (EVC_Mission.Modifying_Train_Data,
             "Train Data left: 'Train data' selected, the modification "
             & "watched (3.18.3.3.1)");
      Send (Action (22));
      Check (not EVC_Mission.Modifying_Train_Data,
             "Train Data left: the window left without the data ends the "
             & "modification (3.18.3.3.1, action 22, B220)");
      Run_X (Train_Cm + 300, 100);
      Check (not Cmd.EB
             and then not Cmd.Reasons
                            (EVC_Brake_Commands.Data_Entry_Movement),
             "Train Data left: a movement after the window was left brakes "
             & "nothing (3.18.3.3.1)");
   end Scenario_Train_Data_Left;

   --  4.4.11.1.5.1, 4.4.11.1.5: a movement while the driver enters the SR
   --  speed / distance limits (DMI driver action 23 the window opened,
   --  24 left without the data) commands the brake
   procedure Scenario_SR_Data_Movement is
   begin
      Mission (L1_Code);
      Check (ML (1) = SR_Code, "SR data movement: the mission starts in SR");
      Send (Action (23));
      Check (EVC_Mission.Entering_SR_Data,
             "SR data movement: the SR speed / distance window opened, the "
             & "entry watched (4.4.11.1.5.1)");
      Send (Action (24));
      Check (not EVC_Mission.Entering_SR_Data,
             "SR data movement: the window left without the data ends the "
             & "entry (4.4.11.1.5.1)");
      Send (Action (23));
      Run_X (Train_Cm + 300, 100);
      Check (Cmd.EB
             and then Cmd.Reasons (EVC_Brake_Commands.Data_Entry_Movement),
             "SR data movement: a movement during the entry commands the "
             & "brake (4.4.11.1.5.1)");
      Stand_X (300);
      Send (Ack_Of (5));
      Send (SR_Entry (40, 500));
      Check (not EVC_Mission.Entering_SR_Data and then not Cmd.EB,
             "SR data movement: released at standstill after the "
             & "acknowledgement (3.14.1.5), the entered data end the entry");
   end Scenario_SR_Data_Movement;

   --  4.12.1.2 Table, the rows "Train movement detected while the driver
   --  is entering SR speed/distance limits" (R in FS) and "... while the
   --  driver is modifying or revalidating the Train Data" (M in FS): in
   --  SR, the brake of a movement during the SR entry is revoked when
   --  the MA of a level 1 group gives FS while moving (4.6.3 [31]), the
   --  brake of a movement during the Train Data entry is kept
   procedure Scenario_SR_Data_Brake_Revoked is
      Shown, Ended : Natural;
   begin
      Mission (L1_Code);
      Group_With_MA (10, 100, (500, 400));
      Send (Action (23));
      Run_X (5_000, 100);
      Shown := SS_Seen (9);
      Ended := SS_Ended (9);
      Check (EVC_Core.Mode = EVC_Modes.M_SR and then Cmd.EB
             and then Cmd.Reasons (EVC_Brake_Commands.Data_Entry_Movement),
             "SR data brake revoked: a movement during the SR entry "
             & "commands the brake (4.4.11.1.5.1)");
      Run_X (11_000);
      --  the supervision runs before the mode machine: the commands of
      --  the new mode from the next cycle on
      Run_X (13_000);
      Check (EVC_Core.Mode = EVC_Modes.M_FS
             and then not Cmd.Reasons
                            (EVC_Brake_Commands.Data_Entry_Movement)
             and then not Cmd.EB,
             "SR data brake revoked: FS entered while moving revokes the "
             & "brake of the SR entry (4.12.1.2 Table: R in FS); mode "
             & Mode_T'Image (EVC_Core.Mode) & " reason "
             & Boolean'Image (Cmd.Reasons
                                (EVC_Brake_Commands.Data_Entry_Movement))
             & " EB " & Boolean'Image (Cmd.EB) & " SR entry "
             & Boolean'Image (EVC_Mission.Entering_SR_Data));
      Check (SS_Seen (9) = Shown and then SS_Ended (9) = Ended + 1,
             "SR data brake revoked: 'Runaway movement' ended with the "
             & "reason revoked (DMI Table 68, 4.12.1.2)");
      Mission (L1_Code);
      Group_With_MA (10, 100, (500, 400));
      Send (Action (21));
      Run_X (5_000, 100);
      Run_X (13_000);
      Check (EVC_Core.Mode = EVC_Modes.M_FS
             and then Cmd.Reasons (EVC_Brake_Commands.Data_Entry_Movement)
             and then Cmd.EB,
             "SR data brake revoked: the brake of a movement during the "
             & "Train Data entry in SR is maintained in FS (4.12.1.2 "
             & "Table: M in FS); mode " & Mode_T'Image (EVC_Core.Mode));
   end Scenario_SR_Data_Brake_Revoked;

   --  5.4.3.2 S22, S23, 5.4.5.3 h (level 2 without a session): the mode
   --  proposed after 'Start' in levels 0, NTC and 2; UN (4.4.10), SN
   --  (4.4.17); 4.6.3 [58], [60]
   procedure Scenario_E4_SoM_Other_Levels is
   begin
      Start_E4;
      Driver_SoM (L0_Code);
      Check (ML (2) = L0_Code and then ML (3) = UN_Code,
             "SoM: 'Start' in level 0 asks to acknowledge UN (5.4.3.2 S23)");
      Send (Ack_Of (1));
      Check (ML (1) = UN_Code and then E4_B3 (41, 9) = Mode_T'Pos (M_UN),
             "SoM: UN acknowledged, the mission starts in UN (4.6.3 [60], "
             & "5.4.6.1)");
      Stand_X (100);
      Check (Speed_Frame.V_Perm = 100,
             "UN: the ceiling speed is the lower of V_NVUNFIT 100 km/h and "
             & "V_MAXTRAIN 160 km/h (4.4.10.1.2), got"
             & Img (Speed_Frame.V_Perm));

      Start_E4;
      Driver_SoM (NTC_Code);
      Check (ML (2) = NTC_Code and then ML (3) = SN_Code,
             "SoM: 'Start' in level NTC asks to acknowledge SN (5.4.3.2 "
             & "S22)");
      Send (Ack_Of (1));
      Check (ML (1) = SN_Code,
             "SoM: SN acknowledged in level NTC (4.6.3 [58])");

      Start_E4;
      Driver_SoM (L2_Code);
      Check (ML (2) = L2_Code and then ML (3) = SR_Code,
             "SoM: 'Start' in level 2 without a session asks to "
             & "acknowledge SR (5.4.5.3 h, 5th bullet; the radio is E5)");

      --  an acknowledgement of another kind is not the mode's
      Send (Ack_Of (0));
      Check (ML (1) = SB_Code and then ML (3) = SR_Code,
             "SoM: an acknowledgement of a level transition does not "
             & "acknowledge the mode proposed");
   end Scenario_E4_SoM_Other_Levels;

   --  4.4.11.1.5: the driver's SR speed limit and distance at standstill;
   --  4.4.11.1.3 b), 4.4.11.1.3.1 b): the distance from the entry; 4.6.3
   --  [42]: beyond it, Trip
   procedure Scenario_E4_SR_Distance is
      TR_At : Integer_64 := -1;
   begin
      Mission (L1_Code);
      Send (SR_Entry (30, 150));
      Stand_X (100);
      Check (Speed_Frame.V_Perm = 30 and then E4_Seen (41, 11) = 1,
             "SR: the driver's SR speed limit 30 km/h applies (4.4.11.1.5, "
             & "4.4.11.1.6.3), got" & Img (Speed_Frame.V_Perm));
      Speed_Cms := 500;
      while Train_Cm < 30_000 and then TR_At < 0 loop
         Step_X (500);
         if ML (1) = TR_Code then
            TR_At := Train_Cm;
         end if;
      end loop;
      Check (TR_At > 15_000 and then TR_At <= 16_000,
             "SR: the estimated front end beyond the SR distance of 150 m "
             & "trips the train (4.6.3 [42]) at"
             & Integer_64'Image (TR_At) & " cm");

      --  the entry is refused while moving or out of SR
      Mission (L1_Code);
      Speed_Cms := 500;
      Feed_X (500);
      Input (DMI, SR_Entry (25, 100));
      Sample (1);
      Cycle_X;
      Check (E4_Seen (41, 4) = 1 and then E4_B3 (41, 4) = 3
             and then Speed_Frame.V_Perm = 40,
             "SR: the SR data entered while moving are refused "
             & "(4.4.11.1.5: only at standstill)");
   end Scenario_E4_SR_Distance;

   --  4.4.11.1.3.1 a): the national SR distance is supervised from where
   --  SR was entered; national values taken in SR (packet 3) give its end
   --  from there (4.4.11.1.6.2 at the entry), a target of the supervision
   --  with zero speed (3.13.8.2.1 d), 3.13.8.3.3, 3.13.10.4.13.1) before
   --  the trip at it (4.6.3 [42])
   procedure Scenario_SR_National_Distance is
      NV       : Sim_Telegrams.T3.Packet_T :=
        Sim_Telegrams.National_Values (123);
      TR_At    : Integer_64 := -1;
      TSM_Seen : Boolean := False;
      EB_In_SR : Boolean := False;
   begin
      Mission (L1_Code);
      Stand_X (100);
      Check (ML (1) = SR_Code and then not EVC_Mission.SR_Distance.Active
             and then not In_TSM,
             "SR national: D_NVSTFF infinite at the entry of SR, no SR "
             & "distance, ceiling speed monitoring (4.4.11.1.6.2)");
      NV.D_NVSTFF := 400;
      Add_Group (Group (10, 100));
      Carry (1, 0, NV);
      Speed_Cms := 500;
      while Train_Cm < 60_000 and then TR_At < 0 loop
         Step_X (500);
         if ML (1) = SR_Code then
            TSM_Seen := TSM_Seen or else In_TSM;
            EB_In_SR := EB_In_SR or else Cmd.EB;
         elsif ML (1) = TR_Code then
            TR_At := Train_Cm;
         end if;
      end loop;
      Check (TSM_Seen and then EB_In_SR,
             "SR national: the end of the SR distance a target, target "
             & "speed monitoring and its intervention before it "
             & "(3.13.8.2.1 d), 3.13.8.3.3, 3.13.10.4.13.1)");
      Check (TR_At > 40_000 and then TR_At <= 41_000,
             "SR national: D_NVSTFF 400 m taken at 100 m counts from the "
             & "entry of SR (4.4.11.1.3.1 a): the trip at"
             & Integer_64'Image (TR_At) & " cm (4.6.3 [42])");
   end Scenario_SR_National_Distance;

   --  3.18.4.6.2.1, 3.18.4.6.3: the driver's adhesion choice (DMI action
   --  9) taken when the national value Q_NVDRIVER_ADHES permits it, reset
   --  to non slippery when new national values no longer permit it;
   --  3.18.4.6.2.3: the driver informed (MSG_STATUS adhesion, ST02)
   procedure Scenario_Driver_Adhesion is
      NV : Sim_Telegrams.T3.Packet_T := Sim_Telegrams.National_Values (123);
      F  : constant EVC_DMI_Port.Status_Frame_T :=
        EVC_DMI_Port.Status_Frame (0, 0, 0, 0, Slippery => True);
   begin
      Check (F (8) = 1 and then EVC_DMI_Port.Status_Frame (0, 0, 0, 0) (8)
                                = 0,
             "adhesion: MSG_STATUS carries the driver's slippery rail "
             & "(3.18.4.6.2.3)");
      Mission (L1_Code);
      Stand_X (100);
      Send (Action (9, 1));
      Check (not EVC_Stored_Information.Driver_Slippery_Rail,
             "adhesion: slippery rail refused while Q_NVDRIVER_ADHES is 0 "
             & "(3.18.4.6.2.1)");
      NV.Q_NVDRIVER_ADHES := 1;
      Add_Group (Group (10, 50));
      Carry (1, 0, NV);
      Speed_Cms := 500;
      while Train_Cm < 6_000 loop
         Step_X (500);
      end loop;
      Send (Action (9, 1));
      Check (EVC_Stored_Information.Driver_Slippery_Rail,
             "adhesion: slippery rail selected by the driver, permitted by "
             & "Q_NVDRIVER_ADHES 1, also while running (3.18.4.6.2)");
      Send (Action (9, 0));
      Check (not EVC_Stored_Information.Driver_Slippery_Rail,
             "adhesion: non slippery rail selected (3.18.4.6.3)");
      Send (Action (9, 1));
      NV.Q_NVDRIVER_ADHES := 0;
      Add_Group (Group (20, 100));
      Carry (2, 0, NV);
      while Train_Cm < 11_000 loop
         Step_X (500);
      end loop;
      Check (not EVC_Stored_Information.Driver_Slippery_Rail,
             "adhesion: national values that no longer permit the driver's "
             & "choice reset it to non slippery rail (3.18.4.6.2.1)");
   end Scenario_Driver_Adhesion;

   --  3.18.3.7 a): the Train Data changed in the axle load category at
   --  standstill, the MA shortened to the train (A.3.4.1.2 j); the same
   --  Train Data again shorten nothing. 3.18.4.1.2: the driver ID changed
   --  while running only while M_NVDERUN permits it; 3.18.3.2 h): the
   --  airtight entry kept
   procedure Scenario_Train_Data_Categories is
      use type ETCS_Variables.M_AIRTIGHT_T;
      use type ETCS_Variables.M_AXLELOADCAT_T;
      use type EVC_Movement_Authority.MA_T;
      M0 : EVC_Movement_Authority.MA_T;
      NV : Sim_Telegrams.T3.Packet_T := Sim_Telegrams.National_Values (123);
      Deleted : Boolean;
      function Entry_With (Axle_Load : Byte) return Byte_Array is
        (Frame (EVC_DMI_Port.MSG_DRIVER_DATA,
                Byte_Array'(1 => 2)
                & U16 (200) & U16 (135) & U16 (160) & Byte_Array'(1 => 2)
                & U16 (4) & Byte_Array'(Axle_Load, 1, 1)));
   begin
      Mission (L1_Code);
      Group_With_MA (10, 50, (1 => 1_000));
      Speed_Cms := 500;
      while Train_Cm < 6_000 loop
         Step_X (500);
      end loop;
      Input (DMI, Text_Entry (0, "4321"));
      Step_X (500);
      Check (EVC_Mission.Driver_ID.Length = 4
             and then EVC_Mission.Driver_ID.Chars (1) = Character'Pos ('4'),
             "train data: the driver ID changed while running, M_NVDERUN "
             & "1 (3.18.4.1.2)");
      NV.M_NVDERUN := 0;
      Add_Group (Group (20, 100));
      Carry (2, 0, NV);
      while Train_Cm < 11_000 loop
         Step_X (500);
      end loop;
      Input (DMI, Text_Entry (0, "9999"));
      Step_X (500);
      Check (EVC_Mission.Driver_ID.Chars (1) = Character'Pos ('4'),
             "train data: the driver ID refused while running, M_NVDERUN "
             & "0 (3.18.4.1.2)");
      Speed_Cms := 0;
      Stand_X (2_000);
      Send (Text_Entry (0, "9999"));
      Check (EVC_Mission.Driver_ID.Chars (1) = Character'Pos ('9'),
             "train data: the driver ID changed at standstill");
      M0 := EVC_Movement_Authority.MA;
      Send (Entry_With (0));
      Stand_X (200);
      Check (EVC_Movement_Authority.MA_Present
             and then EVC_Movement_Authority.MA = M0
             and then EVC_Train_Data.Categories.Airtight = 1,
             "train data: the same categories entered again: the MA kept "
             & "(3.18.3.7); airtight taken (3.18.3.2 h)");
      Send (Entry_With (2));
      Deleted := EVC_Stored_Information.MA_Timer_Deletion;
      for I in 1 .. 2 loop
         Stand_X (100);
         Deleted := Deleted or else EVC_Stored_Information.MA_Timer_Deletion;
      end loop;
      Check (EVC_Train_Data.Categories.Axle_Load = 2
             and then EVC_Movement_Authority.MA /= M0,
             "train data: the axle load category changed at standstill: "
             & "the MA shortened to the train (3.18.3.7 a), A.3.4.1.2 j)");
      Check (Deleted,
             "train data: the shortening of j) asks for an MA "
             & "(3.8.2.5.1, EVC_Stored_Information.MA_Timer_Deletion)");
   end Scenario_Train_Data_Categories;

   --  3.18.4.2.5: a table of trackside supported levels applicable (an
   --  immediate order to level 1 alone): the driver's selection of level
   --  2 at standstill refused; level 0, in no table, refused too
   procedure Scenario_Driver_Level_Table is
   begin
      Mission (L1_Code);
      Group_With_MA (10, 50, (1 => 1_000));
      Carry (Track_N, 0, Order_41 ((1 => Lv_1), Order_Now));
      Run_X (6_000);
      Stand_X (2_000);
      Check (ML (2) = L1_Code, "level table: level 1 by the order");
      Send (Action (11, L2_Code));
      Check (ML (2) = L1_Code,
             "level table: level 2 selected by the driver, not in the "
             & "applicable table: refused (3.18.4.2.5)");
      Send (Action (11, L0_Code));
      Check (ML (2) = L1_Code,
             "level table: level 0 refused likewise (3.18.4.2.5)");
   end Scenario_Driver_Level_Table;

   --  5.10: an announcement to level 0 with its acknowledgement area
   --  (5.10.1.3, 5.10.4.1 a), the transition at the location (5.10.1.5)
   --  with FS -> UN (4.6.3 [21]) and its deletions (4.10), the service
   --  brake after T_ACK (5.10.4.2) released by the acknowledgement; then
   --  an immediate order back to level 1 with an MA in the same message
   --  (4.8.1.3, 4.6.3 [25])
   procedure Scenario_E4_Level_Transition_0 is
      Asked_At, Switched_At : Integer_64 := -1;
   begin
      Mission (L1_Code);
      Group_With_MA (10, 100, (900, 400));
      Add_Group (Group (20, 300));
      Carry (2, 0, Order_41 ((1 => Lv_0), 400, Ack_M => 150));
      Run_X (31_000);
      Check (ML (1) = FS_Code and then ML (4) = L0_Code
             and then ML (5) = 0 and then E4_Seen (40, 2) = 1,
             "level: the announcement of level 0 is stored and shown "
             & "(5.10.1.3, 4.7.2 'Level transition announcement')");
      while Train_Cm < 80_000 and then Switched_At < 0 loop
         Step_X (500);
         if Asked_At < 0 and then ML (5) = 1 then
            Asked_At := Train_Cm;
         end if;
         if ML (2) = L0_Code then
            Switched_At := Train_Cm;
         end if;
      end loop;
      --  the acknowledgement area starts 150 m in rear of 700 m: the max
      --  safe front end (the antenna 3 m behind the front, 20 per mille
      --  of over-reading) passes 550 m before the antenna does
      Check (Asked_At > 50_000 and then Asked_At < 55_000,
             "level: the acknowledgement asked when the max safe front end "
             & "enters the area (5.10.4.1 a) at"
             & Integer_64'Image (Asked_At) & " cm");
      Check (Switched_At > 69_000 and then Switched_At <= 70_000
             and then ML (1) = UN_Code and then ML (5) = 1
             and then E4_B3 (40, 1) = Level_T'Pos (L0)
             and then E4_B4 (40, 1) = 2,
             "level: level 0 at the transition location, passed by the "
             & "estimated front end (5.10.1.5), FS -> UN (4.6.3 [21]), the "
             & "acknowledgement still asked, at"
             & Integer_64'Image (Switched_At) & " cm");
      Stand_X (100);
      Check (Plan_Frames > 0 and then Find_DMI (EVC_DMI_Port.MSG_PLANNING) = 0
             and then Speed_Frame.V_Perm = 100,
             "level: UN deletes the MA and the track description (4.10), "
             & "no planning, the ceiling V_NVUNFIT (4.4.10.1.2)");
      Stand_X (5_000);
      Check (Last_TIU = 2 + 256 * 32 and then Last_Brake = 3
             and then E4_Seen (40, 6) = 1,
             "level: not acknowledged within T_ACK, the service brake "
             & "(5.10.4.2), MSG_STATUS brake 3: released with the "
             & "acknowledgement");
      Send (Ack_Of (0));
      Check (Last_TIU = 0 and then ML (5) = 0 and then ML (4) = No_Code
             and then Last_Brake = 0 and then E4_Seen (40, 5) = 1,
             "level: the acknowledgement releases the service brake");

      --  back to level 1: an immediate order with an MA, SSP and
      --  gradients in the same message (4.8.1.3: evaluated in level 1)
      Group_With_MA (30, 900, (900, 400));
      Carry (Track_N, 0, Order_41 ((1 => Lv_1), Order_Now));
      Run_X (91_000);
      Check (ML (2) = L1_Code and then ML (1) = FS_Code
             and then ML (5) = 0,
             "level: an immediate order to level 1 with an MA: UN -> FS "
             & "(4.6.3 [25]), no acknowledgement (5.10.4.1 table)");
   end Scenario_E4_Level_Transition_0;

   --  4.12.1.2 a), 5.10.4.2: SH entered while the acknowledgement of level
   --  0 is asked and its service brake applied: the brake reason revoked
   --  for good, the acknowledgement still asked and taken in SH
   --  (SUBSET-076 4080300_04: level 0 and SH at once, acknowledged in SH)
   procedure Scenario_E4_Level_0_Ack_In_SH is
   begin
      Mission (L1_Code);
      Group_With_MA (10, 100, (900, 400));
      Add_Group (Group (20, 300));
      Carry (2, 0, Order_41 ((1 => Lv_0), 400, Ack_M => 150));
      Run_X (71_000);
      Stand_X (100);
      Stand_X (5_000);
      Check (ML (2) = L0_Code and then ML (1) = UN_Code
             and then Last_TIU = 2 + 256 * 32 and then ML (5) = 1,
             "level ack in SH: level 0 not acknowledged within T_ACK, the "
             & "service brake in UN (5.10.4.2)");
      Send (Action (7));
      Stand_X (500);
      Check (JRU_Mode = Mode_T'Pos (M_SH) and then Last_TIU = 0
             and then ML (5) = 1,
             "level ack in SH: SH revokes the brake reason 'Change to level "
             & "0 not acknowledged' (4.12.1.2 a), the acknowledgement is "
             & "still asked");
      Stand_X (6_000);
      Check (Last_TIU = 0 and then ML (5) = 1,
             "level ack in SH: no brake again after T_ACK (4.12.1.2 a)");
      Send (Ack_Of (0));
      Stand_X (100);
      Check (ML (5) = 0 and then Last_TIU = 0,
             "level ack in SH: the acknowledgement taken in SH (5.10.4.1)");
   end Scenario_E4_Level_0_Ack_In_SH;

   --  3.13.10.2.3, 5.10.4.2: on a train without an on-board interface
   --  with the service brake, the service brake of the level transition
   --  not acknowledged within T_ACK is the emergency brake, released by
   --  the acknowledgement (the configuration stays over Initialise)
   procedure Scenario_Level_Ack_No_SB_Interface is
      C : EVC_Config.Config_T := EVC_Config.Default;
   begin
      C.Supervision.Service_Brake_Command := False;
      EVC_Core.Initialise;
      EVC_Core.Configure (EVC_Config.Encode (C));
      Mission (L1_Code);
      Check (EVC_Core.Configured
             and then not EVC_Core.Configuration.Supervision
                            .Service_Brake_Command,
             "no SB interface: the configuration without the service brake "
             & "command (3.13.2.2.7.1)");
      Group_With_MA (10, 100, (900, 400));
      Add_Group (Group (20, 300));
      Carry (2, 0, Order_41 ((1 => Lv_0), 400, Ack_M => 150));
      Run_X (71_000);
      Stand_X (100);
      Stand_X (5_000);
      Check (ML (2) = L0_Code and then ML (5) = 1
             and then Last_TIU = Integer (TIU_EBC) + 256 * 32,
             "no SB interface: level 0 not acknowledged within T_ACK, the "
             & "emergency brake instead of the service brake (3.13.10.2.3, "
             & "5.10.4.2), TIU" & Integer'Image (Last_TIU));
      Send (Ack_Of (0));
      Check (Last_TIU = 0 and then ML (5) = 0,
             "no SB interface: the acknowledgement releases it "
             & "(3.14.1.7.3)");
      EVC_Core.Initialise;
      EVC_Core.Configure (EVC_Config.Encode (EVC_Config.Default));
   end Scenario_Level_Ack_No_SB_Interface;

   --  3.14.1.2, 5.10.4.2: the service brake of the level transition not
   --  acknowledged within T_ACK, commanded alone, while the train keeps
   --  its speed; the national values inhibit the service brake feedback
   --  (Q_NVSBFBPERM 0, A.3.10.2): the on-board has no information that
   --  the service brake is applied, 3.14.1.2 is not judged, no emergency
   --  brake; the acknowledgement releases the service brake
   procedure Scenario_Level_Ack_SB_No_Feedback is
      EB_At : Integer_64 := -1;
      SB_On : Boolean := False;
   begin
      Mission (L1_Code);
      Group_With_MA (10, 100, (900, 400));
      Add_Group (Group (20, 300));
      Carry (2, 0, Order_41 ((1 => Lv_0), 400, Ack_M => 150));
      Run_X (71_000);
      Check (ML (2) = L0_Code and then ML (5) = 1 and then Last_TIU = 0,
             "SB no feedback: level 0 at the transition location, the "
             & "acknowledgement asked, no brake yet");
      while Train_Cm < 101_000 and then EB_At < 0 loop
         Step_X (100);
         if Last_TIU mod 4 = Integer (TIU_SBC) then
            SB_On := True;
         end if;
         if Last_TIU mod 2 = Integer (TIU_EBC) then
            EB_At := Train_Cm;
         end if;
      end loop;
      Check (SB_On and then EB_At < 0
             and then Last_TIU mod 4 = Integer (TIU_SBC)
             and then (Last_TIU / 256 / Integer (TIU_Reason_Level_Ack))
                      mod 2 = 1,
             "SB no feedback: the level's service brake for 30 s of the "
             & "train keeping its speed, no emergency brake (3.14.1.2 not "
             & "judged without the feedback, A.3.10.2), TIU"
             & Integer'Image (Last_TIU) & ", EB at"
             & Integer_64'Image (EB_At) & " cm");
      Stand_X (100);
      Send (Ack_Of (0));
      Stand_X (100);
      Check (Last_TIU = 0 and then ML (5) = 0,
             "SB no feedback: the acknowledgement releases the service "
             & "brake (3.14.1.7.3)");
   end Scenario_Level_Ack_SB_No_Feedback;

   --  5.10.4.1.3: a new announcement to the level of one the driver
   --  acknowledged keeps the acknowledgement only when its area is
   --  entered upon the receipt; an area ahead asks again (found by
   --  SUBSET-076 5100400_09)
   procedure Scenario_E4_Level_Ack_Again is
      Asked_Again : Boolean := False;
   begin
      Mission (L1_Code);
      Group_With_MA (10, 100, (900, 400));
      Add_Group (Group (20, 300));
      Carry (2, 0, Order_41 ((1 => Lv_0), 600, Ack_M => 300));
      Add_Group (Group (30, 650));
      Carry (3, 0, Order_41 ((1 => Lv_0), 250, Ack_M => 150));
      Add_Group (Group (40, 800));
      Carry (4, 0, Order_41 ((1 => Lv_0), 100, Ack_M => 150));
      Run_X (61_000);
      Check (ML (5) = 1,
             "level: the acknowledgement asked in the area at 600 m "
             & "(5.10.4.1 a)");
      Send (Ack_Of (0));
      Run_X (70_000);
      Check (ML (5) = 0,
             "level: acknowledged; the new announcement at 650 m to the "
             & "same level, its area at 750 m, asks nothing yet");
      while Train_Cm < 79_000 loop
         Step_X (500);
         Asked_Again := Asked_Again or else ML (5) = 1;
      end loop;
      Check (Asked_Again,
             "level: its area entered after the receipt asks the driver "
             & "again (5.10.4.1.3 applies only to an area entered upon the "
             & "receipt)");
      Send (Ack_Of (0));
      Run_X (85_000);
      Check (ML (5) = 0 and then ML (2) = L1_Code,
             "level: the announcement at 800 m, its area already entered, "
             & "asks nothing again (5.10.4.1.3)");
   end Scenario_E4_Level_Ack_Again;

   --  5.10.3.14: the conditional order; 4.6.3 [39]: level 1 without an
   --  MA trips; 5.10.2.4, 5.10.2.7: the level selected from the table
   procedure Scenario_E4_Level_Orders is
   begin
      Mission (L0_Code);
      Add_Group (Group (10, 100));
      Carry (1, 0, Order_46 ((Lv_0, Lv_1)));
      Add_Group (Group (20, 200));
      Carry (2, 0, Order_46 ((1 => Lv_1)));
      Run_X (11_000);
      Check (ML (2) = L0_Code and then ML (1) = UN_Code,
             "level: a conditional order that lists the current level "
             & "changes nothing (5.10.3.14.2)");
      Run_X (21_000);
      Check (ML (2) = L1_Code and then ML (1) = TR_Code
             and then E4_B4 (40, 1) = 3,
             "level: one that does not, as an immediate order "
             & "(5.10.3.14.3); level 1 without an MA: Trip (4.6.3 [39])");

      Mission (L1_Code);
      Group_With_MA (10, 100, (900, 400));
      Add_Group (Group (20, 200));
      Carry (2, 0, Order_41 ((Lv_2, Lv_1), Order_Now));
      Add_Group (Group (30, 300));
      Carry (3, 0, Order_41
               ((ETCS_Variables.M_LEVELTR_Level_NTC_Specified_By, Lv_0),
                300, Ack_M => 100));
      Run_X (21_000);
      Check (ML (2) = L2_Code and then ML (1) = FS_Code,
             "level: of levels 2 and 1 the on-board selects level 2, "
             & "available with its radio (5.10.2.4, 5.10.2.4.1 a); the "
             & "level 1 MA supervised on (5.10.3.1.4)");
      Run_X (31_000);
      Check (ML (4) = L0_Code,
             "level: of levels NTC and 0 the one available, level 0, "
             & "announced (5.10.2.4, 5.10.2.4.1 b, 5.10.2.6)");
      Stand_X (100);
      Send (Action (11, L1_Code));
      Check (ML (4) = No_Code and then E4_Seen (40, 3) = 1
             and then E4_B4 (40, 3) = 0,
             "level: the driver's level at standstill deletes the order "
             & "(5.10.1.6.1, 5.10.3.15.1)");

      Mission (L1_Code);
      Group_With_MA (10, 100, (900, 400));
      Add_Group (Group (20, 200));
      Carry (2, 0, Order_41 ((1 => Lv_2), Order_Now));
      Run_X (21_000);
      Check (ML (2) = L2_Code,
             "level: none of the levels available, the transition to the "
             & "one of the lowest priority, level 2 (5.10.2.7)");
   end Scenario_E4_Level_Orders;

   --  4.8: the first filter (level), the third (mode); JRU event 32,
   --  change 15, the packet rejected
   procedure Scenario_E4_Acceptance is
      Rejected : Natural;
   begin
      --  in level 0 (UN) the SSP and the gradients of a balise group are
      --  rejected (4.8.3 [1] does not apply: no order to level 1)
      Mission (L0_Code);
      Add_Group (Group (10, 100));
      Carry (1, 0, SSP ((1 => (0, 100, True))));
      Carry (1, 0, Grad ((1 => (0, 0))));
      Run_X (11_000);
      Rejected := SI_Seen (SI.Info_Group, SI.Change_Filtered);
      Check (Rejected = 2,
             "acceptance: SSP and gradients of a balise group are rejected "
             & "in level 0 (4.8.3), got" & Img (Rejected));

      --  in SB, without valid Train Data, the MA is rejected (4.8.4 [4])
      Start_E4;
      Send (Text_Entry (0, "1234"));
      Send (Action (11, L1_Code));
      Group_With_MA (10, 100, (900, 400));
      Run_X (11_000);
      Check (SI_Seen (SI.Info_Group, SI.Change_Filtered) = 3
             and then ML (1) = SB_Code,
             "acceptance: in SB without valid Train Data the SSP, the "
             & "gradients and the MA are rejected (4.8.4 [4])");

      --  with valid Train Data and train running number accepted, and SB
      --  -> FS (4.6.3 [10])
      Start_E4;
      Send (Text_Entry (0, "1234"));
      Send (Action (11, L1_Code));
      Send (Train_Entry (200, 135, 160));
      Send (Text_Entry (1, "5678"));
      Group_With_MA (10, 100, (900, 400));
      Run_X (11_000);
      Check (ML (1) = FS_Code
             and then SI_Seen (SI.Info_Group, SI.Change_Filtered) = 0,
             "acceptance: in SB with valid Train Data and train running "
             & "number the MA is accepted (4.8.4 [4], [11]): SB -> FS "
             & "(4.6.3 [10])");

      --  every desk closed: nothing but the levels' and the national
      --  values' with a cab active (4.8.4 [2])
      Start_E4 (Cab => False);
      Add_Group (Group (10, 100));
      Carry (1, 0, Sim_Telegrams.National_Values (123));
      Run_X (11_000);
      Check (SI_Seen (SI.Info_Group, SI.Change_Filtered) = 1
             and then SI_Detail (SI.Info_Group, SI.Change_Filtered) = 3,
             "acceptance: in SB with no desk open the national values are "
             & "rejected (4.8.4 [2])");
   end Scenario_E4_Acceptance;

   --  4.6.3 [14], [3], [2]: Sleeping; [46], [47]: Non Leading with
   --  4.4.15.1.1.3; [1]: isolation from a mission
   procedure Scenario_E4_SL_NL_IS is
   begin
      Start_E4 (Cab => False);
      Check (ML (1) = SB_Code and then Onboard_Field (6) = 0,
             "SL: Stand By, no desk open: no start of mission (5.4.3.2 S0)");
      Signal (Sleeping_Requested, True);
      Stand_X (100);
      Check (ML (1) = SL_Code,
             "SL: sleeping requested at standstill with the desks closed "
             & "(4.6.3 [14], 4.4.6.1.5)");
      Signal (Sleeping_Requested, False);
      Stand_X (100);
      Check (ML (1) = SB_Code,
             "SL: sleeping no longer requested at standstill: SB (4.6.3 "
             & "[3], 4.4.6.1.8)");
      Signal (Sleeping_Requested, True);
      Stand_X (100);
      Signal (Cab_A_Active, True);
      Stand_X (100);
      Check (ML (1) = SB_Code and then Onboard_Field (6) = 2,
             "SL: a desk opened: SB (4.6.3 [2], 4.4.6.1.7), the start of "
             & "mission engaged");

      Start_E4;
      Send (Action (12));
      Check (ML (1) = SB_Code,
             "NL: not without the non-leading input (4.6.3 [46], "
             & "4.4.15.1.1.2)");
      Signal (Non_Leading_Permitted, True);
      Send (Action (12));
      Check (ML (1) = NL_Code and then E4_B3 (41, 9) = Mode_T'Pos (M_NL)
             and then Speed_Frame.V_Perm = 0,
             "NL: selected at standstill with the input: the mission starts "
             & "in NL (4.6.3 [46], 5.4.3.2 S10 E10, 5.4.6.1), no "
             & "supervision (4.4.15.1.2)");
      Signal (Non_Leading_Permitted, False);
      Stand_X (100);
      Check (SS_Seen (35) = 1 and then ML (1) = SB_Code
             and then E4_Seen (41, 10) = 1,
             "NL: the input lost: the driver informed (4.4.15.1.1.3, "
             & "MSG_SYSTEM_STATUS 35), SB at standstill (4.6.3 [47]), the "
             & "end of mission (5.5.2.1.1)");

      Mission (L0_Code);
      Send (Isolate);
      Check (ML (1) = IS_Code and then Last_TIU = 0,
             "IS: the driver isolates the on-board in UN (4.6.3 [1]), no "
             & "brake command (4.4.3.1.1)");
      Signal (Cab_A_Active, False);
      Signal (Sleeping_Requested, True);
      Stand_X (500);
      Check (ML (1) = IS_Code, "IS: nothing leaves Isolation (4.4.3.1.3)");
   end Scenario_E4_SL_NL_IS;

   --  4.4.6.1.6, 4.4.15.1.5, 4.4.20.1.10: a safety critical fault
   --  (EVC_Core.Enter_Failure) in SL, NL or PS is memorised: the on-board
   --  runs on, a TIU command record every cycle and no emergency brake,
   --  the JRU message 27 at each occurrence (SUBSET-027 4.2.4.27,
   --  4.3.1.1); in the cycle the mode is left by its transition (SL to SB
   --  4.6.3 [3], NL to SB [47], PS to SH [23]) the failure: SF
   --  (4.4.5.1.1, [13]) with the emergency brake record (4.4.5.1.2), then
   --  silence
   procedure Scenario_Fault_Memorised is
      Failure : constant TIU_Output_T :=
        TIU_Output (TIU_EBC, TIU_Reason_Failure);
      --  the record as Collect_E4 reads it into Last_TIU
      Failure_Code : constant Natural :=
        Natural (Failure (Failure'First))
        + 256 * (Natural (Failure (Failure'First + 1))
                 + 256 * Natural (Failure (Failure'First + 2)));
      None : constant Natural := Natural'Last;
      Base : Natural;

      --  ten cycles in M with the fault memorised
      procedure Runs (Name : String; M : Mode_T) is
         Running : Boolean := True;
      begin
         for I in 1 .. 10 loop
            Last_TIU := None;
            Stand_X (100);
            Running := Running and then not EVC_Core.Failed
              and then EVC_Core.Mode = M and then Last_TIU /= None
              and then Last_TIU mod 2 = 0;
         end loop;
         Check (Running and then EVC_Core.Fault_Memorised
                and then JRU_Seen (127) = Base + 1,
                Name & ": the fault memorised, ten cycles in " & M'Image
                & " each with a command record, no emergency brake "
                & "(4.4.6.1.6, 4.4.15.1.5, 4.4.20.1.10), the message 27 "
                & "once (SUBSET-027 4.2.4.27); TIU" & Img (Last_TIU));
      end Runs;

      --  the fault, the cycles in M, a second fault, then the transition
      --  given by Leave: the failure in that cycle
      procedure Fault (Name : String; M : Mode_T;
                       Leave : TIU_Signal_T; On : Boolean) is
      begin
         Check (EVC_Core.Mode = M, Name & ": in " & M'Image & ", mode "
                & EVC_Core.Mode'Image);
         Base := JRU_Seen (127);
         EVC_Core.Enter_Failure;
         Runs (Name, M);
         EVC_Core.Enter_Failure;
         Stand_X (100);
         Check (not EVC_Core.Failed and then EVC_Core.Fault_Memorised
                and then JRU_Seen (127) = Base + 2,
                Name & ": a second fault, still memorised, a second "
                & "message 27 (SUBSET-027 4.3.1.1)");
         Signal (Leave, On);
         Last_TIU := None;
         Stand_X (100);
         Check (EVC_Core.Failed and then EVC_Core.Mode = M_SF
                and then Last_TIU = Failure_Code,
                Name & ": the mode left, the failure in that cycle: SF "
                & "(4.4.5.1.1), the emergency brake record (4.4.5.1.2); "
                & "mode " & EVC_Core.Mode'Image & ", TIU" & Img (Last_TIU));
         Last_TIU := None;
         Stand_X (500);
         Check (Last_TIU = None and then JRU_Seen (127) = Base + 2,
                Name & ": silent after the failure");
      end Fault;
   begin
      Start_E4 (Cab => False);
      Signal (Sleeping_Requested, True);
      Stand_X (100);
      Fault ("fault in SL", M_SL, Sleeping_Requested, False);

      Start_E4;
      Signal (Non_Leading_Permitted, True);
      Send (Action (12));
      Fault ("fault in NL", M_NL, Non_Leading_Permitted, False);

      Start_E4;
      EVC_Core.Set_Mode_For_Test (M_SH, L1);
      Stand_X (100);
      Send (Action (19));
      Signal (Passive_Shunting_Permitted, True);
      Signal (Cab_A_Active, False);
      Stand_X (100);
      Fault ("fault in PS", M_PS, Cab_B_Active, True);
   end Scenario_Fault_Memorised;

   --  4.6.3 [84] (3.6.8.4): the odometer's safety threshold exceeded:
   --  System Failure, the emergency brake permanently (4.4.5.1.2)
   procedure Scenario_E4_Odometer_Failure is
      SF_At : Integer_64 := -1;
   begin
      Mission (L1_Code);
      Bound_Per_Mille := 350;
      while Train_Cm < 500_000 and then SF_At < 0 loop
         Step_X (1_000);
         if ML (1) = SF_Code then
            SF_At := Train_Cm;
         end if;
      end loop;
      Check (SF_At = 430_000 and then Last_TIU = 1 + 256 * 64
             and then Last_Brake = 1,
             "SF: the safety threshold of the odometer exceeded at 4300 m "
             & "(3.6.8.4, 4.6.3 [84]): the emergency brake (4.4.5.1.2), at"
             & Integer_64'Image (SF_At) & " cm");
      Stand_X (300);
      Check (ML (1) = SF_Code and then Last_TIU = 1 + 256 * 64,
             "SF: permanently");
   end Scenario_E4_Odometer_Failure;

   --  A.3.4.1.2 k): the desk closed during the start of mission; 4.10:
   --  the data of SB
   procedure Scenario_E4_Desk_Closed is
   begin
      Start_E4;
      Send (Text_Entry (0, "1234"));
      Send (Action (11, L1_Code));
      Send (Train_Entry (200, 135, 160));
      Send (Text_Entry (1, "5678"));
      Check (Onboard_Field (1) = 15 and then Onboard_Field (6) = 2,
             "desk: the mission data entered in the start of mission");
      Signal (Cab_A_Active, False);
      Stand_X (100);
      Check (Onboard_Field (6) = 0 and then Onboard_Field (1) = 4,
             "desk: closed during the start of mission: the driver ID, the "
             & "Train Data and the train running number to be revalidated, "
             & "the level kept (A.3.4.1.3 column k, 5.4.3.2.1)");
      Signal (Cab_A_Active, True);
      Send (Action (5));
      Check (Onboard_Field (6) = 2 and then ML (3) = No_Code,
             "desk: opened again, the start of mission engaged, 'Start' "
             & "needs the data revalidated (5.4.3.2 S1)");
      Send (Text_Entry (0, "1234"));
      Check (Onboard_Field (1) = 1,
             "desk: the driver ID revalidated with the position unknown: "
             & "D2 -> S2, the level valid -> invalid (5.4.3.3 'Following "
             & "D2')");
      Send (Action (11, L1_Code));
      Send (Train_Entry (200, 135, 160));
      Send (Action (5));
      Check (ML (3) = SR_Code,
             "desk: revalidated, 'Start' proposes SR again (5.4.3.2 S24)");
   end Scenario_E4_Desk_Closed;

   --  4.4.20.1.5 to 4.4.20.1.7, 4.6.3 [26]: "Continue Shunting on desk
   --  closure" (SH itself is the procedures half's: Set_Mode_For_Test)
   procedure Scenario_E4_Continue_Shunting is
   begin
      Start_E4;
      EVC_Core.Set_Mode_For_Test (M_SH, L1);
      Stand_X (100);
      Send (Action (19));
      Check (E4_Seen (41, 12) = 1 and then E4_B3 (41, 12) = 1,
             "PS: 'Continue Shunting on desk closure' in SH (4.4.20.1.5)");
      Signal (Passive_Shunting_Permitted, True);
      Signal (Cab_A_Active, False);
      Stand_X (100);
      Check (JRU_Mode = Mode_T'Pos (M_PS)
             and then Find_DMI (EVC_DMI_Port.MSG_MODE_LEVEL) = 0
             and then E4_Seen (41, 12) = 2,
             "PS: the desk closed with the passive shunting input: PS "
             & "(4.6.3 [26], 4.4.20.1.6), the function ended (4.4.20.1.7); "
             & "no MSG_MODE_LEVEL: the DMI has no PS");
      Signal (Cab_B_Active, True);
      Stand_X (100);
      Check (JRU_Mode = Mode_T'Pos (M_SH) and then EVC_Core.Mode = M_SH,
             "PS: desk B opened, back to SH at once (5.12.4.2.2, 4.6.3 "
             & "[23]); mode " & Mode_T'Image (EVC_Core.Mode));
   end Scenario_E4_Continue_Shunting;

   --  4.8.3, the rows "From RBC: No, Infill" (SUBSET-076 4080300_15 step
   --  61): level 0 in UN, the group 10 at 50 m announces level 1 at
   --  250 m; the group 20 at 100 m carries a packet 88 after a packet 136
   --  in its telegram (8.4.1.4.4: infill information), which the row
   --  Level Crossing information rejects in level 0 without exception
   --  (Infill: R); the same packet without the packet 136 is kept in the
   --  transition buffer (non-infill: R [1] [2], 4.8.3 [1]). The same
   --  for a linking (packet 5, a packet EVC_Position takes itself, kept
   --  by EVC_Stored_Information.Keep_Unit_Packets): Linking, Infill R in
   --  level 0, non-infill R [1]. And 4.8.3 [18], 3.11.6.5: in level 1 an
   --  infill packet 12 with V_MAIN zero is ignored (no trip order), the
   --  same packet without the packet 136 trips (3.11.6.4)
   procedure Scenario_Infill_Rejected is
      procedure Add_136 is
         P : ETCS_Track_Packets.P136.Packet_T;
         W : EVC_Test_Support.Writer_T;
         OK : Boolean;
      begin
         P.Q_DIR := 2;
         P.NID_BG := 30;
         ETCS_Track_Packets.P136.Encode (P, W, OK);
         Finish_Carry (Track_N, 0, W, OK);
      end Add_136;
      procedure Run (With_136 : Boolean; Linking : Boolean := False) is
         W : EVC_Test_Support.Writer_T;
         OK : Boolean;
      begin
         Start_X;
         EVC_Core.Set_Mode_For_Test (M_UN, L0);
         Add_Group (Group (10, 50));
         Carry (Track_N, 0, Sim_Telegrams.Level_Order (2, 250, 0));
         Add_Group (Group (20, 100));
         if With_136 then
            Add_136;
         end if;
         if Linking then
            ETCS_Track_Packets.P5.Encode
              (Sim_Telegrams.Linking ((1 => 400), (1 => 40)), W, OK);
            Finish_Carry (Track_N, 0, W, OK);
         else
            Carry (Track_N, 0,
                   Sim_Telegrams.Level_Crossing
                     (5, 300, 100, Guarded => False, Kmh => 0, Stop => True,
                      L_Stop_M => 20));
         end if;
         Run_X (12_000);
      end Run;
      procedure Run_Danger (With_136 : Boolean) is
      begin
         Start_X;
         EVC_Core.Set_Mode_For_Test (M_FS, L1);
         Add_Group (Group (20, 100));
         if With_136 then
            Add_136;
         end if;
         Carry (Track_N, 0, Sim_Telegrams.MA ((1 => 500), 0));
         Run_X (12_000);
      end Run_Danger;
   begin
      Run (With_136 => True);
      Check (SI.Balise_Buffered = 0
             and then SI_Seen (SI.Info_Group, SI.Change_Filtered) = 1
             and then SI_Detail (SI.Info_Group, SI.Change_Filtered) = 88,
             "acceptance: a packet 88 after a packet 136 in its telegram "
             & "is infill information, rejected in level 0 with level 1 "
             & "announced (4.8.3 Level Crossing information, Infill: R)");
      Run (With_136 => False);
      Check (SI.Balise_Buffered = 1
             and then SI_Seen (SI.Info_Group, SI.Change_Filtered) = 0,
             "acceptance: the packet 88 without a packet 136 is kept in "
             & "the transition buffer in level 0 with level 1 announced "
             & "(4.8.3 [1])");
      Run (With_136 => True, Linking => True);
      Check (SI.Balise_Buffered = 0,
             "acceptance: a linking after a packet 136 in its telegram is "
             & "infill information, not kept in level 0 with level 1 "
             & "announced (4.8.3 Linking, Infill: R)");
      Run (With_136 => False, Linking => True);
      Check (SI.Balise_Buffered = 1,
             "acceptance: the linking without a packet 136 is kept in the "
             & "transition buffer in level 0 with level 1 announced "
             & "(4.8.3 [1])");
      Run_Danger (With_136 => True);
      Check (SI_Seen (SI.Info_Signalling_Speed, SI.Change_Trip) = 0
             and then EVC_Core.Mode /= M_TR,
             "acceptance: an infill signalling related speed restriction "
             & "of zero is ignored in level 1 (4.8.3 [18], 3.11.6.5)");
      Run_Danger (With_136 => False);
      Check (SI_Seen (SI.Info_Signalling_Speed, SI.Change_Trip) = 1,
             "acceptance: the signalling related speed restriction of zero "
             & "without a packet 136 is a trip order (3.11.6.4)");
   end Scenario_Infill_Rejected;

   --  4.4.13.1.6: closing the desk in TR changes no mode, and no driver's
   --  interaction is taken while it is closed (the acknowledgement of the
   --  trip asked at standstill, 4.4.13.1.4), isolation excepted; the
   --  desk opened again, the acknowledgement leads to PT (4.6.3 [7])
   procedure Scenario_TR_Desk_Closed is
      PT_Code : constant := 13;
      NV : Sim_Telegrams.T3.Packet_T := Sim_Telegrams.National_Values (123);
   begin
      Start_E4;
      EVC_Core.Set_Mode_For_Test (M_TR, L1);
      Stand_X (300);
      Check (ML (1) = TR_Code and then ML (3) = TR_Code,
             "4.4.13.1.4: TR at standstill, the acknowledgement asked");
      Signal (Cab_A_Active, False);
      Stand_X (300);
      Check (ML (1) = TR_Code,
             "4.4.13.1.6: the desk closed in TR, no mode change");
      Send (Ack_Of (1));
      Stand_X (300);
      Check (ML (1) = TR_Code,
             "4.4.13.1.6: the trip's acknowledgement not taken while the "
             & "desk is closed");
      Signal (Cab_A_Active, True);
      Stand_X (300);
      Send (Ack_Of (1));
      Stand_X (300);
      Check (ML (1) = PT_Code,
             "4.6.3 [7]: the desk opened again, the acknowledgement taken");
      Start_E4;
      EVC_Core.Set_Mode_For_Test (M_TR, L1);
      Stand_X (300);
      Signal (Cab_A_Active, False);
      Stand_X (300);
      Send (Isolate);
      Stand_X (300);
      Check (EVC_Core.Mode = M_IS,
             "4.4.13.1.6: isolation taken with the desk closed in TR");
      --  the driver's adhesion choice (3.18.4.6.2.1, permitted by
      --  Q_NVDRIVER_ADHES 1) is an interaction too: not taken while the
      --  desk is closed in TR, taken once it is open again
      Mission (L1_Code);
      Stand_X (100);
      NV.Q_NVDRIVER_ADHES := 1;
      Add_Group (Group (10, 50));
      Carry (1, 0, NV);
      Speed_Cms := 500;
      while Train_Cm < 6_000 loop
         Step_X (500);
      end loop;
      Speed_Cms := 0;
      EVC_Core.Set_Mode_For_Test (M_TR, L1);
      Stand_X (300);
      Signal (Cab_A_Active, False);
      Stand_X (300);
      Send (Action (9, 1));
      Check (EVC_Core.Mode = M_TR
               and then not EVC_Stored_Information.Driver_Slippery_Rail,
             "4.4.13.1.6: the adhesion choice not taken while the desk is "
             & "closed in TR");
      Signal (Cab_A_Active, True);
      Stand_X (300);
      Send (Action (9, 1));
      Check (EVC_Stored_Information.Driver_Slippery_Rail,
             "3.18.4.6.2.1: the desk opened again in TR, the adhesion "
             & "choice taken");
   end Scenario_TR_Desk_Closed;

   --  4.4.7.1.4: in SB no interaction with the driver while the desk is
   --  closed, isolation excepted. A request that reaches the on-board in
   --  the cycle whose TIU input closes the desk is dropped (the language
   --  of MSG_DRIVER_DATA kind 10, a Shunting selection); the controls:
   --  the desk open, the request taken; the desk closed then opened, the
   --  request of the later cycle taken; isolation with the desk closed
   procedure Scenario_SB_Desk_Closed is
      function Language_Of (A, B : Character) return Byte_Array is
        (Frame (EVC_DMI_Port.MSG_DRIVER_DATA,
                Byte_Array'(10, Character'Pos (A), Character'Pos (B))));
      German : constant EVC_Retained.Language_T :=
        Character'Pos ('d') + 256 * Character'Pos ('e');
      French : constant EVC_Retained.Language_T :=
        Character'Pos ('f') + 256 * Character'Pos ('r');
   begin
      Start_E4;
      Stand_X (300);
      Check (EVC_Core.Mode = M_SB,
             "4.4.7.1.4: SB with the desk open");
      Send (Language_Of ('d', 'e'));
      Check (EVC_Core.Language = German,
             "4.4.7.1.4: the desk open in SB, the language taken");
      Signal (Cab_A_Active, False);
      Input (DMI, Language_Of ('f', 'r'));
      Input (DMI, Action (7));
      Stand_X (100);
      Check (EVC_Core.Mode = M_SB and then EVC_Core.Language = German,
             "4.4.7.1.4: the requests of the cycle that closes the desk "
             & "dropped in SB (no language, no Shunting), mode"
             & EVC_Core.Mode'Image & ", language" & EVC_Core.Language'Image);
      Send (Language_Of ('f', 'r'));
      Check (EVC_Core.Language = German,
             "4.4.7.1.4: the desk closed in SB, the language not taken");
      Signal (Cab_A_Active, True);
      Stand_X (300);
      Send (Language_Of ('f', 'r'));
      Check (EVC_Core.Language = French,
             "4.4.7.1.4: the desk closed then opened, the request of the "
             & "later cycle taken");
      Signal (Cab_A_Active, False);
      Stand_X (300);
      Send (Isolate);
      Stand_X (300);
      Check (EVC_Core.Mode = M_IS,
             "4.4.7.1.4: isolation taken with the desk closed in SB");
   end Scenario_SB_Desk_Closed;

   --  4.4.5.1.2 (3.14.1): a host that does not take the outputs for a
   --  while fills the outbox; the emergency brake of SF ordered then
   --  still reaches the train interface: the TIU command record is never
   --  dropped, and the latest one is the one taken
   procedure Scenario_TIU_Full_Outbox is
      Dropped_Before_SF : Natural;
   begin
      Mission (L1_Code);
      Bound_Per_Mille := 350;
      Run_X (400_000);
      Check (ML (1) /= SF_Code and then Last_TIU mod 256 = 0,
             "TIU full outbox: no command at 4000 m");
      --  the host stops taking: 20 s at standstill fill the outbox
      for I in 1 .. 200 loop
         Sample (0);
         EVC_Core.Tick (100);
      end loop;
      Dropped_Before_SF := EVC_Outbox.Dropped;
      Check (Dropped_Before_SF > 0,
             "TIU full outbox: records dropped at standstill:"
             & Img (Dropped_Before_SF));
      while Train_Cm < 500_000 and then EVC_Core.Mode /= M_SF loop
         Feed_X (1_000);
         Sample (1);
         EVC_Core.Tick (100);
      end loop;
      Check (EVC_Core.Mode = M_SF,
             "TIU full outbox: SF at" & Integer_64'Image (Train_Cm) & " cm");
      EVC_Core.Tick (100);
      --  the host takes again: what it takes first holds the command
      --  record of SF, the emergency brake
      Last_TIU := 0;
      for I in 1 .. 3 loop
         Take;
         Collect_E4;
      end loop;
      Check (Last_TIU mod 2 = 1,
             "TIU full outbox: the emergency brake of SF taken from the "
             & "full outbox (4.4.5.1.2), TIU" & Img (Last_TIU));
   end Scenario_TIU_Full_Outbox;

   --  4.11.1.1, 4.11.1.3 with 5.4.3.3: the level and the position kept
   --  over No Power, no odometer sample after the power-up (the cold
   --  movement detection not known); the start of mission enters the
   --  level, the desk closed and opened, the driver ID revalidated (D2:
   --  the level valid -> invalid, the position being invalid); then the
   --  first sample: no cold movement
   procedure Scenario_Kept_Revalidated_Late is
      use type EVC_Position.Status_T;
      --  a driver's input and one cycle without an odometer sample
      procedure Send_Only (Bytes : Byte_Array) is
      begin
         Input (DMI, Bytes);
         Cycle_X;
      end Send_Only;
   begin
      Mission (L1_Code);
      Add_Group (Group (10, 100));
      Run_X (15_000);
      Stand_X (2_000);
      Check (EVC_Position.Status = EVC_Position.Valid
             and then EVC_Levels.Valid and then EVC_Levels.Level = L1,
             "kept late: the position and level 1 valid before No Power");
      EVC_Core.Power_Up;
      --  the desk open after the power-up (4.4.7.1.4: no entry otherwise)
      Signal (Cab_A_Active, True);
      Cycle_X;
      Check (EVC_Position.Status = EVC_Position.Invalid
             and then not EVC_Levels.Valid
             and then EVC_Core.Mode = M_SB,
             "kept late: after the power-up in SB, the position and the "
             & "level invalid, the cold movement detection not known "
             & "(4.11.1.1)");
      Send_Only (Text_Entry (0, "1234"));
      Send_Only (Action (11, L1_Code));
      Check (EVC_Levels.Valid and then EVC_Levels.Level = L1,
             "kept late: level 1 entered by the driver, valid (5.4.3.2 S2)");
      Signal (Cab_A_Active, False);
      Cycle_X;
      Signal (Cab_A_Active, True);
      Send_Only (Action (5));
      Send_Only (Text_Entry (0, "1234"));
      Check (not EVC_Levels.Valid
             and then EVC_Position.Status = EVC_Position.Invalid,
             "kept late: the driver ID revalidated with the position "
             & "invalid: the level valid -> invalid (5.4.3.3 'Following "
             & "D2')");
      Cold_Byte := 1;
      Cold_Distance := 100;
      Stand_X (100);
      Check (EVC_Position.Status = EVC_Position.Valid,
             "kept late: no cold movement, the kept position valid "
             & "(4.11.1.1)");
      Check (not EVC_Levels.Valid,
             "kept late: the level invalidated by D2, not on entering No "
             & "Power, stays invalid until validated otherwise (4.11.1.1, "
             & "4.11.1.3)");
      Cold_Byte := 0;
      Cold_Distance := 0;
   end Scenario_Kept_Revalidated_Late;

   --  3.18.4.2.4, 3.18.4.2.5: at standstill in UN after a transition to
   --  level 0 whose acknowledgement is owed, the driver selects level 1,
   --  which the order's table holds; the MA deleted on entering UN (4.10),
   --  UN -> TR by [39] (4.6.2, 4.6.3) with its emergency brake (5.11
   --  A025), which holds the train from then on; the request to
   --  acknowledge level 0 withdrawn with the selection, the level it is
   --  about being left (decision of 5.10.4.1 in EVC_Levels.Switch), and
   --  its service brake of T_ACK (5.10.4.2) with it if applied (the
   --  reason "Change to level 0 not acknowledged" is also revoked in TR,
   --  4.12.1.2 a), Table); a late acknowledgement of level 0 is of no
   --  effect; the trip acknowledged at standstill: PT, the emergency brake
   --  revoked (4.6.3 [7], 5.11 S060, A105), nothing asked. Beside the
   --  decision: level 0 selected again leaves the request asked. The same
   --  with the trackside's order while it is owed (Run_Order): level 1
   --  taken by an immediate order, before T_ACK and after it, or at the
   --  border of an announcement withdraws the request and its service
   --  brake (the decision of 5.10.4.1 in EVC_Levels.Switch), TR's
   --  emergency brake holding the train; an order to NTC asks its own
   --  acknowledgement in place of it, an order to level 0, an announcement
   --  before its border and SH entered in level 0 leave it asked
   procedure Scenario_Level_Selected_Under_Ack is
      PT_Code : constant := 13;
      type Run_Kind is (After_T_ACK, Before_T_ACK, Same_Level);
      type Order_Kind is (Before_T_ACK, After_T_ACK, To_NTC, To_Level_0,
                          Announced, Mode_Kept);
      Lv_NTC : constant ETCS_Variables.M_LEVELTR_T := 1;

      --  The trackside's order read in UN, level 0, its acknowledgement
      --  owed: group 30 at Order_At m (none for Mode_Kept)
      procedure Run_Order (Kind : Order_Kind) is
         Tag : constant String :=
           (case Kind is
               when Before_T_ACK => "level 1 ordered before T_ACK: ",
               when After_T_ACK  => "level 1 ordered after T_ACK: ",
               when To_NTC       => "NTC ordered: ",
               when To_Level_0   => "level 0 ordered again: ",
               when Announced    => "level 1 announced: ",
               when Mode_Kept    => "SH entered in level 0: ");
         Order_At : constant Integer_64 :=
           (if Kind = After_T_ACK then 760 else 715);
      begin
         Mission (L1_Code);
         Group_With_MA (10, 100, (900, 400));
         Add_Group (Group (20, 300));
         Carry (2, 0, Order_41 ((Lv_0, Lv_1), 400, Ack_M => 150));
         if Kind /= Mode_Kept then
            Add_Group (Group (30, Order_At));
            Carry (3, 0,
                   (case Kind is
                       when To_NTC     => Order_41 ((1 => Lv_NTC), Order_Now),
                       when To_Level_0 => Order_41 ((1 => Lv_0), Order_Now),
                       when Announced  => Order_41 ((1 => Lv_1), 40),
                       when others     => Order_41 ((1 => Lv_1), Order_Now)));
         end if;
         Run_X (31_000);
         while Train_Cm < 80_000 and then ML (2) /= L0_Code loop
            Step_X (500);
         end loop;
         Stand_X (100);
         Check (ML (2) = L0_Code and then ML (1) = UN_Code
                and then ML (5) = 1 and then ML (4) = L0_Code,
                Tag & "level 0, FS -> UN, its acknowledgement asked "
                & "(5.10.4.1 a))");
         if Kind in After_T_ACK | Mode_Kept then
            Stand_X (5_000);
            Check (Last_Brake = 3 and then EVC_Levels.Ack_Brake,
                   Tag & "T_ACK expired: the service brake (5.10.4.2)");
         end if;
         if Kind = Mode_Kept then
            Send (Action (7));
            Stand_X (500);
            Check (JRU_Mode = Mode_T'Pos (M_SH) and then ML (2) = L0_Code
                   and then ML (5) = 1 and then ML (4) = L0_Code
                   and then not EVC_Levels.Ack_Brake,
                   Tag & "the level kept: the request stays asked, the "
                   & "brake reason revoked in SH (4.12.1.2 a), Table)");
            return;
         end if;
         if Kind = Announced then
            while Train_Cm < 73_000 loop
               Step_X (500);
            end loop;
            Check (ML (2) = L0_Code and then EVC_Levels.Announced
                   and then ML (5) = 1 and then ML (4) = L0_Code,
                   Tag & "the order stored, its border 40 m on (5.10.1.5): "
                   & "the request to acknowledge level 0 stays asked");
         end if;
         while Train_Cm < (Order_At + 60) * 100
           and then ML (2) = L0_Code
         loop
            Step_X (500);
         end loop;
         Stand_X (100);
         case Kind is
            when To_NTC =>
               Check (ML (2) = NTC_Code and then ML (1) = SN_Code
                      and then ML (5) = 1 and then ML (4) = NTC_Code,
                      Tag & "the order's own transition asks its "
                      & "acknowledgement (5.10.4.1 table): the request of "
                      & "level 0 replaced by NTC's, mode" & ML (1)'Image
                      & ", brake" & Last_Brake'Image);
            when To_Level_0 =>
               Check (ML (2) = L0_Code and then ML (1) = UN_Code
                      and then ML (5) = 1 and then ML (4) = L0_Code,
                      Tag & "the order to the level the request is about: "
                      & "the request stays asked (5.10.4.1)");
               Stand_X (5_000);
               Check (Last_Brake = 3 and then EVC_Levels.Ack_Brake
                      and then ML (5) = 1,
                      Tag & "T_ACK from the first transition: the service "
                      & "brake (5.10.4.2)");
            when others =>
               Check (ML (2) = L1_Code and then ML (1) = TR_Code
                      and then Last_Brake = 1,
                      Tag & "level 1 taken in UN (no acknowledgement of "
                      & "level 1, 5.10.4.1 table), no MA: TR by [39] with "
                      & "its emergency brake (4.6.3, 5.11 A025), mode"
                      & ML (1)'Image & ", brake" & Last_Brake'Image);
               Check (ML (5) = 0 and then ML (4) = No_Code
                      and then not EVC_Levels.Ack_Brake,
                      Tag & "decision (5.10.4.1): the request to acknowledge "
                      & "level 0 withdrawn with the level taken by the "
                      & "trackside's order, its service brake (5.10.4.2) "
                      & "with it, MSG_STATUS ack" & ML (5)'Image);
               Stand_X (6_000);
               Check (ML (1) = TR_Code and then Last_Brake = 1
                      and then not EVC_Levels.Ack_Brake and then ML (5) = 0,
                      Tag & "6 s on: the emergency brake of TR holds the "
                      & "train, no service brake of T_ACK, nothing asked");
               Send (Ack_Of (0));
               Stand_X (1_000);
               Check (ML (1) = TR_Code and then ML (2) = L1_Code
                      and then Last_Brake = 1 and then ML (5) = 0
                      and then not EVC_Levels.Ack_Brake,
                      Tag & "a late acknowledgement of level 0: of no "
                      & "effect, TR and its emergency brake stay");
         end case;
      end Run_Order;

      procedure Run (Kind : Run_Kind) is
         Switched_At : Integer_64 := -1;
         Tag : constant String :=
           (case Kind is
               when After_T_ACK  => "level selected after T_ACK: ",
               when Before_T_ACK => "level selected before T_ACK: ",
               when Same_Level   => "level 0 selected again: ");
      begin
         Mission (L1_Code);
         Group_With_MA (10, 100, (900, 400));
         Add_Group (Group (20, 300));
         Carry (2, 0, Order_41 ((Lv_0, Lv_1), 400, Ack_M => 150));
         Run_X (31_000);
         while Train_Cm < 80_000 and then Switched_At < 0 loop
            Step_X (500);
            if ML (2) = L0_Code then
               Switched_At := Train_Cm;
            end if;
         end loop;
         Stand_X (100);
         Check (ML (2) = L0_Code and then ML (1) = UN_Code
                and then ML (5) = 1 and then not EVC_Levels.Ack_Brake,
                Tag & "level 0, FS -> UN (4.6.3 [21]), its acknowledgement "
                & "asked (5.10.4.1 a)), at standstill");
         if Kind = Same_Level then
            Send (Action (11, L0_Code));
            Check (ML (2) = L0_Code and then ML (1) = UN_Code
                   and then ML (5) = 1 and then ML (4) = L0_Code,
                   Tag & "the level in force selected at standstill: the "
                   & "request to acknowledge level 0 stays asked (5.10.4.1)");
            Stand_X (5_000);
            Check (Last_Brake = 3 and then EVC_Levels.Ack_Brake
                   and then ML (5) = 1,
                   Tag & "T_ACK expired from the transition: the service "
                   & "brake (5.10.4.2)");
            Send (Ack_Of (0));
            Stand_X (100);
            Check (ML (5) = 0 and then Last_Brake = 0 and then Last_TIU = 0
                   and then not EVC_Levels.Ack_Brake,
                   Tag & "the acknowledgement of level 0 releases the "
                   & "service brake (3.14.1.7.3)");
            return;
         end if;
         if Kind = After_T_ACK then
            Stand_X (5_000);
            Check (Last_Brake = 3 and then EVC_Levels.Ack_Brake,
                   Tag & "T_ACK expired: the service brake (5.10.4.2)");
         end if;
         Send (Action (11, L1_Code));
         Check (ML (2) = L1_Code and then ML (1) = TR_Code
                and then EVC_Transition_Conditions.Holds (39)
                and then not EVC_Movement_Authority.MA_Present
                and then Last_Brake = 1,
                Tag & "level 1 of the order's table taken at standstill "
                & "(3.18.4.2.4, 3.18.4.2.5); no MA: UN -> TR by [39] "
                & "(4.6.2, 4.6.3), the emergency brake (5.11 A025), "
                & "MSG_STATUS brake" & Last_Brake'Image);
         Check (not EVC_Levels.Ack_Brake,
                Tag & "no service brake of T_ACK left (5.10.4.2; the reason "
                & "'Change to level 0 not acknowledged' revoked in TR too, "
                & "4.12.1.2 a), Table)");
         Check (ML (5) = 0 and then ML (4) = No_Code,
                Tag & "decision (5.10.4.1): the request to acknowledge level "
                & "0 withdrawn with the driver's level 1 in the next status, "
                & "MSG_STATUS ack" & ML (5)'Image & ", level" & ML (4)'Image);
         Stand_X (10_000);
         Check (ML (1) = TR_Code and then Last_Brake = 1
                and then not EVC_Levels.Ack_Brake and then ML (5) = 0,
                Tag & "10 s on in TR: the emergency brake until the trip "
                & "is acknowledged (5.11 S060), no service brake of T_ACK, "
                & "no level acknowledgement asked");
         Send (Ack_Of (0));
         Stand_X (1_000);
         Check (ML (1) = TR_Code and then ML (2) = L1_Code
                and then Last_Brake = 1 and then ML (5) = 0
                and then not EVC_Levels.Ack_Brake,
                Tag & "a late acknowledgement of level 0: of no effect, TR "
                & "and its emergency brake stay");
         Send (Ack_Of (1));
         Stand_X (1_000);
         Check (ML (1) = PT_Code and then ML (2) = L1_Code
                and then Last_Brake = 0 and then Last_TIU = 0
                and then ML (5) = 0,
                Tag & "the trip acknowledged at standstill in level 1: "
                & "PT, the emergency brake revoked (4.6.3 [7], 5.11 S060, "
                & "A105), no brake and no request left, TIU" & Last_TIU'Image);
      end Run;
   begin
      Run (After_T_ACK);
      Run (Before_T_ACK);
      Run (Same_Level);
      for K in Order_Kind loop
         Run_Order (K);
      end loop;
   end Scenario_Level_Selected_Under_Ack;

   --  4.11.1.1, 4.11.1.3 with 3.18.4.3.6.3: the RBC contact kept over
   --  No Power, no odometer sample after the power-up (the cold movement
   --  detection not known); in a level 2 start of mission the driver
   --  selects a new GSM-R Radio Network ID at S3; then the first sample:
   --  no cold movement
   procedure Scenario_Kept_Contact_Late is
      Kept : constant EVC_Radio.RBC_Contact_T :=
        (Known => True, Valid => True,
         RBC   => (NID_C => 5, NID_RBC => 300), Radio => 16#0077#);
      --  a driver's input and one cycle without an odometer sample
      procedure Send_Only (Bytes : Byte_Array) is
      begin
         Input (DMI, Bytes);
         Cycle_X;
      end Send_Only;
   begin
      Mission (L1_Code);
      Add_Group (Group (10, 100));
      Run_X (15_000);
      Stand_X (2_000);
      EVC_Radio.Set_Contact (Kept);
      Stand_X (100);
      EVC_Core.Power_Up;
      --  the desk open after the power-up (4.4.7.1.4: no entry otherwise)
      Signal (Cab_A_Active, True);
      Cycle_X;
      Check (EVC_Radio.Contact.Known and then not EVC_Radio.Contact.Valid
             and then EVC_Core.Mode = M_SB,
             "kept contact late: after the power-up in SB the RBC contact "
             & "known and invalid, the cold movement detection not known "
             & "(4.11.1.1)");
      Send_Only (Text_Entry (0, "1234"));
      Send_Only (Action (11, L2_Code));
      Send_Only (Text_Entry (4, "262"));
      Check (EVC_Radio.Contact.Known and then not EVC_Radio.Contact.Valid
             and then EVC_Radio.Network.Known,
             "kept contact late: a new GSM-R Radio Network ID selected by "
             & "the driver at S3: the contact set invalid (3.18.4.3.6.3 "
             & "b))");
      Cold_Byte := 1;
      Cold_Distance := 100;
      Stand_X (100);
      Check (EVC_Radio.Contact.Known and then not EVC_Radio.Contact.Valid,
             "kept contact late: no cold movement; the contact set invalid "
             & "by the driver's network, not on entering No Power, stays "
             & "invalid until validated otherwise (4.11.1.1, 4.11.1.3)");
      Cold_Byte := 0;
      Cold_Distance := 0;
   end Scenario_Kept_Contact_Late;

   --  5.10.1.6.1, 3.18.4.2.4: level 1 FS, an announced order to level 0
   --  with its acknowledgement area, the train at standstill inside the
   --  area, the request asked (5.10.4.1 a)); the driver selects level 1,
   --  the level in force: no change of level, so the order, its table
   --  (5.10.2.10 b)) and the request are kept (decision of 5.10.1.6.1 in
   --  EVC_Levels.Evaluate); acknowledged, the transition at the border
   --  asks nothing. At power-up the level is not valid and no order is
   --  stored: the driver's level at S2 is the level's entry. Beside the
   --  decision: level 0 selected deletes the order (5.10.1.6.1)
   procedure Scenario_Level_In_Force_Under_Order is
      type Run_Kind is (In_Force, Other_Level);
      procedure Run (Kind : Run_Kind) is
         Tag : constant String :=
           (case Kind is
               when In_Force    => "level in force selected: ",
               when Other_Level => "level 0 selected: ");
      begin
         Start_E4;
         Check (not EVC_Levels.Valid and then not EVC_Levels.Order_Pending,
                Tag & "at power-up the level not valid, no order stored");
         Driver_SoM (L1_Code);
         Send (Ack_Of (1));
         Check (EVC_Levels.Valid and then ML (2) = L1_Code,
                Tag & "level 1 entered at S2 (5.4.3.2), valid");
         Group_With_MA (10, 100, (900, 400));
         Add_Group (Group (20, 300));
         Carry (2, 0, Order_41 ((1 => Lv_0), 400, Ack_M => 150));
         Run_X (60_000);
         Stand_X (100);
         Check (ML (2) = L1_Code and then ML (1) = FS_Code
                and then EVC_Levels.Announced
                and then ML (5) = 1 and then ML (4) = L0_Code,
                Tag & "level 1 FS, the order to level 0 stored (its border "
                & "at 700 m), at standstill inside its acknowledgement "
                & "area: the request asked (5.10.4.1 a))");
         if Kind = Other_Level then
            Send (Action (11, L0_Code));
            Stand_X (100);
            Check (ML (2) = L0_Code and then not EVC_Levels.Announced
                   and then ML (5) = 0,
                   Tag & "another level: the order deleted with its "
                   & "request (5.10.1.6.1, 5.10.2.10 b))");
            return;
         end if;
         Send (Action (11, L1_Code));
         Stand_X (100);
         Check (ML (2) = L1_Code and then ML (1) = FS_Code
                and then EVC_Levels.Announced
                and then EVC_Modes.Level_T'Pos
                           (EVC_Levels.Announced_Level) = 0
                and then ML (5) = 1 and then ML (4) = L0_Code,
                Tag & "decision (5.10.1.6.1): no change of level, the order "
                & "to level 0 kept with its request, MSG_STATUS ack"
                & ML (5)'Image);
         Send (Ack_Of (0));
         Stand_X (100);
         Check (ML (5) = 0 and then EVC_Levels.Announced,
                Tag & "the acknowledgement taken before the border "
                & "(5.10.4.1 a))");
         while Train_Cm < 80_000 and then ML (2) /= L0_Code loop
            Step_X (500);
         end loop;
         Stand_X (100);
         Check (ML (2) = L0_Code and then ML (1) = UN_Code
                and then ML (5) = 0
                and then EVC_Levels.Table.Count >= 1
                and then EVC_Modes.Level_T'Pos
                           (EVC_Levels.Table.List (1).Level) = 0,
                Tag & "the transition at the border (5.10.1.5), the "
                & "order's table applicable, nothing asked (acknowledged "
                & "before, 5.10.4.1)");
         Stand_X (6_000);
         Check (Last_Brake = 0 and then not EVC_Levels.Ack_Brake
                and then ML (5) = 0,
                Tag & "6 s on: no service brake of T_ACK (5.10.4.2)");
      end Run;
   begin
      Run (In_Force);
      Run (Other_Level);
   end Scenario_Level_In_Force_Under_Order;

   --  4.8.3 Table, exception [11] of the conditional level transition
   --  order, with 5.10.3.14: level 1 FS, an announced order to level 0
   --  with its acknowledgement area, the request asked (5.10.4.1 a)); a
   --  conditional order (packet 46) read before the border, its list
   --  without level 1 or with it, is rejected by the first filter ("a
   --  previous level transition order has announced a level transition
   --  still to be executed"): it is never evaluated (5.10.3.14.1 "accepts"),
   --  the level, the applicable table, the announcement and its request
   --  stay, and the announcement is executed at its border (5.10.1.5,
   --  5.10.2.9 a)). Without the announcement the same packet 46 is
   --  evaluated as an immediate order (5.10.3.14.3). A packet 46 kept in
   --  SH and evaluated in the cycle an announcement is taken (Run_Kept):
   --  the kept order carried out, the announcement kept for its border
   procedure Scenario_Conditional_Under_Order is
      type Run_Kind is (Other_Levels, In_List, No_Announcement);
      procedure Run (Kind : Run_Kind) is
         Tag : constant String :=
           (case Kind is
               when Other_Levels    => "packet 46 without level 1: ",
               when In_List         => "packet 46 with level 1: ",
               when No_Announcement => "packet 46, no announcement: ");
      begin
         Mission (L1_Code);
         Group_With_MA (10, 100, (900, 400));
         Add_Group (Group (20, 300));
         if Kind /= No_Announcement then
            Carry (2, 0, Order_41 ((1 => Lv_0), 400, Ack_M => 150));
         end if;
         Add_Group (Group (30, 640));
         Carry (3, 0, Order_46 (if Kind = In_List then (Lv_2, Lv_1)
                                else (1 => Lv_2)));
         Run_X (60_000);
         Stand_X (100);
         Check (ML (2) = L1_Code and then ML (1) = FS_Code
                and then EVC_Levels.Announced = (Kind /= No_Announcement)
                and then ML (5) = (if Kind = No_Announcement then 0 else 1),
                Tag & "level 1 FS before the packet 46; announced to level "
                & "0 (its border at 700 m): inside its acknowledgement "
                & "area, the request asked (5.10.4.1 a))");
         while Train_Cm < 68_000 loop
            Step_X (500);
         end loop;
         Stand_X (100);
         if Kind = No_Announcement then
            Check (ML (2) = L2_Code
                   and then EVC_Levels.Table.Count = 1
                   and then EVC_Modes.Level_T'Pos
                              (EVC_Levels.Table.List (1).Level) = 3,
                   Tag & "level 1 not listed: evaluated as an immediate "
                   & "order (5.10.3.14.3), level 2 taken (5.10.2.7), its "
                   & "table applicable (5.10.2.9 b))");
            return;
         end if;
         Check (ML (2) = L1_Code and then ML (1) = FS_Code
                and then not (EVC_Levels.Table.Count >= 1
                              and then EVC_Modes.Level_T'Pos
                                (EVC_Levels.Table.List (1).Level) = 3),
                Tag & "rejected by the first filter (4.8.3 Table, [11]): "
                & "level 1 kept, the table of packet 46 not applicable");
         Check (EVC_Levels.Announced
                and then EVC_Modes.Level_T'Pos
                           (EVC_Levels.Announced_Level) = 0
                and then ML (5) = 1 and then ML (4) = L0_Code,
                Tag & "the announcement to level 0 still to be executed, "
                & "its request asked (5.10.4.1 a)), MSG_STATUS ack"
                & ML (5)'Image);
         while Train_Cm < 80_000 and then ML (2) /= L0_Code loop
            Step_X (500);
         end loop;
         Stand_X (100);
         Check (ML (2) = L0_Code
                and then EVC_Levels.Table.Count = 1
                and then EVC_Modes.Level_T'Pos
                           (EVC_Levels.Table.List (1).Level) = 0,
                Tag & "level 0 at the border (5.10.1.5), the "
                & "announcement's table applicable (5.10.2.9 a))");
      end Run;

      --  The kept order of SH and an announcement of the same cycle: level
      --  1 SH, a packet 46 kept (4.4.8.1.5, 4.8.4 [7]); a packet 132
      --  "stop" trips (SH -> TR, 4.6.3 [49]); the next group, read in the
      --  next cycle, announces level 0 at 100 m, its acknowledgement area
      --  50 m long; the kept order is evaluated in that cycle, the first
      --  after TR is entered (4.4.8.1.5 "when another mode ... has been
      --  entered")
      type Kept_Kind is (Kept_Taken, Kept_In_List, Kept_None);
      procedure Run_Kept (Kind : Kept_Kind) is
         Tag : constant String :=
           (case Kind is
               when Kept_Taken   => "kept packet 46 without level 1: ",
               when Kept_In_List => "kept packet 46 with level 1: ",
               when Kept_None    => "no packet 46 kept: ");
         W  : EVC_Test_Support.Writer_T;
         OK : Boolean;
         Table_Level : Natural;
      begin
         Mission (L1_Code);
         Send (Action (7));
         Stand_X (500);
         Add_Group (Group (10, 50));
         if Kind /= Kept_None then
            Carry (1, 0, Order_46 (if Kind = Kept_In_List then (Lv_2, Lv_1)
                                   else (1 => Lv_2)));
         end if;
         Add_Group (Group (20, 100));
         Sim_Telegrams.T132.Encode
           (Sim_Telegrams.Danger_For_Shunting (Stop => True), W, OK);
         Finish_Carry (2, 0, W, OK);
         Add_Group (Group (30, 110));
         Carry (3, 0, Order_41 ((1 => Lv_0), 100, Ack_M => 50));
         Run_X (6_000);
         Check (EVC_Core.Mode = M_SH and then ML (2) = L1_Code,
                Tag & "level 1 SH past the packet 46 (4.4.8.1.5, 4.8.4 [7]: "
                & "kept, no immediate effect)");
         while EVC_Core.Mode /= M_TR and then Train_Cm < 12_000 loop
            Step_X (1000);
         end loop;
         Check (EVC_Core.Mode = M_TR and then ML (2) = L1_Code
                and then not EVC_Levels.Announced,
                Tag & "the packet 132 trips (4.6.3 [49]); in the cycle TR is "
                & "entered the kept order is not evaluated yet, level 1");
         Step_X (1000);
         Table_Level :=
           (if EVC_Levels.Table.Count >= 1
            then EVC_Modes.Level_T'Pos (EVC_Levels.Table.List (1).Level)
            else 99);
         Check (EVC_Levels.Announced
                and then EVC_Modes.Level_T'Pos
                           (EVC_Levels.Announced_Level) = 0,
                Tag & "the announcement to level 0 taken in TR in the next "
                & "cycle (4.8.4 TR: A) is stored");
         case Kind is
            when Kept_Taken =>
               Check (ML (2) = L2_Code and then EVC_Levels.Table.Count = 1
                      and then Table_Level = 3,
                      Tag & "in the same cycle the kept order is carried out "
                      & "(4.4.8.1.5): level 1 not listed, level 2 taken as by "
                      & "an immediate order (5.10.3.14.3), its table "
                      & "applicable");
            when Kept_In_List =>
               Check (ML (2) = L1_Code and then EVC_Levels.Table.Count = 2
                      and then Table_Level = 3,
                      Tag & "in the same cycle the kept order is evaluated "
                      & "(4.4.8.1.5): level 1 listed, no change "
                      & "(5.10.3.14.2), its table stored (5.10.3.14.4)");
            when Kept_None =>
               Check (ML (2) = L1_Code,
                      Tag & "no order kept: level 1 in TR");
         end case;
         while Train_Cm < 18_000 loop
            Step_X (1000);
         end loop;
         Check (EVC_Levels.Announced and then ML (4) = L0_Code
                and then ML (5) = 1,
                Tag & "inside the acknowledgement area the announcement's "
                & "request is asked (5.10.4.1 a)), MSG_STATUS ack"
                & ML (5)'Image);
         while Train_Cm < 23_000 and then ML (2) /= L0_Code loop
            Step_X (1000);
         end loop;
         Check (ML (2) = L0_Code and then not EVC_Levels.Announced
                and then EVC_Levels.Table.Count = 1
                and then EVC_Modes.Level_T'Pos
                           (EVC_Levels.Table.List (1).Level) = 0,
                Tag & "level 0 at the announcement's border (5.10.1.5), its "
                & "table applicable (5.10.2.9 a))");
      end Run_Kept;
   begin
      for K in Run_Kind loop
         Run (K);
      end loop;
      for K in Kept_Kind loop
         Run_Kept (K);
      end loop;
   end Scenario_Conditional_Under_Order;

end EVC_Test_Modes;
