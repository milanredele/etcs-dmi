--  ETCS on-board (EVC)
--  The End Of Loop Marker information (see the spec).

with ETCS_Bits;
with ETCS_Message;
with ETCS_Message_Catalogue;
with ETCS_Track_Packets.P13;
with ETCS_Track_Packets.P134;
with ETCS_Track_Packets.P2;

with ETCS_Track_Packets.P136;
with ETCS_Track_Packets.P254;
with ETCS_Variables;
with EVC_Bytes;
with EVC_Config;
with EVC_Core;
with EVC_DMI_Port;
with EVC_JRU_Messages;
with EVC_Levels;
with EVC_Balise_Groups;
with EVC_Linking;
with EVC_Loop;
with EVC_Mission;
with EVC_Modes;           use EVC_Modes;
with EVC_Movement_Authority;
with EVC_Odometry;
with EVC_Position;
with EVC_Procedures;
with EVC_Radio;
with EVC_Ports;           use EVC_Ports;
with EVC_Received;
with EVC_System_Version;
with EVC_Track_Description;

with EVC_Stored_Information;
with EVC_Test_Authority;
with EVC_Test_Levels;
with EVC_Test_Support;    use EVC_Test_Support;
with Interfaces;          use Interfaces;
with Sim_Telegrams;

