--  ETCS on-board (EVC)
--  Phase E5, the system version of the RBC (see the specification).

with ETCS_Bits;
with ETCS_Message;
with ETCS_Message_Catalogue;
with ETCS_Packet_Index;
with ETCS_Track_Packets.P2;
with ETCS_Track_Packets.P3;
with ETCS_Track_Packets.P3_V1_0;
with ETCS_Track_Packets.P203_V1_0;
with ETCS_Track_Packets.P27;
with ETCS_Track_Packets.P27_V1_0;
with ETCS_Track_Packets.P80;
with ETCS_Track_Packets.P80_V1_0;
with ETCS_Track_Packets.P39;
with ETCS_Track_Packets.P39_V1_0;
with ETCS_Track_Packets.P239_V1_0;
with EVC_Movement_Authority;
with EVC_Track_Conditions;
with EVC_Profiles;
with ETCS_Track_Packets.P206_V1_0;
with ETCS_Track_Packets.P68;
with ETCS_Track_Packets.P51_V1_0;
with ETCS_Track_Packets.P44_V1_0;
with ETCS_Track_Packets.P45_V1_0;
with ETCS_Track_Packets.P79;
with ETCS_Track_Packets.P79_V1_0;
with EVC_Position;
with ETCS_Telegram;
with ETCS_Track_Packets.P41;
with ETCS_Track_Packets.P45;
with ETCS_Track_Packets.P46;
with ETCS_Track_Packets.P45_V2_0;
with ETCS_Track_Packets.P245_V2_3;
with ETCS_Track_Packets.P65;
with ETCS_Track_Packets.P70;
with ETCS_Track_Packets.P70_V2_0;
with ETCS_Track_Packets.P70_V1_0;
with ETCS_Track_Packets.P207_V1_0;
with ETCS_Train_Packets.P0;
with ETCS_Train_Packets.P0_V1_0;
with ETCS_Train_Packets.P1;
with ETCS_Train_Packets.P2;
with ETCS_Train_Packets.P11;
with ETCS_Train_Packets.P11_V1_0;
with ETCS_Train_Packets.P3_V1_0;
with EVC_Air_Gap;
with ETCS_Variables;
with EVC_Config;
with EVC_Core;
with EVC_DMI_Port;
with EVC_Distances;
with EVC_Modes;           use EVC_Modes;
with EVC_National_Values;
with EVC_Ports;           use EVC_Ports;
with EVC_Radio;
with EVC_Mission;
with EVC_Received;
with EVC_Stored_Information;
with EVC_Supervision_Input;
with EVC_System_Version;
with EVC_Track_Description;
with EVC_Train_Data;
with EVC_Test_Modes;
with EVC_Text_Messages;
with ETCS_Catalogue;
with EVC_Levels;
with EVC_Radio_Authority;
with ETCS_Track_Packets.P72_V2_0;
with ETCS_Track_Packets.P72_V1_0;
with ETCS_Track_Packets.P44;
with ETCS_Track_Packets.P73;
with ETCS_Track_Packets.P74;
with ETCS_Track_Packets.P137;
with ETCS_Track_Packets.P140;
with ETCS_Track_Packets.P76_V2_0;
with Sim_Telegrams;
with EVC_Test_Support;    use EVC_Test_Support;
with Interfaces;          use Interfaces;

