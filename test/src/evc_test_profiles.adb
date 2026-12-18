with EVC_Test_Support;  use EVC_Test_Support;
with DMI_Protocol;
with ETCS_Track_Packets.P12;
with ETCS_Track_Packets.P136;
with ETCS_Track_Packets.P141;
with ETCS_Track_Packets.P39;
with ETCS_Track_Packets.P3;
with ETCS_Track_Packets.P49;
with ETCS_Track_Packets.P51;
with ETCS_Track_Packets.P65;
with ETCS_Track_Packets.P66;
with ETCS_Track_Packets.P67;
with ETCS_Track_Packets.P21;
with ETCS_Track_Packets.P27;
with ETCS_Track_Packets.P68;
with ETCS_Track_Packets.P70;
with ETCS_Track_Packets.P71;
with ETCS_Track_Packets.P74;
with ETCS_Track_Packets.P80;
with ETCS_Track_Packets.P88;
with ETCS_Track_Packets.P40;
with ETCS_Track_Packets.P41;
with EVC_Odometry;
with ETCS_Track_Packets.P52;
with ETCS_Track_Packets.P69;
with ETCS_Variables;
with EVC_Braking;
with EVC_Core;
with EVC_Curves;
with EVC_DMI_Port;
with EVC_Distances;
with EVC_Fixed;
with EVC_Linking;
with EVC_Modes;
with EVC_Movement_Authority;
with EVC_National_Values;
with EVC_Origins;
with EVC_Profile;
with EVC_Ports;
with EVC_Position;
with EVC_Procedures;
with EVC_Profiles;
with EVC_SDM;
with EVC_Stored_Information;
with EVC_Supervision_Input;
with EVC_Text_Messages;
with EVC_Track_Conditions;
with EVC_Track_Description;
with EVC_Levels;
with EVC_Test_Authority;
with EVC_Test_Levels;
with EVC_Train_Data;
with ETCS_Message;
with ETCS_Message_Catalogue;
with EVC_Bytes;
with EVC_Radio;
with Interfaces;

