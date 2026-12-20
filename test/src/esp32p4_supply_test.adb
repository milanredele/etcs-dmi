--  ETCS DMI
--  Copyright (C) 2026  Milan Redele
--
--  This program is free software: you can redistribute it and/or modify
--  it under the terms of the GNU General Public License as published by
--  the Free Software Foundation, either version 3 of the License, or
--  (at your option) any later version.
--
--  This program is distributed in the hope that it will be useful,
--  but WITHOUT ANY WARRANTY; without even the implied warranty of
--  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
--  GNU General Public License for more details.
--
--  You should have received a copy of the GNU General Public License
--  along with this program.  If not, see <https://www.gnu.org/licenses/>.

--  The host test of the supply's switch plan (ESP32P4_Supply): ESP-IDF's
--  DBIAS from made-up eFuse words, DCM_VSET, the judgement of the state
--  the chip showed on 2026-12-19 (ready), of the switched state (left as
--  it is) and of states outside the approved values (refused), and the
--  approved words of the eight steps planned from the state read.

with Ada.Command_Line;
with Ada.Text_IO;
with Interfaces;     use Interfaces;
with ESP32P4_Supply; use ESP32P4_Supply;
with ESP32P4_Brownout;

procedure ESP32P4_Supply_Test is

   Checks, Failures : Natural := 0;

   procedure Check (Condition : Boolean; What : String) is
   begin
      Checks := Checks + 1;
      if not Condition then
         Failures := Failures + 1;
         Ada.Text_IO.Put_Line ("FAILED: " & What);
      end if;
   end Check;

   --  The chip's words (supply probe, 2026-12-19): blk_version 1.2,
   --  ACTIVE_HP_DBIAS 6
   Chip : constant State_T :=
     (Reg0 => 16#C667_7180#, Bias => 16#0050_0000#, Switch => 1,
      DCM => 16#0001_0000#, Sys_Ctrl => 16#1FE0_0000#,
      Sys2 => 16#5505_4A32#, Sys4 => 16#F046_0D14#);

   P : Steps_T;
   S : State_T;

   --  The brown-out's arming (ESP32P4_Brownout): the words the user
   --  approved on 2026-12-20, from the ROM's, half written, armed, other
   procedure Test_Brownout is
      package B renames ESP32P4_Brownout;
      use type B.Verdict_T;
      Q : B.Steps_T;
   begin
      Check (B.Judge (16#FFFF_FFFF#, 0) = B.Ready, "brown-out: the ROM's");
      Q := B.Plan (16#FFFF_FFFF#, 0);
      Check (Q.Count = 2, "brown-out: two steps from the ROM's");
      Check (Q.List (1).Address = 16#5011_301C#
             and then Q.List (1).Before = 16#FFFF_FFFF#
             and then Q.List (1).Value = 16#FFFF_FFFD#,
             "brown-out: first fib_enable 0xFFFFFFFF to 0xFFFFFFFD");
      Check (Q.List (2).Address = 16#5011_3004#
             and then Q.List (2).Before = 0
             and then Q.List (2).Value = 16#8000_0000#,
             "brown-out: then mode 1 0x00000000 to 0x80000000");
      Check (B.Judge (16#FFFF_FFFD#, 0) = B.Ready,
             "brown-out: the first written, the second not");
      Q := B.Plan (16#FFFF_FFFD#, 0);
      Check (Q.Count = 1 and then Q.List (1).Address = 16#5011_3004#
             and then Q.List (1).Value = 16#8000_0000#,
             "brown-out: then the second only");
      Check (B.Judge (16#FFFF_FFFD#, 16#8000_0000#) = B.Already_Armed,
             "brown-out: armed already, nothing written");
      Check (B.Judge (16#FFFF_FFFF#, 16#8000_0000#) = B.Refused,
             "brown-out: the second without the first refused");
      Check (B.Judge (0, 0) = B.Refused,
             "brown-out: the emulator's zeros refused");
      Check (B.Judge (16#FFFF_FFFB#, 0) = B.Refused,
             "brown-out: another fib word refused");
      Check (B.Judge (16#FFFF_FFFF#, 16#0000_0001#) = B.Refused,
             "brown-out: another mode-1 word refused");
      Check (B.Judge (16#FFFF_FFFD#, 16#8000_0001#) = B.Refused,
             "brown-out: armed with another bit refused");
   end Test_Brownout;
begin
   Test_Brownout;
   --  the fields
   Check (Field (16#C667_7180#, 27, 5) = 24, "DBIAS 24 as read");
   Check (Field (16#C667_7180#, 9, 5) = 24, "HP_DBIAS_VOL 24 as read");
   Check (With_Field (16#C667_7180#, 27, 5, 22) = 16#B667_7180#,
          "DBIAS 22 in the word");
   --  ESP-IDF's DBIAS from the eFuse
   Check (HP_DBIAS (Chip.Sys2, Chip.Sys4) = 22, "eFuse 6 + 16 = 22");
   Check (HP_DBIAS (Chip.Sys2, 16#000F_0000#) = 31, "15 + 16 clamped to 31");
   Check (HP_DBIAS (Chip.Sys2, 0) = 24, "not burnt: the default 24");
   Check (HP_DBIAS (16#0000_0800#, Chip.Sys4) = 24,
          "block version 1.0 (100): the default 24");
   Check (HP_DBIAS (16#0000_0100#, Chip.Sys4) = 24,
          "block version 0.1: the default 24");
   Check (DCM_VSET (Chip.Reg0) = 27, "DCM_VSET the default 27");
   Check (DCM_VSET (With_Field (Chip.Reg0, 9, 5, 29)) = 29,
          "DCM_VSET the regulator's code when larger");
   --  the judgement
   Check (Judge (Chip) = Ready, "the ROM's state: ready");
   S := Chip;
   S.DCM := 16#0001_0080#;
   Check (Judge (S) = Unexpected, "DONE_FORCE set: refused");
   S := Chip;
   S.Sys2 := 16#0000_0800#;
   Check (Judge (S) = Unexpected, "DBIAS 24 by the eFuse: outside the window");
   S := Chip;
   S.Sys4 := 16#0007_0000#;
   Check (Judge (S) = Unexpected, "DBIAS 23: outside the window");
   S := Chip;
   S.Reg0 := With_Field (Chip.Reg0, 9, 5, 28);
   Check (Judge (S) = Unexpected, "DCM_VSET 28: outside the window");
   S := Chip;
   S.Sys_Ctrl := 16#1DE0_0000#;
   Check (Judge (S) = Unexpected, "LP_FIB_SEL not 0xFF: refused");
   S := Chip;
   S.Switch := 0;
   Check (Judge (S) = Unexpected, "the switch's force cleared alone: refused");
   S := Chip;
   S.Reg0 := 16#B663_7180#;
   S.Bias := 16#02EC_0000#;
   Check (Judge (S) = Already_Switched, "switched: left as it is");
   S.Bias := 16#006C_0000#;
   Check (Judge (S) = Unexpected, "regulator off, bias not steady: refused");
   --  the plan: the approved words
   P := Plan (Chip);
   Check (P (1).Address = PMU_Reg0 and P (1).Value = 16#B667_7180#,
          "1: REGULATOR0 0xB6677180");
   Check (P (2).Address = PMU_DCM and P (2).Value = 16#0001_0800#,
          "2: FB_RES_FORCE_PD set");
   Check (P (3).Address = PMU_DCM and P (3).Value = 16#0001_0801#,
          "2: DONE_FORCE 0, DCDC_ON_REQ 1");
   Check (P (4).Address = PMU_Switch and P (4).Value = 0,
          "3: DCDC_SWITCH 0");
   Check (P (5).Address = PMU_Bias and P (5).Value = 16#006C_0000#
          and P (5).Wait_Us = 1000, "4: BIAS 0x006C0000, 1000 us");
   Check (P (6).Address = LP_Sys and P (6).Value = 16#1DE0_0000#,
          "5: LP_FIB_SEL 0xEF");
   Check (P (7).Address = PMU_DCM and P (7).Value = 16#0001_0000#
          and P (7).Wait_Us = 10, "6: FB_RES_FORCE_PD cleared, 10 us");
   Check (P (8).Address = PMU_Reg0 and P (8).Value = 16#B663_7180#,
          "7: REGULATOR0 0xB6637180");
   Check (P (9).Address = PMU_Bias and P (9).Value = 16#02EC_0000#,
          "8: BIAS 0x02EC0000");
   Check (P (6).Value = (Chip.Sys_Ctrl and not Unsigned_32'(2**25)),
          "5: only LP_FIB_SEL's bit 4 changed");
   Check ((P (3).Value and 16#E#) = 0, "2: the other requests written 0");
   Ada.Text_IO.Put_Line ("esp32p4_supply_test:" & Checks'Image & " checks,"
                         & Failures'Image & " failures");
   if Failures /= 0 then
      Ada.Text_IO.Put_Line ("FAILED");
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
   end if;
end ESP32P4_Supply_Test;
