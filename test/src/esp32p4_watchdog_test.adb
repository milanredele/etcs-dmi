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

--  The host's test of the DMI box's watchdog arithmetic
--  (ports/esp32p4/clock/esp32p4_watchdog_plan): a stage's count for a
--  time at the slow clock, the time back from a count, the key, and the
--  configuration's words armed and stopped from the values the chip held
--  (the ROM's, read on the chip on 2026-12-18, and the box's own). Prints
--  the counts; exit status 1 on a failure.

with Ada.Command_Line;
with Ada.Text_IO;
with ESP32P4_Watchdog_Plan; use ESP32P4_Watchdog_Plan;
with Interfaces;            use Interfaces;

procedure ESP32P4_Watchdog_Test is

   Checks, Failures : Natural := 0;

   procedure Check (OK : Boolean; What : String) is
   begin
      Checks := Checks + 1;
      if not OK then
         Failures := Failures + 1;
         Ada.Text_IO.Put_Line ("FAILED: " & What);
      end if;
   end Check;

   --  RTC_WDT_CONFIG0_REG as the ROM leaves it on the chip (the flash
   --  boot's protection, the reset lengths, 2026-12-18)
   ROM_Config : constant Unsigned_32 := 16#0001_3214#;

   procedure Test_Hold is
   begin
      Check (Hold (1_000, 150_000) = 150_000, "1 s at 150 kHz");
      Check (Hold (1_000, 119_000) = 119_000, "1 s at 119 kHz");
      Check (Hold (Box_Ms, Slow_Hz) = 119_000, "the box's time");
      Check (Hold (Start_Ms, Slow_Hz) = 357_000, "the start's time");
      Check (Hold (1, 119_000) = 119, "1 ms: 119 counts");
      Check (Hold (1, 999) = 1, "a part of a count rounded up");
      Check (Hold (1, 1) = 1, "the least count is 1");
      Check (Hold (Max_Ms, 1_000_000) = 60_000_000,
             "the longest time at the fastest clock fits 32 bits");
      Check (Time_Ms (119_000, 119_000) = 1_000, "119 000 counts: 1 s");
      Check (Time_Ms (150_000, 119_000) = 1_260,
             "150 000 counts at the measured 119 kHz: the 1260 ms seen");
      Check (Time_Ms (Hold (Box_Ms, 150_000), 119_000) = 1_260,
             "the box's time at the manual's 150 kHz on this chip");
      Check (Time_Ms (Hold (Box_Ms, Slow_Hz), 150_000) = 793,
             "the box's time on an RC at the manual's 150 kHz");
      Check (Time_Ms (Hold (Start_Ms, Slow_Hz), 150_000) = 2_380,
             "the start's time on an RC at 150 kHz: above the 850 ms seen");
   end Test_Hold;

   procedure Test_Words is
      A : constant Unsigned_32 := Armed (ROM_Config);
   begin
      Check (A =16#8801_2214#, "armed from the ROM's word: 0x88012214"
             & " as read back on the chip");
      Check ((A and Enable) /= 0, "armed: enabled");
      Check ((A and Flashboot) = 0, "armed: the flash boot's protection off");
      Check (Shift_Right (A, Stage_0_Low) mod 8 = No_Action,
             "stage 0: no action");
      Check (Shift_Right (A, Stage_1_Low) mod 8 = System_Reset,
             "stage 1: the system reset (4)");
      Check (Shift_Right (A, Stage_2_Low) mod 8 = No_Action
             and Shift_Right (A, Stage_3_Low) mod 8 = No_Action,
             "stages 2 and 3: no action");
      Check ((A and 16#0007_EFFF#) = (ROM_Config and 16#0007_EFFF#),
             "the reset lengths and the low bits kept");
      Check (Armed (A) = A, "armed twice: the same word");
      Check (Armed (16#FFFF_FFFF#) = 16#8807_EFFF#,
             "every other stage's action cleared");
      Check (Stopped (ROM_Config) = 16#0001_2214#, "stopped: no flash boot");
      Check (Stopped (A) = 16#0801_2214#,
             "stopped from armed: not enabled, the stages kept");
      Check (Armed (Stopped (A)) = A, "stopped then armed: armed");
      --  the watchdog probe's word: stage 1 the interrupt, the rest as A
      Check (Armed (ROM_Config, Interrupt) = 16#8201_2214#,
             "armed with the interrupt: 0x82012214 (the probe's word)");
      Check (Shift_Right (Armed (ROM_Config, Interrupt), Stage_1_Low) mod 8
               = Interrupt,
             "armed with the interrupt: stage 1's action 1");
      Check (Armed (Armed (ROM_Config, Interrupt)) = A,
             "the probe's word armed again: the box's word");
      Check (Armed (0, Interrupt) = 16#8200_0000#,
             "the interrupt from 0: enabled, stage 1's action 1 only");
   end Test_Words;

begin
   Test_Hold;
   Test_Words;
   Ada.Text_IO.Put_Line ("esp32p4_watchdog_test:" & Natural'Image (Checks)
                         & " checks," & Natural'Image (Failures)
                         & " failures");
   if Failures > 0 then
      Ada.Command_Line.Set_Exit_Status (1);
   end if;
end ESP32P4_Watchdog_Test;
