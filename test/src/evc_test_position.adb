with EVC_Test_Support;  use EVC_Test_Support;
with ETCS_Message;
with ETCS_Message_Catalogue;
with ETCS_Track_Packets.P58;
with ETCS_Track_Packets.P5;
with ETCS_Track_Packets.P16;
with ETCS_Track_Packets.P79;
with ETCS_Track_Packets.P49;
with ETCS_Track_Packets.P138;
with ETCS_Track_Packets.P136;
with ETCS_Catalogue;
with ETCS_Train_Packets.P0;
with ETCS_Train_Packets.P1;
with ETCS_Variables;
with EVC_Acceptance;
with EVC_Bytes;
with EVC_Config;
with EVC_Core;
with EVC_DMI_Port;
with EVC_Levels;
with EVC_Radio;
with EVC_Radio_Authority;
with EVC_Retained;
with EVC_Test_Authority;
with EVC_Test_Levels;
with EVC_Distances;
with EVC_Linking;
with EVC_LS_Display;
with EVC_Supervision_Input;
with EVC_Location;
with EVC_Modes;
with EVC_National_Values;
with EVC_Odometry;
with EVC_Ports;
with EVC_Position;
with EVC_Procedures;
with EVC_Stored_Information;
with EVC_Train_Data;
with Interfaces;
with Sim_Telegrams;

