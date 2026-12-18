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

--  The host test of the ESP32-P4's LDO arithmetic (ESP32P4_LDO): the
--  registers' addresses, the code ESP-IDF's search chooses and its
--  output, the eFuse's trims and own codes, the windows of the kit's
--  devices (a request or a code outside them refused, no word given) and
--  the words planned from the words read.

with Ada.Command_Line;
with Ada.Text_IO;
with Interfaces;  use Interfaces;
with ESP32P4_LDO; use ESP32P4_LDO;

procedure ESP32P4_LDO_Test is

   Checks, Failures : Natural := 0;

   procedure Check (Condition : Boolean; What : String) is
   begin
      Checks := Checks + 1;
      if not Condition then
         Failures := Failures + 1;
         Ada.Text_IO.Put_Line ("FAILED: " & What);
      end if;
   end Check;

   No_Fuses : constant Fuses_T := (others => 0);

   --  Plan on a channel; the result's three parts
   Words    : Words_T;
   Expected : Integer;
   Accepted : Boolean;
   Dref     : Dref_T;
   Mul      : Mul_T;

   procedure Refused (Channel : Channel_T; Millivolts : Integer;
                      Fuses : Fuses_T; What : String)
   is
      Before : constant Words_T := (Ldo => 16#1234_5678#, Ana => 16#9ABC_DEF0#);
   begin
      Plan (Channel, Millivolts, Fuses, Before, Words, Expected, Accepted);
      Check (not Accepted and then Words = Before, What & ": refused, the words read kept");
   end Refused;

begin
   --  the PMU's ext_ldo pairs in the order {0, 3, 1, 4}
   Check (Ldo_Address (1) = 16#5011_51B8# and Ana_Address (1) = 16#5011_51BC#, "VO1 at P0_0P1A");
   Check (Ldo_Address (2) = 16#5011_51D0# and Ana_Address (2) = 16#5011_51D4#, "VO2 at P1_0P1A");
   Check (Ldo_Address (3) = 16#5011_51C0# and Ana_Address (3) = 16#5011_51C4#, "VO3 at P0_0P2A");
   Check (Ldo_Address (4) = 16#5011_51D8# and Ana_Address (4) = 16#5011_51DC#, "VO4 at P1_0P2A");

   --  the reference's two slopes and the multiplier, untrimmed
   Check (Output (2, 0, 0, No_Fuses) = 500 * 80_000, "dref 0 mul 0: 500 mV");
   Check (Output (2, 8, 0, No_Fuses) = 900 * 80_000, "dref 8: 900 mV");
   Check (Output (2, 9, 0, No_Fuses) = 1_000 * 80_000, "dref 9: 1000 mV");
   Check (Output (2, 15, 7, No_Fuses) = 4_400 * 80_000, "dref 15 mul 7: 4400 mV, the highest");

   --  ESP-IDF's search: the first nearest
   Code (2, 1_800, No_Fuses, Dref, Mul);
   Check (Dref = 6 and Mul = 5, "1800 mV: dref 6 mul 5, the first exact");
   Code (3, 2_500, No_Fuses, Dref, Mul);
   Check (Dref = 9 and Mul = 6, "2500 mV: dref 9 mul 6");
   Code (2, 1_900, No_Fuses, Dref, Mul);
   Check (abs (Output (2, Dref, Mul, No_Fuses) - 1_900 * 80_000) <= 13 * 80_000,
          "1900 mV: within 12.5 mV");

   --  the PSRAM's supply at 1800 mV, untrimmed: accepted, words built
   Plan (2, 1_800, No_Fuses, (Ldo => 16#0000_4E01#, Ana => 16#FFFF_FFFF#),
         Words, Expected, Accepted);
   Check (Accepted and Expected = 1_800, "VO2 1800: accepted, 1800 expected");
   Check (Words.Ldo = 16#0000_0181#, "VO2: tieh and tieh_sel cleared, xpd and force_tieh_sel set, the rest kept");
   Check (Words.Ana = (16#007F_FFFF# or 16#6000_0000# or Shift_Left (5, 23)
                       or 16#0400_0000# or 16#0800_0000#),
          "VO2: dref 6, mul 5, en_vdet set, en_cur_lim and the low bits kept");

   --  the D-PHY's at 2500 mV
   Plan (3, 2_500, No_Fuses, (Ldo => 0, Ana => 0), Words, Expected, Accepted);
   Check (Accepted and Expected = 2_500
          and Words.Ana = (16#9000_0000# or Shift_Left (6, 23) or 16#0400_0000#)
          and Words.Ldo = 16#180#, "VO3 2500: dref 9 mul 6");

   --  the windows
   Refused (2, 2_500, No_Fuses, "VO2 at 2500 mV");
   Refused (2, 1_650, No_Fuses, "VO2 at 1650 mV");
   Refused (2, 3_300, No_Fuses, "VO2 at the rail's 3300 mV");
   Refused (3, 1_800, No_Fuses, "VO3 at 1800 mV");
   Refused (3, 2_700, No_Fuses, "VO3 at 2700 mV");
   Refused (1, 1_800, No_Fuses, "VO1: not ours");
   Refused (4, 2_500, No_Fuses, "VO4: not ours");
   Check (In_Window (2, 1_700) and In_Window (2, 1_950) and not In_Window (2, 1_951),
          "VO2's window 1700 .. 1950");
   Check (In_Window (3, 2_400) and In_Window (3, 2_600) and not In_Window (3, 2_399),
          "VO3's window 2400 .. 2600");

   --  the eFuse's own code of VO2 at 1800 mV, block version 1 (minor 1)
   declare
      Fused : constant Fuses_T :=
        (Sys_2 => 16#A000_0100#, Sys_3 => Shift_Left (3, 3), Sys_4 => 0);
      Wild  : constant Fuses_T :=
        (Sys_2 => 16#F000_0100#, Sys_3 => Shift_Left (7, 3), Sys_4 => 0);
      Old   : constant Fuses_T :=
        (Sys_2 => 16#A000_0000#, Sys_3 => Shift_Left (3, 3), Sys_4 => 0);
   begin
      Code (2, 1_800, Fused, Dref, Mul);
      Check (Dref = 10 and Mul = 3, "VO2 1800: the eFuse's dref 10 mul 3");
      Plan (2, 1_800, Fused, (others => 0), Words, Expected, Accepted);
      Check (Accepted and Expected = 1_925, "the eFuse's code: 1925 mV, inside the window");
      Refused (2, 1_800, Wild, "an eFuse code of 4400 mV");
      Code (2, 1_800, Old, Dref, Mul);
      Check (Dref = 6 and Mul = 5, "block version 0: the eFuse's code not taken");
      Code (2, 1_900, Fused, Dref, Mul);
      Check (Dref /= 10 or Mul /= 3, "the eFuse's code at 1800 mV only");
   end;

   --  VO3's trims: K 0x05 is +5 over 975, so 0.980; Vos and C 0
   declare
      Trim : constant Fuses_T :=
        (Sys_2 => 16#0000_0100#, Sys_3 => Shift_Left (5, 6), Sys_4 => 0);
      Negative : constant Fuses_T :=
        (Sys_2 => 16#0000_0100#,
         Sys_3 => Shift_Left (16#85#, 6) or Shift_Left (16#21#, 14), Sys_4 => 0);
   begin
      Check (Output (3, 9, 6, Trim) = 20 * 980 * 10_000, "VO3 trimmed by K 980");
      Check (Output (2, 9, 6, Trim) = 2_500 * 80_000, "VO2 takes no K, Vos, C");
      Check (Output (3, 9, 6, Negative) = (20 * 970 + 20 * (-4)) * 10_000,
             "VO3 K 0x85 is 975 - 5, Vos 0x21 is -1 - 3");
      Plan (3, 2_500, Trim, (others => 0), Words, Expected, Accepted);
      --  the codes near 2500 mV x 0.980: 2450 (dref 9 mul 6) and 2548
      --  (dref 12 mul 4), the second nearer
      Check (Accepted and Expected = 2_548, "VO3 2500 trimmed: 2548 mV, the nearest code");
   end;

   Ada.Text_IO.Put_Line ("esp32p4_ldo_test:" & Checks'Image & " checks,"
                         & Failures'Image & " failures");
   if Failures /= 0 then
      Ada.Text_IO.Put_Line ("FAILED");
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
   end if;
end ESP32P4_LDO_Test;