package body EVC_Test_EOLM is

   use type ETCS_Variables.NID_LOOP_T;
   use type ETCS_Variables.Q_SSCODE_T;
   use type ETCS_Variables.NID_C_T;
   use type ETCS_Variables.Q_LOOPDIR_T;
   use type EVC_Bytes.Byte_Array;
   use type EVC_Linking.Links_T;
   use type EVC_Balise_Groups.Identity_T;

   procedure EOLM_Group (NID       : Natural;
                         At_M      : Integer_64;
                         Loop_Id   : Natural;
                         D_M, L_M  : Natural;
                         Key       : Natural;
                         Link_M    : Natural := 0;
                         Link_NID  : Natural := 0;
                         Locacc    : Natural := 5;
                         Q_DIR     : Natural := 2;
                         Q_LOOPDIR : Natural := 1)
   is
      W   : Writer_T;
      Got : Boolean := True;
      P   : ETCS_Track_Packets.P134.Packet_T;
   begin
      if Link_M > 0 then
         Add_Group (With_Links (Group (NID, At_M),
                                Link_To ((1 => Link_M), (1 => Link_NID),
                                         Locacc => Locacc)));
      else
         Add_Group (Group (NID, At_M));
      end if;
      P.Q_DIR := ETCS_Variables.Q_DIR_T (Q_DIR);
      P.Q_SCALE := 1;
      P.NID_LOOP := ETCS_Variables.NID_LOOP_T (Loop_Id);
      P.D_LOOP := ETCS_Variables.D_LOOP_T (D_M);
      P.L_LOOP := ETCS_Variables.L_LOOP_T (L_M);
      P.Q_LOOPDIR := ETCS_Variables.Q_LOOPDIR_T (Q_LOOPDIR);
      P.Q_SSCODE := ETCS_Variables.Q_SSCODE_T (Key);
      ETCS_Track_Packets.P134.Encode (P, W, Got);
      Check (Got, "EOLM: packet 134 encoded");
      Finish_Carry (Track_N, 0, W, Got);
   end EOLM_Group;

   --  The antenna's track position (cm) at which the EOLM is deleted,
   --  stepping by a metre along Sign up to Limit_Cm (Limit_Cm when it
   --  is kept)
   function Deleted_At (Limit_Cm : Integer_64) return Integer_64 is
   begin
      while EVC_Loop.Stored and then Train_Cm /= Limit_Cm loop
         Step_X (if Limit_Cm > Train_Cm then 100 else -100);
      end loop;
      return Train_Cm;
   end Deleted_At;

   --  The group at 500 m linked to a group at 600 m by D_LINK Link_M
   --  (Q_LOCACC 15 m), the EOLM's area to 850 m: where it is deleted
   function Deleted_Linked (Link_M : Natural) return Integer_64 is
   begin
      Start_X;
      EOLM_Group (10, 500, 7, 50, 300, 5, Link_M => Link_M, Link_NID => 20,
                  Locacc => 15);
      Add_Group (Group (20, 600));
      Run_X (84_000);
      return Deleted_At (95_000);
   end Deleted_Linked;

   procedure Scenario_EOLM is
      X, Y : Integer_64;
   begin
      --  level 1 FS: the group at 500 m, loop 7 on key 5, the area from
      --  500 m to 850 m (D_LOOP 50 + L_LOOP 300)
      Start_X;
      EOLM_Group (10, 500, 7, 50, 300, 5);
      Run_X (49_000);
      Check (not EVC_Loop.Stored, "EOLM: none before the group");
      Run_X (51_000, 100);
      Check (EVC_Loop.Stored and then EVC_Loop.NID_Loop = 7
             and then EVC_Loop.Key = 5 and then EVC_Loop.Country = 123
             and then EVC_Loop.Loop_Direction = 1,
             "EOLM: stored with its loop, key, country and orientation "
             & "(3.4.5.1.3, 3.4.5.2.2)");
      Check (not EVC_Loop.In_Area,
             "EOLM: at the group the min safe loop antenna has not passed "
             & "the start of the area: kept (3.4.5.1.6)");
      Run_X (84_000);
      Check (EVC_Loop.Stored and then EVC_Loop.In_Area,
             "EOLM: kept while the loop antenna is inside the area");
      --  the min safe antenna (the loop antenna is the balise antenna:
      --  the default configuration) is x - 12 m (Q_NVLOCACC) - 2 % of
      --  x - 500 m: past 850 m from x = 869.4 m
      X := Deleted_At (95_000);
      Check (X = 87_000,
             "EOLM: deleted once the min safe loop antenna has left the "
             & "area at 850 m (3.4.5.1.6), at" & Integer_64'Image (X));

      --  3.4.5.1.4: a second group's EOLM replaces it (area 600 to 800 m)
      Start_X;
      EOLM_Group (10, 500, 7, 50, 300, 5);
      EOLM_Group (20, 600, 8, 100, 100, 9);
      Run_X (55_000);
      Check (EVC_Loop.Stored and then EVC_Loop.NID_Loop = 7,
             "EOLM: the first stored");
      Run_X (61_000);
      Check (EVC_Loop.Stored and then EVC_Loop.NID_Loop = 8
             and then EVC_Loop.Key = 9,
             "EOLM: a new EOLM replaces the stored one (3.4.5.1.4)");
      X := Deleted_At (95_000);
      --  x - 12 m - 2 % of x - 600 m past 800 m from x = 816.3 m
      Check (X = 81_700,
             "EOLM: deleted by the area of the new one (800 m), at"
             & Integer_64'Image (X));

      --  a reversal inside the area: kept; back past its start: deleted
      --  by the max safe loop antenna (the EOLM for the nominal direction:
      --  the group passed again in reverse gives none)
      Start_X;
      EOLM_Group (10, 500, 7, 50, 300, 5, Q_DIR => 1);
      Run_X (70_000);
      Run_X (60_000);
      Check (EVC_Loop.Stored and then EVC_Loop.In_Area,
             "EOLM: kept while reversing inside the area (3.4.5.1.6)");
      --  the group read again on the way back gives its EOLM anew
      --  (3.4.5.1.4), whose area is not entered: the group taken off
      --  the track so that it is not read
      Track_N := 0;
      X := Deleted_At (40_000);
      --  the max safe antenna x + 12 m + 2 % of the 200 m out and the
      --  700 m - x back, before 500 m from x = 479.6 m
      Check (X = 47_900,
             "EOLM: deleted once the max safe loop antenna is back before "
             & "the start of the area (3.4.5.1.6), at"
             & Integer_64'Image (X));

      --  3.6.4.2.5 a): the group at 600 m becomes the SOLR and the end of
      --  the area is relocated to it by the linking distance: 10 m more
      --  of D_LINK, the end 10 m nearer, the deletion 10 m earlier
      X := Deleted_Linked (100);
      Y := Deleted_Linked (110);
      Check (X - Y >= 900 and then X - Y <= 1_100,
             "EOLM: the area's end relocated by the linking distance to "
             & "the new SOLR (3.6.4.2.4 Table 2a, 3.6.4.2.5 a)), at"
             & Integer_64'Image (X) & " and" & Integer_64'Image (Y));

      --  the loop antenna of the configuration 20 m behind the balise
      --  antenna: the deletion 20 m later
      EVC_Config.Set_Loop_Antenna_For_Test (True, 2_300, 1_700);
      Start_X;
      EOLM_Group (10, 500, 7, 50, 300, 5);
      Run_X (84_000);
      Y := Deleted_At (95_000);
      Check (Y - 87_000 >= 1_900 and then Y - 87_000 <= 2_100,
             "EOLM: the deletion by the loop antenna of the configuration "
             & "(3.4.5.1.6), at" & Integer_64'Image (Y));
      EVC_Config.Set_Loop_Antenna_For_Test (False, 300, 1_700);

      --  4.8.4: rejected in SH; 4.10.1.3: deleted on entering SH
      Start_X;
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SH, EVC_Modes.L1);
      EOLM_Group (10, 500, 7, 50, 300, 5);
      Run_X (55_000);
      Check (not EVC_Loop.Stored, "EOLM: rejected in SH (4.8.4)");
      Start_X;
      EOLM_Group (10, 500, 7, 50, 300, 5);
      Run_X (55_000);
      Check (EVC_Loop.Stored, "EOLM: stored in FS");
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SH, EVC_Modes.L1);
      Stand_X (300);
      Check (not EVC_Loop.Stored,
             "EOLM: deleted in SH (4.10.1.3, the entry to SH)");
   end Scenario_EOLM;

   --  The key byte of the LTM port in the last Take, -1 when none was
   --  sent
   function Key_Told return Integer is
      K : Integer := -1;
   begin
      for I in 1 .. Rec_Count loop
         if Recs (I).Port = LTM then
            K := Byte_At (I, 1);
         end if;
      end loop;
      return K;
   end Key_Told;

   --  The JRU records 7 of the last Take
   function Records_7 return Natural is
      N : Natural := 0;
   begin
      for I in 1 .. Rec_Count loop
         if Recs (I).Port = JRU
           and then JRU_NID (I) = EVC_JRU_Messages.NID_Loop_Message
         then
            N := N + 1;
         end if;
      end loop;
      return N;
   end Records_7;

   --  A loop message of loop Loop_Id (8.4.3.1, system version 3.0, NID_C
   --  64) with its packet 255 only, as the LTM port gives it
   function Loop_Message (Loop_Id : Natural) return Byte_Array is
      W : Writer_T;
   begin
      ETCS_Bits.Write (W, 1, 1);
      ETCS_Bits.Write (W, 7, 48);
      ETCS_Bits.Write (W, 1, 1);
      ETCS_Bits.Write (W, 10, 64);
      ETCS_Bits.Write (W, 14, Unsigned_64 (Loop_Id));
      ETCS_Bits.Write (W, 8, 255);
      declare
         Bits : constant Natural := Natural (ETCS_Bits.Position (W));
         D    : constant Byte_Array := ETCS_Bits.Data (W);
      begin
         return U16 (Unsigned_16 (Bits))
                & D (D'First .. D'First + (Bits + 7) / 8 - 1);
      end;
   end Loop_Message;

   --  The loop message of Loop_Id given in the cycle of a step of Step_Cm
   procedure Give_Loop (Loop_Id : Natural; Step_Cm : Integer_64 := 100) is
   begin
      Input (LTM, Loop_Message (Loop_Id));
      Step_X (Step_Cm);
   end Give_Loop;

   procedure Scenario_Loop_Key is
   begin
      --  the start of the on-board: no EOLM, the key "none" told
      Start_X;
      Check (Key_Told = LTM_No_Key,
             "loop key: none told to the loop reader in the first cycle "
             & "(3.4.5.1.3), told" & Integer'Image (Key_Told));
      Step_X (100);
      Check (Key_Told = -1, "loop key: told again only when it changes");
      --  no EOLM: a loop message is recorded, not accepted
      Give_Loop (7);
      Check (Records_7 = 1 and then not EVC_Received.Has_Loop_Message,
             "loop key: without an EOLM a loop message is recorded and "
             & "not accepted (3.4.5.2.1)");
      --  the group at 500 m with the EOLM of loop 7 on key 5; a loop
      --  message of loop 7 in the very cycle of the group's reading
      EOLM_Group (10, 500, 7, 50, 300, 5);
      Run_X (49_900, 100);
      Check (not EVC_Loop.Stored, "loop key: no EOLM before the group");
      loop
         Give_Loop (7);
         exit when EVC_Loop.Stored or else Train_Cm >= 52_000;
      end loop;
      Check (EVC_Loop.Stored and then Key_Told = 5,
             "loop key: the key of the EOLM told in the cycle of its "
             & "reception (3.4.5.1.3), told" & Integer'Image (Key_Told));
      Check (EVC_Received.Has_Loop_Message,
             "loop key: the message of loop 7 accepted from the cycle of "
             & "the EOLM's reception on (3.4.5.2.2)");
      Run_X (60_000);
      Give_Loop (7);
      Check (Records_7 = 1 and then EVC_Received.Has_Loop_Message,
             "loop key: a message of the stored loop accepted (3.4.5.2.1)");
      Give_Loop (8);
      Check (Records_7 = 1 and then not EVC_Received.Has_Loop_Message,
             "loop key: a message of another loop recorded and not "
             & "accepted (3.4.5.2.1)");
      Step_X (100);
      Check (not EVC_Received.Has_Loop_Message,
             "loop key: a message held for its cycle only");
      --  a second EOLM (loop 8, key 9, the area 650 m to 760 m)
      EOLM_Group (20, 650, 8, 10, 100, 9);
      Run_X (64_900, 100);
      Check (EVC_Loop.NID_Loop = 7, "loop key: the first EOLM still stored");
      loop
         Step_X (100);
         exit when EVC_Loop.NID_Loop = 8 or else Train_Cm >= 67_000;
      end loop;
      Check (EVC_Loop.NID_Loop = 8 and then Key_Told = 9,
             "loop key: the key of the new EOLM told at once (3.4.5.1.4, "
             & "3.4.5.1.3), told" & Integer'Image (Key_Told));
      Give_Loop (8);
      Check (EVC_Received.Has_Loop_Message,
             "loop key: the new loop's message accepted");
      Give_Loop (7);
      Check (not EVC_Received.Has_Loop_Message,
             "loop key: the replaced loop's message not accepted");
      --  the loop antenna leaves the area: the EOLM deleted, no key
      while EVC_Loop.Stored and then Train_Cm < 95_000 loop
         Step_X (100);
      end loop;
      Check (not EVC_Loop.Stored and then Key_Told = LTM_No_Key,
             "loop key: none told in the cycle the EOLM is deleted "
             & "(3.4.5.1.6), told" & Integer'Image (Key_Told));
      Give_Loop (8);
      Check (Records_7 = 1 and then not EVC_Received.Has_Loop_Message,
             "loop key: after the deletion a message is not accepted");
   end Scenario_Loop_Key;

   procedure Scenario_EOLM_Kept is
      D : Integer_64;
   begin
      for Cold in Boolean loop
         --  the EOLM of loop 7 (key 5) read at 500 m, its area to 850 m;
         --  the train stands at 600 m, then No Power
         Start_X;
         EOLM_Group (10, 500, 7, 50, 300, 5);
         Run_X (60_000);
         Stand_X (300);
         Check (EVC_Loop.Stored and then EVC_Loop.In_Area,
                "EOLM kept: stored before No Power");
         EVC_Core.Power_Up;
         Check (not EVC_Loop.Stored,
                "EOLM kept: invalid after the power-up, not used (4.10 "
                & "column NP)");
         Input (Odometer, Odometer_Payload (0, 0, 0, 0, 0, 0, 0, 1,
                                            (if Cold then 250 else 100)));
         Cycle;
         if Cold then
            Check (not EVC_Loop.Stored and then Key_Told = LTM_No_Key,
                   "EOLM kept: a cold movement, the EOLM deleted, no key "
                   & "told (4.11.1.1, 4.11.1.3)");
         else
            Check (EVC_Loop.Stored and then EVC_Loop.NID_Loop = 7
                   and then EVC_Loop.In_Area and then Key_Told = 5,
                   "EOLM kept: no cold movement, the EOLM valid again with "
                   & "its key told (4.11.1.1), told"
                   & Integer'Image (Key_Told));
            --  its area's end, 250 m ahead, kept with the position: the
            --  min safe loop antenna leaves it some 270 m on (the kept
            --  confidence interval a little wider than before No Power)
            D := 0;
            while EVC_Loop.Stored and then D < 40_000 loop
               D := D + 100;
               Input (Odometer, Odometer_Payload (D, D / 50, D / 50,
                                                  1000, 1000, 1000, 1));
               Cycle;
            end loop;
            Check (D >= 26_900 and then D <= 29_500,
                   "EOLM kept: deleted once the loop antenna has left the "
                   & "area kept over No Power (3.4.5.1.6), at"
                   & Integer_64'Image (D));
         end if;
      end loop;

      --  the train stands at 750 m inside the area of an EOLM read at 100
      --  m (500 m to 1100 m, key 15); the desk closed, then No Power (as
      --  SUBSET-076 3150800_03 before its step 94)
      Start_X;
      EVC_Core.Set_Mode_For_Test (EVC_Modes.M_SR, EVC_Modes.L1);
      EOLM_Group (10, 100, 7, 400, 600, 15);
      Track (Track_N).Linked := False;
      Run_X (75_000);
      Stand_X (300);
      Input (TIU, (Byte (TIU_Signal_T'Pos (Cab_A_Active) + 1), 0));
      Stand_X (300);
      Check (EVC_Loop.Stored and then EVC_Loop.In_Area,
             "EOLM kept: stored inside its area, the desk closed");
      EVC_Core.Power_Up;
      for I in 1 .. 2 loop
         Input (Odometer, Odometer_Payload (Odo_D, Odo_Over, Odo_Under,
                                            0, 0, 0, 0, 1, 100));
         Cycle;
         Check (EVC_Loop.Stored and then EVC_Loop.In_Area
                and then (I > 1 or else Key_Told = 15),
                "EOLM kept: no cold movement, valid again inside its area "
                & "with no desk open (4.11.1.1, 3.4.5.1.6), cycle"
                & Integer'Image (I) & ", told" & Integer'Image (Key_Told));
      end loop;
   end Scenario_EOLM_Kept;

   --  A loop message of loop Loop_Id (8.4.3.1) with M_VERSION V and NID_C
   --  C in its header, its packet 255 only, as the LTM port gives it
   function Loop_Message_Of (Loop_Id : Natural; V, C : Unsigned_64)
     return Byte_Array
   is
      W : Writer_T;
   begin
      ETCS_Bits.Write (W, 1, 1);
      ETCS_Bits.Write (W, 7, V);
      ETCS_Bits.Write (W, 1, 1);
      ETCS_Bits.Write (W, 10, C);
      ETCS_Bits.Write (W, 14, Unsigned_64 (Loop_Id));
      ETCS_Bits.Write (W, 8, 255);
      declare
         Bits : constant Natural := Natural (ETCS_Bits.Position (W));
         D    : constant Byte_Array := ETCS_Bits.Data (W);
      begin
         return U16 (Unsigned_16 (Bits))
                & D (D'First .. D'First + (Bits + 7) / 8 - 1);
      end;
   end Loop_Message_Of;

   procedure Scenario_Loop_Version is
      package SV renames EVC_System_Version;
      P2 : ETCS_Track_Packets.P2.Packet_T;
      W  : Writer_T;
      OK : Boolean;

      --  The loop message given in a step of a metre; Accepted whether it
      --  is held after the cycle's judgement of the loop identity
      procedure Give (Loop_Id : Natural; V, C : Unsigned_64;
                      Accepted : Boolean; What : String) is
      begin
         Input (LTM, Loop_Message_Of (Loop_Id, V, C));
         Step_X (100);
         Check (EVC_Received.Has_Loop_Message = Accepted,
                "loop version: " & What & ": the message "
                & (if Accepted then "accepted" else "not accepted"));
      end Give;
   begin
      --  the EOLM of loop 7 (key 5, its area 500 m to 850 m) in a group
      --  of the country 123 that orders 1.1 and gives national values of
      --  that country
      Start_X;
      EOLM_Group (10, 500, 7, 50, 300, 5);
      P2.Q_DIR := 2;
      P2.M_VERSION := 16#11#;
      ETCS_Track_Packets.P2.Encode (P2, W, OK);
      Finish_Carry (Track_N, 0, W, OK);
      Carry (Track_N, 1, Sim_Telegrams.National_Values (123));
      Run_X (60_000);
      Check (EVC_Loop.Stored and then SV.Operated = 1,
             "loop version: 1.1 operated by the group's order (3.17.2.5), "
             & "X" & Natural'Image (SV.Operated));
      Give (8, 16#20#, 123, False, "2.0 of another loop");
      Check (SV.Operated = 1,
             "loop version: a message of another loop changes nothing "
             & "(3.4.5.2.1, Table 17), X" & Natural'Image (SV.Operated));
      Give (7, 16#40#, 123, False, "4.0 of the stored loop");
      Check (SV.Operated = 1,
             "loop version: an X above the on-board's ignored, no "
             & "reaction (3.17.3.6 c), X" & Natural'Image (SV.Operated));
      Give (7, 16#20#, 123, True, "2.0 of the stored loop");
      Check (SV.Operated = 2 and then JRU_Header.M_Version = 35,
             "loop version: the loop's X operated, higher (3.17.2.3), from "
             & "the cycle of its message (3.17.3.3): JRU header 2.3 "
             & "(3.17.2.1.1), X" & Natural'Image (SV.Operated) & ", header"
             & Natural'Image (Natural (JRU_Header.M_Version)));
      Give (7, 16#10#, 123, True, "1.0 of the country of the values");
      Check (SV.Operated = 2,
             "loop version: a lower X of the country of the national "
             & "values changes nothing (3.17.2.3), X"
             & Natural'Image (SV.Operated));
      Give (7, 16#10#, 64, True, "1.0 of another country");
      Check (SV.Operated = 1 and then JRU_Header.M_Version = 17,
             "loop version: at a country mismatch the loop's X operated, "
             & "lower (3.17.2.6), X" & Natural'Image (SV.Operated)
             & ", header" & Natural'Image (Natural (JRU_Header.M_Version)));
      Give (7, 16#30#, 123, True, "3.0 of the stored loop");
      Check (SV.Operated = 3,
             "loop version: 3.0 operated, higher (3.17.2.3), X"
             & Natural'Image (SV.Operated));
   end Scenario_Loop_Version;

   --  Level 1 FS: the group 10 at 100 m gives the EOLM of loop 7 (key 5,
   --  its area 100 m to 1600 m, Q_LOOPDIR as given), an MA of two
   --  sections to 500 m and to the EOA at 1000 m, and links the next
   --  main signal's group 20 at 1000 m. The loop message of loop 7 holds
   --  a packet 136 naming NID_BG, a packet 12 (V_MAIN 60 km/h, a first
   --  section of 300 m with a section timer of 100 s, then Last_M; its
   --  Q_DIR as given), a packet 21 and a packet 27 (40 km/h)
   procedure Scenario_Loop_Infill is
      function Infill_Loop (NID_BG : Natural; Last_M : Natural;
                            MA_Dir : Natural := 1) return Byte_Array
      is
         W   : Writer_T;
         OK  : Boolean := True;
         P   : ETCS_Track_Packets.P136.Packet_T;
         X   : T12.Packet_T := MA_Of ((300, Last_M), V_Main_Kmh => 60);
         G   : T21.Packet_T := Grad ((1 => (0, 5)));
         S   : T27.Packet_T := SSP ((1 => (0, 40, False)));
      begin
         ETCS_Bits.Write (W, 1, 1);
         ETCS_Bits.Write (W, 7, 48);
         ETCS_Bits.Write (W, 1, 1);
         ETCS_Bits.Write (W, 10, 123);
         ETCS_Bits.Write (W, 14, 7);
         P.Q_DIR := 2;
         P.NID_BG := ETCS_Variables.NID_BG_T (NID_BG);
         ETCS_Track_Packets.P136.Encode (P, W, OK);
         X.Q_DIR := ETCS_Variables.Q_DIR_T (MA_Dir);
         X.L_SECTION_List (1).Q_SECTIONTIMER := 1;
         X.L_SECTION_List (1).Has_T_SECTIONTIMER := True;
         X.L_SECTION_List (1).T_SECTIONTIMER := 100;
         X.L_SECTION_List (1).D_SECTIONTIMERSTOPLOC := 250;
         T12.Encode (X, W, OK);
         G.Q_DIR := ETCS_Variables.Q_DIR_T (MA_Dir);
         T21.Encode (G, W, OK);
         S.Q_DIR := ETCS_Variables.Q_DIR_T (MA_Dir);
         T27.Encode (S, W, OK);
         ETCS_Bits.Write (W, 8, 255);
         Check (OK, "loop infill: the loop message encoded");
         declare
            Bits : constant Natural := Natural (ETCS_Bits.Position (W));
            D    : constant Byte_Array := ETCS_Bits.Data (W);
         begin
            return U16 (Unsigned_16 (Bits))
                   & D (D'First .. D'First + (Bits + 7) / 8 - 1);
         end;
      end Infill_Loop;

      function Last_Finish return Integer_64 is
        (if EVC_Movement_Authority.MA.Count > 0
         then Est (EVC_Movement_Authority.MA.Sections
                     (EVC_Movement_Authority.MA.Count).Finish)
         else -1);

      function Finish (I : Positive) return Integer_64 is
        (if I <= EVC_Movement_Authority.MA.Count
         then Est (EVC_Movement_Authority.MA.Sections (I).Finish)
         else -1);

      procedure Loop_Track (Q_LOOPDIR : Natural) is
      begin
         Start_X;
         EOLM_Group (10, 100, 7, 0, 1500, 5, Link_M => 900, Link_NID => 20,
                     Locacc => 12, Q_LOOPDIR => Q_LOOPDIR);
         Add_Group (Group (20, 1000));
         Carry (1, 0, SSP ((1 => (0, 100, False))));
         Carry (1, 0, Grad ((1 => (0, 0))));
         Carry (1, 1, MA_Of ((400, 500)));
         Run_X (15_000);
         Check (EVC_Loop.Stored
                and then EVC_Movement_Authority.MA.Count = 2
                and then Last_Finish = 100_000,
                "loop infill: the EOLM and the MA of the group 10 to 1000 m");
      end Loop_Track;

      procedure Give_Loop_Message (Payload : Byte_Array) is
      begin
         Input (LTM, Payload);
         Stand_X (300);
      end Give_Loop_Message;

      At_Loop : Unsigned_64;
   begin
      Loop_Track (1);
      At_Loop := Unsigned_64 (EVC_Core.Time_Ms);
      Give_Loop_Message (Infill_Loop (20, 300));
      Check (EVC_Movement_Authority.MA.Count = 4
             and then Finish (1) = 50_000 and then Finish (2) = 100_000
             and then Finish (3) = 130_000 and then Finish (4) = 160_000,
             "loop infill: the infill MA of the loop joined from the next "
             & "main signal's group on (3.4.5.2.3 b), 3.6.2.3.1), got"
             & EVC_Movement_Authority.MA.Count'Image & Finish (1)'Image
             & Finish (2)'Image & Finish (3)'Image & Finish (4)'Image);
      Check (EVC_Movement_Authority.MA.Count >= 3
             and then EVC_Movement_Authority.MA.Sections (3).Timer.Given
             and then EVC_Movement_Authority.MA.Sections (3).Timer.Running
             and then EVC_Movement_Authority.MA.Sections (3).Timer.Started
                        >= At_Loop
             and then EVC_Movement_Authority.MA.Sections (3).Timer.Started
                        <= At_Loop + 100,
             "loop infill: the section timer started at the reception of "
             & "the loop message (3.8.4.6.5 b)), from" & At_Loop'Image);
      Check (EVC_Movement_Authority.V_Main_Infill_Known
             and then EVC_Movement_Authority.V_Main_Infill = Cms (60.0)
             and then Est (EVC_Movement_Authority.V_Main_Infill_Start)
                        = 100_000,
             "loop infill: V_MAIN of the infill MA from the next main "
             & "signal's group on");
      Check ((for some K in 1 .. EVC_Stored_Information.Current.MRSP.Count =>
                Integer_64 (EVC_Stored_Information.Current.MRSP.Segments (K).Start) = 100_000
                and then EVC_Stored_Information.Current.MRSP.Segments (K).Speed = Cms (40.0)),
             "loop infill: the static speed profile of the loop from the "
             & "next main signal's group on");

      Give_Loop_Message (Infill_Loop (40, 600));
      Check (Last_Finish = 160_000,
             "loop infill: a group the linking does not hold, the MA kept "
             & "(3.8.4.6.4), got" & Last_Finish'Image);

      Run_X (105_000);
      Give_Loop_Message (Infill_Loop (20, 600));
      Check (Last_Finish = 160_000,
             "loop infill: the next main signal's group read, the loop's "
             & "infill ignored (3.9.2.11), got" & Last_Finish'Image);

      --  the loop's orientation opposite to the group's: a packet for the
      --  nominal direction is not for the train, one for the reverse is
      Loop_Track (0);
      Give_Loop_Message (Infill_Loop (20, 300));
      Check (Last_Finish = 100_000,
             "loop infill: Q_LOOPDIR 0, the packets for the loop's nominal "
             & "direction not for the train (3.6.3.1.1 c)), got"
             & Last_Finish'Image);
      EVC_Core.Set_Mode_For_Test (M_SR, L1);
      Give_Loop_Message (Infill_Loop (20, 300, MA_Dir => 0));
      Check (Last_Finish = 100_000,
             "loop infill: not taken in SR (3.8.4.6.2, 4.8.4.1.1), got"
             & Last_Finish'Image);
      EVC_Core.Set_Mode_For_Test (M_FS, L2);
      Give_Loop_Message (Infill_Loop (20, 300, MA_Dir => 0));
      Check (Last_Finish = 100_000,
             "loop infill: not taken in level 2 (4.8.3), got"
             & Last_Finish'Image);
      EVC_Core.Set_Mode_For_Test (M_FS, L1);
      Give_Loop_Message (Infill_Loop (20, 300, MA_Dir => 0));
      Check (Last_Finish = 160_000,
             "loop infill: Q_LOOPDIR 0, the packets for the loop's reverse "
             & "direction taken (3.6.3.1.1 c)), got" & Last_Finish'Image);
      EVC_Core.Initialise;
   end Scenario_Loop_Infill;

   procedure Scenario_Loop_SR is
      type Ref_T is record
         NID_BG : Natural := 0;
         D_M    : Natural := 0;
      end record;
      type Refs_T is array (Positive range <>) of Ref_T;

      --  A loop message of loop 7 (country 123) with a packet 13 for the
      --  main signal's group Main and the reference groups Refs
      function SR_Loop (Main : Natural; Refs : Refs_T) return Byte_Array is
         W  : Writer_T;
         OK : Boolean := True;
         P  : ETCS_Track_Packets.P13.Packet_T;
      begin
         ETCS_Bits.Write (W, 1, 1);
         ETCS_Bits.Write (W, 7, 48);
         ETCS_Bits.Write (W, 1, 1);
         ETCS_Bits.Write (W, 10, 123);
         ETCS_Bits.Write (W, 14, 7);
         P.Q_DIR := 2;
         P.Q_SCALE := 1;
         P.NID_BG := ETCS_Variables.NID_BG_T (Main);
         P.NID_BG_2 := ETCS_Variables.NID_BG_T (Refs (Refs'First).NID_BG);
         P.D_SR := ETCS_Variables.D_SR_T (Refs (Refs'First).D_M);
         P.N_ITER := ETCS_Variables.N_ITER_T (Refs'Length - 1);
         for K in Refs'First + 1 .. Refs'Last loop
            P.Q_NEWCOUNTRY_List (K - Refs'First).NID_BG :=
              ETCS_Variables.NID_BG_T (Refs (K).NID_BG);
            P.Q_NEWCOUNTRY_List (K - Refs'First).D_SR :=
              ETCS_Variables.D_SR_T (Refs (K).D_M);
         end loop;
         ETCS_Track_Packets.P13.Encode (P, W, OK);
         ETCS_Bits.Write (W, 8, 255);
         Check (OK, "loop SR: the loop message encoded");
         declare
            Bits : constant Natural := Natural (ETCS_Bits.Position (W));
            D    : constant Byte_Array := ETCS_Bits.Data (W);
         begin
            return U16 (Unsigned_16 (Bits))
                   & D (D'First .. D'First + (Bits + 7) / 8 - 1);
         end;
      end SR_Loop;

      --  The frame position of the end of the SR distance (-1: none)
      function SR_End return Integer_64 is
        (if EVC_Mission.SR_Distance.Active
         then Integer_64 (EVC_Position.Front_X)
              + Integer_64 (EVC_Odometry.Remaining_Estimated
                              (EVC_Mission.SR_Distance))
         else -1);

      function Near (A, B : Integer_64) return Boolean is
        (abs (A - B) <= 100);

      procedure Give_SR (Main : Natural; Refs : Refs_T) is
      begin
         Input (LTM, SR_Loop (Main, Refs));
         Stand_X (300);
      end Give_SR;

      --  Level 1 SR at 150 m, the LRBG the group 10 at 100 m giving the
      --  EOLM of loop 7 (area 100 m to 1600 m), the group 20 at 1000 m
      procedure SR_Track is
      begin
         Start_X;
         EVC_Core.Set_Mode_For_Test (M_SR, L1);
         EOLM_Group (10, 100, 7, 0, 1500, 5);
         Add_Group (Group (20, 1000));
         Run_X (15_000);
         Check (EVC_Loop.Stored and then not EVC_Mission.SR_Distance.Active,
                "loop SR: the EOLM, SR on the national values (no SR "
                & "distance)");
      end SR_Track;

      E : Integer_64;
   begin
      SR_Track;
      Give_SR (20, ((5, 200), (10, 400)));
      E := SR_End;
      Check (Near (E, 50_000),
             "loop SR: the distance of the LRBG among the reference groups, "
             & "from its location reference (4.4.11.1.3.1 c)), got"
             & E'Image);
      Give_SR (20, ((5, 200), (6, 300)));
      Check (Near (SR_End, 50_000),
             "loop SR: the LRBG not among the reference groups, the SR "
             & "distance kept, got" & SR_End'Image);
      EVC_Core.Set_Mode_For_Test (M_FS, L1);
      Give_SR (20, (1 => (10, 700)));
      Check (Near (SR_End, 50_000),
             "loop SR: not taken in FS (4.8.4), got" & SR_End'Image);
      EVC_Core.Set_Mode_For_Test (M_SR, L2);
      Give_SR (20, (1 => (10, 700)));
      Check (SR_End = -1,
             "loop SR: not taken in level 2 (4.8.3), got" & SR_End'Image);

      --  the main signal's group read: the end kept over the new LRBG, a
      --  new SR distance from the loop ignored (4.4.11.1.6.7)
      EVC_Core.Set_Mode_For_Test (M_SR, L1);
      Give_SR (20, (1 => (10, 1400)));
      Check (Near (SR_End, 150_000),
             "loop SR: the SR distance to 1500 m, got" & SR_End'Image);
      Run_X (105_000);
      Check (Near (SR_End, 150_000),
             "loop SR: the end kept over a new LRBG, not restarted "
             & "(4.4.11.1.3.1.1), got" & SR_End'Image);
      Give_SR (20, (1 => (20, 300)));
      Check (Near (SR_End, 150_000),
             "loop SR: the main signal's group read, a new SR distance "
             & "from the loop ignored (4.4.11.1.6.7), got" & SR_End'Image);

      --  override active: rejected (4.8.4 [6], 5.8.3.8)
      SR_Track;
      Input (DMI, (16#41#, 6, 0, 0, 0, 1, 4, 49, 50, 51, 52));
      Stand_X (100);
      Input (DMI, (16#40#, 3, 0, 0, 0, 6, 0, 0));
      Stand_X (200);
      Check (EVC_Procedures.Override_Active, "loop SR: override active");
      Give_SR (20, (1 => (10, 400)));
      Check (SR_End = -1,
             "loop SR: override active, the SR distance from the loop "
             & "rejected (5.8.3.8), got" & SR_End'Image);
      EVC_Core.Initialise;

      --  an odometer reading 5 % short with a bound of 6 %
      declare
      --  The end of the SR distance the supervision is given, from the
      --  max safe front end and from the estimated front end
      function From_Max return Integer_64 is
        (Integer_64 (EVC_Stored_Information.Current.Extra.SR_End)
         - Integer_64 (EVC_Stored_Information.Current.Train.Max_Safe_Front));
      function From_Est return Integer_64 is
        (Integer_64 (EVC_Stored_Information.Current.Extra.SR_End)
         - Integer_64 (EVC_Stored_Information.Current.Train.Est_Front));
      --  3.6.7.3 a), b) for the SR distance in force
      function Rem_Est return Integer_64 is
        (Integer_64 (EVC_Odometry.Remaining_Estimated
                       (EVC_Mission.SR_Distance)));
      function Rem_Max return Integer_64 is
        (Integer_64 (EVC_Odometry.Remaining_Max_Safe
                       (EVC_Mission.SR_Distance)));
      NV  : Sim_Telegrams.T3.Packet_T := Sim_Telegrams.National_Values (123);
      G10, F0, CI0, Want : Integer_64;
   begin
      --  the national value: SR from 0, D_NVSTFF 1500 m given at the
      --  group 10 (100 m), the group 20 (1000 m) passed: the confidence
      --  interval against the new LRBG is smaller than the under-reading
      --  since the start of the supervision (3.6.7.3.2)
      Start_X;
      Error_Per_Mille := -50;
      Bound_Per_Mille := 60;
      EVC_Core.Set_Mode_For_Test (M_SR, L1);
      NV.D_NVSTFF := 1500;
      Add_Group (Group (10, 100));
      Carry (1, 0, NV);
      Add_Group (Group (20, 1000));
      Run_X (110_000);
      Check (EVC_Mission.SR_Distance.Active
             and then Integer_64 (EVC_Position.LRBG.Id.NID_BG) = 20
             and then From_Max <= Rem_Max + 100,
             "SR distance, odometer short: the national value's end "
             & "reached by the max safe front end where 3.6.7.3 b) puts it "
             & "over a new LRBG, got" & From_Max'Image & " for"
             & Rem_Max'Image);
      --  started again after the LRBG: the end neither beyond 3.6.7.3 a)
      --  nor b), the trip [42] where the estimated front end passes the
      --  end of 3.6.7.3 a)
      EVC_Core.Set_Mode_For_Test (M_SR, L1);
      F0 := Integer_64 (EVC_Position.Front_X);
      Run_X (120_000);
      Check (EVC_Mission.SR_Distance.Active
             and then From_Est <= Rem_Est + 100
             and then From_Max <= Rem_Max + 100,
             "SR distance, odometer short: started after the LRBG, the end "
             & "not beyond 3.6.7.3 a) nor b), got" & From_Est'Image
             & " for" & Rem_Est'Image);
      while EVC_Core.Mode = M_SR and then Train_Cm < 300_000 loop
         Step_X (1000);
      end loop;
      Want := Integer_64 (EVC_Position.Front_X) - F0;
      Check (EVC_Core.Mode = M_TR
             and then Want >= 150_000 and then Want <= 151_050,
             "SR distance, odometer short: the trip where the estimated "
             & "front end passes the end (3.6.7.3 a), 4.6.3 [42]), at"
             & Want'Image);

      --  the loop's (4.4.11.1.3.1 c)): referred to the LRBG, its end the
      --  LRBG's location reference plus D_SR; the group 20 passed, its
      --  remaining distance from the max safe front end still less the
      --  confidence interval of the reception and the under-reading since
      --  (3.6.4.2.5 c) for its "max" item, 3.6.4.2.5.4)
      Start_X;
      Error_Per_Mille := -50;
      Bound_Per_Mille := 60;
      EVC_Core.Set_Mode_For_Test (M_SR, L1);
      EOLM_Group (10, 100, 7, 0, 1500, 5);
      Add_Group (Group (20, 1000));
      Run_X (60_000);
      Give_SR (20, (1 => (10, 1000)));
      G10 := Integer_64 (EVC_Position.LRBG.X);
      F0 := Integer_64 (EVC_Position.Front_X);
      CI0 := Integer_64 (EVC_Position.Interval_Under);
      Check (CI0 > 2_500 and then abs (From_Est - (G10 + 100_000 - F0)) <= 100,
             "SR distance, odometer short: the loop's end at the LRBG's "
             & "reference plus D_SR, got" & From_Est'Image);
      Run_X (105_000);
      Want := G10 + 100_000 - Integer_64 (EVC_Position.Front_X) - CI0
              - (Integer_64 (EVC_Position.Front_X) - F0) * 60 / 1000;
      Check (Integer_64 (EVC_Position.LRBG.Id.NID_BG) = 20
             and then From_Max <= Want + 100,
             "SR distance, odometer short: the loop's end reached by the "
             & "max safe front end over a new LRBG (3.6.4.2.5 c)), got"
             & From_Max'Image & " for" & Want'Image);
      Error_Per_Mille := 0;
      Bound_Per_Mille := 20;
      EVC_Core.Initialise;
      end;

      --  4.4.11.1.6.4: the SR distance in force is the last received of
      --  the driver's and the trackside's, the RBC's and the loop's alike;
      --  an SR authorisation of level 2 kept over the transition to level
      --  1 in SR does not hide a later distance from a loop
      declare
         --  The message 2 of the RBC for the LRBG 10: D_SR_M metres
         function SR_Auth (D_SR_M : Natural) return Byte_Array is
            V : ETCS_Message.Value_Array := (others => 0);
         begin
            V (3) := Unsigned_64
              (EVC_Radio.T_Train_At (Unsigned_64 (EVC_Core.Time_Ms)));
            V (5) := 123;
            V (6) := 10;
            V (7) := 1;
            V (8) := Unsigned_64 (D_SR_M);
            return Message_Of (ETCS_Message_Catalogue.Track_M2, V);
         end SR_Auth;
         --  The distance from the estimated front end to the end of the
         --  SR distance the supervision is given
         function In_Force return Integer_64 is
           (Integer_64 (EVC_Stored_Information.Current.Extra.SR_End)
            - Integer_64 (EVC_Stored_Information.Current.Train.Est_Front));
         --  In_Force for a loop's distance Want from the estimated front
         --  end: its end referred to the LRBG, nearer by the confidence
         --  interval against it (EVC_Core.Stored.SR_End, 3.6.4.2.5 c))
         function Loop_Near (Want : Integer_64) return Boolean is
           (In_Force <= Want and then In_Force >= Want - 500);
         use type EVC_Procedures.Trip_Reason_T;
      begin
         SR_Track;
         EVC_Core.Set_Mode_For_Test (M_SR, L2);
         EVC_Test_Authority.Establish_Session;
         Give_Radio_Message (1, SR_Auth (600));
         Stand_X (200);
         Check (Near (In_Force, 60_000),
                "SR distance in force: the RBC's in level 2 (4.4.11.1.6.4 "
                & "b)), got" & In_Force'Image);
         Input (DMI, Frame (EVC_DMI_Port.MSG_DRIVER_DATA,
                            Byte_Array'(1 => 3) & U16 (40) & U16 (1000)));
         Stand_X (200);
         Check (Near (In_Force, 100_000),
                "SR distance in force: the driver's entry after the RBC's "
                & "(4.4.11.1.6.4 a)), got" & In_Force'Image);
         Give_Radio_Message (1, SR_Auth (700));
         Stand_X (200);
         Check (Near (In_Force, 70_000),
                "SR distance in force: the RBC's again after the driver's "
                & "(4.4.11.1.6.4 b)), got" & In_Force'Image);
         --  a message 2 and the driver's entry in one cycle: as built, the
         --  driver's is in force; the text gives no order inside a cycle,
         --  the order of reception of B8472 decides it once the inputs
         --  carry it (B8733)
         Give_Radio_Message (1, SR_Auth (800));
         Input (DMI, Frame (EVC_DMI_Port.MSG_DRIVER_DATA,
                            Byte_Array'(1 => 3) & U16 (40) & U16 (500)));
         Stand_X (200);
         Check (Near (In_Force, 50_000),
                "SR distance in force: a message 2 and the driver's entry in "
                & "one cycle, the driver's as built, pinned until the order "
                & "of reception decides (B8733), got" & In_Force'Image);
         Give_Radio_Message (1, SR_Auth (700));
         Stand_X (200);
         EVC_Core.Set_Mode_For_Test (M_SR, L1);
         Stand_X (200);
         Check (Near (In_Force, 70_000),
                "SR distance in force: the RBC's kept over the transition "
                & "to level 1 in SR, got" & In_Force'Image);
         Give_SR (20, (1 => (10, 400)));
         Check (Loop_Near (35_000),
                "SR distance in force: the loop's after the RBC's, in level "
                & "1 (4.4.11.1.6.4 b), 4.4.11.1.3.1 c)), got"
                & In_Force'Image);
         --  a message 2 in level 1 is rejected (4.8.3: A in level 2
         --  only), the loop's of the same cycle is taken (B8733)
         Give_Radio_Message (1, SR_Auth (900));
         Input (LTM, SR_Loop (20, (1 => (10, 450))));
         Stand_X (300);
         Check (Loop_Near (40_000),
                "SR distance in force: a message 2 in level 1 rejected "
                & "(4.8.3), the loop's of the cycle in force, got"
                & In_Force'Image);
         Give_SR (20, (1 => (10, 400)));
         Check (Loop_Near (35_000),
                "SR distance in force: the loop's again after the RBC's, "
                & "got" & In_Force'Image);
         Run_X (52_000);
         Check (EVC_Core.Mode = M_TR
                and then EVC_Procedures.Trip_Reason
                           = EVC_Procedures.SR_Distance_Passed,
                "SR distance in force: the loop's end passed short of the "
                & "RBC's, train trip (4.6.3 [42])");
         EVC_Core.Initialise;
      end;
   end Scenario_Loop_SR;

   --  Level 1 FS: the group 10 at 100 m gives the EOLM of loop 7 (its
   --  area 100 m to 1600 m), an MA to 1900 m and links the group 20 at
   --  1000 m. A loop message of loop 7 without a packet 136 holds a
   --  packet 70 (axle load, D_SUITABILITY D_M)
   procedure Scenario_Loop_Other is
      function Other_Loop (D_M : Natural) return Byte_Array is
         W  : Writer_T;
         OK : Boolean := True;
         RS : T70.Packet_T;
      begin
         ETCS_Bits.Write (W, 1, 1);
         ETCS_Bits.Write (W, 7, 48);
         ETCS_Bits.Write (W, 1, 1);
         ETCS_Bits.Write (W, 10, 123);
         ETCS_Bits.Write (W, 14, 7);
         RS.Q_DIR := 1;
         RS.Q_SCALE := 1;
         RS.Q_TRACKINIT := 0;
         RS.Has_D_SUITABILITY := True;
         RS.D_SUITABILITY := ETCS_Variables.D_SUITABILITY_T (D_M);
         RS.Q_SUITABILITY := 1;
         RS.Has_M_LINEAXLELOADCAT := True;
         RS.M_LINEAXLELOADCAT := 7;
         RS.N_ITER := 0;
         Check (T70.Valid (RS), "loop other: the packet 70 valid");
         T70.Encode (RS, W, OK);
         ETCS_Bits.Write (W, 8, 255);
         Check (OK, "loop other: the loop message encoded");
         declare
            Bits : constant Natural := Natural (ETCS_Bits.Position (W));
            D    : constant Byte_Array := ETCS_Bits.Data (W);
         begin
            return U16 (Unsigned_16 (Bits))
                   & D (D'First .. D'First + (Bits + 7) / 8 - 1);
         end;
      end Other_Loop;

      --  the number of axle load suitability data stored, and the
      --  estimated location of the last one
      N    : Natural := 0;
      Last : Integer_64 := -1;

      procedure Count_Suitability is
      begin
         N := 0;
         Last := -1;
         for S of EVC_Track_Description.Suitability loop
            if S.Used and then S.Kind = 1 then
               N := N + 1;
               Last := Est (S.At_Loc);
            end if;
         end loop;
      end Count_Suitability;
   begin
      Start_X;
      EOLM_Group (10, 100, 7, 0, 1500, 5, Link_M => 900, Link_NID => 20,
                  Locacc => 12);
      Add_Group (Group (20, 1000));
      Carry (1, 0, SSP ((1 => (0, 100, False))));
      Carry (1, 0, Grad ((1 => (0, 0))));
      Carry (1, 1, MA_Of ((400, 1400)));
      Run_X (15_000);
      Check (EVC_Loop.Stored and then EVC_Core.Mode = M_FS,
             "loop other: the EOLM of the group 10, FS");
      Input (LTM, Other_Loop (400));
      Stand_X (300);
      Count_Suitability;
      Check (N = 1 and then Last = 50_000,
             "loop other: the packet 70 of a loop message without a packet "
             & "136 taken from the group of the EOLM, the LRBG (3.4.5.2.3 "
             & "a), 3.6.3.1.1 c)), got" & N'Image & Last'Image);

      --  the LRBG is another group than the EOLM's: still from the
      --  EOLM's group (the user's decision)
      Run_X (105_000);
      Check (EVC_Loop.Stored and then EVC_Core.Mode = M_FS,
             "loop other: the group 20 read, the EOLM kept, FS");
      Count_Suitability;
      Check (N = 0, "loop other: the location of the packet 70 passed");
      --  ahead of the train from either group (1300 m, 2200 m)
      Input (LTM, Other_Loop (1200));
      Stand_X (300);
      Count_Suitability;
      Check (N = 1 and then Last = 130_000,
             "loop other: the LRBG not the group of the EOLM, the packet 70 "
             & "of the loop taken from the location reference of the EOLM's "
             & "group (3.6.3.1.1 c), 3.4.5.1.5), got" & N'Image & Last'Image);
      EVC_Core.Initialise;
   end Scenario_Loop_Other;

   procedure Scenario_Loop_Room is
      --  a loop message without a packet 136: one packet 70 of an axle
      --  load category at D_M from the group of the EOLM, then, when
      --  Last_M is not 0, an MA of sections of 400 m and Last_M
      function Axle_Loop (D_M : Natural; Last_M : Natural := 0)
                          return Byte_Array is
         W  : Writer_T;
         OK : Boolean := True;
         RS : T70.Packet_T;
      begin
         ETCS_Bits.Write (W, 1, 1);
         ETCS_Bits.Write (W, 7, 48);
         ETCS_Bits.Write (W, 1, 1);
         ETCS_Bits.Write (W, 10, 123);
         ETCS_Bits.Write (W, 14, 7);
         RS.Q_DIR := 1;
         RS.Q_SCALE := 1;
         RS.Q_TRACKINIT := 0;
         RS.Has_D_SUITABILITY := True;
         RS.D_SUITABILITY := ETCS_Variables.D_SUITABILITY_T (D_M);
         RS.Q_SUITABILITY := 1;
         RS.Has_M_LINEAXLELOADCAT := True;
         RS.M_LINEAXLELOADCAT := 7;
         RS.N_ITER := 0;
         T70.Encode (RS, W, OK);
         if Last_M /= 0 then
            T12.Encode (MA_Of ((400, Last_M)), W, OK);
         end if;
         ETCS_Bits.Write (W, 8, 255);
         Check (OK, "loop room: the loop message encoded");
         declare
            Bits : constant Natural := Natural (ETCS_Bits.Position (W));
            D    : constant Byte_Array := ETCS_Bits.Data (W);
         begin
            return U16 (Unsigned_16 (Bits))
                   & D (D'First .. D'First + (Bits + 7) / 8 - 1);
         end;
      end Axle_Loop;

      --  a packet 70 of 1 + N loading gauges from D_M on, 10 m apart
      function Gauges (D_M : Natural; N : Natural) return T70.Packet_T is
         RS : T70.Packet_T;
      begin
         RS.Q_DIR := 1;
         RS.Q_SCALE := 1;
         RS.Q_TRACKINIT := 0;
         RS.Has_D_SUITABILITY := True;
         RS.D_SUITABILITY := ETCS_Variables.D_SUITABILITY_T (D_M);
         RS.Q_SUITABILITY := 0;
         RS.Has_M_LINEGAUGE := True;
         RS.M_LINEGAUGE := 1;
         RS.N_ITER := ETCS_Variables.N_ITER_T (N);
         for K in 1 .. N loop
            RS.D_SUITABILITY_List (K) :=
              (D_SUITABILITY => 10, Q_SUITABILITY => 0,
               Has_M_LINEGAUGE => True, M_LINEGAUGE => 1, others => <>);
         end loop;
         return RS;
      end Gauges;

      function Count return Natural is
         C : Natural := 0;
      begin
         for S of EVC_Track_Description.Suitability loop
            if S.Used then
               C := C + 1;
            end if;
         end loop;
         return C;
      end Count;
      function Lost return Natural is (EVC_Track_Description.Lost);

      --  Fill route suitability data from one group after the EOLM's,
      --  then the loop message brings one datum of another type, beyond
      procedure Run_Case (Fill : Natural) is
         Max : constant Natural := EVC_Track_Description.Max_Suitability;
         Cap : constant Natural := Fill + (if Fill = Max then 0 else 1);
      begin
         Start_X;
         EOLM_Group (10, 100, 7, 0, 1500, 5);
         Carry (1, 0, SSP ((1 => (0, 100, False))));
         Carry (1, 0, Grad ((1 => (0, 0))));
         Carry (1, 1, MA_Of ((400, 1400)));
         Add_Group (Group (20, 110));
         Carry (2, 0, Gauges (900, Fill / 2 - 1));
         Carry (2, 1, Gauges (1_300, Fill - Fill / 2 - 1));
         Check (Encodes_OK, "loop room: the telegrams encoded");
         Run_X (30_000);
         Check (EVC_Loop.Stored and then EVC_Core.Mode = M_FS
                and then Count = Fill and then Lost = 0,
                "loop room: the EOLM, FS, the route suitability data "
                & "filled, got" & Count'Image & Lost'Image);
         Input (LTM, Axle_Loop (1_700));
         Stand_X (300);
         Check (Count = Cap and then Lost = 0
                and then EVC_Core.Mode = M_FS,
                (if Fill = Max
                 then "loop room: a loop message without room in a store "
                      & "ignored as a whole, nothing lost, no reaction "
                      & "(3.16.1.1, 3.16.1.4; no shortened MA in it: "
                      & "decision, the user, 2026-12-17)"
                 else "loop room: a loop message that fits taken")
                & ", got" & Count'Image & Lost'Image);
         Check (not EVC_Core.Brake_Commands.SB,
                "loop room: a loop message without a shortened MA keeps "
                & "its path's reaction, no service brake");
         EVC_Core.Initialise;
      end Run_Case;

      --  3.8.5.1.5: the same with the loop message's MA to 500 + Last_M
      --  m, shorter than the stored one's (1900 m, 3.8.5.1.3): to 700 m
      --  the deletion beyond it removes the route suitability data of the
      --  group (900 m on), so the message fits after it, taken whether
      --  the store was full (Fill = Max) or one below it (the same
      --  stores and MA both ways); to 1600 m the deletion leaves them:
      --  with the store full the message is refused and the reaction of
      --  EVC_Position.Refuse_Shortening requested (decision: the user,
      --  2026-12-17), one below full it fits as counted and is taken
      procedure Run_Short (Fill : Natural; Last_M : Natural) is
         package MAu renames EVC_Movement_Authority;
         package SI renames EVC_Stored_Information;
         Short_0 : Natural;
         Req     : Boolean;
         Saw_SB  : Boolean := False;
         Max     : constant Natural := EVC_Track_Description.Max_Suitability;
         EOA     : constant Integer_64 := Integer_64 (500 + Last_M) * 100;
         function Last return Integer_64 is
           (if MAu.MA.Present and then MAu.MA.Count > 0
            then Est (MAu.MA.Sections (MAu.MA.Count).Finish) else -1);
      begin
         Start_X;
         EOLM_Group (10, 100, 7, 0, 1500, 5);
         Carry (1, 0, SSP ((1 => (0, 100, False))));
         Carry (1, 0, Grad ((1 => (0, 0))));
         Carry (1, 1, MA_Of ((400, 1400)));
         Add_Group (Group (20, 110));
         Carry (2, 0, Gauges (900, Fill / 2 - 1));
         Carry (2, 1, Gauges (1_300, Fill - Fill / 2 - 1));
         Check (Encodes_OK, "loop shortening: the telegrams encoded");
         Run_X (30_000);
         Short_0 := SI_Seen (SI.Info_MA, SI.Change_Shortened);
         Check (Count = Fill and then Last = 190_000,
                "loop shortening: the data filled, the MA to 1900 m, got"
                & Count'Image & Last'Image);
         Input (LTM, Axle_Loop (1_700, Last_M));
         Step_X (100);
         Req := EVC_Position.Linking_Reaction_Requested
                and then SI.Shortening_Refused;
         --  the service brake commanded on the next 50 m (the TIU output)
         for K in 1 .. 5 loop
            Step_X (1_000);
            Saw_SB := Saw_SB or else
              (TIU_Out /= 16#FFFF# and then TIU_Out mod 256 / 2 mod 2 = 1);
         end loop;
         if Last_M = 200 or else Fill < Max then
            Check (Count = (if Last_M = 200 then 1 else Fill + 1)
                   and then Lost = 0 and then Last = EOA
                   and then SI_Seen (SI.Info_MA, SI.Change_Shortened)
                              = Short_0 + 1
                   and then not Req and then not Saw_SB,
                   "loop shortening: the room counted after the deletion "
                   & "of the shortened MA (3.8.5.1.5), the message taken, "
                   & "with the store "
                   & (if Fill = Max then "full" else "one below full")
                   & ", got" & Count'Image & Lost'Image & Last'Image
                   & Req'Image);
         else
            Check (Count = Fill and then Lost = 0 and then Last = 190_000
                   and then Req,
                   "loop shortening: no room after the deletion, the "
                   & "message refused, the reaction of Refuse_Shortening "
                   & "requested (decision: the user, 2026-12-17), got"
                   & Count'Image & Last'Image & Req'Image);
            Check (Saw_SB,
                   "loop shortening: refused with its shortened MA, the "
                   & "service brake commanded (decision: the user, "
                   & "2026-12-17)");
            Stand;
            Stand;
            Check (MAu.MA.Withdrawn
                   and then not (TIU_Out /= 16#FFFF#
                                 and then TIU_Out mod 256 / 2 mod 2 = 1),
                   "loop shortening: at standstill the brake released and "
                   & "the MA shortened to the train (3.16.2.4.4.2 by "
                   & "analogy), got" & MAu.MA.Withdrawn'Image);
         end if;
         EVC_Core.Initialise;
      end Run_Short;
   begin
      Run_Case (EVC_Track_Description.Max_Suitability);
      Run_Case (EVC_Track_Description.Max_Suitability - 1);
      Run_Short (EVC_Track_Description.Max_Suitability, 200);
      Run_Short (EVC_Track_Description.Max_Suitability - 1, 200);
      Run_Short (EVC_Track_Description.Max_Suitability, 1_100);
      Run_Short (EVC_Track_Description.Max_Suitability - 1, 1_100);
   end Scenario_Loop_Room;

   --  Level 2 FS with the RBC's MA to the group 20 at 1000 m (sections to
   --  500 m and 1000 m from the group 10, its linking of the group 20);
   --  the group 10 at 100 m gives the EOLM of loop 7 and orders level 1 at
   --  600 m. The loop message of loop 7: a packet 136 naming the group 20
   --  and a packet 12 of two sections of 300 m
   procedure Scenario_Loop_Infill_L2 is
      function L2_Loop return Byte_Array is
         W  : Writer_T;
         OK : Boolean := True;
         P  : ETCS_Track_Packets.P136.Packet_T;
         X  : constant T12.Packet_T := MA_Of ((300, 300), V_Main_Kmh => 60);
      begin
         ETCS_Bits.Write (W, 1, 1);
         ETCS_Bits.Write (W, 7, 48);
         ETCS_Bits.Write (W, 1, 1);
         ETCS_Bits.Write (W, 10, 123);
         ETCS_Bits.Write (W, 14, 7);
         P.Q_DIR := 2;
         P.NID_BG := 20;
         ETCS_Track_Packets.P136.Encode (P, W, OK);
         T12.Encode (X, W, OK);
         ETCS_Bits.Write (W, 8, 255);
         Check (OK, "loop infill L2: the loop message encoded");
         declare
            Bits : constant Natural := Natural (ETCS_Bits.Position (W));
            D    : constant Byte_Array := ETCS_Bits.Data (W);
         begin
            return U16 (Unsigned_16 (Bits))
                   & D (D'First .. D'First + (Bits + 7) / 8 - 1);
         end;
      end L2_Loop;

      function Last_Finish return Integer_64 is
        (if EVC_Movement_Authority.MA.Count > 0
         then Est (EVC_Movement_Authority.MA.Sections
                     (EVC_Movement_Authority.MA.Count).Finish)
         else -1);
      Seen : Boolean := False;
   begin
      Start_X;
      EVC_Core.Set_Mode_For_Test (M_FS, L2);
      EOLM_Group (10, 100, 7, 0, 1500, 5);
      Carry (Track_N, 0,
             EVC_Test_Levels.Order (ETCS_Variables.M_LEVELTR_Level_1, 500));
      Add_Group (Group (20, 1000));
      EVC_Test_Authority.Establish_Session;
      Run_X (15_000);
      Give_Radio_Message
        (1, EVC_Test_Authority.Radio_MA_Linked (10, (400, 500), 20, 900));
      Stand_X (100);
      Check (EVC_Levels.L1_Announced and then EVC_Loop.Stored
             and then Last_Finish = 100_000,
             "loop infill L2: level 1 announced, the EOLM, the RBC's MA to "
             & "1000 m, got" & Last_Finish'Image);
      Input (LTM, L2_Loop);
      Stand_X (300);
      Check (EVC_Stored_Information.Balise_Buffered = 1
             and then Last_Finish = 100_000,
             "loop infill L2: the infill MA of the loop kept in the "
             & "transition buffer, not used (4.8.3 [1], 4.8.5.1), got"
             & EVC_Stored_Information.Balise_Buffered'Image
             & Last_Finish'Image);
      for X in 151 .. 700 loop
         Run_X (Integer_64 (X) * 100, 100);
         if not Seen and then EVC_Levels.Level = L1 then
            Seen := True;
            Check (EVC_Stored_Information.Balise_Buffered = 0
                   and then Last_Finish = 160_000,
                   "loop infill L2: at the transition to level 1 the loop's "
                   & "infill MA released and taken (4.8.5.5, 4.8.5.6), got"
                   & EVC_Stored_Information.Balise_Buffered'Image
                   & Last_Finish'Image);
         end if;
      end loop;
      Check (Seen and then EVC_Core.Mode = M_FS,
             "loop infill L2: level 1 reached in FS");
      EVC_Core.Initialise;
   end Scenario_Loop_Infill_L2;

   --  Level 1 FS: the group 10 at 100 m gives the EOLM of loop 7, an MA
   --  to 1000 m and links the next main signal's group 20 at 1000 m
   --  (Q_LOCACC 12 m). The infill information, a packet 136 naming the
   --  group 20 and a packet 5 linking the group 30 at 300 m from it,
   --  given once by an unlinked infill balise group 15 at 300 m and once
   --  by a loop message: the same linking in force from the group 20 on
   --  (3.7.3.1 n)); a 136 naming the group 40 the linking does not hold:
   --  not taken. In level 2 with level 1 announced the loop's infill
   --  linking is kept in the transition buffer and taken at the
   --  transition (4.8.3 [1], 4.8.5.5)
   procedure Scenario_Loop_Linking is
      function Infill_Writer (NID_BG, Link_NID : Natural) return Writer_T
      is
         W  : Writer_T;
         OK : Boolean := True;
         P  : ETCS_Track_Packets.P136.Packet_T;
         L  : T5.Packet_T := Link_To ((1 => 300), (1 => Link_NID),
                                      Locacc => 5, Reaction => 2);
      begin
         P.Q_DIR := 2;
         P.NID_BG := ETCS_Variables.NID_BG_T (NID_BG);
         ETCS_Track_Packets.P136.Encode (P, W, OK);
         L.Q_DIR := 2;
         T5.Encode (L, W, OK);
         Check (OK, "loop linking: the packets 136 and 5 encoded");
         return W;
      end Infill_Writer;

      function Linked_Loop (NID_BG, Link_NID : Natural) return Byte_Array
      is
         W  : Writer_T;
         OK : Boolean := True;
         P  : ETCS_Track_Packets.P136.Packet_T;
         L  : T5.Packet_T := Link_To ((1 => 300), (1 => Link_NID),
                                      Locacc => 5, Reaction => 2);
      begin
         ETCS_Bits.Write (W, 1, 1);
         ETCS_Bits.Write (W, 7, 48);
         ETCS_Bits.Write (W, 1, 1);
         ETCS_Bits.Write (W, 10, 123);
         ETCS_Bits.Write (W, 14, 7);
         P.Q_DIR := 2;
         P.NID_BG := ETCS_Variables.NID_BG_T (NID_BG);
         ETCS_Track_Packets.P136.Encode (P, W, OK);
         L.Q_DIR := 2;
         T5.Encode (L, W, OK);
         ETCS_Bits.Write (W, 8, 255);
         Check (OK, "loop linking: the loop message encoded");
         declare
            Bits : constant Natural := Natural (ETCS_Bits.Position (W));
            D    : constant Byte_Array := ETCS_Bits.Data (W);
         begin
            return U16 (Unsigned_16 (Bits))
                   & D (D'First .. D'First + (Bits + 7) / 8 - 1);
         end;
      end Linked_Loop;

      function Link_Image return String is
         L : constant EVC_Linking.Linking_T := EVC_Position.Linking;
         function Rest (I : Positive) return String is
           (if I > L.Count then ""
            else " " & L.Links (I).Id.NID_BG'Image & "@"
                 & L.Links (I).D'Image & Rest (I + 1));
      begin
         return " links" & L.Count'Image & Rest (1);
      end Link_Image;

      --  The group 30 linked 300 m beyond the group 20
      function Linked_30 return Boolean is
         L  : constant EVC_Linking.Linking_T := EVC_Position.Linking;
         K  : constant EVC_Linking.Link_Count_T :=
           EVC_Linking.Find (L, (NID_C => 123, NID_BG => 30), 1);
         K2 : constant EVC_Linking.Link_Count_T :=
           EVC_Linking.Find (L, (NID_C => 123, NID_BG => 20), 1);
      begin
         return L.Stored and then K /= 0 and then K2 /= 0
           and then K = K2 + 1
           and then Integer_64 (L.Links (K).D)
                    = Integer_64 (L.Links (K2).D) + 30_000;
      end Linked_30;

      procedure Lay (Infill_Group : Boolean) is
      begin
         Start_X;
         EOLM_Group (10, 100, 7, 0, 1500, 5, Link_M => 900, Link_NID => 20,
                     Locacc => 12);
         Carry (1, 0, SSP ((1 => (0, 100, False))));
         Carry (1, 0, Grad ((1 => (0, 0))));
         Carry (1, 1, MA_Of ((400, 500)));
         if Infill_Group then
            Add_Group (Group (15, 300));
            Track (Track_N).Linked := False;
            Finish_Carry (Track_N, 0, Infill_Writer (20, 30), True);
         end if;
         Add_Group (Group (20, 1000));
         Run_X (35_000);
      end Lay;

      By_Group : EVC_Linking.Linking_T;
      Seen     : Boolean := False;
   begin
      Lay (Infill_Group => True);
      By_Group := EVC_Position.Linking;
      Check (Linked_30,
             "loop linking: the infill linking of the infill balise group "
             & "from the group 20 on (3.7.3.1 n)), got" & Link_Image);

      Lay (Infill_Group => False);
      Check (EVC_Loop.Stored and then not Linked_30,
             "loop linking: the EOLM, the group 30 not linked before the "
             & "loop message, got" & Link_Image);
      Input (LTM, Linked_Loop (20, 30));
      Stand_X (300);
      Check (Linked_30
             and then EVC_Position.Linking.Count = By_Group.Count
             and then EVC_Position.Linking.Ref_Id = By_Group.Ref_Id
             and then EVC_Position.Linking.Links (1 .. By_Group.Count)
                      = By_Group.Links (1 .. By_Group.Count),
             "loop linking: the packet 5 after the 136 of the loop message "
             & "taken as the infill balise group's (3.7.3.1 n), 3.8.4.6), "
             & "got" & Link_Image);

      Input (LTM, Linked_Loop (40, 50));
      Stand_X (300);
      Check (Linked_30
             and then EVC_Linking.Find
                        (EVC_Position.Linking,
                         (NID_C => 123, NID_BG => 50), 1) = 0,
             "loop linking: a 136 naming a group the stored linking does "
             & "not hold, the linking not taken (3.8.4.6.4), got"
             & Link_Image);

      --  level 2, level 1 announced at 600 m
      Start_X;
      EVC_Core.Set_Mode_For_Test (M_FS, L2);
      EOLM_Group (10, 100, 7, 0, 1500, 5);
      Carry (Track_N, 0,
             EVC_Test_Levels.Order (ETCS_Variables.M_LEVELTR_Level_1, 500));
      Add_Group (Group (20, 1000));
      EVC_Test_Authority.Establish_Session;
      Run_X (15_000);
      Give_Radio_Message
        (1, EVC_Test_Authority.Radio_MA_Linked (10, (400, 500), 20, 900));
      Stand_X (100);
      Input (LTM, Linked_Loop (20, 30));
      Stand_X (300);
      Check (EVC_Levels.L1_Announced
             and then EVC_Stored_Information.Balise_Buffered = 1
             and then not Linked_30,
             "loop linking L2: the loop's infill linking kept in the "
             & "transition buffer, not used (4.8.3 [1]), got"
             & EVC_Stored_Information.Balise_Buffered'Image & Link_Image);
      for X in 151 .. 700 loop
         Run_X (Integer_64 (X) * 100, 100);
         if not Seen and then EVC_Levels.Level = L1 then
            Seen := True;
            Check (Linked_30,
                   "loop linking L2: at the transition to level 1 the "
                   & "loop's infill linking released and taken (4.8.5.5), "
                   & "got" & Link_Image);
         end if;
      end loop;
      Check (Seen, "loop linking L2: level 1 reached");
      EVC_Core.Initialise;
   end Scenario_Loop_Linking;

   --  Level 2 FS: the group 10 at 100 m gives the EOLM of loop 7 (its
   --  area 100 m to 1600 m) and orders level 1 at 1400 m; the RBC's MA
   --  links the group 20 at 1000 m, then from the group 20 the group 30
   --  at 1300 m. Past the group 20 (the LRBG) the loop message of loop 7
   --  holds a packet 70 before a packet 136 naming the group 30 and a
   --  packet 12 after it
   procedure Scenario_Loop_Other_L2 is
      function Mixed_Loop return Byte_Array is
         W  : Writer_T;
         OK : Boolean := True;
         RS : T70.Packet_T;
         P  : ETCS_Track_Packets.P136.Packet_T;
         X  : constant T12.Packet_T := MA_Of ((300, 300), V_Main_Kmh => 60);
      begin
         ETCS_Bits.Write (W, 1, 1);
         ETCS_Bits.Write (W, 7, 48);
         ETCS_Bits.Write (W, 1, 1);
         ETCS_Bits.Write (W, 10, 123);
         ETCS_Bits.Write (W, 14, 7);
         RS.Q_DIR := 1;
         RS.Q_SCALE := 1;
         RS.Q_TRACKINIT := 0;
         RS.Has_D_SUITABILITY := True;
         RS.D_SUITABILITY := 1200;
         RS.Q_SUITABILITY := 1;
         RS.Has_M_LINEAXLELOADCAT := True;
         RS.M_LINEAXLELOADCAT := 7;
         RS.N_ITER := 0;
         T70.Encode (RS, W, OK);
         P.Q_DIR := 2;
         P.NID_BG := 30;
         ETCS_Track_Packets.P136.Encode (P, W, OK);
         T12.Encode (X, W, OK);
         ETCS_Bits.Write (W, 8, 255);
         Check (OK, "loop other L2: the loop message encoded");
         declare
            Bits : constant Natural := Natural (ETCS_Bits.Position (W));
            D    : constant Byte_Array := ETCS_Bits.Data (W);
         begin
            return U16 (Unsigned_16 (Bits))
                   & D (D'First .. D'First + (Bits + 7) / 8 - 1);
         end;
      end Mixed_Loop;
   begin
      Start_X;
      EVC_Core.Set_Mode_For_Test (M_FS, L2);
      EOLM_Group (10, 100, 7, 0, 1500, 5);
      Carry (Track_N, 0,
             EVC_Test_Levels.Order (ETCS_Variables.M_LEVELTR_Level_1, 1300));
      Add_Group (Group (20, 1000));
      Add_Group (Group (30, 1300));
      EVC_Test_Authority.Establish_Session;
      Run_X (15_000);
      Give_Radio_Message
        (1, EVC_Test_Authority.Radio_MA_Linked (10, (400, 1000), 20, 900));
      Run_X (105_000);
      Give_Radio_Message
        (2, EVC_Test_Authority.Radio_MA_Linked (20, (400, 500), 30, 300));
      Stand_X (100);
      Check (EVC_Levels.L1_Announced and then EVC_Loop.Stored
             and then Integer_64 (EVC_Position.LRBG.Id.NID_BG) = 20
             and then EVC_Core.Mode = M_FS,
             "loop other L2: level 1 announced, the EOLM of the group 10, "
             & "the group 20 the LRBG, FS");
      SI_Seen := (others => (others => 0));
      SI_Detail := (others => (others => 0));
      Input (LTM, Mixed_Loop);
      Stand_X (300);
      Check (EVC_Stored_Information.Balise_Buffered = 1,
             "loop other L2: the infill part kept in the transition buffer, "
             & "got" & EVC_Stored_Information.Balise_Buffered'Image);
      Check (SI_Seen (EVC_Stored_Information.Info_Group,
                      EVC_Stored_Information.Change_No_Origin) = 1
             and then SI_Detail (EVC_Stored_Information.Info_Group,
                                 EVC_Stored_Information.Change_No_Origin)
                        = 70,
             "loop other L2: the packet 70 before the 136 not kept (its set "
             & "is referred to the LRBG, not the EOLM's group), recorded "
             & "(4.8.3 [1]), got"
             & SI_Seen (EVC_Stored_Information.Info_Group,
                        EVC_Stored_Information.Change_No_Origin)'Image);
      EVC_Core.Initialise;
   end Scenario_Loop_Other_L2;

   procedure Scenario_Loop_Default is
      --  a loop message of Loop_Id with a packet 254 of Q_DIR
      function Default_Loop (Loop_Id, Q_DIR : Natural) return Byte_Array is
         W  : Writer_T;
         OK : Boolean := True;
         P  : ETCS_Track_Packets.P254.Packet_T;
      begin
         ETCS_Bits.Write (W, 1, 1);
         ETCS_Bits.Write (W, 7, 48);
         ETCS_Bits.Write (W, 1, 1);
         ETCS_Bits.Write (W, 10, 64);
         ETCS_Bits.Write (W, 14, Unsigned_64 (Loop_Id));
         P.Q_DIR := ETCS_Variables.Q_DIR_T (Q_DIR);
         ETCS_Track_Packets.P254.Encode (P, W, OK);
         ETCS_Bits.Write (W, 8, 255);
         Check (OK, "loop default: the loop message encoded");
         declare
            Bits : constant Natural := Natural (ETCS_Bits.Position (W));
            D    : constant Byte_Array := ETCS_Bits.Data (W);
         begin
            return U16 (Unsigned_16 (Bits))
                   & D (D'First .. D'First + (Bits + 7) / 8 - 1);
         end;
      end Default_Loop;

      --  the loop message given in one cycle: the indications started
      function Shown (Loop_Id, Q_DIR : Natural) return Natural is
      begin
         SS_Seen := (others => 0);
         Input (LTM, Default_Loop (Loop_Id, Q_DIR));
         Step_X (100);
         return SS_Seen (EVC_DMI_Port.SS_Trackside_Malfunction);
      end Shown;

      N : Natural;
   begin
      Start_X;
      EOLM_Group (10, 100, 7, 0, 1500, 5);
      Carry (1, 0, SSP ((1 => (0, 100, False))));
      Carry (1, 0, Grad ((1 => (0, 0))));
      Carry (1, 1, MA_Of ((400, 1400)));
      --  the second EOLM: loop 9 against the group's orientation
      EOLM_Group (20, 300, 9, 0, 1000, 6, Q_LOOPDIR => 0);
      Run_X (15_000);
      Check (EVC_Loop.NID_Loop = 7 and then EVC_Core.Mode = M_FS,
             "loop default: the EOLM of loop 7, FS");
      N := Shown (7, 1);
      Check (N = 1,
             "loop default: a packet 254 of the accepted loop message valid "
             & "for the train informs the driver once (3.16.2.4.9), got"
             & N'Image);
      N := Shown (8, 2);
      Check (N = 0,
             "loop default: a loop message of another loop not accepted, "
             & "no indication (3.4.5.2.1), got" & N'Image);
      N := Shown (7, 0);
      Check (N = 0,
             "loop default: a packet 254 for the other direction, no "
             & "indication (3.6.3.1.1 c)), got" & N'Image);
      Run_X (35_000);
      Check (EVC_Loop.NID_Loop = 9, "loop default: the EOLM of loop 9");
      N := Shown (9, 0);
      Check (N = 1,
             "loop default: the loop 9 against the group's orientation, "
             & "its 254 of Q_DIR 0 valid for the train (3.6.3.1.1 c)), got"
             & N'Image);
      N := Shown (9, 1);
      Check (N = 0,
             "loop default: the loop 9's 254 of Q_DIR 1, no indication, got"
             & N'Image);
      EVC_Core.Initialise;
   end Scenario_Loop_Default;

end EVC_Test_EOLM;