package body EVC_Test_Position is

   package T5 renames ETCS_Track_Packets.P5;
   package R0 renames ETCS_Train_Packets.P0;
   package Pos renames EVC_Position;
   package Odo renames EVC_Odometry;
   package T58 renames ETCS_Track_Packets.P58;
   package T79 renames ETCS_Track_Packets.P79;
   package R1 renames ETCS_Train_Packets.P1;

   use type EVC_Location.Anchor_T;
   use type EVC_Distances.Cm_T;
   use type EVC_Distances.Sense_T;
   use type EVC_Distances.Direction_T;
   use type T5.Packet_T;
   use type R0.Packet_T;
   use type Pos.Status_T;
   use type Pos.Report_Kind_T;
   use type Pos.Cab_T;
   use type Odo.Cold_T;
   use type R1.Packet_T;
   use type ETCS_Variables.NID_BG_T;
   use type ETCS_Variables.Q_LINKREACTION_T;
   use type ETCS_Variables.D_LRBG_T;
   use type ETCS_Variables.NID_C_T;
   use type ETCS_Variables.Q_SCALE_T;
   use type ETCS_Variables.L_DOUBTOVER_T;
   use type ETCS_Variables.L_DOUBTUNDER_T;
   use type ETCS_Variables.Q_DIRLRBG_T;
   use type ETCS_Variables.Q_DLRBG_T;
   use type ETCS_Variables.Q_DIRTRAIN_T;
   use type ETCS_Variables.V_TRAIN_T;
   use type ETCS_Variables.M_MODE_T;
   use type ETCS_Variables.M_LEVEL_T;
   use type ETCS_Variables.Q_INTEGRITY_T;
   use EVC_Modes;
   use EVC_Ports;
   use Interfaces;

   procedure Scenario_Position_First_Group is
      P : R0.Packet_T;
   begin
      Start_Track;
      Add_Group (Group (10, 100));
      Check (Pos.Status = Pos.Unknown and then not Pos.LRBG.Valid,
             "first group: position unknown before");
      Check (Pos.Report_Kind = Pos.Report_P0
             and then Pos.Position_Report (M_SB, L1).NID_BG = 16383
             and then Pos.Position_Report (M_SB, L1).D_LRBG = 32767,
             "first group: LRBG unknown in the report (3.6.2.2.2.1)");
      Run_To (10_000);
      Check (Pos.Status = Pos.Unknown and then Pos.Passage_Open,
             "first group: balise 1 read, the passage is open");
      Run_To (20_000);
      Check (Pos.Status = Pos.Valid, "first group: position valid");
      Check (Pos.LRBG.Valid and then Pos.LRBG.Id.NID_BG = 10
             and then Pos.LRBG.X = 10_000
             and then Pos.LRBG.Orientation = EVC_Distances.Plus
             and then Pos.LRBG.Locacc = 1_200,
             "first group: LRBG, its location reference, orientation, "
             & "Q_NVLOCACC");
      Check (Pos.SOLR = Pos.LRBG, "first group: the SOLR is the LRBG");
      Check (Pos.Estimated_Front = 10_300,
             "first group: estimated front end 100 m + antenna 3 m, got"
             & EVC_Distances.Cm_T'Image (Pos.Estimated_Front));
      --  2 % of 110 m since the sample before the detection
      Check (Pos.Doubt_Over = 1_420 and then Pos.Doubt_Under = 1_420,
             "first group: confidence 12 m + 2.2 m, got"
             & EVC_Distances.Cm_T'Image (Pos.Doubt_Over));
      Check (Pos.Min_Safe_Front = 10_300 - 1_420
             and then Pos.Max_Safe_Front = 10_300 + 1_420,
             "first group: min and max safe front ends");
      Check (JRU_Seen (10) = 1 and then JRU_Id (10) = Id (10)
             and then JRU_Seen (8) = 1 and then JRU_Last (8, 2) = 1,
             "first group: JRU new LRBG and position valid");
      Check (Seen.LRBG_Passed and then not Seen.Location_Passed,
             "first group: report trigger 3.6.5.1.4 j)");
      Check (Onboard_Field (1) / 32 mod 2 = 1,
             "first group: MSG_ONBOARD position valid, got"
             & Img (Onboard_Field (1)));
      Stand;
      Check (Pos.Report_Triggers.Standstill_Reached,
             "first group: standstill reached (3.6.5.1.4 a)");
      P := Pos.Position_Report (M_SB, L1);
      Check (P.NID_C = 123 and then P.NID_BG = 10 and then P.Q_SCALE = 0
             and then P.D_LRBG = 1_030
             and then P.L_DOUBTOVER = 142 and then P.L_DOUBTUNDER = 142
             and then P.Q_DIRLRBG = 1 and then P.Q_DLRBG = 1
             and then P.Q_DIRTRAIN = 1 and then P.V_TRAIN = 127
             and then P.M_MODE = 6 and then P.M_LEVEL = 2
             and then P.Q_INTEGRITY = 0,
             "first group: packet 0");
      Check (Round_Trip (P), "first group: packet 0 round trip");
      Step (1_000);
      Check (Pos.Report_Triggers.Standstill_Left
             and then Pos.Position_Report (M_SB, L1).V_TRAIN = 7,
             "first group: standstill left, 36 km/h reported as 7");
      Check_Golden ("position_first_group");

      --  3.6.2.2.2 a) second bullet, 3.6.2.2.2.1, 3.6.4.2.2 b), 3.6.1.3:
      --  without linking, a group marked as unlinked becomes the SOLR and
      --  an ORBG, the position is valid, the LRBG stays "unknown"
      --  (what SUBSET-076 3070200_02 step 42 means; its telegram is
      --  marked linked, see test/s076/triage.csv S7fe2b1bf)
      Start_Track;
      Add_Group (Group (80, 100));
      Track (1).Linked := False;
      Run_To (20_000);
      Check (Pos.Status = Pos.Valid and then not Pos.LRBG.Valid
             and then Pos.SOLR.Valid and then Pos.SOLR.Id.NID_BG = 80
             and then Pos.Unlinked_ORBG (1).Id.NID_BG = 80
             and then Pos.Position_Report (M_SB, L1).NID_BG = 16383,
             "unlinked first group: the SOLR, an ORBG, LRBG unknown");
   end Scenario_Position_First_Group;

   --  Linked groups with their windows met (3.4.4.4.3, 3.4.4.4.6 a):
   --  each becomes LRBG and SOLR with the accuracy of the linking
   --  (3.6.4.1.3); a location item of packet 58 follows by the linking
   --  distance (3.6.4.2.5 a), and its "max" location passes
   procedure Scenario_Linking is
      P58 : T58.Packet_T;
      OK  : Boolean;
      Fired_At : Integer_64 := 0;
   begin
      Start_Track;
      Add_Group (With_Links (Group (10, 100), Link_To ((500, 400),
                                                       (20, 30))));
      Add_Group (Group (20, 600));
      Add_Group (Group (30, 1000, 3));
      Run_To (15_000);
      Check (Pos.Linking.Stored and then Pos.Linking.Count = 2
             and then Pos.Linking.Expected = 1
             and then EVC_Linking.Checked (Pos.Linking),
             "linking: stored, the window of the first group supervised");
      P58.Q_SCALE := 1;
      P58.T_CYCLOC := 255;
      P58.D_CYCLOC := 32_767;
      P58.M_LOC := 2;
      P58.N_ITER := 1;
      P58.D_LOC_List (1) := (D_LOC => 800, Q_LGTLOC => 1);
      Pos.Set_Report_Parameters (P58, (123, 10), OK);
      Check (OK and then Pos.Report_Parameters_Stored,
             "linking: packet 58 against the LRBG");
      Pos.Set_Report_Parameters (P58, (123, 999), OK);
      Check (not OK, "linking: packet 58 against an unknown group refused");
      Pos.Set_Report_Parameters (P58, (123, 10), OK);
      Forget;
      Run_To (65_000);
      Check (Pos.LRBG.Id.NID_BG = 20 and then Pos.LRBG.Locacc = 500
             and then Pos.SOLR.Id.NID_BG = 20
             and then Pos.Linking.Expected = 2
             and then Pos.Linking.Solr = 1,
             "linking: the second group, LRBG and SOLR, Q_LOCACC 5 m");
      Check (not Seen.LRBG_Passed,
             "linking: M_LOC 2, no report at the LRBG (3.6.5.1.5 d)");
      Check (Pos.Doubt_Over = 500 + 120,
             "linking: the confidence restarts from the new LRBG, got"
             & EVC_Distances.Cm_T'Image (Pos.Doubt_Over));
      --  the location, 800 m from the first group, is 300 m from the
      --  second; it passes when the max safe front end reaches it
      while Train_Cm < 95_000 and then Fired_At = 0 loop
         Step (1_000);
         if Pos.Report_Triggers.Location_Passed then
            Fired_At := Train_Cm;
         end if;
      end loop;
      Check (Fired_At = 89_000,
             "linking: the max safe front end passes the location at 890 m"
             & " (relocated by the linking distance), got"
             & Integer_64'Image (Fired_At));
      Run_To (110_000);
      Check (Pos.LRBG.Id.NID_BG = 30 and then Pos.Linking.Expected = 3
             and then not EVC_Linking.Checked (Pos.Linking),
             "linking: the third group, linking no longer checked");
      Check (JRU_Seen (4) = 0 and then JRU_Seen (5) = 0
             and then JRU_Seen (6) = 0,
             "linking: no reaction, nothing unexpected, nothing missed");
      Check (Pos.Doubt_Over = 500 + 220,
             "linking: confidence against the third group");
      Check_Golden ("position_linking");
   end Scenario_Linking;

   --  3.16.2.7.1.1: two groups announced by linking missed in a row, no
   --  balise detected between the start of the first window and the end
   --  of the second, give the service brake although their reaction is
   --  "no reaction" (Q_LINKREACTION 2); a group read between them does not
   procedure Scenario_Linking_Double_Missed is
      Brake_At : Integer_64 := 0;
      Missed   : Natural := 0;
   begin
      Start_Track;
      Add_Group (With_Links (Group (10, 100), Link_To ((500, 500, 500),
                                                       (20, 30, 40), 5, 2)));
      Run_To (20_000);
      while Train_Cm < 130_000 and then Brake_At = 0 loop
         Step (1_000);
         if Pos.Missed_Group_Found then
            Missed := Missed + 1;
         end if;
         if Pos.Linking_Reaction_Requested and then Pos.Reaction = 1 then
            Brake_At := Train_Cm;
         end if;
      end loop;
      Check (Missed = 2 and then Brake_At > 110_000
             and then JRU_Last (4, 2) = 1
             and then JRU_Last (4, 3) = Pos.Cause_Double_Missed,
             "double missed: the service brake at the end of the second "
             & "window (3.16.2.7.1.1), got" & Integer_64'Image (Brake_At)
             & Natural'Image (Missed));

      --  an unlinked group read between the two windows
      Start_Track;
      Add_Group (With_Links (Group (10, 100), Link_To ((500, 500, 500),
                                                       (20, 30, 40), 5, 2)));
      Add_Group (Group (80, 800));
      Track (2).Linked := False;
      Brake_At := 0;
      Missed := 0;
      while Train_Cm < 130_000 loop
         Step (1_000);
         if Pos.Missed_Group_Found then
            Missed := Missed + 1;
         end if;
         if Pos.Linking_Reaction_Requested and then Pos.Reaction = 1 then
            Brake_At := Train_Cm;
         end if;
      end loop;
      Check (Missed = 2 and then Brake_At = 0,
             "double missed: a balise between the windows, no brake");
   end Scenario_Linking_Double_Missed;

   --  A linked group missed (3.16.2.3.1 b, 3.16.2.3.1.1), one detected
   --  in rear of its window (a), one of a later group (c), a group not
   --  in the linking (3.4.4.4.2), one passed the wrong way (3.4.4.4.7)
   procedure Scenario_Linking_Errors is
      Missed_At : Integer_64 := 0;
   begin
      --  missed: announced at 600 m with 5 m, nothing there
      Start_Track;
      Add_Group (With_Links (Group (10, 100), Link_To ((500, 400),
                                                       (20, 30))));
      Add_Group (Group (30, 1000));
      Run_To (20_000);
      while Train_Cm < 70_000 and then Missed_At = 0 loop
         Step (1_000);
         if Pos.Missed_Group_Found then
            Missed_At := Train_Cm;
            Check (Pos.Linking_Reaction_Requested and then Pos.Reaction = 1,
                   "missed: service brake requested (Q_LINKREACTION 1)");
         end if;
      end loop;
      --  min safe antenna = (X - 100 m) - 12 m - 2 % of (X - 90 m) above
      --  605 m + 1.3 m at 630 m, then 100 ms beyond it (3.16.2.3.1.1 a):
      --  the next step's cycle
      Check (Missed_At = 64_000,
             "missed: detected at 640 m, got" & Integer_64'Image (Missed_At));
      Check (JRU_Seen (6) = 1 and then JRU_Id (6) = Id (20)
             and then JRU_Seen (4) = 1 and then JRU_Last (4, 2) = 1
             and then JRU_Last (4, 3) = Pos.Cause_Not_Detected
             and then JRU_Last (4, 4) = 1,
             "missed: JRU missed group and linking reaction");
      Check (Pos.Linking.Expected = 2 and then Pos.LRBG.Id.NID_BG = 10,
             "missed: the next window, the LRBG stays");
      Run_To (105_000);
      Check (Pos.LRBG.Id.NID_BG = 30, "missed: the next group accepted");

      --  in rear of its window: at 400 m instead of 600 m +- 5 m
      Start_Track;
      Add_Group (With_Links (Group (10, 100), Link_To ((500, 400),
                                                       (20, 30), 5, 0)));
      Add_Group (Group (20, 400));
      Run_To (45_000);
      Check (Pos.LRBG.Id.NID_BG = 10 and then JRU_Seen (4) = 1
             and then JRU_Last (4, 2) = 0
             and then JRU_Last (4, 3) = Pos.Cause_Early,
             "early: rejected, train trip requested (3.16.2.3.1 a)");

      --  the group announced after the expected one comes first (c,
      --  3.4.4.4.6.1): it is checked against its own window
      Start_Track;
      Add_Group (With_Links (Group (10, 100), Link_To ((500, 400),
                                                       (20, 30), 5, 2)));
      --  30, announced at 1000 m, lies inside the window of 20
      Add_Group (Group (30, 602));
      Run_To (65_000);
      Check (JRU_Seen (4) = 2 and then JRU_Last (4, 3) = Pos.Cause_Early
             and then Pos.LRBG.Id.NID_BG = 10,
             "other group: reaction c) for 20, then 30 early in its own "
             & "window");

      --  a linked group not in the linking information (3.4.4.4.2)
      Start_Track;
      Add_Group (With_Links (Group (10, 100), Link_To ((500, 400),
                                                       (20, 30))));
      Add_Group (Group (90, 300));
      Add_Group (Group (20, 600));
      Run_To (35_000);
      Check (JRU_Seen (5) = 1 and then JRU_Id (5) = Id (90)
             and then JRU_Seen (4) = 0
             and then Pos.LRBG.Id.NID_BG = 10,
             "unexpected: rejected without reaction (3.16.2.4.3)");
      Run_To (65_000);
      Check (Pos.LRBG.Id.NID_BG = 20, "unexpected: the expected one next");

      --  unlinked groups are taken into account, not LRBG (3.4.4.4.2.2)
      Start_Track;
      Add_Group (With_Links (Group (10, 100), Link_To ((500, 400),
                                                       (20, 30))));
      Add_Group (Group (80, 300));
      Track (2).Linked := False;
      Run_To (35_000);
      Check (Pos.LRBG.Id.NID_BG = 10 and then Pos.Unlinked_ORBG (1).Valid
             and then Pos.Unlinked_ORBG (1).Id.NID_BG = 80
             and then Pos.SOLR.Id.NID_BG = 10 and then JRU_Seen (5) = 0,
             "unlinked: an ORBG, neither LRBG nor SOLR");

      --  passed in the unexpected direction (3.4.4.4.7)
      Start_Track;
      Add_Group (With_Links (Group (10, 100), Link_To ((500, 400),
                                                       (20, 30), 5, 2)));
      Add_Group (Group (20, 600));
      Track (2).Reversed := True;
      Track (2).At_Cm := 60_300;
      Run_To (65_000);
      Check (JRU_Seen (4) = 1 and then JRU_Last (4, 2) = 0
             and then JRU_Last (4, 3) = Pos.Cause_Wrong_Direction
             and then Pos.LRBG.Id.NID_BG = 10,
             "wrong direction: rejected, trip requested");
      Check_Golden ("position_linking_errors");
   end Scenario_Linking_Errors;

   --  3.7.3.1 m): new linking replaces the stored linking from its
   --  reference group on; the part in rear of that group is kept
   procedure Scenario_Linking_Replacement is
      P58      : T58.Packet_T;
      OK       : Boolean;
      Fired_At : Integer_64 := 0;
   begin
      P58.Q_SCALE := 1;
      P58.T_CYCLOC := 255;
      P58.D_CYCLOC := 32_767;
      P58.M_LOC := 2;
      P58.N_ITER := 1;
      P58.D_LOC_List (1) := (D_LOC => 800, Q_LGTLOC => 1);
      --  the first group links the second, the second the third and the
      --  fourth: the chain from the first group is kept up to the second
      Start_Track;
      Add_Group (With_Links (Group (10, 100), Link_To ((1 => 500),
                                                       (1 => 20))));
      Add_Group (With_Links (Group (20, 600), Link_To ((400, 300),
                                                       (30, 40))));
      Add_Group (Group (30, 1000, 3));
      Add_Group (Group (40, 1300));
      Run_To (15_000);
      Pos.Set_Report_Parameters (P58, (123, 10), OK);
      Run_To (65_000);
      Check (OK and then Pos.Linking.Stored
             and then Pos.Linking.Ref_Id.NID_BG = 10
             and then Pos.Linking.Count = 3
             and then Pos.Linking.Links (1).Id.NID_BG = 20
             and then Pos.Linking.Links (2).Id.NID_BG = 30
             and then Pos.Linking.Links (3).D = 120_000
             and then Pos.Linking.Solr = 1
             and then Pos.Linking.Expected = 2,
             "linking replacement: the new linking from the second group, "
             & "the first group in rear kept (3.7.3.1 m)");
      while Train_Cm < 95_000 and then Fired_At = 0 loop
         Step (1_000);
         if Pos.Report_Triggers.Location_Passed then
            Fired_At := Train_Cm;
         end if;
      end loop;
      Check (Fired_At = 89_000,
             "linking replacement: a location from the first group still "
             & "relocated by the linking distance, got"
             & Integer_64'Image (Fired_At));
      Run_To (140_000);
      Check (Pos.LRBG.Id.NID_BG = 40 and then JRU_Seen (4) = 0
             and then JRU_Seen (5) = 0 and then JRU_Seen (6) = 0,
             "linking replacement: the groups of the new linking found");
      --  a group outside the stored chain: the new linking alone
      Start_Track;
      Add_Group (With_Links (Group (10, 100), Link_To ((1 => 500),
                                                       (1 => 20))));
      Add_Group (Group (20, 600));
      Add_Group (With_Links (Group (50, 1500), Link_To ((1 => 300),
                                                        (1 => 60))));
      Run_To (160_000);
      Check (Pos.Linking.Stored and then Pos.Linking.Ref_Id.NID_BG = 50
             and then Pos.Linking.Count = 1
             and then Pos.Linking.Solr = 0
             and then Pos.Linking.Expected = 1,
             "linking replacement: no stored part in rear, the new "
             & "linking alone (3.7.3.1 m)");
   end Scenario_Linking_Replacement;

   --  Single balise groups: orientation from linking (3.4.2.3.2.2), the
   --  report based on two groups (3.4.2.3.3.1 to .4), the assignment by
   --  the RBC (3.4.2.3.3.6, .8); duplicated balises (3.4.2.2.1.1,
   --  3.4.2.4.1)
   procedure Scenario_Single_Balise is
      P  : R1.Packet_T;
      OK : Boolean;
   begin
      Start_Track;
      Add_Group (With_Links (Group (10, 100),
                             Link_To ((1 => 200), (1 => 15))));
      Add_Group (Group (15, 300, 1));
      Add_Group (Group (30, 500, 1));
      --  a single group behind 30, not read on the way there
      Add_Group (Group (20, 520, 1));
      Track (4).Skip := 1;
      Run_To (35_000);
      Check (Pos.LRBG.Id.NID_BG = 15
             and then Pos.LRBG.Orientation = EVC_Distances.Plus
             and then Pos.Report_Kind = Pos.Report_P0,
             "single: co-ordinate system from the linking (3.4.2.3.2.2)");
      Run_To (55_000);
      Check (Pos.LRBG.Id.NID_BG = 30
             and then Pos.LRBG.Orientation = EVC_Distances.Unknown
             and then Pos.Previous_LRBG.Id.NID_BG = 15
             and then Pos.Report_Kind = Pos.Report_P1,
             "single: no co-ordinate system, report on two groups");
      P := Pos.Position_Report_2 (M_SB, L1);
      Check (P.NID_BG = 30 and then P.NID_BG_PRVLRBG = 15
             and then P.Q_DIRLRBG = 1 and then P.Q_DLRBG = 1
             and then P.Q_DIRTRAIN = 1 and then P.D_LRBG = 530,
             "single: directions against prev -> LRBG (3.4.2.3.3.2)");
      Check (Round_Trip (P), "single: packet 1 round trip");
      Pos.Assign_Coordinate_System ((123, 30), False, OK);
      --  the LRBG itself keeps "unknown": its orientation is the
      --  group's, read from the passages kept
      Check (OK and then Pos.LRBG.Orientation = EVC_Distances.Unknown
             and then Pos.Report_Kind = Pos.Report_P0
             and then Pos.Position_Report (M_SB, L1).Q_DIRLRBG = 0,
             "single: the RBC assigns reverse (3.4.2.3.3.6)");

      --  back over 20 only: passed against the direction 30 was passed
      --  in, the previous LRBG is unknown (3.4.2.3.3.4)
      Track (4).Skip := 0;
      Run_To (51_000);
      Check (Pos.LRBG.Id.NID_BG = 20 and then not Pos.Previous_LRBG.Valid,
             "single: passed the other way, previous LRBG unknown");
      P := Pos.Position_Report_2 (M_SB, L1);
      Check (P.NID_C_PRVLRBG = 1023 and then P.NID_BG_PRVLRBG = 16383
             and then P.Q_DIRLRBG = 2
             and then P.Q_DLRBG = 2 and then P.Q_DIRTRAIN = 2,
             "single: directions unknown (3.4.2.3.3.3), NID_PRVLRBG "
             & "16777215 (7.5.1.94)");
      --  back over 30: now after 20, another previous LRBG
      Run_To (45_000);
      Check (Pos.LRBG.Id.NID_BG = 30
             and then Pos.Previous_LRBG.Id.NID_BG = 20,
             "single: 30 again, after 20");
      Pos.Assign_Coordinate_System ((123, 30), True, OK);
      Check (not OK, "single: reported with different previous LRBGs, "
             & "assignment refused (3.4.2.3.3.7, 3.4.2.3.3.8)");

      --  duplicated balises, balise 1 not read: balise 2 is the location
      --  reference, the group has no orientation of its own
      Start_Track;
      Add_Group (Group (40, 100));
      Track (1).Dup_1_2 := True;
      Track (1).Skip := 1;
      Run_To (11_000);
      Check (Pos.Passage_Open, "duplicate: waits for the other balise");
      Run_To (30_000);
      Check (Pos.LRBG.Id.NID_BG = 40 and then Pos.LRBG.X = 10_300
             and then Pos.LRBG.Orientation = EVC_Distances.Unknown,
             "duplicate: balise 2 is the location reference (3.4.2.2.1.1),"
             & " a single balise group (3.4.2.4.1)");
      Check_Golden ("position_single_balise");
   end Scenario_Single_Balise;

   --  3.6.6: the geographical position from packet 79
   procedure Scenario_Geo is
      G : T79.Packet_T;
   begin
      Start_Track;
      G.Q_DIR := 1;
      G.Q_SCALE := 1;
      G.NID_BG := 10;
      G.D_POSOFF := 50;
      G.Q_MPOSITION := 1;
      G.M_POSITION := 42_000;
      G.N_ITER := 1;
      G.Q_NEWCOUNTRY_List (1).NID_BG := 11;
      G.Q_NEWCOUNTRY_List (1).D_POSOFF := 0;
      G.Q_NEWCOUNTRY_List (1).Q_MPOSITION := 0;
      G.Q_NEWCOUNTRY_List (1).M_POSITION := 50_000;
      Add_Group (Group (10, 100));
      Track (1).Has_Geo := True;
      Track (1).Geo := G;
      Add_Group (Group (11, 300));
      Run_To (14_000);
      Check (not Pos.Geo_Known and then Geo_Count = 0,
             "geo: not before the offset (3.6.6.4.2)");
      Run_To (15_000);
      Check (Pos.Geo_Known and then Pos.Geo_Metres = 42_003,
             "geo: 42 003 m at the reference + 3 m, got"
             & Natural'Image (Pos.Geo_Metres));
      Run_To (20_000);
      Check (Pos.Geo_Metres = 42_053 and then Geo_Seen = 42_053,
             "geo: 42 053 m, on the DMI (MSG_STATUS)");
      Run_To (40_000);
      Check (Pos.Geo_Metres = 50_000 - 103,
             "geo: the second reference, counting down, got"
             & Natural'Image (Pos.Geo_Metres));
      Pos.Delete_Geo;
      Geo_Count := 0;
      Stand;
      Check (Geo_Count = 1 and then Geo_Seen = 16#FFFF_FFFF#,
             "geo: once unknown when it stops");
      Stand;
      Check (Geo_Count = 1, "geo: then nothing");
      Check_Golden ("position_geo");
   end Scenario_Geo;

   --  4.8.4.2, row "Geographical Position", column SH: packet 79 of a
   --  balise group read in Shunting is rejected, not stored (4080415_01
   --  step 171; the DMI's symbol not shown after it)
   procedure Scenario_Geo_Rejected_In_SH is
      G : T79.Packet_T;
   begin
      Start_Track;
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SH, EVC_Modes.L2);
      G.Q_DIR := 1;
      G.Q_SCALE := 1;
      G.NID_BG := 10;
      G.D_POSOFF := 0;
      G.Q_MPOSITION := 1;
      G.M_POSITION := 42_000;
      Add_Group (Group (10, 100));
      Track (1).Has_Geo := True;
      Track (1).Geo := G;
      Run_To (20_000);
      Check (EVC_Core.Mode = EVC_Modes.M_SH
             and then Pos.LRBG.Id.NID_BG = 10 and then not Pos.Geo_Known,
             "geo: packet 79 of a group read in SH is rejected (4.8.4.2)");
   end Scenario_Geo_Rejected_In_SH;

   --  Message 24 (T_TRAIN now, LRBG 123/10) with a packet 79 naming the
   --  group Ref of country 123 at M_POSITION M, counting up
   function M24_With_79 (Ref : Natural; M : Natural) return Byte_Array
   is
      W  : Writer_T;
      V  : ETCS_Message.Value_Array := (others => 0);
      P  : T79.Packet_T;
      OK : Boolean;
   begin
      V (3) := Interfaces.Unsigned_64
        (EVC_Radio.T_Train_At (Interfaces.Unsigned_64 (EVC_Core.Time_Ms)));
      V (5) := 123;
      V (6) := 10;
      Start_Message (W, ETCS_Message_Catalogue.Track_M24, V);
      P.Q_DIR := 1;
      P.Q_SCALE := 1;
      P.Q_NEWCOUNTRY := 1;
      P.Has_NID_C := True;
      P.NID_C := 123;
      P.NID_BG := ETCS_Variables.NID_BG_T (Ref);
      P.D_POSOFF := 0;
      P.Q_MPOSITION := 1;
      P.M_POSITION := ETCS_Variables.M_POSITION_T (M);
      T79.Encode (P, W, OK);
      Check (OK, "radio geo: packet 79 encoded");
      return Message_Bytes (W);
   end M24_With_79;

   --  3.6.6.4.1, 4.8.3 (the row "Geographical Position, From RBC: Yes":
   --  R [2] in level 1, A in level 2), 4.8.4.2 (R in SH), 4.8.5.5: a
   --  packet 79 by radio in level 1 with level 2 announced is kept and
   --  used at the transition (SUBSET-076 4080415_01 steps 287 to 295);
   --  in level 2 it is taken at once, its reference group anchored when
   --  passed; in SH it is rejected
   procedure Scenario_Geo_By_Radio is
      package A renames EVC_Acceptance;
      use type A.Radio_Verdict_T;
      C : A.Context_T := (Mode => EVC_Modes.M_FS, Level_Valid => True,
                          Level => EVC_Modes.L1, others => <>);
   begin
      Check (A.Radio_Geo_Verdict (C, False) = A.Radio_Rejected
             and then A.Radio_Geo_Verdict (C, True) = A.Radio_Stored,
             "radio geo: level 1, rejected; stored with level 2 announced "
             & "(4.8.3 [2])");
      Check (A.Radio_Geo_Verdict (C, True, Session_Up => False)
               = A.Radio_Rejected,
             "radio geo: no session established: rejected, the packet kept "
             & "for the transition deleted (4.8.5.4 c, B060)");
      C.Level := EVC_Modes.L2;
      Check (A.Radio_Geo_Verdict (C, False) = A.Radio_Accepted,
             "radio geo: level 2 FS, accepted");
      C.Mode := EVC_Modes.M_SH;
      Check (A.Radio_Geo_Verdict (C, False) = A.Radio_Rejected,
             "radio geo: level 2 SH, rejected (4.8.4.2)");

      EVC_Test_Authority.Start_L2_Announced;
      Give_Radio_Message (1, M24_With_79 (10, 42_000));
      Stand_X (200);
      Check (not Pos.Geo_Known and then Geo_Seen = EVC_DMI_Port.Geo_Unknown,
             "radio geo: kept in level 1 with level 2 announced, not used "
             & "(4.8.3 [2], 4.8.5.1)");
      Run_X (45_000);
      Check (EVC_Levels.Level = EVC_Modes.L2 and then Pos.Geo_Known
             and then Pos.Geo_Metres in 42_300 .. 42_400
             and then Geo_Seen = Interfaces.Unsigned_32 (Pos.Geo_Metres),
             "radio geo: used at the level 2 transition, shown (4.8.5.5, "
             & "3.6.6.4.1: the LRBG as reference), got"
             & Natural'Image (Pos.Geo_Metres));
      --  in level 2: a reference group ahead, anchored when passed
      Add_Group (Group (11, 600));
      Give_Radio_Message (1, M24_With_79 (11, 50_000));
      Stand_X (200);
      Check (Pos.Geo_Metres in 42_300 .. 42_400,
             "radio geo: a reference ahead not applicable yet (3.6.6.4.2)");
      Run_X (65_000);
      Check (Pos.Geo_Metres in 50_000 .. 50_100,
             "radio geo: the group ahead passed, its reference applies, got"
             & Natural'Image (Pos.Geo_Metres));
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SH, EVC_Modes.L2);
      Stand_X (200);
      Pos.Delete_Geo;
      Give_Radio_Message (1, M24_With_79 (11, 60_000));
      Stand_X (200);
      Check (not Pos.Geo_Known,
             "radio geo: rejected in SH (4.8.4.2)");
   end Scenario_Geo_By_Radio;

   --  Message 24 referred to the group Ref of country 123, its packet 5
   --  linking the group Id at D_LINK metres (accuracy 10 m)
   function M24_With_5 (Ref, Id, D_LINK : Natural;
                        Q_DIR : ETCS_Variables.Q_DIR_T := 1;
                        Reaction : ETCS_Variables.Q_LINKREACTION_T := 2;
                        Orientation : ETCS_Variables.Q_LINKORIENTATION_T := 1;
                        Ago_Ms : Natural := 0)
     return Byte_Array
   is
      W  : Writer_T;
      V  : ETCS_Message.Value_Array := (others => 0);
      P  : T5.Packet_T;
      OK : Boolean;
   begin
      V (3) := Interfaces.Unsigned_64
        (EVC_Radio.T_Train_At (Interfaces.Unsigned_64 (EVC_Core.Time_Ms)
                               - Interfaces.Unsigned_64 (Ago_Ms)));
      V (5) := 123;
      V (6) := Interfaces.Unsigned_64 (Ref);
      Start_Message (W, ETCS_Message_Catalogue.Track_M24, V);
      P.Q_DIR := Q_DIR;
      P.Q_SCALE := 1;
      P.D_LINK := ETCS_Variables.D_LINK_T (D_LINK);
      P.NID_BG := ETCS_Variables.NID_BG_T (Id);
      P.Q_LINKORIENTATION := Orientation;
      P.Q_LINKREACTION := Reaction;
      P.Q_LOCACC := 10;
      T5.Encode (P, W, OK);
      Check (OK, "radio linking: packet 5 encoded");
      return Message_Bytes (W);
   end M24_With_5;

   --  3.4.4.1.1, 4.8.1.6, 4.8.4 (row Linking: A in FS): the linking of
   --  a message 24 referred to the LRBG (SUBSET-076 9990500_16 step 79)
   --  is stored, the window of the linked group supervised from the
   --  SOLR, and the group read inside it ends that supervision; a
   --  linking for the other direction of the LRBG (Q_DIR 0) is not
   --  taken (3.6.3.1.3)
   procedure Scenario_Radio_Linking is
   begin
      EVC_Test_Authority.Start_L2_Announced;
      Run_X (45_000);
      Check (EVC_Levels.Level = EVC_Modes.L2
               and then Pos.LRBG.Id.NID_BG = 10
               and then not Pos.Linking.Stored,
             "radio linking: level 2, group 10 the LRBG, no linking");
      Add_Group (Group (12, 690));
      Give_Radio_Message (1, M24_With_5 (10, 12, 600, Q_DIR => 0));
      Stand_X (200);
      Check (not Pos.Linking.Stored,
             "radio linking: the reverse direction of the LRBG not taken");
      Give_Radio_Message (1, M24_With_5 (10, 12, 600));
      Stand_X (200);
      Check (Pos.Linking.Stored and then Pos.Linking.Count = 1
               and then Pos.Linking.Links (1).Id.NID_BG = 12
               and then Pos.Linking.Links (1).D = 60_000
               and then Pos.Linking.Expected = 1
               and then EVC_Linking.Checked (Pos.Linking),
             "radio linking: stored from the LRBG, the window of group 12 "
             & "supervised (3.4.4.4), got " & Boolean'Image (Pos.Linking.Stored)
             & Natural'Image (Pos.Linking.Count)
             & EVC_Distances.Length_T'Image (Pos.Linking.Links (1).D)
             & Natural'Image (Pos.Linking.Expected));
      Run_X (75_000);
      Check (Pos.LRBG.Id.NID_BG = 12 and then Pos.Linking.Expected = 2
               and then not Pos.Linking_Reaction_Requested,
             "radio linking: group 12 read inside its window, the LRBG");
   end Scenario_Radio_Linking;

   --  3.6.4.2.5 a): the window of message 34 follows the LRBG: group 12,
   --  linked by radio 600 m from group 10, is read 590 m from it by the
   --  odometer; the window 600 to 700 m from group 10 is then 0 to 100 m
   --  from group 12, 10 m behind where the odometer put it
   procedure Scenario_TAF_Relocated is
   begin
      Start_X;
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_FS, EVC_Modes.L2);
      Add_Group (Group (10, 100));
      EVC_Test_Authority.Establish_Session;
      Run_X (15_000);
      Give_Radio_Message (1, M24_With_5 (10, 12, 600));
      Stand_X (200);
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SR, EVC_Modes.L2);
      Stand_X (200);
      Give_Radio_Message (1, EVC_Test_Authority.TAF_Message (600, 100));
      Stand_X (200);
      Check (EVC_Radio_Authority.TAF_Stored
               and then not EVC_Radio_Authority.TAF_Shown
               and then Pos.Linking.Stored,
             "TAF relocated: stored with the linking, not shown before "
             & "its beginning");
      Add_Group (Group (12, 690));
      Run_X (75_000);
      Check (Pos.LRBG.Id.NID_BG = 12 and then EVC_Radio_Authority.TAF_Shown,
             "TAF relocated: shown inside its window, group 12 the LRBG "
             & "(3.15.5.2 a), got" & EVC_Radio_Authority.TAF_Stored'Image
             & EVC_Core.Mode'Image & Pos.Linking.Stored'Image);
      Run_X (79_300);
      Check (not EVC_Radio_Authority.TAF_Shown
               and then not EVC_Radio_Authority.TAF_Stored,
             "TAF relocated: ended at its end relocated to the linked "
             & "group, before the odometer's (3.6.4.2.5 a, 3.15.5.2 b), "
             & "front" & EVC_Distances.Dist_T'Image (Pos.Estimated_Front));
   end Scenario_TAF_Relocated;

   --  3.6.8, A.3.1: odometer accuracy impaired, safety threshold
   procedure Scenario_Odometer_Accuracy is
      Impaired_At : Integer_64 := 0;
      Nominal_At  : Integer_64 := 0;
   begin
      Start_Track;
      Bound_Per_Mille := 60;
      while Impaired_At = 0 and then Train_Cm < 600_000 loop
         Step (1_000);
         if Odo.Impaired then
            Impaired_At := Train_Cm;
         end if;
      end loop;
      Check (Impaired_At = 420_000,
             "odometer: 6 % impaired after 4200 m (250 m), got"
             & Integer_64'Image (Impaired_At));
      Check (JRU_Seen (7) = 1 and then JRU_Last (7, 2) = 1
             and then not Odo.Safety_Exceeded,
             "odometer: JRU impaired");
      Check (Odo_SS_Count = 1 and then Odo_SS_Event = 0,
             "odometer: the driver informed, Odometer impaired shown "
             & "(3.6.8.5, the DMI's entry 36)");
      Run_To (500_000);
      Check (Odo_SS_Count = 1,
             "odometer: Odometer impaired shown once while impaired "
             & "(3.6.8.6.2)");
      Bound_Per_Mille := 10;
      while Nominal_At = 0 and then Train_Cm < 2_000_000 loop
         Step (1_000);
         if not Odo.Impaired then
            Nominal_At := Train_Cm;
         end if;
      end loop;
      --  the window falls below 255 m after 10 intervals, then 5000 m
      Check (Nominal_At = 1_090_000,
             "odometer: nominal again after 5000 m below the accuracy "
             & "(3.6.8.6), got" & Integer_64'Image (Nominal_At));
      Check (JRU_Seen (7) = 2 and then JRU_Last (7, 2) = 0,
             "odometer: JRU nominal");
      Check (Odo_SS_Count = 2 and then Odo_SS_Event = 1,
             "odometer: Odometer impaired ended with the impairment "
             & "(3.6.8.6)");

      Start_Track;
      Bound_Per_Mille := 350;
      Run_To (430_000);
      Check (Odo.Safety_Exceeded and then Odo.Impaired
             and then JRU_Last (7, 2) = 2,
             "odometer: 35 % exceeds the safety threshold at 4300 m");
      Run_To (429_000);
      Check (Odo.Safety_Exceeded, "odometer: safety threshold latched");
   end Scenario_Odometer_Accuracy;

   --  4.5.2 Table, 3.6.8.5, 3.6.8.7 (B222): the check of the odometer
   --  accuracy thresholds runs in SM, FS, AD, LS, SR and OS only; the
   --  accumulation goes on in every mode, and the first check after the
   --  entry into FS judges it (SUBSET-076 4050200_10)
   procedure Scenario_Odometer_Check_By_Mode is
      Impaired_At : Integer_64 := 0;
   begin
      Start_Track;
      EVC_Core.Set_Mode_For_Test (M_UN, L0);
      Bound_Per_Mille := 60;
      Run_To (500_000);
      Check (not Odo.Impaired and then JRU_Seen (7) = 0
             and then Odo_SS_Count = 0,
             "odometer by mode: no check in UN (4.5.2), 300 m over 5000 m "
             & "neither impaired nor recorded nor shown");
      EVC_Core.Set_Mode_For_Test (M_FS, L1);
      while Impaired_At = 0 and then Train_Cm < 520_000 loop
         Step (1_000);
         if Odo.Impaired then
            Impaired_At := Train_Cm;
         end if;
      end loop;
      Check (Impaired_At in 500_001 .. 510_000
             and then JRU_Seen (7) = 1 and then JRU_Last (7, 2) = 1
             and then Odo_SS_Count = 1 and then Odo_SS_Event = 0,
             "odometer by mode: impaired at the first check in FS "
             & "(3.6.8.5), recorded and shown, got"
             & Integer_64'Image (Impaired_At));
      EVC_Core.Set_Mode_For_Test (M_SB, L1);
      Step (1_000);
      Check (not Odo.Impaired and then JRU_Last (7, 2) = 0
             and then Odo_SS_Count = 2 and then Odo_SS_Event = 1,
             "odometer by mode: the impairment not considered in SB "
             & "(4.5.2.1), the text removed");

      Start_Track;
      EVC_Core.Set_Mode_For_Test (M_SH, L1);
      Bound_Per_Mille := 350;
      Run_To (500_000);
      Check (not Odo.Safety_Exceeded and then not Odo.Impaired,
             "odometer by mode: 35 % in SH, no safety reaction (3.6.8.7 "
             & "inactive in SH)");
      EVC_Core.Set_Mode_For_Test (M_OS, L1);
      --  the end of the interval open at the entry
      Run_To (510_000);
      Check (Odo.Safety_Exceeded and then JRU_Last (7, 2) = 2,
             "odometer by mode: the safety threshold at the first check "
             & "in OS (3.6.8.7)");
   end Scenario_Odometer_Check_By_Mode;

   --  3.15.8: cold movement at power-up
   procedure Scenario_Cold_Movement is
   begin
      EVC_Core.Initialise;
      Reset_Capture;
      Forget;
      Check (Odo.Cold = Odo.Cold_Unknown, "cold: unknown before a sample");
      Input (Odometer, Odometer_Payload (0, 0, 0, 0, 0, 0, 0, 1, 250));
      Cycle;
      Check (Odo.Cold = Odo.Cold_Movement and then JRU_Seen (9) = 1,
             "cold: 2.5 m moved in No Power is a cold movement");
      Input (Odometer, Odometer_Payload (0, 0, 0, 0, 0, 0, 0, 1, 0));
      Cycle;
      Check (Odo.Cold = Odo.Cold_Movement and then JRU_Seen (9) = 1,
             "cold: read once, at power-up");

      EVC_Core.Initialise;
      Forget;
      Input (Odometer, Odometer_Payload (0, 0, 0, 0, 0, 0, 0, 1, 200));
      Cycle;
      Check (Odo.Cold = Odo.No_Cold_Movement and then JRU_Seen (9) = 0,
             "cold: 2 m allowed (3.15.8.1.1)");

      EVC_Core.Initialise;
      Forget;
      Input (Odometer, Odometer_Payload (0, 0, 0, 0, 0, 0, 0, 0, 0));
      Cycle;
      Check (Odo.Cold = Odo.Cold_Not_Available and then JRU_Seen (9) = 0,
             "cold: information not available (3.15.8.3)");

      --  4.10 column NP, 4.11.1.1: the level kept over No Power, invalid
      --  at the power-up, valid when no cold movement occurred
      EVC_Core.Initialise;
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SB, EVC_Modes.L1);
      Cycle;
      EVC_Core.Power_Up;
      Check (EVC_Core.Level_Status = EVC_Modes.Invalid
             and then EVC_Core.Level = EVC_Modes.L1,
             "kept: the level L1, invalid after the power-up (4.10)");
      Input (Odometer, Odometer_Payload (0, 0, 0, 0, 0, 0, 0, 1, 100));
      Cycle;
      Check (EVC_Core.Level_Status = EVC_Modes.Valid
             and then EVC_Core.Level = EVC_Modes.L1,
             "kept: no cold movement, the level valid (4.11.1.1)");
      EVC_Core.Power_Up;
      Input (Odometer, Odometer_Payload (0, 0, 0, 0, 0, 0, 0, 1, 250));
      Cycle;
      Check (EVC_Core.Level_Status = EVC_Modes.Invalid,
             "kept: a cold movement, the level stays invalid (4.11.1.3)");
      EVC_Core.Initialise;
      Check (EVC_Core.Level_Status = EVC_Modes.Unknown,
             "kept: a new on-board keeps nothing");

      --  4.10 column NP, 3.6.1.3.3, 3.6.4.2.2.1: the position kept, the
      --  LRBG the SOLR, the train where it was, invalid until validated
      Start_Track;
      Add_Group (Group (10, 100));
      Run_To (20_000);
      declare
         K : Pos.Kept_Position_T;
         F : constant EVC_Distances.Dist_T := Pos.Estimated_Front;
      begin
         Pos.Keep (K);
         Pos.Clear;
         Pos.Restore (K);
         Check (Pos.Status = Pos.Invalid and then Pos.LRBG.Id.NID_BG = 10
                and then Pos.SOLR = Pos.LRBG
                and then Pos.Estimated_Front = F,
                "kept: the position restored invalid, at the same place");
         Pos.Revalidate;
         Check (Pos.Status = Pos.Valid, "kept: the position revalidated");
      end;
   end Scenario_Cold_Movement;

   --  3.6.1.5, 5.12.2.5: the active cab defines the orientation; the
   --  front end and the report follow from the previous data
   procedure Scenario_Orientation is
      P : R0.Packet_T;
   begin
      Start_Track;
      Add_Group (Group (10, 100));
      Run_To (15_000);
      Stand;
      Check (Pos.Orientation = EVC_Distances.Plus
             and then Pos.Orientation_Known
             and then Pos.Active_Cab = Pos.Cab_A
             and then Pos.Estimated_Front = 5_300,
             "orientation: cab A, front 53 m ahead of the LRBG");
      Input (TIU, (1, 0));
      Stand;
      Check (Pos.Orientation = EVC_Distances.Plus
             and then Pos.Active_Cab = Pos.No_Cab,
             "orientation: no cab active, the last active one stays");
      Input (TIU, (2, 1));
      Stand;
      Check (Pos.Orientation = EVC_Distances.Minus
             and then Pos.Active_Cab = Pos.Cab_B
             and then Pos.Estimated_Front = -3_300,
             "orientation: cab B, its end 33 m in rear of the LRBG, got"
             & EVC_Distances.Cm_T'Image (Pos.Estimated_Front));
      P := Pos.Position_Report (M_SB, L1);
      Check (P.Q_DIRLRBG = 0 and then P.Q_DLRBG = 1 and then P.D_LRBG = 330,
             "orientation: reverse against the LRBG, front on its "
             & "nominal side");
      Input (TIU, (1, 1));
      Stand;
      Check (Pos.Orientation = EVC_Distances.Minus
             and then Pos.Active_Cab = Pos.No_Cab,
             "orientation: both cabs active, nothing changes");
      Input (TIU, (1, 0));
      Step (-2_000);
      Check (Pos.Estimated_Front = -1_300
             and then Pos.Position_Report (M_SB, L1).Q_DIRTRAIN = 0,
             "orientation: moving towards cab B, reverse against the LRBG");
      Check_Golden ("position_orientation");
   end Scenario_Orientation;

   --  3.6.7: distances not referred to balise groups
   procedure Scenario_Virtual is
      V : Odo.Virtual_T;
   begin
      Start_Track;
      Run_To (10_000);
      V := Odo.Start_Virtual (5_000, EVC_Distances.Plus);
      Run_To (12_000);
      Check (Odo.Remaining_Estimated (V) = 3_000
             and then Odo.Remaining_Max_Safe (V) = 3_000 - 40
             and then Odo.Remaining_Min_Safe (V) = 3_000 + 40,
             "virtual: remaining distances (3.6.7.3)");
      Check (Odo.Away (V, EVC_Distances.Plus) = 2_000
             and then Odo.Away (V, EVC_Distances.Minus) = 0
             and then Odo.Away (V, EVC_Distances.Unknown) = 2_000,
             "virtual: travelled away (3.6.7.2)");
      Odo.Set_Distance (V, 8_000);
      Check (Odo.Remaining_Estimated (V) = 6_000,
             "virtual: new national value, same start (3.6.7.5)");
      Run_To (11_000);
      Check (Odo.Away (V, EVC_Distances.Unknown) = 1_000
             and then Odo.Remaining_Estimated (V) = 7_000,
             "virtual: back");
   end Scenario_Virtual;

   --  3.6.5.1.4, 3.6.5.1.5: report triggers
   procedure Scenario_Report_Triggers is
      P58   : T58.Packet_T;
      OK    : Boolean;
      Times : Natural := 0;
      Dists : Natural := 0;
   begin
      Start_Track;
      Add_Group (Group (10, 100));
      Add_Group (Group (20, 500));
      Run_To (15_000);
      P58.Q_SCALE := 1;
      P58.T_CYCLOC := 2;
      P58.D_CYCLOC := 50;
      P58.M_LOC := 0;
      Pos.Set_Report_Parameters (P58, (123, 10), OK);
      Stand;
      Check (OK and then Pos.Report_Triggers.Immediate,
             "triggers: M_LOC 0, immediately (3.6.5.1.5 e)");
      Forget;
      for I in 1 .. 40 loop
         Step (500);
         Times := Times + (if Pos.Report_Triggers.Periodic_Time then 1
                           else 0);
         Dists := Dists + (if Pos.Report_Triggers.Periodic_Distance then 1
                           else 0);
      end loop;
      Check (Times = 2 and then Dists = 4,
             "triggers: every 2 s and every 50 m in 4 s and 200 m, got"
             & Img (Times) & Img (Dists));
      Check (not Seen.LRBG_Passed,
             "triggers: M_LOC 0 is not every LRBG");
      P58.M_LOC := 1;
      Pos.Set_Report_Parameters (P58, (123, 10), OK);
      Forget;
      Run_To (52_000);
      Check (Seen.LRBG_Passed, "triggers: M_LOC 1, the LRBG (3.6.5.1.5 d)");
      Input (DMI, Isolate);
      Stand;
      Stand;
      Check (Pos.Report_Triggers.Mode_Changed,
             "triggers: the mode changed (3.6.5.1.4 b)");
   end Scenario_Report_Triggers;

   --  3.6.1.7: the min safe rear end with the train length
   --  3.6.4.2.5 c) then b): a "max" location item of packet 58 referred
   --  to a group, relocated without linking to the next SOLR by the
   --  travelled distance, then with linking widened by twice the
   --  accuracy of its former reference
   procedure Scenario_Relocation is
      P58      : T58.Packet_T;
      OK       : Boolean;
      Fired_At : Integer_64 := 0;

      procedure Until_Passed (Limit : Integer_64) is
      begin
         Fired_At := 0;
         while Train_Cm < Limit and then Fired_At = 0 loop
            Step (1_000);
            if Pos.Report_Triggers.Location_Passed then
               Fired_At := Train_Cm;
            end if;
         end loop;
      end Until_Passed;
   begin
      P58.Q_SCALE := 1;
      P58.T_CYCLOC := 255;
      P58.D_CYCLOC := 32_767;
      P58.M_LOC := 2;
      P58.N_ITER := 1;

      --  c): at 500 m, 400 m from the first group; the max safe front
      --  end against the second group reaches it where it would against
      --  the first (3.6.4.2.5.4)
      Start_Track;
      Add_Group (Group (10, 100));
      Add_Group (Group (20, 300));
      Run_To (15_000);
      P58.D_LOC_List (1) := (D_LOC => 400, Q_LGTLOC => 1);
      Pos.Set_Report_Parameters (P58, (123, 10), OK);
      Until_Passed (60_000);
      Check (OK and then Pos.SOLR.Id.NID_BG = 20 and then Fired_At = 48_000,
             "relocation c): the location passed at 480 m, got"
             & Integer_64'Image (Fired_At));

      --  then b): at 900 m; the second group links the third
      Start_Track;
      Add_Group (Group (10, 100));
      Add_Group (With_Links (Group (20, 300), Link_To ((1 => 300),
                                                        (1 => 30))));
      Add_Group (Group (30, 600));
      Run_To (15_000);
      P58.D_LOC_List (1) := (D_LOC => 800, Q_LGTLOC => 1);
      Pos.Set_Report_Parameters (P58, (123, 10), OK);
      Until_Passed (100_000);
      Check (OK and then Pos.SOLR.Id.NID_BG = 30
             and then Pos.LRBG.Locacc = 500
             and then Fired_At = 86_000,
             "relocation b): the linking distance plus twice 12 m, passed "
             & "at 860 m, got" & Integer_64'Image (Fired_At));
   end Scenario_Relocation;

   --  3.4.4.4.2.1, 3.4.4.4.4: a group announced with an unknown identity
   --  and repositioning information
   procedure Scenario_Repositioning is
      L : T5.Packet_T := Link_To ((1 => 500), (1 => 16383));
   begin
      L.D_LINK := 500;
      Start_Track;
      Add_Group (With_Links (Group (10, 100), L));
      Add_Group (Group (55, 400));
      Track (2).Reposition := True;
      Run_To (45_000);
      Check (Pos.LRBG.Id.NID_BG = 55 and then Pos.LRBG.Locacc = 500
             and then JRU_Seen (5) = 0 and then JRU_Seen (4) = 0,
             "repositioning: the group with packet 16 accepted in the "
             & "window from the previous group on");

      Start_Track;
      Add_Group (With_Links (Group (10, 100), L));
      Add_Group (Group (56, 400));
      Run_To (45_000);
      Check (Pos.LRBG.Id.NID_BG = 10 and then JRU_Seen (5) = 1
             and then JRU_Id (5) = Id (56),
             "repositioning: without packet 16 the group is rejected");

      Start_Track;
      Add_Group (With_Links (Group (10, 100), L));
      Add_Group (Group (57, 400, 1));
      Track (2).Reposition := True;
      Run_To (45_000);
      Check (Pos.LRBG.Id.NID_BG = 10 and then JRU_Seen (5) = 1,
             "repositioning: a single balise group is rejected (a)");
   end Scenario_Repositioning;

   --  3.8.5.2.2, 3.8.5.2.4 (e5/trips-fs, SUBSET-076 3040400_10): the
   --  repositioning information of the group announced as unknown sets
   --  the end of the section the train is in; elsewhere it is ignored
   procedure Scenario_MA_Repositioning is
      procedure Track_With (Reposition : Boolean; Unknown : Boolean) is
         L : T5.Packet_T :=
           Link_To ((1 => 500), (1 => (if Unknown then 16383 else 55)));
      begin
         L.D_LINK := 500;
         Start_X;
         Add_Group (With_Links (Group (10, 100), L));
         Add_Group (Group (55, 400));
         if Reposition then
            declare
               W  : Writer_T;
               OK : Boolean;
               P  : ETCS_Track_Packets.P16.Packet_T;
            begin
               P.Q_DIR := 2;
               P.Q_SCALE := 1;
               P.L_SECTION := 100;
               ETCS_Track_Packets.P16.Encode (P, W, OK);
               Check (OK, "MA repositioning: packet 16 encoded");
               Carry_Writer (2, 0, W);
            end;
         end if;
         Carry (1, 0, SSP ((1 => (0, 100, True))));
         Carry (1, 0, Grad ((1 => (0, 0))));
         Carry (1, 1, MA_Of ((1 => 350)));
      end Track_With;
   begin
      Track_With (Reposition => True, Unknown => True);
      Run_X (30_000);
      Check (EVC_Stored_Information.Current.MA.Present
             and then EVC_Stored_Information.Current.MA.EOA = 45_000,
             "MA repositioning: the EOA of the group in rear (3.8.5.2.2)");
      Run_X (44_000);
      Check (EVC_Stored_Information.Current.MA.Present
             and then EVC_Stored_Information.Current.MA.EOA = 50_000,
             "MA repositioning: the end section ends 100 m after the "
             & "announced group (3.8.5.2.2)");
      Track_With (Reposition => True, Unknown => False);
      Run_X (44_000);
      Check (EVC_Stored_Information.Current.MA.EOA = 45_000,
             "MA repositioning: ignored at a group linked by its identity "
             & "(3.8.5.2.2)");
   end Scenario_MA_Repositioning;

   --  3.6.6.4.3: announced references deleted on a change of orientation
   procedure Scenario_Geo_Orientation is
      G : T79.Packet_T;
   begin
      Start_Track;
      G.Q_DIR := 1;
      G.Q_SCALE := 1;
      G.Q_NEWCOUNTRY := 0;
      G.NID_BG := 11;
      G.M_POSITION := 50_000;
      Add_Group (Group (10, 100));
      Track (1).Has_Geo := True;
      Track (1).Geo := G;
      Add_Group (Group (11, 300));
      Run_To (15_000);
      Input (TIU, (1, 0));
      Input (TIU, (2, 1));
      Stand;
      Input (TIU, (2, 0));
      Input (TIU, (1, 1));
      Run_To (35_000);
      Check (not Pos.Geo_Known and then Geo_Count = 0,
             "geo: the announced reference deleted with the orientation");
   end Scenario_Geo_Orientation;

   procedure Scenario_Rear_End is
   begin
      Start_Track;
      Add_Group (Group (10, 100));
      --  the core gives the position the length of the valid Train Data
      --  once per cycle (EVC_Core.Sync_Train_Length, 3.18.3): none while
      --  the Train Data are invalid
      EVC_Train_Data.Invalidate;
      Run_To (50_000);
      Check (not Pos.Train_Length_Known
             and then Pos.Min_Safe_Rear = Pos.Min_Safe_Front,
             "rear end: no train length without valid Train Data");
      EVC_Train_Data.Set (EVC_Train_Data.Default,
                          EVC_Train_Data.Default_Categories);
      Run_To (51_000);
      Check (Pos.Train_Length_Known
             and then Pos.Min_Safe_Rear = Pos.Min_Safe_Front - 20_000,
             "rear end: the min safe front end minus the 200 m of the "
             & "Train Data");
   end Scenario_Rear_End;

   --  Packet 58 referring to one of the last LRBGs (3.6.2.2.2 c), a
   --  group passed twice and the ring of the last LRBGs (8) wrapped in
   --  between: its location D_LOC counts from the last passage of that
   --  group (3.6.1.3), not from the one kept further down the ring
   procedure Scenario_Report_Reference is
      P58 : T58.Packet_T;
      OK  : Boolean;
      Fired_At : Integer_64 := 0;
   begin
      Start_Track;
      for K in 0 .. 5 loop
         Add_Group (Group (11 + K, Integer_64 (100 + 100 * K)));
      end loop;
      Add_Group (Group (10, 700));
      Add_Group (Group (17, 800));
      Add_Group (Group (10, 900));
      Add_Group (Group (18, 1000));
      Run_To (105_000);
      Check (Pos.LRBG.Id.NID_BG = 18,
             "report reference: group 18 the LRBG, group 10 passed at 700 m "
             & "and at 900 m");
      P58.Q_SCALE := 1;
      P58.T_CYCLOC := 255;
      P58.D_CYCLOC := 32_767;
      P58.M_LOC := 2;
      P58.N_ITER := 1;
      P58.D_LOC_List (1) := (D_LOC => 300, Q_LGTLOC => 1);
      Pos.Set_Report_Parameters (P58, (123, 10), OK);
      Forget;
      while Train_Cm < 130_000 and then Fired_At = 0 loop
         Step (1_000);
         if Pos.Report_Triggers.Location_Passed then
            Fired_At := Train_Cm;
         end if;
      end loop;
      Check (OK and then Fired_At > 115_000 and then Fired_At <= 120_000,
             "3.6.2.2.2 c), 3.6.5.1.5 c): the location 300 m from the last "
             & "passage of group 10 (1200 m), got"
             & Integer_64'Image (Fired_At));
   end Scenario_Report_Reference;

   --  3.14.3.6 (e4/gates-levels, B221): FS level 1 with the MA of the
   --  group 10 at 100 m; from 300 m the train moves backwards (the
   --  unauthorised direction protection watches, then brakes, 3.14.3.2)
   --  over the group 20 at 200 m (laid after the train passed there),
   --  whose packet 3 valid in both directions (Q_DIR 2, D_VALIDNV 0:
   --  now) would replace the national values without the gate: ignored,
   --  the group still locates the train
   procedure Scenario_Unauthorised_Direction_Groups is
   begin
      Start_X;
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_FS, EVC_Modes.L1);
      Add_Group (Group (10, 100));
      Carry (1, 0, SSP ((1 => (0, 100, True))));
      Carry (1, 0, Grad ((1 => (0, 0))));
      Carry (1, 1, MA_Of ((1 => 900)));
      Run_X (30_000);
      Add_Group (Group (20, 200));
      Carry (2, 1, Sim_Telegrams.National_Values (123));
      Check (EVC_Stored_Information.Current.MA.Present
             and then not EVC_National_Values.Current.From_Trackside,
             "unauthorised direction: FS with the MA of group 10, the "
             & "national values at their defaults");
      Run_X (19_000, 500);
      Check (Natural (Pos.LRBG.Id.NID_BG) = 20
             and then EVC_Core.Mode = EVC_Modes.M_FS,
             "unauthorised direction: the group 20 read backwards locates "
             & "the train (3.6)");
      Check (not EVC_National_Values.Current.From_Trackside
             and then not EVC_National_Values.Pending,
             "unauthorised direction: the information of a group read "
             & "during a movement opposite to the authorised direction is "
             & "ignored: its national values not taken (3.14.3.6, B221)");
   end Scenario_Unauthorised_Direction_Groups;

   --  3.6.4.2.2 b), 3.6.2.2.2 a): once the furthest announced group is
   --  passed the linking consistency is no longer checked
   --  (3.4.4.2.1.1 c)): a group marked as unlinked becomes the SOLR, the
   --  LRBG stays the last linked one; the JRU header gives both
   --  (SUBSET-027 4.2.3.5, Q_LRBG 2) with the train's orientation and
   --  the side of its front end against the SOLR (Q_DIRLRBG, Q_DLRBG of
   --  7.5.1.104, 7.5.1.106)
   procedure Scenario_SOLR_Unlinked is
   begin
      Start_Track;
      Add_Group (With_Links (Group (10, 100),
                             Link_To ((1 => 200), (1 => 20))));
      Add_Group (Group (20, 300));
      Add_Group (Group (80, 500));
      Track (3).Linked := False;
      Run_To (55_000);
      Check (Pos.LRBG.Id.NID_BG = 20 and then Pos.SOLR.Id.NID_BG = 80,
             "3.6.4.2.2 b): the unlinked group the SOLR, the LRBG the last "
             & "linked one");
      Check (JRU_Header.Q_LRBG = 2 and then JRU_Header.SOLR.NID = Id (80)
             and then JRU_Header.LRBG.NID = Id (20),
             "SUBSET-027 4.2.3.5: Q_LRBG 2, the SOLR and the LRBG");
      Check (JRU_Header.SOLR.Q_Dir = 1 and then JRU_Header.SOLR.Q_D = 1
             and then JRU_Header.SOLR.D in 1 .. 50,
             "SUBSET-027 4.2.3.5: the train nominal against the SOLR, its "
             & "front end on the nominal side beyond it, got"
             & Img (JRU_Header.SOLR.Q_Dir) & Img (JRU_Header.SOLR.Q_D)
             & Img (JRU_Header.SOLR.D) & Img (JRU_Header.SOLR.Q_Scale));
   end Scenario_SOLR_Unlinked;

   --  4.10.1.3 Table, column SL, note [1]: entering Sleeping deletes the
   --  train position when it is invalid (here kept over No Power, the
   --  cold movement information not yet known, 4.11.1.3); the JRU header
   --  then gives the SOLR unknown (SUBSET-076 4100103_47 step 70)
   procedure Scenario_SL_Deletes_Invalid is
      function Sig (S : TIU_Signal_T; On : Boolean) return Byte_Array is
        ((Byte (TIU_Signal_T'Pos (S) + 1), (if On then 1 else 0)));
   begin
      Start_Track;
      Add_Group (Group (10, 100));
      Run_To (20_000);
      Stand;
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SB, EVC_Modes.L1);
      Input (TIU, Sig (Cab_A_Active, False));
      Cycle;
      EVC_Core.Power_Up;
      Cycle;
      Check (Pos.Status = Pos.Invalid and then Pos.SOLR.Valid,
             "SL: the position kept, invalid after the power-up");
      Input (TIU, Sig (Sleeping_Requested, True));
      Stand;
      Check (EVC_Core.Mode = EVC_Modes.M_SL
             and then Pos.Status = Pos.Unknown and then not Pos.SOLR.Valid,
             "4.10.1.3 [1]: entering SL deletes the invalid position");
      Check (JRU_Header.SOLR.NID = 16_777_215
             and then JRU_Header.SOLR.D = 32_767,
             "SUBSET-027 4.2.3.5: the SOLR unknown in the JRU header");
   end Scenario_SL_Deletes_Invalid;

   --  5.4.3.3, the row "Following E10, E12, E30, E31, E32, On-board
   --  deletes stored position data", 5.4.5.3 f): the start of mission
   --  left to Non Leading with the position kept over No Power still
   --  invalid deletes it (invalid -> unknown)
   procedure Scenario_SoM_Deletes_Invalid is
      function Sig (S : TIU_Signal_T; On : Boolean) return Byte_Array is
        ((Byte (TIU_Signal_T'Pos (S) + 1), (if On then 1 else 0)));
   begin
      Start_Track;
      Add_Group (Group (10, 100));
      Run_To (20_000);
      Stand;
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SB, EVC_Modes.L1);
      Input (TIU, Sig (Cab_A_Active, False));
      Cycle;
      EVC_Core.Power_Up;
      Input (TIU, Sig (Non_Leading_Permitted, True));
      Input (TIU, Sig (Cab_A_Active, True));
      Stand;
      Check (EVC_Core.Mode = EVC_Modes.M_SB
             and then Pos.Status = Pos.Invalid and then Pos.LRBG.Valid,
             "SoM: the position kept, invalid after the power-up, SB");
      --  'Non Leading' (MSG_DRIVER_ACTION 12)
      Input (DMI, (16#40#, 3, 0, 0, 0, 12, 0, 0));
      Stand;
      Check (EVC_Core.Mode = EVC_Modes.M_NL
             and then Pos.Status = Pos.Unknown and then not Pos.LRBG.Valid,
             "5.4.3.3 E10, 5.4.5.3 f): Non Leading selected, the invalid "
             & "position deleted (" & EVC_Modes.Mode_T'Image (EVC_Core.Mode)
             & " " & Pos.Status_T'Image (Pos.Status) & ")");
   end Scenario_SoM_Deletes_Invalid;

   --  4.10 column NP, 3.6.2.2.2.1, 3.6.4.2.2 b), 3.6.4.2.2.1: a position
   --  referred only to a group marked as unlinked is kept over No Power,
   --  its SOLR that group, its LRBG "unknown"; restored invalid at the
   --  same distance from the SOLR, valid again without a cold movement
   --  (4.11.1.1), still invalid with one and then deleted when the start
   --  of mission leaves Stand By (5.4.3.3, E10)
   procedure Scenario_Kept_Unlinked is
      function Sig (S : TIU_Signal_T; On : Boolean) return Byte_Array is
        ((Byte (TIU_Signal_T'Pos (S) + 1), (if On then 1 else 0)));
      procedure Before_Power_Cut is
      begin
         Start_Track;
         Add_Group (Group (10, 100));
         Track (1).Linked := False;
         Run_To (20_000);
         Stand;
         EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SB, EVC_Modes.L1);
         Input (TIU, Sig (Cab_A_Active, False));
         Cycle;
      end Before_Power_Cut;
      F : EVC_Distances.Dist_T;
   begin
      Before_Power_Cut;
      Check (Pos.Status = Pos.Valid and then not Pos.LRBG.Valid
             and then Pos.SOLR.Valid and then Pos.SOLR.Id.NID_BG = 10,
             "kept unlinked: the unlinked group the SOLR, the LRBG unknown");
      F := Pos.SOLR_Estimated_Front;
      EVC_Core.Power_Up;
      Check (Pos.Status = Pos.Invalid and then not Pos.LRBG.Valid
             and then Pos.SOLR.Valid and then Pos.SOLR.Id.NID_BG = 10
             and then Pos.SOLR_Estimated_Front = F,
             "kept unlinked: the SOLR and the distance from it kept, the "
             & "position invalid after the power-up (4.10 column NP)");
      Input (Odometer, Odometer_Payload (0, 0, 0, 0, 0, 0, 0, 1, 100));
      Cycle;
      Check (Pos.Status = Pos.Valid and then not Pos.LRBG.Valid
             and then Pos.SOLR.Id.NID_BG = 10
             and then Pos.SOLR_Estimated_Front = F,
             "kept unlinked: no cold movement, the position valid "
             & "(4.11.1.1), the LRBG still unknown (3.6.2.2.2.1)");

      Before_Power_Cut;
      EVC_Core.Power_Up;
      Input (Odometer, Odometer_Payload (0, 0, 0, 0, 0, 0, 0, 1, 250));
      Cycle;
      Check (Pos.Status = Pos.Invalid and then Pos.SOLR.Valid,
             "kept unlinked: a cold movement, the position stays invalid "
             & "(4.11.1.3)");
      Input (TIU, Sig (Non_Leading_Permitted, True));
      Input (TIU, Sig (Cab_A_Active, True));
      Cycle;
      --  'Non Leading' (MSG_DRIVER_ACTION 12)
      Input (DMI, (16#40#, 3, 0, 0, 0, 12, 0, 0));
      Cycle;
      Check (EVC_Core.Mode = EVC_Modes.M_NL
             and then Pos.Status = Pos.Unknown and then not Pos.SOLR.Valid,
             "kept unlinked: Non Leading selected, the invalid position "
             & "deleted (5.4.3.3 E10; " & EVC_Modes.Mode_T'Image
             (EVC_Core.Mode) & " " & Pos.Status_T'Image (Pos.Status) & ")");
   end Scenario_Kept_Unlinked;

   --  The data kept over No Power as the host's image (EVC_Retained):
   --  the position referred to the unlinked group 10 at 100 m, the train
   --  at 200 m, level 1, an RBC contact; the image taken, the store of
   --  the on-board erased, the image given back before the power-up.
   --  4.11.1.1: no cold movement, all valid again; a cold movement, all
   --  left invalid (4.11.1.3); no image or a damaged one: nothing kept,
   --  the level and the position unknown as at a first power-up.

   Empty : constant EVC_Bytes.Byte_Array (1 .. 0) := (others => 0);

   --  The mission of Scenario_Kept_Unlinked to the power cut, an RBC
   --  contact in the store; Image its image taken by the host's entry
   --  and checked to decode to the store (the round trip)
   procedure Kept_Mission (Image : out EVC_Retained.Image_T;
                           Copy  : out EVC_Retained.Copy_T;
                           Front : Interfaces.Integer_64 := 20_000)
   is
      use type EVC_Retained.Kept_T;
      K, D : EVC_Retained.Kept_T;
      OK   : Boolean;
   begin
      Start_Track;
      Add_Group (Group (10, 100));
      Track (1).Linked := False;
      Run_To (Front);
      Stand;
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SB, EVC_Modes.L1);
      Input (TIU, (Byte (TIU_Signal_T'Pos (Cab_A_Active) + 1), 0));
      Cycle;
      EVC_Retained.Load (K);
      K.RBC := (Known => True, Valid => True,
                RBC   => (NID_C => 5, NID_RBC => 7), Radio => 12_345);
      EVC_Retained.Save (K);
      EVC_Core.Take_Retained (Image, Copy);
      EVC_Retained.Decode (Image, D, OK);
      Check (OK and then D = K and then EVC_Retained.Valid (Image),
             "image: the kept data decoded from their image equal "
             & "(the round trip)");
   end Kept_Mission;

   --  The power-up of an on-board whose store is erased, from the
   --  host's two copies
   procedure Power_Up_From (A, B : EVC_Bytes.Byte_Array;
                            Used : out EVC_Retained.Copy_T) is
   begin
      EVC_Retained.Erase;
      EVC_Core.Give_Retained (A, B, Used);
      EVC_Core.Power_Up;
   end Power_Up_From;

   procedure Scenario_Kept_Image is
      use type EVC_Retained.Copy_T;
      use type ETCS_Variables.NID_RBC_T;
      Image : EVC_Retained.Image_T;
      Copy, Used : EVC_Retained.Copy_T;
      F : EVC_Distances.Dist_T;
   begin
      --  no cold movement
      Kept_Mission (Image, Copy);
      F := Pos.SOLR_Estimated_Front;
      Power_Up_From (Image, Empty, Used);
      Check (Used = EVC_Retained.First
             and then EVC_Core.Level_Status = EVC_Modes.Invalid
             and then EVC_Core.Level = EVC_Modes.L1
             and then Pos.Status = Pos.Invalid
             and then Pos.SOLR.Valid and then Pos.SOLR.Id.NID_BG = 10
             and then Pos.SOLR_Estimated_Front = F
             and then EVC_Radio.Contact.Known
             and then not EVC_Radio.Contact.Valid,
             "image: restored from the host's copy, the level, the "
             & "position and the RBC contact invalid (4.10 column NP)");
      Input (Odometer, Odometer_Payload (0, 0, 0, 0, 0, 0, 0, 1, 100));
      Cycle;
      Check (EVC_Core.Level_Status = EVC_Modes.Valid
             and then EVC_Core.Level = EVC_Modes.L1
             and then Pos.Status = Pos.Valid
             and then Pos.SOLR_Estimated_Front = F
             and then EVC_Radio.Contact.Valid
             and then EVC_Radio.Contact.RBC.NID_RBC = 7,
             "image: no cold movement, the level, the position and the "
             & "RBC contact valid again (4.11.1.1)");

      --  a cold movement
      Kept_Mission (Image, Copy);
      Power_Up_From (Empty, Image, Used);
      Input (Odometer, Odometer_Payload (0, 0, 0, 0, 0, 0, 0, 1, 250));
      Cycle;
      Check (Used = EVC_Retained.Second
             and then EVC_Core.Level_Status = EVC_Modes.Invalid
             and then Pos.Status = Pos.Invalid
             and then EVC_Radio.Contact.Known
             and then not EVC_Radio.Contact.Valid,
             "image: a cold movement, the level, the position and the RBC "
             & "contact left invalid (4.11.1.3)");

      --  no image
      Kept_Mission (Image, Copy);
      Power_Up_From (Empty, Empty, Used);
      Input (Odometer, Odometer_Payload (0, 0, 0, 0, 0, 0, 0, 1, 100));
      Cycle;
      Check (Used = EVC_Retained.None
             and then EVC_Core.Level_Status = EVC_Modes.Unknown
             and then Pos.Status = Pos.Unknown and then not Pos.SOLR.Valid
             and then not EVC_Radio.Contact.Known,
             "image: none given, nothing kept: the level and the position "
             & "unknown, no RBC contact, as a first power-up (4.11.1.3)");

      --  a damaged image: one bit, then a field out of its range under a
      --  right CRC (the level, byte 15)
      Kept_Mission (Image, Copy);
      Image (700) := Image (700) xor 16#10#;
      Power_Up_From (Image, Image, Used);
      Input (Odometer, Odometer_Payload (0, 0, 0, 0, 0, 0, 0, 1, 100));
      Cycle;
      Check (Used = EVC_Retained.None
             and then not EVC_Retained.Valid (Image)
             and then EVC_Core.Level_Status = EVC_Modes.Unknown
             and then Pos.Status = Pos.Unknown,
             "image: a damaged image refused, nothing kept (4.11.1.3)");
      Kept_Mission (Image, Copy);
      Image (15) := 9;
      declare
         C : constant Interfaces.Unsigned_32 :=
           EVC_Config.CRC_32 (Image (1 .. Image'Last - 4));
      begin
         for I in 0 .. 3 loop
            Image (Image'Last - 3 + I) :=
              EVC_Bytes.Byte_Of (Interfaces.Unsigned_64 (C), I);
         end loop;
      end;
      Power_Up_From (Image, Empty, Used);
      Check (EVC_Retained.Valid (Image)
             and then Used = EVC_Retained.None
             and then EVC_Core.Level_Status = EVC_Modes.Unknown
             and then Pos.Status = Pos.Unknown,
             "image: a field out of its range under a right CRC refused");
   end Scenario_Kept_Image;

   --  Two copies: the host writes each image over the copy Take names;
   --  a write of the newer copy cut at any byte leaves the older valid
   --  copy chosen; the counter's wrap
   procedure Scenario_Kept_Two_Copies is
      use type EVC_Retained.Copy_T;
      use type EVC_Bytes.Byte_Array;
      Old, Older, Newer, Cut : EVC_Retained.Image_T;
      C1, C2, C3, Used : EVC_Retained.Copy_T;
      K    : EVC_Retained.Kept_T;
      Good : Boolean := True;
      F    : EVC_Distances.Dist_T;
   begin
      Kept_Mission (Older, C1, 20_000);
      Kept_Mission (Old, C2, 25_000);
      F := Pos.SOLR_Estimated_Front;
      Kept_Mission (Newer, C3, 30_000);
      Check (C1 /= C2 and then C3 = C1
             and then EVC_Retained.Counter_Of (Old)
                      = EVC_Retained.Counter_Of (Older) + 1
             and then EVC_Retained.Choose (Old, Newer) = EVC_Retained.Second
             and then EVC_Retained.Choose (Newer, Old) = EVC_Retained.First,
             "two copies: written in turn, the newer counter chosen");
      --  Newer over Older (the copy C3 = C1), cut after byte N
      for N in 0 .. EVC_Retained.Image_Length - 1 loop
         Cut := Newer (1 .. N) & Older (N + 1 .. Older'Last);
         if Cut /= Newer
           and then EVC_Retained.Choose (Old, Cut) /= EVC_Retained.First
         then
            Good := False;
         end if;
      end loop;
      Check (Good, "two copies: the newer cut at any byte, the older "
             & "valid copy chosen");
      --  each copy in its slot: the cut one in C1, Old in C2
      Cut := Newer (1 .. 700) & Older (701 .. Older'Last);
      Power_Up_From (Cut, Old, Used);
      Input (Odometer, Odometer_Payload (0, 0, 0, 0, 0, 0, 0, 1, 100));
      Cycle;
      Check (Used = C2 and then Pos.Status = Pos.Valid
             and then Pos.SOLR_Estimated_Front = F,
             "two copies: the newer cut, the position of the older copy "
             & "restored and valid (4.11.1.1)");
      --  the next image continues the counter of the copy used
      EVC_Core.Take_Retained (Cut, C1);
      Check (EVC_Retained.Counter_Of (Cut)
             = EVC_Retained.Counter_Of (Old) + 1
             and then C1 /= C2,
             "two copies: the next image numbered after the copy used, "
             & "over the other copy");
      --  the wrap: 0 is newer than 2**32 - 1
      EVC_Retained.Load (K);
      EVC_Retained.Encode (K, Interfaces.Unsigned_32'Last, Old);
      EVC_Retained.Encode (K, 0, Newer);
      Check (EVC_Retained.Choose (Old, Newer) = EVC_Retained.Second
             and then EVC_Retained.Choose (Newer, Old) = EVC_Retained.First,
             "two copies: the counter wraps, 0 after 2**32 - 1");
   end Scenario_Kept_Two_Copies;

   --  4.11.1.1, 4.10 column NP: the newer copy has a right CRC and a
   --  field refused, the older one is restored. The first image taken
   --  after it goes to the slot that does not hold the copy in use,
   --  numbered past both; whichever of the next three writes is cut at
   --  any byte, a valid copy at least as new as the one restored is left
   procedure Scenario_Kept_Refused_Copy is
      use type EVC_Retained.Copy_T;
      use type EVC_Bytes.Byte_Array;
      subtype Slot_T is EVC_Retained.Copy_T
        range EVC_Retained.First .. EVC_Retained.Second;
      type Slots_T is array (Slot_T) of EVC_Retained.Image_T;
      S, W     : Slots_T;
      Img      : EVC_Retained.Image_T;
      C1, C2, Used, U, Copy : EVC_Retained.Copy_T;
      Restored : Interfaces.Unsigned_32;
      First_OK : Boolean := True;
      Good     : Boolean := True;
   begin
      Kept_Mission (Img, C1, 20_000);
      S (C1) := Img;
      Kept_Mission (Img, C2, 25_000);
      --  the level byte 9 under a right CRC
      Img (15) := 9;
      declare
         C : constant Interfaces.Unsigned_32 :=
           EVC_Config.CRC_32 (Img (1 .. Img'Last - 4));
      begin
         for I in 0 .. 3 loop
            Img (Img'Last - 3 + I) :=
              EVC_Bytes.Byte_Of (Interfaces.Unsigned_64 (C), I);
         end loop;
      end;
      S (C2) := Img;
      Power_Up_From (S (EVC_Retained.First), S (EVC_Retained.Second), Used);
      Restored := EVC_Retained.Counter_Of (S (C1));
      Check (C1 /= C2 and then Used = C1
             and then EVC_Retained.Valid (S (C2))
             and then EVC_Retained.Choose (S (EVC_Retained.First),
                                           S (EVC_Retained.Second)) = C2,
             "kept, a refused copy: the newer copy chosen, refused in a "
             & "field, the older one used");
      for Cut_At in 1 .. 3 loop
         for N in 0 .. EVC_Retained.Image_Length - 1 loop
            W := S;
            EVC_Retained.Erase;
            EVC_Core.Give_Retained (W (EVC_Retained.First),
                                    W (EVC_Retained.Second), U);
            for T in 1 .. Cut_At loop
               EVC_Core.Take_Retained (Img, Copy);
               if T = 1 and then Copy = U then
                  First_OK := False;
               end if;
               if T < Cut_At then
                  W (Copy) := Img;
               else
                  W (Copy) := Img (1 .. N) & W (Copy) (N + 1 .. Img'Last);
               end if;
            end loop;
            EVC_Retained.Erase;
            EVC_Core.Give_Retained (W (EVC_Retained.First),
                                    W (EVC_Retained.Second), U);
            if U = EVC_Retained.None
              or else not (EVC_Retained.Counter_Of (W (U)) = Restored
                           or else EVC_Retained.Newer
                                     (EVC_Retained.Counter_Of (W (U)),
                                      Restored))
            then
               Good := False;
            end if;
         end loop;
      end loop;
      Check (First_OK,
             "kept, a refused copy: the first image taken after the "
             & "power-up goes to the slot that does not hold the copy in "
             & "use");
      Check (Good,
             "kept, a refused copy: the first, second or third write cut "
             & "at any byte, a valid copy at least as new as the one "
             & "restored is left");
      EVC_Retained.Erase;
   end Scenario_Kept_Refused_Copy;

   --  4.10 column NP (unchanged): the generic LS function marker stored
   --  in the mission, the image taken, the power cut and the on-board
   --  started from the image: the marker is stored again, so that on
   --  entering LS without a toggle on order the LSSMA is not shown
   --  (4.4.19.1.4.6, the rules of 4.4.19.1.4.2 to .6 apply). Control:
   --  the marker deleted before the image, the LSSMA shown on entering
   --  LS (4.4.19.1.4.7: the LOA speed below the LS mode speed limit, the
   --  LSSMA below the train's maximum)
   procedure Scenario_Kept_LS_Marker is
      use type EVC_Retained.Copy_T;

      procedure Through_No_Power (Marker : Boolean; Kept : out Boolean;
                                  Shown : out Interfaces.Unsigned_16)
      is
         S     : EVC_Supervision_Input.Snapshot_T;
         Img   : EVC_Retained.Image_T;
         Copy, Used : EVC_Retained.Copy_T;
      begin
         Kept_Mission (Img, Copy);
         if Marker then
            EVC_LS_Display.Take_Marker;
         else
            EVC_LS_Display.Delete_Marker;
         end if;
         Cycle;
         EVC_Core.Take_Retained (Img, Copy);
         Power_Up_From (Img, Empty, Used);
         Kept := Used /= EVC_Retained.None
                 and then EVC_LS_Display.Marker_Stored;
         --  LS entered: the snapshot of EVC_Test_LS (an LOA at 50 km/h
         --  at 1000 m, 40 km/h from 500 m, the LS limit 60 km/h, the
         --  train's 160 km/h)
         S.Train.Position_Valid := True;
         S.Train.Min_Safe_Front := 10_000;
         S.MA := (Present => True, EOA => 100_000, SvL => 100_000,
                  LOA_Speed => 1_389, Release_Speed => (others => <>));
         S.MRSP.Count := 2;
         S.MRSP.Segments (1) := (Start => 0, Speed => 2_778);
         S.MRSP.Segments (2) := (Start => 50_000, Speed => 1_111);
         S.Mode_Speed := 1_667;
         S.Train_Data.Max_Speed := 4_445;
         EVC_LS_Display.Mode_Changed (EVC_Modes.M_SB, EVC_Modes.M_LS);
         EVC_LS_Display.Step (S, EVC_Modes.M_LS, 1_000);
         Shown := EVC_LS_Display.LSSMA_Kmh;
      end Through_No_Power;

      Kept  : Boolean;
      Shown : Interfaces.Unsigned_16;
   begin
      Through_No_Power (True, Kept, Shown);
      Check (Kept and then Shown = EVC_LS_Display.No_LSSMA,
             "kept LS marker: stored again after No Power (4.10 column NP: "
             & "unchanged), the LSSMA not shown on entering LS without a "
             & "toggle on order (4.4.19.1.4.6), got" & Shown'Image);
      Through_No_Power (False, Kept, Shown);
      Check (not EVC_LS_Display.Marker_Stored and then Shown = 40,
             "kept LS marker: none kept, the LSSMA 40 km/h shown on "
             & "entering LS (4.4.19.1.4.7), got" & Shown'Image);
      EVC_Retained.Erase;
   end Scenario_Kept_LS_Marker;

   --  4.10 column NP (unchanged): the language the driver selected
   --  (MSG_DRIVER_DATA kind 10) kept by the on-board, the DMI's box
   --  having no store: in the image, restored at the power-up, unchanged
   --  by the first cycle. Control: no image, no language (the DMI shows
   --  its default, DMI 5.5.1.1)
   procedure Scenario_Kept_Language is
      use type EVC_Retained.Copy_T;
      German     : constant EVC_Retained.Language_T :=
        Character'Pos ('d') + 256 * Character'Pos ('e');
      Img        : EVC_Retained.Image_T;
      Copy, Used : EVC_Retained.Copy_T;
   begin
      Kept_Mission (Img, Copy);
      --  the desk open: no entry in SB with it closed (4.4.7.1.4)
      Input (TIU, (Byte (TIU_Signal_T'Pos (Cab_A_Active) + 1), 1));
      Input (DMI, Frame (EVC_DMI_Port.MSG_DRIVER_DATA,
                         EVC_Bytes.Byte_Array'(10, Character'Pos ('d'),
                                               Character'Pos ('e'))));
      Cycle;
      Check (EVC_Core.Language = German,
             "kept language: the driver's selection taken, got"
             & EVC_Core.Language'Image);
      EVC_Core.Take_Retained (Img, Copy);
      Power_Up_From (Img, Empty, Used);
      Check (Used /= EVC_Retained.None and then EVC_Core.Language = German,
             "kept language: restored after No Power (4.10 column NP: "
             & "unchanged), got" & EVC_Core.Language'Image);
      Cycle;
      Check (EVC_Core.Language = German,
             "kept language: unchanged by the first cycle after No Power");
      Power_Up_From (Empty, Empty, Used);
      Check (Used = EVC_Retained.None
             and then EVC_Core.Language = EVC_Retained.No_Language,
             "kept language: no image, none (the DMI's default)");
      EVC_Retained.Erase;
   end Scenario_Kept_Language;

   --  A.3.4 with the user's decision (the language kept by the on-board,
   --  the DMI's box without a store, DMI 5.5.1.1): MSG_LANGUAGE at the
   --  DMI port, sent as the stored values are: the driver's selection in
   --  its cycle, not again in the next; again after MSG_DMI_HELLO; the
   --  kept language in the first cycle after the power-up; none selected
   --  (0 0) in the first cycle of an on-board without an image
   procedure Scenario_Language_To_DMI is
      L          : constant EVC_Bytes.Byte := EVC_DMI_Port.MSG_LANGUAGE;
      Img        : EVC_Retained.Image_T;
      Copy, Used : EVC_Retained.Copy_T;
      D          : constant Natural := Character'Pos ('d');
      E          : constant Natural := Character'Pos ('e');
   begin
      Kept_Mission (Img, Copy);
      Input (TIU, (Byte (TIU_Signal_T'Pos (Cab_A_Active) + 1), 1));
      Input (DMI, Frame (EVC_DMI_Port.MSG_DRIVER_DATA,
                         EVC_Bytes.Byte_Array'(10, Character'Pos ('d'),
                                               Character'Pos ('e'))));
      Cycle;
      Check (DMI_Byte (L, 2) = 2 and then DMI_Byte (L, 6) = D
             and then DMI_Byte (L, 7) = E,
             "language to the DMI: the driver's selection sent back in "
             & "its cycle (MSG_LANGUAGE ""de""), got" & DMI_Byte (L, 6)'Image);
      Cycle;
      Check (Find_DMI (L) = 0,
             "language to the DMI: not sent again while it is unchanged");
      Input (DMI, Frame (EVC_DMI_Port.MSG_DMI_HELLO,
                         EVC_Bytes.Byte_Array'(1 .. 0 => 0)));
      Cycle;
      Check (DMI_Byte (L, 6) = D and then DMI_Byte (L, 7) = E,
             "language to the DMI: sent again after MSG_DMI_HELLO");
      EVC_Core.Take_Retained (Img, Copy);
      Power_Up_From (Img, Empty, Used);
      Cycle;
      Check (DMI_Byte (L, 6) = D and then DMI_Byte (L, 7) = E,
             "language to the DMI: the kept language in the first cycle "
             & "after the power-up");
      Power_Up_From (Empty, Empty, Used);
      Cycle;
      Check (DMI_Byte (L, 2) = 2 and then DMI_Byte (L, 6) = 0
             and then DMI_Byte (L, 7) = 0,
             "language to the DMI: none selected (0 0) in the first cycle "
             & "without an image");
      EVC_Retained.Erase;
   end Scenario_Language_To_DMI;

   --  The kept data hold the mark of System Failure, of Isolation
   function Marked_SF (K : EVC_Retained.Kept_T) return Boolean is
     (EVC_Retained."=" (K.Mark, EVC_Retained.Failure_Mark));
   function Marked_IS (K : EVC_Retained.Kept_T) return Boolean is
     (EVC_Retained."=" (K.Mark, EVC_Retained.Isolation_Mark));

   --  4.6.2 (PDF page 48): System Failure is left to No Power by [29]
   --  ("NOT powered") or to Isolation by [1] only. A reset with the power
   --  on is neither: the mark in the image of the failed on-board brings
   --  it up in SF again, 4.4.5.1.2 the emergency brake commanded with the
   --  reason "failure", the failure's records sent once, then nothing.
   --  Controls: the same image after the power was off (the mark dropped,
   --  the power-up of 4.11), a reset of an on-board not failed, a reset
   --  without a readable image (nothing kept, no mark)
   procedure Scenario_Kept_Failure is
      use type EVC_Retained.Copy_T;
      use type EVC_Bytes.Byte_Array;
      Failed_Img, Good_Img, Img : EVC_Retained.Image_T;
      Copy, Used : EVC_Retained.Copy_T;
      K     : EVC_Retained.Kept_T;
      OK    : Boolean;
      Quiet : Boolean := True;
   begin
      Kept_Mission (Good_Img, Copy);
      EVC_Core.Enter_Failure;
      Take;
      EVC_Core.Tick (100);
      Take;
      EVC_Core.Take_Retained (Failed_Img, Copy);
      EVC_Retained.Decode (Failed_Img, K, OK);
      Check (OK and then K.Saved and then Marked_SF (K),
             "kept failure: the mark in the image of the failed on-board");
      EVC_Retained.Erase;
      EVC_Core.Give_Retained (Failed_Img, Empty, Used);
      EVC_Core.Power_Up (EVC_Retained.Reset_With_Power);
      Check (Used /= EVC_Retained.None and then EVC_Core.Failed
             and then EVC_Core.Mode = EVC_Modes.M_SF,
             "kept failure: a reset with the power on comes up in SF "
             & "(4.6.2), mode " & EVC_Core.Mode'Image);
      Take;
      Check (Parsed and then Rec_Count >= 1
             and then Count_Port (TIU) = 1
             and then Recs (Rec_Count).Port = TIU
             and then Out_Buf (Recs (Rec_Count).First .. Recs (Rec_Count).Last)
                        = EVC_Ports.TIU_Output (EVC_Ports.TIU_EBC,
                                                EVC_Ports.TIU_Reason_Failure),
             "kept failure: the emergency brake for the failure sent once "
             & "after the reset (4.4.5.1.2)," & Rec_Count'Image
             & " records");
      for I in 1 .. 5 loop
         EVC_Core.Tick (100);
         Take;
         Quiet := Quiet and then Out_Last = 0;
      end loop;
      EVC_Core.Take_Retained (Img, Copy);
      EVC_Retained.Decode (Img, K, OK);
      Check (Quiet and then EVC_Core.Failed and then OK and then Marked_SF (K),
             "kept failure: then silent, the mark held for the next reset");
      --  the power was off: the same image
      Power_Up_From (Failed_Img, Empty, Used);
      Check (Used /= EVC_Retained.None and then not EVC_Core.Failed
             and then EVC_Core.Mode = EVC_Modes.M_NP,
             "kept failure: after the power was off, NP (4.6.2 [29])");
      Cycle;
      EVC_Core.Take_Retained (Img, Copy);
      EVC_Retained.Decode (Img, K, OK);
      Check (not EVC_Core.Failed and then EVC_Core.Mode = EVC_Modes.M_SB
             and then OK and then not Marked_SF (K),
             "kept failure: then SB, the mark dropped from the image, mode "
             & EVC_Core.Mode'Image);
      --  a reset of an on-board not failed: the power-up of 4.11
      EVC_Retained.Erase;
      EVC_Core.Give_Retained (Good_Img, Empty, Used);
      EVC_Core.Power_Up (EVC_Retained.Reset_With_Power);
      Check (Used /= EVC_Retained.None and then not EVC_Core.Failed
             and then EVC_Core.Mode = EVC_Modes.M_NP,
             "kept failure: a reset without the mark, the power-up");
      --  a reset without a readable image: nothing kept, no mark
      EVC_Retained.Erase;
      EVC_Core.Give_Retained (Empty, Empty, Used);
      EVC_Core.Power_Up (EVC_Retained.Reset_With_Power);
      Check (Used = EVC_Retained.None and then not EVC_Core.Failed,
             "kept failure: a reset without a readable image, no mark");
      EVC_Retained.Erase;
   end Scenario_Kept_Failure;

   --  The odometer's first sample after a power-up: standing, the cold
   --  movement detection available, 1 m moved (3.15.8.1.1: no cold
   --  movement)
   function No_Cold return EVC_Bytes.Byte_Array is
     (Odometer_Payload (0, 0, 0, 0, 0, 0, 0, 1, 100));

   --  The kept position, level and RBC contact all invalid
   function Kept_Invalid return Boolean is
     (Pos.Status = Pos.Invalid
      and then EVC_Core.Level_Status = EVC_Modes.Invalid
      and then EVC_Radio.Contact.Known
      and then not EVC_Radio.Contact.Valid);

   --  4.11.1.1 (PDF page 89): only the information No Power set invalid
   --  is made valid by "no cold movement"; 4.11.1.3: when the detection
   --  cannot confirm that no cold movement took place, nothing is made
   --  valid but by other means; 3.15.8.1.1: no cold movement is judged
   --  against the position stored when No Power was entered. A failed
   --  on-board keeps no image (Tick returns at once), so the kept
   --  position is the one before System Failure while the train rolls to
   --  its stop; a reset with the power on restores an image a cycle old
   --  while the train moves through the reset: in both the detection,
   --  which watches the time without power, cannot confirm it, read as a
   --  cold movement. A position, level or contact kept invalid is not
   --  made valid either (not set invalid by No Power). The control (no
   --  failure, power cut, no cold movement: valid) is Scenario_Kept_Image
   procedure Scenario_Kept_Through_Failure is
      use type EVC_Retained.Copy_T;
      Img        : EVC_Retained.Image_T;
      Copy, Used : EVC_Retained.Copy_T;
   begin
      --  SF at speed, 400 m to the stop, the power cut and back
      Kept_Mission (Img, Copy);
      EVC_Core.Enter_Failure;
      Run_To (60_000);
      EVC_Core.Take_Retained (Img, Copy);
      Power_Up_From (Img, Empty, Used);
      Input (Odometer, No_Cold);
      Cycle;
      Check (Used /= EVC_Retained.None and then Kept_Invalid
             and then Pos.SOLR.Valid,
             "kept through failure: after System Failure and the power "
             & "cut, no cold movement: the position, the level and the RBC "
             & "contact left invalid (4.11.1.3), position "
             & Pos.Status'Image);
      --  the same image again (the power cut before the first sample),
      --  then the image of this power-up: kept invalid, not revalidated
      Take;
      EVC_Core.Take_Retained (Img, Copy);
      Power_Up_From (Img, Empty, Used);
      Input (Odometer, No_Cold);
      Cycle;
      Check (Used /= EVC_Retained.None and then Kept_Invalid,
             "kept through failure: kept invalid, a second power cycle "
             & "with no cold movement leaves it invalid (4.11.1.1), "
             & "position " & Pos.Status'Image);
      --  a reset with the power on: the image of the last cycle, the
      --  train 400 m on
      Kept_Mission (Img, Copy);
      Run_To (60_000);
      EVC_Retained.Erase;
      EVC_Core.Give_Retained (Img, Empty, Used);
      EVC_Core.Power_Up (EVC_Retained.Reset_With_Power);
      Input (Odometer, No_Cold);
      Cycle;
      Check (Used /= EVC_Retained.None and then not EVC_Core.Failed
             and then Kept_Invalid,
             "kept through failure: a reset with the power on, no cold "
             & "movement: left invalid (4.11.1.3), position "
             & Pos.Status'Image);
      --  no failure: a cold movement leaves it invalid, the image of the
      --  next cycle keeps it so; after the next power cut no cold
      --  movement does not make it valid (4.11.1.1: not set invalid by
      --  No Power)
      Kept_Mission (Img, Copy);
      Power_Up_From (Img, Empty, Used);
      Input (Odometer, Odometer_Payload (0, 0, 0, 0, 0, 0, 0, 1, 250));
      Cycle;
      Check (Used /= EVC_Retained.None and then Kept_Invalid,
             "kept through failure: a cold movement, left invalid");
      EVC_Core.Take_Retained (Img, Copy);
      Power_Up_From (Img, Empty, Used);
      Input (Odometer, No_Cold);
      Cycle;
      Check (Used /= EVC_Retained.None and then Kept_Invalid,
             "kept through failure: kept invalid after a cold movement, "
             & "the next power cycle's no cold movement leaves it invalid "
             & "(4.11.1.1), position " & Pos.Status'Image);
      EVC_Retained.Erase;
   end Scenario_Kept_Through_Failure;

   --  4.6.2 (PDF page 48): IS is left to NP by [29] only, no transition
   --  enters SF from IS. A failure found in IS keeps the mode (no brake,
   --  4.4.3.1.1), so it leaves no mark of System Failure but the mark of
   --  Isolation its cycles wrote: a reset with the power on comes up in
   --  IS, not SF, no emergency brake commanded. Control: the same failure
   --  in SB marks SF (Scenario_Kept_Failure)
   procedure Scenario_Kept_Failure_In_IS is
      Img        : EVC_Retained.Image_T;
      Copy, Used : EVC_Retained.Copy_T;
      K          : EVC_Retained.Kept_T;
      OK         : Boolean;
   begin
      Kept_Mission (Img, Copy);
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_IS, EVC_Modes.L1);
      Cycle;
      EVC_Core.Enter_Failure;
      Take;
      EVC_Core.Tick (100);
      Take;
      EVC_Core.Take_Retained (Img, Copy);
      EVC_Retained.Decode (Img, K, OK);
      Check (OK and then EVC_Core.Failed
             and then EVC_Core.Mode = EVC_Modes.M_IS
             and then Marked_IS (K),
             "kept failure in IS: failed, still IS, the mark of IS in the "
             & "image, not SF's");
      EVC_Retained.Erase;
      EVC_Core.Give_Retained (Img, Empty, Used);
      EVC_Core.Power_Up (EVC_Retained.Reset_With_Power);
      Take;
      Check (not EVC_Core.Failed and then EVC_Core.Mode = EVC_Modes.M_IS
             and then Count_Port (TIU) = 0,
             "kept failure in IS: a reset with the power on, IS (4.6.2: "
             & "left by [29] only), no emergency brake commanded, mode "
             & EVC_Core.Mode'Image & ", TIU records"
             & Count_Port (TIU)'Image);
      Cycle;
      Check (EVC_Core.Mode = EVC_Modes.M_IS and then TIU_Out = 0
             and then Count_Port (TIU) = 1,
             "kept failure in IS: its first cycle in IS, no brake command "
             & "(4.4.3.1.1)");
      EVC_Retained.Erase;
   end Scenario_Kept_Failure_In_IS;

   --  The image of the power-up, before the first cycle: after the power
   --  was off the mark of System Failure is dropped (4.6.2 [29]) in the
   --  store at once, so that the host writes it before the first cycle
   --  over the copy not used; a reset there comes up from it, not in SF,
   --  and the position kept from before SF is not revalidated by it.
   --  Control: the copy written last holds no mark, the other one still
   --  does (a write cut there leaves the old one whole)
   procedure Scenario_Kept_Power_Up_Image is
      use type EVC_Retained.Copy_T;
      Copies     : array (EVC_Retained.Slot_T) of EVC_Retained.Image_T :=
        (others => (others => 0));
      Img        : EVC_Retained.Image_T;
      Copy, Used : EVC_Retained.Copy_T;
      K          : EVC_Retained.Kept_T;
      OK         : Boolean;
   begin
      Kept_Mission (Img, Copy);
      EVC_Core.Enter_Failure;
      Run_To (60_000);
      EVC_Core.Take_Retained (Img, Copy);
      Copies (EVC_Retained.First) := Img;
      --  the power cut and back; the power-up's image written at once
      Power_Up_From (Copies (EVC_Retained.First), Empty, Used);
      EVC_Core.Take_Retained (Img, Copy);
      EVC_Retained.Decode (Img, K, OK);
      Check (Used = EVC_Retained.First and then Copy = EVC_Retained.Second
             and then OK and then not Marked_SF (K),
             "power-up image: over the copy not used, no mark");
      Copies (Copy) := Img;
      --  a reset before the first cycle
      EVC_Retained.Erase;
      EVC_Core.Give_Retained (Copies (EVC_Retained.First),
                              Copies (EVC_Retained.Second), Used);
      EVC_Core.Power_Up (EVC_Retained.Reset_With_Power);
      Check (Used = EVC_Retained.Second and then not EVC_Core.Failed
             and then EVC_Core.Mode = EVC_Modes.M_NP,
             "power-up image: a reset before the first cycle, not SF, mode "
             & EVC_Core.Mode'Image);
      Input (Odometer, No_Cold);
      Cycle;
      Check (Kept_Invalid,
             "power-up image: the position kept from before SF not "
             & "revalidated after that reset, position "
             & Pos.Status'Image);
      EVC_Retained.Erase;
   end Scenario_Kept_Power_Up_Image;

   --  No valid kept image at a power-up after the power was off (the
   --  user's decision of 2026-12-12): System Failure once
   --  (EVC_Core.Power_Up_Damaged, as at a reset), the store left holding
   --  a valid image with the mark and nothing of a mission; the next
   --  power-up from that image drops the mark and is a new on-board,
   --  output for output the start EVC_Core.Initialise gives over the
   --  first cycles (the odometer's samples, no cold movement); so is a
   --  start from the installation's empty image in both copies
   procedure Scenario_Kept_Damaged_Power_Up is
      use type EVC_Retained.Copy_T;
      Img, Inst  : EVC_Retained.Image_T;
      Copy, Used : EVC_Retained.Copy_T;
      K          : EVC_Retained.Kept_T;
      OK         : Boolean;

      --  FNV-1a over the power-up's take and 30 cycles' takes, each take
      --  closed by its length
      function Run_Digest return Interfaces.Unsigned_64 is
         Buffer : EVC_Bytes.Byte_Array (1 .. 4_096);
         Last   : Natural;
         H      : Interfaces.Unsigned_64 := 16#CBF2_9CE4_8422_2325#;
         procedure Mix (B : Interfaces.Unsigned_64) is
         begin
            H := (H xor B) * 16#0000_0100_0000_01B3#;
         end Mix;
      begin
         for C in 0 .. 30 loop
            if C > 0 then
               Input (Odometer, No_Cold);
               EVC_Core.Tick (100);
            end if;
            EVC_Core.Take_Outputs (Buffer, Last);
            for N in Buffer'First .. Last loop
               Mix (Interfaces.Unsigned_64 (Buffer (N)));
            end loop;
            Mix (Interfaces.Unsigned_64 (Last) + 16#1_0000#);
         end loop;
         return H;
      end Run_Digest;

      New_Onboard : Interfaces.Unsigned_64;
   begin
      EVC_Core.Initialise;
      New_Onboard := Run_Digest;
      Check (EVC_Core.Mode = EVC_Modes.M_SB and then not EVC_Core.Failed,
             "damaged power-up: Initialise, then Stand By (mode "
             & EVC_Core.Mode'Image & ")");
      --  both copies refused after the power was off
      Img := (others => 16#5A#);
      EVC_Retained.Erase;
      EVC_Core.Give_Retained (Img, Img, Used);
      Check (Used = EVC_Retained.None, "damaged power-up: no copy used");
      EVC_Core.Power_Up_Damaged;
      Check (EVC_Core.Failed and then EVC_Core.Mode = EVC_Modes.M_SF,
             "damaged power-up: System Failure (4.4.5.1.2)");
      EVC_Core.Take_Retained (Img, Copy);
      EVC_Retained.Decode (Img, K, OK);
      Check (OK and then EVC_Retained.Valid (Img)
             and then Marked_SF (K) and then not K.Level_Known
             and then not K.Position_Valid
             and then Interfaces."=" (K.Language, 0),
             "damaged power-up: the store's image valid, marked, nothing "
             & "of a mission");
      --  the next power cycle from that image
      Power_Up_From (Img, Empty, Used);
      Check (Used = EVC_Retained.First and then not EVC_Core.Failed
             and then EVC_Core.Mode = EVC_Modes.M_NP,
             "damaged power-up: the next power-up, the mark dropped");
      Check (Run_Digest = New_Onboard,
             "damaged power-up: then a new on-board, its outputs those of "
             & "Initialise");
      --  the installation's empty image in both copies
      EVC_Retained.Installation_Image (Inst);
      Power_Up_From (Inst, Inst, Used);
      Check (Used /= EVC_Retained.None and then Run_Digest = New_Onboard,
             "damaged power-up: a start from the installation's image, "
             & "the outputs of Initialise");
      EVC_Retained.Erase;
   end Scenario_Kept_Damaged_Power_Up;

   --  4.6.2 (PDF page 48): SF is left to IS by [1] "The driver isolates
   --  the ERTMS/ETCS on-board equipment" (4.6.3), priority 1, or to NP by
   --  [29]. Of a failed on-board's inputs the isolation request of the
   --  DMI port is taken, nothing else; the next cycle enters IS: the
   --  emergency brake of the failure (4.4.5.1.2) not repeated, the
   --  train interface given what an entry into IS gives (no command,
   --  4.4.3.1.1), the DMI told the mode once (4.4.3.1.2) and the mode
   --  change recorded once; then nothing, failed in IS. Controls: SF
   --  without the request stays SF and silent; another driver's request
   --  (a language, an action) to a failed on-board changes nothing; a
   --  failure found in IS stays IS whatever the driver sends
   procedure Scenario_Isolation_In_Failure is
      use type EVC_Bytes.Byte_Array;
      Img      : EVC_Retained.Image_T;
      Copy     : EVC_Retained.Copy_T;
      Quiet    : Boolean := True;
      Accepted : Natural;
      IS_Code  : constant := 17;
   begin
      Kept_Mission (Img, Copy);
      EVC_Core.Enter_Failure;
      Take;
      for I in 1 .. 5 loop
         Step (1000);
         Quiet := Quiet and then Out_Last = 0
                  and then EVC_Core.Mode = EVC_Modes.M_SF;
      end loop;
      Check (Quiet and then EVC_Core.Failed,
             "isolation in failure: SF moving without the request: SF, "
             & "nothing sent");
      --  another request of the driver: nothing taken, nothing counted
      Accepted := EVC_Core.Accepted (DMI);
      Input (DMI, Frame (EVC_DMI_Port.MSG_DRIVER_DATA,
                         EVC_Bytes.Byte_Array'(10, Character'Pos ('d'),
                                               Character'Pos ('e'))));
      Input (DMI, Frame (EVC_DMI_Port.MSG_DRIVER_ACTION, (1, 0, 0)));
      Step (1000);
      Check (Out_Last = 0 and then EVC_Core.Mode = EVC_Modes.M_SF
             and then EVC_Core.Language = EVC_Retained.No_Language
             and then not EVC_Core.Isolation_Requested
             and then EVC_Core.Accepted (DMI) = Accepted,
             "isolation in failure: another driver's request to a failed "
             & "on-board: nothing taken, mode " & EVC_Core.Mode'Image);
      --  the isolation, the train moving
      Input (DMI, Isolate);
      Check (EVC_Core.Isolation_Requested
             and then EVC_Core.Accepted (DMI) = Accepted + 1,
             "isolation in failure: the request of a failed on-board in SF "
             & "taken");
      Step (1000);
      Check (EVC_Core.Mode = EVC_Modes.M_IS and then EVC_Core.Failed
             and then not EVC_Core.Isolation_Requested,
             "isolation in failure: IS at the next cycle (4.6.2 SF to IS "
             & "[1]), still failed, mode " & EVC_Core.Mode'Image);
      Check (Count_Port (TIU) = 1
             and then Recs (Rec_Count).Port = TIU
             and then Out_Buf (Recs (Rec_Count).First
                               .. Recs (Rec_Count).Last)
                        = EVC_Ports.TIU_Output (0, 0),
             "isolation in failure: the train interface given no command "
             & "(4.4.3.1.1), the failure's emergency brake not repeated,"
             & Count_Port (TIU)'Image & " TIU records");
      Check (Count_Port (DMI) = 1 and then DMI_Mode_Byte = IS_Code
             and then JRU_Count (1) = 1,
             "isolation in failure: the DMI told IS once (4.4.3.1.2), the "
             & "mode change recorded once, DMI records"
             & Count_Port (DMI)'Image & ", mode records"
             & JRU_Count (1)'Image);
      Quiet := True;
      for I in 1 .. 5 loop
         Step (1000);
         Quiet := Quiet and then Out_Last = 0
                  and then EVC_Core.Mode = EVC_Modes.M_IS;
      end loop;
      Check (Quiet and then EVC_Core.Failed,
             "isolation in failure: then IS, nothing sent without a "
             & "request (4.4.3.1.3)");
      --  a failure found in IS, no request: IS, silent
      Kept_Mission (Img, Copy);
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_IS, EVC_Modes.L1);
      Cycle;
      EVC_Core.Enter_Failure;
      Take;
      Step (1000);
      Check (Out_Last = 0 and then EVC_Core.Mode = EVC_Modes.M_IS
             and then EVC_Core.Failed,
             "isolation in failure: failed in IS without a request: "
             & "nothing sent");
      EVC_Retained.Erase;
   end Scenario_Isolation_In_Failure;

   --  4.4.3.1.2 (PDF page 11): a clear indication to the driver that the
   --  on-board is isolated; the user's decision of 2026-12-13: a failed
   --  on-board in IS answers every further isolation request with the
   --  mode again, so that a message lost on its way is recovered by
   --  pressing the key again. The next cycle sends the DMI the one
   --  MSG_MODE_LEVEL IS and nothing else on any port (no mode change: no
   --  juridical record; no TIU record, no emergency brake, 4.4.3.1.1),
   --  one a cycle however many requests came; another driver's action or
   --  a malformed frame: nothing; a failure found in IS, then the
   --  request: the frame. Controls: no request, nothing (in SF and in a
   --  failed IS: Scenario_Isolation_In_Failure)
   procedure Scenario_Isolation_Repeated is
      Img      : EVC_Retained.Image_T;
      Copy     : EVC_Retained.Copy_T;
      Accepted : Natural;
      IS_Code  : constant := 17;

      --  the last take: the one MSG_MODE_LEVEL IS, nothing else
      function Told_Again return Boolean is
        (Rec_Count = 1 and then Count_Port (DMI) = 1
         and then DMI_Mode_Byte = IS_Code
         and then EVC_Core.Mode = EVC_Modes.M_IS
         and then EVC_Core.Failed
         and then not EVC_Core.Isolation_Requested);
   begin
      Kept_Mission (Img, Copy);
      EVC_Core.Enter_Failure;
      Take;
      Input (DMI, Isolate);
      Step (1000);
      Check (EVC_Core.Mode = EVC_Modes.M_IS and then Count_Port (DMI) = 1,
             "isolation repeated: SF, the isolation, IS told");
      Accepted := EVC_Core.Accepted (DMI);
      Input (DMI, Isolate);
      Check (EVC_Core.Isolation_Requested
             and then EVC_Core.Accepted (DMI) = Accepted + 1,
             "isolation repeated: the request of a failed on-board in IS "
             & "taken and counted");
      Step (1000);
      Check (Told_Again,
             "isolation repeated: the mode IS told again in the next "
             & "cycle, nothing else on any port (4.4.3.1.2), records"
             & Rec_Count'Image & ", DMI" & Count_Port (DMI)'Image);
      Step (1000);
      Check (Out_Last = 0,
             "isolation repeated: then silent again");
      Input (DMI, Isolate);
      Input (DMI, Isolate);
      Step (1000);
      Check (Told_Again,
             "isolation repeated: two requests before one cycle, one "
             & "frame, records" & Rec_Count'Image);
      --  another driver's action, a language, a malformed isolation
      Accepted := EVC_Core.Accepted (DMI);
      Input (DMI, Frame (EVC_DMI_Port.MSG_DRIVER_ACTION, (1, 0, 0)));
      Input (DMI, Frame (EVC_DMI_Port.MSG_DRIVER_DATA,
                         EVC_Bytes.Byte_Array'(10, Character'Pos ('d'),
                                               Character'Pos ('e'))));
      Input (DMI, Frame (EVC_DMI_Port.MSG_DRIVER_ACTION,
                         (20, 0, 0, 0)));
      Step (1000);
      Check (Out_Last = 0 and then not EVC_Core.Isolation_Requested
             and then EVC_Core.Accepted (DMI) = Accepted
             and then EVC_Core.Language = EVC_Retained.No_Language,
             "isolation repeated: another action, a language, a malformed "
             & "isolation: nothing taken, nothing sent");
      --  a failure found in IS, then the request
      Kept_Mission (Img, Copy);
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_IS, EVC_Modes.L1);
      Cycle;
      EVC_Core.Enter_Failure;
      Take;
      Input (DMI, Isolate);
      Step (1000);
      Check (Told_Again,
             "isolation repeated: failed in IS, the request: the mode IS "
             & "told, nothing else, records" & Rec_Count'Image);
      EVC_Retained.Erase;
   end Scenario_Isolation_Repeated;

   --  4.6.2 (PDF page 48): IS is left to NP by [29] "NOT powered" only;
   --  4.4.3.1.3: no transition from IS. The user's decision of 2026-12-12:
   --  Isolation held over a reset with the power on by a mark of its own
   --  in the kept image, cleared by a power-off only. IS, the image, a
   --  reset: IS, no brake commanded, the mark kept in the power-up's
   --  image, the first cycle as a cycle in IS (no TIU command, the mode
   --  to the DMI, the record of the mode); SF isolated by the driver, the
   --  image, a reset: IS, not SF. Control: the power cut and back: NP
   --  then SB, the mark dropped
   procedure Scenario_Kept_Isolation is
      use type EVC_Retained.Copy_T;
      Img, Isolated : EVC_Retained.Image_T;
      Copy, Used    : EVC_Retained.Copy_T;
      K             : EVC_Retained.Kept_T;
      OK            : Boolean;
   begin
      Kept_Mission (Img, Copy);
      Input (DMI, Isolate);
      Cycle;
      Cycle;
      EVC_Core.Take_Retained (Isolated, Copy);
      EVC_Retained.Decode (Isolated, K, OK);
      Check (OK and then EVC_Core.Mode = EVC_Modes.M_IS and then Marked_IS (K),
             "kept isolation: the mark of IS in the image of IS");
      EVC_Retained.Erase;
      EVC_Core.Give_Retained (Isolated, Empty, Used);
      EVC_Core.Power_Up (EVC_Retained.Reset_With_Power);
      Take;
      EVC_Core.Take_Retained (Img, Copy);
      EVC_Retained.Decode (Img, K, OK);
      Check (Used /= EVC_Retained.None and then not EVC_Core.Failed
             and then EVC_Core.Mode = EVC_Modes.M_IS
             and then Count_Port (TIU) = 0
             and then OK and then Marked_IS (K),
             "kept isolation: a reset with the power on comes up in IS "
             & "(4.6.2), no brake commanded, the mark in the power-up's "
             & "image, mode " & EVC_Core.Mode'Image);
      Cycle;
      Check (EVC_Core.Mode = EVC_Modes.M_IS and then Count_Port (TIU) = 1
             and then TIU_Out = 0 and then DMI_Mode_Byte = 17
             and then JRU_Count (1) = 1,
             "kept isolation: the first cycle after the reset: no brake "
             & "command (4.4.3.1.1), IS to the DMI (4.4.3.1.2), the mode "
             & "recorded, mode records" & JRU_Count (1)'Image);
      --  the power cut and back
      Power_Up_From (Isolated, Empty, Used);
      Check (Used /= EVC_Retained.None and then not EVC_Core.Failed
             and then EVC_Core.Mode = EVC_Modes.M_NP,
             "kept isolation: after the power was off, NP (4.6.2 [29])");
      Cycle;
      EVC_Core.Take_Retained (Img, Copy);
      EVC_Retained.Decode (Img, K, OK);
      Check (EVC_Core.Mode = EVC_Modes.M_SB and then OK
             and then EVC_Retained."=" (K.Mark, EVC_Retained.No_Mark),
             "kept isolation: then SB, the mark dropped, mode "
             & EVC_Core.Mode'Image);
      --  SF, the driver's isolation, the image, a reset
      Kept_Mission (Img, Copy);
      EVC_Core.Enter_Failure;
      Take;
      Input (DMI, Isolate);
      Cycle;
      EVC_Core.Take_Retained (Img, Copy);
      EVC_Retained.Decode (Img, K, OK);
      Check (EVC_Core.Mode = EVC_Modes.M_IS and then OK and then Marked_IS (K),
             "kept isolation: isolated out of SF, the mark of IS in place "
             & "of SF's");
      EVC_Retained.Erase;
      EVC_Core.Give_Retained (Img, Empty, Used);
      EVC_Core.Power_Up (EVC_Retained.Reset_With_Power);
      Take;
      Check (not EVC_Core.Failed and then EVC_Core.Mode = EVC_Modes.M_IS
             and then Count_Port (TIU) = 0,
             "kept isolation: isolated out of SF, a reset: IS, not SF, mode "
             & EVC_Core.Mode'Image);
      EVC_Retained.Erase;
   end Scenario_Kept_Isolation;

   --  4.11.1.1, 4.11.1.3 (PDF page 89), 3.15.8.1.1; the user's decision
   --  of 2026-12-13: an image marked Isolation is read at a power-up as
   --  after a cold movement, whatever the way into Isolation (the image
   --  frozen at the last cycle before a failure while the train rolled
   --  to its stop, or an Isolation in which the train may have been
   --  moved). At the first odometer sample after the power-up, without a
   --  cold movement: the position, the level and the RBC contact left
   --  invalid, the table of priority of the trackside supported levels
   --  deleted. Cases: a failure at speed, then the driver's isolation;
   --  the driver's isolation from a running mode at speed. Controls: no
   --  failure, no isolation: all valid again; the mark of Isolation at a
   --  reset with the power on: IS, nothing revalidated; System Failure's
   --  mark after the power was off: nothing revalidated
   procedure Scenario_Kept_Isolation_Moved is
      use type EVC_Retained.Copy_T;
      Img        : EVC_Retained.Image_T;
      Copy, Used : EVC_Retained.Copy_T;

      --  Kept_Mission with the RBC contact and a table of priority
      --  (level 1, then level 0) live and valid, one cycle: every image
      --  taken after it holds them
      procedure Valid_Mission is
         K : EVC_Retained.Kept_T;
         T : EVC_Levels.Priority_Table_T;
      begin
         Kept_Mission (Img, Copy);
         EVC_Retained.Load (K);
         EVC_Radio.Restore_Contact (K.RBC);
         EVC_Radio.Revalidate_Contact;
         T.Count := 2;
         T.List (1).Level := EVC_Modes.L1;
         T.List (2).Level := EVC_Modes.L0;
         EVC_Levels.Restore (EVC_Modes.L1, T);
         EVC_Levels.Revalidate;
         Cycle;
         EVC_Retained.Load (K);
         Check (K.Position_Valid and then K.Level_Valid
                and then K.RBC.Valid and then K.Table.Count = 2,
                "kept isolation moved: the mission's image holds the "
                & "position, the level, the table and the contact valid");
      end Valid_Mission;

      --  The image taken, the store erased, the power-up of Kind, the
      --  first odometer sample without a cold movement
      procedure First_Sample
        (Kind : EVC_Retained.Start_T := EVC_Retained.Power_Was_Off) is
      begin
         EVC_Core.Take_Retained (Img, Copy);
         EVC_Retained.Erase;
         EVC_Core.Give_Retained (Img, Empty, Used);
         EVC_Core.Power_Up (Kind);
         Take;
         Input (Odometer, No_Cold);
         Cycle;
      end First_Sample;

      function All_Invalid return Boolean is
        (Used /= EVC_Retained.None and then Kept_Invalid
         and then EVC_Levels.Table.Count = 0);

      function All_Valid return Boolean is
        (Used /= EVC_Retained.None and then Pos.Status = Pos.Valid
         and then EVC_Core.Level_Status = EVC_Modes.Valid
         and then EVC_Radio.Contact.Valid
         and then EVC_Levels.Table.Count = 2);
   begin
      --  a failure at speed, the train rolling 400 m to its stop, the
      --  driver's isolation, a cycle, the power cut
      Valid_Mission;
      EVC_Core.Enter_Failure;
      Run_To (60_000);
      Input (DMI, Isolate);
      Cycle;
      Check (EVC_Core.Mode = EVC_Modes.M_IS and then EVC_Core.Failed,
             "kept isolation moved: failed, then isolated");
      First_Sample;
      Check (All_Invalid and then EVC_Core.Mode = EVC_Modes.M_SB,
             "kept isolation moved: isolated out of SF, the power cut, no "
             & "cold movement: the position, the level and the contact "
             & "left invalid, the table deleted (4.11.1.3), position "
             & Pos.Status'Image & ", level "
             & EVC_Core.Level_Status'Image);
      --  the driver's isolation at speed from a running mode
      Valid_Mission;
      Run_To (40_000);
      Input (DMI, Isolate);
      Cycle;
      Run_To (60_000);
      Check (EVC_Core.Mode = EVC_Modes.M_IS and then not EVC_Core.Failed,
             "kept isolation moved: isolated at speed");
      First_Sample;
      Check (All_Invalid,
             "kept isolation moved: isolated from a running mode, the "
             & "power cut, no cold movement: left invalid, the table "
             & "deleted (4.11.1.3), position " & Pos.Status'Image
             & ", level " & EVC_Core.Level_Status'Image);
      --  control: no failure, no isolation: valid again (4.11.1.1)
      Valid_Mission;
      First_Sample;
      Check (All_Valid,
             "kept isolation moved: control, no mark, no cold movement: "
             & "the position, the level, the table and the contact valid "
             & "again (4.11.1.1), position " & Pos.Status'Image);
      --  control: the mark of Isolation at a reset with the power on
      Valid_Mission;
      Input (DMI, Isolate);
      Cycle;
      First_Sample (EVC_Retained.Reset_With_Power);
      Check (EVC_Core.Mode = EVC_Modes.M_IS and then not EVC_Core.Failed
             and then All_Invalid,
             "kept isolation moved: control, the mark of Isolation at a "
             & "reset: IS, nothing revalidated, mode "
             & EVC_Core.Mode'Image);
      --  control: System Failure's mark after the power was off
      Valid_Mission;
      EVC_Core.Enter_Failure;
      Run_To (60_000);
      First_Sample;
      Check (All_Invalid and then not EVC_Core.Failed,
             "kept isolation moved: control, System Failure's mark, the "
             & "power cut: nothing revalidated (4.11.1.3)");
      EVC_Retained.Erase;
   end Scenario_Kept_Isolation_Moved;

   --  4.4.20.1.10: a safety critical fault in Passive Shunting is
   --  memorised, PS goes on, the fault handled when PS is left; the
   --  user's decision of 2026-12-13: an image kept with the fault
   --  memorised is read after a power cut as after a cold movement, as
   --  one marked System Failure is (4.11.1.3), and the fault is not kept.
   --  PS with the position, the level, the table and the RBC contact
   --  valid, the fault, ten cycles, the image, the power cut, the
   --  power-up, the first odometer sample without a cold movement: all
   --  left invalid, the table deleted, no fault memorised. Controls: PS
   --  without a fault over the same power cut: all valid again
   --  (4.11.1.1); the fault handled when PS is left by opening a desk:
   --  System Failure in that cycle; PS left to SL by [14], the fault kept
   --  (the user's decision of 2026-12-13), handled when SL is left. SL
   --  and NL (4.4.6.1.6, 4.4.15.1.5) the same over the power cut.
   --  Decision (the restrictive side, confirmed by the user on
   --  2026-12-13): a reset with the power on in any of the
   --  three with the fault memorised leaves the mode, the fault handled:
   --  SF, its mark set; control: the reset in PS without a fault, SB
   procedure Scenario_Kept_PS_Fault is
      type Mode_List is array (Positive range <>) of EVC_Modes.Mode_T;
      use type EVC_Retained.Copy_T;
      use type EVC_Retained.Mark_T;
      Img        : EVC_Retained.Image_T;
      Copy, Used : EVC_Retained.Copy_T;

      procedure Signal (S : TIU_Signal_T; On : Boolean) is
      begin
         Input (TIU, (Byte (TIU_Signal_T'Pos (S) + 1), Boolean'Pos (On)));
      end Signal;

      --  Kept_Mission with the RBC contact and a table of priority
      --  (level 1, then level 0) valid, then M held by the train
      --  interface (PS: no desk open, 4.6.3 [22], [23]; SL: no desk open,
      --  sleeping requested; NL: non leading permitted), ten cycles;
      --  Fault: the fault memorised after the first
      procedure PS_Mission (Fault : Boolean;
                            M     : EVC_Modes.Mode_T := EVC_Modes.M_PS) is
         K : EVC_Retained.Kept_T;
         T : EVC_Levels.Priority_Table_T;
      begin
         Kept_Mission (Img, Copy);
         EVC_Retained.Load (K);
         EVC_Radio.Restore_Contact (K.RBC);
         EVC_Radio.Revalidate_Contact;
         T.Count := 2;
         T.List (1).Level := EVC_Modes.L1;
         T.List (2).Level := EVC_Modes.L0;
         EVC_Levels.Restore (EVC_Modes.L1, T);
         EVC_Levels.Revalidate;
         EVC_Core.Set_Mode_For_Test (M, EVC_Modes.L1);
         Signal (Cab_A_Active, M = EVC_Modes.M_NL);
         Signal (Sleeping_Requested, M = EVC_Modes.M_SL);
         Signal (Non_Leading_Permitted, M = EVC_Modes.M_NL);
         Cycle;
         if Fault then
            EVC_Core.Enter_Failure;
         end if;
         for I in 1 .. 10 loop
            Cycle;
         end loop;
         EVC_Retained.Load (K);
         Check (EVC_Core.Mode = M and then not EVC_Core.Failed
                and then EVC_Core.Fault_Memorised = Fault
                and then K.Position_Valid and then K.Level_Valid
                and then K.RBC.Valid and then K.Table.Count = 2
                and then (K.Mark /= EVC_Retained.No_Mark) = Fault,
                "kept PS fault: " & M'Image & ", the image with the "
                & "position, the level, the table and the contact valid, "
                & "the mark " & K.Mark'Image & ", mode "
                & EVC_Core.Mode'Image);
      end PS_Mission;

      --  The image taken, the store erased, the power-up of Kind, the
      --  first odometer sample without a cold movement
      procedure First_Sample
        (Kind : EVC_Retained.Start_T := EVC_Retained.Power_Was_Off) is
      begin
         EVC_Core.Take_Retained (Img, Copy);
         EVC_Retained.Erase;
         EVC_Core.Give_Retained (Img, Empty, Used);
         EVC_Core.Power_Up (Kind);
         Take;
         Input (Odometer, No_Cold);
         Cycle;
      end First_Sample;
   begin
      PS_Mission (Fault => True);
      First_Sample;
      Check (Used /= EVC_Retained.None and then Kept_Invalid
             and then EVC_Levels.Table.Count = 0
             and then not EVC_Core.Fault_Memorised
             and then not EVC_Core.Failed,
             "kept PS fault: the fault memorised in PS, the power cut, no "
             & "cold movement: the position, the level and the contact left "
             & "invalid, the table deleted (4.11.1.3), the fault not kept; "
             & "position " & Pos.Status'Image & ", level "
             & EVC_Core.Level_Status'Image);
      --  control: PS without a fault
      PS_Mission (Fault => False);
      First_Sample;
      Check (Used /= EVC_Retained.None and then Pos.Status = Pos.Valid
             and then EVC_Core.Level_Status = EVC_Modes.Valid
             and then EVC_Radio.Contact.Valid
             and then EVC_Levels.Table.Count = 2,
             "kept PS fault: control, PS without a fault, the power cut, no "
             & "cold movement: all valid again (4.11.1.1), position "
             & Pos.Status'Image);
      --  control: the fault handled when PS is left, no power cut
      PS_Mission (Fault => True);
      Input (TIU, (Byte (TIU_Signal_T'Pos (Cab_A_Active) + 1), 1));
      Cycle;
      Check (EVC_Core.Failed and then EVC_Core.Mode = EVC_Modes.M_SF
             and then EVC_Retained.Failure_Marked,
             "kept PS fault: control, a desk opened: PS left, the fault "
             & "handled, SF and its mark (4.4.20.1.10), mode "
             & EVC_Core.Mode'Image);
      --  the user's decision of 2026-12-13: a fault memorised in PS stays
      --  memorised when the mode changes to Sleeping by [14] (4.6.2 has
      --  no cell from SL to SF), the kept image's mark still the fault's;
      --  handled when Sleeping is left to a mode that does not keep it
      PS_Mission (Fault => True);
      Signal (Sleeping_Requested, True);
      Cycle;
      declare
         K : EVC_Retained.Kept_T;
      begin
         EVC_Retained.Load (K);
         Check (EVC_Core.Mode = EVC_Modes.M_SL
                and then EVC_Core.Fault_Memorised
                and then not EVC_Core.Failed
                and then K.Mark = EVC_Retained.Fault_Mark,
                "kept PS fault: PS left to SL by [14], the fault still "
                & "memorised, the mark " & K.Mark'Image
                & " (4.4.20.1.10, 4.4.6.1.6), mode " & EVC_Core.Mode'Image);
      end;
      Signal (Sleeping_Requested, False);
      Cycle;
      Check (EVC_Core.Failed and then EVC_Core.Mode = EVC_Modes.M_SF
             and then EVC_Retained.Failure_Marked,
             "kept PS fault: SL left to a mode that does not keep the "
             & "fault: handled, SF and its mark (4.4.6.1.6), mode "
             & EVC_Core.Mode'Image);
      --  SL and NL memorise the fault as PS does (4.4.6.1.6, 4.4.15.1.5)
      for M of Mode_List'(EVC_Modes.M_SL, EVC_Modes.M_NL) loop
         PS_Mission (Fault => True, M => M);
         First_Sample;
         Check (Used /= EVC_Retained.None and then Kept_Invalid
                and then EVC_Levels.Table.Count = 0
                and then not EVC_Core.Fault_Memorised
                and then not EVC_Core.Failed,
                "kept PS fault: the fault memorised in " & M'Image
                & ", the power cut, no cold movement: all left invalid, "
                & "the table deleted (4.11.1.3), the fault not kept; "
                & "position " & Pos.Status'Image);
      end loop;
      --  a reset with the power on leaves the mode that kept the fault:
      --  handled, System Failure held as SF is (the restrictive side)
      for M of Mode_List'(EVC_Modes.M_PS, EVC_Modes.M_SL, EVC_Modes.M_NL)
      loop
         PS_Mission (Fault => True, M => M);
         First_Sample (EVC_Retained.Reset_With_Power);
         Check (EVC_Core.Failed and then EVC_Core.Mode = EVC_Modes.M_SF
                and then EVC_Retained.Failure_Marked
                and then not EVC_Core.Fault_Memorised,
                "kept PS fault: the fault memorised in " & M'Image
                & ", a reset with the power on: SF, its mark set "
                & "(4.4.20.1.10, 4.4.5.1.1), mode " & EVC_Core.Mode'Image);
      end loop;
      --  control: a reset with the power on in PS without a fault: NP,
      --  then SB at the first cycle, nothing revalidated
      PS_Mission (Fault => False);
      First_Sample (EVC_Retained.Reset_With_Power);
      Check (Kept_Invalid and then EVC_Levels.Table.Count = 0
             and then not EVC_Core.Failed
             and then EVC_Core.Mode = EVC_Modes.M_SB,
             "kept PS fault: control, a reset in PS without a fault: SB, "
             & "nothing revalidated, mode " & EVC_Core.Mode'Image);
      EVC_Retained.Erase;
   end Scenario_Kept_PS_Fault;


   --  3.6.3.1.3.1: a group read in SH with the train moving against its
   --  orientation (cab A, the train backing over the group 10 at 100 m)
   --  is taken in its crossing direction, towards falling track
   --  positions, the distances of its information in that sense; the
   --  train's orientation unchanged. The same reading in FS is taken in
   --  the train's orientation (3.6.3.1.3)
   procedure Scenario_Crossing_Direction is
      Got   : Pos.Taken_T;
      Found : Boolean;

      procedure Back_Over (Mode : EVC_Modes.Mode_T) is
      begin
         Start_Track;
         Add_Group (Group (10, 100));
         Run_To (15_000);
         Stand;
         EVC_Core.Set_Mode_For_Test (Mode, EVC_Modes.L1);
         Found := False;
         for I in 1 .. 12 loop
            Step (-1_000);
            if not Found and then Pos.Taken_Count > 0 then
               Got := Pos.Taken (1);
               Found := True;
            end if;
         end loop;
      end Back_Over;
   begin
      Back_Over (EVC_Modes.M_SH);
      Check (EVC_Core.Mode = EVC_Modes.M_SH
             and then Found and then Got.Group.Id.NID_BG = 10
             and then Got.T = EVC_Distances.Minus
             and then Got.S = EVC_Distances.Minus
             and then Pos.Orientation = EVC_Distances.Plus,
             "crossing direction: a group read in SH backing against the "
             & "orientation taken in its crossing direction (3.6.3.1.3.1)");
      Back_Over (EVC_Modes.M_FS);
      Check (Found and then Got.Group.Id.NID_BG = 10
             and then Got.T = EVC_Distances.Plus
             and then Got.S = EVC_Distances.Plus
             and then Pos.Orientation = EVC_Distances.Plus,
             "crossing direction: the same reading in FS taken in the "
             & "train's orientation (3.6.3.1.3)");
   end Scenario_Crossing_Direction;

   --  3.6.2.2.2.3: in SR in level 2 with the train position unknown
   --  (no group passed), the position reported with NID_LRBG "unknown"
   --  (16#FFFFFF#: NID_C 1023 and NID_BG 16383, 7.5.1.90); the RBC's SR
   --  authorisation (message 2) with NID_LRBG "unknown" is accepted: its
   --  SR distance given
   procedure Scenario_LRBG_Unknown_Accepted is
      W : Writer_T;
      V : ETCS_Message.Value_Array := (others => 0);
      R : R0.Packet_T;
   begin
      Start_X;
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SR, EVC_Modes.L2);
      EVC_Test_Authority.Establish_Session;
      Stand_X (200);
      R := Pos.Position_Report (EVC_Modes.M_SR, EVC_Modes.L2);
      Check (Pos.Status = Pos.Unknown and then not Pos.LRBG.Valid
             and then R.NID_C = 1023 and then R.NID_BG = 16383,
             "LRBG unknown: the position unknown, the LRBG reported "
             & "unknown, NID_LRBG 16777215 (3.6.2.2.2.1, 7.5.1.90)");
      V (3) := Interfaces.Unsigned_64
        (EVC_Radio.T_Train_At (Interfaces.Unsigned_64 (EVC_Core.Time_Ms)));
      V (5) := 1023;
      V (6) := 16383;
      V (7) := 1;
      V (8) := 250;
      Start_Message (W, ETCS_Message_Catalogue.Track_M2, V);
      Give_Radio_Message (1, Message_Bytes (W));
      Stand_X (200);
      Check (EVC_Radio_Authority.RBC_SR_Given
             and then EVC_Radio_Authority.RBC_SR_Distance.Active,
             "LRBG unknown: the RBC's message with NID_LRBG unknown "
             & "accepted, its SR distance given (3.6.2.2.2.3)");
   end Scenario_LRBG_Unknown_Accepted;

   --  A.3.4.1.3 [1], situation b) of A.3.4.1.2: the group at 100 m
   --  announces the groups at 300 and 700 m, gives an MA to 800 m, a
   --  list of balise groups for the SH area and a reversing area from
   --  600 to 700 m; the border of an RBC transition order is set at
   --  650 m (an order is stored in level 2 only: its border is its
   --  location); the group at 300 m shortens the MA to 500 m. Beyond the
   --  new SvL: the link to the group at 700 m, the reversing area and the
   --  order deleted, the link to the group at 300 m kept; the SH list
   --  deleted as a whole (D without a location; not in SH, [9])
   procedure Scenario_Stored_Cells is
      W    : Writer_T;
      OK   : Boolean;
      P49  : ETCS_Track_Packets.P49.Packet_T;
      P138 : ETCS_Track_Packets.P138.Packet_T;
   begin
      Start_X;
      Add_Group (With_Links (Group (10, 100),
                             Link_To ((200, 400), (20, 30))));
      Add_Group (Group (20, 300));
      Carry (1, 0, SSP ((1 => (0, 100, False))));
      Carry (1, 0, Grad ((1 => (0, 0))));
      Carry (1, 1, MA_Of ((300, 400)));
      Carry (2, 1, MA_Of ((1 => 200)));
      P49.Q_DIR := 2;
      P49.N_ITER := 1;
      P49.Q_NEWCOUNTRY_List (1).NID_BG := 20;
      ETCS_Track_Packets.P49.Encode (P49, W, OK);
      Check (OK, "stored cells: packet 49 encoded");
      P138.Q_DIR := 2;
      P138.Q_SCALE := 1;
      P138.D_STARTREVERSE := 500;
      P138.L_REVERSEAREA := 100;
      ETCS_Track_Packets.P138.Encode (P138, W, OK);
      Check (OK, "stored cells: packet 138 encoded");
      Carry_Writer (1, 0, W);
      Run_X (15_000);
      Check (EVC_Stored_Information.Current.MA.EOA = 80_000,
             "stored cells: the MA to 800 m");
      Check (Pos.Linking.Count = 2, "stored cells: two links");
      Check (EVC_Procedures.SH_List_Stored, "stored cells: the SH list");
      Check (EVC_Procedures.Reversing_Area_Known,
             "stored cells: the reversing area stored");
      Pos.Set_Border (Pos.LRBG.Id, 55_000, OK);
      Check (OK and then Pos.Border_Beyond (0),
             "stored cells: the border of an RBC transition order at 650 m");
      Run_X (31_000);
      Check (EVC_Stored_Information.Current.MA.EOA = 50_000,
             "stored cells: the MA shortened to 500 m");
      Check (Pos.Linking.Count = 1
             and then not EVC_Linking.Checked (Pos.Linking),
             "stored cells: the link to the group at 700 m, beyond the new "
             & "SvL at 500 m, deleted, the one at 300 m kept (A.3.4.1.3 "
             & "[1])");
      Check (not EVC_Procedures.SH_List_Stored,
             "stored cells: the list of balise groups for the SH area "
             & "deleted (A.3.4.1.3, not in SH [9])");
      Check (not EVC_Procedures.Reversing_Area_Known,
             "stored cells: the reversing area from 600 m deleted "
             & "(A.3.4.1.3 [1])");
      Check (not Pos.Border_Beyond (0),
             "stored cells: the RBC transition order with its border at "
             & "650 m deleted (A.3.4.1.3 [1])");
   end Scenario_Stored_Cells;

   --  3.16.2.3.1.1: level 2, group 10 the LRBG, the radio linking of
   --  group 12 at 600 m (accuracy 10 m), no group there; the train runs
   --  to 700 m, then 1 m a cycle (100 ms) until the missed group is found
   --  (Found_At, the train's position then) or 800 m. When Replace_At is
   --  not 0, the radio linking of group 14 at 605 m from group 10 comes
   --  in the cycle the train reaches it, and the train runs 10 m in the
   --  next cycle
   procedure Missed_By_Radio (Replace_At : Integer_64;
                              Found_At   : out Integer_64) is
   begin
      EVC_Test_Authority.Start_L2_Announced;
      Run_X (45_000);
      Give_Radio_Message (1, M24_With_5 (10, 12, 600));
      Stand_X (200);
      Run_X (70_000);
      Found_At := 0;
      while Found_At = 0 and then Train_Cm < 80_000 loop
         if Replace_At /= 0 and then Train_Cm + 100 = Replace_At then
            Give_Radio_Message (1, M24_With_5 (10, 14, 605));
         end if;
         Step_X (if Train_Cm = Replace_At then 1_000 else 100);
         if Pos.Missed_Group_Found then
            Found_At := Train_Cm;
         end if;
      end loop;
   end Missed_By_Radio;

   procedure Scenario_Linking_Wait_Replaced is
      X, X_Replaced : Integer_64;
   begin
      Missed_By_Radio (0, X);
      Check (X > 70_000 and then Pos.Linking.Links (1).Id.NID_BG = 12,
             "linking wait: group 12 missed, found 100 ms after the min "
             & "safe antenna passed its window's end plus 1.3 m "
             & "(3.16.2.3.1.1 a), got" & X'Image);
      --  the new linking comes in the cycle the wait for group 12 starts
      --  (X - 1 m); the window of group 14 ends 5 m further, not reached
      --  then (3.4.4.4.5.1), its end plus 1.3 m passed in the next cycle
      Missed_By_Radio (X - 100, X_Replaced);
      Check (Pos.Linking.Links (1).Id.NID_BG = 14,
             "linking wait: the new linking replaces the old, group 14 "
             & "the expected group (3.4.4.4.5.1)");
      --  the window of group 12, passed when the linking came, keeps its
      --  reaction, due 100 ms after its wait began (the decision of
      --  B7794): in the next cycle
      Check (X_Replaced = X + 900,
             "linking wait: group 12 missed 100 ms after its wait began, "
             & "its window kept across the new linking (3.16.2.3.1.1 a), "
             & "got" & X_Replaced'Image & " for" & X'Image);
      Step_X (100);
      Check (Pos.Missed_Group_Found and then Train_Cm = X + 1_000,
             "linking wait: group 14 missed, found 100 ms after the min "
             & "safe antenna passed its own window's end plus 1.3 m, not "
             & "in that cycle by the wait started for group 12 "
             & "(3.16.2.3.1.1 a), at" & Train_Cm'Image & " for"
             & X'Image);
   end Scenario_Linking_Wait_Replaced;

   --  Level 2, group 10 the LRBG, the radio linking of group 12 at 600 m
   --  (accuracy 10 m, the service brake its reaction), no group there;
   --  the train runs to 700 m, then 1 m a cycle (100 ms) to 800 m. When
   --  Replace_At is not 0, the radio linking of the group Id at D_Link
   --  metres from group 10 (the same accuracy and reaction) comes in the
   --  cycle the train reaches Replace_At. Reacted_At is the train's
   --  position in the first cycle that requested a linking reaction (0
   --  if none), Kind that reaction
   procedure Reaction_By_Radio
     (Replace_At : Integer_64;
      Id, D_Link : Natural;
      Reacted_At : out Integer_64;
      Kind       : out ETCS_Variables.Q_LINKREACTION_T) is
   begin
      EVC_Test_Authority.Start_L2_Announced;
      Run_X (45_000);
      Give_Radio_Message (1, M24_With_5 (10, 12, 600, Reaction => 1));
      Stand_X (200);
      Run_X (70_000);
      Reacted_At := 0;
      Kind := 2;
      while Reacted_At = 0 and then Train_Cm < 80_000 loop
         if Replace_At /= 0 and then Train_Cm + 100 = Replace_At then
            Give_Radio_Message (1, M24_With_5 (10, Id, D_Link,
                                               Reaction => 1));
         end if;
         Step_X (100);
         if Pos.Linking_Reaction_Requested then
            Reacted_At := Train_Cm;
            Kind := Pos.Reaction;
         end if;
      end loop;
   end Reaction_By_Radio;

   --  3.4.4.4.5.1, 3.7.3.1 m): a radio linking that replaces the stored
   --  one before the end of the window of its expected group 12 is
   --  reached: received again with group 12, the window stays the
   --  expected one and its reaction comes after the wait of 3.16.2.3.1.1;
   --  without group 12, the first window of the new linking is expected
   --  and group 12 brings no reaction
   procedure Scenario_Linking_Replaced_Before_End is
      X, X_Kept, X_Gone : Integer_64;
      K, K_Kept, K_Gone : ETCS_Variables.Q_LINKREACTION_T;
   begin
      Reaction_By_Radio (0, 0, 0, X, K);
      Check (X > 70_000 and then K = 1,
             "linking replaced before the end: group 12 not detected, its "
             & "service brake requested once its wait is over "
             & "(3.16.2.3.1 b), 3.16.2.3.1.1 a), got" & X'Image & K'Image);
      --  10 m before that cycle the min safe antenna is still about 8 m
      --  in rear of the window's end (last possible location 610 m)
      Reaction_By_Radio (X - 1_000, 12, 600, X_Kept, K_Kept);
      Check (X_Kept = X and then K_Kept = 1,
             "linking replaced before the end: the linking of group 12 "
             & "received again before its window's end is reached, group "
             & "12 still the expected group (3.4.4.4.5.1), its reaction "
             & "after the same wait (3.16.2.3.1 b), 3.16.2.3.1.1 a), got"
             & X_Kept'Image & K_Kept'Image & " for" & X'Image);
      Reaction_By_Radio (X - 1_000, 14, 700, X_Gone, K_Gone);
      Check (X_Gone = 0 and then Pos.Linking.Links (1).Id.NID_BG = 14,
             "linking replaced before the end: a linking without group 12 "
             & "replaces the stored one before its window's end, group 14 "
             & "the expected group (3.7.3.1 m), 3.4.4.4.5.1), no reaction "
             & "for group 12, got" & X_Gone'Image & K_Gone'Image);
   end Scenario_Linking_Replaced_Before_End;

   --  3.16.2.3.1 b), 3.16.2.3.1.1, 3.4.4.4.5.1: a linking taken while
   --  the window of the expected group waits for its reaction (its end
   --  plus 1.3 m passed, the 100 ms not over), or between its end and
   --  its end plus 1.3 m: the window's reaction kept (the decision of
   --  B7794), at the place it comes with no new linking, once, the
   --  windows of the new linking supervised after it
   procedure Scenario_Linking_Replaced_During_Wait is
      X, X1, X2, X3, L0, L1, L2, L3, L4 : Integer_64;
      K, K1, K2, K3, KL0, KL1, KL2, KL3, KL4 :
        ETCS_Variables.Q_LINKREACTION_T;
      Next_X : Integer_64;
      More   : Natural;

      --  The train runs on 1 m a cycle up to Limit_Cm: More the cycles
      --  that requested a linking reaction, Next_X the first of them
      procedure Run_On (Limit_Cm : Integer_64) is
      begin
         More := 0;
         Next_X := 0;
         while Train_Cm < Limit_Cm loop
            Step_X (100);
            if Pos.Linking_Reaction_Requested then
               More := More + 1;
               if Next_X = 0 then
                  Next_X := Train_Cm;
               end if;
            end if;
         end loop;
      end Run_On;

      --  Level 1 FS: group 10 at 100 m links group 15 at 600 m and
      --  group 20 at 1000 m (accuracy 10 m, the service brake), no group
      --  15 on the track; Ev 1: the message 37 of an RIU, naming group 20
      --  and linking group 40 600 m after it, comes in the cycle the
      --  train reaches At_X; Ev 2: group 10 links 15, then 14 at At_X,
      --  read there, whose packet 5 links group 20; Ev 3: group 15 on the
      --  track at At_X, read late; Ev 4: the same, the message 37 of Ev 1
      --  in the cycle the train reaches At_X - 1 m
      procedure L1_Run (Ev : Natural; At_X : Integer_64;
                        Reacted_At : out Integer_64;
                        Kind : out ETCS_Variables.Q_LINKREACTION_T)
      is
         M : constant Natural := Natural (At_X / 100);
         function M37 return Byte_Array is
            W  : Writer_T;
            V  : ETCS_Message.Value_Array := (others => 0);
            OK : Boolean;
            P  : ETCS_Track_Packets.P136.Packet_T;
         begin
            V (3) := Interfaces.Unsigned_64
              (EVC_Radio.T_Train_At
                 (Interfaces.Unsigned_64 (EVC_Core.Time_Ms)));
            V (5) := 123;
            V (6) := 10;
            Start_Message (W, ETCS_Message_Catalogue.Track_M37, V);
            P.Q_DIR := 2;
            P.NID_BG := 20;
            ETCS_Track_Packets.P136.Encode (P, W, OK);
            T12.Encode (MA_Of ((300, 600)), W, OK);
            Put (W, Link_To ((1 => 600), (1 => 40), Locacc => 10,
                             Reaction => 1));
            Check (OK, "linking during the wait: message 37 encoded");
            return Message_Bytes (W);
         end M37;
      begin
         Start_X;
         if Ev = 2 then
            Add_Group (With_Links (Group (10, 100),
                                   Link_To ((500, M - 600, 1000 - M),
                                            (15, 14, 20), Locacc => 10,
                                            Reaction => 1)));
            Add_Group (With_Links (Group (14, Integer_64 (M)),
                                   Link_To ((1 => 1000 - M), (1 => 20),
                                            Locacc => 10, Reaction => 1)));
         else
            Add_Group (With_Links (Group (10, 100),
                                   Link_To ((500, 400), (15, 20),
                                            Locacc => 10, Reaction => 1)));
         end if;
         if Ev >= 3 then
            Add_Group (Group (15, Integer_64 (M)));
         end if;
         Add_Group (Group (20, 1000));
         Carry (1, 0, SSP ((1 => (0, 100, False))));
         Carry (1, 0, Grad ((1 => (0, 0))));
         Carry (1, 1, MA_Of ((400, 500)));
         Run_X (15_000);
         EVC_Radio.Set_Peer (1, (NID_C => 123, NID_RBC => 77), 0,
                             ETCS_Catalogue.RIU);
         EVC_Radio.Set_State (1, EVC_Radio.Established);
         EVC_Radio.Set_Version (1, 48);
         Run_X (60_000);
         Reacted_At := 0;
         Kind := 2;
         while Reacted_At = 0 and then Train_Cm < 80_000 loop
            if (Ev = 1 and then Train_Cm + 100 = At_X)
              or else (Ev = 4 and then Train_Cm + 200 = At_X)
            then
               Give_Radio_Message (1, M37);
            end if;
            Step_X (100);
            if Pos.Linking_Reaction_Requested then
               Reacted_At := Train_Cm;
               Kind := Pos.Reaction;
            end if;
         end loop;
      end L1_Run;
   begin
      Reaction_By_Radio (0, 0, 0, X, K);
      --  in the cycle the wait starts (X - 1 m), group 12 again: its
      --  entry in the new linking is passed (3.4.4.4.5.1), the old
      --  window's reaction the one due, once
      Reaction_By_Radio (X - 100, 12, 600, X1, K1);
      Check (X1 = X and then K1 = 1,
             "linking during the wait: the radio linking of group 12 "
             & "received again in the cycle its wait starts, its reaction "
             & "where it comes with no new linking (3.16.2.3.1 b), "
             & "3.16.2.3.1.1 a)), got" & X1'Image & K1'Image & " for"
             & X'Image & ", expected" & Pos.Linking.Expected'Image);
      Check (Pos.Linking.Expected > Pos.Linking.Count,
             "linking during the wait: the new linking's entry of group "
             & "12 passed (3.4.4.4.5.1), expected"
             & Pos.Linking.Expected'Image & " of" & Pos.Linking.Count'Image);
      Run_On (90_000);
      Check (More = 0,
             "linking during the wait: the reaction of group 12 once, got"
             & More'Image & " more from" & Next_X'Image);
      --  the same cycle, a linking without group 12: its reaction, then
      --  the window of group 14 supervised
      Reaction_By_Radio (X - 100, 14, 700, X2, K2);
      Check (X2 = X and then K2 = 1,
             "linking during the wait: a radio linking without group 12 "
             & "in the cycle its wait starts, its reaction, got" & X2'Image
             & K2'Image);
      Run_On (95_000);
      Check (More = 1 and then Next_X > X2 + 10_000,
             "linking during the wait: the window of group 14 of the new "
             & "linking supervised after the reaction of group 12 "
             & "(3.4.4.4.5.1, 3.16.2.3.1 b)), got" & More'Image
             & Next_X'Image);
      --  a cycle earlier: the window's end passed, not yet plus 1.3 m
      Reaction_By_Radio (X - 200, 12, 600, X3, K3);
      Check (X3 = X and then K3 = 1,
             "linking during the wait: the radio linking of group 12 "
             & "received again between its window's end and the end plus "
             & "1.3 m, its reaction where it comes with no new linking, got"
             & X3'Image & K3'Image);

      L1_Run (0, 0, L0, KL0);
      Check (L0 /= 0 and then KL0 = 1,
             "linking during the wait: level 1, group 15 not detected, its "
             & "service brake, got" & L0'Image & KL0'Image);
      L1_Run (1, L0 - 100, L1, KL1);
      Check (L1 = L0 and then KL1 = 1,
             "linking during the wait: level 1, the infill linking of an "
             & "RIU spliced from group 20 on, group 15 kept in the linking, "
             & "in the cycle its wait starts, its reaction (3.7.3.1 n)), "
             & "got" & L1'Image & KL1'Image & " for" & L0'Image
             & ", links" & Pos.Linking.Count'Image & " expected"
             & Pos.Linking.Expected'Image);
      L1_Run (2, L0 - 100, L2, KL2);
      Check (L2 /= 0 and then KL2 = 1,
             "linking during the wait: level 1, the next linked group read "
             & "where the wait of group 15 starts, its packet 5 taken, the "
             & "reaction of group 15, got" & L2'Image & KL2'Image
             & ", LRBG" & Pos.LRBG.Id.NID_BG'Image);
      --  group 15 read after its window's end (3.16.2.3.1 a), b)): the
      --  reaction as with no new linking when the infill linking came
      --  between the window's end and the reading
      L1_Run (3, L0 - 100, L3, KL3);
      L1_Run (4, L0 - 100, L4, KL4);
      Check (L3 /= 0 and then L4 = L3 and then KL4 = KL3,
             "linking during the wait: level 1, group 15 read late after "
             & "the infill linking, its reaction as with none, got"
             & L4'Image & KL4'Image & " for" & L3'Image & KL3'Image);
      EVC_Core.Initialise;
   end Scenario_Linking_Replaced_During_Wait;

   --  Level 2 in FS, the session established, the RBC's MA: the group 10
   --  at 100 m announces level 1 at Order_At metres with its level 1 MA,
   --  gradient and SSP and, when Id is not 0, links the group Id at
   --  D_Link metres (accuracy 10 m, the service brake), kept in the
   --  transition buffer (4.8.3 [1]); the radio linking of group 12 at
   --  600 m from group 10 (the same accuracy and reaction), no group 12
   --  on the track. The train runs to 600 m, then 1 m a cycle to 850 m.
   --  Switched_At is the train's position in the cycle of the transition
   --  to level 1, Reacted_At in the first cycle that requested a linking
   --  reaction (0 if none), Kind that reaction, More the cycles after it
   --  that requested one. L1_MA is the sections of the level 1 MA. When
   --  Second_MA is not empty, the linking of group 10 announces group 11
   --  at 200 m before the group Id, group 11 at 300 m carries a level 1
   --  MA of these sections (its gradient and SSP with it), kept in the
   --  transition buffer after group 10's set, and the RBC gives no
   --  linking
   procedure Released_In_Wait (Order_At    : Integer;
                               Id, D_Link  : Natural;
                               Switched_At : out Integer_64;
                               Reacted_At  : out Integer_64;
                               Kind        : out ETCS_Variables.Q_LINKREACTION_T;
                               More        : out Natural;
                               L1_MA       : Nat_List := (1500, 200);
                               Second_MA   : Nat_List := (1 .. 0 => 0)) is
   begin
      Start_X;
      EVC_Core.Set_Mode_For_Test (M_FS, L2);
      if Id = 0 then
         Add_Group (Group (10, 100));
      elsif Second_MA'Length > 0 then
         Add_Group (With_Links (Group (10, 100),
                                Link_To ((200, D_Link - 200), (11, Id),
                                         Locacc => 10, Reaction => 1)));
      else
         Add_Group (With_Links (Group (10, 100),
                                Link_To ((1 => D_Link), (1 => Id),
                                         Locacc => 10, Reaction => 1)));
      end if;
      Carry (1, 0, EVC_Test_Levels.Order
                     (ETCS_Variables.M_LEVELTR_Level_1, Order_At));
      Carry (1, 0, MA_Of (L1_MA));
      Carry (1, 1, Grad ((1 => (0, 0), 2 => (2500, End_Mark))));
      Carry (1, 1, SSP ((1 => (0, 100, False),
                         2 => (2500, End_Mark, False))));
      if Second_MA'Length > 0 then
         Add_Group (Group (11, 300));
         Carry (2, 0, MA_Of (Second_MA));
         Carry (2, 1, Grad ((1 => (0, 0), 2 => (2300, End_Mark))));
         Carry (2, 1, SSP ((1 => (0, 100, False),
                            2 => (2300, End_Mark, False))));
      end if;
      EVC_Test_Authority.Establish_Session;
      Run_X (15_000);
      Give_Radio_Message (1, EVC_Test_Authority.Radio_MA (10, (600, 400)));
      Stand_X (100);
      if Second_MA'Length = 0 then
         Give_Radio_Message (1, M24_With_5 (10, 12, 600, Reaction => 1));
      end if;
      Stand_X (100);
      Run_X (60_000);
      Switched_At := 0;
      Reacted_At := 0;
      Kind := 2;
      More := 0;
      while Train_Cm < 85_000 loop
         Step_X (100);
         if Switched_At = 0 and then EVC_Levels.Level = L1 then
            Switched_At := Train_Cm;
         end if;
         if Pos.Linking_Reaction_Requested then
            if Reacted_At = 0 then
               Reacted_At := Train_Cm;
               Kind := Pos.Reaction;
            else
               More := More + 1;
            end if;
         end if;
      end loop;
   end Released_In_Wait;

   --  3.16.2.3.1 b), 3.16.2.3.1.1, 4.8.3 [1], 4.8.5.5: the level 1
   --  linking of a group, kept in the transition buffer in level 2 and
   --  released at the transition to level 1 in the cycle the wait of the
   --  radio linking's passed window begins: the window's reaction kept
   --  (the decision of B7794), where it comes with no new linking, once
   procedure Scenario_Released_Linking_During_Wait is
      X, T, T0, X0, X1, X2 : Integer_64;
      K, K0, K1, K2 : ETCS_Variables.Q_LINKREACTION_T;
      M, M0, M1, M2 : Natural;
      At_Wait : Integer;
   begin
      --  no transition before 850 m: the reaction of group 12 at X
      Released_In_Wait (2000, 0, 0, T, X, K, M);
      Check (X > 70_000 and then K = 1 and then M = 0
               and then EVC_Levels.Level = L2,
             "released linking during the wait: level 2, group 12 not "
             & "detected, its service brake once, got" & X'Image & K'Image
             & M'Image);
      --  the order placed so that the transition comes at X - 1 m, the
      --  cycle the wait of group 12 begins
      Released_In_Wait (600, 0, 0, T, X0, K0, M0);
      At_Wait := 600 + Integer ((X - 100 - T) / 100);
      Released_In_Wait (At_Wait, 0, 0, T0, X0, K0, M0);
      Check (T0 = X - 100 and then X0 = X and then K0 = 1
               and then EVC_Core.Mode = M_FS,
             "released linking during the wait: the transition to level 1 "
             & "in the cycle the wait begins, no released linking: the "
             & "reaction of group 12 where it comes in level 2, got"
             & T0'Image & X0'Image & K0'Image & " for" & X'Image);
      --  the released linking names group 20 only: the reaction of
      --  group 12 kept
      Released_In_Wait (At_Wait, 20, 900, T, X1, K1, M1);
      Check (T = T0 and then X1 = X and then K1 = 1 and then M1 = 0,
             "released linking during the wait: the level 1 linking of "
             & "group 20 released at the transition in the cycle the wait "
             & "of group 12 begins, its reaction where it comes with no "
             & "new linking, once (3.16.2.3.1 b), 3.16.2.3.1.1, 4.8.5.5), "
             & "got" & X1'Image & K1'Image & M1'Image & " for" & X'Image
             & ", linking of" & Pos.Linking.Ref_Id.NID_BG'Image);
      --  the released linking names group 12 again: its entry passed
      --  (3.4.4.4.5.1), the reaction kept, once
      Released_In_Wait (At_Wait, 12, 600, T, X2, K2, M2);
      Check (T = T0 and then X2 = X and then K2 = 1 and then M2 = 0,
             "released linking during the wait: the level 1 linking of "
             & "group 12 released in the cycle its wait begins, its "
             & "reaction where it comes with no new linking, once, got"
             & X2'Image & K2'Image & M2'Image & " for" & X'Image);
      EVC_Core.Initialise;
   end Scenario_Released_Linking_During_Wait;

   --  Level 2, group 10 the LRBG, the radio linking of group 12 at 600 m
   --  (accuracy 10 m, the service brake, Orientation its
   --  Q_LINKORIENTATION); group 12 of two balises on the track, its
   --  location reference at Ref_Cm, its second balise 3 m further. The
   --  train runs to 700 m, then 1 m a cycle to 800 m. When Replace_At is
   --  not 0, the radio linking of group 14 at 700 m from group 10 (the
   --  same accuracy and reaction) comes in the cycle the train reaches
   --  Replace_At. Reacted_At is the train's position in the first cycle
   --  that requested a linking reaction (0 if none), Kind that reaction,
   --  LRBG the LRBG at 800 m. When Cut_At is not 0, the RBC's MA to
   --  1700 m from group 10 is given with the linking of group 12, group
   --  14 is linked at New_D metres, and an MA shortened to Cut_To metres
   --  comes in the cycle the train reaches Cut_At; Requests counts the
   --  cycles that requested a linking reaction. New_Id is the group the
   --  new linking announces in place of 14. Kept_12_Taken tells
   --  whether a message of group 12 was taken (EVC_Position.Taken)
   Kept_12_Taken : Boolean := False;
   procedure Read_In_Kept_Window
     (Ref_Cm      : Integer_64;
      Orientation : ETCS_Variables.Q_LINKORIENTATION_T;
      Replace_At  : Integer_64;
      Reacted_At  : out Integer_64;
      Kind        : out ETCS_Variables.Q_LINKREACTION_T;
      LRBG        : out Natural;
      Requests    : out Natural;
      New_D       : Natural := 700;
      Cut_At      : Integer_64 := 0;
      Cut_To      : Natural := 0;
      New_Id      : Natural := 14)
   is
      G : Group_Def := Group (12, 0);
   begin
      EVC_Test_Authority.Start_L2_Announced;
      G.At_Cm := Ref_Cm;
      Add_Group (G);
      Run_X (45_000);
      Give_Radio_Message (1, M24_With_5 (10, 12, 600, Reaction => 1,
                                         Orientation => Orientation));
      Stand_X (200);
      if Cut_At /= 0 then
         Give_Radio_Message (1, EVC_Test_Authority.Radio_MA (10, (1500, 200)));
         Stand_X (100);
      end if;
      Run_X (70_000);
      Reacted_At := 0;
      Kind := 2;
      Requests := 0;
      Kept_12_Taken := False;
      while Train_Cm < 80_000 loop
         if Replace_At /= 0 and then Train_Cm + 100 = Replace_At then
            Give_Radio_Message (1, M24_With_5 (10, New_Id, New_D,
                                               Reaction => 1));
         end if;
         if Cut_At /= 0 and then Train_Cm + 100 = Cut_At then
            Give_Radio_Message
              (1, EVC_Test_Authority.Radio_MA (10, (Cut_To - 100, 100)));
         end if;
         Step_X (100);
         for I in 1 .. Pos.Taken_Count loop
            if Natural (Pos.Taken (I).Group.Id.NID_BG) = 12 then
               Kept_12_Taken := True;
            end if;
         end loop;
         if Pos.Linking_Reaction_Requested then
            Requests := Requests + 1;
         end if;
         if Reacted_At = 0 and then Pos.Linking_Reaction_Requested then
            Reacted_At := Train_Cm;
            Kind := Pos.Reaction;
         end if;
      end loop;
      LRBG := Natural (Pos.LRBG.Id.NID_BG);
   end Read_In_Kept_Window;

   --  3.16.2.3.1 a), b), 3.4.4.4.6 a), 3.4.4.4.7: the group of a window
   --  kept at a new linking (the decision of B7794), its location
   --  reference detected inside that window and its passage closing after
   --  the new linking came: no linking reaction, as with no new linking
   procedure Scenario_Read_In_Kept_Window is
      X, R, Y : Integer_64;
      K, KR : ETCS_Variables.Q_LINKREACTION_T;
      B, N : Natural;
   begin
      Reaction_By_Radio (0, 0, 0, X, K);
      --  the reference 4.5 m in rear of the reaction's cycle, inside the
      --  window; the second balise read in the cycle the wait begins
      Read_In_Kept_Window (X - 450, 1, 0, R, KR, B, N);
      Check (R = 0 and then B = 12,
             "read in the kept window: group 12 read inside its window with "
             & "no new linking, no reaction, the LRBG (3.4.4.4.6 a)), got"
             & R'Image & KR'Image & B'Image & " for" & X'Image);
      Read_In_Kept_Window (X - 450, 0, 0, R, KR, B, N);
      Check (R = X - 100 and then KR = 0,
             "read in the kept window: group 12 inside its window passed "
             & "against its linking's orientation with no new linking, the "
             & "trip (3.4.4.4.7), got" & R'Image & KR'Image);
      --  the radio linking of group 14 in the cycle the window's end is
      --  reached (X - 2 m), before the passage of group 12 closes
      Read_In_Kept_Window (X - 450, 1, X - 200, R, KR, B, N);
      Y := R;
      Check (R = 0,
             "read in the kept window: group 12 read inside its kept window "
             & "after the new linking, no linking reaction (3.16.2.3.1 a), "
             & "b)), got" & R'Image & KR'Image & ", LRBG" & B'Image
             & ", expected" & Pos.Linking.Links (1).Id.NID_BG'Image);
      Read_In_Kept_Window (X - 450, 0, X - 200, R, KR, B, N);
      Check (Y = 0 and then R /= X,
             "read in the kept window: group 12 inside its kept window "
             & "against the old linking's orientation after the new "
             & "linking, no reaction of a missed group, got" & R'Image
             & KR'Image & ", LRBG" & B'Image);
      --  the decision of B7953: the check of 3.4.4.4.7 stays due for the
      --  kept window's group, the group otherwise rejected as built
      Check (R = X - 100 and then KR = 0,
             "read in the kept window: group 12 inside its kept window "
             & "against its linking's orientation after the new linking, "
             & "the trip where it comes with no new linking (3.4.4.4.7), "
             & "got" & R'Image & KR'Image & " for" & X'Image);
      Check (B = 10,
             "read in the kept window: group 12 against its linking's "
             & "orientation after the new linking not the LRBG "
             & "(3.4.4.4.2), got" & B'Image);
      Read_In_Kept_Window (X - 450, 1, X - 200, R, KR, B, N);
      Check (R = 0 and then B = 10,
             "read in the kept window: group 12 in its linking's "
             & "orientation after the new linking, no trip, not the LRBG "
             & "(3.4.4.4.2, 3.4.4.4.7), got" & R'Image & KR'Image
             & ", LRBG" & B'Image);
      --  the new linking (group 14 at 750 m) cut whole by an MA shortened
      --  to 720 m (A.3.4.1.3 [1]) in the cycle after it came, before the
      --  passage of group 12 closes (its reference 3.5 m in rear of the
      --  cycle of the reaction with no group, inside the window): no
      --  linking left to check, the kept window still waits
      Read_In_Kept_Window (X - 350, 0, 0, R, KR, B, N);
      Y := R;
      Check (R = X and then KR = 0 and then N = 1,
             "read in the kept window: group 12 inside its window against "
             & "its linking's orientation, its passage closing a cycle "
             & "later, the trip (3.4.4.4.7), got" & R'Image & KR'Image
             & N'Image & " for" & X'Image);
      Read_In_Kept_Window (X - 350, 0, X - 200, R, KR, B, N,
                           New_D => 750, Cut_At => X - 100, Cut_To => 720);
      Check (not Pos.Linking.Stored,
             "read in the kept window: the new linking cut whole by the "
             & "shortened MA (A.3.4.1.3 [1]), got"
             & Pos.Linking.Count'Image);
      Check (R = Y and then KR = 0 and then N = 1,
             "read in the kept window: group 12 inside its kept window "
             & "against its linking's orientation, the new linking cut, the "
             & "trip where it comes with no new linking (3.4.4.4.7), got"
             & R'Image & KR'Image & N'Image & ", LRBG" & B'Image
             & " for" & Y'Image);
      Read_In_Kept_Window (X - 350, 1, X - 200, R, KR, B, N,
                           New_D => 750, Cut_At => X - 100, Cut_To => 720);
      Check (R = 0 and then N = 0,
             "read in the kept window: group 12 inside its kept window in "
             & "its linking's orientation, the new linking cut, no linking "
             & "reaction (3.16.2.3.1 a), b)), got" & R'Image & KR'Image
             & N'Image & ", LRBG" & B'Image);
      --  no linking checked any more: the group taken as any group read
      --  with no linking (3.4.4.2.1.1, 3.6.4.2.2 b)), the LRBG
      Check (B = 12,
             "read in the kept window: group 12 in its linking's "
             & "orientation, the new linking cut, the LRBG as with no "
             & "linking stored (3.6.4.2.2 b)), got" & B'Image);
      Check (Kept_12_Taken,
             "read in the kept window: group 12 in its linking's "
             & "orientation, the new linking cut, its message taken");
      --  3.4.4.4.7 "reject the message from this group and trip the
      --  train": the new linking cut, group 12 against its kept link's
      --  orientation
      Read_In_Kept_Window (X - 350, 0, X - 200, R, KR, B, N,
                           New_D => 750, Cut_At => X - 100, Cut_To => 720);
      Check (R = Y and then KR = 0 and then B = 10,
             "read in the kept window: group 12 against its kept link's "
             & "orientation, the new linking cut, the trip and the LRBG "
             & "unchanged (3.4.4.4.7), got" & R'Image & KR'Image & ", LRBG"
             & B'Image & " for" & Y'Image);
      Check (not Kept_12_Taken,
             "read in the kept window: group 12 against its kept link's "
             & "orientation, the new linking cut, its message rejected "
             & "(3.4.4.4.7)");
      --  3.4.4.4.3.2: the location reference of group 12 detected beyond
      --  its kept window (50 cm in rear of the cycle of the reaction with
      --  no group): the reaction and the message rejected where they come
      --  with no new linking
      Read_In_Kept_Window (X - 50, 1, 0, Y, KR, B, N);
      Check (Y > X and then KR = 1 and then B = 10
             and then not Kept_12_Taken,
             "read in the kept window: group 12 beyond its window with no "
             & "new linking, the reaction, its message rejected "
             & "(3.4.4.4.3.2), got" & Y'Image & KR'Image & ", LRBG" & B'Image
             & " " & Kept_12_Taken'Image & " for" & X'Image);
      Read_In_Kept_Window (X - 50, 1, X - 200, R, KR, B, N,
                           New_D => 750, Cut_At => X - 100, Cut_To => 720);
      Check (R = Y and then KR = 1 and then B = 10
             and then not Kept_12_Taken,
             "read in the kept window: group 12 beyond its kept window, the "
             & "new linking cut, the reaction where it comes with no new "
             & "linking, its message rejected (3.4.4.4.3.2), got" & R'Image
             & KR'Image & ", LRBG" & B'Image & " " & Kept_12_Taken'Image
             & " for" & Y'Image);
      --  the new linking (in the cycle the kept window's end is reached)
      --  announces group 12 again at 610 m, its window from 600 m to
      --  620 m: group 12 read beyond its kept window and inside the new
      --  one. The kept window reacts where it does with no new linking
      --  (3.16.2.3.1 a), b)); the group is the first announced in advance
      --  of the train of the linking stored (3.4.4.4.5.1), its location
      --  reference inside that window: its message is not rejected by
      --  3.4.4.4.3.2, which judges a group against its expectation window,
      --  the one supervised now; the group the LRBG
      Read_In_Kept_Window (X - 50, 1, X - 200, R, KR, B, N, New_D => 610,
                           New_Id => 12);
      Check (R = Y and then KR = 1 and then N = 1,
             "read in the kept window: group 12 beyond its kept window and "
             & "inside the window of a new linking announcing it again, the "
             & "kept window's reaction where it comes with no new linking "
             & "(3.16.2.3.1 a)), got" & R'Image & KR'Image & N'Image
             & " for" & Y'Image);
      Check (B = 12 and then Kept_12_Taken,
             "read in the kept window: group 12 beyond its kept window and "
             & "inside the window of a new linking announcing it again, its "
             & "message taken in the new window, the LRBG (3.4.4.4.5.1, "
             & "3.4.4.4.3.2), got LRBG" & B'Image & " "
             & Kept_12_Taken'Image);
      EVC_Core.Initialise;
   end Scenario_Read_In_Kept_Window;

   --  Level 2, group 10 the LRBG, the radio linking of group 12 at 600 m
   --  (accuracy 10 m, the service brake), no group on the track; the
   --  train runs to 700 m, then 30 cm a cycle to 800 m. When B_At is not
   --  0, the radio linking of group 13 at 601 m comes in the first cycle
   --  the train reaches B_At or beyond; when C_At is not 0, that of group
   --  14 at 700 m the same at C_At (the same accuracy and reaction).
   --  First and Second are the train's positions in the first two cycles
   --  that requested a linking reaction (0 if none), Count those cycles,
   --  Trip the first that requested the trip. When Ref_Cm is not 0,
   --  group 13 of two balises is on the track, its location reference
   --  at Ref_Cm, and its linking carries Orientation. First_Id is the
   --  identity of the first linking (16383 "unknown"), On_Track that of
   --  the group placed at Ref_Cm; when Stand_At is not 0, the train stands
   --  5 s in the first cycle it reaches Stand_At or beyond. That group
   --  crossed in reverse (Reversed: its other balise 3 m in rear of the
   --  reference, read first), its reference not read (Skip_Ref), its
   --  second balise duplicating the reference (Dup); First_Orientation
   --  the direction the first linking announces; Unread: that group is a
   --  single balise detected without a decoded telegram (a wrong CRC)
   procedure Two_Kept (B_At, C_At    : Integer_64;
                       First, Second : out Integer_64;
                       Count         : out Natural;
                       Trip          : out Integer_64;
                       Ref_Cm        : Integer_64 := 0;
                       Orientation   : ETCS_Variables.Q_LINKORIENTATION_T := 1;
                       First_Id      : Natural := 12;
                       On_Track      : Natural := 13;
                       Stand_At      : Integer_64 := 0;
                       Reversed      : Boolean := False;
                       Skip_Ref      : Boolean := False;
                       Dup           : Boolean := False;
                       First_Orientation :
                         ETCS_Variables.Q_LINKORIENTATION_T := 1;
                       Unread        : Boolean := False)
   is
      B_Given, C_Given, Stood : Boolean := False;
      G : Group_Def := Group (On_Track, 0);
      procedure Note is
      begin
         if Pos.Linking_Reaction_Requested then
            if Trip = 0 and then Pos.Reaction = 0 then
               Trip := Train_Cm;
            end if;
            Count := Count + 1;
            if First = 0 then
               First := Train_Cm;
            elsif Second = 0 then
               Second := Train_Cm;
            end if;
         end if;
      end Note;
   begin
      EVC_Test_Authority.Start_L2_Announced;
      if Ref_Cm /= 0 then
         G.At_Cm := Ref_Cm;
         G.Reversed := Reversed;
         G.Skip := (if Skip_Ref then 1 else 0);
         G.Dup_1_2 := Dup;
         if Unread then
            G.Balises := 1;
            G.Skip := 1;
            G.Detect_Skip := True;
         end if;
         Add_Group (G);
      end if;
      Trip := 0;
      Run_X (45_000);
      Give_Radio_Message (1, M24_With_5 (10, First_Id, 600, Reaction => 1,
                                         Orientation => First_Orientation));
      Stand_X (200);
      Run_X (70_000);
      First := 0;
      Second := 0;
      Count := 0;
      while Train_Cm < 80_000 loop
         if B_At /= 0 and then not B_Given and then Train_Cm + 30 >= B_At
         then
            B_Given := True;
            Give_Radio_Message (1, M24_With_5 (10, 13, 601, Reaction => 1,
                                               Orientation => Orientation));
         end if;
         if C_At /= 0 and then not C_Given and then Train_Cm + 30 >= C_At
         then
            C_Given := True;
            Give_Radio_Message (1, M24_With_5 (10, 14, 700, Reaction => 1));
         end if;
         Step_X (30);
         Note;
         if Stand_At /= 0 and then not Stood and then Train_Cm >= Stand_At
         then
            Stood := True;
            for I in 1 .. 50 loop
               Stand_X (100);
               Note;
            end loop;
         end if;
      end loop;
   end Two_Kept;

   --  3.16.2.3.1 b), 3.16.2.3.1.1: two windows whose ends are reached
   --  within the wait of each other, a new linking taken after each end:
   --  each window's reaction kept (the decision of B7794), where it comes
   --  with no further linking
   procedure Scenario_Two_Windows_Kept is
      X, X0, F, S, F2, S2, T, F0 : Integer_64;
      N, N2 : Natural;
   begin
      Two_Kept (0, 0, X, X0, N, T);
      Check (X > 70_000 and then N = 1,
             "two kept windows: group 12 not detected, its reaction once, "
             & "got" & X'Image & N'Image);
      --  the linking of group 13 1.3 m in rear of the cycle of group 12's
      --  reaction (its window's end reached, its wait not begun): group
      --  12 kept, the end of group 13's window 1 m further
      Two_Kept (X - 130, 0, F, S, N, T);
      Check (F = X and then S > X + 60 and then N = 2,
             "two kept windows: the linking of group 13 taken at the end "
             & "of group 12's window, the reactions of 12 and 13 each "
             & "after its own wait (3.16.2.3.1.1 a), got" & F'Image
             & S'Image & N'Image & " for" & X'Image);
      --  the linking of group 14 in the cycle the end of group 13's
      --  window is reached, group 12 still waiting
      Two_Kept (X - 130, X - 30, F2, S2, N2, T);
      Check (F2 = F and then S2 = S and then N2 = 2,
             "two kept windows: the linking of group 14 taken at the end "
             & "of group 13's window while group 12's waits, both "
             & "reactions where they come with no further linking, got"
             & F2'Image & S2'Image & N2'Image & " for" & F'Image
             & S'Image);
      --  the decision of B7953 in the second kept window: group 13 on the
      --  track, its reference 2.9 m in rear of the end of its window,
      --  read against its linking's orientation; with no further linking
      --  the trip at the closure of its passage (3.4.4.4.7)
      Two_Kept (X - 130, 0, F2, S2, N2, T, X - 320, 0);
      X0 := T;
      Check (T > X - 320,
             "two kept windows: group 13 against its linking's orientation "
             & "with no further linking, the trip (3.4.4.4.7), got"
             & T'Image & F2'Image & S2'Image & N2'Image & " for" & X'Image);
      Two_Kept (X - 130, X - 30, F2, S2, N2, T, X - 320, 0);
      Check (T = X0,
             "two kept windows: group 13 against its linking's orientation "
             & "in the second kept window, the trip where it comes with no "
             & "further linking (3.4.4.4.7), got" & T'Image & F2'Image
             & S2'Image & N2'Image & " for" & X0'Image & F'Image);
      Two_Kept (X - 130, X - 30, F2, S2, N2, T, X - 320, 1);
      Check (T = 0 and then F2 >= F and then Pos.LRBG.Id.NID_BG /= 13,
             "two kept windows: group 13 in its linking's orientation in "
             & "the second kept window, no trip, not the LRBG (3.4.4.4.2), "
             & "got" & T'Image & F2'Image & S2'Image & N2'Image
             & Pos.LRBG.Id.NID_BG'Image);
      --  3.16.2.3.1 b), 3.16.2.3.1.1: the reaction of a window is not
      --  delayed by the passage of a group of another identity; with no
      --  new linking, group 13 on the track unlinked, its last balise read
      --  in the cycle of group 12's reaction with no group: the reaction
      --  in that cycle, group 13's passage open
      Two_Kept (0, 0, F2, S2, N2, T, X - 320, 1);
      F0 := F2;
      Check (F0 = X and then N2 = 1,
             "two kept windows: group 12 expected, group 13 read at the end "
             & "of its window, the reaction when the wait ends, the passage "
             & "of another group open (3.16.2.3.1.1), got" & F0'Image
             & N2'Image & " for" & X'Image);
      --  group 12 kept at the linking of group 13, kept in turn at that
      --  of group 14: the same cycle as with no group on the track
      Two_Kept (X - 130, X - 30, F2, S2, N2, T, X - 320, 1);
      Check (F2 = F,
             "two kept windows: group 12 kept, group 13 read at the end of "
             & "its window, the reaction when the wait ends, group 13's "
             & "passage open (3.16.2.3.1.1), got" & F2'Image & " for"
             & F'Image);
      --  the passage of the window's own group: its location reference
      --  not known before the passage closes, the reaction waits
      Two_Kept (0, 0, F2, S2, N2, T, X - 320, 1, On_Track => 12);
      Check (F2 = 0 and then N2 = 0,
             "two kept windows: group 12 expected and read at the end of its "
             & "window, no reaction of a missed group while its passage is "
             & "open, the group found (3.16.2.3.1 b)), got" & F2'Image & N2'Image & " for"
             & X'Image);
      --  the train standing 5 s beyond the window's end, 30 cm in rear of
      --  the reaction's cycle: with no group the reaction at the standstill
      --  (3.16.2.3.1.1, a time); inside the passage of group 12 whose
      --  reference was read inside the window, the group found: no
      --  reaction while the train stands
      Two_Kept (0, 0, F2, S2, N2, T, Stand_At => X - 30);
      Check (F2 < X and then F2 >= X - 30 and then N2 = 1,
             "two kept windows: group 12 not detected, the train standing "
             & "beyond its window's end, the reaction at the standstill "
             & "(3.16.2.3.1.1), got" & F2'Image & N2'Image & " for"
             & X'Image);
      Two_Kept (0, 0, F2, S2, N2, T, X - 320, 1, On_Track => 12,
                Stand_At => X - 30);
      Check (N2 = 0,
             "two kept windows: group 12 expected, the train standing inside "
             & "its passage, no reaction of a missed group (3.16.2.3.1 b)), "
             & "got" & F2'Image & N2'Image & " for" & X'Image);
      --  a window of unknown identity (repositioning): any group may be
      --  its own, the reaction waits for the passage of group 13
      Two_Kept (0, 0, F2, S2, N2, T, X - 320, 1, First_Id => 16383);
      Check (F2 = X + 30 and then N2 = 1,
             "two kept windows: a window of unknown identity, group 13 read "
             & "at its end, the reaction once that passage has closed "
             & "(3.16.2.3.1 b)), got" & F2'Image & N2'Image & " for"
             & X'Image);
      --  the passage of group 12 open, its location reference not read in
      --  it, the train standing at X - 30 beyond the window's end plus
      --  1.3 m: the reaction after the time of 3.16.2.3.1.1, at the
      --  standstill. Its reference missed, its other balise read at X - 100
      Two_Kept (0, 0, F2, S2, N2, T, X - 400, 1, On_Track => 12,
                Stand_At => X - 30, Skip_Ref => True);
      Check (F2 >= X - 30 and then F2 < X and then N2 >= 1,
             "two kept windows: group 12's reference missed, its other "
             & "balise read, the train standing inside its passage: the "
             & "reaction at the standstill (3.16.2.3.1.1 a)), got" & F2'Image
             & N2'Image & " for" & X'Image);
      --  crossed in reverse as its linking announces: its other balise read
      --  at X - 100, the reference 3 m on at X + 200 (3.4.4.4.6.2)
      Two_Kept (0, 0, F2, S2, N2, T, X + 200, 1, On_Track => 12,
                Stand_At => X - 30, Reversed => True,
                First_Orientation => 0);
      Check (F2 >= X - 30 and then F2 < X and then N2 >= 1,
             "two kept windows: group 12 crossed in reverse, its reference "
             & "not yet read, the train standing inside its passage: the "
             & "reaction at the standstill (3.16.2.3.1.1 b)), got"
             & F2'Image & N2'Image & " for" & X'Image);
      --  the reference read once the window is no longer supervised:
      --  group 12 the furthest announced, its reaction stopped the
      --  supervision of its window (3.4.4.4.6 b)), so linking consistency
      --  is no longer checked (3.4.4.2.1.1 c)); 3.4.4.4 ("when linking
      --  consistency is checked", its 3.4.4.4.3.2) no longer applies and
      --  3.4.4.5 ("when linking consistency is not checked") does: all
      --  groups taken into account (3.4.4.5.1), the group the LRBG
      Check (Pos.LRBG.Id.NID_BG = 12,
             "two kept windows: group 12's reference read after its "
             & "window's reaction, linking consistency no longer checked "
             & "(3.4.4.2.1.1 c)): the group taken by 3.4.4.5.1, not "
             & "rejected by 3.4.4.4.3.2, got" & Pos.LRBG.Id.NID_BG'Image);
      --  the reference missed and the balise duplicating it read: the
      --  duplicate read alone is the location reference (3.4.2.2.1.1,
      --  3.16.2.3.4), read in the passage inside the window, the group
      --  found: no reaction while the train stands
      Two_Kept (0, 0, F2, S2, N2, T, X - 400, 1, On_Track => 12,
                Stand_At => X - 30, Skip_Ref => True, Dup => True);
      Check (F2 = 0 or else F2 >= X,
             "two kept windows: group 12's reference missed, its duplicate "
             & "read, the train standing inside its passage: no reaction "
             & "while it stands (3.4.2.2.1.1), got" & F2'Image & N2'Image
             & " for" & X'Image);
      --  a balise detected and no telegram of it decoded, the passage
      --  open, its group's identity and location reference unread: the
      --  reaction of the window is not delayed by it (3.16.2.3.1.1), at
      --  the time with the train running, at the standstill with it
      --  standing. The passage closes 15 m beyond the balise: a group of
      --  unknown identity, its message inconsistent, the service brake
      --  (3.16.2.5.1 b), Evaluate_Detected), a reaction of its own
      Two_Kept (0, 0, F2, S2, N2, T, X - 320, 1, On_Track => 12,
                Unread => True);
      Check (F2 = X and then N2 = 2 and then S2 > X + 1_000,
             "two kept windows: a balise detected at the end of group 12's "
             & "window, no telegram decoded: the reaction when the wait "
             & "ends, the passage open (3.16.2.3.1.1 a)), then the service "
             & "brake at its close (3.16.2.5.1 b)), got" & F2'Image
             & S2'Image & N2'Image & " for" & X'Image);
      Two_Kept (0, 0, F2, S2, N2, T, X - 400, 1, On_Track => 12,
                Stand_At => X - 30, Unread => True);
      Check (F2 >= X - 30 and then F2 < X and then N2 = 2
               and then S2 > X + 1_000,
             "two kept windows: a balise detected, no telegram decoded, the "
             & "train standing inside its passage: the reaction at the "
             & "standstill (3.16.2.3.1.1 a)), then the service brake at its "
             & "close (3.16.2.5.1 b)), got" & F2'Image & S2'Image & N2'Image
             & " for" & X'Image);
      EVC_Core.Initialise;
   end Scenario_Two_Windows_Kept;

   --  3.8.5.1.5, A.3.4.1.3 [1], 4.8.3 [1], 4.8.5.5: the level 1 linking
   --  and MA of group 10, kept in the transition buffer in level 2 and
   --  released in the cycle of the transition to level 1, the MA shorter
   --  than the RBC's: the deletion beyond the new SvL applies to the
   --  information stored before, not to the linking released with the
   --  shortened MA; outside a release, two radio messages of one cycle
   --  are two receptions in their order (the RTM port's latch)
   procedure Scenario_Released_Linking_Cut is
      T, X : Integer_64;
      K : ETCS_Variables.Q_LINKREACTION_T;
      M : Natural;
      L : EVC_Linking.Linking_T;

      --  The message 37 of an RIU: the infill MA of MA_M + 200 m from
      --  the group 20 it names (LRBG 10)
      function M37 (MA_M : Natural) return Byte_Array is
         W  : Writer_T;
         V  : ETCS_Message.Value_Array := (others => 0);
         OK : Boolean;
         P  : ETCS_Track_Packets.P136.Packet_T;
      begin
         V (3) := Interfaces.Unsigned_64
           (EVC_Radio.T_Train_At
              (Interfaces.Unsigned_64 (EVC_Core.Time_Ms)));
         V (5) := 123;
         V (6) := 10;
         Start_Message (W, ETCS_Message_Catalogue.Track_M37, V);
         P.Q_DIR := 2;
         P.NID_BG := 20;
         ETCS_Track_Packets.P136.Encode (P, W, OK);
         T12.Encode (MA_Of ((MA_M, 200)), W, OK);
         Check (OK, "group and message in a cycle: message 37 encoded");
         return Message_Bytes (W);
      end M37;

      --  Level 2 in FS, group 10 the LRBG, the RBC's MA to 2000 m from
      --  it; then in one cycle message A (a message 24 linking group 20 at
      --  1500 m) and message B (a message 3, its MA to MA_M + 200 m), A
      --  first when Link_First (each message time-stamped after the one
      --  before, 3.16.3.3.3); when Own, B alone with that linking. When
      --  By_Group, level 1 in FS with an RIU: group 10 at 100 m gives an
      --  MA to 3000 m and links the groups 12 (500 m), 20 (1000 m) and 30
      --  (2500 m); in one cycle group 12, its own packet 5 linking 20 and
      --  30, and the RIU's message 37 naming 20 with an infill MA to
      --  1000 + MA_M + 200 m, the group's telegram received first when
      --  Link_First
      procedure Messages_In_Cycle (Link_First : Boolean; MA_M : Natural;
                                   Own : Boolean := False;
                                   By_Group : Boolean := False) is
      begin
         Start_X;
         if By_Group then
            Add_Group (With_Links (Group (10, 100),
                                   Link_To ((400, 500, 1500), (12, 20, 30),
                                            Locacc => 12)));
            Add_Group (With_Links (Group (12, 500),
                                   Link_To ((500, 1500), (20, 30),
                                            Locacc => 12)));
            Add_Group (Group (20, 1000));
            Add_Group (Group (30, 2500));
            Carry (1, 0, SSP ((1 => (0, 100, False))));
            Carry (1, 0, Grad ((1 => (0, 0))));
            Carry (1, 1, MA_Of ((1400, 1500)));
            Run_X (15_000);
            EVC_Radio.Set_Peer (1, (NID_C => 123, NID_RBC => 77), 0,
                                ETCS_Catalogue.RIU);
            EVC_Radio.Set_State (1, EVC_Radio.Established);
            EVC_Radio.Set_Version (1, 48);
            Run_X (49_000);
            if Link_First then
               Feed_X (2_000);
               Give_Radio_Message (1, M37 (MA_M));
               Sample (1);
               Cycle_X;
            else
               Give_Radio_Message (1, M37 (MA_M));
               Step_X (2_000);
            end if;
            return;
         end if;
         EVC_Core.Set_Mode_For_Test (M_FS, L2);
         Add_Group (Group (10, 100));
         EVC_Test_Authority.Establish_Session;
         Run_X (15_000);
         Give_Radio_Message (1, EVC_Test_Authority.Radio_MA (10, (1800, 200)));
         Stand_X (100);
         if Own then
            Give_Radio_Message
              (1, EVC_Test_Authority.Radio_MA_Linked
                    (10, (MA_M, 200), 20, 1500));
         elsif Link_First then
            Give_Radio_Message (1, M24_With_5 (10, 20, 1500, Ago_Ms => 20));
            Give_Radio_Message
              (1, EVC_Test_Authority.Radio_MA_Linked
                    (10, (MA_M, 200), 0, 0, Ago_Ms => 10));
         else
            Give_Radio_Message
              (1, EVC_Test_Authority.Radio_MA_Linked
                    (10, (MA_M, 200), 0, 0, Ago_Ms => 20));
            Give_Radio_Message (1, M24_With_5 (10, 20, 1500, Ago_Ms => 10));
         end if;
         Stand_X (100);
      end Messages_In_Cycle;
   begin
      --  3.8.5.1.5: message A links group 20 at 1500 m, message B received
      --  after it in the same cycle shortens the MA to 900 m: A's linking
      --  is stored before B's reception, B's deletion beyond the new SvL
      --  takes the link (A.3.4.1.3 [1])
      Messages_In_Cycle (Link_First => True, MA_M => 700);
      Check (not Pos.Linking.Stored
               and then EVC_Stored_Information.Cut_X = 100_000,
             "message linking and cut: message A's link of group 20 beyond "
             & "the SvL of message B's shortened MA received after it in "
             & "the cycle deleted (3.8.5.1.5, A.3.4.1.3 [1]), got"
             & Pos.Linking.Stored'Image & Pos.Linking.Count'Image
             & EVC_Stored_Information.Cut_X'Image);
      --  B's MA as long as the one in use: no deletion, A's linking kept
      Messages_In_Cycle (Link_First => True, MA_M => 1800);
      Check (Pos.Linking.Stored and then Pos.Linking.Count = 1
               and then Pos.Linking.Links (1).Id.NID_BG = 20,
             "message linking and cut: message B's MA not shortened, "
             & "message A's linking kept, got" & Pos.Linking.Stored'Image
             & Pos.Linking.Count'Image);
      --  one message with the shortened MA and the linking: the
      --  information of the message itself, not deleted
      Messages_In_Cycle (Link_First => False, MA_M => 700, Own => True);
      Check (Pos.Linking.Stored and then Pos.Linking.Count = 1
               and then Pos.Linking.Links (1).Id.NID_BG = 20
               and then EVC_Stored_Information.Cut_X = 100_000,
             "message linking and cut: the linking of the shortened MA's "
             & "own message kept (3.8.5.1.5), got" & Pos.Linking.Stored'Image
             & Pos.Linking.Count'Image);
      --  B first, then A: A's linking is not stored prior to B's
      --  reception, kept
      Messages_In_Cycle (Link_First => False, MA_M => 700);
      Check (Pos.Linking.Stored and then Pos.Linking.Count = 1
               and then Pos.Linking.Links (1).Id.NID_BG = 20,
             "message linking and cut: message A's linking received after "
             & "message B's shortened MA in the cycle kept (3.8.5.1.5), got"
             & Pos.Linking.Stored'Image & Pos.Linking.Count'Image);
      --  3.8.5.1.5, whatever the medium: group 12's message is received
      --  when its passage closes (its one telegram), before the RIU's
      --  message 37 that shortens the MA to 1500 m in the same cycle: its
      --  link of group 30 at 2500 m beyond the new SvL deleted
      Messages_In_Cycle (Link_First => True, MA_M => 300, By_Group => True);
      Check (EVC_Position.LRBG.Id.NID_BG = 12
               and then EVC_Stored_Information.Cut_X = 150_000
               and then Pos.Linking.Stored and then Pos.Linking.Count = 2
               and then Pos.Linking.Links (2).Id.NID_BG = 20,
             "group and message in a cycle: group 12's link of group 30 "
             & "received before the shortened infill MA deleted beyond its "
             & "SvL (3.8.5.1.5, A.3.4.1.3 [1]), got"
             & EVC_Position.LRBG.Id.NID_BG'Image & Pos.Linking.Stored'Image
             & Pos.Linking.Count'Image
             & EVC_Stored_Information.Cut_X'Image);
      --  the message 37 received first, then group 12: its linking is
      --  not stored prior to the message's reception, kept whole
      Messages_In_Cycle (Link_First => False, MA_M => 300, By_Group => True);
      Check (EVC_Position.LRBG.Id.NID_BG = 12
               and then EVC_Stored_Information.Cut_X = 150_000
               and then Pos.Linking.Stored and then Pos.Linking.Count = 3
               and then Pos.Linking.Links (3).Id.NID_BG = 30,
             "group and message in a cycle: group 12's linking received "
             & "after the shortened infill MA kept (3.8.5.1.5), got"
             & EVC_Position.LRBG.Id.NID_BG'Image & Pos.Linking.Stored'Image
             & Pos.Linking.Count'Image
             & EVC_Stored_Information.Cut_X'Image);
      --  the rule a deletion asked by the timers of the MA takes (rank 0,
      --  no reception: as built, the user's decision of B8494): the
      --  linking taken in the cycle kept whole
      EVC_Position.Delete_Linking_Beyond (150_000, 0);
      Check (Pos.Linking.Stored and then Pos.Linking.Count = 3,
             "group and message in a cycle: a deletion of no reception "
             & "(the timers) keeps the cycle's linking whole, got"
             & Pos.Linking.Stored'Image & Pos.Linking.Count'Image);
      --  the level 1 MA (1700 m) longer than the RBC's (1000 m)
      Released_In_Wait (700, 20, 1400, T, X, K, M);
      L := Pos.Linking;
      Check (T /= 0 and then L.Stored and then L.Count = 1
               and then L.Links (1).Id.NID_BG = 20,
             "released linking and cut: the level 1 linking of group 20 "
             & "at 1400 m released at the transition with a longer MA, "
             & "taken (4.8.5.5), got" & T'Image & L.Count'Image);
      --  the level 1 MA of 900 m: a shortening (3.8.5.1.3)
      Released_In_Wait (700, 20, 1400, T, X, K, M, L1_MA => (700, 200));
      L := Pos.Linking;
      Check (T /= 0 and then L.Stored and then L.Count = 1
               and then L.Links (1).Id.NID_BG = 20,
             "released linking and cut: the level 1 linking of group 20 "
             & "released with the shortened MA of its group, not deleted "
             & "beyond the new SvL (3.8.5.1.5), got" & T'Image
             & L.Count'Image & " " & L.Stored'Image);
      --  two sets released in the order received (4.8.5.5): group 10's
      --  (the level 1 MA to 1800 m, the linking of group 11 at 300 m and
      --  group 20 at 1500 m), then group 11's with an MA to 2000 m: the
      --  linking kept whole
      Released_In_Wait (700, 20, 1400, T, X, K, M,
                        Second_MA => (1500, 200));
      L := Pos.Linking;
      Check (T /= 0 and then L.Stored and then L.Count = 2
               and then L.Links (2).Id.NID_BG = 20,
             "released linking and cut: two sets, the second's MA longer, "
             & "the first's linking kept (4.8.5.6 a)), got" & T'Image
             & L.Count'Image & " " & L.Stored'Image);
      --  group 11's MA to 900 m, shorter than the first set's: its
      --  deletion applies to the information stored before its reception,
      --  the first set's linking beyond the new SvL included (3.8.5.1.5,
      --  4.8.5.6 a), b))
      Released_In_Wait (700, 20, 1400, T, X, K, M,
                        Second_MA => (500, 100));
      L := Pos.Linking;
      Check (T /= 0 and then L.Stored and then L.Count = 1
               and then L.Links (1).Id.NID_BG = 11,
             "released linking and cut: two sets, the second's MA "
             & "shortened, the first set's link of group 20 beyond the new "
             & "SvL deleted (3.8.5.1.5, A.3.4.1.3 [1]), got" & T'Image
             & L.Count'Image & " " & L.Stored'Image);
      EVC_Core.Initialise;
   end Scenario_Released_Linking_Cut;

end EVC_Test_Position;