package body EVC_Test_Profiles is

   package T65 renames ETCS_Track_Packets.P65;
   package Pos renames EVC_Position;
   package SI renames EVC_Stored_Information;
   package TD renames EVC_Track_Description;
   package MAu renames EVC_Movement_Authority;
   package TCo renames EVC_Track_Conditions;
   package NVa renames EVC_National_Values;
   package Prof renames EVC_Profiles;
   package SIn renames EVC_Supervision_Input;
   package T3 renames ETCS_Track_Packets.P3;
   package T12 renames ETCS_Track_Packets.P12;
   package T39 renames ETCS_Track_Packets.P39;
   package T51 renames ETCS_Track_Packets.P51;
   package T66 renames ETCS_Track_Packets.P66;
   package T67 renames ETCS_Track_Packets.P67;
   package T68 renames ETCS_Track_Packets.P68;
   package T21 renames ETCS_Track_Packets.P21;
   package T27 renames ETCS_Track_Packets.P27;
   package T70 renames ETCS_Track_Packets.P70;
   package T71 renames ETCS_Track_Packets.P71;
   package T80 renames ETCS_Track_Packets.P80;
   package T88 renames ETCS_Track_Packets.P88;
   package T40 renames ETCS_Track_Packets.P40;
   package T52 renames ETCS_Track_Packets.P52;
   package T69 renames ETCS_Track_Packets.P69;
   package T141 renames ETCS_Track_Packets.P141;

   use type EVC_Distances.Cm_T;
   use type EVC_Distances.Sense_T;
   use type T65.Packet_T;
   use type ETCS_Variables.NID_C_T;
   use type SIn.Release_Speed_Kind_T;
   use type SIn.National_Values_T;
   use type SIn.Kv_Step_T;
   use type SIn.Kr_Step_T;
   use type SIn.Brake_Inhibition_T;
   use type SIn.Redadh_Use_T;
   use type SIn.Onboard_Config_T;
   use type ETCS_Variables.M_MAMODE_T;
   use EVC_Modes;
   use EVC_Ports;
   use Interfaces;

   ---------------------------------------------------------------------
   --  Scenarios
   ---------------------------------------------------------------------

   --  The frames the on-board adds for E3 repeat DMI_Protocol
   pragma Warnings (Off, "condition is always*");
   procedure Scenario_E3_Protocol is
      use DMI_Protocol;
      P : EVC_DMI_Port.Planning_T;
      F : EVC_DMI_Port.Frame_Buffer_T;
      L : Natural;
      C : EVC_DMI_Port.Track_Cond_List_T := (others => (0, 0));
   begin
      Check (Unsigned_8 (MSG_TRACK_COND) = EVC_DMI_Port.MSG_TRACK_COND
             and then Unsigned_8 (MSG_PLANNING) = EVC_DMI_Port.MSG_PLANNING
             and then Track_Cond_Entry_Length = 2
             and then Planning_Gradient_Entry_Length = 3
             and then Planning_Speed_Entry_Length = 4
             and then Planning_Order_Entry_Length = 3,
             "E3: MSG_TRACK_COND and MSG_PLANNING equal DMI_Protocol");
      P.MA_Dist := 1234;
      P.Ceiling := 160;
      P.Gradient_Count := 2;
      P.Gradients (1) := (0, 5);
      P.Gradients (2) := (300, -8);
      P.Speed_Count := 1;
      P.Speeds (1) := (1234, 0);
      P.Order_Count := 1;
      P.Orders (1) := (2, 700);
      EVC_DMI_Port.Planning_Frame (P, F, L);
      Check (L = 5 + 8 + 1 + 6 + 1 + 4 + 1 + 3
             and then F (1) = EVC_DMI_Port.MSG_PLANNING
             and then Natural (F (2)) = L - 5
             and then F (6) = 16#D2# and then F (7) = 16#04#     -- 1234
             and then F (8) = 16#FF# and then F (9) = 16#FF#     -- none
             and then F (12) = 160
             and then F (14) = 2
             and then F (15) = 0 and then F (17) = 5
             and then F (18) = 16#2C# and then F (19) = 1        -- 300
             and then F (20) = 248                               -- -8
             and then F (21) = 1
             and then F (26) = 1 and then F (27) = 2
             and then F (28) = 16#BC# and then F (29) = 2,       -- 700
             "E3: MSG_PLANNING laid out as DMI_Protocol says");
      C (1) := (7, 3);
      C (2) := (9, 38);
      EVC_DMI_Port.Track_Cond_Frame (2, C, F, L);
      Check (L = 10 and then F (1) = EVC_DMI_Port.MSG_TRACK_COND
             and then F (2) = 5 and then F (6) = 2
             and then F (7) = 7 and then F (8) = 3
             and then F (9) = 9 and then F (10) = 38,
             "E3: MSG_TRACK_COND laid out as DMI_Protocol says");
   end Scenario_E3_Protocol;
   pragma Warnings (On, "condition is always*");

   --  3.11.3.2.3, 3.11.3.2.6: the SSP category of the train
   procedure Scenario_SSP_Categories is
      C : constant EVC_Train_Data.Categories_T :=
        EVC_Train_Data.Default_Categories;   -- 130 mm, passenger
      D : TD.Diff_Array := (others => (others => <>));
      Basic : constant ETCS_Variables.V_STATIC_T := 28;   -- 140 km/h
   begin
      Check (TD.Train_Speed (Basic, 0, D, C) = 3_888,
             "SSP category: the basic SSP without specific ones");
      D (1) := (Q_DIFF => 0, NC => 2, V_DIFF => 30);
      Check (TD.Train_Speed (Basic, 1, D, C) = 4_166,
             "SSP category: the cant deficiency of the train (a)");
      D (1) := (Q_DIFF => 0, NC => 0, V_DIFF => 24);
      D (2) := (Q_DIFF => 0, NC => 1, V_DIFF => 26);
      D (3) := (Q_DIFF => 0, NC => 5, V_DIFF => 32);
      Check (TD.Train_Speed (Basic, 3, D, C) = 3_611,
             "SSP category: the highest cant deficiency below (b)");
      D (1) := (Q_DIFF => 0, NC => 5, V_DIFF => 32);
      Check (TD.Train_Speed (Basic, 1, D, C) = 3_888,
             "SSP category: only higher ones, the basic SSP (c)");
      D (1) := (Q_DIFF => 2, NC => 2, V_DIFF => 20);
      Check (TD.Train_Speed (Basic, 1, D, C) = 2_777,
             "SSP category: an other specific category of the train that "
             & "does not replace, the lowest (3.11.3.2.6)");
      D (1) := (Q_DIFF => 1, NC => 2, V_DIFF => 32);
      Check (TD.Train_Speed (Basic, 1, D, C) = 4_444,
             "SSP category: an other specific category that replaces");
      D (1) := (Q_DIFF => 1, NC => 0, V_DIFF => 10);
      Check (TD.Train_Speed (Basic, 1, D, C) = 3_888,
             "SSP category: other categories of other trains ignored "
             & "(3.11.3.2.5)");
   end Scenario_SSP_Categories;

   --  3.11.3, 3.11.12, 3.6.4.2.3: the SSP and the gradients of a group
   --  as offsets from its location reference, in the frame; the MRSP
   --  with the train length delay (3.11.3.1.3), the gradient profile
   procedure Scenario_SSP_Gradients is
      S : Prof.Store_T := TD.SSP;
   begin
      Start_X;
      Add_Group (Group (10, 100));
      Carry (1, 0, SSP ((1 => (0, 100, True), 2 => (1000, 80, True),
                         3 => (500, 120, False))));
      Carry (1, 1, Grad ((1 => (0, 5), 2 => (2000, -3))));
      Run_X (15_000);
      S := TD.SSP;
      Check (SI.Messages = 1 and then S.Count = 3
             and then TD.Gradients.Count = 2,
             "SSP: three elements and two gradients stored");
      Check (Est (S.List (1).Start) = 10_000
             and then Est (S.List (2).Start) = 110_000
             and then Est (S.List (3).Start) = 160_000
             and then S.List (3).Open
             and then Min_X (S.List (2).Start) = 110_000
             and then Max_X (S.List (2).Start) = 110_000,
             "SSP: the element starts at the offsets from the location "
             & "reference in the frame (3.6.4.2.3), items equal");
      Check (MRSP_Is ((0, 10_000, 110_000, 180_000),
                      (4_444, 2_777, 2_222, 3_333)),
             "MRSP: V_MAXTRAIN, then the SSP, 80 km/h up to its end plus "
             & "the train length (3.11.3.1.3, 3.13.7)");
      Check (SI.Current.Gradients.Count = 3
             and then SI.Current.Gradients.Segments (2).Start = 10_000
             and then SI.Current.Gradients.Segments (2).Gradient = 5
             and then SI.Current.Gradients.Segments (3).Start = 210_000
             and then SI.Current.Gradients.Segments (3).Gradient = -3,
             "gradients: the profile in the frame (3.11.12)");
      --  phase E4: Supervise is the mode's (FS, valid Train Data), the
      --  MA is not there
      Check (not SI.Current.MA.Present and then SI.Current.Supervise
             and then Plan_Frames = 0,
             "no MA: no MA supervised, no planning");
      Check (SI_Seen (SI.Info_SSP, SI.Change_Stored) = 1
             and then SI_Seen (SI.Info_Gradients, SI.Change_Stored) = 1,
             "JRU: SSP and gradients stored");
      Check (MRSP_Below_Sources,
             "MRSP: sorted, never above a source (proved; checked)");
      Check (SI.Current.Train.Position_Valid
             and then SI.Current.Train.Ahead = EVC_Distances.Plus
             and then Integer_64 (SI.Current.Train.Est_Front) = 15_300,
             "snapshot: the train, the estimated front end in the frame");
   end Scenario_SSP_Gradients;

   --  3.6.3.2.2 e): an SSP value whose distance to the next value is 0 is
   --  still taken into account: 40 km/h for the rear end (Q_FRONT 0) at
   --  1000 m, then 120 km/h from the same point, keeps 40 km/h over the
   --  train length (200 m) after it
   procedure Scenario_SSP_Zero_Length is
      S : Prof.Store_T := TD.SSP;
   begin
      Start_X;
      Add_Group (Group (10, 100));
      Carry (1, 0, SSP ((1 => (0, 100, False), 2 => (1000, 40, True),
                         3 => (0, 120, False))));
      Carry (1, 1, Grad ((1 => (0, 0))));
      Run_X (15_000);
      S := TD.SSP;
      Check (S.Count = 3 and then Est (S.List (2).Start) = 110_000
             and then Est (S.List (2).Finish) = 110_000
             and then S.List (2).Delay_Length and then S.List (3).Open,
             "SSP: the element of length 0 stored (3.6.3.2.2 e)");
      Check (MRSP_Is ((0, 10_000, 110_000, 130_000),
                      (4_444, 2_777, 1_111, 3_333)),
             "MRSP: the 40 km/h of length 0 kept over the train length "
             & "(3.6.3.2.2 e, 3.11.3.1.3)");
      --  the same element for the front end (Q_FRONT 1): a restriction at
      --  the point of 1000 m, one centimetre long in the MRSP, the start
      --  of an MRSP element lower than V_MRSP and so a target (3.13.8.2.1
      --  a): the train passes the point at 40 km/h
      Start_X;
      Add_Group (Group (10, 100));
      Carry (1, 0, SSP ((1 => (0, 100, False), 2 => (1000, 40, False),
                         3 => (0, 120, False))));
      Carry (1, 0, Grad ((1 => (0, 0))));
      Carry (1, 1, MA_Of ((1 => 3000)));
      Run_X (15_000);
      Check (MRSP_Is ((0, 10_000, 110_000, 110_001),
                      (3_333, 2_777, 1_111, 3_333)),
             "MRSP: the 40 km/h of length 0 for the front end kept at its "
             & "point (3.6.3.2.2 e)");
      --  at 72 km/h towards the point: target speed monitoring for 40 km/h
      Speed_Cms := 2_000;
      Run_X (95_000);
      Speed_Cms := 1_000;
      Check (Res.Active and then SDM."=" (Res.Monitoring, SDM.TSM)
             and then Natural (Res.V_Target) = 1_111
             and then Integer_64 (Res.Shown_At.Target_X) = 110_000,
             "supervision: the point of 40 km/h is the target (3.13.8.2.1 "
             & "a), got V_Target" & Res.V_Target'Image & " at"
             & Res.Shown_At.Target_X'Image);
   end Scenario_SSP_Zero_Length;

   --  3.6.3.2.2 e), 3.13.4.2.1: a gradient value whose distance to the
   --  next value is 0 is still taken into account: from the group 10 at
   --  100 m 0 per mille, -20 per mille at 1100 m over no distance, then 0
   --  again. The lowest gradient under the train (200 m) is -20 while the
   --  train covers the point, its front end from 1100 m to 1300 m, and an
   --  emergency brake deceleration curve to 1300 m is lower there than
   --  over the same profile without the point
   procedure Scenario_Gradient_Zero_Length is
      P     : EVC_Profile.Profile_T;
      Model : EVC_Braking.Model_T;

      function Grad_At (X : EVC_Fixed.Num) return Integer is
        (Integer (P.Points (EVC_Profile.Segment_Of (P, X)).Gradient));

      function EBD_At (X : EVC_Fixed.Num) return Natural is
        (Natural (EVC_Curves.Speed_At
           (Model, P, (Kind => EVC_Curves.EBD, Anchor => 130_000,
                       others => <>), X)));

      procedure Lay (Point : Boolean) is
      begin
         Start_X;
         Add_Group (Group (10, 100));
         Carry (1, 0, SSP ((1 => (0, 100, False))));
         if Point then
            Carry (1, 0, Grad ((1 => (0, 0), 2 => (1000, -20),
                                3 => (0, 0))));
         else
            Carry (1, 0, Grad ((1 => (0, 0))));
         end if;
         Carry (1, 1, MA_Of ((1 => 3000)));
         Run_X (15_000);
         EVC_Braking.Build (SI.Current, (others => True), False, Model);
         EVC_Profile.Build (SI.Current, Model, -50_000, P);
      end Lay;

      Without, With_Point : Natural;
   begin
      Lay (Point => False);
      Without := EBD_At (125_000);
      Lay (Point => True);
      With_Point := EBD_At (125_000);
      Check (TD.Gradients.Count = 3
             and then Grad_At (105_000) = 0
             and then Grad_At (110_000) = -20
             and then Grad_At (125_000) = -20
             and then Grad_At (131_000) = 0,
             "gradients: the -20 per mille of length 0 kept under the train "
             & "while it covers the point (3.6.3.2.2 e), 3.13.4.2.1), got"
             & TD.Gradients.Count'Image & Grad_At (105_000)'Image
             & Grad_At (110_000)'Image & Grad_At (125_000)'Image
             & Grad_At (131_000)'Image);
      Check (With_Point < Without,
             "gradients: the EBD over the point lower than without it, got"
             & With_Point'Image & Without'Image);
   end Scenario_Gradient_Zero_Length;

   --  3.7.3.1 a): a new SSP replaces the stored one from its start; the
   --  relocation by travelled distance (3.6.4.2.5 c, no linking) widens
   --  the min and max items of the older one
   procedure Scenario_SSP_Replacement is
      S : Prof.Store_T := TD.SSP;
   begin
      Start_X;
      Add_Group (Group (10, 100));
      Add_Group (Group (20, 600));
      Carry (1, 0, SSP ((1 => (0, 100, True), 2 => (1000, 80, True),
                         3 => (500, 120, False))));
      Carry (2, 0, SSP ((1 => (200, 60, False))));
      Run_X (65_000);
      S := TD.SSP;
      Check (SI.Messages = 2 and then S.Count = 2
             and then Est (S.List (1).Finish) = 80_000
             and then not S.List (1).Open
             and then Est (S.List (2).Start) = 80_000 and then S.List (2).Open,
             "SSP replaced from the start of the new one (3.7.3.1 a)");
      Check (Max_X (S.List (1).Start) < Est (S.List (1).Start)
             and then Min_X (S.List (1).Start) > Est (S.List (1).Start)
             and then Max_X (S.List (2).Start) = Est (S.List (2).Start),
             "SSP: relocated by the travelled distance, the max and min "
             & "items of the older one apart (3.6.4.2.5 c)");
      Check (SI.Current.MRSP.Count = 3
             and then Integer_64 (SI.Current.MRSP.Segments (2).Start)
                        = Max_X (S.List (1).Start)
             and then SI.Current.MRSP.Segments (2).Speed = 2_777
             and then SI.Current.MRSP.Segments (3).Start = 80_000
             and then SI.Current.MRSP.Segments (3).Speed = 1_666,
             "MRSP: the older SSP from its max item, the new one from its "
             & "start");
      Check (MRSP_Below_Sources, "MRSP below its sources after relocation");
   end Scenario_SSP_Replacement;

   --  3.11.5: TSRs by identity, non revocable ones, revocation without
   --  train length delay, deletion with the orientation (3.11.5.10)
   procedure Scenario_TSR is
      function TSR_At (Id : Natural; D_M, L_M, Kmh : Natural;
                       Delay_L : Boolean) return T65.Packet_T
      is
         P : T65.Packet_T;
      begin
         P.Q_DIR := 1;
         P.Q_SCALE := 1;
         P.NID_TSR := ETCS_Variables.NID_TSR_T (Id);
         P.D_TSR := ETCS_Variables.D_TSR_T (D_M);
         P.L_TSR := ETCS_Variables.L_TSR_T (L_M);
         P.Q_FRONT := (if Delay_L then 0 else 1);
         P.V_TSR := ETCS_Variables.V_TSR_T (Kmh / 5);
         return P;
      end TSR_At;
      Revoke : T66.Packet_T;
   begin
      Start_X;
      Add_Group (Group (10, 100));
      Add_Group (Group (20, 200));
      Add_Group (Group (30, 300));
      Add_Group (Group (40, 350));
      Carry (1, 0, SSP ((1 => (0, 160, False))));
      Carry (1, 0, TSR_At (5, 300, 100, 40, True));
      Carry (1, 1, TSR_At (255, 600, 50, 60, False));
      Carry (1, 1, TSR_At (255, 700, 20, 30, False));
      Run_X (15_000);
      Check (TD.TSR.Count = 3, "TSR: three stored");
      Check (SI.Current.MRSP.Segments (2).Start = 40_000
             and then SI.Current.MRSP.Segments (2).Speed = 1_111
             and then SI.Current.MRSP.Segments (3).Start = 70_000
             and then SI.Current.MRSP.Segments (3).Speed = 1_666
             and then SI.Current.MRSP.Segments (4).Start = 75_000
             and then SI.Current.MRSP.Segments (5).Start = 80_000
             and then SI.Current.MRSP.Segments (5).Speed = 833
             and then SI.Current.MRSP.Segments (6).Start = 82_000,
             "TSR: in the MRSP, the delayed one to its end plus the train "
             & "length (3.11.5.3)");
      Check (not SI.Current.MRSP.TSR (1) and then SI.Current.MRSP.TSR (2)
             and then SI.Current.MRSP.TSR (3)
             and then not SI.Current.MRSP.TSR (4)
             and then SI.Current.MRSP.TSR (5)
             and then not SI.Current.MRSP.TSR (6),
             "TSR: the MRSP segments due to a TSR flagged for the default "
             & "gradient of the supervision (3.13.4.1.3 a)");
      --  the same identity again, elsewhere (3.11.5.9)
      Revoke.Q_DIR := 1;
      Revoke.NID_TSR := 5;
      Carry (2, 0, TSR_At (5, 50, 20, 70, False));
      Carry (3, 0, Revoke);
      Revoke.NID_TSR := 255;
      Carry (4, 0, Revoke);
      Run_X (25_000);
      Check (TD.TSR.Count = 3 and then Est (TD.TSR.List (3).Start) = 25_000
             and then TD.TSR.List (3).Id = 5,
             "TSR: the one of the same identity replaced (3.11.5.9)");
      Run_X (32_000);
      Check (TD.TSR.Count = 2
             and then SI_Seen (SI.Info_TSR, SI.Change_Deleted) = 1
             and then SI_Detail (SI.Info_TSR, SI.Change_Deleted) = 5,
             "TSR: revoked at once by its identity (3.11.5.5)");
      Run_X (37_000);
      Check (TD.TSR.Count = 2,
             "TSR: a non revocable one is not revoked (3.11.5.8, 7.5.1.99)");
      Check (MRSP_Below_Sources, "MRSP below its sources with TSRs");
      --  the orientation changes: every TSR goes (3.11.5.10)
      Input (TIU, (1, 0));
      Input (TIU, (2, 1));
      Stand;
      Collect_E3;
      Check (TD.TSR.Count = 0
             and then SI_Seen (SI.Info_TSR, SI.Change_Orientation) = 1,
             "TSR: deleted when the orientation changes (3.11.5.10)");
   end Scenario_TSR;

   --  3.8.3, 3.8.4.5, 3.7.2.3: an MA of level 1 accepted when the SSP
   --  and the gradients cover it, its EOA, SvL and release speed in the
   --  frame; the planning to the DMI
   procedure Scenario_MA is
      M : T12.Packet_T := MA_Of ((300, 400));
   begin
      Start_X;
      Add_Group (Group (10, 100));
      Add_Group (Group (20, 200));
      --  no gradient: the MA is not accepted (3.7.2.3)
      Carry (1, 0, SSP ((1 => (0, 100, True))));
      Carry (1, 1, M);
      M.Q_DANGERPOINT := 1;
      M.Has_D_DP := True;
      M.D_DP := 50;
      M.V_RELEASEDP := 8;
      M.Q_OVERLAP := 1;
      M.Has_D_STARTOL := True;
      M.D_STARTOL := 150;
      M.T_OL := 30;
      M.D_OL := 100;
      M.V_RELEASEOL := 6;
      Carry (2, 0, SSP ((1 => (0, 100, True))));
      Carry (2, 0, Grad ((1 => (0, 0))));
      Carry (2, 1, M);
      Run_X (11_000);
      Check (not SI.Current.MA.Present
             and then SI_Seen (SI.Info_MA, SI.Change_Rejected) = 1
             and then SI_Seen (SI.Info_Signalling_Speed, SI.Change_Stored)
                        = 1,
             "MA: not accepted, the gradients do not cover it (3.7.2.3); "
             & "its V_MAIN is (3.11.6.2)");
      Run_X (21_000);
      Check (SI.Current.MA.Present and then SI.Current.Supervise
             and then SI.Current.MA.EOA = 90_000
             and then SI.Current.MA.SvL = 100_000
             and then SI.Current.MA.LOA_Speed = 0
             and then SI.Current.MA.Release_Speed.Kind = SIn.Fixed
             and then SI.Current.MA.Release_Speed.Speed = 833,
             "MA: EOA at the end of the End Section, SvL the end of the "
             & "overlap with its release speed (3.8.4.5.1 a)");
      Check (MAu.MA.Count = 2 and then MAu.V_Main = 3_333,
             "MA: two sections, V_MAIN 120 km/h");
      Check (SI.Current.MRSP.Count = 2
             and then SI.Current.MRSP.Segments (1).Speed = 3_333
             and then SI.Current.MRSP.Segments (2).Speed = 2_777,
             "MRSP: the signalling related speed restriction from its "
             & "reception, under V_MAXTRAIN (3.11.6.2, 3.11.8)");
      Check (Plan_Frames > 0 and then Plan_U16 (0) = (90_000 - 21_300) / 100
             and then Plan_U16 (2) = 16#FFFF#
             and then Plan_U16 (6) = 100
             and then Natural (Plan_Payload (9)) = 1      -- gradients
             and then Plan_U16 (9) = 0
             and then Natural (Plan_Payload (12)) = 0
             and then Natural (Plan_Payload (13)) = 1     -- speeds: the EOA
             and then Plan_U16 (13) = 687
             and then Plan_U16 (15) = 0
             and then Natural (Plan_Payload (18)) = 0,    -- orders
             "planning: the EOA, the ceiling speed, the gradient, the EOA "
             & "as a zero target (DMI 8.3)");
      Check_Golden ("profiles_ma_planning");
      Check (MRSP_Below_Sources, "MRSP below its sources with an MA");
   end Scenario_MA;

   --  3.8.4.2: a section time-out withdraws the EOA to the entry of the
   --  section, the national release speed applies, the information
   --  beyond is deleted (A.3.4.1.3 [1])
   procedure Scenario_Section_Timer is
      M : T12.Packet_T := MA_Of ((300, 400));
   begin
      Start_X;
      Add_Group (Group (10, 100));
      Carry (1, 0, SSP ((1 => (0, 100, False))));
      Carry (1, 0, Grad ((1 => (0, 0))));
      M.L_ENDSECTION := 400;
      M.Q_SECTIONTIMER := 1;
      M.Has_T_SECTIONTIMER := True;
      M.T_SECTIONTIMER := 20;
      M.D_SECTIONTIMERSTOPLOC := 50;
      Carry (1, 1, M);
      Run_X (15_000);
      Check (SI.Current.MA.EOA = 80_000
             and then SI.Current.MA.Release_Speed.Kind = SIn.None,
             "section timer: the MA, no release speed at the end of the "
             & "End Section (3.13.9.4.4)");
      Stand_X (19_000);
      Check (SI.Current.MA.EOA = 80_000, "section timer: running");
      Stand_X (2_000);
      Check (SI.Current.MA.EOA = 40_000 and then SI.Current.MA.SvL = 40_000
             and then SI.Current.MA.Release_Speed.Kind = SIn.Fixed
             and then SI.Current.MA.Release_Speed.Speed = 1_111
             and then SI_Seen (SI.Info_MA, SI.Change_Section) = 1
             and then SI_Detail (SI.Info_MA, SI.Change_Section) = 2,
             "section timer over: EOA and SvL at the entry of the section, "
             & "the national release speed (3.8.4.2.2)");
      Check (TD.SSP.Count = 1 and then not TD.SSP.List (1).Open
             and then Est (TD.SSP.List (1).Finish) = 40_000,
             "section timer over: the SSP deleted beyond the new SvL "
             & "(A.3.4.1.3 [1])");
   end Scenario_Section_Timer;

   --  3.8.4.2.3: a section timer stops when the min safe front end
   --  passes its stop location
   procedure Scenario_Section_Timer_Stopped is
      M : T12.Packet_T := MA_Of ((300, 400));
   begin
      Start_X;
      Add_Group (Group (10, 100));
      Carry (1, 0, SSP ((1 => (0, 100, False))));
      Carry (1, 0, Grad ((1 => (0, 0))));
      M.L_SECTION_List (1).Q_SECTIONTIMER := 1;
      M.L_SECTION_List (1).Has_T_SECTIONTIMER := True;
      M.L_SECTION_List (1).T_SECTIONTIMER := 10;
      M.L_SECTION_List (1).D_SECTIONTIMERSTOPLOC := 100;
      Carry (1, 1, M);
      Run_X (25_000);
      Check (MAu.MA.Sections (1).Stopped,
             "section timer stopped by the min safe front end (3.8.4.2.3)");
      Stand_X (15_000);
      Check (SI.Current.MA.EOA = 80_000
             and then SI_Seen (SI.Info_MA, SI.Change_Section) = 0,
             "section timer stopped: no time-out");
      --  back in rear of the stop location, then standstill
      Run_X (17_000);
      Check (SI.Current.MA.EOA = 80_000,
             "section timer: moving back, nothing before the standstill");
      Stand;
      Collect_E3;
      Check (SI.Current.MA.EOA = 10_000
             and then SI_Seen (SI.Info_MA, SI.Change_Section) = 1
             and then SI_Detail (SI.Info_MA, SI.Change_Section) = 1,
             "section timer: back in rear of its stop location at "
             & "standstill, timed out (3.8.4.2.4)");
   end Scenario_Section_Timer_Stopped;

   --  3.8.4.4: the overlap timer starts with the max safe front end at
   --  its start location; a standstill after it (3.8.4.4.3) deletes the
   --  overlap: the SvL is the danger point with its release speed
   procedure Scenario_Overlap_Timer is
      M : T12.Packet_T := MA_Of ((700, 100));
   begin
      Start_X;
      Add_Group (Group (10, 100));
      Carry (1, 0, SSP ((1 => (0, 100, False))));
      Carry (1, 0, Grad ((1 => (0, 0))));
      M.Q_DANGERPOINT := 1;
      M.Has_D_DP := True;
      M.D_DP := 50;
      M.V_RELEASEDP := 126;
      M.Q_OVERLAP := 1;
      M.Has_D_STARTOL := True;
      M.D_STARTOL := 300;
      M.T_OL := 1023;
      M.D_OL := 100;
      M.V_RELEASEOL := 127;
      Carry (1, 1, M);
      Run_X (40_000);
      Check (SI.Current.MA.SvL = 100_000
             and then SI.Current.MA.Release_Speed.Kind = SIn.Fixed
             and then SI.Current.MA.Release_Speed.Speed = 1_111
             and then not MAu.MA.OL_Timer.Running,
             "overlap: the SvL, the national release speed (V_RELEASEOL "
             & "127), the timer not started");
      Run_X (60_000);
      Check (MAu.MA.OL_Timer.Running and then MAu.MA.Has_OL,
             "overlap timer started by the max safe front end (3.8.4.4.1)");
      Stand;
      Collect_E3;
      Check (not MAu.MA.Has_OL
             and then SI.Current.MA.SvL = 95_000
             and then SI.Current.MA.Release_Speed.Kind
                        = SIn.Calculated_On_Board
             and then SI_Seen (SI.Info_MA, SI.Change_Overlap) = 1,
             "overlap deleted at standstill even with an infinite time-out "
             & "(3.8.4.4.3): the danger point is the SvL (3.8.4.5.1 b)");
   end Scenario_Overlap_Timer;

   --  3.8.4.1: the End Section timer, and its time-out withdrawing the
   --  EOA to the train (A.3.4.1.3 [11]) with the deletion beyond the max
   --  safe front end [10]
   procedure Scenario_End_Section_Timer is
      M       : T12.Packet_T := MA_Of ((300, 400));
      Started : Unsigned_64;
   begin
      Start_X;
      Add_Group (Group (10, 100));
      Add_Group (Group (20, 530));
      Carry (1, 0, SSP ((1 => (0, 100, False))));
      Carry (1, 0, Grad ((1 => (0, 0))));
      M.Q_ENDTIMER := 1;
      M.Has_T_ENDTIMER := True;
      M.T_ENDTIMER := 5;
      M.D_ENDTIMERSTARTLOC := 300;
      Carry (1, 1, M);
      --  the same MA again from a group beyond the start location
      M.N_ITER := 0;
      M.L_ENDSECTION := 270;
      Carry (2, 1, M);
      Run_X (45_000);
      Check (not MAu.MA.End_Timer.Running,
             "End Section timer: not started before its start location");
      Run_X (52_000);
      Check (MAu.MA.End_Timer.Running,
             "End Section timer started by the max safe front end "
             & "(3.8.4.1.1)");
      Started := MAu.MA.End_Timer.Started;
      Run_X (55_000);
      Check (SI_Seen (SI.Info_MA, SI.Change_Stored) = 2
             and then MAu.MA.End_Timer.Running
             and then MAu.MA.End_Timer.Started = Started
             and then MAu.MA.Msg = 2,
             "End Section timer: a new MA with its start location passed "
             & "keeps it running (3.8.4.1.4)");
      Stand_X (6_000);
      Check (MAu.MA.Withdrawn
             and then Integer_64 (SI.Current.MA.EOA) = 55_300
             and then SI.Current.MA.SvL
                        = SI.Current.Train.Max_Safe_Front
             and then SI.Current.MA.Release_Speed.Kind = SIn.None
             and then SI_Seen (SI.Info_MA, SI.Change_End) = 1,
             "End Section time-out: EOA at the estimated front end, SvL at "
             & "the max safe front end, no release speed (3.8.4.1.2, "
             & "A.3.4.1.3 [11])");
      Check (TD.SSP.Count = 1 and then not TD.SSP.List (1).Open
             and then Est (TD.SSP.List (1).Finish)
                        = Integer_64 (SI.Current.MA.SvL),
             "End Section time-out: the SSP deleted beyond the max safe "
             & "front end (A.3.4.1.3 [10])");
   end Scenario_End_Section_Timer;

   --  3.8.4.3: the LOA speed timer; 3.8.4.1.3: an End Section timer
   --  start location already passed when the MA is received
   procedure Scenario_LOA_Timer is
      M : T12.Packet_T := MA_Of ((500, 300));
   begin
      Start_X;
      Add_Group (Group (10, 100));
      Carry (1, 0, SSP ((1 => (0, 100, False))));
      Carry (1, 0, Grad ((1 => (0, 0))));
      M.V_EMA := 8;
      M.T_EMA := 5;
      Carry (1, 1, M);
      Run_X (15_000);
      Check (SI.Current.MA.LOA_Speed = 1_111
             and then SI.Current.MA.Release_Speed.Kind = SIn.None
             and then SI.Current.MA.SvL = SI.Current.MA.EOA,
             "LOA: the target speed, no SvL and no release speed "
             & "(3.8.4.5.2, 3.13.9.4.4)");
      Stand_X (6_000);
      Check (SI.Current.MA.LOA_Speed = 0
             and then SI_Seen (SI.Info_MA, SI.Change_LOA) = 1,
             "LOA speed time-out: the LOA becomes an EOA (3.8.4.3.2)");

      Start_X;
      Add_Group (Group (10, 100));
      M := MA_Of ((300, 400));
      M.Q_ENDTIMER := 1;
      M.Has_T_ENDTIMER := True;
      M.T_ENDTIMER := 60;
      M.D_ENDTIMERSTARTLOC := 700;
      Carry (1, 0, SSP ((1 => (0, 100, False))));
      Carry (1, 0, Grad ((1 => (0, 0))));
      Carry (1, 1, M);
      Run_X (15_000);
      --  phase E4: the train is beyond the EOA the time-out withdrew it
      --  to, so it trips (4.6.3 [12]) and the trip deletes the MA (4.10)
      Check ((MAu.MA.Withdrawn or else EVC_Core.Mode = M_TR)
             and then SI_Seen (SI.Info_MA, SI.Change_End) = 1,
             "End Section timer start location passed at reception: over "
             & "at once (3.8.4.1.3); beyond the EOA withdrawn, a trip "
             & "(4.6.3 [12], phase E4)");

      Start_X;
      Add_Group (Group (10, 100));
      M := MA_Of ((300, 400));
      M.Q_OVERLAP := 1;
      M.Has_D_STARTOL := True;
      M.D_STARTOL := 750;
      M.T_OL := 60;
      M.D_OL := 100;
      M.V_RELEASEOL := 4;
      Carry (1, 0, SSP ((1 => (0, 100, False))));
      Carry (1, 0, Grad ((1 => (0, 0))));
      Carry (1, 1, M);
      Run_X (15_000);
      Check (not MAu.MA.Has_OL and then SI.Current.MA.SvL = 80_000
             and then SI_Seen (SI.Info_MA, SI.Change_Overlap) = 1,
             "Overlap timer start location passed at reception: over at "
             & "once, the SvL at the EOA (3.8.4.4.4)");
   end Scenario_LOA_Timer;

   --  3.8.5.1.3, A.3.4.1.3 [1], 3.8.5.1.5: a shortened MA deletes the
   --  information stored before it beyond its SvL, not what came with it
   procedure Scenario_MA_Shortening is
   begin
      Start_X;
      Add_Group (Group (10, 100));
      Add_Group (Group (20, 300));
      Carry (1, 0, SSP ((1 => (0, 100, False))));
      Carry (1, 0, Grad ((1 => (0, 0))));
      Carry (1, 1, MA_Of ((300, 400)));
      Carry (2, 0, Grad ((1 => (0, 2), 2 => (1000, End_Mark))));
      Carry (2, 1, MA_Of ((1 => 200)));
      Run_X (15_000);
      Check (SI.Current.MA.EOA = 80_000, "shortening: the first MA");
      Run_X (31_000);
      Check (SI.Current.MA.EOA = 50_000
             and then SI_Seen (SI.Info_MA, SI.Change_Shortened) = 1,
             "shortening: a closer SvL (3.8.5.1.3)");
      Check (TD.SSP.Count = 1 and then not TD.SSP.List (1).Open
             and then Est (TD.SSP.List (1).Finish) = 50_000,
             "shortening: the SSP stored before deleted beyond the SvL "
             & "(A.3.4.1.3 [1])");
      Check (TD.Gradients.Count = 2
             and then Est (TD.Gradients.List (2).Finish) = 130_000,
             "shortening: the gradients of the same message kept "
             & "(3.8.5.1.5)");
   end Scenario_MA_Shortening;

   --  A.3.4.1.3 [1], situation b) of A.3.4.1.2: a set of national values
   --  not yet applicable, due D metres beyond the group at 100 m, and an
   --  MA to 800 m; the MA shortened to 500 m by the group at 300 m. Due
   --  at 700 m, beyond the new SvL: deleted; due at 400 m, in rear of
   --  it: kept. 3.8.5.1.5: a set due at 600 m (beyond the new SvL) in
   --  the message of the shortened MA itself (the group 20, packet 3
   --  in its first balise) is not information stored before it: kept,
   --  and applied when the train reaches 600 m
   procedure Scenario_NV_Shortening is
      procedure Run (D : Natural; Same : Boolean := False) is
         P : T3.Packet_T;
      begin
         Start_X;
         P.Q_DIR := 2;
         P.Q_SCALE := 1;
         P.D_VALIDNV := ETCS_Variables.D_VALIDNV_T (D);
         P.NID_C := 123;
         Add_Group (Group (10, 100));
         Add_Group (Group (20, 300));
         Carry ((if Same then 2 else 1), 0, P);
         Carry (1, 0, SSP ((1 => (0, 100, False))));
         Carry (1, 0, Grad ((1 => (0, 0))));
         Carry (1, 1, MA_Of ((300, 400)));
         Carry (2, 1, MA_Of ((1 => 200)));
         Run_X (15_000);
         Check (SI.Current.MA.EOA = 80_000
                and then NVa.Pending = not Same,
                "national values shortened: the MA to 800 m, a set due"
                & D'Image & " m beyond the group stored");
         Run_X (31_000);
         Check (SI.Current.MA.EOA = 50_000,
                "national values shortened: the MA shortened to 500 m");
      end Run;
   begin
      Run (300, Same => True);
      Check (NVa.Pending,
             "national values shortened: the set due at 600 m in the "
             & "message of the shortened MA (new SvL 500 m) kept "
             & "(3.8.5.1.5: deleted is what was stored before it)");
      Run (600);
      Check (not NVa.Pending,
             "national values shortened: the set due at 700 m, beyond the "
             & "new SvL at 500 m, deleted (A.3.4.1.3 [1])");
      Run (300);
      Check (NVa.Pending,
             "national values shortened: the set due at 400 m, in rear of "
             & "the new SvL at 500 m, kept");
   end Scenario_NV_Shortening;

   --  3.18.2: national values, now or at a location, the countries;
   --  A.3.2 defaults; the packet converted
   procedure Scenario_National_Values is
      P : T3.Packet_T;
      S : NVa.Set_T;
   begin
      P.Q_DIR := 2;
      P.Q_SCALE := 1;
      P.D_VALIDNV := 32_767;
      P.NID_C := 123;
      P.N_ITER := 1;
      P.NID_C_List (1) := 124;
      P.V_NVSHUNT := 8;
      P.V_NVSTFF := 8;
      P.V_NVONSIGHT := 6;
      P.V_NVLIMSUPERV := 20;
      P.V_NVUNFIT := 20;
      P.V_NVREL := 10;
      P.D_NVROLL := 5;
      P.Q_NVSBTSMPERM := 1;
      P.Q_NVEMRRLS := 1;
      P.Q_NVGUIPERM := 1;
      P.V_NVALLOWOVTRP := 2;
      P.V_NVSUPOVTRP := 6;
      P.D_NVOVTRP := 200;
      P.T_NVOVTRP := 60;
      P.D_NVPOTRP := 200;
      P.M_NVCONTACT := 1;
      P.T_NVCONTACT := 30;
      P.M_NVDERUN := 1;
      P.D_NVSTFF := 32_767;
      P.Q_NVDRIVER_ADHES := 1;
      P.A_NVMAXREDADH1 := 20;
      P.A_NVMAXREDADH2 := 63;
      P.A_NVMAXREDADH3 := 14;
      P.Q_NVLOCACC := 10;
      P.M_NVAVADH := 10;
      P.M_NVEBCL := 5;
      P.Q_NVKINT := 1;
      P.Has_Q_NVKVINTSET := True;
      P.Q_NVKVINTSET := 1;
      P.Has_A_NVP12 := True;
      P.A_NVP12 := 16;
      P.A_NVP23 := 20;
      P.V_NVKVINT := 0;
      P.M_NVKVINT := 35;
      P.Has_M_NVKVINT_2 := True;
      P.M_NVKVINT_2 := 40;
      P.N_ITER_2 := 1;
      P.V_NVKVINT_List (1) :=
        (V_NVKVINT => 20, M_NVKVINT => 30, Has_M_NVKVINT_2 => True,
         M_NVKVINT_2 => 35);
      P.N_ITER_3 := 1;
      P.Q_NVKVINTSET_List (1).Q_NVKVINTSET := 0;
      P.Q_NVKVINTSET_List (1).V_NVKVINT := 0;
      P.Q_NVKVINTSET_List (1).M_NVKVINT := 45;
      P.L_NVKRINT := 4;
      P.M_NVKRINT := 18;
      P.N_ITER_4 := 1;
      P.L_NVKRINT_List (1) := (L_NVKRINT => 7, M_NVKRINT => 16);
      P.M_NVKTINT := 22;
      S := NVa.From_Packet (P);
      Check (S.Values.V_NVSHUNT = 1_111 and then S.Values.V_NVREL = 1_388
             and then S.Values.D_NVROLL = 500
             and then S.Values.Q_NVEMRRLS and then S.Values.Q_NVGUIPERM
             and then S.Values.T_NVOVTRP = 60_000
             and then S.Values.D_NVSTFF = EVC_Distances.Max_Cm
             and then S.Values.A_NVMAXREDADH1 = 1_000
             and then S.Values.A_NVMAXREDADH2 = SIn.Decel_Mms2_T'Last
             and then S.Values.M_NVAVADH = 500
             and then S.Values.M_NVEBCL = 5
             and then S.Q_NVLOCACC = 1_000
             and then S.M_NVCONTACT = 1 and then S.T_NVCONTACT = 30_000
             and then S.Country_Count = 2 and then S.Countries (2) = 124,
             "national values: the packet in on-board units");
      Check (S.Redadh_Use (1) = SIn.Limit
             and then S.Redadh_Use (2) = SIn.No_Limit
             and then S.Redadh_Use (3) = SIn.Limit,
             "national values: A_NVMAXREDADH2 = 63, no maximum deceleration "
             & "and no more display (7.5.0.2), kept for the supervision");
      Check (S.Values.Kv_Int_Passenger.Count = 2
             and then S.Values.Kv_Int_Passenger.Steps (1).Factor = 700
             and then S.Values.Kv_Int_Passenger.Steps (2) = (2_777, 600)
             and then S.Values.Kv_Int_Passenger_B.Steps (1).Factor = 800
             and then S.Values.Kv_Int_Passenger_B.Steps (2).Factor = 700
             and then S.Values.Kv_Int_Fresh.Steps (1).Factor = 900
             and then S.Values.A_NVP12 = 800 and then S.Values.A_NVP23 = 1_000
             and then S.Values.Kr_Int.Count = 2
             and then S.Values.Kr_Int.Steps (1) = (10_000, 900)
             and then S.Values.Kr_Int.Steps (2) = (30_000, 800)
             and then S.Values.Kt_Int = 1_100,
             "national values: the integrated correction factors");

      Start_X;
      Check (SI.Current.National = NVa.Default_Values
             and then Onboard_Field (5) / 2 mod 2 = 0,
             "national values: the defaults of A.3.2 at power-up");
      declare
         D : constant NVa.Set_T := NVa.Default_Set;
         function Kmh (V : Natural) return Natural is (V * 36 / 1_000 + 1);
      begin
         --  A.3.2 Table, in the table's units (a speed rounded down to
         --  cm/s is one km/h short when multiplied back)
         Check (not D.Values.Q_NVDRIVER_ADHES
                and then Kmh (D.Values.V_NVSHUNT) = 30
                and then Kmh (D.Values.V_NVSTFF) = 40
                and then Kmh (D.Values.V_NVONSIGHT) = 30
                and then Kmh (D.Values.V_NVLIMSUPERV) = 100
                and then Kmh (D.Values.V_NVUNFIT) = 100
                and then Kmh (D.Values.V_NVREL) = 40
                and then D.Values.D_NVROLL = 200
                and then D.Values.Q_NVSBTSMPERM
                and then not D.Values.Q_NVEMRRLS
                and then not D.Values.Q_NVGUIPERM
                and then not D.Values.Q_NVSBFBPERM
                and then not D.Values.Q_NVINHSMICPERM
                and then D.Values.V_NVALLOWOVTRP = 0
                and then Kmh (D.Values.V_NVSUPOVTRP) = 30
                and then D.Values.D_NVOVTRP = 20_000
                and then D.Values.T_NVOVTRP = 60_000
                and then D.M_NVDERUN and then D.M_NVCONTACT = 2
                and then D.Values.D_NVPOTRP = 20_000
                and then D.Q_NVLOCACC = 1_200
                and then D.Values.M_NVAVADH = 0
                and then D.Values.M_NVEBCL = 9
                and then D.Values.Kr_Int.Steps (1).Factor = 900
                and then D.Values.Kv_Int_Fresh.Steps (1).Factor = 700
                and then D.Values.Kv_Int_Passenger.Steps (1).Factor = 700
                and then D.Values.Kt_Int = 1_100
                and then D.Values.A_NVMAXREDADH1 = 1_000
                and then D.Values.A_NVMAXREDADH2 = 700
                and then D.Values.A_NVMAXREDADH3 = 700,
                "national values: every default of the A.3.2 table");
      end;
      Add_Group (Group (10, 100));
      Add_Group (Group (20, 200));
      Add_Group (Group (30, 600));
      Add_Group (Group (40, 700));
      Carry (1, 0, P);
      P.D_VALIDNV := 200;
      P.V_NVREL := 12;
      Carry (2, 0, P);
      Country (4) := 200;
      Run_X (15_000);
      Check (SI.Current.National.V_NVREL = 1_388
             and then Onboard_Field (5) / 2 mod 2 = 1,
             "national values: applicable at once (D_VALIDNV now), the "
             & "driver's adhesion on the DMI");
      Check (SI.Current.Extra.National.Redadh_Use (2) = SIn.No_Limit
             and then SI.Current.Extra.National.Redadh_Use (1) = SIn.Limit,
             "snapshot: the use of A_NVMAXREDADHn from the national values "
             & "in use (3.13.6.2.1.6)");
      Run_X (35_000);
      Check (SI.Current.National.V_NVREL = 1_388 and then NVa.Pending,
             "national values: waiting for their location (3.18.2.3)");
      Run_X (40_500);
      Check (SI.Current.National.V_NVREL = 1_666 and then not NVa.Pending
             and then SI_Seen (SI.Info_National_Values,
                               SI.Change_Applicable) = 1,
             "national values: applicable when the estimated front end "
             & "reaches D_VALIDNV (3.18.2.3)");
      Run_X (65_000);
      Check (SI.Current.National.V_NVREL = 1_666,
             "national values: a group of a country of the set (124... "
             & "123) changes nothing");
      Run_X (75_000);
      Check (SI.Current.National = NVa.Default_Values
             and then SI_Seen (SI.Info_National_Values,
                               SI.Change_Defaults) = 1,
             "national values: a group of another country, the defaults "
             & "(3.18.2.5, 3.18.2.10)");
   end Scenario_National_Values;

   --  3.18.2.7: the set applicable kept over No Power; 3.18.2.9: the set
   --  not yet applicable deleted by a new set and by No Power; 3.18.2.8.1:
   --  a set becoming applicable overwrites whatever its countries
   procedure Scenario_National_Values_Kept is
      use type NVa.Set_T;
      P : T3.Packet_T;
   begin
      EVC_Core.Initialise;
      EVC_Core.Tick (100);
      P.Q_SCALE := 1;
      P.D_VALIDNV := 32_767;
      P.NID_C := 5;
      P.V_NVREL := 12;
      NVa.Receive (P, Immediate => False, At_Location => NVa.Pending_At);
      P.V_NVREL := 6;
      NVa.Receive (P, Immediate => True, At_Location => NVa.Pending_At);
      Check (NVa.Current.Values.V_NVREL = 833 and then not NVa.Pending,
             "national values: a new set deletes the one not yet "
             & "applicable (3.18.2.9 first bullet)");
      P.NID_C := 77;
      P.V_NVREL := 12;
      NVa.Receive (P, Immediate => False, At_Location => NVa.Pending_At);
      NVa.Apply_Pending;
      Check (NVa.Current.Values.V_NVREL = 1_666
             and then NVa.Current.Countries (1) = 77,
             "national values: the set of another country overwrites the "
             & "one in use when it becomes applicable (3.18.2.8.1)");
      EVC_Core.Tick (100);
      P.V_NVREL := 6;
      NVa.Receive (P, Immediate => False, At_Location => NVa.Pending_At);
      EVC_Core.Power_Up;
      Check (NVa.Current.Values.V_NVREL = 1_666
             and then NVa.Current.Countries (1) = 77
             and then NVa.Current.From_Trackside,
             "national values: the set applicable kept over No Power "
             & "(3.18.2.7)");
      Check (not NVa.Pending,
             "national values: the set not yet applicable deleted by No "
             & "Power (3.18.2.9 second bullet)");
      EVC_Core.Tick (100);
      Check (NVa.Current.Values.V_NVREL = 1_666,
             "national values: still applicable after the first cycle");
      EVC_Core.Initialise;
      EVC_Core.Power_Up;
      Check (NVa.Current = NVa.Default_Set,
             "national values: a new on-board, nothing kept, the defaults "
             & "(3.18.2.5)");
   end Scenario_National_Values_Kept;

   --  3.12.1, 5.18: track conditions stored, indicated on the DMI
   --  (MSG_TRACK_COND), in the planning, and the braking areas
   procedure Scenario_Track_Conditions is
      C  : T68.Packet_T;
      Tr : T39.Packet_T;
      B  : T67.Packet_T;
   begin
      Start_X;
      Add_Group (Group (10, 100));
      C.Q_DIR := 1;
      C.Q_SCALE := 1;
      C.Q_TRACKINIT := 0;
      C.Has_D_TRACKCOND := True;
      C.D_TRACKCOND := 1000;      -- 1100 m
      C.L_TRACKCOND := 200;
      C.M_TRACKCOND := 3;         -- powerless section, lower pantograph
      C.N_ITER := 1;
      C.D_TRACKCOND_List (1) :=
        (D_TRACKCOND => 1300, L_TRACKCOND => 100, M_TRACKCOND => 6);
      Tr.Q_DIR := 1;
      Tr.Q_SCALE := 1;
      Tr.D_TRACTION := 1500;      -- 1600 m
      Tr.M_VOLTAGE := 3;
      Tr.Has_NID_CTRACTION := True;
      Tr.NID_CTRACTION := 7;
      B.Q_DIR := 1;
      B.Q_SCALE := 1;
      B.D_TRACKCOND := 300;
      B.L_TRACKCOND := 50;
      Carry (1, 0, SSP ((1 => (0, 100, False))));
      Carry (1, 0, Grad ((1 => (0, 0))));
      Carry (1, 0, C);
      Carry (1, 1, MA_Of ((1 => 3000)));
      Carry (1, 1, Tr);
      Carry (1, 1, B);
      Run_X (15_000);
      Check (TCo.Conditions.Count = 2 and then TCo.Traction_Changes.Count = 1
             and then TCo.Big_Metal_Masses.Count = 1
             and then Est (TCo.Conditions.List (2).Start) = 240_000
             and then TCo.Traction_Changes.List (1).Value = 3 * 1_024 + 7,
             "track conditions: stored (3.12.1)");
      Check (TC_Frames = 0, "track conditions: nothing indicated yet");
      Check (SI.Current.Inhibitions.Count = 2
             and then SI.Current.Inhibitions.Areas (1).Kind
                        = SIn.Powerless_Section
             and then SI.Current.Inhibitions.Areas (1).Start = 110_000
             and then SI.Current.Inhibitions.Areas (1).Finish = 130_000
             and then SI.Current.Inhibitions.Areas (2).Kind
                        = SIn.Regenerative_Inhibited
             and then SI.Current.Inhibitions.Areas (2).Start = 240_000
             and then SI.Current.Inhibitions.Areas (2).Finish = 270_000,
             "track conditions: the powerless section to its end "
             & "(3.12.1.2.1.3), the area without regenerative brake to its "
             & "end plus the train length (3.12.1.2.1, 3.13.2.3.4), got"
             & SI.Current.Inhibitions.Areas (1).Finish'Image
             & SI.Current.Inhibitions.Areas (2).Finish'Image);
      Check (Natural (Plan_Payload (13)) = 1
             and then Natural (Plan_Payload (18)) = 4
             and then Natural (Plan_Payload (19)) = 2
             and then Plan_U16 (19)
                        = Natural ((110_000 - Integer_64
                                      (SI.Current.Train.Max_Safe_Front))
                                   / 100),
             "planning: the orders of the track conditions ahead (lower "
             & "and raise pantograph, regenerative brake, DC 3 kV), the "
             & "start from the max safe front end (3.15.10.2)");
      declare
         Fin : constant Integer_64 := Est (TCo.Conditions.List (1).Finish);
         Min : constant Integer_64 :=
           Integer_64 (SI.Current.Train.Min_Safe_Front);
         Found : Boolean := False;
      begin
         for K in 0 .. Natural (Plan_Payload (18)) - 1 loop
            Found := Found
              or else (Natural (Plan_Payload (19 + 3 * K)) = 4
                       and then Plan_U16 (19 + 3 * K)
                                  = Natural ((Fin - Min) / 100));
         end loop;
         Check (Found,
                "planning: the end of the powerless section (PL4) from "
                & "the min safe front end (3.15.10.2)");
      end;
      Run_X (100_000, 1000);
      Check (TC_Shows (3), "5.18.2.2: lower pantograph announced (TC03)");
      Run_X (112_000, 1000);
      Check (TC_Shows (1) and then not TC_Shows (3),
             "5.18.2.3: pantograph lowered (TC01)");
      Run_X (135_000, 1000);
      Check (TC_Shows (5), "5.18.2.5: raise pantograph (TC05)");
      Run_X (160_000, 1000);
      Stand_X (6_000);
      Check (not TC_Shows (5),
             "5.18.2.6: raise pantograph removed 5 s after the rear end");
      Check (TC_Shows (30) or else TC_Shows (29),
             "5.18.10: the change of traction system (TC30, TC29)");
      Run_X (200_000, 1000);
      Stand_X (6_000);
      Check (not TC_Shows (29) and then not TC_Shows (30),
             "5.18.10.6: the new traction system removed 5 s after the "
             & "rear end");
      Run_X (232_000, 1000);
      Check (TC_Shows (18),
             "5.18.7.3: inhibition of the regenerative brake announced");
      Run_X (250_000, 1000);
      Check (TC_Shows (17), "5.18.7.4: regenerative brake inhibited");
      Check_Golden ("profiles_track_conditions");
   end Scenario_Track_Conditions;

   --  3.12.2, 3.12.4, 3.12.5, 3.11.4, 3.13.2.3.5, 3.11.12.5: route
   --  suitability, mode profile, level crossing, ASP, adhesion, default
   --  gradient for TSR
   procedure Scenario_Other_Profiles is
      RS : T70.Packet_T;
      MP : T80.Packet_T;
      LX : T88.Packet_T;
      AS : T51.Packet_T;
      AD : T71.Packet_T;
      DG : T141.Packet_T;
   begin
      Start_X;
      Add_Group (Group (10, 100));
      Add_Group (Group (20, 200));
      RS.Q_DIR := 1;
      RS.Q_SCALE := 1;
      RS.Has_D_SUITABILITY := True;
      RS.D_SUITABILITY := 500;
      RS.Q_SUITABILITY := 0;
      RS.Has_M_LINEGAUGE := True;
      RS.M_LINEGAUGE := 3;
      RS.N_ITER := 1;
      RS.D_SUITABILITY_List (1).D_SUITABILITY := 300;
      RS.D_SUITABILITY_List (1).Q_SUITABILITY := 1;
      RS.D_SUITABILITY_List (1).Has_M_LINEAXLELOADCAT := True;
      RS.D_SUITABILITY_List (1).M_LINEAXLELOADCAT := 16#0101#;
      MP.Q_DIR := 1;
      MP.Q_SCALE := 1;
      MP.D_MAMODE := 900;
      MP.M_MAMODE := 0;
      MP.V_MAMODE := 127;
      MP.L_MAMODE := 200;
      MP.L_ACKMAMODE := 100;
      MP.Q_MAMODE := 1;
      LX.Q_DIR := 1;
      LX.Q_SCALE := 1;
      LX.NID_LX := 3;
      LX.D_LX := 400;
      LX.L_LX := 20;
      LX.Q_LXSTATUS := 1;
      LX.Has_V_LX := True;
      LX.V_LX := 4;
      LX.Q_STOPLX := 1;
      LX.Has_L_STOPLX := True;
      LX.L_STOPLX := 30;
      AS.Q_DIR := 1;
      AS.Q_SCALE := 1;
      AS.Q_TRACKINIT := 0;
      AS.Has_D_AXLELOAD := True;
      AS.D_AXLELOAD := 200;
      AS.L_AXLELOAD := 100;
      AS.Q_FRONT := 1;
      AS.N_ITER := 2;
      AS.M_AXLELOADCAT_List (1) := (M_AXLELOADCAT => 0, V_AXLELOAD => 12);
      AS.M_AXLELOADCAT_List (2) := (M_AXLELOADCAT => 4, V_AXLELOAD => 8);
      AS.N_ITER_2 := 1;
      AS.D_AXLELOAD_List (1).D_AXLELOAD := 300;
      AS.D_AXLELOAD_List (1).L_AXLELOAD := 100;
      AS.D_AXLELOAD_List (1).N_ITER := 1;
      AS.D_AXLELOAD_List (1).M_AXLELOADCAT_List (1) :=
        (M_AXLELOADCAT => 4, V_AXLELOAD => 6);
      AD.Q_DIR := 1;
      AD.Q_SCALE := 1;
      AD.D_ADHESION := 100;
      AD.L_ADHESION := 300;
      AD.M_ADHESION := 0;
      DG.Q_DIR := 1;
      DG.Q_GDIR := 0;
      DG.G_TSR := 7;
      Carry (1, 0, SSP ((1 => (0, 100, False))));
      Carry (1, 0, RS);
      Carry (1, 0, LX);
      Carry (1, 1, AS);
      Carry (1, 1, AD);
      Carry (1, 1, DG);
      Carry (1, 1, MP);           -- no MA in the message: ignored
      Run_X (15_000);
      Check (TD.Suitability (1).Used and then TD.Suitability (2).Used
             and then TD.Suitability (1).Kind = 0
             and then TD.Suitability (2).Kind = 1
             and then TD.Suitability (2).Value = 16#0101#
             and then Est (TD.Suitability (2).At_Loc) = 90_000,
             "route suitability: stored (3.12.2; the check is E4/E6)");
      Check (not MAu.Mode_Profiles (1).Used,
             "mode profile: not taken without its MA (3.7.1.1 b)");
      Check (TD.LX (1).Used and then not TD.LX (1).Protected_LX
             and then TD.LX (1).Speed = 555 and then TD.LX (1).Stop_Required,
             "level crossing: stored (3.12.5)");
      Check (TD.ASP.Count = 1 and then Est (TD.ASP.List (1).Start) = 30_000
             and then TD.ASP.List (1).Value = 1_666,
             "ASP: the speed of the train's axle load category "
             & "(3.11.4.3), nothing where it is not listed");
      Check (SI.Current.Adhesion.Count = 1
             and then SI.Current.Adhesion.Areas (1).Start = 20_000
             and then SI.Current.Adhesion.Areas (1).Finish = 50_000,
             "adhesion: a slippery rail area (3.13.2.3.5)");
      Check (not SI.Slippery_Rail,
             "adhesion: the driver not informed of slippery rail before "
             & "the max safe front end reaches the area (3.18.4.6.2.3, "
             & "3.6.4.2.4)");
      Check (SI.Current.Gradients.Count = 1
             and then not SI.Current.Gradients.Covered (1)
             and then SI.Current.Gradients.Segments (1).Gradient = 0
             and then SI.Current.Gradients.Has_Default_TSR
             and then SI.Current.Gradients.Default_TSR = -7,
             "default gradient for TSR where no gradient is known "
             & "(3.11.12.5), for the targets due to a TSR (3.13.4.1.3)");
      Check (SI.Current.MRSP.Segments (2).Start = 10_000
             and then SI.Current.MRSP.Segments (3).Start = 30_000
             and then SI.Current.MRSP.Segments (3).Speed = 1_666
             and then SI.Current.MRSP.Segments (5).Start = 50_000
             and then SI.Current.MRSP.Segments (5).Speed = 555
             and then SI.Current.MRSP.Segments (6).Start = 52_000,
             "MRSP: the ASP and the LX speed restriction (3.11.9)");
      Check (SI.Current.Temporary.Present
             and then SI.Current.Temporary.EOA = 50_000
             and then SI.Current.Temporary.Has_SvL,
             "level crossing not protected: its start a temporary EOA and "
             & "SvL (3.12.5.8)");
      Check (MRSP_Below_Sources, "MRSP below its sources, all kinds");

      --  a new route suitability of one type replaces that type only
      RS.N_ITER := 0;
      RS.D_SUITABILITY := 100;
      RS.M_LINEGAUGE := 1;
      Carry (2, 0, RS);
      Carry (2, 0, Grad ((1 => (0, 0))));
      Carry (2, 0, SSP ((1 => (0, 100, False))));
      Carry (2, 1, MA_Of ((1 => 500)));
      Carry (2, 1, MP);
      Run_X (25_000);
      Check (SI.Slippery_Rail,
             "adhesion: the driver informed of the trackside's slippery "
             & "rail once the train is in the area (3.18.4.6.2.3)");
      Check (TD.Suitability (1).Used and then TD.Suitability (1).Value = 1
             and then TD.Suitability (2).Used
             and then TD.Suitability (2).Kind = 1,
             "route suitability: a type replaced, the others kept "
             & "(3.7.3.1 h, j)");
      Check (MAu.Mode_Profiles (1).Used
             and then MAu.Mode_Profiles (1).Mode = 0
             and then Est (MAu.Mode_Profiles (1).Start) = 110_000
             and then Est (MAu.Mode_Profiles (1).Ack_Start) = 100_000,
             "mode profile: stored with its MA (3.12.4)");
      Check (Integer_64 (SI.Current.Temporary.EOA)
               = Max_X (TD.LX (1).Start)
             and then SI.Current.Temporary.SvL = SI.Current.Temporary.EOA,
             "temporary EOA: the nearest (the LX before the mode profile); "
             & "its SvL, the max item moved by the relocation, and the EOA "
             & "not beyond it");

      --  3.7.3.2 b) to d): the initial states resumed from D_TRACKINIT
      declare
         C : T68.Packet_T;
      begin
         Add_Group (Group (30, 260));
         Add_Group (Group (40, 280));
         AS := (NID_PACKET => 51, Q_DIR => 1, Q_SCALE => 1,
                Q_TRACKINIT => 1, Has_D_TRACKINIT => True, D_TRACKINIT => 0,
                others => <>);
         RS := (NID_PACKET => 70, Q_DIR => 1, Q_SCALE => 1,
                Q_TRACKINIT => 1, Has_D_TRACKINIT => True, D_TRACKINIT => 0,
                others => <>);
         C.Q_DIR := 1;
         C.Q_SCALE := 1;
         C.Q_TRACKINIT := 0;
         C.Has_D_TRACKCOND := True;
         C.D_TRACKCOND := 400;
         C.L_TRACKCOND := 100;
         C.M_TRACKCOND := 0;
         Carry (3, 0, C);
         C := (NID_PACKET => 68, Q_DIR => 1, Q_SCALE => 1,
               Q_TRACKINIT => 1, Has_D_TRACKINIT => True, D_TRACKINIT => 0,
               others => <>);
         Carry (4, 0, AS);
         Carry (4, 0, RS);
         Carry (4, 1, C);
      end;
      Run_X (27_000);
      Check (TCo.Conditions.Count = 1, "track conditions: one stored");
      Run_X (35_000);
      Check (TD.ASP.Count = 0
             and then not TD.Suitability (1).Used
             and then not TD.Suitability (2).Used
             and then TCo.Conditions.Count = 0,
             "initial states resumed from D_TRACKINIT: ASP, route "
             & "suitability, track conditions (3.7.3.2 b, c, d)");
   end Scenario_Other_Profiles;

   --  A.3.5.1 4th bullet: an On Sight mode profile from 400 to 600 m (the
   --  group 10 at 100 m, Q_MAMODE 1, its acknowledgement area 100 m)
   --  entered at its start without an earlier acknowledgement (4.6.3
   --  [40]), then acknowledged; the train rolls back 1.5 m, in rear of
   --  the start (within D_NVROLL), and comes forward again; FS at its end
   --  (4.6.3 [75]), the train rolls back 1.5 m in rear of the end and
   --  comes forward again: no transition reverted, none executed twice,
   --  no second acknowledgement asked
   procedure Scenario_Mode_Profile_Roll_Back is
      MP       : T80.Packet_T;
      Saved    : constant Unsigned_16 := Speed_Cms;
      Requests : Natural := 0;
      Changes  : Natural := 0;
      Last     : Mode_T;
      X        : Integer_64;

      --  50 cm a cycle, the acknowledgements asked and the mode changes
      --  of the cycles counted
      procedure Step_Counted (Forward : Boolean) is
      begin
         Step_X (if Forward then 50 else -50);
         for I in 1 .. EVC_Procedures.Event_Count loop
            if EVC_Procedures.Event (I).Kind
                 = EVC_Procedures.Event_Ack_Request
            then
               Requests := Requests + 1;
            end if;
         end loop;
         if EVC_Core.Mode /= Last then
            Changes := Changes + 1;
            Last := EVC_Core.Mode;
         end if;
      end Step_Counted;

      procedure Go_To (To : Integer_64) is
      begin
         while Train_Cm /= To loop
            Step_Counted (To > Train_Cm);
         end loop;
      end Go_To;
   begin
      Start_X;
      Speed_Cms := 500;
      Add_Group (Group (10, 100));
      MP.Q_DIR := 1;
      MP.Q_SCALE := 1;
      MP.D_MAMODE := 300;
      MP.M_MAMODE := 0;
      MP.V_MAMODE := 127;
      MP.L_MAMODE := 200;
      MP.L_ACKMAMODE := 100;
      MP.Q_MAMODE := 1;
      Carry (1, 0, SSP ((1 => (0, 100, False))));
      Carry (1, 0, Grad ((1 => (0, 0))));
      Carry (1, 1, MA_Of ((1 => 3000)));
      Carry (1, 1, MP);
      Run_X (20_000);
      Last := EVC_Core.Mode;
      Check (Last = M_FS and then not EVC_Procedures.Ack_Requested,
             "mode profile roll back: FS before the acknowledgement area");
      while EVC_Core.Mode = M_FS and then Train_Cm < 45_000 loop
         Step_Counted (True);
      end loop;
      X := Train_Cm;
      --  asked in the rectangle (5.9.3.2), then at the entry to OS
      --  (5.9.3.7)
      Check (EVC_Core.Mode = M_OS and then EVC_Procedures.Ack_Requested
             and then Requests = 2 and then Changes = 1,
             "mode profile roll back: OS at the start, the acknowledgement "
             & "asked in the rectangle and at the entry (4.6.3 [40], 5.9.3.2, "
             & "5.9.3.7), at" & X'Image & ", got" & Requests'Image
             & Changes'Image);
      Input (DMI, (16#40#, 5, 0, 0, 0, 2, 1, 0, 0, 0));
      Step_Counted (True);
      X := Train_Cm;
      Requests := 0;
      Changes := 0;
      Check (EVC_Core.Mode = M_OS and then not EVC_Procedures.Ack_Requested,
             "mode profile roll back: OS acknowledged");
      Go_To (X - 200);
      Check (EVC_Core.Mode = M_OS and then Requests = 0 and then Changes = 0
             and then not EVC_Procedures.Ack_Requested,
             "mode profile roll back: 1.5 m in rear of the start, OS kept, "
             & "not reverted (A.3.5.1 4th bullet), got "
             & EVC_Core.Mode'Image & Requests'Image & Changes'Image);
      Go_To (X + 500);
      Check (EVC_Core.Mode = M_OS and then Requests = 0 and then Changes = 0
             and then not EVC_Procedures.Ack_Requested,
             "mode profile roll back: forward over the start again, no "
             & "second transition, no second acknowledgement asked "
             & "(A.3.5.1 4th bullet), got" & Requests'Image & Changes'Image);
      while EVC_Core.Mode = M_OS and then Train_Cm < 90_000 loop
         Step_Counted (True);
      end loop;
      X := Train_Cm;
      Check (EVC_Core.Mode = M_FS and then Changes = 1,
             "mode profile roll back: FS at the end (4.6.3 [75]), at"
             & X'Image);
      Requests := 0;
      Changes := 0;
      Go_To (X - 150);
      Check (EVC_Core.Mode = M_FS and then Requests = 0 and then Changes = 0,
             "mode profile roll back: 1.5 m in rear of the end, FS kept, "
             & "OS not resumed (A.3.5.1 4th bullet), got "
             & EVC_Core.Mode'Image & Requests'Image & Changes'Image);
      Go_To (X + 500);
      Check (EVC_Core.Mode = M_FS and then Requests = 0 and then Changes = 0,
             "mode profile roll back: forward over the end again, no second "
             & "transition (A.3.5.1 4th bullet), got"
             & Requests'Image & Changes'Image);
      Speed_Cms := Saved;
   end Scenario_Mode_Profile_Roll_Back;

   --  An On Sight mode profile from 400 m (the group 10 at 100 m, its
   --  acknowledgement area 100 m) and, in the same group, a fixed text to
   --  be acknowledged from 320 m; the train stops at 350 m with the mode's
   --  acknowledgement asked: the text is held (not sent, its display not
   --  recorded) while the request awaits the driver, and sent 1 s after
   --  the mode's acknowledgement
   procedure Scenario_Text_Behind_Mode_Ack is
      MP      : T80.Packet_T;
      TP      : ETCS_Track_Packets.P74.Packet_T;
      W       : Writer_T;
      OK      : Boolean;
      Saved   : constant Unsigned_16 := Speed_Cms;
      Shown_N : Natural := 0;
      procedure Count is
      begin
         for I in 1 .. EVC_Text_Messages.Event_Count loop
            if Natural (EVC_Text_Messages.Event (I).Kind)
              = EVC_Text_Messages.Event_Displayed
            then
               Shown_N := Shown_N + 1;
            end if;
         end loop;
      end Count;
      procedure Wait (Ms : Natural) is
      begin
         for C in 1 .. Ms / 100 loop
            Stand_X (100);
            Count;
         end loop;
      end Wait;
   begin
      Start_X;
      Speed_Cms := 500;
      Add_Group (Group (10, 100));
      MP.Q_DIR := 1;
      MP.Q_SCALE := 1;
      MP.D_MAMODE := 300;
      MP.M_MAMODE := 0;
      MP.V_MAMODE := 127;
      MP.L_MAMODE := 200;
      MP.L_ACKMAMODE := 100;
      MP.Q_MAMODE := 1;
      TP.Q_DIR := 2;
      TP.Q_SCALE := 1;
      TP.Q_TEXT := 1;
      TP.D_TEXTDISPLAY := 220;
      TP.L_TEXTDISPLAY := 1000;
      TP.T_TEXTDISPLAY := 1023;
      TP.M_MODETEXTDISPLAY := 15;
      TP.M_LEVELTEXTDISPLAY := 4;
      TP.M_MODETEXTDISPLAY_2 := 15;
      TP.M_LEVELTEXTDISPLAY_2 := 4;
      TP.Q_TEXTCONFIRM := 1;
      TP.Has_Q_CONFTEXTDISPLAY := True;
      Carry (1, 0, SSP ((1 => (0, 100, False))));
      Carry (1, 0, Grad ((1 => (0, 0))));
      ETCS_Track_Packets.P74.Encode (TP, W, OK);
      Finish_Carry (1, 0, W, OK);
      Carry (1, 1, MA_Of ((1 => 3000)));
      Carry (1, 1, MP);
      Run_X (20_000);
      while Train_Cm < 35_000 loop
         Step_X (50);
         Count;
      end loop;
      Wait (500);
      Check (EVC_Procedures.Ack_Requested and then Shown_N = 0
               and then EVC_Text_Messages.Displayed = 0,
             "text behind a mode acknowledgement: started at 320 m, held "
             & "while On Sight's acknowledgement is asked (ERA_ERTMS_015560 "
             & "5.4.1.9, 5.4.1.9.1 2), 3)), got "
             & EVC_Procedures.Ack_Requested'Image & Shown_N'Image
             & EVC_Text_Messages.Displayed'Image);
      Input (DMI, (16#40#, 5, 0, 0, 0, 2, 1, 0, 0, 0));
      Wait (500);
      Check (not EVC_Procedures.Ack_Requested and then Shown_N = 0,
             "text behind a mode acknowledgement: not sent before 1 s "
             & "after the mode's acknowledgement (5.4.1.9), got"
             & Shown_N'Image);
      Wait (1000);
      Check (Shown_N = 1 and then EVC_Text_Messages.Displayed = 1,
             "text behind a mode acknowledgement: sent and recorded 1 s "
             & "after the mode's acknowledgement (5.4.1.9; SUBSET-027 "
             & "4.3.1.1), got" & Shown_N'Image
             & EVC_Text_Messages.Displayed'Image);
      Speed_Cms := Saved;
   end Scenario_Text_Behind_Mode_Ack;

   --  A fixed text to be acknowledged from 320 m (the group 10 at 100 m);
   --  at 300 m the train rolls 3 m backwards against its MA, the
   --  protection's emergency brake (3.14.3.4) asks at standstill the
   --  acknowledgement of its release (3.14.1.9, the DMI's request 6);
   --  the odometer then counts the train over 320 m at standstill: the
   --  text started while the brake's request awaits the driver is held
   --  (ERA_ERTMS_015560 5.4.1.9, the FIFO) and sent 1 s after the
   --  release is acknowledged
   procedure Scenario_Text_Behind_Brake_Ack is
      TP      : ETCS_Track_Packets.P74.Packet_T;
      W       : Writer_T;
      OK      : Boolean;
      Saved   : constant Unsigned_16 := Speed_Cms;
      Shown_N : Natural := 0;
      procedure Count is
      begin
         for I in 1 .. EVC_Text_Messages.Event_Count loop
            if Natural (EVC_Text_Messages.Event (I).Kind)
              = EVC_Text_Messages.Event_Displayed
            then
               Shown_N := Shown_N + 1;
            end if;
         end loop;
      end Count;
      procedure Wait (Ms : Natural) is
      begin
         for C in 1 .. Ms / 100 loop
            Stand_X (100);
            Count;
         end loop;
      end Wait;
   begin
      Start_X;
      Speed_Cms := 500;
      Add_Group (Group (10, 100));
      TP.Q_DIR := 2;
      TP.Q_SCALE := 1;
      TP.Q_TEXT := 1;
      TP.D_TEXTDISPLAY := 220;
      TP.L_TEXTDISPLAY := 1000;
      TP.T_TEXTDISPLAY := 1023;
      TP.M_MODETEXTDISPLAY := 15;
      TP.M_LEVELTEXTDISPLAY := 4;
      TP.M_MODETEXTDISPLAY_2 := 15;
      TP.M_LEVELTEXTDISPLAY_2 := 4;
      TP.Q_TEXTCONFIRM := 1;
      TP.Has_Q_CONFTEXTDISPLAY := True;
      Carry (1, 0, SSP ((1 => (0, 100, False))));
      Carry (1, 0, Grad ((1 => (0, 0))));
      ETCS_Track_Packets.P74.Encode (TP, W, OK);
      Finish_Carry (1, 0, W, OK);
      Carry (1, 1, MA_Of ((1 => 3000)));
      Run_X (20_000);
      while Train_Cm < 30_000 loop
         Step_X (50);
         Count;
      end loop;
      for I in 1 .. 6 loop
         Step_X (-50);
         Count;
      end loop;
      Wait (500);
      Check (EVC_Core.Brake_Commands.EB
               and then EVC_Core.Brake_Commands.Ack_Required
               and then Shown_N = 0,
             "text behind a brake acknowledgement: 3 m backwards, the "
             & "brake's release to be acknowledged at standstill (3.14.1.9), "
             & "got " & EVC_Core.Brake_Commands.EB'Image
             & EVC_Core.Brake_Commands.Ack_Required'Image & Shown_N'Image);
      while Train_Cm < 33_000 loop
         Feed_X (100);
         Sample (0);
         Cycle_X;
         Count;
      end loop;
      Wait (500);
      Check (EVC_Core.Brake_Commands.Ack_Required and then Shown_N = 0
               and then EVC_Text_Messages.Displayed = 0,
             "text behind a brake acknowledgement: started at 320 m, held "
             & "while the release's acknowledgement asked before it awaits "
             & "the driver (ERA_ERTMS_015560 5.4.1.9, 5.4.1.9.1 6)), got "
             & EVC_Core.Brake_Commands.Ack_Required'Image & Shown_N'Image
             & EVC_Text_Messages.Displayed'Image);
      Input (DMI, (16#40#, 5, 0, 0, 0, 2, 5, 0, 0, 0));
      Wait (500);
      Check (not EVC_Core.Brake_Commands.Ack_Required and then Shown_N = 0,
             "text behind a brake acknowledgement: not sent before 1 s "
             & "after the release's acknowledgement (5.4.1.9), got "
             & EVC_Core.Brake_Commands.Ack_Required'Image & Shown_N'Image);
      Wait (1000);
      Check (Shown_N = 1 and then EVC_Text_Messages.Displayed = 1,
             "text behind a brake acknowledgement: sent and recorded 1 s "
             & "after the release's acknowledgement (5.4.1.9; SUBSET-027 "
             & "4.3.1.1), got" & Shown_N'Image
             & EVC_Text_Messages.Displayed'Image);
      Speed_Cms := Saved;
   end Scenario_Text_Behind_Brake_Ack;

   --  The same fixed text from 320 m; at 300 m the train rolls 3 m
   --  backwards (the protection's emergency brake, 3.14.3.4), then in
   --  one cycle the odometer counts it 33 m forward at standstill: the
   --  release's acknowledgement is asked (3.14.1.9) in the cycle the
   --  text starts, and the text is sent in that cycle (ERA_ERTMS_015560
   --  5.4.1.9.1: 3) the text before 6) the brake's release)
   procedure Scenario_Text_Brake_Ack_Same_Cycle is
      TP      : ETCS_Track_Packets.P74.Packet_T;
      W       : Writer_T;
      OK      : Boolean;
      Saved   : constant Unsigned_16 := Speed_Cms;
      Shown_N : Natural := 0;
      procedure Count is
      begin
         for I in 1 .. EVC_Text_Messages.Event_Count loop
            if Natural (EVC_Text_Messages.Event (I).Kind)
              = EVC_Text_Messages.Event_Displayed
            then
               Shown_N := Shown_N + 1;
            end if;
         end loop;
      end Count;
   begin
      Start_X;
      Speed_Cms := 500;
      Add_Group (Group (10, 100));
      TP.Q_DIR := 2;
      TP.Q_SCALE := 1;
      TP.Q_TEXT := 1;
      TP.D_TEXTDISPLAY := 220;
      TP.L_TEXTDISPLAY := 1000;
      TP.T_TEXTDISPLAY := 1023;
      TP.M_MODETEXTDISPLAY := 15;
      TP.M_LEVELTEXTDISPLAY := 4;
      TP.M_MODETEXTDISPLAY_2 := 15;
      TP.M_LEVELTEXTDISPLAY_2 := 4;
      TP.Q_TEXTCONFIRM := 1;
      TP.Has_Q_CONFTEXTDISPLAY := True;
      Carry (1, 0, SSP ((1 => (0, 100, False))));
      Carry (1, 0, Grad ((1 => (0, 0))));
      ETCS_Track_Packets.P74.Encode (TP, W, OK);
      Finish_Carry (1, 0, W, OK);
      Carry (1, 1, MA_Of ((1 => 3000)));
      Run_X (20_000);
      while Train_Cm < 30_000 loop
         Step_X (50);
         Count;
      end loop;
      for I in 1 .. 6 loop
         Step_X (-50);
         Count;
      end loop;
      Check (EVC_Core.Brake_Commands.EB
               and then not EVC_Core.Brake_Commands.Ack_Required
               and then Shown_N = 0,
             "text and brake in one cycle: 3 m backwards, the emergency "
             & "brake, the train still moving, got "
             & EVC_Core.Brake_Commands.EB'Image
             & EVC_Core.Brake_Commands.Ack_Required'Image & Shown_N'Image);
      Feed_X (3_300);
      Sample (0);
      Cycle_X;
      Count;
      Check (EVC_Core.Brake_Commands.Ack_Required and then Shown_N = 1,
             "text and brake in one cycle: the release's acknowledgement "
             & "asked in the cycle the text starts, the text sent in it "
             & "(ERA_ERTMS_015560 5.4.1.9.1: 3) before 6)), got "
             & EVC_Core.Brake_Commands.Ack_Required'Image & Shown_N'Image);
      Speed_Cms := Saved;
   end Scenario_Text_Brake_Ack_Same_Cycle;

   --  Two fixed texts to be acknowledged from the group at 100 m, the
   --  first from 200 m, the second from 320 m; the first is acknowledged
   --  while the train rolls back from 300 m under the protection's
   --  emergency brake (3.14.3.4), then in one cycle at standstill the
   --  odometer counts it over 320 m: the second text starts inside the
   --  1 s after the first's acknowledgement and is held (ERA_ERTMS_015560
   --  5.4.1.9), and the brake asks the acknowledgement of its release
   --  (3.14.1.9) in that cycle. The request does not reach the DMI port
   --  before the held text (5.4.1.9, a FIFO by the triggers): the text
   --  is sent after the 1 s, the request once the text is acknowledged,
   --  and the brake is released by the request's acknowledgement
   procedure Scenario_Text_Held_Before_Brake_Ack is
      TP       : ETCS_Track_Packets.P74.Packet_T;
      W, W2    : Writer_T;
      OK       : Boolean;
      Saved    : constant Unsigned_16 := Speed_Cms;
      N        : Natural := 0;
      Ids      : array (1 .. 2) of Unsigned_16 := (others => 0);
      Shown_At : array (1 .. 2) of Natural := (others => 0);
      Cycles   : Natural := 0;
      Req_At   : Natural := 0;
      procedure Count is
      begin
         Cycles := Cycles + 1;
         if Find_DMI (EVC_DMI_Port.MSG_TEXT) /= 0 and then N < 2 then
            N := N + 1;
            Ids (N) := Unsigned_16 (DMI_Byte (EVC_DMI_Port.MSG_TEXT, 6)
                                    + DMI_Byte (EVC_DMI_Port.MSG_TEXT, 7)
                                      * 256);
            Shown_At (N) := Cycles;
         end if;
         if Req_At = 0 and then Status_Brake = 2 then
            Req_At := Cycles;
         end if;
      end Count;
      procedure Wait (Ms : Natural) is
      begin
         for C in 1 .. Ms / 100 loop
            Stand_X (100);
            Count;
         end loop;
      end Wait;
      procedure Ack (Kind : Byte; Id : Unsigned_16) is
      begin
         Input (DMI, (16#40#, 5, 0, 0, 0, 2, Kind, 0, Byte (Id mod 256),
                      0));
      end Ack;
   begin
      Start_X;
      Speed_Cms := 500;
      Add_Group (Group (10, 100));
      TP.Q_DIR := 2;
      TP.Q_SCALE := 1;
      TP.Q_TEXT := 1;
      TP.D_TEXTDISPLAY := 150;
      TP.L_TEXTDISPLAY := 1000;
      TP.T_TEXTDISPLAY := 1023;
      TP.M_MODETEXTDISPLAY := 15;
      TP.M_LEVELTEXTDISPLAY := 4;
      TP.M_MODETEXTDISPLAY_2 := 15;
      TP.M_LEVELTEXTDISPLAY_2 := 4;
      TP.Q_TEXTCONFIRM := 1;
      TP.Has_Q_CONFTEXTDISPLAY := True;
      Carry (1, 0, SSP ((1 => (0, 100, False))));
      Carry (1, 0, Grad ((1 => (0, 0))));
      ETCS_Track_Packets.P74.Encode (TP, W, OK);
      Finish_Carry (1, 0, W, OK);
      Carry (1, 1, MA_Of ((1 => 3000)));
      TP.Q_TEXT := 0;
      TP.D_TEXTDISPLAY := 220;
      ETCS_Track_Packets.P74.Encode (TP, W2, OK);
      Finish_Carry (1, 1, W2, OK);
      Run_X (20_000);
      Count;
      while Train_Cm < 30_000 loop
         Step_X (50);
         Count;
      end loop;
      for I in 1 .. 5 loop
         Step_X (-50);
         Count;
      end loop;
      Ack (2, Ids (1));
      Step_X (-50);
      Count;
      Check (N = 1 and then EVC_Core.Brake_Commands.EB
               and then not EVC_Core.Brake_Commands.Ack_Required,
             "held text before a brake request: the first text shown and "
             & "acknowledged rolling back under the emergency brake, got"
             & N'Image & EVC_Core.Brake_Commands.EB'Image
             & EVC_Core.Brake_Commands.Ack_Required'Image
             & Train_Cm'Image & Ids (1)'Image);
      Feed_X (3_300);
      Sample (0);
      Cycle_X;
      Count;
      Wait (1500);
      Check (EVC_Core.Brake_Commands.Ack_Required and then N = 2
               and then (Req_At = 0 or else Req_At > Shown_At (2)),
             "held text before a brake request: the second text, started "
             & "and held inside the 1 s after the first's acknowledgement, "
             & "reaches the DMI before the brake's release request "
             & "(ERA_ERTMS_015560 5.4.1.9), got"
             & N'Image & Shown_At (2)'Image & Req_At'Image
             & Ids (1)'Image & EVC_Text_Messages.Displayed'Image);
      Ack (2, Ids (2));
      Stand_X (100);
      Count;
      declare
         Acked_At : constant Natural := Cycles;
      begin
         Wait (500);
         Check (Req_At = Acked_At
                  and then EVC_Core.Brake_Commands.Ack_Required,
                "held text before a brake request: the request sent in the "
                & "cycle the text's acknowledgement is taken, got"
                & Acked_At'Image & Req_At'Image);
      end;
      Ack (5, 0);
      Wait (500);
      Check (not EVC_Core.Brake_Commands.Ack_Required
               and then not EVC_Core.Brake_Commands.EB,
             "held text before a brake request: the brake released by the "
             & "request's acknowledgement (3.14.1.9), got "
             & EVC_Core.Brake_Commands.Ack_Required'Image
             & EVC_Core.Brake_Commands.EB'Image);
      Speed_Cms := Saved;
   end Scenario_Text_Held_Before_Brake_Ack;

   --  The two texts of Scenario_Text_Held_Before_Brake_Ack, the first
   --  not acknowledged: the train rolls back from 300 m under the
   --  protection's emergency brake and stops, the brake asks its release
   --  while the first text is shown (the request kept back behind it),
   --  then the odometer counts the train over 320 m and the second text
   --  starts after the request (held behind the first). By the triggers
   --  (DMI 5.4.1.9) the request goes once the first is acknowledged, the
   --  second text waits behind the request (5.4.1.9.1 6)) and is sent 1 s
   --  after the request's acknowledgement
   procedure Scenario_Text_After_Brake_Request is
      TP       : ETCS_Track_Packets.P74.Packet_T;
      W, W2    : Writer_T;
      OK       : Boolean;
      Saved    : constant Unsigned_16 := Speed_Cms;
      N        : Natural := 0;
      Ids      : array (1 .. 2) of Unsigned_16 := (others => 0);
      Shown_At : array (1 .. 2) of Natural := (others => 0);
      Cycles   : Natural := 0;
      Req_At   : Natural := 0;
      procedure Count is
      begin
         Cycles := Cycles + 1;
         if Find_DMI (EVC_DMI_Port.MSG_TEXT) /= 0 and then N < 2 then
            N := N + 1;
            Ids (N) := Unsigned_16 (DMI_Byte (EVC_DMI_Port.MSG_TEXT, 6)
                                    + DMI_Byte (EVC_DMI_Port.MSG_TEXT, 7)
                                      * 256);
            Shown_At (N) := Cycles;
         end if;
         if Req_At = 0 and then Status_Brake = 2 then
            Req_At := Cycles;
         end if;
      end Count;
      procedure Wait (Ms : Natural) is
      begin
         for C in 1 .. Ms / 100 loop
            Stand_X (100);
            Count;
         end loop;
      end Wait;
      procedure Ack (Kind : Byte; Id : Unsigned_16) is
      begin
         Input (DMI, (16#40#, 5, 0, 0, 0, 2, Kind, 0, Byte (Id mod 256),
                      0));
      end Ack;
   begin
      Start_X;
      Speed_Cms := 500;
      Add_Group (Group (10, 100));
      TP.Q_DIR := 2;
      TP.Q_SCALE := 1;
      TP.Q_TEXT := 1;
      TP.D_TEXTDISPLAY := 150;
      TP.L_TEXTDISPLAY := 1000;
      TP.T_TEXTDISPLAY := 1023;
      TP.M_MODETEXTDISPLAY := 15;
      TP.M_LEVELTEXTDISPLAY := 4;
      TP.M_MODETEXTDISPLAY_2 := 15;
      TP.M_LEVELTEXTDISPLAY_2 := 4;
      TP.Q_TEXTCONFIRM := 1;
      TP.Has_Q_CONFTEXTDISPLAY := True;
      Carry (1, 0, SSP ((1 => (0, 100, False))));
      Carry (1, 0, Grad ((1 => (0, 0))));
      ETCS_Track_Packets.P74.Encode (TP, W, OK);
      Finish_Carry (1, 0, W, OK);
      Carry (1, 1, MA_Of ((1 => 3000)));
      TP.Q_TEXT := 0;
      TP.D_TEXTDISPLAY := 220;
      ETCS_Track_Packets.P74.Encode (TP, W2, OK);
      Finish_Carry (1, 1, W2, OK);
      Run_X (20_000);
      Count;
      while Train_Cm < 30_000 loop
         Step_X (50);
         Count;
      end loop;
      for I in 1 .. 6 loop
         Step_X (-50);
         Count;
      end loop;
      Sample (0);
      Cycle_X;
      Count;
      Wait (1000);
      Check (N = 1 and then EVC_Core.Brake_Commands.Ack_Required
               and then Req_At = 0,
             "text before a brake request: the first text shown, the "
             & "brake asks its release at standstill, the request kept "
             & "back behind the text, got" & N'Image
             & EVC_Core.Brake_Commands.Ack_Required'Image & Req_At'Image
             & Train_Cm'Image);
      Feed_X (3_300);
      Sample (0);
      Cycle_X;
      Count;
      Wait (1500);
      Check (N = 1 and then Req_At = 0
               and then EVC_Text_Messages.Ack_Awaited,
             "text before a brake request: the second text started after "
             & "the request, held behind the first, got" & N'Image
             & Req_At'Image & Train_Cm'Image);
      Ack (2, Ids (1));
      Stand_X (100);
      Count;
      declare
         Acked_At : constant Natural := Cycles;
      begin
         Wait (1500);
         Check (Req_At = Acked_At and then N = 1,
                "text before a brake request: the request sent in the "
                & "cycle the first text's acknowledgement is taken, the "
                & "second text held behind it (DMI 5.4.1.9, 5.4.1.9.1 6)), "
                & "got" & Acked_At'Image & Req_At'Image & N'Image
                & Shown_At (2)'Image);
      end;
      Ack (5, 0);
      Stand_X (100);
      Count;
      declare
         Released_At : constant Natural := Cycles;
      begin
         Wait (1500);
         Check (not EVC_Core.Brake_Commands.Ack_Required and then N = 2
                  and then Shown_At (2) >= Released_At + 9,
                "text before a brake request: the brake released by the "
                & "request's acknowledgement, the second text sent 1 s "
                & "after it, got" & EVC_Core.Brake_Commands.Ack_Required'Image
                & N'Image & Released_At'Image & Shown_At (2)'Image);
      end;
      Speed_Cms := Saved;
   end Scenario_Text_After_Brake_Request;

   --  A.3.5.1 7th bullet: a powerless section with the pantograph to be
   --  lowered from 1100 to 1300 m (the group 10 at 100 m); the train rolls
   --  back 1.5 m in rear of the location where "Lowered pantograph" is
   --  shown (5.18.2.3), of the one where "Raise pantograph" is shown
   --  (5.18.2.5) and of the one where the remaining distance to the start
   --  stops being generated to the train interface (5.20.2.4), and comes
   --  forward again each time: no indication reverted nor shown again, no
   --  record of the track condition again, the distance not generated
   --  again
   procedure Scenario_Track_Condition_Roll_Back is
      None  : constant Integer_64 := Integer_64 (EVC_Ports.TIU_TC_None);
      Saved : constant Unsigned_16 := Speed_Cms;
      Seen  : array (0 .. 15) of Natural := (others => 0);
      Held  : Boolean := True;
      Bad   : Integer_64 := 0;
      X     : Integer_64;

      --  The remaining distance to the start of the pantograph item of
      --  the cycle's TIU track condition output (-1: no such item)
      function To_Start return Integer_64 is
         R : Integer_64 := -1;
      begin
         for I in 1 .. Rec_Count loop
            if Recs (I).Port = TIU
              and then Byte_At (I, 1) = Natural (EVC_Ports.TIU_TC_Tag)
            then
               R := -1;
               for K in 0 .. Byte_At (I, 3) - 1 loop
                  if Byte_At (I, 4 + 12 * K) = 1 then
                     R := 0;
                     for B in reverse 0 .. 3 loop
                        R := R * 256 + Integer_64 (Byte_At (I, 6 + 12 * K + B));
                     end loop;
                  end if;
               end loop;
            end if;
         end loop;
         return R;
      end To_Start;

      procedure Track is
         P : T68.Packet_T;
      begin
         Start_X;
         Add_Group (Group (10, 100));
         P.Q_DIR := 1;
         P.Q_SCALE := 1;
         P.Q_TRACKINIT := 0;
         P.Has_D_TRACKCOND := True;
         P.D_TRACKCOND := 1000;
         P.L_TRACKCOND := 200;
         P.M_TRACKCOND := 3;         -- powerless section, lower pantograph
         P.N_ITER := 0;
         Carry (1, 0, SSP ((1 => (0, 100, False))));
         Carry (1, 0, Grad ((1 => (0, 0))));
         Carry (1, 0, P);
         Carry (1, 1, MA_Of ((1 => 3000)));
         Run_X (100_000);
      end Track;

      procedure Keep_Records is
      begin
         for K in Seen'Range loop
            Seen (K) := JRU_TCs (K);
         end loop;
      end Keep_Records;

      function Same_Records return Boolean is
        (for all K in Seen'Range => Seen (K) = JRU_TCs (K));

      --  50 cm a cycle to To; in every cycle the symbol Kept shown (0:
      --  none), the
      --  symbol Gone not, the distance to the start not generated when
      --  Distance_Gone (Held)
      procedure Go_To (To : Integer_64; Kept, Gone : Natural;
                       Distance_Gone : Boolean := False) is
      begin
         while Train_Cm /= To loop
            Step_X (if To > Train_Cm then 50 else -50);
            Held := Held and then (Kept = 0 or else TC_Shows (Kept))
              and then not TC_Shows (Gone)
              and then (not Distance_Gone or else To_Start = None);
            if not Held and then Bad = 0 then
               Bad := Train_Cm;
            end if;
         end loop;
      end Go_To;
   begin
      Speed_Cms := 500;
      Track;
      Check (TC_Shows (3), "track condition roll back: announced (5.18.2.2)");
      while not TC_Shows (1) and then Train_Cm < 115_000 loop
         Step_X (50);
      end loop;
      X := Train_Cm;
      Check (TC_Shows (1) and then not TC_Shows (3),
             "track condition roll back: lowered pantograph at the start "
             & "(5.18.2.3), at" & X'Image);
      Keep_Records;
      Go_To (X - 150, Kept => 1, Gone => 3);
      Go_To (X + 500, Kept => 1, Gone => 3);
      Check (Held and then Same_Records,
             "track condition roll back: 1.5 m in rear of the start and "
             & "forward again, the announcement not shown again, no record "
             & "(A.3.5.1 7th bullet), got" & Held'Image
             & Same_Records'Image & Bad'Image);
      Held := True;
      Bad := 0;
      while not TC_Shows (5) and then Train_Cm < 135_000 loop
         Step_X (50);
      end loop;
      X := Train_Cm;
      Check (TC_Shows (5) and then not TC_Shows (1),
             "track condition roll back: raise pantograph at the end "
             & "(5.18.2.5), at" & X'Image);
      Keep_Records;
      Go_To (X - 150, Kept => 5, Gone => 1);
      Go_To (X + 500, Kept => 5, Gone => 1);
      Check (Held and then Same_Records,
             "track condition roll back: 1.5 m in rear of the end and "
             & "forward again, the lowered pantograph not shown again, no "
             & "record (A.3.5.1 7th bullet), got" & Held'Image
             & Same_Records'Image & Bad'Image);
      Held := True;
      Bad := 0;

      --  the train interface: the distance to the start ends with the
      --  min safe rear end at the start
      Track;
      while To_Start /= None and then Train_Cm < 160_000 loop
         Step_X (50);
      end loop;
      X := Train_Cm;
      Check (To_Start = None,
             "track condition roll back: the distance to the start no "
             & "longer generated (5.20.2.4), at" & X'Image);
      Keep_Records;
      Go_To (X - 150, Kept => 0, Gone => 3, Distance_Gone => True);
      Go_To (X + 500, Kept => 0, Gone => 3, Distance_Gone => True);
      Check (Held and then Same_Records,
             "track condition roll back: 1.5 m in rear of the rear end's "
             & "location and forward again, the distance to the start not "
             & "generated again, no record (A.3.5.1 7th bullet), got" & Held'Image
             & Same_Records'Image & Bad'Image);
      Speed_Cms := Saved;
   end Scenario_Track_Condition_Roll_Back;

   --  A.3.5.1 12th bullet: the End Section timer (20 s from 500 m, the EOA
   --  at 800 m, 3.8.4.1.1) and the Overlap timer (20 s from 600 m, the
   --  EOA at 800 m, 3.8.4.4.1), each started by the max safe front end;
   --  the train at 18 km/h, 50 cm a cycle, rolls back 1.5 m in rear of
   --  the location where the timer started and comes forward 5 m: the
   --  timer neither restarted nor stopped, its time-out at the same cycle
   --  as without the roll back
   procedure Scenario_MA_Timers_Roll_Back is
      Saved : constant Unsigned_16 := Speed_Cms;
      C1, C2 : Natural;
      S1, S2 : Boolean;

      --  Overlap: the Overlap timer, else the End Section timer; with
      --  Roll the roll back once the timer runs; Cycles, the cycles from
      --  its start to its time-out, Same, the timer running with the same
      --  start after the roll back
      procedure Run (Overlap, Roll : Boolean;
                     Cycles : out Natural; Same : out Boolean) is
         M       : T12.Packet_T := MA_Of ((500, 200));
         X       : Integer_64;
         Started : Unsigned_64;

         function Running return Boolean is
           (if Overlap then MAu.MA.OL_Timer.Running and then MAu.MA.Has_OL
            else MAu.MA.End_Timer.Running and then not MAu.MA.Withdrawn);

         function Start return Unsigned_64 is
           (if Overlap then MAu.MA.OL_Timer.Started
            else MAu.MA.End_Timer.Started);

         procedure Go (Step : Integer_64) is
         begin
            Step_X (Step);
            Cycles := Cycles + 1;
         end Go;
      begin
         Cycles := 0;
         Start_X;
         Add_Group (Group (10, 100));
         Carry (1, 0, SSP ((1 => (0, 100, False))));
         Carry (1, 0, Grad ((1 => (0, 0))));
         if Overlap then
            M.Q_OVERLAP := 1;
            M.Has_D_STARTOL := True;
            M.D_STARTOL := 200;
            M.T_OL := 20;
            M.D_OL := 100;
            M.V_RELEASEOL := 127;
         else
            M.Q_ENDTIMER := 1;
            M.Has_T_ENDTIMER := True;
            M.T_ENDTIMER := 20;
            M.D_ENDTIMERSTARTLOC := 300;
         end if;
         Carry (1, 1, M);
         Run_X (45_000);
         while not Running and then Train_Cm < 70_000 loop
            Step_X (50);
         end loop;
         X := Train_Cm;
         Started := Start;
         if Roll then
            while Train_Cm > X - 150 loop
               Go (-50);
            end loop;
            while Train_Cm < X + 500 loop
               Go (50);
            end loop;
         end if;
         Same := Running and then Start = Started;
         while Running and then Cycles < 2_000 loop
            Go (50);
         end loop;
      end Run;
   begin
      Speed_Cms := 500;
      Run (Overlap => False, Roll => False, Cycles => C1, Same => S1);
      Run (Overlap => False, Roll => True, Cycles => C2, Same => S2);
      Check (S1 and then S2 and then C1 = C2 and then C1 < 2_000,
             "MA timers roll back: the End Section timer neither restarted "
             & "nor stopped by a roll back 1.5 m in rear of its start "
             & "location, its time-out at the same cycle (A.3.5.1 12th "
             & "bullet, 3.8.4.1.1), got" & S2'Image & C1'Image & C2'Image);
      Run (Overlap => True, Roll => False, Cycles => C1, Same => S1);
      Run (Overlap => True, Roll => True, Cycles => C2, Same => S2);
      Check (S1 and then S2 and then C1 = C2 and then C1 < 2_000,
             "MA timers roll back: the Overlap timer neither restarted nor "
             & "stopped by a roll back 1.5 m in rear of its start location, "
             & "its time-out at the same cycle (A.3.5.1 12th bullet, "
             & "3.8.4.4.1), got" & S2'Image & C1'Image & C2'Image);
      Speed_Cms := Saved;
   end Scenario_MA_Timers_Roll_Back;

   --  A.3.5.1 11th bullet: a level crossing not protected from 400 to
   --  420 m (the group 10 at 100 m, V_LX 20 km/h); its start a temporary
   --  EOA and SvL (5.16.1.1) substituted by its speed restriction, with
   --  the stopping not required at 18 km/h (5.16.3.2) and, on a second
   --  track, stopped in the stopping area (5.16.2.1); the train rolls back
   --  1.5 m in rear of the location of the substitution and of the start
   --  and comes forward again: the temporary EOA not supervised again, no
   --  trip; past the end, a roll back 1.5 m in rear of it shows the
   --  status again (A.3.5.1.1 2nd example, 5.16.1.5) with the restriction
   --  in the MRSP
   procedure Scenario_LX_Roll_Back is
      Saved   : constant Unsigned_16 := Speed_Cms;
      Changes : Natural := 0;
      Temps   : Natural := 0;
      X       : Integer_64;

      function LX_Shown return Boolean is
      begin
         for I in 1 .. SI.Track_Cond_Count loop
            if SI.Track_Cond_List (I).Kind = 38 then
               return True;
            end if;
         end loop;
         return False;
      end LX_Shown;

      function LX_In_MRSP return Boolean is
      begin
         for K in 1 .. SI.Current.MRSP.Count loop
            if SI.Current.MRSP.Segments (K).Speed = 555 then
               return True;
            end if;
         end loop;
         return False;
      end LX_In_MRSP;

      --  the mode changes and the cycles with a temporary EOA counted
      procedure Step_Counted (Step : Integer_64) is
      begin
         Step_X (Step);
         if EVC_Core.Mode /= M_FS then
            Changes := Changes + 1;
         end if;
         if SI.Current.Temporary.Present then
            Temps := Temps + 1;
         end if;
      end Step_Counted;

      procedure Go_To (To : Integer_64) is
      begin
         while Train_Cm /= To loop
            Step_Counted (if To > Train_Cm then 50 else -50);
         end loop;
      end Go_To;

      procedure Lay (Stop : Boolean) is
         LX : T88.Packet_T;
      begin
         Start_X;
         Speed_Cms := 500;
         Add_Group (Group (10, 100));
         LX.Q_DIR := 1;
         LX.Q_SCALE := 1;
         LX.NID_LX := 3;
         LX.D_LX := 300;
         LX.L_LX := 20;
         LX.Q_LXSTATUS := 1;
         LX.Has_V_LX := True;
         LX.V_LX := 4;
         LX.Q_STOPLX := (if Stop then 1 else 0);
         LX.Has_L_STOPLX := Stop;
         LX.L_STOPLX := (if Stop then 30 else 0);
         Carry (1, 0, SSP ((1 => (0, 100, False))));
         Carry (1, 0, Grad ((1 => (0, 0))));
         Carry (1, 0, LX);
         Carry (1, 1, MA_Of ((1 => 3000)));
         Run_X (20_000);
         Changes := 0;
         Temps := 0;
      end Lay;
   begin
      --  5.16.3.2: at or below V_LX at the location of the Permitted
      --  speed supervision limit for V_LX
      Lay (Stop => False);
      Check (EVC_Core.Mode = M_FS and then SI.Current.Temporary.Present
             and then not TD.LX (1).Released,
             "LX roll back: the start a temporary EOA (5.16.1.1)");
      while not TD.LX (1).Released and then Train_Cm < 41_000 loop
         Step_Counted (50);
      end loop;
      --  the snapshot of the next cycle without the temporary EOA
      X := Train_Cm;
      Step_Counted (50);
      Check (TD.LX (1).Released and then X < 40_000
             and then not SI.Current.Temporary.Present and then LX_In_MRSP
             and then LX_Shown,
             "LX roll back: substituted by the LX speed restriction before "
             & "the start (5.16.3.2), at" & X'Image & " "
             & SI.Current.Temporary.Present'Image & " "
             & LX_In_MRSP'Image & " " & LX_Shown'Image & " "
             & TD.LX (1).Indicated'Image);
      Temps := 0;
      Go_To (X - 150);
      Go_To (40_500);
      Go_To (40_000 - 150);
      Go_To (40_500);
      Check (TD.LX (1).Released and then Temps = 0 and then Changes = 0
             and then LX_In_MRSP and then LX_Shown,
             "LX roll back: 1.5 m in rear of the substitution and of the "
             & "start and forward again, no temporary EOA again, no trip "
             & "(A.3.5.1 11th bullet), got" & Temps'Image & Changes'Image);
      while LX_Shown and then Train_Cm < 46_000 loop
         Step_Counted (50);
      end loop;
      X := Train_Cm;
      Check (not LX_Shown and then X > 42_000 and then Changes = 0,
             "LX roll back: the status ends once the min safe front end "
             & "passed the end (5.16.1.5), at" & X'Image);
      Go_To (X - 150);
      Check (LX_Shown and then LX_In_MRSP and then Temps = 0,
             "LX roll back: 1.5 m in rear of the end, the status shown "
             & "again and the restriction in the MRSP (A.3.5.1.1, 5.16.1.5)");
      Go_To (X + 500);
      Check (not LX_Shown and then Temps = 0 and then Changes = 0,
             "LX roll back: forward past the end again, the status ended");

      --  5.16.2.1: stopped with the estimated front end in the stopping
      --  area (370 to 400 m)
      Lay (Stop => True);
      Go_To (37_500);
      Speed_Cms := 100;
      while Train_Cm < 39_000 loop
         Step_X (10);
      end loop;
      Speed_Cms := 0;
      Stand_X (1_000);
      X := Train_Cm;
      Check (TD.LX (1).Released and then not SI.Current.Temporary.Present
             and then LX_In_MRSP,
             "LX roll back: stopped in the stopping area, substituted "
             & "(5.16.2.1)");
      Speed_Cms := 500;
      Temps := 0;
      Changes := 0;
      Go_To (X - 150);
      Go_To (40_500);
      Go_To (40_000 - 150);
      Go_To (40_500);
      Check (TD.LX (1).Released and then Temps = 0 and then Changes = 0
             and then LX_In_MRSP,
             "LX roll back: stopping required, 1.5 m in rear of the "
             & "location of the stop and of the start and forward again, no "
             & "temporary EOA again, no trip (A.3.5.1 11th bullet), got"
             & Temps'Image & Changes'Image);
      Speed_Cms := Saved;
   end Scenario_LX_Roll_Back;

   --  A relocation in rear of a location passed (A.3.5.1, 3.6.4.2.5 a)):
   --  the group 10 at 100 m links the group 20 at 300 m (Q_LOCACC 12 m,
   --  the accuracy of the unlinked group 10 by default), the odometer
   --  over-reading by 2 % without a confidence interval of its own, so
   --  that the group 20 is read 6 m beyond its linked location and its
   --  reading puts the estimated, min and max safe front ends 6 m back
   --  against the locations referred to the group 10; the train at
   --  18 km/h, the SSP, the gradient and an MA of 3000 m carried by the
   --  group 10, before which the caller's packets are carried; Lay_Run
   --  then runs the train to 150 m
   procedure Lay_Relocating is
   begin
      Start_X;
      Speed_Cms := 500;
      Add_Group (With_Links (Group (10, 100),
                             Link_To ((1 => 300), (1 => 20), Locacc => 12)));
      Add_Group (Group (20, 400));
      Carry (1, 0, SSP ((1 => (0, 100, False))));
      Carry (1, 0, Grad ((1 => (0, 0))));
      Carry (1, 1, MA_Of ((1 => 3000)));
   end Lay_Relocating;

   procedure Lay_Run is
   begin
      Run_X (15_000);
      Error_Per_Mille := 20;
      Bound_Per_Mille := 0;
   end Lay_Run;

   --  A.3.5.1 4th bullet over a relocation: an On Sight mode profile from
   --  200 to 296 m of the group 10 (300 to 396 m), its end passed by the
   --  min safe front end before the group 20 is read by the over-read,
   --  then ahead of it again by the relocation on the group 20: FS kept, no
   --  second transition, no acknowledgement asked (Lay_Relocating)
   procedure Scenario_Mode_Profile_Relocated is
      MP      : T80.Packet_T;
      Saved   : constant Unsigned_16 := Speed_Cms;
      Changes : Natural := 0;
      Asked   : Natural := 0;
      Last    : Mode_T;
      X       : Integer_64;
      Gap     : Integer_64;

      procedure Step_Counted is
      begin
         Step_X (50);
         for I in 1 .. EVC_Procedures.Event_Count loop
            if EVC_Procedures.Event (I).Kind
                 = EVC_Procedures.Event_Ack_Request
            then
               Asked := Asked + 1;
            end if;
         end loop;
         if EVC_Core.Mode /= Last then
            Changes := Changes + 1;
            Last := EVC_Core.Mode;
         end if;
      end Step_Counted;
   begin
      Lay_Relocating;
      MP.Q_DIR := 1;
      MP.Q_SCALE := 1;
      MP.D_MAMODE := 200;
      MP.M_MAMODE := 0;
      MP.V_MAMODE := 127;
      MP.L_MAMODE := 96;
      MP.L_ACKMAMODE := 100;
      MP.Q_MAMODE := 1;
      Carry (1, 1, MP);
      Lay_Run;
      Last := EVC_Core.Mode;
      while EVC_Core.Mode = M_FS and then Train_Cm < 35_000 loop
         Step_Counted;
      end loop;
      Input (DMI, (16#40#, 5, 0, 0, 0, 2, 1, 0, 0, 0));
      Step_Counted;
      Check (EVC_Core.Mode = M_OS and then not EVC_Procedures.Ack_Requested,
             "mode profile relocated: OS at the start, acknowledged");
      Changes := 0;
      Asked := 0;
      while EVC_Core.Mode = M_OS and then Train_Cm < 41_000 loop
         Step_Counted;
      end loop;
      X := Train_Cm;
      Check (EVC_Core.Mode = M_FS and then Changes = 1
             and then Natural (Pos.SOLR.Id.NID_BG) = 10
             and then MAu.Mode_Profiles (1).Used,
             "mode profile relocated: FS at the end passed by the min safe "
             & "front end before the group 20 (4.6.3 [75]), at" & X'Image);
      Changes := 0;
      while Natural (Pos.SOLR.Id.NID_BG) /= 20 and then Train_Cm < 41_000
      loop
         Step_Counted;
      end loop;
      Gap := Min_X (MAu.Mode_Profiles (1).Finish)
        - Integer_64 (SI.Current.Train.Min_Safe_Front);
      Check (Natural (Pos.SOLR.Id.NID_BG) = 20 and then Gap > 0,
             "mode profile relocated: the min safe front end in rear of "
             & "the end after the relocation on the group 20 (3.6.4.2.5 a)), "
             & "by" & Gap'Image & " cm");
      while Train_Cm < 42_000 loop
         Step_Counted;
      end loop;
      Check (EVC_Core.Mode = M_FS and then Changes = 0 and then Asked = 0,
             "mode profile relocated: FS kept in rear of the end and "
             & "forward over it again, no second transition, no "
             & "acknowledgement asked (A.3.5.1 4th bullet), got"
             & Changes'Image & Asked'Image);
      Speed_Cms := Saved;
   end Scenario_Mode_Profile_Relocated;

   --  A.3.5.1 4th bullet over a relocation, the beginning of a Limited
   --  Supervision mode profile: from 320 m of the group 10 (420 m) over
   --  200 m, acknowledged in its area, LS entered when the max safe front
   --  end reaches the beginning before the group 20 is read by the
   --  over-read; the relocation on the group 20 puts the max safe front
   --  end in rear of the beginning again: LS kept, no transition back to
   --  FS, none again nor an acknowledgement asked by the forward movement
   --  over the beginning (Lay_Relocating)
   procedure Scenario_LS_Profile_Relocated is
      MP      : T80.Packet_T;
      Saved   : constant Unsigned_16 := Speed_Cms;
      Changes : Natural := 0;
      Asked   : Natural := 0;
      Last    : Mode_T;
      X       : Integer_64;
      Gap     : Integer_64;

      procedure Step_Counted is
      begin
         Step_X (50);
         for I in 1 .. EVC_Procedures.Event_Count loop
            if EVC_Procedures.Event (I).Kind
                 = EVC_Procedures.Event_Ack_Request
            then
               Asked := Asked + 1;
            end if;
         end loop;
         if EVC_Core.Mode /= Last then
            Changes := Changes + 1;
            Last := EVC_Core.Mode;
         end if;
      end Step_Counted;
   begin
      Lay_Relocating;
      MP.Q_DIR := 1;
      MP.Q_SCALE := 1;
      MP.D_MAMODE := 320;
      MP.M_MAMODE := 2;
      MP.V_MAMODE := 127;
      MP.L_MAMODE := 200;
      MP.L_ACKMAMODE := 100;
      MP.Q_MAMODE := 0;
      Carry (1, 1, MP);
      Lay_Run;
      Last := EVC_Core.Mode;
      while not EVC_Procedures.Ack_Requested and then Train_Cm < 38_000 loop
         Step_Counted;
      end loop;
      Input (DMI, (16#40#, 5, 0, 0, 0, 2, 1, 0, 0, 0));
      Step_Counted;
      while EVC_Core.Mode = M_FS and then Train_Cm < 41_000 loop
         Step_Counted;
      end loop;
      X := Train_Cm;
      Check (EVC_Core.Mode = M_LS and then Natural (Pos.SOLR.Id.NID_BG) = 10
             and then MAu.Mode_Profiles (1).Used,
             "LS profile relocated: LS at the beginning reached by the max "
             & "safe front end before the group 20 (4.6.3 [72], [73]), at"
             & X'Image & " " & EVC_Core.Mode'Image);
      Changes := 0;
      Asked := 0;
      while Natural (Pos.SOLR.Id.NID_BG) /= 20 and then Train_Cm < 41_000
      loop
         Step_Counted;
      end loop;
      Gap := Min_X (MAu.Mode_Profiles (1).Start)
        - Integer_64 (SI.Current.Train.Max_Safe_Front);
      Check (Natural (Pos.SOLR.Id.NID_BG) = 20 and then Gap > 0,
             "LS profile relocated: the max safe front end in rear of the "
             & "beginning after the relocation on the group 20 (3.6.4.2.5 "
             & "a)), by" & Gap'Image & " cm");
      while Train_Cm < 43_000 loop
         Step_Counted;
      end loop;
      Check (EVC_Core.Mode = M_LS and then Changes = 0 and then Asked = 0,
             "LS profile relocated: LS kept in rear of the beginning and "
             & "forward over it again, no transition back nor a second one, "
             & "no acknowledgement asked (A.3.5.1 4th bullet), got"
             & Changes'Image & Asked'Image);
      Speed_Cms := Saved;
   end Scenario_LS_Profile_Relocated;

   --  A.3.5.1 7th bullet over a relocation: a powerless section with the
   --  pantograph to be lowered from 322.5 to 422.5 m of the group 10
   --  (422.5 to 522.5 m), its start reached by the max safe front end
   --  before the group 20 is read by the over-read, then ahead of it
   --  again by the
   --  relocation on the group 20: "Lowered pantograph" kept, the
   --  announcement not shown again, no record of the track condition
   --  again (Lay_Relocating)
   procedure Scenario_Track_Condition_Relocated is
      Saved : constant Unsigned_16 := Speed_Cms;
      P     : T68.Packet_T;
      Seen  : array (0 .. 15) of Natural := (others => 0);
      Held  : Boolean := True;
      X     : Integer_64;
      Gap   : Integer_64;
   begin
      Lay_Relocating;
      P.Q_DIR := 1;
      P.Q_SCALE := 0;
      P.Q_TRACKINIT := 0;
      P.Has_D_TRACKCOND := True;
      P.D_TRACKCOND := 3_225;
      P.L_TRACKCOND := 1_000;
      P.M_TRACKCOND := 3;
      P.N_ITER := 0;
      Carry (1, 0, P);
      Lay_Run;
      Run_X (35_000);
      Check (TC_Shows (3), "track condition relocated: announced (5.18.2.2)");
      while not TC_Shows (1) and then Train_Cm < 41_000 loop
         Step_X (50);
      end loop;
      X := Train_Cm;
      Check (TC_Shows (1) and then not TC_Shows (3)
             and then Natural (Pos.SOLR.Id.NID_BG) = 10,
             "track condition relocated: lowered pantograph at the start "
             & "reached by the max safe front end before the group 20 "
             & "(5.18.2.3), at" & X'Image);
      for K in Seen'Range loop
         Seen (K) := JRU_TCs (K);
      end loop;
      while Natural (Pos.SOLR.Id.NID_BG) /= 20 and then Train_Cm < 41_000
      loop
         Step_X (50);
         Held := Held and then TC_Shows (1) and then not TC_Shows (3);
      end loop;
      Gap := Max_X (TCo.Conditions.List (1).Start)
        - Integer_64 (SI.Current.Train.Max_Safe_Front);
      Check (Natural (Pos.SOLR.Id.NID_BG) = 20 and then Gap > 0,
             "track condition relocated: the max safe front end in rear of "
             & "the start after the relocation on the group 20 "
             & "(3.6.4.2.5 a)), by" & Gap'Image & " cm");
      while Train_Cm < 42_000 loop
         Step_X (50);
         Held := Held and then TC_Shows (1) and then not TC_Shows (3);
      end loop;
      Check (Held and then (for all K in Seen'Range => Seen (K) = JRU_TCs (K)),
             "track condition relocated: the lowered pantograph kept in "
             & "rear of the start and forward over it again, the "
             & "announcement not shown again, no record (A.3.5.1 7th "
             & "bullet), got" & Held'Image);
      Speed_Cms := Saved;
   end Scenario_Track_Condition_Relocated;

   --  A.3.5.1 11th bullet over a relocation: a level crossing not
   --  protected from 280 to 296 m of the group 10 (380 to 396 m, V_LX
   --  20 km/h, stopping not required), its start substituted by its speed
   --  restriction (5.16.3.2) and its end passed by the min safe front end
   --  before the group 20 is read by the over-read; the relocation on the
   --  group 20 puts the min safe front end in rear of the end again: the
   --  substitution not reverted (no temporary EOA, no trip), the status
   --  and the restriction back as A.3.5.1.1 2nd example says (5.16.1.5),
   --  ended again by the forward movement (Lay_Relocating)
   procedure Scenario_LX_Relocated is
      LX      : T88.Packet_T;
      Saved   : constant Unsigned_16 := Speed_Cms;
      Changes : Natural := 0;
      Temps   : Natural := 0;
      X       : Integer_64;
      Gap     : Integer_64;

      function LX_Shown return Boolean is
        (for some I in 1 .. SI.Track_Cond_Count =>
           SI.Track_Cond_List (I).Kind = 38);

      function LX_In_MRSP return Boolean is
        (for some K in 1 .. SI.Current.MRSP.Count =>
           SI.Current.MRSP.Segments (K).Speed = 555);

      procedure Step_Counted is
      begin
         Step_X (50);
         if EVC_Core.Mode /= M_FS then
            Changes := Changes + 1;
         end if;
         if SI.Current.Temporary.Present then
            Temps := Temps + 1;
         end if;
      end Step_Counted;
   begin
      Lay_Relocating;
      LX.Q_DIR := 1;
      LX.Q_SCALE := 1;
      LX.NID_LX := 4;
      LX.D_LX := 280;
      LX.L_LX := 16;
      LX.Q_LXSTATUS := 1;
      LX.Has_V_LX := True;
      LX.V_LX := 4;
      LX.Q_STOPLX := 0;
      Carry (1, 1, LX);
      Lay_Run;
      while not TD.LX (1).Released and then Train_Cm < 38_000 loop
         Step_Counted;
      end loop;
      X := Train_Cm;
      Step_Counted;
      Check (TD.LX (1).Released and then X < 38_000
             and then not SI.Current.Temporary.Present and then LX_In_MRSP
             and then LX_Shown,
             "LX relocated: substituted by the LX speed restriction before "
             & "the start (5.16.3.2), at" & X'Image);
      Temps := 0;
      Changes := 0;
      while LX_Shown and then Train_Cm < 41_000 loop
         Step_Counted;
      end loop;
      X := Train_Cm;
      Check (not LX_Shown and then Natural (Pos.SOLR.Id.NID_BG) = 10,
             "LX relocated: the status ended by the min safe front end past "
             & "the end before the group 20 (5.16.1.5), at" & X'Image);
      while Natural (Pos.SOLR.Id.NID_BG) /= 20 and then Train_Cm < 41_000
      loop
         Step_Counted;
      end loop;
      Step_Counted;
      Gap := Min_X (TD.LX (1).Finish)
        - Integer_64 (SI.Current.Train.Min_Safe_Front);
      Check (Natural (Pos.SOLR.Id.NID_BG) = 20 and then Gap > 0
             and then LX_Shown and then LX_In_MRSP
             and then TD.LX (1).Released and then Temps = 0
             and then Changes = 0,
             "LX relocated: the min safe front end in rear of the end by"
             & Gap'Image & " cm after the relocation on the group 20, the "
             & "status and the restriction back (A.3.5.1.1), no temporary "
             & "EOA (A.3.5.1 11th bullet), got " & LX_Shown'Image & " "
             & LX_In_MRSP'Image & Temps'Image & Changes'Image);
      while Train_Cm < 42_000 loop
         Step_Counted;
      end loop;
      Check (not LX_Shown and then Temps = 0 and then Changes = 0,
             "LX relocated: forward past the end again, the status ended, "
             & "no temporary EOA, no trip, got" & Temps'Image
             & Changes'Image);
      Speed_Cms := Saved;
   end Scenario_LX_Relocated;

   --  3.12.2.3, 3.12.2.3.1, 3.12.2.4, 3.13.1.5: the route suitability
   --  data compared with the Train Data; the closest unsuitable
   --  location the temporary EOA and SvL; a change of the Train Data
   --  compared again
   procedure Scenario_Route_Suitability is
      RS   : T70.Packet_T;
      Cat  : EVC_Train_Data.Categories_T := EVC_Train_Data.Categories;
      Keep : constant EVC_Train_Data.Categories_T := Cat;
      Data : constant SIn.Train_Data_T := EVC_Train_Data.Data;
   begin
      Start_X;
      Add_Group (Group (10, 100));
      Add_Group (Group (20, 200));
      Add_Group (Group (30, 300));
      --  c) the train's axle load category A, the line C4 only, 300 m
      --  from the group; a) the loading gauge G1 accepted, 200 m on
      RS.Q_DIR := 1;
      RS.Q_SCALE := 1;
      RS.Has_D_SUITABILITY := True;
      RS.D_SUITABILITY := 300;
      RS.Q_SUITABILITY := 1;
      RS.Has_M_LINEAXLELOADCAT := True;
      RS.M_LINEAXLELOADCAT := 16#0040#;
      RS.N_ITER := 1;
      RS.D_SUITABILITY_List (1).D_SUITABILITY := 200;
      RS.D_SUITABILITY_List (1).Q_SUITABILITY := 0;
      RS.D_SUITABILITY_List (1).Has_M_LINEGAUGE := True;
      RS.D_SUITABILITY_List (1).M_LINEGAUGE := 16#03#;
      Carry (1, 0, SSP ((1 => (0, 100, False))));
      Carry (1, 0, Grad ((1 => (0, 0), 2 => (150, 1), 3 => (350, 2))));
      Carry (1, 0, RS);
      Carry (1, 1, MA_Of ((1 => 900)));
      Run_X (15_000);
      Check (TD.Unsuitable_Kind (1, Cat)
             and then not TD.Unsuitable_Kind (0, Cat)
             and then not TD.Unsuitable_Kind (2, Cat),
             "3.12.2.3 c): the axle load category not in the list, a): "
             & "the loading gauge in it");
      Check (SI.Current.Temporary.Present
             and then SI.Current.Temporary.EOA = 40_000
             and then SI.Current.Temporary.Has_SvL
             and then SI.Current.Temporary.SvL = 40_000,
             "3.12.2.4: the unsuitable location both temporary EOA and "
             & "SvL (3.13.1.5: the closer than the EOA)");
      Check (Plan_Frames > 0
             and then Plan_U16 (0)
                        = Natural ((40_000 - Integer_64
                                      (SI.Current.Train.Est_Front)) / 100),
             "planning: the temporary EOA, closer than the MA's, as the "
             & "EOA (3.15.10.5)");
      Check (SI.Planning.Gradient_Count = 2,
             "planning: the gradients up to the temporary EOA, the first "
             & "target at zero speed (3.15.10.4): the change at 250 m "
             & "shown, at 450 m not" & Natural'Image
               (SI.Planning.Gradient_Count));
      --  a change of the Train Data: C4 now, the location suitable
      Cat.Axle_Load := 6;
      EVC_Train_Data.Set (Data, Cat);
      Run_X (16_000);
      Check (not TD.Unsuitable_Kind (1, Cat)
             and then not SI.Current.Temporary.Present,
             "3.12.2.3: compared with the Train Data stored, again at "
             & "their change");
      --  a) the gauge GA only: G1 unsuitable at 600 m, the closest
      Cat.Loading_Gauge := 1;
      RS.N_ITER := 0;
      RS.D_SUITABILITY := 400;
      RS.Q_SUITABILITY := 0;
      RS.Has_M_LINEAXLELOADCAT := False;
      RS.Has_M_LINEGAUGE := True;
      RS.M_LINEGAUGE := 16#02#;
      Carry (2, 0, RS);
      Run_X (25_000);
      Check (TD.Unsuitable_Kind (0, Cat)
             and then SI.Current.Temporary.Present
             and then SI.Current.Temporary.EOA = 60_000,
             "3.12.2.3 a): the train's loading gauge not accepted");
      --  b) DC 3 kV where the engine accepts AC 25 kV only; 3.12.2.3.1:
      --  never unsuitable for an engine running without traction system
      RS.Q_SUITABILITY := 2;
      RS.Has_M_LINEGAUGE := False;
      RS.Has_M_VOLTAGE := True;
      RS.M_VOLTAGE := 3;
      RS.Has_NID_CTRACTION := True;
      RS.NID_CTRACTION := 15;
      Carry (3, 0, RS);
      Run_X (31_000);
      Check (TD.Unsuitable_Kind (2, Cat),
             "3.12.2.3 b): the traction system not accepted by the engine");
      Cat.Voltages := 3;
      Check (not TD.Unsuitable_Kind (2, Cat),
             "3.12.2.3.1: an engine able to run on a line not fitted with "
             & "any traction system: never unsuitable");
      Cat.Voltages := 2**3;
      Check (not TD.Unsuitable_Kind (2, Cat),
             "3.12.2.3 b): the traction system accepted by the engine");
      EVC_Train_Data.Set (Data, Keep);
   end Scenario_Route_Suitability;

   --  A.3.1: the information 300 m in rear of the min safe rear end is
   --  deleted, and its origin released
   procedure Scenario_Rear_Deletion is
   begin
      Start_X;
      Add_Group (Group (10, 100));
      Carry (1, 0, SSP ((1 => (0, 100, False), 2 => (100, 80, False),
                         3 => (100, 60, False))));
      Run_X (15_000);
      Check (TD.SSP.Count = 3 and then EVC_Origins.Used_Count = 1,
             "rear: stored, one origin");
      Run_X (70_000, 2000);
      Check (TD.SSP.Count = 3, "rear: kept up to 300 m in rear");
      Run_X (80_000, 2000);
      Check (TD.SSP.Count = 2,
             "rear: an element 300 m behind the min safe rear end deleted "
             & "(A.3.1)");
   end Scenario_Rear_Deletion;

   --  The seams of the two halves of E3 in the snapshot: the coverage of
   --  the gradient profile and the default gradient for TSR (3.13.4.1.3),
   --  Extra (the configuration, the trip margin of 3.13.9.4.8.2, the
   --  fields of E4 and E5 at their defaults), and the speed and distance
   --  monitoring on this snapshot
   procedure Scenario_Snapshot_Seams is
      DG : T141.Packet_T;
      G  : SIn.Gradient_Profile_T;
   begin
      Start_X;
      Add_Group (Group (10, 100));
      DG.Q_DIR := 1;
      DG.Q_GDIR := 0;
      DG.G_TSR := 12;
      Carry (1, 0, SSP ((1 => (0, 100, False))));
      Carry (1, 0, Grad ((1 => (0, -5), 2 => (3000, End_Mark))));
      Carry (1, 1, MA_Of ((1 => 3000)));
      Carry (1, 1, DG);
      Run_X (15_000);
      G := SI.Current.Gradients;
      Check (G.Count = 3
             and then not G.Covered (1) and then G.Segments (1).Gradient = 0
             and then G.Covered (2) and then G.Segments (2).Start = 10_000
             and then G.Segments (2).Gradient = -5
             and then not G.Covered (3) and then G.Segments (3).Start = 310_000
             and then G.Has_Default_TSR and then G.Default_TSR = -12,
             "snapshot: the gradient profile covers 100 m to 3100 m, the "
             & "default gradient for TSR beside it (3.13.4.1.3)");
      Check (SI.Current.MA.Present and then SI.Current.Supervise
             and then SI.Current.Extra.Config
                        = EVC_Core.Configuration.Supervision
             and then SI.Current.Extra.Trip_Margin
                        = 2 * Pos.SOLR.Locacc + 1_000 + 300_000 / 10
             and then SI.Current.Extra.T_MAR = 0
             and then not SI.Current.Extra.SR_Distance
             and then not SI.Current.Temporary.Present,
             "snapshot: Extra, the trip margin 2 Q_LOCACC + 10 m + 10 % of "
             & "the distance from the SOLR to the EOA (3.13.9.4.8.2)");
      Check (EVC_Core.Supervision.Active
             and then EVC_Core.Supervision.V_MRSP = 2_777
             and then EVC_SDM."=" (EVC_Core.Supervision.Monitoring,
                                   EVC_SDM.CSM),
             "the speed and distance monitoring runs on the snapshot of the "
             & "stored information: CSM at 100 km/h");
   end Scenario_Snapshot_Seams;

   --  A.3.5.1 12th bullet over a relocation: Lay_Relocating's track with
   --  an MA of 500 + 200 m from the group 10 whose End Section timer (20
   --  s, 3.8.4.1.1) starts 380 m in rear of the EOA, 320 m from the group
   --  10; the max safe front end starts it before the group 20 is read,
   --  the relocation on the group 20 puts that end in rear of the start
   --  location (the position report's D_LRBG + L_DOUBTOVER); forward
   --  again: the timer running with the same start, neither restarted nor
   --  stopped
   procedure Scenario_MA_Timers_Relocated is
      Saved   : constant Unsigned_16 := Speed_Cms;
      M       : T12.Packet_T := MA_Of ((500, 200));
      Started : Unsigned_64;
      Front   : Integer_64;

      --  the max safe front end in cm from the group 10 as the position
      --  report gives it, the group 20 counted at its linked 300 m
      function Max_From_10 return Integer_64 is
         D : constant Integer_64 :=
           Integer_64 (Pos.Position_Report (EVC_Core.Mode, L1).D_LRBG)
           + Integer_64 (Pos.Position_Report (EVC_Core.Mode, L1).L_DOUBTOVER);
         S : constant Integer_64 :=
           (case Natural (Pos.Position_Report (EVC_Core.Mode, L1).Q_SCALE) is
               when 0 => 10, when 1 => 100, when others => 1000);
      begin
         return D * S
           + (if Natural (Pos.SOLR.Id.NID_BG) = 20 then 30_000 else 0);
      end Max_From_10;

      function Running return Boolean is
        (MAu.MA.End_Timer.Running and then not MAu.MA.Withdrawn);
   begin
      Start_X;
      Speed_Cms := 500;
      Add_Group (With_Links (Group (10, 100),
                             Link_To ((1 => 300), (1 => 20), Locacc => 12)));
      Add_Group (Group (20, 400));
      Carry (1, 0, SSP ((1 => (0, 100, False))));
      Carry (1, 0, Grad ((1 => (0, 0))));
      M.Q_ENDTIMER := 1;
      M.Has_T_ENDTIMER := True;
      M.T_ENDTIMER := 20;
      M.D_ENDTIMERSTARTLOC := 380;
      Carry (1, 1, M);
      Lay_Run;
      while not Running and then Train_Cm < 41_000 loop
         Step_X (50);
      end loop;
      Started := MAu.MA.End_Timer.Started;
      Front := Max_From_10;
      Check (Running and then Natural (Pos.SOLR.Id.NID_BG) = 10
             and then Front >= 32_000,
             "MA timers relocated: the End Section timer started before the "
             & "group 20 is read, the max safe front end at" & Front'Image
             & " cm from the group 10");
      while Natural (Pos.SOLR.Id.NID_BG) /= 20 and then Train_Cm < 41_000
      loop
         Step_X (50);
      end loop;
      Front := Max_From_10;
      Check (Natural (Pos.SOLR.Id.NID_BG) = 20 and then Front < 32_000
             and then Running and then MAu.MA.End_Timer.Started = Started,
             "MA timers relocated: the max safe front end in rear of the "
             & "start location after the relocation on the group 20 "
             & "(3.6.4.2.5 a)), the timer kept (A.3.5.1 12th bullet), at"
             & Front'Image & " cm");
      while Train_Cm < 42_000 loop
         Step_X (50);
      end loop;
      Check (Running and then MAu.MA.End_Timer.Started = Started,
             "MA timers relocated: forward over the start location again, "
             & "the End Section timer neither restarted nor stopped "
             & "(A.3.5.1 12th bullet, 3.8.4.1.1)");
      Speed_Cms := Saved;
   end Scenario_MA_Timers_Relocated;

   --  The TSR of identity Id at D_M from the reference, L_M long, at Kmh
   function TSR_Packet (Id, D_M, L_M, Kmh : Natural) return T65.Packet_T is
      P : T65.Packet_T;
   begin
      P.Q_DIR := 1;
      P.Q_SCALE := 1;
      P.NID_TSR := ETCS_Variables.NID_TSR_T (Id);
      P.D_TSR := ETCS_Variables.D_TSR_T (D_M);
      P.L_TSR := ETCS_Variables.L_TSR_T (L_M);
      P.Q_FRONT := 1;
      P.V_TSR := ETCS_Variables.V_TSR_T (Kmh / 5);
      return P;
   end TSR_Packet;

   --  Packet 136 naming the group NID_BG in the telegram of balise K of
   --  group G, after the packets carried before
   procedure Carry_136 (G : Positive; K : Natural; NID_BG : Natural) is
      P  : ETCS_Track_Packets.P136.Packet_T;
      W  : Writer_T;
      OK : Boolean;
   begin
      P.Q_DIR := 2;
      P.NID_BG := ETCS_Variables.NID_BG_T (NID_BG);
      ETCS_Track_Packets.P136.Encode (P, W, OK);
      Finish_Carry (G, K, W, OK);
   end Carry_136;

   --  8.4.1.3.1, 3.6.2.3.1: the group 10 at 100 m links the infill group
   --  15 at 300 m and the next main signal's group 20 at 500 m (Q_LOCACC
   --  12 m); the group 15 carries a TSR 1 at 50 m, then a packet 136
   --  naming the group 20, then a TSR 2 at 100 m. The TSR 1 is referred
   --  to the group 15 (350 m), the TSR 2 to the group 20 (600 m) from its
   --  reception on; the group 20 read At_M, its location by the passage:
   --  read 10 m beyond the linked location, the TSR 2 moves with it
   --  (3.6.4.2.5 a))
   procedure Scenario_Infill_Origin is
      procedure Run (At_M : Integer_64) is
      begin
         Start_X;
         Add_Group (With_Links (Group (10, 100),
                                Link_To ((200, 200), (15, 20),
                                         Locacc => 12)));
         Add_Group (Group (15, 300));
         Add_Group (Group (20, At_M));
         Carry (1, 0, SSP ((1 => (0, 100, False))));
         Carry (1, 0, Grad ((1 => (0, 0))));
         Carry (1, 1, MA_Of ((1 => 3000)));
         Carry (2, 0, TSR_Packet (1, 50, 20, 60));
         Carry_136 (2, 0, 20);
         Carry (2, 0, TSR_Packet (2, 100, 20, 40));
         Run_X (40_000);
      end Run;

      function Start_Of (Id : Natural) return Integer_64 is
      begin
         for I in 1 .. TD.TSR.Count loop
            if TD.TSR.List (I).Id = Id then
               return Est (TD.TSR.List (I).Start);
            end if;
         end loop;
         return -1;
      end Start_Of;
   begin
      Run (500);
      Check (Start_Of (1) = 35_000 and then Start_Of (2) = 60_000,
             "infill origin: the TSR before the packet 136 from the infill "
             & "group (350 m), the TSR after it from the next main signal's "
             & "group by the linking (600 m) at its reception (8.4.1.3.1, "
             & "3.6.2.3.1), got" & Start_Of (1)'Image & Start_Of (2)'Image);
      Run_X (55_000);
      Check (Natural (Pos.SOLR.Id.NID_BG) = 20 and then Start_Of (2) = 60_000,
             "infill origin: the group 20 read at its linked location, the "
             & "TSR 2 stays at 600 m, got" & Start_Of (2)'Image);
      Run (510);
      Run_X (55_000);
      Check (Natural (Pos.SOLR.Id.NID_BG) = 20 and then Start_Of (2) = 61_000,
             "infill origin: the group 20 read 10 m beyond its linked "
             & "location, the TSR 2 relocated with it to 610 m "
             & "(3.6.4.2.5 a)), got" & Start_Of (2)'Image);
   end Scenario_Infill_Origin;

   --  8.4.1.4.4, 8.4.1.4 not judged (trackside rules, 9.4.8): the track
   --  of Scenario_Infill_Origin, the group 15 carrying a packet 136 naming
   --  the group 22 (not in the linking) and a TSR 2 at 100 m in its first
   --  telegram, then a packet 136 naming the group 20, a TSR 3 at 150 m
   --  and a linking from it to the group 25 (+300 m) in the telegram
   --  Second (the same, or the other one): the later packet 136 names
   --  the group of the message's infill information, both TSRs located
   --  from the group 20 (600 m, 650 m) and the infill linking spliced from
   --  it (3.7.3.1 n)); each telegram's infill part after its own 136
   procedure Scenario_Infill_Named_Twice is
      procedure Run (Second : Natural) is
         W  : Writer_T;
         OK : Boolean;
      begin
         Start_X;
         Add_Group (With_Links (Group (10, 100),
                                Link_To ((200, 200), (15, 20),
                                         Locacc => 12)));
         Add_Group (Group (15, 300));
         Add_Group (Group (20, 500));
         Carry (1, 0, SSP ((1 => (0, 100, False))));
         Carry (1, 0, Grad ((1 => (0, 0))));
         Carry (1, 1, MA_Of ((1 => 3000)));
         Carry_136 (2, 0, 22);
         Carry (2, 0, TSR_Packet (2, 100, 20, 40));
         Carry_136 (2, Second, 20);
         Carry (2, Second, TSR_Packet (3, 150, 20, 40));
         T5.Encode (Link_To ((1 => 300), (1 => 25), Locacc => 12), W, OK);
         Finish_Carry (2, Second, W, OK);
         Run_X (40_000);
      end Run;

      function Start_Of (Id : Natural) return Integer_64 is
      begin
         for I in 1 .. TD.TSR.Count loop
            if TD.TSR.List (I).Id = Id then
               return Est (TD.TSR.List (I).Start);
            end if;
         end loop;
         return -1;
      end Start_Of;

      function Links_25 return Boolean is
         L : constant EVC_Linking.Linking_T := Pos.Linking;
      begin
         for I in 1 .. L.Count loop
            if Natural (L.Links (I).Id.NID_BG) = 25 then
               return True;
            end if;
         end loop;
         return False;
      end Links_25;
   begin
      for Second in 0 .. 1 loop
         Run (Second);
         Check (Start_Of (2) = 60_000 and then Start_Of (3) = 65_000
                and then Links_25,
                "infill named twice: packets 136 naming 22 then 20 in "
                & (if Second = 0 then "one telegram" else "two telegrams")
                & ": the later names the group, the TSRs at 600 m and "
                & "650 m, the linking to 25 taken (8.4.1.4 not judged), got"
                & Start_Of (2)'Image & Start_Of (3)'Image & " "
                & Links_25'Image);
      end loop;
   end Scenario_Infill_Named_Twice;

   --  3.8.5.1 b), 3.8.5.1.2: the group 10 at 100 m gives an MA of two
   --  sections, to 500 m and to the EOA at 1000 m, and links the infill
   --  group 15 at 800 m and the next main signal's group 20 at 1000 m;
   --  the group 15 carries a packet 136 naming 20, then an MA of two
   --  sections of 300 m: the MA keeps its first section, its End Section
   --  ends at the group 20, the infill sections follow it (to 1300 and
   --  1600 m)
   procedure Scenario_Infill_MA is
      function Finish (I : Positive) return Integer_64 is
        (if I <= MAu.MA.Count then Est (MAu.MA.Sections (I).Finish)
         else -1);
   begin
      Start_X;
      Add_Group (With_Links (Group (10, 100),
                             Link_To ((700, 200), (15, 20), Locacc => 12)));
      Add_Group (Group (15, 800));
      Add_Group (Group (20, 1000));
      Carry (1, 0, SSP ((1 => (0, 100, False))));
      Carry (1, 0, Grad ((1 => (0, 0))));
      Carry (1, 1, MA_Of ((400, 500)));
      Carry_136 (2, 0, 20);
      Carry (2, 0, MA_Of ((300, 300)));
      Run_X (85_000);
      Check (MAu.MA.Count = 4 and then Finish (1) = 50_000
             and then Finish (2) = 100_000 and then Finish (3) = 130_000
             and then Finish (4) = 160_000,
             "infill MA: the sections in rear of the next main signal's "
             & "group kept, a new section from it on (3.8.5.1 b), "
             & "3.8.5.1.2), got" & MAu.MA.Count'Image & Finish (1)'Image
             & Finish (2)'Image & Finish (3)'Image & Finish (4)'Image);
   end Scenario_Infill_MA;

   --  3.8.5.1 b), 3.8.4.6.4: the group 10 at 100 m links the infill group
   --  15 and the next main signal's group 20 at 1000 m; the group 15
   --  carries a packet 136 naming 20 and an MA of sections of 100 m. It is
   --  refused, the stored MA kept, when there is none, when the End
   --  Section was revoked (3.8.4.2.2: the EOA at its entry, 900 m), when
   --  the EOA is at 700 m and when the 29 sections kept, the cut one and
   --  three infill ones exceed the 32 of the store; joined, the cut End
   --  Section keeps its section timer (3.8.5.1 b): the data in rear kept)
   procedure Scenario_Infill_MA_Refused is
      function Finish (I : Positive) return Integer_64 is
        (if I <= MAu.MA.Count then Est (MAu.MA.Sections (I).Finish)
         else -1);

      --  The groups laid, the group 10 with M when Has_MA, the group 15 at
      --  Infill_M with N infill sections, the train run to To_M, standing
      --  for Stand_Ms 50 m before the group 15
      procedure Lay (M : T12.Packet_T; Has_MA : Boolean;
                     Infill_M : Natural; N : Positive; To_M : Integer_64;
                     Stand_Ms : Natural := 0)
      is
         L : constant Nat_List (1 .. N) := (others => 100);
      begin
         Start_X;
         Add_Group (With_Links (Group (10, 100),
                                Link_To ((Infill_M - 100, 1000 - Infill_M),
                                         (15, 20), Locacc => 12)));
         Add_Group (Group (15, Integer_64 (Infill_M)));
         Add_Group (Group (20, 1000));
         Carry (1, 0, SSP ((1 => (0, 100, False))));
         Carry (1, 0, Grad ((1 => (0, 0))));
         if Has_MA then
            Carry (1, 1, M);
         end if;
         Carry_136 (2, 0, 20);
         Carry (2, 0, MA_Of (L));
         Run_X (Integer_64 (Infill_M - 50) * 100);
         Stand_X (Stand_Ms);
         Run_X (To_M * 100);
      end Lay;

      M : T12.Packet_T := MA_Of ((400, 400, 100));
   begin
      Lay (M, False, 800, 3, 850);
      Check (not MAu.MA.Present,
             "infill MA refused: no MA stored, none taken (3.8.5.1 b)), got"
             & MAu.MA.Count'Image & Finish (1)'Image);

      M.Q_SECTIONTIMER := 1;
      M.Has_T_SECTIONTIMER := True;
      M.T_SECTIONTIMER := 20;
      M.D_SECTIONTIMERSTOPLOC := 100;
      Lay (M, True, 800, 3, 850, Stand_Ms => 30_000);
      Check (MAu.MA.Present and then MAu.MA.Count = 2
             and then Finish (2) = 90_000,
             "infill MA refused: the End Section revoked, the EOA at its "
             & "entry kept (3.8.4.2.2 a)), got" & MAu.MA.Count'Image
             & Finish (2)'Image & Finish (3)'Image);

      Lay (MA_Of ((400, 200)), True, 600, 3, 650);
      Check (MAu.MA.Count = 2 and then Finish (2) = 70_000,
             "infill MA refused: the next main signal's group beyond the "
             & "EOA, the End Section not extended, got" & MAu.MA.Count'Image
             & Finish (2)'Image & Finish (3)'Image);

      Lay (MA_Of ((1 .. 30 => 30)), True, 800, 3, 850);
      Check (MAu.MA.Count = 30 and then Finish (30) = 100_000,
             "infill MA refused: more sections than the store holds, the "
             & "MA kept, got" & MAu.MA.Count'Image & Finish (1)'Image);

      M := MA_Of ((400, 500));
      M.Q_SECTIONTIMER := 1;
      M.Has_T_SECTIONTIMER := True;
      M.T_SECTIONTIMER := 200;
      M.D_SECTIONTIMERSTOPLOC := 500;
      Lay (M, True, 800, 3, 850);
      Check (MAu.MA.Count = 5 and then Finish (2) = 100_000
             and then MAu.MA.Sections (2).Timer.Given
             and then MAu.MA.Sections (2).Timer.Running
             and then Finish (5) = 130_000,
             "infill MA: the cut End Section keeps its section timer "
             & "(3.8.5.1 b)), got" & MAu.MA.Count'Image & Finish (2)'Image
             & MAu.MA.Sections (2).Timer.Given'Image & Finish (5)'Image);
   end Scenario_Infill_MA_Refused;

   --  3.8.4.6.2, 4.8.4.1.1: the group 10 at 100 m links the infill group
   --  15 at 800 m and the next main signal's group 20 at 1000 m; the group
   --  15 carries a packet 136 naming 20, a TSR and an MA of two sections
   --  of 300 m, the first with a section timer. Without an MA from the
   --  group 10 the train is not in FS, AD or LS: neither the TSR nor the
   --  MA is taken. With an MA to 1000 m (FS) both are, and the timer of
   --  the infill section starts at the passage over the group 15, the
   --  cut End Section's runs on from the group 10 (3.8.4.6.5 a))
   procedure Scenario_Infill_Modes is
      Infill : T12.Packet_T := MA_Of ((300, 300));
      Main   : T12.Packet_T := MA_Of ((400, 500));
      Passed : Unsigned_64 := 0;

      function Has_TSR (Id : Natural) return Boolean is
        (for some I in 1 .. TD.TSR.Count => TD.TSR.List (I).Id = Id);

      procedure Lay (With_MA : Boolean) is
      begin
         Start_X;
         if not With_MA then
            EVC_Core.Set_Mode_For_Test (M_SR, L1);
         end if;
         Add_Group (With_Links (Group (10, 100),
                                Link_To ((700, 200), (15, 20),
                                         Locacc => 12)));
         Add_Group (Group (15, 800));
         Add_Group (Group (20, 1000));
         Carry (1, 0, SSP ((1 => (0, 100, False))));
         Carry (1, 0, Grad ((1 => (0, 0))));
         if With_MA then
            Carry (1, 1, Main);
         end if;
         Carry_136 (2, 0, 20);
         Carry (2, 0, TSR_Packet (7, 100, 20, 40));
         Carry (2, 0, Infill);
         Run_X (79_000);
         while Train_Cm < 80_500 loop
            if Passed = 0 and then Train_Cm >= 80_000 then
               Passed := Unsigned_64 (EVC_Core.Time_Ms);
            end if;
            Step_X (100);
         end loop;
         Run_X (85_000);
      end Lay;
   begin
      Infill.L_SECTION_List (1).Q_SECTIONTIMER := 1;
      Infill.L_SECTION_List (1).Has_T_SECTIONTIMER := True;
      Infill.L_SECTION_List (1).T_SECTIONTIMER := 300;
      Infill.L_SECTION_List (1).D_SECTIONTIMERSTOPLOC := 300;
      Main.Q_SECTIONTIMER := 1;
      Main.Has_T_SECTIONTIMER := True;
      Main.T_SECTIONTIMER := 300;
      Main.D_SECTIONTIMERSTOPLOC := 500;
      Lay (With_MA => False);
      Check (EVC_Core.Mode not in M_FS | M_AD | M_LS
             and then not Has_TSR (7) and then not MAu.MA.Present,
             "infill modes: outside FS, AD and LS the infill information "
             & "rejected (3.8.4.6.2, 4.8.4.1.1), in "
             & EVC_Core.Mode'Image & ", the TSR " & Has_TSR (7)'Image);
      Passed := 0;
      Lay (With_MA => True);
      Check (EVC_Core.Mode = M_FS and then Has_TSR (7)
             and then MAu.MA.Count = 4,
             "infill modes: in FS the infill TSR and MA taken, in "
             & EVC_Core.Mode'Image & Has_TSR (7)'Image
             & MAu.MA.Count'Image);
      Check (MAu.MA.Count = 4
             and then MAu.MA.Sections (3).Timer.Running
             and then MAu.MA.Sections (3).Timer.Started + 200 >= Passed
             and then MAu.MA.Sections (3).Timer.Started <= Passed + 200
             and then MAu.MA.Sections (2).Timer.Running
             and then MAu.MA.Sections (2).Timer.Started + 1_000 < Passed,
             "infill modes: the infill section's timer from the passage "
             & "over the infill group at" & Passed'Image & " ms, the kept "
             & "one running on (3.8.4.6.5 a)), got"
             & MAu.MA.Sections (3).Timer.Started'Image
             & MAu.MA.Sections (2).Timer.Started'Image);
   end Scenario_Infill_Modes;

   --  3.12.4.3.1: the group 10 at 100 m gives an MA to 1000 m with a mode
   --  profile from 900 m (to 1200 m) and links the infill group 15 at
   --  800 m and the next main signal's group 20 at 1000 m; the group 15
   --  carries a packet 136 naming 20 and an MA with an OS profile from
   --  1100 m. a) an OS profile is kept in rear of the reference, ending
   --  at 1000 m, the infill one taken after it; b) an SH profile from
   --  1000 m is deleted with the infill one taken; c) an SH profile from
   --  900 m is kept whole and the infill MA's profile ignored
   procedure Scenario_Infill_Mode_Profiles is
      function Count (Mode : Natural) return Natural is
         N : Natural := 0;
      begin
         for I in 1 .. MAu.Max_Mode_Profiles loop
            if MAu.Mode_Profiles (I).Used
              and then Natural (MAu.Mode_Profiles (I).Mode) = Mode
            then
               N := N + 1;
            end if;
         end loop;
         return N;
      end Count;

      --  the first used profile of this mode: its start and finish (cm),
      --  -1 when none or open
      procedure Ends (Mode : Natural; From, To : out Integer_64) is
      begin
         From := -1;
         To := -1;
         for I in 1 .. MAu.Max_Mode_Profiles loop
            if MAu.Mode_Profiles (I).Used
              and then Natural (MAu.Mode_Profiles (I).Mode) = Mode
            then
               From := Est (MAu.Mode_Profiles (I).Start);
               if not MAu.Mode_Profiles (I).Open then
                  To := Est (MAu.Mode_Profiles (I).Finish);
               end if;
               return;
            end if;
         end loop;
      end Ends;

      function Profile (D, Mode, L : Natural) return T80.Packet_T is
         P : T80.Packet_T;
      begin
         P.Q_DIR := 1;
         P.Q_SCALE := 1;
         P.D_MAMODE := ETCS_Variables.D_MAMODE_T (D);
         P.M_MAMODE := ETCS_Variables.M_MAMODE_T (Mode);
         P.V_MAMODE := 127;
         P.L_MAMODE := ETCS_Variables.L_MAMODE_T (L);
         P.L_ACKMAMODE := 20;
         P.Q_MAMODE := 0;
         return P;
      end Profile;

      --  With_List: the infill MA carries a list of balise groups for
      --  the SH area (packet 49) naming the group 30
      procedure Lay (Mode, D : Natural; With_List : Boolean := False) is
         P49 : ETCS_Track_Packets.P49.Packet_T;
         W   : Writer_T;
         OK  : Boolean;
      begin
         Start_X;
         Add_Group (With_Links (Group (10, 100),
                                Link_To ((700, 200), (15, 20),
                                         Locacc => 12)));
         Add_Group (Group (15, 800));
         Add_Group (Group (20, 1000));
         Carry (1, 0, SSP ((1 => (0, 100, False))));
         Carry (1, 0, Grad ((1 => (0, 0))));
         Carry (1, 1, MA_Of ((400, 500)));
         Carry (1, 1, Profile (D, Mode, 1100 - D));
         Carry_136 (2, 0, 20);
         Carry (2, 0, MA_Of ((300, 300)));
         Carry (2, 0, Profile (100, 0, 100));
         if With_List then
            P49.Q_DIR := 2;
            P49.N_ITER := 1;
            P49.Q_NEWCOUNTRY_List (1).NID_BG := 30;
            ETCS_Track_Packets.P49.Encode (P49, W, OK);
            Finish_Carry (2, 0, W, OK);
         end if;
         Run_X (85_000);
      end Lay;

      From, To : Integer_64;
   begin
      Lay (0, 800);
      Ends (0, From, To);
      Check (Count (0) = 2 and then From = 90_000 and then To = 100_000,
             "infill mode profiles: an OS profile cut at the reference, "
             & "the infill one after it (3.12.4.3.1 a)), got"
             & Count (0)'Image & From'Image & To'Image);
      Lay (1, 900);
      Check (Count (1) = 0 and then Count (0) = 1,
             "infill mode profiles: an SH profile from the reference "
             & "deleted (3.12.4.3.1 b)), got" & Count (1)'Image
             & Count (0)'Image);
      Lay (1, 800);
      Ends (1, From, To);
      Check (Count (1) = 1 and then From = 90_000 and then Count (0) = 0,
             "infill mode profiles: an SH profile from 900 m kept, the "
             & "infill MA's profile ignored (3.12.4.3.1 c)), got"
             & Count (1)'Image & From'Image & Count (0)'Image);
      --  c): the list of balise groups for the SH area of the infill MA
      --  ignored with its profiles; a): taken with the infill MA's
      --  profiles (b) deletes the SH profile, and the list with it by
      --  3.12.4.4)
      Lay (1, 800, With_List => True);
      Check (not EVC_Procedures.SH_List_Stored,
             "infill mode profiles: the SH list of an infill MA whose "
             & "profiles are ignored not taken (3.12.4.3.1 c))");
      Lay (0, 800, With_List => True);
      Check (EVC_Procedures.SH_List_Stored,
             "infill mode profiles: the SH list of an infill MA whose "
             & "profiles are taken stored (3.12.4.3.1 a))");
   end Scenario_Infill_Mode_Profiles;

   --  3.12.4.3.1 a), 3.16.1.4: the group 10 at 100 m gives an MA to
   --  1000 m with Kept LS profiles from 820 m, 20 m apart, 10 m long (in
   --  rear of the infill reference, kept at the infill); the infill
   --  group 15 at 800 m an MA beyond the group 20 at 1000 m with New LS
   --  profiles from 1100 m. Kept + New 16: taken, the store full; 17:
   --  more than the store holds (Max_Mode_Profiles), the infill message
   --  refused as a whole (Change_No_Room), the MA and profiles as before
   procedure Scenario_Infill_Mode_Room is
      function Many (D_M, N : Natural) return T80.Packet_T is
         P : T80.Packet_T;
      begin
         P.Q_DIR := 1;
         P.Q_SCALE := 1;
         P.D_MAMODE := ETCS_Variables.D_MAMODE_T (D_M);
         P.M_MAMODE := 2;
         P.V_MAMODE := 6;
         P.L_MAMODE := 10;
         P.L_ACKMAMODE := 10;
         P.N_ITER := ETCS_Variables.N_ITER_T (N - 1);
         for K in 1 .. N - 1 loop
            P.D_MAMODE_List (K) := (D_MAMODE => 20, M_MAMODE => 2,
                                    V_MAMODE => 6, L_MAMODE => 10,
                                    L_ACKMAMODE => 10, Q_MAMODE => 0);
         end loop;
         return P;
      end Many;

      function Used return Natural is
         N : Natural := 0;
      begin
         for I in 1 .. MAu.Max_Mode_Profiles loop
            if MAu.Mode_Profiles (I).Used then
               N := N + 1;
            end if;
         end loop;
         return N;
      end Used;

      procedure Run (Kept, New_N : Natural) is
         Name : constant String :=
           "infill mode room" & Kept'Image & New_N'Image & ": ";
         R0   : Natural;
      begin
         Start_X;
         Add_Group (With_Links (Group (10, 100),
                                Link_To ((700, 200), (15, 20),
                                         Locacc => 12)));
         Add_Group (Group (15, 800));
         Add_Group (Group (20, 1000));
         Carry (1, 0, SSP ((1 => (0, 100, False))));
         Carry (1, 0, Grad ((1 => (0, 0))));
         Carry (1, 1, MA_Of ((400, 500)));
         Carry (1, 1, Many (720, Kept));
         Carry_136 (2, 0, 20);
         Carry (2, 0, MA_Of ((300, 300)));
         Carry (2, 1, Many (100, New_N));
         Check (Encodes_OK, Name & "encoded");
         Run_X (75_000);
         Check (Used = Kept and then MAu.MA.Count = 2,
                Name & "the group 10's MA and profiles, got" & Used'Image
                & MAu.MA.Count'Image);
         R0 := SI_Seen (SI.Info_Group, SI.Change_No_Room);
         Run_X (82_000);
         if Kept + New_N <= MAu.Max_Mode_Profiles then
            Check (Used = Kept + New_N and then MAu.MA.Count = 4
                   and then SI_Seen (SI.Info_Group, SI.Change_No_Room) = R0,
                   Name & "the infill MA taken with every profile, got"
                   & Used'Image & MAu.MA.Count'Image);
         else
            Check (Used = Kept and then MAu.MA.Count = 2
                   and then SI_Seen (SI.Info_Group, SI.Change_No_Room)
                              = R0 + 1,
                   Name & "more profiles than the store holds: the "
                   & "infill message refused as a whole (3.16.1.4), got"
                   & Used'Image & MAu.MA.Count'Image
                   & SI_Seen (SI.Info_Group, SI.Change_No_Room)'Image);
         end if;
      end Run;
   begin
      Run (8, 8);
      Run (8, 9);
   end Scenario_Infill_Mode_Room;

   --  4.8.4.1.1: the group 10 at 100 m links the infill group 15 at 800 m
   --  and the next main signal's group 20 at 1000 m; the group 15 carries
   --  a packet 136 naming 20, then a linking to 20 and 25 (1300 m). In SR
   --  that linking is infill information and rejected: the linking of
   --  the group 10 stays (two links); in FS it is taken (the link to 25)
   procedure Scenario_Infill_Linking is
      procedure Carry_Link (G : Positive; K : Natural; P : T5.Packet_T) is
         W : Writer_T; OK : Boolean;
      begin
         T5.Encode (P, W, OK);
         Finish_Carry (G, K, W, OK);
      end Carry_Link;

      procedure Lay (With_MA : Boolean) is
      begin
         Start_X;
         if not With_MA then
            EVC_Core.Set_Mode_For_Test (M_SR, L1);
         end if;
         Add_Group (With_Links (Group (10, 100),
                                Link_To ((700, 200), (15, 20),
                                         Locacc => 12)));
         Add_Group (Group (15, 800));
         Add_Group (Group (20, 1000));
         Add_Group (Group (25, 1300));
         Carry (1, 0, SSP ((1 => (0, 100, False))));
         Carry (1, 0, Grad ((1 => (0, 0))));
         if With_MA then
            Carry (1, 1, MA_Of ((400, 500)));
         end if;
         Carry_136 (2, 0, 20);
         Carry_Link (2, 0, Link_To ((1 => 300), (1 => 25), Locacc => 12));
         Run_X (85_000);
      end Lay;

      --  The group 10 at 100 m links 15 at 300 m, 20 at 600 m and 30 at
      --  1100 m; the group 15 carries in its first balise its own linking
      --  (20 at +300 m, 30 at +800 m) when Own, in its second a packet 136
      --  naming Named and a linking from that group: 30 at +400 m, 40 at
      --  +900 m (one packet 5 per telegram, 8.4.1.4)
      procedure Lay_Two (Named : Natural; Own : Boolean := True) is
      begin
         Start_X;
         Add_Group (With_Links (Group (10, 100),
                                Link_To ((200, 300, 500), (15, 20, 30),
                                         Locacc => 12)));
         Add_Group (Group (15, 300));
         Add_Group (Group (20, 600));
         Carry (1, 0, SSP ((1 => (0, 100, False))));
         Carry (1, 0, Grad ((1 => (0, 0))));
         Carry (1, 1, MA_Of ((1 => 2000)));
         if Own then
            Carry_Link (2, 0, Link_To ((300, 500), (20, 30), Locacc => 12));
         end if;
         Carry_136 (2, 1, Named);
         Carry_Link (2, 1, Link_To ((400, 500), (30, 40), Locacc => 12));
         Run_X (40_000);
      end Lay_Two;

      function Link_Image return String is
         L : constant EVC_Linking.Linking_T := Pos.Linking;
         function Rest (I : Positive) return String is
           (if I > L.Count then ""
            else " " & L.Links (I).Id.NID_BG'Image & "@"
                 & L.Links (I).D'Image & Rest (I + 1));
      begin
         return EVC_Core.Mode'Image & ", LRBG"
           & Pos.SOLR.Id.NID_BG'Image
           & ", links" & L.Count'Image & ", SOLR" & L.Solr'Image
           & ", expected" & L.Expected'Image & ":" & Rest (1);
      end Link_Image;

      function Is_Link (I : Positive; Id : Natural; D_Cm : Integer_64)
        return Boolean
      is (I <= Pos.Linking.Count
          and then Natural (Pos.Linking.Links (I).Id.NID_BG) = Id
          and then Integer_64 (Pos.Linking.Links (I).D) = D_Cm);
   begin
      Lay (With_MA => False);
      Check (EVC_Core.Mode not in M_FS | M_AD | M_LS
             and then Pos.Linking.Count = 2,
             "infill linking: outside FS, AD and LS the linking after a "
             & "packet 136 rejected (4.8.4.1.1), in " & EVC_Core.Mode'Image
             & ", links" & Pos.Linking.Count'Image);
      Lay (With_MA => True);
      Check (EVC_Core.Mode = M_FS and then Pos.Linking.Count = 3,
             "infill linking: in FS the linking after a packet 136 taken, "
             & "in " & EVC_Core.Mode'Image & ", links"
             & Pos.Linking.Count'Image);
      --  3.7.3.1 m), n), 3.6.2.3.1: the group's own linking replaces the
      --  stored one from the group 15; the infill linking, referred to
      --  the group 20, replaces it from the group 20 on: 20 at 500 m from
      --  the reference 10 unchanged, 30 at 900 m, 40 at 1400 m; the SOLR
      --  stays the group 15, the group 20 expected
      Lay_Two (Named => 20);
      Check (EVC_Core.Mode = M_FS and then Pos.Linking.Count = 4
             and then Is_Link (1, 15, 20_000)
             and then Is_Link (2, 20, 50_000)
             and then Is_Link (3, 30, 90_000)
             and then Is_Link (4, 40, 140_000)
             and then Pos.Linking.Solr = 1
             and then Pos.Linking.Expected = 2,
             "infill linking: the group's own linking kept up to the named "
             & "group, the infill linking from it (3.7.3.1 n)), "
             & Link_Image);
      Run_X (65_000);
      Check (EVC_Core.Mode = M_FS
             and then Natural (Pos.SOLR.Id.NID_BG) = 20
             and then Pos.Linking.Expected = 3,
             "infill linking: the group 20 read at its linked location "
             & "without a linking reaction, in " & EVC_Core.Mode'Image
             & ", SOLR" & Pos.SOLR.Id.NID_BG'Image & ", " & Link_Image);
      --  a packet 136 naming a group the stored linking does not hold:
      --  the infill linking not taken
      Lay_Two (Named => 50);
      Check (Pos.Linking.Count = 3
             and then Is_Link (2, 20, 50_000)
             and then Is_Link (3, 30, 100_000)
             and then Pos.Linking.Solr = 1,
             "infill linking: the named group not linked, the infill "
             & "linking not taken, " & Link_Image);
      --  the group 15 without a linking of its own: the infill linking
      --  replaces the stored one from the group 20 on
      Lay_Two (Named => 20, Own => False);
      Check (Pos.Linking.Count = 4
             and then Is_Link (2, 20, 50_000)
             and then Is_Link (3, 30, 90_000)
             and then Is_Link (4, 40, 140_000),
             "infill linking: without a linking of the group, the stored "
             & "one replaced from the named group on, " & Link_Image);
   end Scenario_Infill_Linking;

   --  Level 2 in FS with the RBC's MA (EOA 1100 m); the group 10 at 100 m
   --  orders level 1 at To_L1 m; the group 12 at 200 m gives level 1
   --  information (its linking: 15 at 300 m, 20 at 600 m; an MA, the
   --  gradient and SSP); the infill group 15 at 300 m carries a TSR 1 at
   --  50 m, a packet 136 naming the group 20 and a TSR 2 at 100 m. The
   --  TSR 2 is infill information (R [1] in level 2): kept in the
   --  transition buffer and released at the transition, referred to the
   --  group 20 (700 m), not to the group 15 (400 m); with the group 20
   --  passed before the transition the same. With Infill_Link the group
   --  15 carries its own order to level 1 at the same location too and,
   --  after its packet 136, a linking from the group 20 (30 at +400 m, 40
   --  at +900 m): kept as infill information and released referred to
   --  the group 20, the linking of the group 12 kept up to it (3.7.3.1
   --  n))
   procedure Scenario_Infill_Buffer is
      function Order (D_M : Integer) return TP41.Packet_T is
         P : TP41.Packet_T;
      begin
         P.Q_DIR := 1;
         P.Q_SCALE := 1;
         P.D_LEVELTR := ETCS_Variables.D_LEVELTR_T (D_M);
         P.M_LEVELTR := ETCS_Variables.M_LEVELTR_Level_1;
         P.Has_NID_NTC := False;
         P.L_ACKLEVELTR := 0;
         P.N_ITER := 0;
         return P;
      end Order;

      function Start_Of (Id : Natural) return Integer_64 is
      begin
         for I in 1 .. TD.TSR.Count loop
            if TD.TSR.List (I).Id = Id then
               return Est (TD.TSR.List (I).Start);
            end if;
         end loop;
         return -1;
      end Start_Of;

      function Is_Link (I : Positive; Id : Natural; D_Cm : Integer_64)
        return Boolean
      is (I <= Pos.Linking.Count
          and then Natural (Pos.Linking.Links (I).Id.NID_BG) = Id
          and then Integer_64 (Pos.Linking.Links (I).D) = D_Cm);

      function Link_Image return String is
         L : constant EVC_Linking.Linking_T := Pos.Linking;
         function Rest (I : Positive) return String is
           (if I > L.Count then ""
            else " " & L.Links (I).Id.NID_BG'Image & "@"
                 & L.Links (I).D'Image & Rest (I + 1));
      begin
         return "reference" & L.Ref_Id.NID_BG'Image & ", links"
           & L.Count'Image & ", SOLR" & L.Solr'Image & ":" & Rest (1);
      end Link_Image;

      procedure Run (To_L1 : Natural; Infill_Link : Boolean := False;
                     Later_Set : Boolean := False) is
         W  : Writer_T;
         OK : Boolean;
      begin
         Start_X;
         EVC_Core.Set_Mode_For_Test (M_FS, L2);
         Add_Group (Group (10, 100));
         Carry (1, 0, Order (To_L1 - 100));
         if Later_Set then
            Add_Group (With_Links (Group (12, 200),
                                   Link_To ((100, 150, 150), (15, 17, 20),
                                            Locacc => 12)));
         else
            Add_Group (With_Links (Group (12, 200),
                                   Link_To ((100, 300), (15, 20),
                                            Locacc => 12)));
         end if;
         Carry (2, 0, MA_Of ((1 => 3000)));
         Carry (2, 1, Grad ((1 => (0, 0), 2 => (3500, End_Mark))));
         Carry (2, 1, SSP ((1 => (0, 100, False),
                            2 => (3500, End_Mark, False))));
         Add_Group (Group (15, 300));
         if Infill_Link then
            Carry (3, 0, Order (To_L1 - 300));
         end if;
         Carry (3, 0, TSR_Packet (1, 50, 20, 60));
         Carry_136 (3, 0, 20);
         Carry (3, 0, TSR_Packet (2, 100, 20, 40));
         if Infill_Link then
            T5.Encode (Link_To ((400, 500), (30, 40), Locacc => 12), W, OK);
            Finish_Carry (3, 0, W, OK);
         end if;
         if Later_Set then
            Add_Group (With_Links (Group (17, 450),
                                   Link_To ((150, 500), (20, 50),
                                            Locacc => 12)));
         end if;
         Add_Group (Group (20, 600));
         EVC_Test_Authority.Establish_Session;
         Run_X (15_000);
         Give_Radio_Message (1, EVC_Test_Authority.Radio_MA (10, (600, 400)));
         Stand_X (100);
         Run_X (45_000);
         Check (EVC_Levels.Level = L2 and then SI.Balise_Buffered >= 1
                and then Start_Of (1) = 35_000 and then Start_Of (2) = -1,
                "infill buffer: in level 2 with level 1 announced the TSR "
                & "after the packet 136 kept (4.8.3 [1]), the TSR before it "
                & "taken, got" & Start_Of (1)'Image & Start_Of (2)'Image
                & SI.Balise_Buffered'Image);
         Run_X (Integer_64 (To_L1) * 100 + 5_000);
         Check (EVC_Levels.Level = L1 and then EVC_Core.Mode = M_FS
                and then Start_Of (2) = 70_000,
                "infill buffer: at the transition to level 1 at" & To_L1'Image
                & " m the TSR 2 released from the next main signal's group "
                & "(700 m; 4.8.5.6 b), 8.4.1.3.1), got " & EVC_Core.Mode'Image
                & Start_Of (2)'Image);
      end Run;
   begin
      Run (500);
      Run (650);
      Run (500, Infill_Link => True);
      Check (Natural (Pos.Linking.Ref_Id.NID_BG) = 12
             and then Pos.Linking.Count = 4
             and then Is_Link (1, 15, 10_000)
             and then Is_Link (2, 20, 40_000)
             and then Is_Link (3, 30, 80_000)
             and then Is_Link (4, 40, 130_000)
             and then Pos.Linking.Solr = 1,
             "infill buffer: the linking after the packet 136 of a group "
             & "with its own order released referred to the group 20, the "
             & "group 12's linking kept up to it (4.8.3 [1], 3.7.3.1 n)), "
             & Link_Image);
      --  The group 17 at 450 m, between 15 and 20, read after the group 15,
      --  gives its own linking through 20 (20 at +150 m, 50 at +650 m):
      --  re-evaluated in the order received (4.8.5.5, 4.8.5.6 a)), the
      --  group 15's infill linking from 20 is taken before it and the group
      --  17's linking, the later information, stands
      Run (500, Infill_Link => True, Later_Set => True);
      Check (Natural (Pos.Linking.Ref_Id.NID_BG) = 17
             and then Pos.Linking.Count = 2
             and then Is_Link (1, 20, 15_000)
             and then Is_Link (2, 50, 65_000),
             "infill buffer: the sets released in the order received, the "
             & "group 17's own linking after the group 15's infill linking "
             & "(4.8.5.5, 4.8.5.6 a)), " & Link_Image);
   end Scenario_Infill_Buffer;

   --  The track of Scenario_Infill_MA, the group 10 linking the infill
   --  group 15 alone: its packet 136 names the group 20, which the
   --  linking does not hold, and its MA is not evaluated, the MA of the
   --  group 10 kept (to 500 m and 1000 m); linked, it is joined
   procedure Scenario_Infill_MA_Unlinked is
      function Finish (I : Positive) return Integer_64 is
        (if I <= MAu.MA.Count then Est (MAu.MA.Sections (I).Finish)
         else -1);
   begin
      Start_X;
      Add_Group (With_Links (Group (10, 100),
                             Link_To ((1 => 700), (1 => 15), Locacc => 12)));
      Add_Group (Group (15, 800));
      Add_Group (Group (20, 1000));
      Carry (1, 0, SSP ((1 => (0, 100, False))));
      Carry (1, 0, Grad ((1 => (0, 0))));
      Carry (1, 1, MA_Of ((400, 500)));
      Carry_136 (2, 0, 20);
      Carry (2, 0, MA_Of ((300, 300)));
      Run_X (85_000);
      Check (MAu.MA.Count = 2 and then Finish (1) = 50_000
             and then Finish (2) = 100_000,
             "infill MA unlinked: the next main signal's group not in the "
             & "linking, the infill MA not evaluated, the MA kept "
             & "(3.8.4.6.4), got" & MAu.MA.Count'Image & Finish (1)'Image
             & Finish (2)'Image);
   end Scenario_Infill_MA_Unlinked;

   --  3.11.6.2, 3.8.5.1.1: the group 10 at 100 m gives an MA to 1000 m
   --  with V_MAIN 100 km/h under an SSP of 150 km/h and links the infill
   --  groups 15 at 800 m and 17 at 900 m and the next main signal's group
   --  20 at 1000 m; the group 15 carries a packet 136 naming 20 and an MA
   --  with V_MAIN 60 km/h: 100 km/h in rear of 1000 m, 60 km/h from it on;
   --  the group 17 the same with 80 km/h, which replaces the 60; the group
   --  20 passed (it carries nothing), the 80 km/h in force alone
   procedure Scenario_Infill_V_Main is
      --  the MRSP's speed (cm/s) at X (cm), 0 beyond its last segment
      function Speed_At (X : Integer_64) return Natural is
         M : constant SIn.Speed_Profile_T := SI.Current.MRSP;
         V : Natural := 0;
      begin
         for K in 1 .. M.Count loop
            if Integer_64 (M.Segments (K).Start) <= X then
               V := Natural (M.Segments (K).Speed);
            end if;
         end loop;
         return V;
      end Speed_At;
   begin
      Start_X;
      Add_Group (With_Links (Group (10, 100),
                             Link_To ((700, 100, 100), (15, 17, 20),
                                      Locacc => 12)));
      Add_Group (Group (15, 800));
      Add_Group (Group (17, 900));
      Add_Group (Group (20, 1000));
      Carry (1, 0, SSP ((1 => (0, 150, False))));
      Carry (1, 0, Grad ((1 => (0, 0))));
      Carry (1, 1, MA_Of ((400, 500), V_Main_Kmh => 100));
      Carry_136 (2, 0, 20);
      Carry (2, 0, MA_Of ((300, 300), V_Main_Kmh => 60));
      Carry_136 (3, 0, 20);
      Carry (3, 0, MA_Of ((300, 300), V_Main_Kmh => 80));
      Run_X (85_000);
      Check (Speed_At (85_000) = 2_777 and then Speed_At (98_000) = 2_777
             and then Speed_At (102_000) = 1_666
             and then Speed_At (150_000) = 1_666,
             "infill V_MAIN: 100 km/h in force in rear of the next main "
             & "signal's group, the infill 60 km/h from it on (3.11.6.2), "
             & "got" & Speed_At (98_000)'Image & Speed_At (102_000)'Image);
      Run_X (95_000);
      Check (Speed_At (98_000) = 2_777 and then Speed_At (102_000) = 2_222
             and then MAu.V_Main = 2_777,
             "infill V_MAIN: a second infill of 80 km/h replaces the first, "
             & "100 km/h kept in rear (3.11.6.3), got"
             & Speed_At (98_000)'Image & Speed_At (102_000)'Image);
      Run_X (125_000);
      Check (MAu.V_Main_Known and then MAu.V_Main = 2_222
             and then not MAu.V_Main_Infill_Known
             and then Speed_At (130_000) = 2_222,
             "infill V_MAIN: the next main signal's group passed, the "
             & "infill value in force alone, got" & MAu.V_Main'Image
             & MAu.V_Main_Infill_Known'Image & Speed_At (130_000)'Image
             & Integer_64 (SI.Current.Train.Est_Front)'Image);
   end Scenario_Infill_V_Main;

   --  3.13.5.3: the reduced adhesion conditions of a trackside area hold
   --  from its start to its end plus the train length, not beyond: a
   --  Lambda train of 250 % (A_brake_safe above A_NVMAXREDADH2, 0.7 m/s²)
   --  400 m long, an area from 0 to 100 m (reduced up to 500 m), a
   --  gradient boundary at 1000 m and an SvL at 2000 m: the segment from
   --  500 m to 1000 m is not reduced, and the EBD at 700 m is the one
   --  without the area; at 300 m the area lowers it
   procedure Scenario_Adhesion_End is
      use EVC_Fixed;
      Far : constant EVC_Distances.Dist_T := -EVC_Distances.Max_Cm + 1;
      SvL : constant EVC_Curves.Curve_T :=
        (EVC_Curves.EBD, 200_000, 0, 0, False);
      P, Plain : EVC_Profile.Profile_T;
      M : EVC_Braking.Model_T;

      procedure Build (Area : Boolean; Q : out EVC_Profile.Profile_T) is
         S : SIn.Snapshot_T := Case_Snapshot (Lambda_250, Flat);
      begin
         S.Gradients :=
           (Count    => 2,
            Segments => (1 => (-100_000, 0), 2 => (100_000, 0),
                         others => (0, 0)),
            others   => <>);
         if Area then
            S.Adhesion.Count := 1;
            S.Adhesion.Areas (1) := (0, 10_000);
         end if;
         EVC_Braking.Build (S, (others => False), False, M);
         EVC_Profile.Build (S, M, Far, Q);
      end Build;

      function Reduced (Q : EVC_Profile.Profile_T; X : Num) return Boolean
      is (Q.Points (EVC_Profile.Segment_Of (Q, X)).Reduced);

      function EBD (Q : EVC_Profile.Profile_T; X : Num) return Speed_T is
        (EVC_Curves.Speed_At (M, Q, SvL, X));
   begin
      Build (False, Plain);
      Build (True, P);
      Check (M.Redadh = 100 * 700
             and then Reduced (P, 0) and then Reduced (P, 49_999)
             and then not Reduced (P, 50_000)
             and then not Reduced (P, 70_000)
             and then not Reduced (P, 100_000),
             "adhesion end: an area from 0 to 100 m of a 400 m train is "
             & "reduced up to 500 m, not from it (3.13.5.3), got"
             & Reduced (P, 49_999)'Image & Reduced (P, 50_000)'Image
             & Reduced (P, 70_000)'Image);
      Check (EBD (P, 70_000) = EBD (Plain, 70_000)
             and then EBD (P, 30_000) < EBD (Plain, 30_000),
             "adhesion end: the EBD of an SvL at 2000 m at 700 m is the one"
             & " without the area, at 300 m lower (3.13.5.3, 3.13.6.2.1.3),"
             & " got" & EBD (P, 70_000)'Image & EBD (Plain, 70_000)'Image
             & EBD (P, 30_000)'Image & EBD (Plain, 30_000)'Image);
   end Scenario_Adhesion_End;

   --  3.12.1.2.1: a profile type track condition ends with the min safe
   --  rear end, 3.12.1.2.1.3 a powerless section with the min safe front
   --  end; 3.13.5.1: while in use, no special brake from the area's start
   --  to the foot of the curve. A packet 68 with an area from 1000 m to
   --  1100 m (M_TRACKCOND 6, 7, 8 and 10; 3 and 9), stored, read by
   --  EVC_Track_Conditions.Inhibitions and built into the profile with
   --  the min safe front end EVC_SDM gives: with the end the text names
   --  1 m before the area's end the brake is inhibited at 1050 m and at
   --  3000 m, not at 500 m; 1 m past it the profile is the one without
   --  the area
   procedure Scenario_Inhibition_End is
      use EVC_Fixed;
      use type EVC_Profile.Profile_T;
      Origins : constant EVC_Profiles.Origin_Table_T := (others => <>);
      Msg     : constant EVC_Profiles.Message_T :=
        (Origin => 1, Msg => 1, others => <>);
      Finish  : constant EVC_Distances.Dist_T := 110_000;
      None    : constant Natural := 16;

      --  the profile of an area of type Code (None: no area) with the min
      --  safe front end at Front
      procedure Build (Code  : Natural;
                       Front : EVC_Distances.Dist_T;
                       Q     : out EVC_Profile.Profile_T)
      is
         S : SIn.Snapshot_T := Case_Snapshot (Lambda_250, Flat);
         C : T68.Packet_T;
         M : EVC_Braking.Model_T;
      begin
         EVC_Track_Conditions.Clear;
         if Code < None then
            C.Q_DIR := 1;
            C.Q_SCALE := 1;
            C.Has_D_TRACKCOND := True;
            C.D_TRACKCOND := 1000;
            C.L_TRACKCOND := 100;
            C.M_TRACKCOND := ETCS_Variables.M_TRACKCOND_T (Code);
            EVC_Track_Conditions.Take_Conditions (C, Msg, Origins);
         end if;
         EVC_Track_Conditions.Inhibitions
           (Origins, EVC_Distances.Plus, S.Train_Data.Length, S.Inhibitions);
         EVC_Braking.Build (S, (others => False), False, M);
         EVC_Profile.Build (S, M, Front, Q);
      end Build;

      function Inhibited (Q : EVC_Profile.Profile_T; X : Num;
                          K : SIn.Brake_Inhibition_T) return Boolean
      is (Q.Points (EVC_Profile.Segment_Of (Q, X)).Inhibited (K));

      L : constant EVC_Distances.Dist_T :=
        EVC_Distances.Dist_T (Case_Snapshot (Lambda_250, Flat)
                                .Train_Data.Length);

      procedure Kind (Code : Natural; K : SIn.Brake_Inhibition_T;
                      Rear_End : Boolean)
      is
         --  the min safe front end when the end the text names is there
         At_End : constant EVC_Distances.Dist_T :=
           (if Rear_End then Finish + L else Finish);
         In_Use, Passed, Plain : EVC_Profile.Profile_T;
      begin
         Build (Code, At_End - 100, In_Use);
         Build (Code, At_End + 100, Passed);
         Build (None, At_End + 100, Plain);
         Check (Inhibited (In_Use, 105_000, K)
                and then Inhibited (In_Use, 300_000, K)
                and then not Inhibited (In_Use, 50_000, K),
                "inhibition end: M_TRACKCOND" & Code'Image & ", the "
                & (if Rear_End then "rear" else "front")
                & " end 1 m before the area's end: " & K'Image
                & " from the start at 1050 m and 3000 m, not at 500 m "
                & "(3.13.5.1), got"
                & Inhibited (In_Use, 105_000, K)'Image
                & Inhibited (In_Use, 300_000, K)'Image
                & Inhibited (In_Use, 50_000, K)'Image);
         Check (Passed = Plain,
                "inhibition end: M_TRACKCOND" & Code'Image & ", the "
                & (if Rear_End then "min safe rear end (3.12.1.2.1)"
                   else "min safe front end (3.12.1.2.1.3)")
                & " 1 m past the area's end: the profile without the area,"
                & " got" & Passed.Count'Image & Plain.Count'Image
                & Inhibited (Passed, 300_000, K)'Image);
      end Kind;
   begin
      Kind (6, SIn.Regenerative_Inhibited, True);
      Kind (7, SIn.Eddy_Current_Service_Inhibited, True);
      Kind (8, SIn.Magnetic_Shoe_Inhibited, True);
      Kind (10, SIn.Eddy_Current_Emergency_Inhibited, True);
      Kind (3, SIn.Powerless_Section, False);
      Kind (9, SIn.Powerless_Section, False);
      EVC_Track_Conditions.Clear;
   end Scenario_Inhibition_End;

   --  The user's rule: restrictive information is never dropped
   --  silently. Each store filled to its capacity (SUBSET-040 4.3.2.1:
   --  twice its minimum memorised on board), one element more refused
   procedure Scenario_Store_Full is
      No_Room : constant Natural := SI.Change_No_Room;

      function TSR_At (D_M : Natural) return T65.Packet_T is
         P : T65.Packet_T;
      begin
         P.Q_DIR := 1;
         P.Q_SCALE := 1;
         P.NID_TSR := 255;
         P.D_TSR := ETCS_Variables.D_TSR_T (D_M);
         P.L_TSR := 1;
         P.Q_FRONT := 1;
         P.V_TSR := 8;
         return P;
      end TSR_At;

      --  N gradients of 10 m from D_M on, the profile ended
      function Grads (D_M : Natural; N : Positive) return T21.Packet_T is
         L : Grad_List (1 .. N + 1) := (others => (10, 1));
      begin
         L (1) := (D_M, 1);
         L (N + 1) := (10, End_Mark);
         return Grad (L);
      end Grads;

      --  N speed restrictions of 10 m from D_M on, the profile ended
      function Speeds (D_M : Natural; N : Positive) return T27.Packet_T is
         L : Profile_List (1 .. N + 1) := (others => (10, 100, False));
      begin
         L (1) := (D_M, 100, False);
         L (N + 1) := (10, End_Mark, False);
         return SSP (L);
      end Speeds;

      --  1 + N track conditions (non stopping areas) of 5 m, 10 m apart
      function Conditions (D_M : Natural; N : Natural) return T68.Packet_T
      is
         P : T68.Packet_T;
      begin
         P.Q_DIR := 1;
         P.Q_SCALE := 1;
         P.Q_TRACKINIT := 0;
         P.Has_D_TRACKCOND := True;
         P.D_TRACKCOND := ETCS_Variables.D_TRACKCOND_T (D_M);
         P.L_TRACKCOND := 5;
         P.M_TRACKCOND := 0;
         P.N_ITER := ETCS_Variables.N_ITER_T (N);
         for K in 1 .. N loop
            P.D_TRACKCOND_List (K).D_TRACKCOND := 10;
            P.D_TRACKCOND_List (K).L_TRACKCOND := 5;
            P.D_TRACKCOND_List (K).M_TRACKCOND := 0;
         end loop;
         return P;
      end Conditions;

      --  a protected level crossing of identity Id, 10 m long, at D_M
      function LX_At (Id : Natural; D_M : Natural) return T88.Packet_T is
         P : T88.Packet_T;
      begin
         P.Q_DIR := 1;
         P.Q_SCALE := 1;
         P.NID_LX := ETCS_Variables.NID_LX_T (Id);
         P.D_LX := ETCS_Variables.D_LX_T (D_M);
         P.L_LX := 10;
         P.Q_LXSTATUS := 0;
         return P;
      end LX_At;

      function LX_Count return Natural is
         C : Natural := 0;
      begin
         for I in 1 .. EVC_Track_Description.Max_LX loop
            if TD.LX_Item (I).Used then
               C := C + 1;
            end if;
         end loop;
         return C;
      end LX_Count;

      --  1 + N loading gauges (every gauge accepted), 10 m apart
      function Gauges (D_M : Natural; N : Natural) return T70.Packet_T is
         P : T70.Packet_T;
      begin
         P.Q_DIR := 1;
         P.Q_SCALE := 1;
         P.Has_D_SUITABILITY := True;
         P.D_SUITABILITY := ETCS_Variables.D_SUITABILITY_T (D_M);
         P.Q_SUITABILITY := 0;
         P.Has_M_LINEGAUGE := True;
         P.M_LINEGAUGE := 16#0F#;
         P.N_ITER := ETCS_Variables.N_ITER_T (N);
         for K in 1 .. N loop
            P.D_SUITABILITY_List (K).D_SUITABILITY := 10;
            P.D_SUITABILITY_List (K).Q_SUITABILITY := 0;
            P.D_SUITABILITY_List (K).Has_M_LINEGAUGE := True;
            P.D_SUITABILITY_List (K).M_LINEGAUGE := 16#0F#;
         end loop;
         return P;
      end Gauges;

      --  The elements lost of every store
      function All_Lost return Natural is
        (TD.Lost + TCo.Conditions.Lost + TCo.Big_Metal_Masses.Lost
         + TCo.Platforms.Lost + TCo.Traction_Changes.Lost
         + TCo.Current_Changes.Lost);

      --  A store at its edge: one group of eight balises brings exactly
      --  Capacity elements (taken, the store full, nothing lost), then
      --  one more (the message refused, the store unchanged): Make (D_M,
      --  N) is a packet of 1 + N elements (of one if the packet has no
      --  iteration) from D_M on, Per its elements at most, Per_Tel the
      --  packets a telegram holds
      generic
         type Packet_T is private;
         with function Make (D_M : Natural; N : Natural) return Packet_T;
         with function Count return Natural;
         Per     : Positive;
         Per_Tel : Positive;
         with procedure Carry (G : Positive; K : Natural; P : Packet_T)
           is <>;
      procedure Edge (Name : String; Capacity : Natural);

      procedure Edge (Name : String; Capacity : Natural) is
         procedure Run_Case (Extra : Natural) is
            Packets : constant Natural := (Capacity + Per - 1) / Per;
            Per_G   : constant Positive := 2 * Per_Tel;
            Groups  : constant Natural := (Packets + Per_G - 1) / Per_G;
            Left    : Natural := Capacity;
            Before  : Natural;
            Saw_SB  : Boolean := False;

            --  the groups 15 m apart; the packets' elements one after the
            --  other from 1100 m on, so that no message cuts an earlier one
            function At_G (G : Positive) return Natural is (110 + 15 * (G - 1));
            function From (P : Natural; G : Positive) return Natural is
              (1_100 + P * (10 * Per + 50) - At_G (G));
         begin
            Start_X;
            for G in 1 .. Groups + Extra loop
               Add_Group (Group (10 * G, Integer_64 (At_G (G))));
            end loop;
            Before := SI_Seen (SI.Info_Group, No_Room);
            for P in 0 .. Packets - 1 loop
               declare
                  N : constant Positive := Natural'Min (Left, Per);
                  G : constant Positive := P / Per_G + 1;
               begin
                  Carry (G, (P mod Per_G) / Per_Tel, Make (From (P, G), N - 1));
                  Left := Left - N;
               end;
            end loop;
            if Extra > 0 then
               Carry (Groups + 1, 0, Make (From (Packets, Groups + 1), 0));
            end if;
            Check (Encodes_OK, "Store edge: " & Name & ", encoded");
            while Train_Cm < 23_000 loop
               Step_X (1_000);
               Saw_SB := Saw_SB or else
                 (TIU_Out /= 16#FFFF# and then TIU_Out mod 256 / 2 mod 2 = 1);
            end loop;
            if Extra = 0 then
               Check (Count = Capacity and then All_Lost = 0
                      and then SI_Seen (SI.Info_Group, No_Room) = Before,
                      "Store edge: " & Name & ", messages of exactly the "
                      & "store's capacity taken, the store full, nothing lost"
                      & "; count" & Natural'Image (Count) & " of"
                      & Natural'Image (Capacity));
            else
               Check (Count = Capacity and then All_Lost = 0
                      and then SI_Seen (SI.Info_Group, No_Room) = Before + 1,
                      "Store edge: " & Name & ", one element more refused "
                      & "with its message, the store unchanged (3.16.1.4); "
                      & "count" & Natural'Image (Count) & ", lost"
                      & Natural'Image (All_Lost));
               --  the reaction of an unlinked group refused (decision:
               --  the user, 2026-12-14): the service brake, and at
               --  standstill the location based information shortened
               --  to the train (3.16.2.5.2 by analogy)
               Check (Saw_SB, "Store edge: " & Name & ", the refused "
                      & "group's message: the service brake commanded");
               Stand;
               Stand;
               --  (A.3.4.1.3: the adhesion and the level crossings
               --  unchanged in that column)
               Check ((Count = 0 or else Name = "adhesion"
                       or else Name = "level crossings")
                      and then not (TIU_Out /= 16#FFFF#
                                    and then TIU_Out mod 256 / 2 mod 2 = 1),
                      "Store edge: " & Name & ", at standstill the brake "
                      & "released, the information beyond the train "
                      & "deleted; count" & Natural'Image (Count));
            end if;
            EVC_Track_Description.Clear;
            EVC_Track_Conditions.Clear;
         end Run_Case;
      begin
         Run_Case (0);
         Run_Case (1);
      end Edge;

      --  axle load speed profile segments of the train's category
      function ASP_Make (D_M : Natural; N : Natural) return T51.Packet_T is
         P   : T51.Packet_T;
         Cat : constant ETCS_Variables.M_AXLELOADCAT_T :=
           EVC_Train_Data.Categories.Axle_Load;
      begin
         P.Q_DIR := 1;
         P.Q_SCALE := 1;
         P.Q_TRACKINIT := 0;
         P.Has_D_AXLELOAD := True;
         P.D_AXLELOAD := ETCS_Variables.D_AXLELOAD_T (D_M);
         P.L_AXLELOAD := 5;
         P.Q_FRONT := 1;
         P.N_ITER := 1;
         P.M_AXLELOADCAT_List (1) := (M_AXLELOADCAT => Cat, V_AXLELOAD => 20);
         P.N_ITER_2 := ETCS_Variables.N_ITER_T (N);
         for K in 1 .. N loop
            P.D_AXLELOAD_List (K).D_AXLELOAD := 10;
            P.D_AXLELOAD_List (K).L_AXLELOAD := 5;
            P.D_AXLELOAD_List (K).Q_FRONT := 1;
            P.D_AXLELOAD_List (K).N_ITER := 1;
            P.D_AXLELOAD_List (K).M_AXLELOADCAT_List (1) :=
              (M_AXLELOADCAT => Cat, V_AXLELOAD => 20);
         end loop;
         return P;
      end ASP_Make;

      --  speed restrictions to ensure a permitted braking distance
      function PBD_Make (D_M : Natural; N : Natural) return T52.Packet_T is
         P : T52.Packet_T;
      begin
         P.Q_DIR := 1;
         P.Q_SCALE := 1;
         P.Q_TRACKINIT := 0;
         P.Has_D_PBD := True;
         P.D_PBD := 30_000;
         P.Q_PBDSR := 1;
         P.D_PBDSR := ETCS_Variables.D_PBDSR_T (D_M);
         P.L_PBDSR := 5;
         P.N_ITER := ETCS_Variables.N_ITER_T (N);
         for K in 1 .. N loop
            P.D_PBD_List (K) := (D_PBD => 30_000, Q_GDIR => 0, G_PBDSR => 0,
                                 Q_PBDSR => 1, D_PBDSR => 10,
                                 L_PBDSR => 5);
         end loop;
         return P;
      end PBD_Make;

      --  one slippery rail stretch (the default adhesion is not stored)
      function Adhesion_Make (D_M : Natural; N : Natural) return T71.Packet_T
      is
         pragma Unreferenced (N);
         P : T71.Packet_T;
      begin
         P.Q_DIR := 1;
         P.Q_SCALE := 1;
         P.D_ADHESION := ETCS_Variables.D_ADHESION_T (D_M);
         P.L_ADHESION := 5;
         P.M_ADHESION := 0;
         return P;
      end Adhesion_Make;

      function BMM_Make (D_M : Natural; N : Natural) return T67.Packet_T is
         P : T67.Packet_T;
      begin
         P.Q_DIR := 1;
         P.Q_SCALE := 1;
         P.D_TRACKCOND := ETCS_Variables.D_TRACKCOND_T (D_M);
         P.L_TRACKCOND := 5;
         P.N_ITER := ETCS_Variables.N_ITER_T (N);
         for K in 1 .. N loop
            P.D_TRACKCOND_List (K) := (D_TRACKCOND => 10, L_TRACKCOND => 5);
         end loop;
         return P;
      end BMM_Make;

      function Platform_Make (D_M : Natural; N : Natural) return T69.Packet_T
      is
         P : T69.Packet_T;
      begin
         P.Q_DIR := 1;
         P.Q_SCALE := 1;
         P.Q_TRACKINIT := 0;
         P.Has_D_TRACKCOND := True;
         P.D_TRACKCOND := ETCS_Variables.D_TRACKCOND_T (D_M);
         P.L_TRACKCOND := 5;
         P.N_ITER := ETCS_Variables.N_ITER_T (N);
         for K in 1 .. N loop
            P.D_TRACKCOND_List (K) :=
              (D_TRACKCOND => 10, L_TRACKCOND => 5, M_PLATFORM => 0,
               Q_PLATFORM => 0);
         end loop;
         return P;
      end Platform_Make;

      function ASP_N return Natural is (TD.ASP.Count);
      function PBD_N return Natural is (TD.PBD.Count);
      function Adhesion_N return Natural is (TD.Adhesion_Store.Count);
      function BMM_N return Natural is (TCo.Big_Metal_Masses.Count);
      function Platform_N return Natural is (TCo.Platforms.Count);
      function LX_N return Natural is (LX_Count);

      --  a level crossing of its own identity
      LX_Id : Natural := 0;
      function LX_Make (D_M : Natural; N : Natural) return T88.Packet_T is
         pragma Unreferenced (N);
      begin
         LX_Id := LX_Id mod 200 + 1;
         return LX_At (LX_Id, D_M);
      end LX_Make;


      --  packet 69 has no Carry of its own in the test support
      procedure Carry (G : Positive; K : Natural; P : T69.Packet_T) is
         W  : Writer_T;
         OK : Boolean;
      begin
         T69.Encode (P, W, OK);
         Check (OK, "Store edge: packet 69 encoded");
         Carry_Writer (G, K, W);
      end Carry;

      procedure Edge_ASP is new Edge (T51.Packet_T, ASP_Make, ASP_N, 12, 1);
      procedure Edge_PBD is new Edge (T52.Packet_T, PBD_Make, PBD_N, 12, 1);
      procedure Edge_Adhesion is new
        Edge (T71.Packet_T, Adhesion_Make, Adhesion_N, 1, 13);
      procedure Edge_BMM is new Edge (T67.Packet_T, BMM_Make, BMM_N, 20, 1);
      procedure Edge_Platforms is new
        Edge (T69.Packet_T, Platform_Make, Platform_N, 16, 1);
      procedure Edge_LX is new Edge (T88.Packet_T, LX_Make, LX_N, 1, 10);

      function Suit_Count return Natural is
         C : Natural := 0;
      begin
         for S of TD.Suitability loop
            if S.Used then
               C := C + 1;
            end if;
         end loop;
         return C;
      end Suit_Count;


      --  traction system (packet 39) and allowed current (packet 40):
      --  each replaces its store, the count stays one (3.7.3.1 e), p))
      procedure Replaced_Stores is
         Tr : T39.Packet_T;
         Cu : T40.Packet_T;
         W  : Writer_T;
         OK : Boolean;
      begin
         Start_X;
         Add_Group (Group (10, 120));
         Add_Group (Group (20, 140));
         Tr.Q_DIR := 1;
         Tr.Q_SCALE := 1;
         Tr.D_TRACTION := 1_000;
         Tr.M_VOLTAGE := 3;
         Tr.Has_NID_CTRACTION := True;
         Tr.NID_CTRACTION := 0;
         Cu.Q_DIR := 1;
         Cu.Q_SCALE := 1;
         Cu.D_CURRENT := 1_000;
         Cu.M_CURRENT := 100;
         Carry (1, 0, Tr);
         T40.Encode (Cu, W, OK);
         Check (OK, "Store edge: packet 40 encoded");
         Carry_Writer (1, 0, W);
         Tr.D_TRACTION := 1_200;
         Tr.M_VOLTAGE := 2;
         Cu.D_CURRENT := 1_200;
         Cu.M_CURRENT := 200;
         Carry (2, 0, Tr);
         declare
            W2 : Writer_T;
         begin
            T40.Encode (Cu, W2, OK);
            Check (OK, "Store edge: packet 40 encoded");
            Carry_Writer (2, 0, W2);
         end;
         Check (Encodes_OK, "Store edge: the telegrams encoded");
         Run_X (21_000);
         Check (TCo.Traction_Changes.Count = 1
                and then TCo.Traction_Changes.List (1).Value = 2 * 1_024
                and then TCo.Current_Changes.Count = 1
                and then TCo.Current_Changes.List (1).Value = 200
                and then All_Lost = 0,
                "Store edge: a second traction system and allowed current "
                & "replace the first, one each (3.7.3.1 e), p)); traction"
                & Natural'Image (TCo.Traction_Changes.Count) & ", current"
                & Natural'Image (TCo.Current_Changes.Count));
         EVC_Track_Conditions.Clear;
      end Replaced_Stores;

      --  the message of the level crossing Id, 0 if none
      function LX_Msg (Id : Natural) return Natural is
      begin
         for I in 1 .. EVC_Track_Description.Max_LX loop
            if TD.LX_Item (I).Used and then Natural (TD.LX_Item (I).Id) = Id
            then
               return TD.LX_Item (I).Msg;
            end if;
         end loop;
         return 0;
      end LX_Msg;
      LX_5 : Natural;

      MA_0     : MAu.MA_T;
      Base     : Natural;
      Brake_0  : Natural;
      Brake_Error : Natural renames
        SS_Seen (EVC_DMI_Port.SS_Balise_Read_Error_Brake);

      --  The capacities of the stores as numbers of their own: the user's
      --  decision of 2026-12-14, twice the "minimum memorised on board"
      --  of SUBSET-040 4.3.2.1 (its letter and number beside each; the
      --  TSRs 30 + 10); the level crossings' the user's of 2026-12-18,
      --  twice v) 10 as the others; the route suitability data's ours,
      --  kept by that decision (m) one list a type, 32 a packet's most)
      Decided_SSP         : constant := 100;  --  d) 50
      Decided_Gradients   : constant := 100;  --  f) 50
      Decided_ASP         : constant := 60;   --  o) 30
      Decided_TSR         : constant := 40;   --  e) 30
      Decided_Conditions  : constant := 40;   --  l) 20
      Decided_PBD         : constant := 32;   --  s) 16
      Decided_Adhesion    : constant := 20;   --  q) 10
      Decided_BMM         : constant := 10;   --  k) 5
      Decided_Platforms   : constant := 10;   --  t) 5
      Decided_Traction    : constant := 2;    --  j) 1
      Decided_Current     : constant := 2;    --  u) 1
      Decided_LX          : constant := 20;   --  v) 10
      Ours_Suitability    : constant := 32;   --  m)

      --  A unit's constant against the number decided for its store
      procedure Check_Capacity
        (Name : String; Unit_Value : Natural; Decided : Natural) is
      begin
         Check (Unit_Value = Decided,
                "Store capacity: " & Name & ", the unit's constant"
                & Natural'Image (Unit_Value) & ", decided"
                & Natural'Image (Decided)
                & " (the user's of 2026-12-14; SUBSET-040 4.3.2.1)");
      end Check_Capacity;
      --  3.8.5.1.5: the group 10 at 100 m gives an MA to 1100 m and Fill
      --  big metal masses from 600 m; the unlinked group 20 at 200 m an MA
      --  to 200 + Last_M m and one big metal mass at 1000 m. To 500 m the
      --  deletion of the shortened MA removes the ten, the message fits
      --  after it and is taken, as it is with nine stored (it fits as
      --  counted): the same store and MA. To 900 m the deletion leaves
      --  them: refused, the service brake of an unlinked group with the
      --  shortening noted, and at standstill the MA shortened to the
      --  train (decision: the user, 2026-12-17)
      procedure Group_Shortening (Fill : Positive; Last_M : Natural) is
         Short_0 : constant Natural :=
           SI_Seen (SI.Info_MA, SI.Change_Short_Refused);
         Saw_SB  : Boolean := False;
         function Last return Integer_64 is
           (if MAu.MA.Present and then MAu.MA.Count > 0
            then Est (MAu.MA.Sections (MAu.MA.Count).Finish) else -1);
      begin
         Start_X;
         Add_Group (Group (10, 100));
         Add_Group (Group (20, 200));
         Carry (1, 0, SSP ((1 => (0, 100, False))));
         Carry (1, 0, Grad ((1 => (0, 0))));
         Carry (1, 0, MA_Of ((1 => 1_000)));
         Carry (1, 1, BMM_Make (500, Fill - 1));
         Carry (2, 0, MA_Of ((1 => Last_M)));
         Carry (2, 1, BMM_Make (800, 0));
         Check (Encodes_OK, "group shortening: encoded");
         Run_X (15_000);
         Check (BMM_N = Fill and then Last = 110_000,
                "group shortening: the first group taken, got"
                & BMM_N'Image & Last'Image);
         while Train_Cm < 30_000 loop
            Step_X (1_000);
            Saw_SB := Saw_SB or else
              (TIU_Out /= 16#FFFF# and then TIU_Out mod 256 / 2 mod 2 = 1);
         end loop;
         if Last_M = 300 then
            Check (BMM_N = 1 and then Last = 50_000
                   and then SI_Seen (SI.Info_MA, SI.Change_Short_Refused)
                              = Short_0,
                   "group shortening: the room counted after the deletion "
                   & "of the shortened MA (3.8.5.1.5), the message taken "
                   & "with" & Fill'Image & " stored, got" & BMM_N'Image
                   & Last'Image);
         else
            Check (BMM_N = Fill and then Last = 110_000 and then Saw_SB
                   and then SI_Seen (SI.Info_MA, SI.Change_Short_Refused)
                              = Short_0 + 1,
                   "group shortening: no room after the deletion, refused "
                   & "with its shortened MA, the service brake, got"
                   & BMM_N'Image & Last'Image & Saw_SB'Image);
            --  the group marked linked (Q_LINK 1), not announced
            Check (Pos_Seen (12) = 1 and then Pos_Seen (4) = 1,
                   "group shortening: the refused group's record (code "
                   & "12, SUBSET-027 message 12) and its reaction's (code "
                   & "4) on the JRU, got" & Pos_Seen (12)'Image
                   & Pos_Seen (4)'Image);
            Stand;
            Stand;
            Check (MAu.MA.Withdrawn,
                   "group shortening: at standstill the MA shortened to the "
                   & "train (3.16.2.5.2 by analogy)");
         end if;
         EVC_Track_Description.Clear;
         EVC_Track_Conditions.Clear;
      end Group_Shortening;

      --  4.8.5.5, 3.8.5.1.5: level 2 in FS with the RBC's MA to 1600 m;
      --  the RBC's message 24 brings forty track conditions from 900 m to
      --  1295 m, the store full; the group 10 at 100 m announces level 1
      --  at 300 m; the group 20 at 250 m gives an MA to 250 + Last_M m
      --  with one track condition at 1400 m (beyond the forty, so that
      --  its own profile cuts none of them), kept in the transition
      --  buffer (4.8.3 [1]) and released at 300 m. To 900 m the deletion
      --  of the shortened MA removes the forty: taken, no brake. To
      --  1350 m it leaves them: refused, the service brake. To 2000 m (no
      --  shortening): refused, the service brake of a refused set
      --  (decision: the user, 2026-12-14). The brake in the release's
      --  cycle (React_To_Released), and at standstill the MA shortened
      --  to the train; the train interface's speed is 10 m/s here.
      --  Standing: the train stops at 260 m and the RBC orders level 1
      --  now (packet 41 in a message 24): the set released with the
      --  train at standstill, its refused shortening withdraws the MA
      --  to the train (decision: the user, 2026-12-17, "a shortening
      --  never gets ignored"). Second: the group 30 at 256 m (a
      --  gradient and an SSP, room for both) kept and released after
      --  the group 20's set, so that the release goes on after the
      --  refused one
      procedure Set_Shortening (Last_M   : Natural;
                                Standing : Boolean := False;
                                Second   : Boolean := False) is
         SB_At   : Natural := 0;
         Cycle   : Natural := 0;
         Rel_At  : Natural := 0;
         SB_Cm   : Integer_64 := 0;
         function TC_N return Natural is (TCo.Conditions.Count);
         --  the RBC's message 24 (LRBG the group 20): level 1 now
         function Level_1_Now return EVC_Bytes.Byte_Array is
            W  : Writer_T;
            V  : ETCS_Message.Value_Array := (others => 0);
            OK : Boolean;
         begin
            V (3) := Interfaces.Unsigned_64
              (EVC_Radio.T_Train_At
                 (Interfaces.Unsigned_64 (EVC_Core.Time_Ms)));
            V (5) := 123;
            V (6) := 20;
            Start_Message (W, ETCS_Message_Catalogue.Track_M24, V);
            ETCS_Track_Packets.P41.Encode
              (EVC_Test_Levels.Order (ETCS_Variables.M_LEVELTR_Level_1, -1),
               W, OK);
            Check (OK, "set shortening: packet 41 encoded");
            return Message_Bytes (W);
         end Level_1_Now;
         --  the RBC's message 24 (referring to the group 10) with forty
         --  track conditions from 500 m to 895 m in two packets 68
         function Forty return EVC_Bytes.Byte_Array is
            W  : Writer_T;
            V  : ETCS_Message.Value_Array := (others => 0);
            OK : Boolean;
         begin
            V (3) := Interfaces.Unsigned_64
              (EVC_Radio.T_Train_At
                 (Interfaces.Unsigned_64 (EVC_Core.Time_Ms)));
            V (5) := 123;
            V (6) := 10;
            Start_Message (W, ETCS_Message_Catalogue.Track_M24, V);
            T68.Encode (Conditions (800, 19), W, OK);
            Check (OK, "set shortening: packet 68 encoded");
            T68.Encode (Conditions (1_000, 19), W, OK);
            Check (OK, "set shortening: packet 68 encoded");
            return Message_Bytes (W);
         end Forty;
         function Last return Integer_64 is
           (if MAu.MA.Present and then MAu.MA.Count > 0
            then Est (MAu.MA.Sections (MAu.MA.Count).Finish) else -1);
         function Braking return Boolean is
           (TIU_Out /= 16#FFFF# and then TIU_Out mod 256 / 2 mod 2 = 1);
         Name : constant String := "set shortening" & Last_M'Image
           & (if Standing then " standing" else "")
           & (if Second then " second" else "") & ": ";
      begin
         Start_X;
         EVC_Core.Set_Mode_For_Test (M_FS, L2);
         Add_Group (Group (10, 100));
         Carry (1, 0, EVC_Test_Levels.Order
                        (ETCS_Variables.M_LEVELTR_Level_1, 200));
         Add_Group (Group (20, 250));
         Carry (2, 0, MA_Of ((1 => Last_M)));
         Carry (2, 1, Grad ((1 => (0, 0), 2 => (2500, End_Mark))));
         Carry (2, 1, SSP ((1 => (0, 100, False),
                            2 => (2500, End_Mark, False))));
         Carry (2, 1, Conditions (1_150, 0));
         if Second then
            Add_Group (Group (30, 256));
            Carry (3, 0, Grad ((1 => (0, 0), 2 => (2500, End_Mark))));
            Carry (3, 0, SSP ((1 => (0, 100, False),
                               2 => (2500, End_Mark, False))));
         end if;
         Check (Encodes_OK, Name & "encoded");
         EVC_Test_Authority.Establish_Session;
         Run_X (15_000);
         Give_Radio_Message
           (1, EVC_Test_Authority.Radio_MA (10, (600, 900)));
         Stand_X (100);
         Give_Radio_Message (1, Forty);
         Stand_X (100);
         Check (TC_N = 40 and then Last = 160_000,
                Name & "the RBC's MA and its forty taken, got"
                & TC_N'Image & Last'Image);
         if Standing then
            Run_X (26_000, 40);
            Stand_X (300);
            Check (EVC_Odometry.Standstill and then EVC_Levels.Level = L2
                   and then SI.Balise_Buffered = (if Second then 2 else 1),
                   Name & "standing at 260 m in level 2, the sets kept, got"
                   & SI.Balise_Buffered'Image);
            Give_Radio_Message (1, Level_1_Now);
            for K in 1 .. 4 loop
               Stand_X (100);
               Cycle := Cycle + 1;
               if Rel_At = 0 and then EVC_Levels.Level = L1 then
                  Rel_At := Cycle;
               end if;
               if SB_At = 0 and then Braking then
                  SB_At := Cycle;
               end if;
               if SB_Cm = 0 and then MAu.MA.Withdrawn then
                  SB_Cm := Integer_64 (Cycle);
               end if;
            end loop;
            Check (Rel_At > 0 and then SI.Balise_Buffered = 0,
                   Name & "level 1 now at standstill, the sets released");
            if Last_M = 1_100 then
               --  the refused shortening withdrawn to the train by the
               --  Evaluate of the cycle after the release (A.3.4.1.3
               --  [11]), the longer MA to 1600 m no longer in force
               Check (MAu.MA.Withdrawn
                      and then SB_Cm = Integer_64 (Rel_At + 1)
                      and then SI_Seen (SI.Info_MA, SI.Change_Short_Refused)
                               = 1,
                      Name & "the set's refused shortening withdraws the "
                      & "MA at standstill in the cycle after the release, "
                      & "got withdrawn in" & SB_Cm'Image & ", released in"
                      & Rel_At'Image & ", records"
                      & SI_Seen (SI.Info_MA, SI.Change_Short_Refused)'Image);
            else
               --  no shortening: refused, the brake requested and the
               --  location based information shortened to the train at
               --  standstill by the Evaluate of the cycle after the
               --  release (3.16.2.4.4.2: no exception for a train already
               --  standing; the user, 2026-12-18), no record of a refused
               --  shortening
               Check (MAu.MA.Withdrawn
                      and then SB_Cm = Integer_64 (Rel_At + 1)
                      and then SI_Seen (SI.Info_MA, SI.Change_Short_Refused)
                               = 0,
                      Name & "refused without a shortening at standstill: "
                      & "the MA withdrawn to the train in the cycle after "
                      & "the release (3.16.2.4.4.2), got withdrawn in"
                      & SB_Cm'Image & ", released in" & Rel_At'Image);
            end if;
            EVC_Track_Description.Clear;
            EVC_Track_Conditions.Clear;
            return;
         end if;
         while Train_Cm < 32_000 loop
            Step_X (40);
            Cycle := Cycle + 1;
            if Rel_At = 0 and then EVC_Levels.Level = L1 then
               Rel_At := Cycle;
            end if;
            if SB_At = 0 and then Braking then
               SB_At := Cycle;
               SB_Cm := Train_Cm;
            end if;
         end loop;
         Check (Rel_At > 0 and then SI.Balise_Buffered = 0,
                Name & "level 1 at 300 m, the set released");
         --  the records of the release reach the JRU (SI_Seen cleared by
         --  Start_X): no room once for a refused set; its MA to 1350 m
         --  against the stored 1600 m a shortening refused (3.8.5.1.3),
         --  to 2000 m none; the set taken after the deletion neither
         Check (SI_Seen (SI.Info_Group, SI.Change_No_Room)
                  = (if Last_M = 650 then 0 else 1)
                and then SI_Seen (SI.Info_MA, SI.Change_Short_Refused)
                           = (if Last_M = 1_100 then 1 else 0),
                Name & "the release's records on the JRU, no room"
                & SI_Seen (SI.Info_Group, SI.Change_No_Room)'Image
                & ", shortening refused"
                & SI_Seen (SI.Info_MA, SI.Change_Short_Refused)'Image);
         if Last_M = 650 then
            Check (TC_N = 1 and then Last = 90_000 and then SB_At = 0,
                   Name & "the room counted after the deletion of the "
                   & "shortened MA (3.8.5.1.5), the set taken, no brake, got"
                   & TC_N'Image & Last'Image & SB_Cm'Image);
         else
            --  the set released in the cycle of the transition, after
            --  the modes step and before the procedures: its reaction
            --  requested at the release, the brake on the train interface
            --  in that cycle (EVC_Core.Stored.React_To_Released)
            Check (TC_N = 40 and then Last = 160_000
                   and then SB_At = Rel_At,
                   Name & "no room, the set refused, the service brake on "
                   & "the train interface (cycle" & SB_At'Image
                   & ", released in" & Rel_At'Image & ", at" & SB_Cm'Image
                   & " cm), got" & TC_N'Image & Last'Image);
            --  the position's records of the refusal on the JRU: the
            --  group's (EVC_Position.Inconsistent_Unlinked, code 13:
            --  SUBSET-027 message 12, M_ERROR 2) and the reaction's
            --  (Linking_Reaction, code 4)
            Check (Pos_Seen (13) = 1 and then Pos_Seen (4) = 1,
                   Name & "the refused set's group and reaction recorded "
                   & "on the JRU, got" & Pos_Seen (13)'Image
                   & Pos_Seen (4)'Image);
            Stand;
            Stand;
            Check (MAu.MA.Withdrawn
                   and then not (TIU_Out /= 16#FFFF#
                                 and then TIU_Out mod 256 / 2 mod 2 = 1),
                   Name & "at standstill the MA shortened to the train "
                   & "(3.16.2.4.4.2 by analogy), the brake released");
         end if;
         EVC_Track_Description.Clear;
         EVC_Track_Conditions.Clear;
      end Set_Shortening;

   begin
      Check_Capacity ("SSP", TD.SSP_Capacity, Decided_SSP);
      Check_Capacity ("gradients", TD.Gradient_Capacity, Decided_Gradients);
      Check_Capacity ("axle load speed profile", TD.ASP_Capacity,
                      Decided_ASP);
      Check_Capacity ("TSR", TD.TSR_Capacity, Decided_TSR);
      Check_Capacity ("track conditions", TCo.Condition_Capacity,
                      Decided_Conditions);
      Check_Capacity ("permitted braking distance", TD.PBD_Capacity,
                      Decided_PBD);
      Check_Capacity ("adhesion", TD.Adhesion_Capacity, Decided_Adhesion);
      Check_Capacity ("big metal masses", TCo.BMM_Capacity, Decided_BMM);
      Check_Capacity ("platforms", TCo.Platform_Capacity, Decided_Platforms);
      Check_Capacity ("traction", TCo.Traction_Capacity, Decided_Traction);
      Check_Capacity ("allowed current", TCo.Current_Capacity,
                      Decided_Current);
      Check_Capacity ("level crossings",
                      EVC_Track_Description.Max_LX, Decided_LX);
      Check_Capacity ("route suitability data (ours)",
                      EVC_Track_Description.Max_Suitability, Ours_Suitability);

      --  gradients: four groups of 24, 24, 24 and 28, one after the other
      --  from the first group on, fill the store; a fifth beyond is refused; a sixth whose
      --  profile starts at its own group cuts the elements beyond it and
      --  is taken (its own cut counted, 3.7.3.1 b)
      Start_X;
      Base := TD.Gradients.Count;
      for G in 1 .. 6 loop
         Add_Group (Group (10 * G, Integer_64 (100 + 20 * G)));
      end loop;
      for G in 1 .. 4 loop
         Carry (G, 0, Grads (220 * G - 220,
                             (if G = 4 then 28 - Base else 24)));
      end loop;
      Carry (5, 0, Grads (3_000, 24));
      Carry (1, 1, SSP ((1 => (0, 160, False))));
      Check (Encodes_OK, "Store full: the telegrams encoded");
      Run_X (21_000);
      Check (TD.Gradients.Count = TD.Gradient_Capacity and then TD.Lost = 0
             and then SI_Seen (SI.Info_Group, No_Room) = 1,
             "Store full: gradients, the store filled, the message beyond "
             & "refused (3.16.1.4); gradients"
             & Natural'Image (TD.Gradients.Count) & ", base"
             & Natural'Image (Base) & " " & Mode_T'Image (EVC_Core.Mode)
             & Boolean'Image (Encodes_OK));
      Carry (6, 0, Grads (0, 24));
      Check (Encodes_OK, "Store full: the telegrams encoded");
      Run_X (23_000);
      Check (TD.Gradients.Count < TD.Gradient_Capacity and then TD.Gradients.Count >= 24
             and then TD.Lost = 0
             and then SI_Seen (SI.Info_Group, No_Room) = 1,
             "Store full: gradients, a message that would overflow before "
             & "its own cut and fits after it taken (3.7.3.1 b); gradients"
             & Natural'Image (TD.Gradients.Count));
      EVC_Track_Description.Clear;

      --  the static speed profile: five groups of 20 (packet 27,
      --  SUBSET-040 4.3.2.1 d: 31 iterations) fill it, a sixth is refused
      Start_X;
      Base := TD.SSP.Count;
      for G in 1 .. 6 loop
         Add_Group (Group (10 * G, Integer_64 (100 + 20 * G)));
      end loop;
      for G in 1 .. 5 loop
         Carry (G, 0, Speeds (180 * G - 180, (if G = 5 then 20 - Base
                                              else 20)));
      end loop;
      Carry (6, 0, Speeds (1_000, 10));
      Check (Encodes_OK, "Store full: the telegrams encoded");
      Run_X (23_000);
      Check (TD.SSP.Count = TD.SSP_Capacity and then TD.Lost = 0
             and then SI_Seen (SI.Info_Group, No_Room) = 1,
             "Store full: the SSP filled, the message beyond refused; SSP"
             & Natural'Image (TD.SSP.Count) & ", base" & Natural'Image (Base)
             & Boolean'Image (Encodes_OK));
      EVC_Track_Description.Clear;

      --  the track conditions: five packets 68 of 10 (SUBSET-040
      --  4.3.2.1 l: 19 iterations at most); the fifth refused
      Start_X;
      for G in 1 .. 5 loop
         Add_Group (Group (10 * G, Integer_64 (100 + 20 * G)));
         Carry (G, 0, Conditions (400 + 150 * G, 9));
      end loop;
      Carry (1, 1, SSP ((1 => (0, 160, False))));
      Check (Encodes_OK, "Store full: the telegrams encoded");
      Run_X (25_000);
      Check (TCo.Conditions.Count = TCo.Condition_Capacity
             and then TCo.Conditions.Lost = 0
             and then SI_Seen (SI.Info_Group, No_Room) = 1,
             "Store full: track conditions, the fifth packet refused; "
             & "conditions" & Natural'Image (TCo.Conditions.Count));
      EVC_Track_Conditions.Clear;

      --  TSRs: the store filled to its last place by three groups (18,
      --  20, 2), the first group's near the track's start
      Start_X;
      for G in 1 .. 6 loop
         Add_Group (Group (10 * G, Integer_64 (100 + 20 * G)));
      end loop;
      Add_Group (Group (70, 1_400));
      Carry (1, 0, SSP ((1 => (0, 160, False))));
      for G in 1 .. 3 loop
         for K in 0 .. 1 loop
            for I in 1 .. (if G = 1 then 9 elsif G = 2 then 10 else 1) loop
               Carry (G, K, TSR_At ((if G = 1 then 20 else 1_000 + 150 * G)
                                    + 2 * (10 * K + I)));
            end loop;
         end loop;
      end loop;
      Check (Encodes_OK, "Store full: the telegrams encoded");
      Run_X (21_000);
      Check (TD.TSR.Count = TD.TSR_Capacity and then TD.Lost = 0
             and then SI_Seen (SI.Info_Group, No_Room) = 0,
             "Store full: a store filled to its last place, every TSR taken "
             & "(SUBSET-040 4.3.2.1 e); TSRs" & Natural'Image (TD.TSR.Count));
      --  one more TSR, with an MA shorter than the one held: the message
      --  refused as a whole, the reaction of an inconsistent linked group
      --  whose linking is not checked: the service brake, Balise read
      --  error (3.16.1.1, 3.16.1.4, 3.16.2.4.4)
      MA_0 := MAu.MA;
      Brake_0 := Brake_Error;
      Carry (6, 0, TSR_At (1_900));
      Carry (6, 1, MA_Of ((1 => 30)));
      Check (Encodes_OK, "Store full: the telegrams encoded");
      Run_X (23_000);
      Check (TD.TSR.Count = TD.TSR_Capacity and then TD.Lost = 0
             and then SI_Seen (SI.Info_Group, No_Room) = 1,
             "Store full: a group's message without room refused as a "
             & "whole, nothing dropped (3.16.1.4); TSRs"
             & Natural'Image (TD.TSR.Count) & ", lost"
             & Natural'Image (TD.Lost));
      Check (MAu."=" (MAu.MA, MA_0),
             "Store full: the shorter MA of the refused message not taken");
      Check (Brake_Error > Brake_0,
             "Store full: the service brake and Balise read error of a "
             & "message refused (3.16.2.4.4, 3.16.2.4.4.3)");
      --  the elements passed deleted (A.3.1): room again
      Check (Encodes_OK, "Store full: the telegrams encoded");
      Run_X (130_000);
      Check (TD.TSR.Count = TD.TSR_Capacity - 18,
             "Store full: the TSRs passed deleted (A.3.1); TSRs"
             & Natural'Image (TD.TSR.Count));
      Carry (7, 0, TSR_At (100));
      Check (Encodes_OK, "Store full: the telegrams encoded");
      Run_X (145_000);
      Check (TD.TSR.Count = TD.TSR_Capacity - 17 and then TD.Lost = 0
             and then SI_Seen (SI.Info_Group, No_Room) = 1,
             "Store full: a TSR taken again once the passed ones are "
             & "deleted; TSRs" & Natural'Image (TD.TSR.Count));
      EVC_Track_Description.Clear;

      --  3.11.5.5, 3.11.5.9: a packet 66 is taken after the packets 65 of
      --  its message, so the TSR it revokes still holds its place when
      --  they are appended: a full store of revocable TSRs refuses a
      --  message that revokes one and brings another (else the new one
      --  would be dropped), and one that brings a TSR and revokes it
      Start_X;
      for G in 1 .. 7 loop
         Add_Group (Group (10 * G, Integer_64 (100 + 20 * G)));
      end loop;
      Carry (1, 0, SSP ((1 => (0, 160, False))));
      for G in 1 .. 3 loop
         for K in 0 .. 1 loop
            for I in 1 .. (if G = 1 then 9 elsif G = 2 then 10 else 1) loop
               declare
                  P : T65.Packet_T :=
                    TSR_At (1_000 + 150 * G + 2 * (10 * K + I));
               begin
                  P.NID_TSR :=
                    ETCS_Variables.NID_TSR_T (20 * (G - 1) + 10 * K + I);
                  Carry (G, K, P);
               end;
            end loop;
         end loop;
      end loop;
      declare
         Revoke : T66.Packet_T;
         Again  : T65.Packet_T := TSR_At (2_900);
      begin
         Revoke.Q_DIR := 1;
         Revoke.NID_TSR := 1;
         Again.NID_TSR := 200;
         Carry (6, 0, Again);
         Carry (6, 0, Revoke);
         Revoke.NID_TSR := 201;
         Again.NID_TSR := 201;
         Carry (7, 0, Again);
         Carry (7, 0, Revoke);
      end;
      Check (Encodes_OK, "Store full: the telegrams encoded");
      Run_X (21_000);
      Check (TD.TSR.Count = TD.TSR_Capacity and then TD.Lost = 0,
             "Store full: a store of revocable TSRs filled; TSRs"
             & Natural'Image (TD.TSR.Count));
      Run_X (25_000);
      Check (TD.TSR.Count = TD.TSR_Capacity and then TD.Lost = 0
             and then SI_Seen (SI.Info_Group, No_Room) >= 2,
             "Store full: a message revoking a TSR and bringing another, "
             & "and one bringing a TSR and revoking it, refused at their "
             & "peak, nothing dropped (3.11.5.5, 3.16.1.4); TSRs"
             & Natural'Image (TD.TSR.Count) & ", lost"
             & Natural'Image (TD.Lost) & ", refused"
             & Natural'Image (SI_Seen (SI.Info_Group, No_Room)));
      EVC_Track_Description.Clear;

      --  the records of one cycle (SI.Max_Events, the bound proposed to
      --  the user): two groups whose TSRs make a record each; the
      --  groups' cycle at the bound puts its records and no
      --  count, one more is dropped and its count put in a record of its
      --  own after those kept (SUBSET-027 4.2.4.255)
      declare
         Base : Natural;
         function Total return Natural is
            S : Natural := 0;
         begin
            for I in SI_Seen'Range (1) loop
               for C in SI_Seen'Range (2) loop
                  S := S + SI_Seen (I, C);
               end loop;
            end loop;
            return S;
         end Total;
         procedure Fill (T : Natural) is
         begin
            --  two groups 3 m apart, passed in one cycle of 10 m
            Start_X;
            Add_Group (Group (10, 121));
            Add_Group (Group (20, 124));
            Carry (1, 0, SSP ((1 => (0, 160, False))));
            for I in 1 .. T loop
               Carry ((I - 1) / 20 + 1, (I - 1) / 10 mod 2,
                      TSR_At (1_000 + 2 * I));
            end loop;
            Check (Encodes_OK, "Records of a cycle: the telegrams encoded");
            Run_X (21_000);
         end Fill;
         Lost : Natural renames SI_Seen (SI.Info_Records, SI.Change_Lost);
      begin
         Fill (1);
         Base := Total - 1;
         Fill (SI.Max_Events - Base);
         Check (Total = SI.Max_Events and then Lost = 0
                and then SI_Seen (SI.Info_TSR, SI.Change_Stored)
                           = SI.Max_Events - Base,
                "Records of a cycle: at the bound every record put, no "
                & "count; records" & Total'Image & ", base" & Base'Image);
         Fill (SI.Max_Events - Base + 1);
         Check (Lost = 1
                and then SI_Detail (SI.Info_Records, SI.Change_Lost) = 1
                and then Total = SI.Max_Events + 1
                and then SI_Seen (SI.Info_TSR, SI.Change_Stored)
                           >= SI.Max_Events - Base,
                "Records of a cycle: one beyond the bound dropped, its "
                & "count on the JRU after the records kept; records"
                & Total'Image & ", lost" & Lost'Image & " of"
                & SI_Detail (SI.Info_Records, SI.Change_Lost)'Image);
         EVC_Track_Description.Clear;
      end;

      --  the level crossings (3.12.5.3, SUBSET-040 4.3.2.1 v: 10 a
      --  message): ten identities, ten more fill the store (the user's
      --  bound of 2026-12-18), a message with a twenty-first and one it
      --  replaces refused as a whole, one that only replaces an identity
      --  taken
      Start_X;
      Add_Group (Group (10, 120));
      Add_Group (Group (20, 140));
      Add_Group (Group (30, 220));
      Add_Group (Group (40, 300));
      Carry (1, 0, SSP ((1 => (0, 160, False))));
      for I in 1 .. 10 loop
         Carry (1, (if I <= 5 then 0 else 1), LX_At (I, 1_000 + 20 * I));
      end loop;
      for I in 11 .. 20 loop
         Carry (2, (if I <= 15 then 0 else 1), LX_At (I, 1_000 + 20 * I));
      end loop;
      Carry (3, 0, LX_At (21, 1_500));
      Carry (3, 0, LX_At (5, 1_600));
      Carry (4, 0, LX_At (5, 1_700));
      Check (Encodes_OK, "Store full: the telegrams encoded");
      Run_X (21_000);
      Check (LX_Count = 20 and then TD.Lost = 0
             and then SI_Seen (SI.Info_Group, No_Room) = 0,
             "Store full: twenty level crossings taken, the store at its "
             & "edge; level crossings" & Natural'Image (LX_Count));
      LX_5 := LX_Msg (5);
      Run_X (25_000);
      Check (LX_Count = 20 and then TD.Lost = 0
             and then SI_Seen (SI.Info_Group, No_Room) = 1
             and then LX_Msg (5) = LX_5,
             "Store full: a twenty-first level crossing refused with its "
             & "message, nothing dropped (3.16.1.4); level crossings"
             & Natural'Image (LX_Count) & ", lost" & Natural'Image (TD.Lost)
             & ", refused"
             & Natural'Image (SI_Seen (SI.Info_Group, No_Room)));
      Run_X (90_000);
      Check (LX_Count = 20 and then TD.Lost = 0
             and then SI_Seen (SI.Info_Group, No_Room) = 1
             and then LX_Msg (5) > LX_5,
             "Store full: a twenty-first level crossing refused with its "
             & "message, nothing dropped; one replacing an identity taken "
             & "(3.12.5.3, 3.16.1.4); level crossings"
             & Natural'Image (LX_Count) & ", lost" & Natural'Image (TD.Lost)
             & ", refused"
             & Natural'Image (SI_Seen (SI.Info_Group, No_Room)));
      EVC_Track_Description.Clear;

      --  route suitability (packet 70, 3.7.3.1 h) to j)): 32 loading
      --  gauges in two packets of one message fill the store; 33 refused
      Start_X;
      Add_Group (Group (10, 120));
      Add_Group (Group (20, 140));
      Add_Group (Group (30, 220));
      Carry (1, 0, SSP ((1 => (0, 160, False))));
      Carry (1, 0, Gauges (1_000, 15));
      Carry (1, 1, Gauges (1_400, 15));
      Carry (3, 0, Gauges (2_000, 16));
      Carry (3, 1, Gauges (2_400, 15));
      Check (Encodes_OK, "Store full: the telegrams encoded");
      Run_X (21_000);
      Check (Suit_Count = 32 and then TD.Lost = 0
             and then SI_Seen (SI.Info_Group, No_Room) = 0,
             "Store full: 32 route suitability data taken, the store at its "
             & "edge; data" & Natural'Image (Suit_Count));
      Run_X (25_000);
      Check (Suit_Count = 32 and then TD.Lost = 0
             and then SI_Seen (SI.Info_Group, No_Room) = 1,
             "Store full: 33 route suitability data refused with their "
             & "message, nothing dropped (3.16.1.4); data"
             & Natural'Image (Suit_Count) & ", lost"
             & Natural'Image (TD.Lost));
      EVC_Track_Description.Clear;

      --  every store at its edge (the user's rule; SUBSET-040 4.3.2.1)
      Edge_ASP ("axle load speed profile", Decided_ASP);
      Edge_PBD ("permitted braking distance", Decided_PBD);
      Edge_Adhesion ("adhesion", Decided_Adhesion);
      Edge_BMM ("big metal masses", Decided_BMM);
      Edge_Platforms ("platforms", Decided_Platforms);
      Edge_LX ("level crossings", Decided_LX);
      Replaced_Stores;
      Group_Shortening (10, 300);
      Group_Shortening (9, 300);
      Group_Shortening (10, 700);
      Set_Shortening (650);
      Set_Shortening (1_100);
      Set_Shortening (1_750);
      Set_Shortening (1_100, Standing => True);
      Set_Shortening (1_100, Standing => True, Second => True);
      Set_Shortening (1_100, Second => True);
      Set_Shortening (1_750, Standing => True);
   end Scenario_Store_Full;


end EVC_Test_Profiles;