package body EVC_Test_Version is

   package MCat renames ETCS_Message_Catalogue;
   package R renames EVC_Radio;
   package SV renames EVC_System_Version;
   use type ETCS_Message.Status_T;
   use type ETCS_Variables.M_VERSION_T;
   use type ETCS_Variables.N_ITER_T;
   use type ETCS_Train_Packets.P2.M_VERSION_Array;
   use type R.Session_State_T;

   --  T_TRAIN of the on-board time now (10 ms, 7.5.1.152)
   function Now_T return Unsigned_64 is
     ((Unsigned_64 (EVC_Core.Time_Ms) / 10) mod 2**32);

   --  A track to train message of Kind, T_TRAIN now, variable I set to V
   function Msg (Kind : MCat.Known_Message_T;
                 I    : Positive := 5;
                 V    : Unsigned_64 := 0) return Byte_Array
   is
      Values : ETCS_Message.Value_Array := (others => 0);
   begin
      Values (3) := Now_T;
      Values (I) := V;
      return Message_Of (Kind, Values);
   end Msg;

   --  The RTM output that is the message NID on session 1 (0: none)
   function Output_Of (NID : Natural) return Natural is
   begin
      for N in 1 .. Radio_Outputs loop
         if not Radio_Output (N).Request
           and then Radio_Output (N).Session = 1
           and then Radio_Output (N).Kind = NID
         then
            return N;
         end if;
      end loop;
      return 0;
   end Output_Of;

   --  The DMI's frames (dmi_protocol.ads): a driver action, a text entry,
   --  the RBC data (kind 5: choice, RBC ID u32, the phone number)
   function Action (Code : Natural; Arg : Natural := 0) return Byte_Array is
     (Frame (EVC_DMI_Port.MSG_DRIVER_ACTION,
             (Byte (Code), Byte (Arg mod 256), Byte (Arg / 256))));

   function Text_Entry (Kind : Natural; Text : String) return Byte_Array is
      Res : Byte_Array (1 .. 2 + Text'Length);
   begin
      Res (1) := Byte (Kind);
      Res (2) := Byte (Text'Length);
      for I in Text'Range loop
         Res (3 + I - Text'First) := Character'Pos (Text (I));
      end loop;
      return Frame (EVC_DMI_Port.MSG_DRIVER_DATA, Res);
   end Text_Entry;

   function RBC_Entry (Id : Unsigned_32; Phone : String) return Byte_Array
   is
      Res : Byte_Array (1 .. 23) := (others => 0);
   begin
      Res (1) := 5;
      Res (3) := Byte (Id and 255);
      Res (4) := Byte (Shift_Right (Id, 8) and 255);
      Res (5) := Byte (Shift_Right (Id, 16) and 255);
      Res (6) := Byte (Shift_Right (Id, 24));
      Res (7) := Byte (Phone'Length);
      for I in Phone'Range loop
         Res (8 + I - Phone'First) := Character'Pos (Phone (I));
      end loop;
      return Frame (EVC_DMI_Port.MSG_DRIVER_DATA, Res);
   end RBC_Entry;

   procedure Send (Bytes : Byte_Array) is
   begin
      Input (DMI, Bytes);
      Stand;
   end Send;

   --  A level 2 start of mission up to the session with RBC 300: the
   --  driver ID, level 2, the RBC contact, the safe radio connection set
   --  up, then the system version V of the RBC (message 32)
   procedure Open_With (V : Unsigned_64) is
   begin
      EVC_Config.Set_Radio_For_Test ((Sessions => 1, Engine_Id => 76_000, others => <>));
      EVC_Test_Modes.Start_E4;
      Send (Text_Entry (0, "1234"));
      Send (Action (11, 5));
      Send (RBC_Entry (5 * 16_384 + 300, "0077"));
      Give_Radio_Event (1, Connection_Set_Up);
      Stand;
      Give_Radio_Message (1, Msg (MCat.Track_M32, 7, V));
      Stand;
   end Open_With;

   --  The packet 2 of the 159 sent (7.4.3.3)
   function Envelope_Sent return ETCS_Train_Packets.P2.Packet_T is
      N  : constant Natural := Output_Of (159);
      M  : ETCS_Message.Message_T;
      St : ETCS_Message.Status_T;
      Rd : ETCS_Bits.Reader (ETCS_Message.Max_Bytes);
      P  : ETCS_Train_Packets.P2.Packet_T;
      OK : Boolean;
   begin
      if N = 0 then
         return P;
      end if;
      Decode_Radio_Message (N, M, St);
      if St /= ETCS_Message.Accepted or else M.Count /= 1 then
         return P;
      end if;
      ETCS_Message.Open_Packet (M, 1, Rd);
      ETCS_Train_Packets.P2.Decode (Rd, P, OK);
      return P;
   end Envelope_Sent;

   procedure Scenario_Version_Negotiation is
      P : ETCS_Train_Packets.P2.Packet_T;
   begin
      --  2.1: compatible (6.4.2.2), 159 with the envelope, the RBC's X
      --  operated in level 2 (3.17.2.8 b)
      Open_With (2 * 16 + 1);
      P := Envelope_Sent;
      Check (Output_Of (159) > 0 and then Output_Of (154) = 0
             and then P.M_VERSION = 48 and then P.N_ITER = 6
             and then P.M_VERSION_List (1 .. 6) = (35, 34, 33, 32, 17, 16),
             "version: RBC 2.1 compatible: 159 with packet 2, 3.0 then "
             & "2.3, 2.2, 2.1, 2.0, 1.1, 1.0 (3.5.3.7 d, 6.4.2.2, 7.4.3.3)");
      Check (R.Info (1).State = R.Established
             and then SV.Operated = 2 and then SV.By_RBC
             and then SV.Operated_Version = 16#23#,
             "version: in level 2 the RBC's X operated at once, as 2.3 "
             & "(3.17.2.8 b, 3.17.2.1.1)");
      Stand_X (32_000);
      Check (R.Info (1).State = R.Established and then Output_Of (159) = 0
             and then Output_Of (156) = 0,
             "version: no acknowledgement awaited from a 2.1 RBC, the "
             & "session kept (6.5.2.2.2, 6.5.1.2.1.4: 3.5.3.7.4 not "
             & "applied)");

      --  1.1: compatible, X = 1 operated
      Open_With (1 * 16 + 1);
      Check (Output_Of (159) > 0 and then SV.Operated = 1
             and then SV.Operated_Version = 16#11#,
             "version: RBC 1.1 compatible: 159, X = 1 operated "
             & "(3.17.2.1, 6.4.2.2)");

      --  2.3: the acknowledgement of 3.5.3.7 e) awaited
      Open_With (2 * 16 + 3);
      Stand_X (32_000);
      Check (R.Info (1).State /= R.Established,
             "version: RBC 2.3 without acknowledgement: 159 again, then "
             & "the session terminated (3.5.3.7.4, .4.1; 6.5.2.2.2 not "
             & "for 2.3)");

      --  0.0: no compatible version: 154, the driver informed, the
      --  session terminated (3.5.3.7 d) second bullet); the version last
      --  operated stays (3.17.2.8 d, e: the RBC no longer takes
      --  precedence)
      Open_With (2 * 16 + 2);
      Give_Radio_Message (1, Msg (MCat.Track_M32, 7, 0));
      Stand;
      Check (Output_Of (154) > 0 and then R.Info (1).State = R.Terminating,
             "version: RBC 0.0 in the session (3.5.4.7) not compatible: "
             & "154, terminated (3.5.3.7 d, 3.17.3.7)");
      Stand;
      Check (not SV.By_RBC and then SV.Operated = 2,
             "version: no session, the version last operated (2) kept "
             & "(3.17.2.8 d, e)");
      EVC_Core.Initialise;
   end Scenario_Version_Negotiation;

   procedure Scenario_Version_Retained is
   begin
      Open_With (2 * 16 + 2);
      Check (SV.Operated = 2, "version: RBC 2.2, X = 2 operated");
      EVC_Core.Power_Up;
      Check (SV.Operated = 2 and then not SV.By_RBC,
             "version: the operated version kept over No Power "
             & "(3.17.2.9)");
      EVC_Core.Initialise;
      EVC_Core.Power_Up;
      Check (SV.Operated = SV.Highest_X,
             "version: the store lost: the highest supported version, "
             & "3 (3.17.2.9.1)");
   end Scenario_Version_Retained;

   --  A balise group NID at At_M metres whose telegrams carry M_VERSION
   --  Tel, with a system version order (packet 2) to Order when Ordered
   procedure Add_Version_Group (NID : Natural; At_M : Integer_64;
                                Tel : ETCS_Variables.M_VERSION_T;
                                Ordered : Boolean := False;
                                Order : ETCS_Variables.M_VERSION_T := 0)
   is
      P  : ETCS_Track_Packets.P2.Packet_T;
      W  : Writer_T;
      OK : Boolean;
   begin
      Add_Group (Group (NID, At_M));
      Version (Track_N) := Tel;
      if Ordered then
         P.Q_DIR := 2;
         P.L_PACKET := 0;
         P.M_VERSION := Order;
         ETCS_Track_Packets.P2.Encode (P, W, OK);
         Finish_Carry (Track_N, 0, W, OK);
      end if;
   end Add_Version_Group;

   --  Packet 41: an immediate order to the level L alone
   function Level_Now (L : ETCS_Variables.M_LEVELTR_T)
     return ETCS_Track_Packets.P41.Packet_T
   is
      P : ETCS_Track_Packets.P41.Packet_T;
   begin
      P.Q_DIR := 1;
      P.Q_SCALE := 1;
      P.D_LEVELTR := ETCS_Variables.D_LEVELTR_Now_The_Level_Transition;
      P.M_LEVELTR := L;
      P.Has_NID_NTC := False;
      P.NID_NTC := 0;
      P.L_ACKLEVELTR := 0;
      P.N_ITER := 0;
      return P;
   end Level_Now;

   --  3.17.2.8.1, 3.17.2.8.2: a switch to and from level 2 ordered by
   --  a group of 3.0, the session with an RBC of 2.1 established
   procedure Version_Level_Switch is
   begin
      Open_With (16#21#);
      EVC_Core.Set_Mode_For_Test (M_SR, L2);
      Stand_X (100);
      Add_Version_Group (1, 50, 16#30#);
      Carry (Track_N, 0, Level_Now (ETCS_Variables.M_LEVELTR_Level_1));
      Check (SV.By_RBC and then SV.Operated = 2,
             "version: in level 2 the RBC's X 2 governs (3.17.2.8 b)");
      Run_X (10_000);
      Check (EVC_Core.Level = L1 and then not SV.By_RBC
             and then SV.Operated = 3,
             "version: the group of 3.0 that orders level 1 now: its X "
             & "judged at once, 3 operated (3.17.2.8.2, 3.17.2.3)");

      Open_With (16#21#);
      EVC_Core.Set_Mode_For_Test (M_SR, L1);
      Stand_X (100);
      Add_Version_Group (1, 50, 16#30#);
      Carry (Track_N, 0, Level_Now (ETCS_Variables.M_LEVELTR_Level_2));
      Check (not SV.By_RBC and then SV.Operated = 2,
             "version: in level 1 the session's RBC does not govern, the "
             & "version last operated kept (3.17.2.8 d)");
      Run_X (10_000);
      Check (EVC_Core.Level = L2 and then SV.By_RBC
             and then SV.Operated = 2,
             "version: the group of 3.0 that orders level 2 now: the "
             & "RBC's X 2 operated, not the group's 3 (3.17.2.8 a, "
             & "3.17.2.8.1)");
      EVC_Core.Initialise;
   end Version_Level_Switch;

   --  3.17.2.3, 3.17.3.5 d): a telegram of 4.0, above the envelope, is
   --  ignored: the X of the group is that of its other telegram
   procedure Version_Ignored is
   begin
      Start_X;
      EVC_Core.Set_Mode_For_Test (M_SR, L1);
      Stand_X (100);
      Add_Version_Group (1, 50, 16#30#, True, 16#21#);
      Add_Version_Group (2, 150, 16#30#);
      Version_Second (Track_N) := 16#40#;
      Run_X (10_000);
      Check (SV.Operated = 2, "version: ordered to 2.1 (3.17.2.5)");
      Run_X (20_000);
      Check (SV.Operated = 3,
             "version: a group of a 3.0 and a 4.0 telegram: the 4.0 one "
             & "ignored (3.17.3.5 d), the group's X is 3 and raises the "
             & "operated X (3.17.2.3)");
      EVC_Core.Initialise;
   end Version_Ignored;

   --  3.17.2.3, 3.17.2.5, 3.17.2.7, 3.17.2.8 d): the operated version
   --  in relation to the balise groups, in level 1
   procedure Scenario_Version_Balise_Groups is
   begin
      Start_X;
      EVC_Core.Set_Mode_For_Test (M_SR, L1);
      Stand_X (100);
      Add_Version_Group (1, 50, 16#21#);
      Add_Version_Group (2, 150, 16#30#, True, 16#21#);
      Add_Version_Group (3, 250, 16#21#, True, 16#10#);
      Add_Version_Group (4, 350, 16#21#);
      Add_Version_Group (5, 450, 16#30#);
      Run_X (10_000);
      Check (SV.Operated = 3,
             "version: a group of 2.1 does not lower the operated 3.0 "
             & "(3.17.2.3: only a higher X)");
      Run_X (20_000);
      Check (SV.Operated = 2,
             "version: the order of packet 2 to 2.1 in a group of 3.0 "
             & "executed at once (3.17.2.5)");
      Run_X (30_000);
      Check (SV.Operated = 1,
             "version: the order to 1.0 in a group of 2.1 executed, "
             & "lower than the group's X (3.17.2.5, 3.17.2.5.1)");
      Run_X (40_000);
      Check (SV.Operated = 2,
             "version: after the order, a group of 2.1 raises the operated "
             & "X to 2 (3.17.2.3 applies again, 3.17.2.5)");
      Run_X (50_000);
      Check (SV.Operated = 3,
             "version: a group of 3.0 raises it to 3 (3.17.2.3)");
      SV.Take_Balise_Group (3, True, 16#40#, False);
      Check (SV.Operated = 3,
             "version: an order to an X outside the envelope leaves the "
             & "operated version unchanged (3.17.2.7)");
      SV.Take_Balise_Group (1, False, 0, True);
      Check (SV.Operated = 1,
             "version: at a country mismatch the group's X is operated, "
             & "even lower (3.17.2.6)");
      SV.Follow (True, True, 16#22#);
      SV.Take_Balise_Group (3, True, 16#10#, False);
      Check (SV.Operated = 2,
             "version: while the RBC's X governs, neither the groups nor "
             & "their orders change it (3.17.2.8)");
      SV.Follow (False, False, 16#22#);
      SV.Take_Balise_Group (3, False, 0, False);
      Check (SV.Operated = 3,
             "version: out of level 2 the control by the groups applies "
             & "again (3.17.2.8 d)");
      Version_Ignored;
      Version_Level_Switch;
   end Scenario_Version_Balise_Groups;

   --  3.17.2.6, 3.17.3.4.1: the country check of the operated version
   --  judged against a set of national values applicable immediately
   --  carried by the same group message, in level 1
   procedure Scenario_Version_Country_Set is
      use type ETCS_Variables.NID_C_T;
      P : ETCS_Track_Packets.P3.Packet_T;
   begin
      Start_X;
      EVC_Core.Set_Mode_For_Test (M_SR, L1);
      Stand_X (100);
      P.Q_DIR := 2;
      P.Q_SCALE := 1;
      P.D_VALIDNV := 32_767;
      P.NID_C := 123;
      Add_Version_Group (1, 50, 16#30#);
      Carry (Track_N, 0, P);
      Add_Version_Group (2, 150, 16#21#);
      Country (Track_N) := 77;
      P.NID_C := 5;
      P.N_ITER := 1;
      P.NID_C_List (1) := 77;
      Carry (Track_N, 0, P);
      Add_Version_Group (3, 250, 16#21#);
      Country (Track_N) := 9;
      Run_X (10_000);
      Check (SV.Operated = 3
             and then EVC_National_Values.Current.Countries (1) = 123,
             "version: the set of 123 applicable now, no mismatch");
      Run_X (20_000);
      Check (SV.Operated = 3,
             "version: a group of country 77 carrying an immediate set "
             & "that lists 77 is no country mismatch (3.17.2.6, 3.17.3.4.1)");
      Check (EVC_National_Values.Current.Countries (2) = 77,
             "version: the set of the group of 77 in use");
      Run_X (30_000);
      Check (SV.Operated = 2,
             "version: a group of country 9 without a set is a mismatch, "
             & "its X operated (3.17.2.6)");
   end Scenario_Version_Country_Set;

   --  The rules of the cycle as EVC_Core.Modes computes them
   function Rules return SV.Rules_T is
     (SV.Rules_Of (SV.Operated, R.Supervising_Version_Known,
                   (if R.Supervising_Version_Known
                    then R.Info (R.Session_T (R.Supervising)).Version
                    else 0)));

   procedure Scenario_Version_Rules is
      use type SV.Rules_T;
   begin
      Check (SV.Below (16#22#, 2, 3) and then not SV.Below (16#23#, 2, 3)
             and then SV.Below (16#11#, 2, 2)
             and then SV.Below (16#21#, 2, 2)
             and then not SV.Below (16#22#, 2, 2)
             and then not SV.Below (16#30#, 2, 3),
             "version rules: 2.2 and 1.1 below 2.3, 2.1 below 2.2, 2.2 "
             & "not, 3.0 not below 2.3 (7.5.1.79)");

      --  X = 1 by a group's order in level 1, no RBC: every rule of 6.6.2
      Start_X;
      EVC_Core.Set_Mode_For_Test (M_SR, L1);
      Stand_X (100);
      Add_Version_Group (1, 50, 16#30#, True, 16#11#);
      Run_X (10_000);
      Check (SV.Operated = 1 and then not R.Supervising_Version_Known
             and then Rules = (others => True),
             "version rules: 1.1 ordered by a group (3.17.2.5), every "
             & "exception of 6.6.2 applies (6.6.2.1.1 to 6.6.2.3.7)");
      EVC_Core.Initialise;

      --  X = 2 with an RBC of 2.1 supervising: 6.6.4.1.1 to 6.6.4.3.1
      Open_With (16#21#);
      Check (SV.Operated = 2
             and then Rules = (Engine_Front | TSR_Estimated
                               | ASP_Lower_Categories
                               | No_Supervised_Manoeuvre => True,
                               others => False),
             "version rules: an RBC of 2.1 supervising, X = 2: the engine's "
             & "front, the TSR at its estimated location, the ASP of the "
             & "lower categories, no Supervised Manoeuvre (6.6.4.1.1 to "
             & "6.6.4.3.1)");

      --  X = 2 with an RBC of 2.3: only the two rules of X = 2 itself
      Open_With (16#23#);
      Check (SV.Operated = 2
             and then Rules = (TSR_Estimated | ASP_Lower_Categories => True,
                               others => False),
             "version rules: an RBC of 2.3 supervising: the TSR and ASP "
             & "rules of X = 2 alone (6.6.4.1.2, 6.6.4.1.3; 6.6.4.1.1, "
             & ".2.1, .3.1 only for 2.0 .. 2.2)");

      --  3.0 everywhere: none
      Open_With (16#30#);
      Check (SV.Operated = 3 and then Rules = (others => False),
             "version rules: an RBC of 3.0 supervising, X = 3: no rule of "
             & "chapter 6");

      --  6.6.3.4.1.2: an RBC of 1.1, no acknowledgement of the 159
      --  awaited, the session kept
      Open_With (16#11#);
      Stand_X (32_000);
      Check (R.Info (1).State = R.Established and then Output_Of (156) = 0
             and then SV.Operated = 1,
             "version rules: no acknowledgement awaited from an RBC of 1.1, "
             & "the session kept (6.6.3.4.1.2: 3.5.3.7.4, .4.1 not applied)");
      EVC_Core.Initialise;
   end Scenario_Version_Rules;

   --  3.17.3.5 c), 6.6.3.1: a group of 1.0 carrying a packet 5, whose
   --  layout is that of 4.0.0, and a packet 3 in its layout of X = 1:
   --  the telegrams are read, the linking taken, the national values of
   --  the old layout not (their translation, 6.6.3.2, not built)
   procedure Scenario_Version_Telegram_Read is
      use type EVC_National_Values.Set_T;
      P      : ETCS_Track_Packets.P3_V1_0.Packet_T;
      W      : Writer_T;
      OK     : Boolean;
      Before : constant EVC_National_Values.Set_T :=
        EVC_National_Values.Current;
      Refused  : Natural;
      Accepted : Natural;
   begin
      Start_X;
      EVC_Core.Set_Mode_For_Test (M_SR, L1);
      Stand_X (100);
      Refused :=
        EVC_Received.Telegram_Count (ETCS_Telegram.Unsupported_Version);
      Accepted := EVC_Received.Telegram_Count (ETCS_Telegram.Accepted);
      Add_Group (With_Links (Group (1, 50), Link_To ((1 => 100), (1 => 2))));
      Version (Track_N) := 16#10#;
      P.Q_DIR := 2;
      P.Q_SCALE := 1;
      P.D_VALIDNV := 32_767;
      P.V_NVSHUNT := 8;
      P.M_NVCONTACT := 2;
      P.T_NVCONTACT := 255;
      P.D_NVSTFF := 32_767;
      ETCS_Track_Packets.P3_V1_0.Encode (P, W, OK);
      Finish_Carry (Track_N, 0, W, OK);
      Add_Group (Group (2, 150));
      Version (Track_N) := 16#10#;
      Run_X (10_000);
      Check (EVC_Received.Telegram_Count (ETCS_Telegram.Unsupported_Version)
             = Refused
             and then EVC_Received.Telegram_Count (ETCS_Telegram.Accepted)
                      = Accepted + 2
             and then EVC_Received.Last_Telegram.Header.M_VERSION = 16#10#,
             "version telegram: the two telegrams of 1.0 read, not refused "
             & "(3.17.3.5 c)");
      Check (EVC_Position.Linking.Stored
             and then Natural (EVC_Position.Linking.Ref_Id.NID_BG) = 1,
             "version telegram: the group of 1.0 used, its linking taken "
             & "(3.17.3.5 c), its packet 3 of X = 1 translated, 6.6.3.2.3)");
      Check (EVC_National_Values.Current /= Before
             and then EVC_National_Values.Current.Values.V_NVSHUNT = 1_111,
             "version telegram: the national values of the layout of "
             & "X = 1 taken (V_NVSHUNT 40 km/h, 6.6.3.2.3)");
      Check (SV.Operated = 3,
             "version telegram: a group of 1.0 does not lower the operated "
             & "3.0 (3.17.2.3: only a higher X)");
      EVC_Core.Initialise;
   end Scenario_Version_Telegram_Read;

   --  The start and end (cm along the line) of the MRSP's segment of
   --  40 km/h after a TSR of 100 m at 300 m from the first group of two,
   --  the train in FS past the second (a relocation by 3.6.4.2.5 c), the
   --  first group ordering 2.0 when Order; when Late, the second group
   --  orders it and the MRSP is read in the cycle the order is executed
   procedure TSR_Run (Order : Boolean; S, F : out Integer_64;
                      Late : Boolean := False) is
      P : ETCS_Track_Packets.P65.Packet_T;
   begin
      S := -1;
      F := -1;
      Start_X;
      Add_Version_Group (10, 100, 16#30#, Order and then not Late, 16#20#);
      Add_Version_Group (20, 200, (if Order and then not Late then 16#20#
                                   else 16#30#), Late, 16#20#);
      Carry (1, 0, SSP ((1 => (0, 160, False))));
      P.Q_DIR := 1;
      P.Q_SCALE := 1;
      P.NID_TSR := 9;
      P.D_TSR := 300;
      P.L_TSR := 100;
      P.Q_FRONT := 1;
      P.V_TSR := 8;
      Carry (1, 0, P);
      if Late then
         Run_X (19_000);
         while SV.Operated /= 2 and then Train_Cm < 25_000 loop
            Step_X (100);
         end loop;
      else
         Run_X (25_000);
      end if;
      declare
         Snap : constant EVC_Supervision_Input.Snapshot_T :=
           EVC_Stored_Information.Current;
      begin
         for K in 1 .. Snap.MRSP.Count loop
            if Snap.MRSP.Segments (K).Speed = 1_111
              and then K < Snap.MRSP.Count
            then
               S := Integer_64 (Snap.MRSP.Segments (K).Start);
               F := Integer_64 (Snap.MRSP.Segments (K + 1).Start);
            end if;
         end loop;
      end;
   end TSR_Run;

   procedure Scenario_Version_TSR is
      S3, F3, S2, F2 : Integer_64;
   begin
      TSR_Run (False, S3, F3);
      Check (SV.Operated = 3 and then S3 > 0 and then S3 < 40_000
             and then F3 > 50_000,
             "version TSR: X = 3, from its max start to its min end "
             & "(3.6.4.2.4 Table 2a)");
      TSR_Run (True, S2, F2);
      Check (SV.Operated = 2 and then Rules.TSR_Estimated
             and then S2 = 40_000 and then F2 = 50_000,
             "version TSR: X = 2 ordered by a group, from its estimated "
             & "start to its estimated end in FS (6.6.4.1.2, 6.6.2.1.3)");
    --  3.17.2.5: the TSR stored before the group whose order takes
    --  2.0, the MRSP of the cycle the order is executed in: the rule of
    --  the version operated (6.6.2.1.3), not of the one before
    TSR_Run (True, S2, F2, Late => True);
    Check (SV.Operated = 2 and then S2 = 40_000 and then F2 = 50_000,
           "version TSR: X = 2 ordered by the group after the TSR's, in "
           & "the cycle of the order from its estimated start to its "
           & "estimated end (3.17.2.5, 6.6.2.1.3), got"
           & SV.Operated'Image & S2'Image & F2'Image);
    EVC_Core.Initialise;
 end Scenario_Version_TSR;

   --  The ASP taken from a group's packet 51 (the first group orders 2.0
   --  when Order) by a train of category C2 (4): a first element of
   --  A 60, B1 40, C2 50 and C4 30 km/h, a second of A 60 alone; Count
   --  and V the ASP elements stored and the first one's speed (cm/s);
   --  On: the group carrying the packet 51
   procedure ASP_Run (Order : Boolean; Count, V : out Natural;
                      On : Positive := 2)
   is
      P   : T51.Packet_T;
      Cat : EVC_Train_Data.Categories_T;
   begin
      Start_X;
      Cat := EVC_Train_Data.Categories;
      Cat.Axle_Load := 4;
      EVC_Train_Data.Set (EVC_Train_Data.Data, Cat);
      Add_Version_Group (10, 100, 16#30#, Order, 16#20#);
      Add_Version_Group (20, 200, (if Order then 16#20# else 16#30#));
      P.Q_DIR := 1;
      P.Q_SCALE := 1;
      P.Q_TRACKINIT := 0;
      P.Has_D_AXLELOAD := True;
      P.D_AXLELOAD := 200;
      P.L_AXLELOAD := 100;
      P.Q_FRONT := 1;
      P.N_ITER := 4;
      P.M_AXLELOADCAT_List (1) := (M_AXLELOADCAT => 0, V_AXLELOAD => 12);
      P.M_AXLELOADCAT_List (2) := (M_AXLELOADCAT => 2, V_AXLELOAD => 8);
      P.M_AXLELOADCAT_List (3) := (M_AXLELOADCAT => 4, V_AXLELOAD => 10);
      P.M_AXLELOADCAT_List (4) := (M_AXLELOADCAT => 6, V_AXLELOAD => 6);
      P.N_ITER_2 := 1;
      P.D_AXLELOAD_List (1).D_AXLELOAD := 300;
      P.D_AXLELOAD_List (1).L_AXLELOAD := 100;
      P.D_AXLELOAD_List (1).Q_FRONT := 1;
      P.D_AXLELOAD_List (1).N_ITER := 1;
      P.D_AXLELOAD_List (1).M_AXLELOADCAT_List (1) :=
        (M_AXLELOADCAT => 0, V_AXLELOAD => 12);
      Carry (On, 0, P);
      Run_X (25_000);
      Count := EVC_Track_Description.ASP.Count;
      V := (if Count > 0 then Natural (EVC_Track_Description.ASP.List (1).Value)
            else 0);
   end ASP_Run;

   procedure Scenario_Version_ASP is
      C3, V3, C2, V2 : Natural;
   begin
      ASP_Run (False, C3, V3);
      Check (SV.Operated = 3 and then C3 = 1 and then V3 > 1_111
             and then V3 < 1_666,
             "version ASP: X = 3, the speed of the train's category C2 "
             & "alone, no element where it is not listed (3.11.4.3)");
      ASP_Run (True, C2, V2);
      Check (SV.Operated = 2 and then C2 = 2 and then V2 = 1_111,
             "version ASP: X = 2 ordered by the group, the lowest speed of "
             & "the categories up to C2 (B1 40 km/h, not C4), an element of "
             & "A alone taken (6.6.4.1.3, 6.6.2.1.4)");
      ASP_Run (True, C2, V2, On => 1);
      Check (SV.Operated = 2 and then C2 = 2 and then V2 = 1_111,
             "version ASP: the packet 51 in the group that orders 2.0, "
             & "taken by the X of the order (3.17.2.5, 6.6.2.1.4):"
             & Natural'Image (C2) & Natural'Image (V2));
      EVC_Core.Initialise;
   end Scenario_Version_ASP;

   --  A train of axle load category C2 (4) passes a group of 2.1 (Old)
   --  or 3.0 whose second group gives the route suitability of axle
   --  load at 200 m: up to B1 (M_AXLELOADCAT 2 in the layout of X = 2,
   --  M_LINEAXLELOADCAT A, HS17, B1 in the layout of 4.0.0); S the first
   --  route suitability stored, Unsuitable whether it is unsuitable for
   --  the train
   procedure Suitability_Run (Old : Boolean;
                              S : out EVC_Track_Description.Suitability_T;
                              Unsuitable : out Boolean)
   is
      Tel : constant ETCS_Variables.M_VERSION_T :=
        (if Old then 16#21# else 16#30#);
      Cat : EVC_Train_Data.Categories_T;
      W   : Writer_T;
      OK  : Boolean;
   begin
      Start_X;
      Cat := EVC_Train_Data.Categories;
      Cat.Axle_Load := 4;
      EVC_Train_Data.Set (EVC_Train_Data.Data, Cat);
      Add_Version_Group (10, 100, Tel);
      Add_Version_Group (20, 200, Tel);
      if Old then
         declare
            P : ETCS_Track_Packets.P70_V2_0.Packet_T;
         begin
            P.Q_DIR := 1;
            P.Q_SCALE := 1;
            P.Q_TRACKINIT := 0;
            P.Has_D_SUITABILITY := True;
            P.D_SUITABILITY := 200;
            P.Q_SUITABILITY := 1;
            P.Has_M_AXLELOADCAT := True;
            P.M_AXLELOADCAT := 2;
            ETCS_Track_Packets.P70_V2_0.Encode (P, W, OK);
         end;
      else
         declare
            P : ETCS_Track_Packets.P70.Packet_T;
         begin
            P.Q_DIR := 1;
            P.Q_SCALE := 1;
            P.Q_TRACKINIT := 0;
            P.Has_D_SUITABILITY := True;
            P.D_SUITABILITY := 200;
            P.Q_SUITABILITY := 1;
            P.Has_M_LINEAXLELOADCAT := True;
            P.M_LINEAXLELOADCAT := 7;
            ETCS_Track_Packets.P70.Encode (P, W, OK);
         end;
      end if;
      Finish_Carry (2, 0, W, OK);
      Run_X (25_000);
      S := EVC_Track_Description.Suitability (1);
      Unsuitable := EVC_Track_Description.Unsuitable (S, Cat);
   end Suitability_Run;

   procedure Scenario_Version_Route_Suitability is
      use type EVC_Track_Description.Suitability_T;
      S3, S2 : EVC_Track_Description.Suitability_T;
      U3, U2 : Boolean;
   begin
      Suitability_Run (False, S3, U3);
      Check (S3.Used and then S3.Kind = 1 and then S3.Value = 7 and then U3,
             "version suitability: X = 3, the axle load up to B1 stored, the "
             & "route unsuitable for a train of C2 (3.12.2.3 c)");
      Suitability_Run (True, S2, U2);
      Check (S2.Used and then S2.Kind = 1 and then S2.Value = 7 and then U2,
             "version suitability: a packet 70 of 2.1, M_AXLELOADCAT B1 "
             & "translated to A, HS17, B1, the route unsuitable as with X = 3 "
             & "(6.6.5.2.2, 6.6.3.2.3 [18])");
      Check (S2 = S3,
             "version suitability: the same route suitability stored from "
             & "the telegram of 2.1 and that of 3.0 (6.6.5.1.2)");
      EVC_Core.Initialise;
   end Scenario_Version_Route_Suitability;

   --  A text from the group 10 at 100 m (its telegram of 3.0, which
   --  orders 1.0 when Order), shown at once up to 1000 m from its start,
   --  to be acknowledged, the acknowledgement a necessary condition
   --  (Q_CONFTEXTDISPLAY 1); acknowledged at 200 m. Before: displayed
   --  before the acknowledgement; After: displayed at 300 m
   procedure Ack_Run (Order : Boolean; Before, After : out Boolean) is
      C  : Sim_Telegrams.Text_Conditions_T;
      W  : Writer_T;
      OK : Boolean;
      Id : Natural := 0;
   begin
      Start_X;
      Add_Version_Group (10, 100, 16#30#, Order, 16#10#);
      C.L_M := 1000;
      C.Confirm := 1;
      C.Ack_Ends := False;
      ETCS_Track_Packets.P73.Encode
        (Sim_Telegrams.Plain_Text ("Note", C), W, OK);
      Check (OK, "version text: packet 73 encoded");
      Carry_Writer (Track_N, 0, W);
      Run_X (20_000);
      Before := EVC_Text_Messages.Displayed = 1;
      for S in 1 .. EVC_Text_Messages.Max_Messages loop
         if EVC_Text_Messages.Shown (S) then
            Id := Natural (EVC_Text_Messages.Shown_Output (S).Id);
         end if;
      end loop;
      Send (Frame (EVC_DMI_Port.MSG_DRIVER_ACTION,
                   (2, 3, 0, Byte (Id mod 256), Byte (Id / 256))));
      Run_X (30_000);
      After := EVC_Text_Messages.Displayed = 1;
   end Ack_Run;

   procedure Scenario_Version_Text_Ack is
      B3, A3, B1, A1 : Boolean;
   begin
      Ack_Run (False, B3, A3);
      Check (SV.Operated = 3 and then B3 and then A3,
             "version text: X = 3, the acknowledgement a necessary "
             & "condition, the text kept to its end (3.12.3.4.7.2, "
             & "3.12.3.4.3.2 b)");
      Ack_Run (True, B1, A1);
      Check (SV.Operated = 1 and then B1 and then not A1,
             "version text: X = 1 ordered by the group, the "
             & "acknowledgement ends the text display (6.6.2.1.1)");
      EVC_Core.Initialise;
   end Scenario_Version_Text_Ack;

   --  7.3.3.4, 3.17.3.11 a), 3.17.3.5 b), 3.16.1.1: a group whose telegram
   --  carries a packet number the list of its version does not have is
   --  not used, unless the version only differs by Y above the highest of
   --  the on-board; a radio message of an RBC of 1.0 carrying a packet in
   --  the layout of X = 1 (the 45, translated) is used
   procedure Scenario_Version_Rejections is
      procedure Group_With_Unknown (Tel   : ETCS_Variables.M_VERSION_T;
                                    Taken : Boolean;
                                    What  : String)
      is
         W  : Writer_T;
      begin
         Start_X;
         EVC_Core.Set_Mode_For_Test (M_SR, L1);
         Stand_X (100);
         Add_Group
           (With_Links (Group (1, 50), Link_To ((1 => 100), (1 => 2))));
         Version (Track_N) := Tel;
         --  NID_PACKET 100 (no packet of 7.4.1.1), Q_DIR 2, L_PACKET 23
         ETCS_Bits.Write (W, 8, 100);
         ETCS_Bits.Write (W, 2, 2);
         ETCS_Bits.Write (W, 13, 23);
         Finish_Carry (Track_N, 0, W, True);
         Add_Group (Group (2, 150));
         Version (Track_N) := Tel;
         Run_X (10_000);
         Check ((EVC_Position.Linking.Stored
                 and then Natural (EVC_Position.Linking.Ref_Id.NID_BG) = 1)
                = Taken,
                What);
         EVC_Core.Initialise;
      end Group_With_Unknown;

      W      : Writer_T;
      V      : ETCS_Message.Value_Array := (others => 0);
      P      : ETCS_Track_Packets.P45_V1_0.Packet_T;
      OK     : Boolean;
      From   : Natural;
      Count  : Natural;
      Error  : Natural;
   begin
      Group_With_Unknown
        (48, False, "version rejections: a group of 3.0 with a packet "
         & "number of no version not used, its linking not taken (7.3.3.4, "
         & "3.16.1.1)");
      Group_With_Unknown
        (49, True, "version rejections: a group of 3.1 with the same "
         & "packet: the unknown packet ignored, the linking taken "
         & "(3.17.3.11 a))");

      Open_With (16);
      From := Radio_Outputs;
      V (3) := Now_T;
      Start_Message (W, MCat.Track_M24, V);
      P.Q_DIR := 2;
      P.L_PACKET := 47;
      P.NID_MN := 1;
      ETCS_Track_Packets.P45_V1_0.Encode (P, W, OK);
      Give_Radio_Message (1, Message_Bytes (W));
      Stand;
      Balise_Error_Reports (From, Count, Error);
      --  the codec accepts it (its packet indexed with the layout of
      --  X = 1); every layout of X = 1 is translated now (the packet 45
      --  by 6.6.3.2.3 [23]): the message is usable, no M_ERROR 3 (the
      --  branch of EVC_Core.Inputs.Read_Radio_Messages that reports it
      --  for an untranslated layout: Scenario of the error reports in
      --  EVC_Test_Sessions)
      Check (OK
             and then MCat."=" (EVC_Received.Last_Kind, MCat.Track_M24)
             and then not EVC_Received.Last_Message_Unusable (16)
             and then Count = 0,
             "version rejections: message 24 of an RBC of 1.0 with a packet "
             & "45 of X = 1, translated: used (6.6.3.2.3 [23]), reports"
             & Natural'Image (Count) & Natural'Image (Error));
      EVC_Core.Initialise;
   end Scenario_Version_Rejections;

   --  A train in SR, level 1, passes a group of the version Tel at 100 m
   --  carrying a packet 45 (NID_MN 16#123456#) when With_45, a packet 245
   --  of Q_NETWORKTYPE Type_245 when it is 0 .. 2; a group of 3.0 carries
   --  the packet 45 of the current version with Q_NETWORKTYPE 2 instead;
   --  N the radio network after it
   procedure Network_Run (Tel      : ETCS_Variables.M_VERSION_T;
                          With_45  : Boolean;
                          Type_245 : Integer;
                          N        : out R.Network_T)
   is
      W  : Writer_T;
      OK : Boolean := True;
      G  : Boolean := True;
   begin
      EVC_Config.Set_Radio_For_Test
        ((Sessions => 1, Engine_Id => 76_000, others => <>));
      Start_X;
      EVC_Core.Set_Mode_For_Test (M_SR, L1);
      Stand_X (100);
      Add_Version_Group (10, 100, Tel);
      if With_45 and then Tel = 16#30# then
         declare
            P : ETCS_Track_Packets.P45.Packet_T;
         begin
            P.Q_DIR := 2;
            P.Q_NETWORKTYPE := 2;
            P.Has_NID_MN := True;
            P.NID_MN := 16#123456#;
            ETCS_Track_Packets.P45.Encode (P, W, G);
            if not G then OK := False; end if;
         end;
      elsif With_45 then
         declare
            P : ETCS_Track_Packets.P45_V2_0.Packet_T;
         begin
            P.Q_DIR := 2;
            P.NID_MN := 16#123456#;
            ETCS_Track_Packets.P45_V2_0.Encode (P, W, G);
            if not G then OK := False; end if;
         end;
      end if;
      if Type_245 in 0 .. 2 then
         declare
            P : ETCS_Track_Packets.P245_V2_3.Packet_T;
         begin
            P.Q_DIR := 2;
            P.Q_NETWORKTYPE := ETCS_Variables.Q_NETWORKTYPE_T (Type_245);
            ETCS_Track_Packets.P245_V2_3.Encode (P, W, G);
            if not G then OK := False; end if;
         end;
      end if;
      Finish_Carry (Track_N, 0, W, OK);
      Add_Version_Group (20, 200, Tel);
      Run_X (25_000);
      N := R.Network;
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
      EVC_Core.Initialise;
   end Network_Run;

   procedure Scenario_Version_Network is
      use type EVC_Config.Network_Type_T;
      use type ETCS_Variables.NID_MN_T;
      N3, N2, N1, N0 : R.Network_T;
   begin
      Network_Run (16#30#, True, -1, N3);
      Check (N3.Net_Type = EVC_Config.GSMR and then N3.NID_MN = 16#123456#,
             "version network: X = 3, the packet 45 of GSM-R taken "
             & "(3.5.6.5)");
      Network_Run (16#21#, True, -1, N2);
      Check (N2.Net_Type = EVC_Config.GSMR and then N2.NID_MN = 16#123456#,
             "version network: a packet 45 of 2.1 without a packet 245 "
             & "taken as a packet 45 of Q_NETWORKTYPE 2 (6.6.5.2.7), got"
             & N2.NID_MN'Image);
      Network_Run (16#23#, True, 1, N1);
      Check (N1.Net_Type = EVC_Config.FRMCS_GSMR
             and then N1.NID_MN = 16#123456#,
             "version network: a packet 245 of 2.3 with Q_NETWORKTYPE 1 "
             & "incorporated in the packet 45 of the same group "
             & "(6.6.5.2.6), got " & N1.Net_Type'Image);
      Network_Run (16#23#, False, 0, N0);
      Check (N0.Net_Type = EVC_Config.FRMCS,
             "version network: a packet 245 of 2.3 with Q_NETWORKTYPE 0 "
             & "alone taken as a packet 45 of type 0 (6.6.5.2.5), got "
             & N0.Net_Type'Image);
      --  6.5.2.4.5, 8.4.1.4: a packet 45 beside a packet 245 of type 0 in
      --  one telegram are two packets 45 for one direction, a composition
      --  rule of the trackside the on-board does not judge: both taken in
      --  their order, the later (the 245, a packet 45 of type 0 by
      --  6.6.5.2.5) decides the network
      Network_Run (16#23#, True, 0, N0);
      Check (N0.Net_Type = EVC_Config.FRMCS,
             "version network: a packet 45 and a packet 245 of type 0 in "
             & "one telegram, the later taken (6.5.2.4.5 not judged), got "
             & N0.Net_Type'Image & N0.NID_MN'Image);
   end Scenario_Version_Network;

   --  A group of 3.0 at 30 m gives a set of national values for the
   --  country of the groups (V_NVLIMSUPERV 150 km/h, Q_NVLOCACC 20 m,
   --  M_NVEBCL 3), ordering 1.1 when Order; a group at 50 m of 1.0 (Old)
   --  or 3.0 then carries a packet 5 and a set in the layout of its
   --  version, the same values but V_NVSTFF 60 km/h and D_NVROLL 5 m
   --  (that of 4.0.0 with the first group's V_NVLIMSUPERV, Q_NVLOCACC and
   --  braking values). Wide: that set is for the countries 123 and 124,
   --  and the train runs on over the group at 150 m and a third group, of
   --  the country 124, at 250 m. S the set
   --  in use after, Linked whether the linking of the second group is
   --  taken
   procedure NV_Run (Old, Order : Boolean;
                     S          : out EVC_National_Values.Set_T;
                     Linked     : out Boolean;
                     Wide       : Boolean := False;
                     Braking    : Boolean := False;
                     Only_203   : Boolean := False)
   is
      Base : ETCS_Track_Packets.P3.Packet_T;
      W    : Writer_T;
      OK   : Boolean;
   begin
      Base.Q_DIR := 2;
      Base.Q_SCALE := 1;
      Base.D_VALIDNV := 32_767;
      Base.NID_C := 123;
      Base.V_NVSHUNT := 6;
      Base.V_NVSTFF := 8;
      Base.V_NVONSIGHT := 6;
      Base.V_NVLIMSUPERV := 30;
      Base.V_NVUNFIT := 20;
      Base.V_NVREL := 8;
      Base.D_NVROLL := 2;
      Base.V_NVSUPOVTRP := 6;
      Base.D_NVOVTRP := 200;
      Base.T_NVOVTRP := 60;
      Base.D_NVPOTRP := 200;
      Base.M_NVCONTACT := 2;
      Base.T_NVCONTACT := 255;
      Base.D_NVSTFF := 32_767;
      Base.Q_NVLOCACC := 20;
      Base.M_NVEBCL := 3;
      Base.M_NVKVINT := 35;
      Base.M_NVKRINT := 18;
      Base.M_NVKTINT := 22;
      Base.A_NVMAXREDADH1 := 20;
      Start_X;
      EVC_Core.Set_Mode_For_Test (M_SR, L1);
      Stand_X (100);
      Add_Version_Group (5, 30, 16#30#, Order, 16#11#);
      Carry (Track_N, 0, Base);
      if Braking then
         Base.M_NVEBCL := 5;
         Base.M_NVKTINT := 10;
         Base.A_NVMAXREDADH1 := 30;
      end if;
      Add_Group (With_Links (Group (1, 50), Link_To ((1 => 100), (1 => 2))));
      Version (Track_N) := (if Old then 16#10# else 16#30#);
      if Old then
         declare
            P : ETCS_Track_Packets.P3_V1_0.Packet_T;
         begin
            P.Q_DIR := Base.Q_DIR;
            P.Q_SCALE := Base.Q_SCALE;
            P.D_VALIDNV := Base.D_VALIDNV;
            P.N_ITER := (if Wide then 2 else 1);
            P.NID_C_List (1) := Base.NID_C;
            P.NID_C_List (2) := 124;
            P.V_NVSHUNT := Base.V_NVSHUNT;
            P.V_NVSTFF := 12;
            P.V_NVONSIGHT := Base.V_NVONSIGHT;
            P.V_NVUNFIT := Base.V_NVUNFIT;
            P.V_NVREL := Base.V_NVREL;
            P.D_NVROLL := 5;
            P.Q_NVSBTSMPERM := Base.Q_NVSBTSMPERM;
            P.Q_NVEMRRLS := Base.Q_NVEMRRLS;
            P.V_NVALLOWOVTRP := Base.V_NVALLOWOVTRP;
            P.V_NVSUPOVTRP := Base.V_NVSUPOVTRP;
            P.D_NVOVTRP := Base.D_NVOVTRP;
            P.T_NVOVTRP := Base.T_NVOVTRP;
            P.D_NVPOTRP := Base.D_NVPOTRP;
            P.M_NVCONTACT := Base.M_NVCONTACT;
            P.T_NVCONTACT := Base.T_NVCONTACT;
            P.M_NVDERUN := Base.M_NVDERUN;
            P.D_NVSTFF := Base.D_NVSTFF;
            P.Q_NVDRIVER_ADHES := Base.Q_NVDRIVER_ADHES;
            if not Only_203 then
               ETCS_Track_Packets.P3_V1_0.Encode (P, W, OK);
            end if;
            if Braking then
               declare
                  B : ETCS_Track_Packets.P203_V1_0.Packet_T;
               begin
                  B.Q_DIR := Base.Q_DIR;
                  B.Q_NVGUIPERM := Base.Q_NVGUIPERM;
                  B.Q_NVSBFBPERM := Base.Q_NVSBFBPERM;
                  B.Q_NVINHSMICPERM := Base.Q_NVINHSMICPERM;
                  B.A_NVMAXREDADH1 := Base.A_NVMAXREDADH1;
                  B.A_NVMAXREDADH2 := Base.A_NVMAXREDADH2;
                  B.A_NVMAXREDADH3 := Base.A_NVMAXREDADH3;
                  B.M_NVAVADH := Base.M_NVAVADH;
                  B.M_NVEBCL := Base.M_NVEBCL;
                  B.Q_NVKINT := Base.Q_NVKINT;
                  B.M_NVKTINT := Base.M_NVKTINT;
                  ETCS_Track_Packets.P203_V1_0.Encode (B, W, OK);
               end;
            end if;
         end;
      else
         Base.V_NVSTFF := 12;
         Base.D_NVROLL := 5;
         ETCS_Track_Packets.P3.Encode (Base, W, OK);
      end if;
      Finish_Carry (Track_N, 0, W, OK);
      Add_Group (Group (2, 150));
      Version (Track_N) := (if Old then 16#10# else 16#30#);
      if Wide then
         Add_Group (Group (3, 250));
         Country (Track_N) := 124;
      end if;
      Run_X (if Wide then 30_000 else 10_000);
      S := EVC_National_Values.Current;
      Linked := EVC_Position.Linking.Stored
        and then Natural (EVC_Position.Linking.Ref_Id.NID_BG) = 1;
      EVC_Core.Initialise;
   end NV_Run;

   procedure Scenario_Version_National_Values is
      use type EVC_National_Values.Countries_T;
      use type EVC_Supervision_Input.National_Values_T;
      use type ETCS_Variables.NID_C_T;
      use type EVC_Distances.Cm_T;
      S3, S1, SX, SW, SB3, SB1, SA : EVC_National_Values.Set_T;
      L3, L1, LX, LW, LB3, LB1, LA : Boolean;
   begin
      NV_Run (False, False, S3, L3);
      Check (L3 and then S3.From_Trackside
             and then S3.Values.V_NVSTFF = 1_666
             and then S3.Values.D_NVROLL = 500
             and then S3.Values.V_NVLIMSUPERV = 4_166
             and then S3.Values.M_NVEBCL = 3,
             "version national values: X = 3, the second group's set in "
             & "use (V_NVSTFF 60 km/h, D_NVROLL 5 m), its linking taken");
      NV_Run (True, False, S1, L1);
      Check (L1,
             "version national values: the group of 1.0 used, its linking "
             & "taken (its packet 3 of X = 1 translated, 6.6.3.2.3)");
      Check (S1.Values = S3.Values and then S1.Q_NVLOCACC = S3.Q_NVLOCACC
             and then S1.Country_Count = S3.Country_Count
             and then S1.Countries = S3.Countries,
             "version national values: the set of the packet 3 of X = 1 "
             & "in use as that of 4.0.0, with X = 3 operated the values in "
             & "use of V_NVLIMSUPERV, Q_NVLOCACC ([1b]) and the braking "
             & "values ([2]) kept");
      Check (S3.Limits_Of.Own and then S3.Braking_Of.Own
             and then not S1.Limits_Of.Own and then not S1.Braking_Of.Own
             and then S1.Limits_Of.Count = 1
             and then S1.Limits_Of.Countries (1) = 123
             and then S1.Braking_Of.Count = 1
             and then S1.Braking_Of.Countries (1) = 123,
             "version national values: the values kept from the set of "
             & "3.0 with its country 123, those of a set of 3.0 with the "
             & "set's countries");
      NV_Run (True, True, SX, LX);
      Check (LX and then SX.Values.V_NVSTFF = 1_666
             and then SX.Values.D_NVROLL = 500
             and then SX.Values.V_NVLIMSUPERV
                      = EVC_National_Values.Default_Values.V_NVLIMSUPERV
             and then SX.Q_NVLOCACC
                      = EVC_National_Values.Default_Set.Q_NVLOCACC
             and then SX.Values.M_NVEBCL = 3,
             "version national values: X = 1 operated, V_NVLIMSUPERV and "
             & "Q_NVLOCACC at their defaults ([1a]), the braking values in "
             & "use kept ([2])");
      NV_Run (True, False, SW, LW, Wide => True);
      Check (LW and then SW.From_Trackside
             and then SW.Values.V_NVSTFF = 1_666
             and then SW.Values.D_NVROLL = 500
             and then SW.Values.V_NVLIMSUPERV
                      = EVC_National_Values.Default_Values.V_NVLIMSUPERV
             and then SW.Q_NVLOCACC
                      = EVC_National_Values.Default_Set.Q_NVLOCACC
             and then SW.Values.M_NVEBCL
                      = EVC_National_Values.Default_Values.M_NVEBCL,
             "version national values: a set of X = 1 for the countries "
             & "123 and 124, X = 3 operated, a group of 124 read: the set "
             & "applicable there, V_NVLIMSUPERV, Q_NVLOCACC ([1b]) and the "
             & "braking values ([2]) kept for 123 alone, at their defaults "
             & "(3.18.2.5 second bullet)");
      NV_Run (False, False, SB3, LB3, Braking => True);
      NV_Run (True, False, SB1, LB1, Braking => True);
      Check (LB1 and then SB1.Values = SB3.Values
             and then SB1.Q_NVLOCACC = SB3.Q_NVLOCACC
             and then SB1.Values.M_NVEBCL = 5
             and then SB1.Braking_Of.Own and then not SB1.Limits_Of.Own,
             "version national values: a packet 3 of X = 1 with a packet "
             & "203 in its telegram: one set, as the packet 3 of 3.0 with "
             & "the same braking values (6.6.3.2.3 [16]), its linking taken");
      NV_Run (True, False, SA, LA, Braking => True, Only_203 => True);
      Check (LA and then SA.Values.M_NVEBCL = 3
             and then SA.Values.D_NVROLL = 200,
             "version national values: a packet 203 of X = 1 without a "
             & "packet 3 in its message: not used, the set in use kept, "
             & "the linking of its group taken");
   end Scenario_Version_National_Values;

   --  A train of the "Cant Deficiency" category 150 mm (NC_CDTRAIN 3)
   --  and of the passenger category passes two groups of 1.0 (Old) or
   --  3.0, the second giving an SSP of 100 km/h from its location to
   --  1000 m beyond with the specific SSPs, in the layout of X = 1:
   --  cant deficiency 130 mm 120 km/h (NC_DIFF 3, when With_CD), 300 mm
   --  140 km/h (NC_DIFF 8), passenger 130 km/h (NC_DIFF 11), or Spare
   --  (NC_DIFF 14) in place of the last; in the layout of 4.0.0 the same
   --  as the table of [3] translates them, the passenger SSP with
   --  Q_DIFF 2 (With_CD) or 1. S the SSP stored, M the MRSP
   procedure SSP_Run (Old, With_CD : Boolean;
                      S : out EVC_Profiles.Store_T;
                      M : out EVC_Supervision_Input.Speed_Profile_T;
                      Spare : Boolean := False)
   is
      Tel : constant ETCS_Variables.M_VERSION_T :=
        (if Old then 16#10# else 16#30#);
      Cat : EVC_Train_Data.Categories_T;
      W   : Writer_T;
      OK  : Boolean;
      N   : constant ETCS_Variables.N_ITER_T := (if With_CD then 3 else 2);
      F   : constant Positive := (if With_CD then 2 else 1);
   begin
      Start_X;
      Cat := EVC_Train_Data.Categories;
      Cat.Cant_Deficiency := 3;
      Cat.Other := 4;
      EVC_Train_Data.Set (EVC_Train_Data.Data, Cat);
      Add_Version_Group (10, 100, Tel);
      Add_Version_Group (20, 200, Tel);
      if Old then
         declare
            P : ETCS_Track_Packets.P27_V1_0.Packet_T;
         begin
            P.Q_DIR := 1;
            P.Q_SCALE := 1;
            P.D_STATIC := 0;
            P.V_STATIC := 20;
            P.Q_FRONT := 1;
            P.N_ITER := N;
            if With_CD then
               P.NC_DIFF_List (1) := (NC_DIFF => 3, V_DIFF => 24);
            end if;
            P.NC_DIFF_List (F) := (NC_DIFF => 8, V_DIFF => 28);
            P.NC_DIFF_List (F + 1) :=
              (NC_DIFF => (if Spare then 14 else 11), V_DIFF => 26);
            P.N_ITER_2 := 1;
            P.D_STATIC_List (1).D_STATIC := 1000;
            P.D_STATIC_List (1).V_STATIC := 127;
            ETCS_Track_Packets.P27_V1_0.Encode (P, W, OK);
         end;
      else
         declare
            P : ETCS_Track_Packets.P27.Packet_T;
         begin
            P.Q_DIR := 1;
            P.Q_SCALE := 1;
            P.D_STATIC := 0;
            P.V_STATIC := 20;
            P.Q_FRONT := 1;
            P.N_ITER := N;
            if With_CD then
               P.Q_DIFF_List (1) :=
                 (Q_DIFF => 0, Has_NC_CDDIFF => True, NC_CDDIFF => 2,
                  V_DIFF => 24, others => <>);
            end if;
            P.Q_DIFF_List (F) :=
              (Q_DIFF => 0, Has_NC_CDDIFF => True, NC_CDDIFF => 10,
               V_DIFF => 28, others => <>);
            P.Q_DIFF_List (F + 1) :=
              (Q_DIFF => (if With_CD then 2 else 1), Has_NC_DIFF => True,
               NC_DIFF => 2, V_DIFF => 26, others => <>);
            P.N_ITER_2 := 1;
            P.D_STATIC_List (1).D_STATIC := 1000;
            P.D_STATIC_List (1).V_STATIC := 127;
            ETCS_Track_Packets.P27.Encode (P, W, OK);
         end;
      end if;
      Finish_Carry (2, 0, W, OK);
      Run_X (25_000);
      S := EVC_Track_Description.SSP;
      M := EVC_Stored_Information.Current.MRSP;
   end SSP_Run;

   procedure Scenario_Version_SSP is
      use type EVC_Profiles.Store_T;
      use type EVC_Supervision_Input.Speed_Profile_T;
      S1, S3 : EVC_Track_Description.SSP_Store_T;
      M1, M3 : EVC_Supervision_Input.Speed_Profile_T;
   begin
      SSP_Run (False, True, S3, M3);
      Check (S3.Count = 1 and then S3.List (1).Value > 3_300
             and then S3.List (1).Value < 3_340,
             "version SSP: X = 3, the cant deficiency SSP of 130 mm (120 "
             & "km/h), the passenger SSP not replacing it (3.11.3.2.6)");
      SSP_Run (True, True, S1, M1);
      Check (S1 = S3 and then M1 = M3,
             "version SSP: a packet 27 of 1.0 with a cant deficiency SSP of "
             & "130 mm for a train of 150 mm: the SSP and the MRSP of its "
             & "translation, Q_DIFF 2 for the passenger SSP ([3], {1})");
      SSP_Run (False, False, S3, M3);
      Check (S3.Count = 1 and then S3.List (1).Value > 3_600
             and then S3.List (1).Value < 3_620,
             "version SSP: X = 3, the passenger SSP (130 km/h) replacing "
             & "the basic SSP (3.11.3.2.6 a))");
      SSP_Run (True, False, S1, M1);
      Check (S1 = S3 and then M1 = M3,
             "version SSP: a packet 27 of 1.0 without a cant deficiency SSP "
             & "up to the train's: the SSP and the MRSP of its translation, "
             & "Q_DIFF 1 for the passenger SSP ([3], {1})");
      SSP_Run (True, False, S1, M1, Spare => True);
      Check (S1.Count = 0,
             "version SSP: a packet 27 of 1.0 with NC_DIFF 14, a value "
             & "6.5.1.5.34 does not define: not taken (3.16.1.1.1)");
      EVC_Core.Initialise;
   end Scenario_Version_SSP;

   --  A group of 1.0 (Old) or 3.0 at 100 m gives an MA to 3000 m with
   --  an On Sight mode profile from 400 m to 600 m (its acknowledgement
   --  area 100 m), in the layout of X = 1 (no Q_MAMODE; M_MAMODE 2, a
   --  spare value of 6.5.1.5.28, when Spare) or of 4.0.0 with Q_MAMODE 1;
   --  P the first mode profile stored
   procedure Mode_Profile_Run
     (Old : Boolean; P : out EVC_Movement_Authority.Mode_Profile_T;
      Spare : Boolean := False)
   is
      W  : Writer_T;
      OK : Boolean;
   begin
      Start_X;
      Add_Version_Group (10, 100, (if Old then 16#10# else 16#30#));
      Carry (1, 0, SSP ((1 => (0, 100, False))));
      Carry (1, 0, Grad ((1 => (0, 0))));
      Carry (1, 1, MA_Of ((1 => 3000)));
      if Old then
         declare
            M : ETCS_Track_Packets.P80_V1_0.Packet_T;
         begin
            M.Q_DIR := 1;
            M.Q_SCALE := 1;
            M.D_MAMODE := 300;
            M.M_MAMODE := (if Spare then 2 else 0);
            M.V_MAMODE := 127;
            M.L_MAMODE := 200;
            M.L_ACKMAMODE := 100;
            ETCS_Track_Packets.P80_V1_0.Encode (M, W, OK);
         end;
      else
         declare
            M : ETCS_Track_Packets.P80.Packet_T;
         begin
            M.Q_DIR := 1;
            M.Q_SCALE := 1;
            M.D_MAMODE := 300;
            M.M_MAMODE := 0;
            M.V_MAMODE := 127;
            M.L_MAMODE := 200;
            M.L_ACKMAMODE := 100;
            M.Q_MAMODE := 1;
            ETCS_Track_Packets.P80.Encode (M, W, OK);
         end;
      end if;
      Finish_Carry (1, 1, W, OK);
      Run_X (20_000);
      P := EVC_Movement_Authority.Mode_Profile (1);
   end Mode_Profile_Run;

   procedure Scenario_Version_Mode_Profile is
      use type EVC_Movement_Authority.Mode_Profile_T;
      use type ETCS_Variables.M_MAMODE_T;
      P1, P3 : EVC_Movement_Authority.Mode_Profile_T;
   begin
      Mode_Profile_Run (False, P3);
      Check (P3.Used and then P3.Mode = 0 and then P3.SvL_At_Start,
             "version mode profile: X = 3, the On Sight profile with "
             & "Q_MAMODE 1 stored, its start a temporary SvL (3.12.4.7 a))");
      Mode_Profile_Run (True, P1);
      Check (P1 = P3,
             "version mode profile: a packet 80 of 1.0 gives the profile of "
             & "the packet of 4.0.0 with Q_MAMODE 1 ([7])");
      Mode_Profile_Run (True, P1, Spare => True);
      Check (not P1.Used,
             "version mode profile: a packet 80 of 1.0 with M_MAMODE 2, a "
             & "value 6.5.1.5.28 does not define: not taken (3.16.1.1.1)");
      EVC_Core.Initialise;
   end Scenario_Version_Mode_Profile;

   --  The packet 72 of 2.0, 2.1 (6.5.2.3.1.1.2) with the variables of P
   function To_72 (P : ETCS_Track_Packets.P73.Packet_T)
     return ETCS_Track_Packets.P72_V2_0.Packet_T
   is ((NID_PACKET => 72, Q_DIR => P.Q_DIR, L_PACKET => P.L_PACKET,
        Q_SCALE => P.Q_SCALE, Q_TEXTCLASS => P.Q_TEXTCLASS,
        Q_TEXTDISPLAY => P.Q_TEXTDISPLAY, D_TEXTDISPLAY => P.D_TEXTDISPLAY,
        M_MODETEXTDISPLAY => P.M_MODETEXTDISPLAY,
        M_LEVELTEXTDISPLAY => P.M_LEVELTEXTDISPLAY,
        Has_NID_NTC => P.Has_NID_NTC, NID_NTC => P.NID_NTC,
        L_TEXTDISPLAY => P.L_TEXTDISPLAY, T_TEXTDISPLAY => P.T_TEXTDISPLAY,
        M_MODETEXTDISPLAY_2 => P.M_MODETEXTDISPLAY_2,
        M_LEVELTEXTDISPLAY_2 => P.M_LEVELTEXTDISPLAY_2,
        Has_NID_NTC_2 => P.Has_NID_NTC_2, NID_NTC_2 => P.NID_NTC_2,
        Q_TEXTCONFIRM => P.Q_TEXTCONFIRM,
        Has_Q_CONFTEXTDISPLAY => P.Has_Q_CONFTEXTDISPLAY,
        Q_CONFTEXTDISPLAY => P.Q_CONFTEXTDISPLAY,
        Q_TEXTREPORT => P.Q_TEXTREPORT,
        Has_NID_TEXTMESSAGE => P.Has_NID_TEXTMESSAGE,
        NID_TEXTMESSAGE => P.NID_TEXTMESSAGE, NID_C => P.NID_C,
        NID_RBC => P.NID_RBC, L_TEXT => P.L_TEXT,
        X_TEXT_List =>
          ETCS_Track_Packets.P72_V2_0.X_TEXT_Array (P.X_TEXT_List)));

   --  The packet 76 of 2.0, 2.1 (6.5.2.3.1.1.3) with the variables of P
   function To_76 (P : ETCS_Track_Packets.P74.Packet_T)
     return ETCS_Track_Packets.P76_V2_0.Packet_T
   is ((NID_PACKET => 76, Q_DIR => P.Q_DIR, L_PACKET => P.L_PACKET,
        Q_SCALE => P.Q_SCALE, Q_TEXTCLASS => P.Q_TEXTCLASS,
        Q_TEXTDISPLAY => P.Q_TEXTDISPLAY, D_TEXTDISPLAY => P.D_TEXTDISPLAY,
        M_MODETEXTDISPLAY => P.M_MODETEXTDISPLAY,
        M_LEVELTEXTDISPLAY => P.M_LEVELTEXTDISPLAY,
        Has_NID_NTC => P.Has_NID_NTC, NID_NTC => P.NID_NTC,
        L_TEXTDISPLAY => P.L_TEXTDISPLAY, T_TEXTDISPLAY => P.T_TEXTDISPLAY,
        M_MODETEXTDISPLAY_2 => P.M_MODETEXTDISPLAY_2,
        M_LEVELTEXTDISPLAY_2 => P.M_LEVELTEXTDISPLAY_2,
        Has_NID_NTC_2 => P.Has_NID_NTC_2, NID_NTC_2 => P.NID_NTC_2,
        Q_TEXTCONFIRM => P.Q_TEXTCONFIRM,
        Has_Q_CONFTEXTDISPLAY => P.Has_Q_CONFTEXTDISPLAY,
        Q_CONFTEXTDISPLAY => P.Q_CONFTEXTDISPLAY,
        Q_TEXTREPORT => P.Q_TEXTREPORT,
        Has_NID_TEXTMESSAGE => P.Has_NID_TEXTMESSAGE,
        NID_TEXTMESSAGE => P.NID_TEXTMESSAGE, NID_C => P.NID_C,
        NID_RBC => P.NID_RBC, Q_TEXT => P.Q_TEXT));

   --  A text of the group 10 at 100 m whose telegram carries M_VERSION
   --  Tel: plain (packet 73, 72 for Tel 2.0, 2.1) or fixed (74, 76), its
   --  start level Start and end level End_L as coded by Tel, shown at
   --  once (no other start condition) up to 1000 m from its start, the
   --  train in level 1. Shown: displayed at 300 m; Ended: no longer
   --  displayed at 1300 m
   procedure Level_Text_Run (Tel    : ETCS_Variables.M_VERSION_T;
                             Plain  : Boolean;
                             Start  : ETCS_Variables.M_LEVELTEXTDISPLAY_T;
                             End_L  : ETCS_Variables.M_LEVELTEXTDISPLAY_T;
                             Shown  : out Boolean;
                             Ended  : out Boolean)
   is
      Old : constant Boolean := Tel in 16#20# | 16#21#;
      C   : Sim_Telegrams.Text_Conditions_T;
      W   : Writer_T;
      OK  : Boolean;
   begin
      Start_X;
      Add_Version_Group (10, 100, Tel);
      C.L_M := 1000;
      if Plain then
         declare
            P : ETCS_Track_Packets.P73.Packet_T :=
              Sim_Telegrams.Plain_Text ("Note", C);
         begin
            P.M_LEVELTEXTDISPLAY := Start;
            P.M_LEVELTEXTDISPLAY_2 := End_L;
            if Old then
               ETCS_Track_Packets.P72_V2_0.Encode (To_72 (P), W, OK);
            else
               ETCS_Track_Packets.P73.Encode (P, W, OK);
            end if;
         end;
      else
         declare
            P : ETCS_Track_Packets.P74.Packet_T :=
              Sim_Telegrams.Fixed_Text (0, C);
         begin
            P.M_LEVELTEXTDISPLAY := Start;
            P.M_LEVELTEXTDISPLAY_2 := End_L;
            if Old then
               ETCS_Track_Packets.P76_V2_0.Encode (To_76 (P), W, OK);
            else
               ETCS_Track_Packets.P74.Encode (P, W, OK);
            end if;
         end;
      end if;
      Check (OK, "version level text: the packet encoded");
      Carry_Writer (Track_N, 0, W);
      Add_Version_Group (20, 200, Tel);
      Run_X (30_000);
      Shown := EVC_Text_Messages.Displayed = 1;
      Run_X (130_000);
      Ended := EVC_Text_Messages.Displayed = 0;
      EVC_Core.Initialise;
   end Level_Text_Run;

   procedure Scenario_Version_Level_Text is
      S3, E3, S2, E2 : Boolean;
   begin
      for Plain in Boolean loop
         declare
            What : constant String :=
              (if Plain then "72 as 73" else "76 as 74");
         begin
            Level_Text_Run (16#30#, Plain, 4, 4, S3, E3);
            Level_Text_Run (16#21#, Plain, 5, 5, S2, E2);
            Check (S3 and then E3 and then S2 and then E2,
                   "version level text: " & What & ", M_LEVELTEXTDISPLAY 5"
                   & " of 2.1 (no level) as 4 of 3.0, the text shown and "
                   & "ended at its end location (6.6.3.2.3 [22]), got"
                   & S2'Image & E2'Image);
            Level_Text_Run (16#30#, Plain, 3, 4, S3, E3);
            Level_Text_Run (16#21#, Plain, 4, 5, S2, E2);
            Check (not S3 and then not S2,
                   "version level text: " & What & ", M_LEVELTEXTDISPLAY 4"
                   & " of 2.1 (level 2, formerly 3) as 3 of 3.0, the text "
                   & "not shown in level 1 ([22])");
         end;
      end loop;
      --  6.5.2.3.10.1: a packet 73 of a telegram of 2.2, its levels in
      --  the coding before 4.0.0
      Level_Text_Run (16#22#, True, 4, 4, S2, E2);
      Check (not S2,
             "version level text: a 73 of 2.2 with M_LEVELTEXTDISPLAY 4 "
             & "(level 2, formerly 3, 6.5.2.3.10.1) not shown in level 1");
      Level_Text_Run (16#22#, True, 5, 5, S2, E2);
      Check (S2 and then E2,
             "version level text: a 73 of 2.2 with M_LEVELTEXTDISPLAY 5"
             & " (no level, 6.5.2.3.10.1) shown and ended at its end "
             & "location, got " & S2'Image & " " & E2'Image);
   end Scenario_Version_Level_Text;

   --  The packet 72 of 1.0, 1.1 (6.5.1.5.15) with the variables of P that
   --  it has (no Q_CONFTEXTDISPLAY, Q_TEXTREPORT, NID_TEXTMESSAGE, NID_C,
   --  NID_RBC)
   function To_72_V1 (P : ETCS_Track_Packets.P73.Packet_T)
     return ETCS_Track_Packets.P72_V1_0.Packet_T
   is ((NID_PACKET => 72, Q_DIR => P.Q_DIR, L_PACKET => P.L_PACKET,
        Q_SCALE => P.Q_SCALE, Q_TEXTCLASS => P.Q_TEXTCLASS,
        Q_TEXTDISPLAY => P.Q_TEXTDISPLAY, D_TEXTDISPLAY => P.D_TEXTDISPLAY,
        M_MODETEXTDISPLAY => P.M_MODETEXTDISPLAY,
        M_LEVELTEXTDISPLAY => P.M_LEVELTEXTDISPLAY,
        Has_NID_NTC => P.Has_NID_NTC, NID_NTC => P.NID_NTC,
        L_TEXTDISPLAY => P.L_TEXTDISPLAY, T_TEXTDISPLAY => P.T_TEXTDISPLAY,
        M_MODETEXTDISPLAY_2 => P.M_MODETEXTDISPLAY_2,
        M_LEVELTEXTDISPLAY_2 => P.M_LEVELTEXTDISPLAY_2,
        Has_NID_NTC_2 => P.Has_NID_NTC_2, NID_NTC_2 => P.NID_NTC_2,
        Q_TEXTCONFIRM => P.Q_TEXTCONFIRM, L_TEXT => P.L_TEXT,
        X_TEXT_List =>
          ETCS_Track_Packets.P72_V1_0.X_TEXT_Array (P.X_TEXT_List)));

   --  What a plain text from the group 10 at 100 m, shown at once up to
   --  1000 m from its start, did: its telegram of M_VERSION Tel, a packet
   --  72 of 1.0 (Tel 1.0) or 73, Q_TEXTCONFIRM Confirm, its start and end
   --  levels Level (in the coding of Tel), Q_CONFTEXTDISPLAY 0 and
   --  Q_TEXTREPORT 0 in a packet 73; the driver acknowledges it at 200 m
   type Text_1_Outcome_T is record
      Encoded    : Boolean := False;
      Shown      : Boolean := False;
      Output     : EVC_Text_Messages.Output_T;
      Ended      : Boolean := False;
      Reports    : Natural := 0;
      Brake      : Boolean := False;
   end record;

   --  With_44: a packet 44 of 1.0 (NID_XUSER 13, 8 bits of data) before
   --  the text in the same telegram
   procedure Text_1_Run (Tel     : ETCS_Variables.M_VERSION_T;
                         Confirm : Natural;
                         Level   : ETCS_Variables.M_LEVELTEXTDISPLAY_T;
                         O       : out Text_1_Outcome_T;
                         With_44 : Boolean := False)
   is
      C  : Sim_Telegrams.Text_Conditions_T;
      W  : Writer_T;
      P  : ETCS_Track_Packets.P73.Packet_T;
      Id : Natural := 0;
   begin
      O := (others => <>);
      Start_X;
      Add_Version_Group (10, 100, Tel);
      C.L_M := 1000;
      C.Confirm := Confirm;
      C.Ack_Ends := True;
      P := Sim_Telegrams.Plain_Text ("Note", C);
      P.M_LEVELTEXTDISPLAY := Level;
      P.M_LEVELTEXTDISPLAY_2 := Level;
      if With_44 then
         declare
            X  : ETCS_Track_Packets.P44_V1_0.Packet_T;
            W4 : Writer_T;
            OK : Boolean;
         begin
            X.L_PACKET := 40;
            X.NID_XUSER := 13;
            X.Raw_Bits := 8;
            X.Raw (1) := 16#A5#;
            ETCS_Track_Packets.P44_V1_0.Encode (X, W4, OK);
            Check (OK, "version user data X = 1: the packet 44 of 1.0 "
                   & "encoded");
            Carry_Writer (Track_N, 0, W4);
         end;
      end if;
      if Tel = 16#10# then
         ETCS_Track_Packets.P72_V1_0.Encode (To_72_V1 (P), W, O.Encoded);
      else
         ETCS_Track_Packets.P73.Encode (P, W, O.Encoded);
      end if;
      Carry_Writer (Track_N, 0, W);
      Add_Version_Group (20, 200, Tel);
      Run_X (20_000);
      for S in 1 .. EVC_Text_Messages.Max_Messages loop
         if EVC_Text_Messages.Shown (S) then
            O.Shown := True;
            O.Output := EVC_Text_Messages.Shown_Output (S);
            Id := Natural (O.Output.Id);
            --  the identity and the time of the output differ by run
            O.Output.Id := 0;
            O.Output.At_Ms := 0;
         end if;
      end loop;
      Send (Frame (EVC_DMI_Port.MSG_DRIVER_ACTION,
                   (2, 3, 0, Byte (Id mod 256), Byte (Id / 256))));
      Run_X (30_000);
      O.Ended := EVC_Text_Messages.Displayed = 0;
      O.Reports := EVC_Text_Messages.Ack_Report_Count;
      O.Brake := EVC_Text_Messages.Service_Brake;
      EVC_Core.Initialise;
   end Text_1_Run;

   procedure Scenario_Version_Text_X1 is
      V1, V3 : Text_1_Outcome_T;
   begin
      --  [6]: a packet 72 of 1.0 to be acknowledged becomes a 73 with
      --  Q_CONFTEXTDISPLAY 0 (the acknowledgement ends it) and
      --  Q_TEXTREPORT 0 (no report); [22]: its level 5 (no level) is 4
      Text_1_Run (16#10#, 1, 5, V1);
      Text_1_Run (16#30#, 1, 4, V3);
      Check (V1.Encoded and then V3.Encoded and then V3.Shown
             and then V3.Ended and then V3.Reports = 0,
             "version text X = 1: the reference 73 of 3.0 shown, ended by "
             & "its acknowledgement, no report");
      Check (V1.Shown and then V1.Ended and then V1.Reports = 0
             and then not V1.Brake
             and then EVC_Text_Messages."=" (V1.Output, V3.Output),
             "version text X = 1: a 72 of 1.0 with Q_TEXTCONFIRM 1 and "
             & "M_LEVELTEXTDISPLAY 5 shown, acknowledged, ended and not "
             & "reported as the 73 of 3.0 (6.6.3.2.3 [6], [22]), got"
             & V1.Shown'Image & V1.Ended'Image & V1.Reports'Image);
      --  [22]: 4 (level 2, formerly level 3) is level 2: not shown in
      --  level 1
      Text_1_Run (16#10#, 0, 4, V1);
      Check (not V1.Shown,
             "version text X = 1: a 72 of 1.0 with M_LEVELTEXTDISPLAY 4 "
             & "(level 2) not shown in level 1 ([22])");
      --  6.5.1.5.35: Q_TEXTCONFIRM 3 is spare in 1.0
      Text_1_Run (16#10#, 3, 5, V1);
      Check (not V1.Shown,
             "version text X = 1: a 72 of 1.0 with the spare "
             & "Q_TEXTCONFIRM 3 not taken (6.5.1.5.35)");
   end Scenario_Version_Text_X1;

   --  A message 24 of the RBC of the system version V (the session of
   --  Open_With: level 2, Stand By) with a packet 73 valid for both
   --  directions, without a location sub-condition, its start and end
   --  levels Start and End_L as coded by V, its display ended 5 s after
   --  its start (All_Of: and by its end level). Shown: displayed after
   --  1 s; Ended: no longer displayed 7 s later; Invalid: the message
   --  refused for a value (3.16.1.1.1)
   procedure Radio_Level_Text_Run
     (V       : Unsigned_64;
      Start   : ETCS_Variables.M_LEVELTEXTDISPLAY_T;
      End_L   : ETCS_Variables.M_LEVELTEXTDISPLAY_T;
      All_Of  : Boolean;
      Shown   : out Boolean;
      Ended   : out Boolean;
      Invalid : out Boolean)
   is
      C      : Sim_Telegrams.Text_Conditions_T;
      W      : Writer_T;
      Values : ETCS_Message.Value_Array := (others => 0);
      OK     : Boolean;
      Before : Natural;
   begin
      Open_With (V);
      C.T_S := 5;
      C.All_Of := All_Of;
      declare
         P : ETCS_Track_Packets.P73.Packet_T :=
           Sim_Telegrams.Plain_Text ("Radio", C);
      begin
         P.Q_DIR := 2;
         P.M_LEVELTEXTDISPLAY := Start;
         P.M_LEVELTEXTDISPLAY_2 := End_L;
         Values (3) := Now_T;
         Start_Message (W, MCat.Track_M24, Values);
         ETCS_Track_Packets.P73.Encode (P, W, OK);
      end;
      Check (OK, "version radio level text: the packet encoded");
      Before := EVC_Received.Message_Count (ETCS_Message.Invalid_Value);
      Give_Radio_Message (1, Message_Bytes (W));
      for K in 1 .. 10 loop
         Stand;
      end loop;
      Invalid :=
        EVC_Received.Message_Count (ETCS_Message.Invalid_Value) > Before;
      Shown := EVC_Text_Messages.Displayed = 1;
      for K in 1 .. 70 loop
         Stand;
      end loop;
      Ended := EVC_Text_Messages.Displayed = 0;
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
      EVC_Core.Initialise;
   end Radio_Level_Text_Run;

   procedure Scenario_Version_Radio_Level_Text is
      S, E, I : Boolean;
   begin
      Radio_Level_Text_Run (16#22#, 5, 5, False, S, E, I);
      Check (not I and then S and then E,
             "version radio level text: a 73 of an RBC of 2.2 with "
             & "M_LEVELTEXTDISPLAY 5 (no level, 6.5.2.3.9.2) accepted, "
             & "shown and ended, got" & I'Image & S'Image & E'Image);
      Radio_Level_Text_Run (16#30#, 5, 5, False, S, E, I);
      Check (I and then not S,
             "version radio level text: a 73 of an RBC of 3.0 with "
             & "M_LEVELTEXTDISPLAY 5 (spare, 7.5.1.66) refused, got"
             & I'Image & S'Image);
      Radio_Level_Text_Run (16#22#, 4, 4, True, S, E, I);
      Check (not I and then S and then not E,
             "version radio level text: a 73 of an RBC of 2.2 with "
             & "M_LEVELTEXTDISPLAY 4 read as 3 (level 2, [22]): shown in "
             & "level 2, not ended while in level 2, got"
             & I'Image & S'Image & E'Image);
      Radio_Level_Text_Run (16#30#, 4, 4, True, S, E, I);
      Check (not I and then S and then E,
             "version radio level text: a 73 of an RBC of 3.0 with "
             & "M_LEVELTEXTDISPLAY 4 (no level): shown and ended by its "
             & "time, got" & I'Image & S'Image & E'Image);
   end Scenario_Version_Radio_Level_Text;

   --  Level 1 in FS, the session with an RBC of 2.1 established, the group
   --  10 at 100 m announcing level 2 at 400 m; at 150 m the RBC's message
   --  24 with a packet 72 of 2.1 (start in level 2, end with no level
   --  condition, M_LEVELTEXTDISPLAY 3 and 5 of the coding before 4.0.0),
   --  as the RBC of 4080100_05 SV21 sends it
   procedure Scenario_Version_Radio_Text is
      O  : ETCS_Track_Packets.P41.Packet_T;
      C  : Sim_Telegrams.Text_Conditions_T;
      P  : ETCS_Track_Packets.P73.Packet_T;
      W  : Writer_T;
      V  : ETCS_Message.Value_Array := (others => 0);
      OK : Boolean;
      M  : ETCS_Message.Message_T;
      S  : ETCS_Message.Status_T;
   begin
      O.Q_DIR := 1;
      O.Q_SCALE := 1;
      O.D_LEVELTR := 300;
      O.M_LEVELTR := ETCS_Variables.M_LEVELTR_Level_2;
      O.Has_NID_NTC := False;
      O.L_ACKLEVELTR := 0;
      O.N_ITER := 0;
      Start_X;
      EVC_Core.Set_Mode_For_Test (M_FS, L1);
      Add_Group (Group (10, 100));
      Carry (Track_N, 0, O);
      R.Set_Peer (1, (NID_C => 123, NID_RBC => 1), 0);
      R.Set_State (1, R.Established);
      R.Set_Version (1, 16#21#);
      R.Set_Roles (1, R.No_Session);
      Run_X (15_000);
      Check (EVC_Levels.Announced and then EVC_Levels.Announced_Level = L2,
             "version radio text: level 2 announced at 400 m");
      C.L_M := 1000;
      P := Sim_Telegrams.Plain_Text ("Note", C);
      P.M_LEVELTEXTDISPLAY := 3;
      P.M_LEVELTEXTDISPLAY_2 := 5;
      V (3) := Unsigned_64
        (EVC_Radio.T_Train_At (Unsigned_64 (EVC_Core.Time_Ms)));
      V (5) := 123;
      V (6) := 10;
      Start_Message (W, MCat.Track_M24, V);
      ETCS_Track_Packets.P72_V2_0.Encode (To_72 (P), W, OK);
      Check (OK, "version radio text: the packet 72 of 2.1 encoded");
      declare
         Bytes : constant Byte_Array := Message_Bytes (W);
      begin
         ETCS_Message.Parse (Bytes, ETCS_Catalogue.Track_To_Train,
                             ETCS_Catalogue.RBC, M, S, 16#21#);
         Check (S = ETCS_Message.Accepted,
                "version radio text: a message 24 of 2.1 with a packet 72 "
                & "read (6.5.2.3.1.1.2, 6.5.2.3.1.2.1), got " & S'Image);
         Give_Radio_Message (1, Bytes);
      end;
      Stand_X (200);
      Check (EVC_Radio_Authority.Buffered = 1
             and then EVC_Text_Messages.Displayed = 0,
             "version radio text: the message kept in the transition buffer"
             & " (4.8.3 [2]), got" & EVC_Radio_Authority.Buffered'Image);
      Run_X (45_000);
      Check (EVC_Levels.Level = L2 and then EVC_Text_Messages.Displayed = 1,
             "version radio text: at the level 2 entry the text released "
             & "and shown (4.8.5.5), got " & EVC_Levels.Level'Image
             & EVC_Text_Messages.Displayed'Image);
      EVC_Core.Initialise;
   end Scenario_Version_Radio_Text;

   --  Packet 46: a conditional order to the level L alone
   function Conditional_To (L : ETCS_Variables.M_LEVELTR_T)
     return ETCS_Track_Packets.P46.Packet_T
   is
      P : ETCS_Track_Packets.P46.Packet_T;
   begin
      P.Q_DIR := 1;
      P.M_LEVELTR := L;
      P.Has_NID_NTC := False;
      P.NID_NTC := 0;
      P.N_ITER := 0;
      return P;
   end Conditional_To;

   --  The level Result after a train in SR, level 1, passes a group of
   --  the version Tel at 50 m whose packet 41 (Conditional: 46) orders
   --  the level L now
   procedure Level_Order_Run (Tel         : ETCS_Variables.M_VERSION_T;
                              L           : ETCS_Variables.M_LEVELTR_T;
                              Conditional : Boolean;
                              Result      : out Level_T) is
   begin
      Start_X;
      EVC_Core.Set_Mode_For_Test (M_SR, L1);
      Stand_X (100);
      Add_Version_Group (1, 50, Tel);
      if Conditional then
         Carry (Track_N, 0, Conditional_To (L));
      else
         Carry (Track_N, 0, Level_Now (L));
      end if;
      Run_X (10_000);
      Result := EVC_Core.Level;
      EVC_Core.Initialise;
   end Level_Order_Run;

   --  The level Result after a train in SR, level 1, with a session to
   --  an RBC of the version V, its LRBG a group of 3.0 at 50 m, receives
   --  a message 24 whose packet 41 orders the level L now
   procedure Radio_Level_Order_Run (V      : Unsigned_64;
                                    L      : ETCS_Variables.M_LEVELTR_T;
                                    Result : out Level_T)
   is
      W      : Writer_T;
      Values : ETCS_Message.Value_Array := (others => 0);
      OK     : Boolean;
   begin
      Open_With (V);
      EVC_Core.Set_Mode_For_Test (M_SR, L1);
      Stand_X (100);
      Add_Version_Group (1, 50, 16#30#);
      Run_X (10_000);
      Values (3) := Now_T;
      Values (5) := 123;
      Values (6) := 1;
      Start_Message (W, MCat.Track_M24, Values);
      ETCS_Track_Packets.P41.Encode (Level_Now (L), W, OK);
      Give_Radio_Message (1, Message_Bytes (W));
      Stand;
      Run_X (12_000);
      Result := (if OK then EVC_Core.Level else L0);
      EVC_Core.Initialise;
   end Radio_Level_Order_Run;

   procedure Scenario_Version_Level_Transition is
      L3, L2 : Level_T;
   begin
      for Conditional in Boolean loop
         declare
            What : constant String :=
              (if Conditional then "packet 46" else "packet 41");
         begin
            Level_Order_Run (16#30#, 3, Conditional, L3);
            Level_Order_Run (16#21#, 4, Conditional, L2);
            Check (L3 = EVC_Modes.L2 and then L2 = EVC_Modes.L2,
                   "version level transition: " & What & " of a group of "
                   & "2.1 with M_LEVELTR 4 (level 2, formerly level 3) "
                   & "executed as 3 of 3.0, level 2 (6.6.3.2.3 [21], "
                   & "6.6.5.2.1), got " & L3'Image & " " & L2'Image);
            Level_Order_Run (16#30#, 4, Conditional, L3);
            Check (L3 = EVC_Modes.L1,
                   "version level transition: " & What & " of a group of "
                   & "3.0 with M_LEVELTR 4 (spare, 7.5.1.67): the telegram "
                   & "refused, level 1 kept, got " & L3'Image);
         end;
      end loop;
      Radio_Level_Order_Run (16#30#, 3, L3);
      Radio_Level_Order_Run (16#22#, 4, L2);
      Check (L3 = EVC_Modes.L2 and then L2 = EVC_Modes.L2,
             "version level transition: packet 41 of an RBC of 2.2 with "
             & "M_LEVELTR 4 executed as 3 of an RBC of 3.0, level 2 "
             & "(6.5.2.3.9.2, [21]), got " & L3'Image & " " & L2'Image);
   end Scenario_Version_Level_Transition;

   --  8.4.1.4 not judged (a trackside rule, 9.4.8): a group of 3.0 with
   --  two system version orders (packet 2) for both directions in one
   --  telegram, to 1.0 then to 2.1: the message used, the later order
   --  taken (3.17.2.5)
   procedure Scenario_Version_Order_Twice is
      P  : ETCS_Track_Packets.P2.Packet_T;
      W  : Writer_T;
      OK : Boolean;
   begin
      Start_X;
      EVC_Core.Set_Mode_For_Test (M_SR, L1);
      Stand_X (100);
      Add_Version_Group (1, 50, 16#30#, True, 16#10#);
      P.Q_DIR := 2;
      P.L_PACKET := 0;
      P.M_VERSION := 16#21#;
      ETCS_Track_Packets.P2.Encode (P, W, OK);
      Finish_Carry (Track_N, 0, W, OK);
      Run_X (10_000);
      Check (OK and then SV.Operated = 2,
             "version order twice: a packet 2 to 1.0 and a later one to "
             & "2.1 in one telegram, the later taken (8.4.1.4 not judged, "
             & "3.17.2.5), got X =" & SV.Operated'Image);
      EVC_Core.Initialise;
   end Scenario_Version_Order_Twice;

   --  The session with an RBC of the M_VERSION code V opened, the train
   --  standing in Stand By, level 2: the packet 0 of the SoM position
   --  report (157) sent, read by the layout of V (Found: sent and read)
   procedure Report_Run (V     : ETCS_Variables.M_VERSION_T;
                         Mode  : out Natural;
                         Level : out Natural;
                         Speed : out Natural;
                         Found : out Boolean)
   is
      M  : ETCS_Message.Message_T;
      St : ETCS_Message.Status_T;
      N  : Natural := 0;
      OK : Boolean := False;
   begin
      Mode := 99;
      Level := 99;
      Speed := 999;
      Found := False;
      Open_With (Unsigned_64 (V));
      for I in 1 .. 10 loop
         N := Output_Of (157);
         exit when N > 0;
         Stand;
      end loop;
      if N = 0 then
         return;
      end if;
      Decode_Radio_Message (N, M, St, Natural (V));
      if St /= ETCS_Message.Accepted or else M.Count < 1
        or else Natural (M.Index (1).NID) /= 0
      then
         return;
      end if;
      declare
         Rd : ETCS_Bits.Reader (ETCS_Message.Max_Bytes);
      begin
         ETCS_Message.Open_Packet (M, 1, Rd);
         if EVC_Air_Gap.Four_Bit_Mode (V) then
            declare
               O : ETCS_Train_Packets.P0_V1_0.Packet_T;
            begin
               ETCS_Train_Packets.P0_V1_0.Decode (Rd, O, OK);
               Mode := Natural (O.M_MODE);
               Level := Natural (O.M_LEVEL);
               Speed := Natural (O.V_TRAIN);
            end;
         else
            declare
               P : ETCS_Train_Packets.P0.Packet_T;
            begin
               ETCS_Train_Packets.P0.Decode (Rd, P, OK);
               Mode := Natural (P.M_MODE);
               Level := Natural (P.M_LEVEL);
               Speed := Natural (P.V_TRAIN);
            end;
         end if;
      end;
      Found := OK;
   end Report_Run;

   procedure Scenario_Version_Position_Report is
      use ETCS_Variables;
      type Versions_T is array (1 .. 7) of M_VERSION_T;
      Versions           : constant Versions_T := (16, 17, 32, 33, 34, 35, 48);
      Mode, Level, Speed : Natural;
      Found              : Boolean;
   begin
      --  [1a] of 6.6.3.4.5 and 6.6.5.3.7 by value
      Check (EVC_Air_Gap.Old_Mode (M_MODE_Passive_Shunting, 16) = 3
             and then EVC_Air_Gap.Old_Mode (M_MODE_Passive_Shunting, 33) = 15
             and then EVC_Air_Gap.Old_Mode (M_MODE_Automatic_Driving, 17) = 0
             and then EVC_Air_Gap.Old_Mode (M_MODE_Automatic_Driving, 32) = 0
             and then EVC_Air_Gap.Old_Mode (M_MODE_Limited_Supervision, 16)
                        = 12
             and then EVC_Air_Gap.Old_Mode (M_MODE_Stand_By, 32) = 6
             and then not EVC_Air_Gap.Mode_Sendable
                            (M_MODE_Supervised_Manoeuvre),
             "to old RBC: M_MODE in 4 bits, PS as SH to X = 1 and kept to "
             & "2.0, 2.1, AD as FS, SM not sent (6.6.3.4.5 [1a], 6.6.5.3.7 "
             & "[1a], 6.6.3.4.1.3)");
      for V of Versions loop
         Report_Run (V, Mode, Level, Speed, Found);
         Check (Found and then Mode = 6 and then Level = 3
                and then Speed = (if V <= 34 then 0 else 127),
                "to old RBC: the 157 to an RBC of" & V'Image & " in its "
                & "layout, SB, level 2 as 3, the standstill as "
                & (if V <= 34 then "0 km/h" else "127")
                & " (6.6.3.4.5 [1], 6.6.5.3.7 [1], 6.6.5.5.6 [1]), got"
                & Found'Image & Mode'Image & Level'Image & Speed'Image);
      end loop;
      EVC_Core.Initialise;
   end Scenario_Version_Position_Report;

   --  A level 2 start of mission with the Train Data of the categories C
   --  and the train running number 5678 entered before the RBC contact,
   --  then the session with an RBC of the M_VERSION code V: the packet 11
   --  sent (in the 129 after the 157 to 1.0 .. 2.1, in the 157 from 2.2
   --  on) read by the layout of V, into O for 1.0 and 1.1, into P else
   --  (Found: sent and read)
   procedure Train_Data_Run (V     : ETCS_Variables.M_VERSION_T;
                             C     : EVC_Train_Data.Categories_T;
                             O     : out ETCS_Train_Packets.P11_V1_0.Packet_T;
                             P     : out ETCS_Train_Packets.P11.Packet_T;
                             Found : out Boolean)
   is
      M  : ETCS_Message.Message_T;
      St : ETCS_Message.Status_T;
      N  : Natural;
      OK : Boolean := False;
   begin
      O := (others => <>);
      P := (others => <>);
      Found := False;
      EVC_Config.Set_Radio_For_Test
        ((Sessions => 1, Engine_Id => 76_000, others => <>));
      EVC_Test_Modes.Start_E4;
      Send (Text_Entry (0, "1234"));
      EVC_Train_Data.Set (EVC_Train_Data.Data, C);
      Send (Text_Entry (1, "5678"));
      Send (Action (11, 5));
      Send (RBC_Entry (5 * 16_384 + 300, "0077"));
      Give_Radio_Event (1, Connection_Set_Up);
      Stand;
      Give_Radio_Message (1, Msg (MCat.Track_M32, 7, Unsigned_64 (V)));
      Stand;
      N := Output_Of (129);
      if N = 0 then
         N := Output_Of (157);
      end if;
      if N = 0 then
         return;
      end if;
      Decode_Radio_Message (N, M, St, Natural (V));
      if St /= ETCS_Message.Accepted then
         return;
      end if;
      for I in 1 .. M.Count loop
         if Natural (M.Index (I).NID) = 11 then
            declare
               Rd : ETCS_Bits.Reader (ETCS_Message.Max_Bytes);
            begin
               ETCS_Message.Open_Packet (M, I, Rd);
               if V in 16 | 17 then
                  ETCS_Train_Packets.P11_V1_0.Decode (Rd, O, OK);
               else
                  ETCS_Train_Packets.P11.Decode (Rd, P, OK);
               end if;
               Found := OK;
            end;
         end if;
      end loop;
   end Train_Data_Run;

   procedure Scenario_Version_Train_Data is
      use ETCS_Variables;
      type Newer is array (1 .. 2) of M_VERSION_T;
      --  the cant deficiency 275 mm, freight braked in P and in G, D4XL,
      --  a loading gauge, two traction systems
      C1 : constant EVC_Train_Data.Categories_T :=
        (Cant_Deficiency => 9, Other => 3, Axle_Load => 10,
         Loading_Gauge => 3, Voltages => 2#1010#, Airtight => 1,
         N_Axle => 6);
      --  the cant deficiency 210 mm, passenger, HS17, one traction system
      C2 : constant EVC_Train_Data.Categories_T :=
        (Cant_Deficiency => 6, Other => 4, Axle_Load => 1,
         Loading_Gauge => 1, Voltages => 2#100#, Airtight => 0,
         N_Axle => 4);
      O     : ETCS_Train_Packets.P11_V1_0.Packet_T;
      P     : ETCS_Train_Packets.P11.Packet_T;
      Found : Boolean;
      L     : L_TRAIN_T := 0;
      S     : V_MAXTRAIN_T := 0;
      type CD_Bits_T is array (NC_CDTRAIN_T range 0 .. 10) of NC_TRAIN_T;
      CD_Bits : constant CD_Bits_T :=
        (2**1, 2**2, 2**3, 2**4, 2**5, 2**6, 2**13, 2**7, 2**12, 2**0, 2**8);
      type Loads_T is array (M_AXLELOADCAT_T range 0 .. 12) of M_AXLELOAD_T;
      --  0.5 t: 16, 17, 18, 18, 20, 20, 20, 22.5 (four), 25, 25 t
      Loads : constant Loads_T :=
        (32, 34, 36, 36, 40, 40, 40, 45, 45, 45, 45, 50, 50);
      Rule_OK : Boolean := True;
   begin
      --  [3b] and [3d] row by row
      for CD in CD_Bits'Range loop
         Rule_OK := Rule_OK
           and then EVC_Air_Gap.Old_Categories (CD, 0) = CD_Bits (CD)
           and then EVC_Air_Gap.Old_Categories (CD, 2#111_1111_1111_1000#)
                      = CD_Bits (CD);
      end loop;
      for C in Loads'Range loop
         Rule_OK := Rule_OK and then EVC_Air_Gap.Axle_Sendable (C)
           and then EVC_Air_Gap.Old_Axle_Load (C) = Loads (C);
      end loop;
      Check (Rule_OK
             and then EVC_Air_Gap.Old_Categories (11, 0) = 0
             and then EVC_Air_Gap.Old_Categories (15, 1) = 2**9
             and then EVC_Air_Gap.Old_Categories (15, 2) = 2**10
             and then EVC_Air_Gap.Old_Categories (15, 4) = 2**11
             and then EVC_Air_Gap.Old_Categories (9, 7) = 2#1110_0000_0001#
             and then not EVC_Air_Gap.Axle_Sendable (13),
             "to old RBC: NC_TRAIN of X = 1 by [3b] (the cant deficiency "
             & "bits, freight P, G, passenger as bits 9 .. 11, spare bits "
             & "none) and M_AXLELOAD by [3d], a spare category not sent "
             & "(6.6.3.4.5)");
      for V of Newer'(32, 48) loop
         Train_Data_Run (V, C1, O, P, Found);
         Check (Found and then P.NC_CDTRAIN = 9 and then P.NC_TRAIN = 3
                and then P.M_AXLELOADCAT = 10 and then P.M_LOADINGGAUGE = 3
                and then P.M_AIRTIGHT = 1 and then P.N_AXLE = 6
                and then P.N_ITER = 2 and then P.L_TRAIN > 0
                and then P.V_MAXTRAIN > 0,
                "to old RBC: the packet 11 to an RBC of" & V'Image
                & " as of 4.0.0 (12911 unchanged, 6.6.5.3.6), got"
                & Found'Image & P.NC_CDTRAIN'Image & P.NC_TRAIN'Image
                & P.M_AXLELOADCAT'Image & P.N_ITER'Image);
         L := P.L_TRAIN;
         S := P.V_MAXTRAIN;
      end loop;
      Train_Data_Run (16, C1, O, P, Found);
      Check (Found and then O.NID_OPERATIONAL = 16#5678_FFFF#
             and then O.NC_TRAIN = 2**0 + 2**9 + 2**10
             and then O.L_TRAIN = L and then O.V_MAXTRAIN = S
             and then O.M_LOADINGGAUGE = 0 and then O.M_AXLELOAD = 45
             and then O.M_AIRTIGHT = 1 and then O.N_ITER = 0
             and then O.N_ITER_2 = 0,
             "to old RBC: the packet 11 to an RBC of 1.0 in its layout, "
             & "the running number, CD 275 and freight P, G as bits 0, 9, "
             & "10, D4XL as 22.5 t, no loading gauge, no traction system "
             & "(6.6.3.4.5 [3], [3a] .. [3e]), got" & Found'Image
             & O.NID_OPERATIONAL'Image & O.NC_TRAIN'Image
             & O.M_LOADINGGAUGE'Image & O.M_AXLELOAD'Image
             & O.N_ITER'Image);
      Train_Data_Run (17, C2, O, P, Found);
      Check (Found and then O.NID_OPERATIONAL = 16#5678_FFFF#
             and then O.NC_TRAIN = 2**13 + 2**11
             and then O.M_LOADINGGAUGE = 0 and then O.M_AXLELOAD = 34
             and then O.M_AIRTIGHT = 0 and then O.N_ITER = 0,
             "to old RBC: the packet 11 to an RBC of 1.1 in its layout, "
             & "CD 210 and passenger as bits 13, 11, HS17 as 17 t "
             & "(6.6.3.4.5 [3b], [3d]), got" & Found'Image
             & O.NC_TRAIN'Image & O.M_AXLELOAD'Image & O.N_ITER'Image);
      EVC_Core.Initialise;
   end Scenario_Version_Train_Data;

   --  8.4.1.4 not judged (a trackside rule, 9.4.8): a group of 2.1 of the
   --  country 77, after the set of 123 of a group of 3.0, carries in one
   --  telegram two sets of national values applicable now, the first of
   --  the countries 5 and 77, the later of 5 alone: the later is the set
   --  in use and decides 3.17.2.6: 77 not listed, a mismatch, X = 2
   procedure Scenario_Version_Country_Set_Twice is
      use type ETCS_Variables.NID_C_T;
      P : ETCS_Track_Packets.P3.Packet_T;
   begin
      Start_X;
      EVC_Core.Set_Mode_For_Test (M_SR, L1);
      Stand_X (100);
      P.Q_DIR := 2;
      P.Q_SCALE := 1;
      P.D_VALIDNV := 32_767;
      P.NID_C := 123;
      Add_Version_Group (1, 50, 16#30#);
      Carry (Track_N, 0, P);
      Add_Version_Group (2, 150, 16#21#);
      Country (Track_N) := 77;
      P.NID_C := 5;
      P.N_ITER := 1;
      P.NID_C_List (1) := 77;
      Carry (Track_N, 0, P);
      P.N_ITER := 0;
      Carry (Track_N, 0, P);
      Run_X (10_000);
      Check (SV.Operated = 3, "country set twice: the set of 123, X = 3");
      Run_X (20_000);
      Check (SV.Operated = 2
             and then EVC_National_Values.Current.Countries (1) = 5
             and then EVC_National_Values.Current.Countries (2) /= 77,
             "country set twice: the later of two immediate sets (5 alone) "
             & "in use and judged by 3.17.2.6: 77 not listed, the group's "
             & "X operated (8.4.1.4 not judged), got X =" & SV.Operated'Image
             & EVC_National_Values.Current.Countries (2)'Image);
      EVC_Core.Initialise;
   end Scenario_Version_Country_Set_Twice;

   --  The M_LEVEL of the first position report (message 136) sent to an
   --  RBC of the version V after a train in SR, level 1, with a session
   --  to it, its LRBG a group of 3.0 at 50 m, is ordered to level 2 now
   --  by a packet 41 whose table is the code First then the code Then
   --  (Then 0: First alone), by a message 24 of that RBC (Tel 0) or by a
   --  group of the version Tel at 150 m; Found false without a report;
   --  with Keep the on-board is left as it is
   procedure Level_Report_Run (V      : Unsigned_64;
                               Tel    : ETCS_Variables.M_VERSION_T;
                               First  : ETCS_Variables.M_LEVELTR_T;
                               Then_L : ETCS_Variables.M_LEVELTR_T;
                               Level  : out Natural;
                               Found  : out Boolean;
                               Keep   : Boolean := False)
   is
      W      : Writer_T;
      Values : ETCS_Message.Value_Array := (others => 0);
      P      : ETCS_Track_Packets.P41.Packet_T := Level_Now (First);
      M      : ETCS_Message.Message_T;
      St     : ETCS_Message.Status_T;
      N      : Natural := 0;
      OK     : Boolean := False;
      use type ETCS_Variables.M_LEVELTR_T;
   begin
      Level := 99;
      Found := False;
      if Then_L /= 0 then
         P.N_ITER := 1;
         P.M_LEVELTR_List (1) :=
           (M_LEVELTR => Then_L, Has_NID_NTC => False, NID_NTC => 0,
            L_ACKLEVELTR => 0);
      end if;
      Open_With (V);
      EVC_Core.Set_Mode_For_Test (M_SR, L1);
      Stand_X (100);
      Add_Version_Group (1, 50, 16#30#);
      if Tel /= 0 then
         Add_Version_Group (2, 150, Tel);
         Carry (Track_N, 0, P);
      end if;
      Run_X (10_000);
      if Tel = 0 then
         Values (3) := Now_T;
         Values (5) := 123;
         Values (6) := 1;
         Start_Message (W, MCat.Track_M24, Values);
         ETCS_Track_Packets.P41.Encode (P, W, OK);
         Give_Radio_Message (1, Message_Bytes (W));
         for I in 1 .. 10 loop
            Stand;
            N := Output_Of (136);
            exit when N > 0 and then EVC_Core.Level = L2;
         end loop;
      else
         for I in 1 .. 20 loop
            Step_X (1_000);
            N := Output_Of (136);
            exit when N > 0 and then EVC_Core.Level = L2;
         end loop;
      end if;
      if N = 0 or else EVC_Core.Level /= L2 then
         EVC_Core.Initialise;
         return;
      end if;
      Decode_Radio_Message (N, M, St, Natural (V));
      if St = ETCS_Message.Accepted and then M.Count >= 1 then
         declare
            Rd : ETCS_Bits.Reader (ETCS_Message.Max_Bytes);
         begin
            ETCS_Message.Open_Packet (M, 1, Rd);
            if Natural (M.Index (1).NID) = 0
              and then EVC_Air_Gap.Four_Bit_Mode (ETCS_Variables.M_VERSION_T (V))
            then
               declare
                  O : ETCS_Train_Packets.P0_V1_0.Packet_T;
               begin
                  ETCS_Train_Packets.P0_V1_0.Decode (Rd, O, OK);
                  Level := Natural (O.M_LEVEL);
               end;
            elsif Natural (M.Index (1).NID) = 0 then
               declare
                  O : ETCS_Train_Packets.P0.Packet_T;
               begin
                  ETCS_Train_Packets.P0.Decode (Rd, O, OK);
                  Level := Natural (O.M_LEVEL);
               end;
            else
               OK := False;
               Level := 100 + Natural (M.Index (1).NID);
            end if;
            Found := OK;
         end;
      end if;
      if not Keep then
         EVC_Core.Initialise;
      end if;
   end Level_Report_Run;

   --  6.6.3.4.5 [1b] {1}, by analogy 6.6.5.3.7 [1b], 6.6.5.5.6 [1a],
   --  6.6.5.6.3 [1a]: M_LEVEL of the position report to an RBC of 1.0 to
   --  2.3 is 4 for the level 2 when the stored table of priority comes
   --  from an order with M_LEVELTR 4 above M_LEVELTR 3, else 3; to an
   --  RBC of 3.0 the code of 4.0.0, 3
   procedure Scenario_Version_Level_Origin is
      type Versions_T is array (1 .. 3) of ETCS_Variables.M_VERSION_T;
      Encode_Versions : constant Versions_T := (16#22#, 16#23#, 16#30#);
      Level : Natural;
      Found : Boolean;
   begin
      Level_Report_Run (16#10#, 0, 4, 0, Level, Found);
      Check (Found and then Level = 4,
             "level origin: an RBC of 1.0 orders M_LEVELTR 4 now, the "
             & "position report to it has M_LEVEL 4 (6.6.3.4.5 {1}), got"
             & Found'Image & Level'Image);
      Level_Report_Run (16#10#, 0, 4, 3, Level, Found);
      Check (Found and then Level = 4,
             "level origin: 4 above 3 in the table: M_LEVEL 4 ({1}), got"
             & Found'Image & Level'Image);
      Level_Report_Run (16#10#, 0, 3, 4, Level, Found);
      Check (Found and then Level = 3,
             "level origin: 3 above 4 in the table: M_LEVEL 3 ({1}), got"
             & Found'Image & Level'Image);
      Level_Report_Run (16#10#, 0, 3, 0, Level, Found);
      Check (Found and then Level = 3,
             "level origin: an RBC of 1.0 orders M_LEVELTR 3 now: M_LEVEL "
             & "3 ({1} otherwise), got" & Found'Image & Level'Image);
      --  The layout of 3.0 for 2.2 and 2.3: the encoder alone, the table
      --  of the order of 1.0 kept (the reader of a message by version
      --  judges M_LEVEL by the table of 4.0.0, without 4)
      Level_Report_Run (16#10#, 0, 4, 0, Level, Found, Keep => True);
      for V of Encode_Versions loop
         declare
            P  : ETCS_Train_Packets.P0.Packet_T;
            P1 : ETCS_Train_Packets.P1.Packet_T;
            W  : Writer_T;
            W1 : Writer_T;
            Rd : Reader_T;
            OK : Boolean;
         begin
            P.M_LEVEL := 3;
            P1.M_LEVEL := 3;
            EVC_Air_Gap.Encode_0 (P, True, V, W, OK);
            EVC_Air_Gap.Encode_1 (P1, True, V, W1, OK);
            ETCS_Bits.Load (Rd, ETCS_Bits.Data (W1), ETCS_Bits.Position (W1));
            ETCS_Train_Packets.P1.Decode (Rd, P1, OK);
            ETCS_Bits.Load (Rd, ETCS_Bits.Data (W), ETCS_Bits.Position (W));
            ETCS_Train_Packets.P0.Decode (Rd, P, OK);
            Check (OK and then Natural (P.M_LEVEL) = (if V < 48 then 4 else 3)
                   and then Natural (P1.M_LEVEL) = Natural (P.M_LEVEL),
                   "level origin: the packets 0 and 1 to an RBC of" & V'Image
                   & ": M_LEVEL " & (if V < 48 then "4 (6.6.5.5.6 [1a], "
                   & "6.6.5.6.3 [1a])" else "3, the code of 4.0.0") & ", got"
                   & P.M_LEVEL'Image & P1.M_LEVEL'Image);
         end;
      end loop;
      EVC_Core.Initialise;
      Level_Report_Run (16#30#, 16#21#, 4, 0, Level, Found);
      Check (Found and then Level = 3,
             "level origin: a group of 2.1 orders M_LEVELTR 4 now, to an "
             & "RBC of 3.0 the level 2 is M_LEVEL 3 (the code of 4.0.0), got"
             & Found'Image & Level'Image);
   end Scenario_Version_Level_Origin;

   --  A group of Tel at 100 m with an SSP, a gradient and an MA to 3000
   --  m; in its second balise a packet 39 for 500 m: of 4.0.0 with
   --  M_VOLTAGE V and NID_CTRACTION N when Tel is 3.0, else of X = 1 with
   --  M_TRACTION Traction (none when Traction is negative); in its first
   --  balise, when With_239, a packet 239 of X = 1 with V and N; S the
   --  changes of traction system stored, MA whether the MA is
   procedure Traction_Run (Tel      : ETCS_Variables.M_VERSION_T;
                           Traction : Integer;
                           With_239 : Boolean;
                           V        : ETCS_Variables.M_VOLTAGE_T;
                           N        : ETCS_Variables.NID_CTRACTION_T;
                           S        : out EVC_Profiles.Store_T;
                           MA       : out Boolean)
   is
      use type ETCS_Variables.M_VOLTAGE_T;
      W, W2 : Writer_T;
      OK    : Boolean := True;
      OK2   : Boolean := True;
   begin
      Start_X;
      Add_Version_Group (10, 100, Tel);
      Carry (1, 0, SSP ((1 => (0, 100, False))));
      Carry (1, 0, Grad ((1 => (0, 0))));
      Carry (1, 1, MA_Of ((1 => 3000)));
      if With_239 then
         declare
            P : ETCS_Track_Packets.P239_V1_0.Packet_T;
         begin
            P.Q_DIR := 1;
            P.Q_SCALE := 1;
            P.D_TRACTION := 400;
            P.M_VOLTAGE := V;
            P.Has_NID_CTRACTION := V /= 0;
            P.NID_CTRACTION := N;
            ETCS_Track_Packets.P239_V1_0.Encode (P, W2, OK2);
         end;
         Finish_Carry (1, 0, W2, OK2);
      end if;
      if Tel = 16#30# then
         declare
            P : ETCS_Track_Packets.P39.Packet_T;
         begin
            P.Q_DIR := 1;
            P.Q_SCALE := 1;
            P.D_TRACTION := 400;
            P.M_VOLTAGE := V;
            P.Has_NID_CTRACTION := V /= 0;
            P.NID_CTRACTION := N;
            Carry (1, 1, P);
         end;
      elsif Traction >= 0 then
         declare
            P : ETCS_Track_Packets.P39_V1_0.Packet_T;
         begin
            P.Q_DIR := 1;
            P.Q_SCALE := 1;
            P.D_TRACTION := 400;
            P.M_TRACTION := ETCS_Variables.M_TRACTION_T (Traction);
            ETCS_Track_Packets.P39_V1_0.Encode (P, W, OK);
         end;
         Finish_Carry (1, 1, W, OK);
      end if;
      Run_X (20_000);
      S := EVC_Track_Conditions.Traction_Changes;
      MA := EVC_Movement_Authority.MA_Present;
   end Traction_Run;

   procedure Scenario_Version_Traction is
      use type EVC_Profiles.Store_T;
      S3, S1 : EVC_Track_Conditions.Traction_Store_T;
      MA3, MA1 : Boolean;
   begin
      Traction_Run (16#30#, -1, False, 1, 12, S3, MA3);
      Check (S3.Count = 1 and then MA3,
             "version traction: X = 3, the change of traction system to "
             & "M_VOLTAGE 1, NID_CTRACTION 12 stored with the MA");
      Traction_Run (16#10#, 2, False, 0, 0, S1, MA1);
      Check (S1 = S3 and then MA1,
             "version traction: a packet 39 of 1.0 with M_TRACTION 2 stored "
             & "as M_VOLTAGE 1, NID_CTRACTION 12 (6.6.3.2.3 [13])");
      Traction_Run (16#10#, 4, False, 0, 0, S1, MA1);
      Check (S1.Count = 0 and then MA1,
             "version traction: a packet 39 of 1.0 with M_TRACTION 4, not in "
             & "the table of [13], ignored, the group's MA taken");
      Traction_Run (16#30#, -1, False, 2, 19, S3, MA3);
      Traction_Run (16#11#, 2, True, 2, 19, S1, MA1);
      Check (S3.Count = 1 and then S1 = S3 and then MA1,
             "version traction: a packet 39 of 1.1 after a packet 239 in "
             & "the group's message ignored ([13]), the 239 stored as a "
             & "packet 39 ([19])");
      Traction_Run (16#30#, -1, False, 0, 0, S3, MA3);
      Traction_Run (16#11#, -1, True, 0, 0, S1, MA1);
      Check (S3.Count = 1 and then S1 = S3 and then MA1,
             "version traction: a packet 239 of 1.1 alone with M_VOLTAGE 0 "
             & "stored as a packet 39 ([19])");
      EVC_Core.Initialise;
   end Scenario_Version_Traction;

   --  A train in SR, level 1, passes a group of 2.1 linking the next
   --  group, its telegram also holding a packet 70 in the layout of X = 2
   --  with M_AXLELOADCAT Cat: Linked whether the linking is taken,
   --  Stored whether a route suitability is
   procedure Spare_Value_Run (Cat    : ETCS_Variables.M_AXLELOADCAT_T;
                              Linked : out Boolean;
                              Stored : out Boolean)
   is
      W  : Writer_T;
      P  : ETCS_Track_Packets.P70_V2_0.Packet_T;
      OK : Boolean;
   begin
      Start_X;
      EVC_Core.Set_Mode_For_Test (M_SR, L1);
      Stand_X (100);
      Add_Group
        (With_Links (Group (1, 50), Link_To ((1 => 100), (1 => 2))));
      Version (Track_N) := 16#21#;
      P.Q_DIR := 1;
      P.Q_SCALE := 1;
      P.Q_TRACKINIT := 0;
      P.Has_D_SUITABILITY := True;
      P.D_SUITABILITY := 200;
      P.Q_SUITABILITY := 1;
      P.Has_M_AXLELOADCAT := True;
      P.M_AXLELOADCAT := Cat;
      ETCS_Track_Packets.P70_V2_0.Encode (P, W, OK);
      Check (OK, "version spare value: the packet 70 of X = 2 encoded");
      Finish_Carry (Track_N, 0, W, True);
      Add_Group (Group (2, 150));
      Version (Track_N) := 16#21#;
      Run_X (10_000);
      Linked := EVC_Position.Linking.Stored
        and then Natural (EVC_Position.Linking.Ref_Id.NID_BG) = 1;
      Stored := EVC_Track_Description.Suitability (1).Used;
      EVC_Core.Initialise;
   end Spare_Value_Run;

   procedure Scenario_Version_Spare_Value is
      Linked, Stored : Boolean;
   begin
      Spare_Value_Run (2, Linked, Stored);
      Check (Linked and then Stored,
             "version spare value: a group of 2.1 with a packet 70 of "
             & "M_AXLELOADCAT 2: its linking and its route suitability taken");
      Spare_Value_Run (13, Linked, Stored);
      Check (not Linked and then not Stored,
             "version spare value: a group of 2.1 with a packet 70 of "
             & "M_AXLELOADCAT 13, spare in its version: the message "
             & "inconsistent, neither its linking nor the packet taken "
             & "(3.16.1.1.1, 3.16.2), got" & Linked'Image & Stored'Image);
   end Scenario_Version_Spare_Value;

   --  The session with an RBC of the M_VERSION code V opened, the train
   --  standing in Stand By, level 2, the desk closed: the message 150
   --  sent, read by the layout of V. Status the parse's, Packet_End the
   --  packet 0 being the message's last (only the padding after it),
   --  Mode its M_MODE in the layout of V (99 when not read)
   procedure EoM_Run (V          : ETCS_Variables.M_VERSION_T;
                      M          : out ETCS_Message.Message_T;
                      St         : out ETCS_Message.Status_T;
                      Packet_End : out Boolean;
                      Mode       : out Natural)
   is
      N  : Natural := 0;
      OK : Boolean := False;
   begin
      St := ETCS_Message.Truncated;
      Packet_End := False;
      Mode := 99;
      Open_With (Unsigned_64 (V));
      --  the mission in SR; the desk closed: SB, the end of mission
      EVC_Core.Set_Mode_For_Test (M_SR, L2);
      Stand;
      Input (TIU, (Byte (TIU_Signal_T'Pos (Cab_A_Active) + 1), 0));
      for I in 1 .. 10 loop
         N := Output_Of (150);
         exit when N > 0;
         Stand;
      end loop;
      if N = 0 then
         M := (others => <>);
         return;
      end if;
      Decode_Radio_Message (N, M, St, Natural (V));
      if M.Count /= 1 or else Natural (M.Index (1).NID) /= 0 then
         return;
      end if;
      Packet_End := 8 * Integer (M.Length)
                      - Integer (M.Index (1).Offset)
                      - Integer (M.Index (1).Length) in 0 .. 7;
      declare
         Rd : ETCS_Bits.Reader (ETCS_Message.Max_Bytes);
      begin
         ETCS_Message.Open_Packet (M, 1, Rd);
         if EVC_Air_Gap.Four_Bit_Mode (V) then
            declare
               O : ETCS_Train_Packets.P0_V1_0.Packet_T;
            begin
               ETCS_Train_Packets.P0_V1_0.Decode (Rd, O, OK);
               Mode := (if OK then Natural (O.M_MODE) else 99);
            end;
         else
            declare
               P : ETCS_Train_Packets.P0.Packet_T;
            begin
               ETCS_Train_Packets.P0.Decode (Rd, P, OK);
               Mode := (if OK then Natural (P.M_MODE) else 99);
            end;
         end if;
      end;
   end EoM_Run;

   procedure Scenario_Version_End_Of_Mission is
      use ETCS_Variables;
      type Versions_T is array (1 .. 6) of M_VERSION_T;
      Versions   : constant Versions_T := (16, 32, 33, 34, 35, 48);
      M          : ETCS_Message.Message_T;
      St         : ETCS_Message.Status_T;
      Packet_End : Boolean;
      Mode       : Natural;
   begin
      for V of Versions loop
         EoM_Run (V, M, St, Packet_End, Mode);
         if V <= 34 then
            --  read by Train_M150_V1_0: no Q_DESK; a train to track
            --  message of an older layout parses as Old_Layout
            Check (St = ETCS_Message.Old_Layout and then Packet_End
                   and then Mode = 6
                   and then ETCS_Message.Value (M, NID_ENGINE) = 76_000,
                   "to old RBC: the 150 to an RBC of" & V'Image & " without "
                   & "Q_DESK, its packet 0 in that version's layout (6.6.3.4.5"
                   & " [8], 6.6.5.3.7 [5], 6.6.5.4.6 [4], 6.6.5.5.6 [2]), got "
                   & St'Image & Packet_End'Image & Mode'Image);
         else
            Check (St = ETCS_Message.Accepted and then Packet_End
                   and then Mode = 6
                   and then ETCS_Message.Value (M, Q_DESK) = 0,
                   "to old RBC: the 150 to an RBC of" & V'Image & " with "
                   & "Q_DESK 0, the desk closed (6.6.5.6.3: unchanged; "
                   & "8.6.10), got " & St'Image & Packet_End'Image
                   & Mode'Image);
         end if;
      end loop;
      EVC_Core.Initialise;
   end Scenario_Version_End_Of_Mission;

   --  The session with an RBC of the M_VERSION code V opened with two
   --  telephone numbers configured, P1 and P2: the 159 sent, its status
   --  parsed by V (St), the NID_PACKET after its header (Nid), the packet
   --  read to the message's end but the padding (Whole), and of a packet
   --  3 its N_ITER and its numbers (Count, N1, N2)
   procedure Established_Run (V     : ETCS_Variables.M_VERSION_T;
                              P1    : ETCS_Variables.NID_RADIO_T;
                              P2    : ETCS_Variables.NID_RADIO_T;
                              St    : out ETCS_Message.Status_T;
                              Nid   : out Natural;
                              Whole : out Boolean;
                              Count : out Natural;
                              N1    : out ETCS_Variables.NID_RADIO_T;
                              N2    : out ETCS_Variables.NID_RADIO_T)
   is
      M      : ETCS_Message.Message_T;
      N      : Natural;
      Rd     : ETCS_Bits.Reader (ETCS_Message.Max_Bytes);
      X      : Unsigned_64;
      OK     : Boolean := False;
      Header : constant := 8 + 10 + 32 + 24;  --  8.6.17 in every version
      Phones : EVC_Config.Phones_T;
   begin
      St := ETCS_Message.Unknown_Message;
      Nid := 999;
      Whole := False;
      Count := 99;
      N1 := 0;
      N2 := 0;
      Phones.Count := 2;
      Phones.Numbers (1) := P1;
      Phones.Numbers (2) := P2;
      EVC_Config.Set_Radio_For_Test
        ((Sessions => 1, Engine_Id => 76_000, Phones => Phones,
          others => <>));
      EVC_Test_Modes.Start_E4;
      Send (Text_Entry (0, "1234"));
      Send (Action (11, 5));
      Send (RBC_Entry (5 * 16_384 + 300, "0077"));
      Give_Radio_Event (1, Connection_Set_Up);
      Stand;
      Give_Radio_Message (1, Msg (MCat.Track_M32, 7, Unsigned_64 (V)));
      Stand;
      N := Output_Of (159);
      if N = 0 then
         return;
      end if;
      Decode_Radio_Message (N, M, St, Natural (V));
      ETCS_Bits.Load (Rd, M.Data (1 .. M.Length), 8 * M.Length);
      ETCS_Bits.Skip (Rd, Header);
      ETCS_Bits.Read (Rd, 8, X);
      Nid := Natural (X);
      ETCS_Bits.Seek (Rd, Header);
      if Nid = 3 then
         declare
            P : ETCS_Train_Packets.P3_V1_0.Packet_T;
         begin
            ETCS_Train_Packets.P3_V1_0.Decode (Rd, P, OK);
            Count := Natural (P.N_ITER);
            N1 := P.NID_RADIO_List (1);
            N2 := P.NID_RADIO_List (2);
         end;
      elsif Nid = 2 then
         declare
            P : ETCS_Train_Packets.P2.Packet_T;
         begin
            ETCS_Train_Packets.P2.Decode (Rd, P, OK);
         end;
      end if;
      Whole := OK and then 8 * M.Length - ETCS_Bits.Position (Rd) < 8;
   end Established_Run;

   procedure Scenario_Version_Session_Established is
      use ETCS_Variables;
      type Versions_T is array (1 .. 7) of M_VERSION_T;
      Versions : constant Versions_T := (16, 17, 32, 33, 34, 35, 48);
      P1       : constant NID_RADIO_T := 16#4917_1234_5678_FFFF#;
      P2       : constant NID_RADIO_T := 16#4917_8765_4321_0FFF#;
      St       : ETCS_Message.Status_T;
      Nid      : Natural;
      Whole    : Boolean;
      Count    : Natural;
      N1, N2   : NID_RADIO_T;
   begin
      for V of Versions loop
         Established_Run (V, P1, P2, St, Nid, Whole, Count, N1, N2);
         if V in 16 | 17 | 32 then
            Check (St in ETCS_Message.Accepted | ETCS_Message.Old_Layout
                   and then Nid = 3 and then Whole and then Count = 2
                   and then N1 = P1 and then N2 = P2,
                   "to old RBC: the 159 to an RBC of" & V'Image
                   & " with the packet 3 of the two numbers configured "
                   & "(6.6.3.4.1.1, 6.6.3.4.5 [6], 6.6.5.3.7 [2]), got "
                   & St'Image & Nid'Image & Whole'Image & Count'Image);
         else
            Check (St in ETCS_Message.Accepted | ETCS_Message.Old_Layout
                   and then Nid = 2 and then Whole,
                   "to old RBC: the 159 to an RBC of" & V'Image
                   & " with the packet 2 of the supported versions "
                   & "(6.6.5.4.6, 6.6.5.5.6, 6.6.5.6.3: unchanged), got "
                   & St'Image & Nid'Image & Whole'Image);
         end if;
      end loop;
      EVC_Config.Set_Radio_For_Test ((Sessions => 1, Engine_Id => 76_000,
                                      others => <>));
      EVC_Core.Initialise;
   end Scenario_Version_Session_Established;

   --  In level 2 SR with a session to an RBC of version V, a group of 2.0
   --  at 50 m with a packet 41 to level 1 ("now" when Now, else at
   --  distance 0); with Order_1 a packet 2 ordering 1.0 before it and a
   --  packet 137 (Q_SRSTOP 0) after it. X the operated X at 100 m, Mode
   --  the mode, Told the X last sent to the DMI (0 if none)
   procedure Leave_Run (V       : Unsigned_64;
                        Now     : Boolean;
                        Order_1 : Boolean;
                        X       : out Natural;
                        Mode    : out Mode_T;
                        Told    : out Natural)
   is
      P  : ETCS_Track_Packets.P41.Packet_T :=
        Level_Now (ETCS_Variables.M_LEVELTR_Level_1);
      S  : ETCS_Track_Packets.P137.Packet_T;
      W  : Writer_T;
      OK : Boolean;
      I  : Natural;
   begin
      Open_With (V);
      EVC_Core.Set_Mode_For_Test (M_SR, L2);
      Stand_X (100);
      Add_Version_Group (1, 50, 16#20#, Order_1, 16#10#);
      if not Now then
         P.D_LEVELTR := 0;
      end if;
      Carry (Track_N, 0, P);
      if Order_1 then
         S.Q_DIR := 2;
         S.Q_SRSTOP := 0;
         ETCS_Track_Packets.P137.Encode (S, W, OK);
         Carry_Writer (Track_N, 0, W);
      end if;
      Told := 0;
      while Train_Cm < 10_000 loop
         Step_X (500);
         I := Find_DMI (EVC_DMI_Port.MSG_SYSTEM_VERSION);
         if I > 0 then
            Told := Byte_At (I, 6);
         end if;
      end loop;
      X := SV.Operated;
      Mode := EVC_Core.Mode;
      EVC_Core.Initialise;
   end Leave_Run;

   procedure Scenario_Version_Leave_Level_2 is
      X    : Natural;
      Mode : Mode_T;
      Told : Natural;
   begin
      for Now in Boolean loop
         Leave_Run (16#23#, Now, True, X, Mode, Told);
         Check (X = 1 and then Mode = M_TR and then Told = 1,
                "version: in level 2 under an RBC of 2.3, a group of 2.0 "
                & "ordering 1.0 and level 1 "
                & (if Now then "now" else "at distance 0")
                & ": 1.1 operated (3.17.2.8.2, 3.17.2.5), its 137 trips "
                & "by the rules of X = 1 (6.6.2.2.1), got X" & X'Image
                & " " & Mode'Image & " told" & Told'Image);
         Leave_Run (16#11#, Now, False, X, Mode, Told);
         Check (X = 2 and then Mode = M_SR and then Told = 2,
                "version: in level 2 under an RBC of 1.1, a group of 2.0 "
                & "ordering level 1 "
                & (if Now then "now" else "at distance 0")
                & ": X 2 operated at once and the DMI told (3.17.2.8.2, "
                & "3.17.2.3), got X" & X'Image & " " & Mode'Image
                & " told" & Told'Image);
      end loop;
      EVC_Config.Set_Radio_For_Test ((Sessions => 1, Engine_Id => 76_000,
                                      others => <>));
      EVC_Core.Initialise;
   end Scenario_Version_Leave_Level_2;

   procedure Scenario_Version_Sent_Values is
      use ETCS_Variables;
      type Versions_T is array (1 .. 7) of M_VERSION_T;
      Versions : constant Versions_T := (16, 17, 32, 33, 34, 35, 48);
      type Speeds_T is array (1 .. 4) of V_TRAIN_T;
      Speeds   : constant Speeds_T := (0, 24, 120, V_TRAIN_Standstill);
      --  the levels 0, 1 and 2 (NTC is not taken)
      type Levels_T is array (1 .. 3) of M_LEVEL_T;
      Levels   : constant Levels_T := (0, 2, 3);
      Level    : Natural;
      Found    : Boolean;
      Sent     : Natural := 0;
      Refused  : Natural := 0;
      Unsent   : Natural := 0;

      --  the packet of W read back from an RBC of the version V
      procedure Read_Back (W : Writer_T; V : M_VERSION_T; What : String) is
         Rd     : Reader_T;
         E      : ETCS_Packet_Index.Entry_T;
         Result : ETCS_Packet_Index.Scan_Result_T;
         use type ETCS_Packet_Index.Scan_Result_T;
      begin
         ETCS_Bits.Load (Rd, ETCS_Bits.Data (W), ETCS_Bits.Position (W));
         ETCS_Packet_Index.Scan (ETCS_Catalogue.Train_To_Track, Natural (V),
                                 Rd, E, Result, ETCS_Catalogue.RBC);
         Sent := Sent + 1;
         if Result /= ETCS_Packet_Index.Scanned then
            Refused := Refused + 1;
            if Refused <= 4 then
               Check (False, "sent values: " & What & " to an RBC of"
                      & V'Image & " read back by its tables: "
                      & Result'Image);
            end if;
         end if;
      end Read_Back;
   begin
      for Above in Boolean loop
         if Above then
            Level_Report_Run (16#10#, 0, 4, 0, Level, Found, Keep => True);
            Check (Found and then Level = 4,
                   "sent values: the table of priority of an order with "
                   & "M_LEVELTR 4 (6.6.3.4.5 {1}), got" & Level'Image);
         else
            EVC_Core.Initialise;
         end if;
         for V of Versions loop
            for M in M_MODE_T range 0 .. M_MODE_Automatic_Driving loop
               for L of Levels loop
                  for S of Speeds loop
                     declare
                        P   : ETCS_Train_Packets.P0.Packet_T;
                        P1  : ETCS_Train_Packets.P1.Packet_T;
                        W   : Writer_T;
                        W1  : Writer_T;
                        OK  : Boolean;
                        OK1 : Boolean;
                     begin
                        P.M_MODE := M;
                        P.M_LEVEL := L;
                        P.V_TRAIN := S;
                        P1.M_MODE := M;
                        P1.M_LEVEL := L;
                        P1.V_TRAIN := S;
                        EVC_Air_Gap.Encode_0 (P, True, V, W, OK);
                        EVC_Air_Gap.Encode_1 (P1, True, V, W1, OK1);
                        if OK and then OK1 then
                           Read_Back (W, V, "packet 0, M_MODE" & M'Image
                                      & " M_LEVEL" & L'Image & " V_TRAIN"
                                      & S'Image);
                           Read_Back (W1, V, "packet 1, M_MODE" & M'Image
                                      & " M_LEVEL" & L'Image & " V_TRAIN"
                                      & S'Image);
                        else
                           Unsent := Unsent + 1;
                        end if;
                     end;
                  end loop;
               end loop;
            end loop;
         end loop;
      end loop;
      EVC_Core.Initialise;
      for V of Versions loop
         for CD in NC_CDTRAIN_T loop
            for Other in NC_TRAIN_T range 0 .. 7 loop
               for C in M_AXLELOADCAT_T range 0 .. 12 loop
                  for G in M_LOADINGGAUGE_T range 0 .. 4 loop
                     declare
                        P  : ETCS_Train_Packets.P11.Packet_T;
                        W  : Writer_T;
                        OK : Boolean;
                     begin
                        P.NC_CDTRAIN := CD;
                        P.NC_TRAIN := Other;
                        P.M_AXLELOADCAT := C;
                        P.M_LOADINGGAUGE := G;
                        P.L_TRAIN := 400;
                        P.V_MAXTRAIN := 32;
                        if Is_Valid (CD) then
                           EVC_Air_Gap.Encode_11 (P, True, V, 16#FFFF_FFFF#,
                                                  W, OK);
                           if OK then
                              Read_Back (W, V, "packet 11, NC_CDTRAIN"
                                         & CD'Image & " NC_TRAIN"
                                         & Other'Image & " M_AXLELOADCAT"
                                         & C'Image & " M_LOADINGGAUGE"
                                         & G'Image);
                           else
                              Unsent := Unsent + 1;
                           end if;
                        end if;
                     end;
                  end loop;
               end loop;
            end loop;
         end loop;
      end loop;
      Check (Refused = 0 and then Unsent = 0 and then Sent > 0,
             "sent values: the packets 0, 1 and 11 written for an RBC of "
             & "1.0 .. 3.0 are valid by the tables of its version "
             & "(6.5.1.5.27.3, 6.5.1.5.34.1, 6.5.2.3.9.2, 6.5.2.3.8.2), "
             & "read back" & Sent'Image & ", refused" & Refused'Image
             & ", not written" & Unsent'Image);
   end Scenario_Version_Sent_Values;

   --  A group of Tel at 100 m with an SSP, a gradient and an MA to 3000
   --  m; in its second balise, when C1 is not negative, a packet 68 from
   --  400 m: its first element M_TRACKCOND C1 (100 m), one more element
   --  200 m further with C2; in its first balise, when B1 is not negative,
   --  a packet 206 of X = 1 with the same distances and M_TRACKCONDBC B1,
   --  B2; S the track conditions stored, MA whether the MA is
   procedure Condition_Run (Tel    : ETCS_Variables.M_VERSION_T;
                            C1, C2 : Integer;
                            B1, B2 : Integer;
                            S      : out EVC_Profiles.Store_T;
                            MA     : out Boolean)
   is
      W  : Writer_T;
      OK : Boolean := True;
   begin
      Start_X;
      Add_Version_Group (10, 100, Tel);
      Carry (1, 0, SSP ((1 => (0, 100, False))));
      Carry (1, 0, Grad ((1 => (0, 0))));
      Carry (1, 1, MA_Of ((1 => 3000)));
      if B1 >= 0 then
         declare
            P : ETCS_Track_Packets.P206_V1_0.Packet_T;
         begin
            P.Q_DIR := 1;
            P.Q_SCALE := 1;
            P.Has_D_TRACKCOND := True;
            P.D_TRACKCOND := 300;
            P.L_TRACKCOND := 100;
            P.M_TRACKCONDBC := ETCS_Variables.M_TRACKCONDBC_T (B1);
            P.N_ITER := 1;
            P.D_TRACKCOND_List (1) :=
              (200, 100, ETCS_Variables.M_TRACKCONDBC_T (B2));
            ETCS_Track_Packets.P206_V1_0.Encode (P, W, OK);
         end;
         Finish_Carry (1, 0, W, OK);
      end if;
      if C1 >= 0 then
         declare
            P : ETCS_Track_Packets.P68.Packet_T;
         begin
            P.Q_DIR := 1;
            P.Q_SCALE := 1;
            P.Has_D_TRACKCOND := True;
            P.D_TRACKCOND := 300;
            P.L_TRACKCOND := 100;
            P.M_TRACKCOND := ETCS_Variables.M_TRACKCOND_T (C1);
            P.N_ITER := 1;
            P.D_TRACKCOND_List (1) :=
              (200, 100, ETCS_Variables.M_TRACKCOND_T (C2));
            Carry (1, 1, P);
         end;
      end if;
      Run_X (20_000);
      S := EVC_Track_Conditions.Conditions;
      MA := EVC_Movement_Authority.MA_Present;
   end Condition_Run;

   procedure Scenario_Version_Track_Conditions is
      use type EVC_Profiles.Store_T;
      S3, S1 : EVC_Track_Conditions.Condition_Store_T;
      MA3, MA1 : Boolean;
   begin
      Condition_Run (16#30#, 0, 0, -1, -1, S3, MA3);
      Condition_Run (16#10#, 1, 2, -1, -1, S1, MA1);
      Check (S3.Count = 2 and then S1 = S3 and then MA1,
             "version track conditions: a packet 68 of 1.0 with M_TRACKCOND "
             & "1 and 2 (bridge, other reasons) stored as from 3.0 with 0 "
             & "(non stopping area), in its first element and its iteration "
             & "(6.6.3.2.3 [8])");
      Condition_Run (16#30#, 3, 0, -1, -1, S3, MA3);
      Condition_Run (16#10#, 3, 1, -1, -1, S1, MA1);
      Check (S3.Count = 2 and then S1 = S3 and then MA1,
             "version track conditions: a packet 68 of 1.0 with M_TRACKCOND "
             & "3 kept, its second element's 1 set to 0 ([8])");
      Condition_Run (16#30#, 1, 2, -1, -1, S3, MA3);
      Condition_Run (16#11#, 0, 0, 1, 2, S1, MA1);
      Check (S3.Count = 2 and then S1 = S3 and then MA1,
             "version track conditions: a group of 1.1 with a packet 68 and "
             & "a packet 206: the 68 ignored ([9]), the 206 stored as a "
             & "packet 68 with its values ([17])");
      Condition_Run (16#30#, 5, 6, -1, -1, S3, MA3);
      Condition_Run (16#11#, -1, -1, 5, 6, S1, MA1);
      Check (S3.Count = 2 and then S1 = S3 and then MA1,
             "version track conditions: a packet 206 of 1.1 alone stored as "
             & "a packet 68 ([17])");
      Condition_Run (16#30#, 1, 2, -1, -1, S3, MA3);
      Condition_Run (16#20#, 1, 2, -1, -1, S1, MA1);
      Check (S3.Count = 2 and then S1 = S3 and then MA1,
             "version track conditions: a packet 68 of 2.0 with M_TRACKCOND "
             & "1 and 2 unchanged (the rule is of X = 1)");
      Condition_Run (16#10#, 10, 0, -1, -1, S1, MA1);
      Check (S1.Count = 0 and then not MA1,
             "version track conditions: a packet 68 of 1.0 with M_TRACKCOND "
             & "10, spare in X = 1 (6.5.1.5.31): the group's message "
             & "inconsistent, nothing taken (3.16.1.1.1)");
      EVC_Core.Initialise;
   end Scenario_Version_Track_Conditions;

   --  A group of Tel (NID_BG 10) at 100 m with an SSP, a gradient and an
   --  MA to 3000 m; in its second balise a packet 79 whose reference is
   --  the group itself (D_POSOFF 0, Q_MPOSITION 1) with M_POSITION Pos:
   --  of 4.0.0 when Tel is 3.0, else of X = 1; Known and Metres the
   --  geographical position after 20 s, MA whether the MA is
   procedure Geo_Run (Tel    : ETCS_Variables.M_VERSION_T;
                      Pos    : Natural;
                      Known  : out Boolean;
                      Metres : out Natural;
                      MA     : out Boolean)
   is
      W  : Writer_T;
      OK : Boolean := True;
   begin
      Start_X;
      Add_Version_Group (10, 100, Tel);
      Carry (1, 0, SSP ((1 => (0, 100, False))));
      Carry (1, 0, Grad ((1 => (0, 0))));
      Carry (1, 1, MA_Of ((1 => 3000)));
      if Tel = 16#30# then
         declare
            P : ETCS_Track_Packets.P79.Packet_T;
         begin
            P.Q_DIR := 1;
            P.Q_SCALE := 1;
            P.NID_BG := 10;
            P.Q_MPOSITION := 1;
            P.M_POSITION := ETCS_Variables.M_POSITION_T (Pos);
            ETCS_Track_Packets.P79.Encode (P, W, OK);
         end;
      else
         declare
            P : ETCS_Track_Packets.P79_V1_0.Packet_T;
         begin
            P.Q_DIR := 1;
            P.Q_SCALE := 1;
            P.NID_BG := 10;
            P.Q_MPOSITION := 1;
            P.M_POSITION := ETCS_Variables.M_POSITION_V1_0_T (Pos);
            ETCS_Track_Packets.P79_V1_0.Encode (P, W, OK);
         end;
      end if;
      Finish_Carry (1, 1, W, OK);
      Run_X (20_000);
      Known := EVC_Position.Geo_Known;
      Metres := EVC_Position.Geo_Metres;
      MA := EVC_Movement_Authority.MA_Present;
   end Geo_Run;

   procedure Scenario_Version_Geo_Position is
      K3, K1, MA3, MA1 : Boolean;
      M3, M1 : Natural;
   begin
      Geo_Run (16#30#, 1000, K3, M3, MA3);
      Geo_Run (16#10#, 1000, K1, M1, MA1);
      Check (K3 and then K1 and then M1 = M3 and then MA1,
             "version geographical position: a packet 79 of 1.0 with "
             & "M_POSITION 1000 gives the position of 3.0 (6.6.3.2.3 [14]),"
             & Natural'Image (M3) & Natural'Image (M1));
      Geo_Run (16#30#, 16_777_215, K3, M3, MA3);
      Geo_Run (16#10#, 1_048_575, K1, M1, MA1);
      Check (K1 = K3 and then (not K3 or else M1 = M3) and then MA1,
             "version geographical position: M_POSITION 1048575 of 1.0 "
             & "read as 16777215 of 3.0 (no more geographical position "
             & "calculation, [14]), known " & Boolean'Image (K3)
             & Boolean'Image (K1));
      EVC_Core.Initialise;
   end Scenario_Version_Geo_Position;

   --  What the second group carries in its first balise in Suit_X1_Run
   type Suit_Case_T is (Init, Traction, Axle_Only, With_207, Alone_207,
                        Ref_Traction, Ref_Axle);

   --  One element of a packet 70 of X = 1 (6.5.1.5.14): an axle load
   --  (Q_SUITABILITY 1, M_AXLELOAD Load) when Traction is negative, else
   --  a traction system (Q_SUITABILITY 2, M_TRACTION Traction)
   procedure Old_Element (P        : in out ETCS_Track_Packets.P70_V1_0.Packet_T;
                          K        : Natural;
                          D        : Natural;
                          Load     : Natural;
                          Traction : Integer)
   is
      use ETCS_Variables;
      Q : constant Q_SUITABILITY_T := (if Traction < 0 then 1 else 2);
   begin
      if K = 0 then
         P.Has_D_SUITABILITY := True;
         P.D_SUITABILITY := D_SUITABILITY_T (D);
         P.Q_SUITABILITY := Q;
         P.Has_M_AXLELOAD := Q = 1;
         P.M_AXLELOAD := (if Q = 1 then M_AXLELOAD_T (Load) else 0);
         P.Has_M_TRACTION := Q = 2;
         P.M_TRACTION := (if Q = 2 then M_TRACTION_T (Traction) else 0);
      else
         P.D_SUITABILITY_List (K) :=
           (D_SUITABILITY  => D_SUITABILITY_T (D),
            Q_SUITABILITY  => Q,
            Has_M_AXLELOAD => Q = 1,
            M_AXLELOAD     => (if Q = 1 then M_AXLELOAD_T (Load) else 0),
            Has_M_TRACTION => Q = 2,
            M_TRACTION     =>
              (if Q = 2 then M_TRACTION_T (Traction) else 0));
         P.N_ITER := N_ITER_T (K);
      end if;
   end Old_Element;

   --  A train of axle load category C2 (4) passes the group 10 at 100 m
   --  (of 3.0) and the group 20 at 200 m of Tel, whose second balise
   --  carries an SSP, a gradient and an MA to 3000 m and whose first
   --  carries what C names: Init a packet 70 of X = 1 with Q_TRACKINIT 1
   --  and D_TRACKINIT 150 m, the first group giving by a packet 70 of
   --  4.0.0 the axle load up to B1 at 300 m and up to B2 at 400 m;
   --  Traction a packet 70 of X = 1 of an axle load (200 m, 18 t), a
   --  traction system (50 m further, M_TRACTION 2) and an axle load (30
   --  m further, 22.5 t); Axle_Only the same with an axle load of 20 t
   --  in place of the traction system; With_207 a packet 70 of X = 1 of
   --  the traction system M_TRACTION 2 at 200 m, then a packet 207 of
   --  the axle load category B1 at 200 m; Alone_207 that packet 207
   --  alone; Ref_Traction a packet 70 of 4.0.0 of the traction system
   --  M_VOLTAGE 1, NID_CTRACTION 12 at 250 m; Ref_Axle one of the axle
   --  load up to B1 (A, HS17, B1) at 200 m. S the route suitability
   --  stored, Unsuitable whether its first element is unsuitable for
   --  the train, MA whether the MA is
   procedure Suit_X1_Run
     (C          : Suit_Case_T;
      Tel        : ETCS_Variables.M_VERSION_T;
      S          : out EVC_Track_Description.Suitability_Array_T;
      Unsuitable : out Boolean;
      MA         : out Boolean)
   is
      Cat : EVC_Train_Data.Categories_T;
      W, W2 : Writer_T;
      OK  : Boolean := True;
      O   : ETCS_Track_Packets.P70_V1_0.Packet_T;
      N   : ETCS_Track_Packets.P207_V1_0.Packet_T;
      P   : ETCS_Track_Packets.P70.Packet_T;
   begin
      Start_X;
      Cat := EVC_Train_Data.Categories;
      Cat.Axle_Load := 4;
      EVC_Train_Data.Set (EVC_Train_Data.Data, Cat);
      Add_Version_Group (10, 100, 16#30#);
      if C = Init then
         P.Q_DIR := 1;
         P.Q_SCALE := 1;
         P.Has_D_SUITABILITY := True;
         P.D_SUITABILITY := 200;
         P.Q_SUITABILITY := 1;
         P.Has_M_LINEAXLELOADCAT := True;
         P.M_LINEAXLELOADCAT := 7;
         P.N_ITER := 1;
         P.D_SUITABILITY_List (1) :=
           (D_SUITABILITY => 100, Q_SUITABILITY => 1,
            Has_M_LINEAXLELOADCAT => True, M_LINEAXLELOADCAT => 15,
            others => <>);
         ETCS_Track_Packets.P70.Encode (P, W, OK);
         Finish_Carry (1, 0, W, OK);
         P := (others => <>);
      end if;
      Add_Version_Group (20, 200, Tel);
      Carry (2, 1, SSP ((1 => (0, 100, False))));
      Carry (2, 1, Grad ((1 => (0, 0))));
      Carry (2, 1, MA_Of ((1 => 3000)));
      O.Q_DIR := 1;
      O.Q_SCALE := 1;
      N.Q_DIR := 1;
      N.Q_SCALE := 1;
      N.Has_D_SUITABILITY := True;
      N.D_SUITABILITY := 200;
      N.Q_SUITABILITY := 1;
      N.Has_M_AXLELOADCAT := True;
      N.M_AXLELOADCAT := 2;
      P.Q_DIR := 1;
      P.Q_SCALE := 1;
      P.Has_D_SUITABILITY := True;
      case C is
         when Init =>
            O.Q_TRACKINIT := 1;
            O.Has_D_TRACKINIT := True;
            O.D_TRACKINIT := 150;
            ETCS_Track_Packets.P70_V1_0.Encode (O, W2, OK);
         when Traction | Axle_Only =>
            Old_Element (O, 0, 200, 36, -1);
            Old_Element (O, 1, 50, 40, (if C = Traction then 2 else -1));
            Old_Element (O, 2, 30, 45, -1);
            ETCS_Track_Packets.P70_V1_0.Encode (O, W2, OK);
         when With_207 =>
            Old_Element (O, 0, 200, 0, 2);
            ETCS_Track_Packets.P70_V1_0.Encode (O, W2, OK);
            ETCS_Track_Packets.P207_V1_0.Encode (N, W2, OK);
         when Alone_207 =>
            ETCS_Track_Packets.P207_V1_0.Encode (N, W2, OK);
         when Ref_Traction =>
            P.D_SUITABILITY := 250;
            P.Q_SUITABILITY := 2;
            P.Has_M_VOLTAGE := True;
            P.M_VOLTAGE := 1;
            P.Has_NID_CTRACTION := True;
            P.NID_CTRACTION := 12;
            ETCS_Track_Packets.P70.Encode (P, W2, OK);
         when Ref_Axle =>
            P.D_SUITABILITY := 200;
            P.Q_SUITABILITY := 1;
            P.Has_M_LINEAXLELOADCAT := True;
            P.M_LINEAXLELOADCAT := 7;
            ETCS_Track_Packets.P70.Encode (P, W2, OK);
      end case;
      Finish_Carry (2, 0, W2, OK);
      Run_X (25_000);
      S := EVC_Track_Description.Suitability;
      Unsuitable := EVC_Track_Description.Unsuitable (S (1), Cat);
      MA := EVC_Movement_Authority.MA_Present;
   end Suit_X1_Run;

   procedure Scenario_Version_Suitability_X1 is
      use type EVC_Track_Description.Suitability_Array_T;
      S3, S1   : EVC_Track_Description.Suitability_Array_T;
      U3, U1   : Boolean;
      MA3, MA1 : Boolean;
      Used     : Natural := 0;
   begin
      Suit_X1_Run (Init, 16#10#, S1, U1, MA1);
      for I in S1'Range loop
         if S1 (I).Used then
            Used := Used + 1;
         end if;
      end loop;
      Check (Used = 1 and then S1 (1).Used and then S1 (1).Value = 7
             and then MA1,
             "version suitability X = 1: a packet 70 of 1.0 with "
             & "Q_TRACKINIT 1 taken, the axle load from 350 m on deleted "
             & "(6.6.3.2.3 [11], 3.7.3.2 d)), the MA taken, stored"
             & Natural'Image (Used));
      Suit_X1_Run (Ref_Traction, 16#30#, S3, U3, MA3);
      Suit_X1_Run (Traction, 16#10#, S1, U1, MA1);
      Check (S3 (1).Used and then S3 (1).Kind = 2 and then S1 = S3
             and then MA1,
             "version suitability X = 1: a packet 70 of 1.0, M_TRACTION 2 "
             & "between two axle loads, stored as the traction system "
             & "M_VOLTAGE 1, NID_CTRACTION 12 at 250 m, the axle loads "
             & "ignored (6.6.3.2.3 [12], [13])");
      Suit_X1_Run (Axle_Only, 16#10#, S1, U1, MA1);
      Check (not S1 (1).Used and then MA1,
             "version suitability X = 1: a packet 70 of 1.0 of axle loads "
             & "only rejected, nothing stored, the rest of the group's "
             & "message used (6.6.3.2.3 R, [12])");
      Suit_X1_Run (Ref_Axle, 16#30#, S3, U3, MA3);
      Suit_X1_Run (With_207, 16#11#, S1, U1, MA1);
      Check (S3 (1).Used and then S3 (1).Value = 7 and then U3
             and then S1 = S3 and then U1 and then MA1,
             "version suitability X = 1: a packet 70 of 1.1 beside a "
             & "packet 207 rejected, the 207 taken as a packet 70, B1 as A, "
             & "HS17, B1, the route unsuitable for C2 (6.6.3.2.3 [11], "
             & "[12], [18], 3.12.2.3 c))");
      Suit_X1_Run (Alone_207, 16#11#, S1, U1, MA1);
      Check (S1 = S3 and then U1 and then MA1,
             "version suitability X = 1: a packet 207 of 1.1 alone taken as "
             & "a packet 70 (6.6.3.2.3 [18])");
      EVC_Core.Initialise;
   end Scenario_Version_Suitability_X1;

   --  A train of axle load category Train passes the group 10 at 100 m
   --  (of 3.0) and the group 20 at 200 m of Tel, whose first balise
   --  carries a packet 51: when Init, of X = 1 with Q_TRACKINIT 1, the
   --  first group carrying a profile of 4.0.0 from 200 m on (that of
   --  Tel 3.0 below); else from 200 m, 100 m long, of two elements (A /
   --  HS17 at 60 / 40 km/h) and from 300 m further, 100 m long, of two
   --  (D2 / E4 at 50 / 30 km/h): in the layout of 4.0.0 when Tel is 3.0,
   --  else of X = 1 with 16 t / 16.5 t and 22.5 t / 23 t; S the ASP
   --  stored
   procedure ASP_X1_Run (Tel   : ETCS_Variables.M_VERSION_T;
                         Train : ETCS_Variables.M_AXLELOADCAT_T;
                         Init  : Boolean;
                         S     : out EVC_Profiles.Store_T)
   is
      Cat : EVC_Train_Data.Categories_T;
      W   : Writer_T;
      OK  : Boolean := True;
      O   : ETCS_Track_Packets.P51_V1_0.Packet_T;
      P   : T51.Packet_T;
   begin
      Start_X;
      Cat := EVC_Train_Data.Categories;
      Cat.Axle_Load := Train;
      EVC_Train_Data.Set (EVC_Train_Data.Data, Cat);
      P.Q_DIR := 1;
      P.Q_SCALE := 1;
      P.Has_D_AXLELOAD := True;
      P.D_AXLELOAD := 200;
      P.L_AXLELOAD := 100;
      P.Q_FRONT := 1;
      P.N_ITER := 2;
      P.M_AXLELOADCAT_List (1) := (M_AXLELOADCAT => 0, V_AXLELOAD => 12);
      P.M_AXLELOADCAT_List (2) := (M_AXLELOADCAT => 1, V_AXLELOAD => 8);
      P.N_ITER_2 := 1;
      P.D_AXLELOAD_List (1).D_AXLELOAD := 300;
      P.D_AXLELOAD_List (1).L_AXLELOAD := 100;
      P.D_AXLELOAD_List (1).Q_FRONT := 1;
      P.D_AXLELOAD_List (1).N_ITER := 2;
      P.D_AXLELOAD_List (1).M_AXLELOADCAT_List (1) :=
        (M_AXLELOADCAT => 7, V_AXLELOAD => 10);
      P.D_AXLELOAD_List (1).M_AXLELOADCAT_List (2) :=
        (M_AXLELOADCAT => 11, V_AXLELOAD => 6);
      Add_Version_Group (10, 100, 16#30#);
      if Init then
         P.D_AXLELOAD := 100;
         Carry (1, 0, P);
      end if;
      Add_Version_Group (20, 200, Tel);
      if Init then
         O.Q_DIR := 1;
         O.Q_SCALE := 1;
         O.Q_TRACKINIT := 1;
         ETCS_Track_Packets.P51_V1_0.Encode (O, W, OK);
         Finish_Carry (2, 0, W, OK);
      elsif Tel = 16#30# then
         Carry (2, 0, P);
      else
         O.Q_DIR := 1;
         O.Q_SCALE := 1;
         O.Has_D_AXLELOAD := True;
         O.D_AXLELOAD := 200;
         O.L_AXLELOAD := 100;
         O.Q_FRONT := 1;
         O.N_ITER := 2;
         O.M_AXLELOAD_List (1) := (M_AXLELOAD => 32, V_AXLELOAD => 12);
         O.M_AXLELOAD_List (2) := (M_AXLELOAD => 33, V_AXLELOAD => 8);
         O.N_ITER_2 := 1;
         O.D_AXLELOAD_List (1).D_AXLELOAD := 300;
         O.D_AXLELOAD_List (1).L_AXLELOAD := 100;
         O.D_AXLELOAD_List (1).Q_FRONT := 1;
         O.D_AXLELOAD_List (1).N_ITER := 2;
         O.D_AXLELOAD_List (1).M_AXLELOAD_List (1) :=
           (M_AXLELOAD => 45, V_AXLELOAD => 10);
         O.D_AXLELOAD_List (1).M_AXLELOAD_List (2) :=
           (M_AXLELOAD => 46, V_AXLELOAD => 6);
         ETCS_Track_Packets.P51_V1_0.Encode (O, W, OK);
         Finish_Carry (2, 0, W, OK);
      end if;
      Run_X (25_000);
      S := EVC_Track_Description.ASP;
   end ASP_X1_Run;

   procedure Scenario_Version_ASP_X1 is
      use type EVC_Profiles.Store_T;
      use type ETCS_Variables.M_AXLELOADCAT_T;
      S3, S1 : EVC_Track_Description.ASP_Store_T;
      Codes  : constant array (1 .. 12) of ETCS_Variables.M_AXLELOAD_T :=
        (32, 33, 34, 35, 36, 37, 40, 41, 45, 46, 80, 126);
      Cats   : constant array (1 .. 12) of ETCS_Variables.M_AXLELOADCAT_T :=
        (0, 1, 1, 2, 2, 4, 4, 7, 7, 11, 11, 11);
      Table  : Boolean := True;
   begin
      for K in Codes'Range loop
         Table := Table
           and then EVC_Air_Gap.Axle_Category_Of (Codes (K)) = Cats (K);
      end loop;
      Check (Table,
             "version ASP X = 1: M_AXLELOAD by the table of 6.6.3.2.3 [5], "
             & "each bound on both sides (16 t A / 16.5 t HS17, 17 t HS17 / "
             & "17.5 t B1, 18 t B1 / 18.5 t C2, 20 t C2 / 20.5 t D2, 22.5 t "
             & "D2 / 23 t E4, 40 t and above 40 t E4)");
      ASP_X1_Run (16#30#, 1, False, S3);
      ASP_X1_Run (16#10#, 1, False, S1);
      Check (S3.Count = 1 and then S1 = S3,
             "version ASP X = 1: a packet 51 of 1.0, 16 t and 16.5 t, the "
             & "profile of 3.0 with A and HS17 for a train of HS17 "
             & "(6.6.3.2.3 [5]):" & Natural'Image (S3.Count)
             & Natural'Image (S1.Count));
      ASP_X1_Run (16#30#, 11, False, S3);
      ASP_X1_Run (16#10#, 11, False, S1);
      Check (S3.Count = 1 and then S1 = S3,
             "version ASP X = 1: 22.5 t and 23 t, the profile of 3.0 with "
             & "D2 and E4 for a train of E4 ([5]):" & Natural'Image (S3.Count)
             & Natural'Image (S1.Count));
      ASP_X1_Run (16#10#, 1, True, S1);
      Check (S1.Count = 0,
             "version ASP X = 1: a packet 51 of 1.0 with Q_TRACKINIT 1 as "
             & "D_TRACKINIT 0, the profile from the group on deleted "
             & "(6.6.3.2.3 [4]):" & Natural'Image (S1.Count));
      EVC_Core.Initialise;
   end Scenario_Version_ASP_X1;

   --  The packet 44 of 1.0 with NID_XUSER X decoded by EVC_Air_Gap as
   --  read in a telegram of 1.0: whether taken, its NID_XUSER, NID_NTC
   procedure User_Data_Of (X     : ETCS_Variables.NID_XUSER_T;
                           Taken : out Boolean;
                           P     : out ETCS_Track_Packets.P44.Packet_T)
   is
      O  : ETCS_Track_Packets.P44_V1_0.Packet_T;
      W  : Writer_T;
      R  : ETCS_Bits.Reader (ETCS_Bits.Max_Bytes);
      OK : Boolean;
   begin
      O.L_PACKET := 40;
      O.NID_XUSER := X;
      O.Raw_Bits := 8;
      O.Raw (1) := 16#A5#;
      ETCS_Track_Packets.P44_V1_0.Encode (O, W, OK);
      ETCS_Bits.Load (R, ETCS_Bits.Data (W), ETCS_Bits.Position (W));
      EVC_Air_Gap.Decode_44 (R, ETCS_Catalogue.Track_P44_V1_0, P, Taken);
      Taken := Taken and then OK;
   end User_Data_Of;

   procedure Scenario_Version_User_Data_X1 is
      use type ETCS_Variables.NID_XUSER_T;
      use type ETCS_Variables.NID_NTC_T;
      P     : ETCS_Track_Packets.P44.Packet_T;
      Taken : Boolean;
      V     : Text_1_Outcome_T;
   begin
      User_Data_Of (13, Taken, P);
      Check (Taken and then P.NID_XUSER = 102 and then P.Has_NID_NTC
             and then P.NID_NTC = 28 and then P.Raw_Bits = 8
             and then Natural (P.Raw (1)) = 16#A5#,
             "version user data X = 1: NID_XUSER 13 of 1.0 read as 102 "
             & "with NID_NTC 28, the data kept (6.6.3.2.3 [20])");
      User_Data_Of (39, Taken, P);
      Check (Taken and then P.NID_XUSER = 102 and then P.Has_NID_NTC
             and then P.NID_NTC = 11,
             "version user data X = 1: NID_XUSER 39 of 1.0 read as 102 "
             & "with NID_NTC 11 (6.6.3.2.3 [20])");
      User_Data_Of (102, Taken, P);
      Check (Taken and then P.NID_XUSER = 102 and then not P.Has_NID_NTC,
             "version user data X = 1: another NID_XUSER of 1.0 kept, no "
             & "NID_NTC (6.5.1.5.9)");
      --  the telegram of 1.0 that carries it is used: its text shown
      Text_1_Run (16#10#, 1, 5, V, With_44 => True);
      Check (V.Shown,
             "version user data X = 1: a telegram of 1.0 with a packet 44 "
             & "and a packet 72: the text shown (6.6.3.2.3 [20], [6])");
   end Scenario_Version_User_Data_X1;

   --  A message 24 of the RBC of the system version V (the session of
   --  Open_With: level 2, Stand By) with a packet 140 of NID_OPERATIONAL
   --  Code. Invalid: the message refused for a value (3.16.1.1.1);
   --  Taken: the train running number taken from the RBC; Text: its
   --  digits as the DMI is told them, "" when none
   procedure TRN_Run
     (V       : Unsigned_64;
      Code    : Unsigned_64;
      Invalid : out Boolean;
      Taken   : out Boolean;
      Text    : out String;
      Length  : out Natural)
   is
      W      : Writer_T;
      Values : ETCS_Message.Value_Array := (others => 0);
      OK     : Boolean;
      Before : Natural;
   begin
      Open_With (V);
      Values (3) := Now_T;
      Start_Message (W, MCat.Track_M24, Values);
      ETCS_Track_Packets.P140.Encode
        ((NID_PACKET => 140, Q_DIR => 2, L_PACKET => 0,
          NID_OPERATIONAL => ETCS_Variables.NID_OPERATIONAL_T (Code)),
         W, OK);
      Check (OK, "version train running number: the packet encoded");
      Before := EVC_Received.Message_Count (ETCS_Message.Invalid_Value);
      Give_Radio_Message (1, Message_Bytes (W));
      for K in 1 .. 10 loop
         Stand;
      end loop;
      Invalid :=
        EVC_Received.Message_Count (ETCS_Message.Invalid_Value) > Before;
      Taken := EVC_Mission.TRN_From_RBC;
      Text := (others => ' ');
      Length := (if Taken then EVC_Mission.TRN.Length else 0);
      for I in 1 .. Natural'Min (Length, Text'Length) loop
         Text (Text'First + I - 1) :=
           Character'Val (EVC_Mission.TRN.Chars (I));
      end loop;
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
      EVC_Core.Initialise;
   end TRN_Run;

   --  6.6.3.2.3 [10]: NID_OPERATIONAL of X = 1 (6.5.1.5.34.3) with its F
   --  digits anywhere, shifted to the right; of 3.0 left adjusted only
   --  (7.5.1.92)
   procedure Scenario_Version_TRN_X1 is
      I, T : Boolean;
      D    : String (1 .. 8);
      N    : Natural;
   begin
      TRN_Run (16#11#, 16#FFF1_2345#, I, T, D, N);
      Check (not I and then T and then N = 5 and then D (1 .. 5) = "12345",
             "version train running number X = 1: FFF12345 of an RBC of "
             & "1.1 taken as 12345 (6.6.3.2.3 [10]), got"
             & I'Image & T'Image & N'Image & " " & D);
      TRN_Run (16#11#, 16#12F3_45FF#, I, T, D, N);
      Check (not I and then T and then N = 5 and then D (1 .. 5) = "12345",
             "version train running number X = 1: 12F345FF of an RBC of "
             & "1.1 taken as 12345 (6.6.3.2.3 [10]), got"
             & I'Image & T'Image & N'Image & " " & D);
      TRN_Run (16#11#, 16#1234_5FFF#, I, T, D, N);
      Check (not I and then T and then N = 5 and then D (1 .. 5) = "12345",
             "version train running number X = 1: 12345FFF of an RBC of "
             & "1.1 taken as it is, got"
             & I'Image & T'Image & N'Image & " " & D);
      TRN_Run (16#11#, 16#FFFF_FFFF#, I, T, D, N);
      Check (not I and then not T,
             "version train running number X = 1: FFFFFFFF of an RBC of "
             & "1.1 (Unknown, 6.5.1.5.34.3): the message used, no train "
             & "running number, got" & I'Image & T'Image);
      TRN_Run (16#30#, 16#12F3_45FF#, I, T, D, N);
      Check (I and then not T,
             "version train running number X = 1: 12F345FF of an RBC of "
             & "3.0 refused (7.5.1.92: left adjusted), got"
             & I'Image & T'Image);
   end Scenario_Version_TRN_X1;

   --  A packet 41 of Q_DIR 2 to the level First (M_LEVELTR) then Second
   --  (none when 0), at D metres (0: now)
   function Level_Table (First, Second : ETCS_Variables.M_LEVELTR_T;
                         D             : Natural)
     return ETCS_Track_Packets.P41.Packet_T
   is
      use type ETCS_Variables.M_LEVELTR_T;
      P : ETCS_Track_Packets.P41.Packet_T := Level_Now (First);
   begin
      P.Q_DIR := 2;
      if D > 0 then
         P.D_LEVELTR := ETCS_Variables.D_LEVELTR_T (D);
      end if;
      if Second /= 0 then
         P.N_ITER := 1;
         P.M_LEVELTR_List (1) :=
           (M_LEVELTR => Second, Has_NID_NTC => False, NID_NTC => 0,
            L_ACKLEVELTR => 0);
      end if;
      return P;
   end Level_Table;

   --  6.6.3.2.3 [23]: a telegram of 1.0 with a packet 45 of NID_MN MN at
   --  200 m in the level L; a group of 3.0 at 100 m with an immediate
   --  packet 41 to level 1 before it (Prior_2: level 2 then, 0 none,
   --  -1 no group); in the telegram of 1.0 after the 45 a packet 41 at
   --  2000 m (Own_First, Own_Second; Own_First 0 none). Before the
   --  network before the telegram, N after it
   procedure Network_X1_Run (L         : Level_T;
                             MN        : ETCS_Variables.NID_MN_T;
                             Prior_2   : Integer;
                             Own_First : ETCS_Variables.M_LEVELTR_T;
                             Own_Second : ETCS_Variables.M_LEVELTR_T;
                             Before    : out R.Network_T;
                             N         : out R.Network_T)
   is
      use type ETCS_Variables.M_LEVELTR_T;
      W  : Writer_T;
      OK : Boolean := True;
      G  : Boolean := True;
      P  : ETCS_Track_Packets.P45_V1_0.Packet_T;
   begin
      EVC_Config.Set_Radio_For_Test
        ((Sessions => 1, Engine_Id => 76_000, others => <>));
      Start_X;
      EVC_Core.Set_Mode_For_Test (M_SR, L);
      Stand_X (50);
      if Prior_2 >= 0 then
         Add_Version_Group (10, 100, 16#30#);
         Carry (Track_N, 0,
                Level_Table (2, ETCS_Variables.M_LEVELTR_T (Prior_2), 0));
      end if;
      Run_X (6_000);
      Before := R.Network;
      Add_Version_Group (20, 200, 16#10#);
      P.Q_DIR := 2;
      P.NID_MN := MN;
      ETCS_Track_Packets.P45_V1_0.Encode (P, W, G);
      OK := G;
      if Own_First /= 0 then
         ETCS_Track_Packets.P41.Encode
           (Level_Table (Own_First, Own_Second, 2_000), W, G);
         OK := OK and then G;
      end if;
      Finish_Carry (Track_N, 0, W, OK);
      Add_Version_Group (30, 300, 16#10#);
      Run_X (25_000);
      N := R.Network;
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
      EVC_Core.Initialise;
   end Network_X1_Run;

   --  The same by a message 24 of an RBC of 1.1 (the session of Open_With,
   --  level 2, SR); its packet 41 at 2000 m to Own_First (none when 0)
   procedure Network_X1_Radio_Run (Own_First : ETCS_Variables.M_LEVELTR_T;
                                   Before    : out R.Network_T;
                                   N         : out R.Network_T)
   is
      use type ETCS_Variables.M_LEVELTR_T;
      W      : Writer_T;
      Values : ETCS_Message.Value_Array := (others => 0);
      OK     : Boolean;
      P      : ETCS_Track_Packets.P45_V1_0.Packet_T;
   begin
      Open_With (16#11#);
      EVC_Core.Set_Mode_For_Test (M_SR, L2);
      Stand;
      Before := R.Network;
      Values (3) := Now_T;
      Start_Message (W, MCat.Track_M24, Values);
      P.Q_DIR := 2;
      P.NID_MN := 16#90_1999#;
      ETCS_Track_Packets.P45_V1_0.Encode (P, W, OK);
      Check (OK, "version network X = 1: the packet encoded");
      if Own_First /= 0 then
         ETCS_Track_Packets.P41.Encode (Level_Table (Own_First, 0, 2_000),
                                        W, OK);
      end if;
      Give_Radio_Message (1, Message_Bytes (W));
      for K in 1 .. 10 loop
         Stand;
      end loop;
      N := R.Network;
      EVC_Config.Set_Radio_For_Test (EVC_Config.Default_Radio);
      EVC_Core.Initialise;
   end Network_X1_Radio_Run;

   --  6.6.3.2.3 [23]: Q_NETWORKTYPE of a packet 45 of X = 1 from NID_MN
   --  and the applicable table of priority (the user's decision of
   --  2026-11-22: a table brought by the same message is the applicable
   --  one) or, without a table, the operated level
   procedure Scenario_Version_Network_X1 is
      use type EVC_Config.Network_Type_T;
      use type ETCS_Variables.NID_MN_T;
      B, N : R.Network_T;

      function Kept (B, N : R.Network_T) return Boolean is
        (N.Type_Known and then N.NID_MN = B.NID_MN);
   begin
      Network_X1_Run (L1, 16#90_1999#, -1, 0, 0, B, N);
      Check (Kept (B, N) and then N.Net_Type = EVC_Config.FRMCS,
             "version network X = 1: 901999 in level 1 without a table: "
             & "Q_NETWORKTYPE 0 (6.6.3.2.3 [23]), got " & N.Type_Known'Image
             & N.Net_Type'Image & N.NID_MN'Image);
      Network_X1_Run (L2, 16#90_1999#, -1, 0, 0, B, N);
      Check (Kept (B, N) and then N.Net_Type = EVC_Config.FRMCS_GSMR,
             "version network X = 1: 901999 in level 2 without a table: "
             & "Q_NETWORKTYPE 1, the stored GSM-R network (6.6.3.2.3 [23]), "
             & "got " & N.Type_Known'Image & N.Net_Type'Image
             & N.NID_MN'Image);
      Network_X1_Run (L1, 16#123456#, -1, 0, 0, B, N);
      Check (N.Type_Known and then N.Net_Type = EVC_Config.GSMR
             and then N.NID_MN = 16#123456#,
             "version network X = 1: another NID_MN: Q_NETWORKTYPE 2 with "
             & "it (6.6.3.2.3 [23]), got " & N.Type_Known'Image
             & N.Net_Type'Image & N.NID_MN'Image);
      Network_X1_Run (L1, 16#90_1999#, 3, 0, 0, B, N);
      Check (Kept (B, N) and then N.Net_Type = EVC_Config.FRMCS_GSMR,
             "version network X = 1: 901999, the applicable table "
             & "includes level 2: Q_NETWORKTYPE 1 (6.6.3.2.3 [23]), got "
             & N.Type_Known'Image & N.Net_Type'Image & N.NID_MN'Image);
      Network_X1_Run (L1, 16#90_1999#, 0, 0, 0, B, N);
      Check (Kept (B, N) and then N.Net_Type = EVC_Config.FRMCS,
             "version network X = 1: 901999, the applicable table "
             & "without level 2: Q_NETWORKTYPE 0 (6.6.3.2.3 [23]), got "
             & N.Type_Known'Image & N.Net_Type'Image & N.NID_MN'Image);
      Network_X1_Run (L1, 16#90_1999#, 0, 3, 2, B, N);
      Check (Kept (B, N) and then N.Net_Type = EVC_Config.FRMCS_GSMR,
             "version network X = 1: 901999 with a packet 41 in the same "
             & "telegram whose table adds level 2: the new table decides, "
             & "Q_NETWORKTYPE 1 (6.6.3.2.3 [23]), got " & N.Type_Known'Image
             & N.Net_Type'Image & N.NID_MN'Image);
      Network_X1_Run (L2, 16#90_1999#, -1, 2, 0, B, N);
      Check (Kept (B, N) and then N.Net_Type = EVC_Config.FRMCS,
             "version network X = 1: 901999 in level 2 with a packet 41 in "
             & "the same telegram whose table drops level 2: Q_NETWORKTYPE "
             & "0 (6.6.3.2.3 [23]), got " & N.Type_Known'Image
             & N.Net_Type'Image & N.NID_MN'Image);
      Network_X1_Radio_Run (0, B, N);
      Check (Kept (B, N) and then N.Net_Type = EVC_Config.FRMCS_GSMR,
             "version network X = 1: 901999 from an RBC of 1.1 in level 2: "
             & "Q_NETWORKTYPE 1, the stored GSM-R network (6.6.3.2.3 [23]), "
             & "got " & N.Type_Known'Image & N.Net_Type'Image
             & N.NID_MN'Image);
      Network_X1_Radio_Run (2, B, N);
      Check (Kept (B, N) and then N.Net_Type = EVC_Config.FRMCS,
             "version network X = 1: 901999 from an RBC of 1.1 with a "
             & "packet 41 to level 1 alone in the message: Q_NETWORKTYPE 0 "
             & "(6.6.3.2.3 [23]), got " & N.Type_Known'Image
             & N.Net_Type'Image & N.NID_MN'Image);
   end Scenario_Version_Network_X1;

end EVC_Test_Version;
