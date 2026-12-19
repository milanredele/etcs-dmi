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

--  The supply's probe (ports/esp32p4/build.sh supply, run on the board by
--  ports/esp32p4/board.sh): the eFuse's calibration first, while the
--  ROM's watchdogs still run (a read that never ends is their reset, with
--  the ROM's reason, not a hang), then the PMU's supply and the brown-out
--  detector as the ROM leaves them, the core switched to the CPLL by
--  ESP32P4_CPU_Clock and the supply read again. Nothing of the supply is
--  written.
with ESP32P4_Board;       use ESP32P4_Board;
with ESP32P4_CPU_Clock;
with ESP32P4_Supply_Read; use ESP32P4_Supply_Read;
with ESP32P4_Supply_Chip;
with ESP32P4_Supply_Test;
with ESP32P4_Watchdog;
with Mem_C;
pragma Unreferenced (Mem_C);  --  memcpy and memset, ahead of the runtime's

procedure Supply_Main is
   Outcome : ESP32P4_Supply_Chip.Outcome_T;
begin
   Put_Line ("supply: the probe, the eFuse read before the watchdogs stop");
   Show_EFuse;
   Stop_Boot_Watchdogs;
   Show_PMU ("rom");
   Show_BOD ("rom");
   if ESP32P4_Supply_Test.Switch then
      ESP32P4_Supply_Chip.Switch (Outcome);
      Put_Line ("supply: switch: " & ESP32P4_Supply_Chip.Outcome_T'Image
                (Outcome));
      Show_PMU ("switched");
   end if;
   if ESP32P4_Supply_Test.Repeat then
      --  a hang at the clock's switch is the watchdog's reset too
      ESP32P4_Watchdog.Arm (1000);
   end if;
   ESP32P4_CPU_Clock.Start (ESP32P4_Supply_Test.Rate_MHz,
                            ESP32P4_Supply_Test.Mem_MHz);
   Put_Line (ESP32P4_CPU_Clock.Report);
   Show_PMU ("cpll");
   Show_BOD ("cpll");
   Put_Line ("supply: done");
   if ESP32P4_Supply_Test.Repeat then
      ESP32P4_Watchdog.Arm (300);
      loop
         null;
      end loop;
   end if;
   Idle;
end Supply_Main;
