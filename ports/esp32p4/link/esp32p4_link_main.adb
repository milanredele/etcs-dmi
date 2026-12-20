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

--  The DMI's box on the ESP32-P4 with its link to the on-board over its
--  own Ethernet (ESP32P4_DMI_Link): its code executed in place from flash
--  as the picture program's (ports/esp32p4/dmi/esp32p4_dmi_start.S maps
--  it before the elaboration). ports/esp32p4/run.sh link runs it under
--  the emulator with a host program as its on-board.

with ESP32P4_DMI_Link;
with ESP32P4_Start;
with ESP32P4_Test_Variant;
with ESP32P4_Watchdog_Plan;
with Mem_C;
pragma Unreferenced (Mem_C);  --  memcpy and memset, ahead of the runtime's

procedure ESP32P4_Link_Main is
begin
   --  the boot's watchdogs stopped and the box's armed for its start
   --  (the user's decision of 2026-12-18: a restart on every halt of the
   --  box), the supply switched, then the cores on their PLL before the
   --  box takes its first time (ESP32P4_Start)
   --  the variant's name is known in each build by design (one build per
   --  variant, as a Boolean flag of the variant would be, which GNAT does
   --  not flag): the warning that the condition is constant is off here
   pragma Warnings (Off, "condition is always");
   if ESP32P4_Test_Variant.Name = "mem107" then
      --  a test's variant only: the memory clock at 320 / 3 MHz, the
      --  supply as the ROM leaves it (the VDMA's reads against the
      --  core's at a faster memory clock)
      ESP32P4_Start.Start_Unswitched (320, 107, ESP32P4_Watchdog_Plan.Start_Ms);
   elsif ESP32P4_Test_Variant.Name = "wdt400"
     or else ESP32P4_Test_Variant.Name = "wdt400nofeed"
   then
      --  a test's variant only: the box at 400 / 200 / 200 / 100 MHz with
      --  the supply switched, the rates ESP-IDF runs the chip at
      ESP32P4_Start.Start (400, 200, ESP32P4_Watchdog_Plan.Start_Ms);
   else
      ESP32P4_Start.Start (Arm_Ms => ESP32P4_Watchdog_Plan.Start_Ms);
   end if;
   pragma Warnings (On, "condition is always");
   ESP32P4_Start.Put_Report;
   ESP32P4_DMI_Link.Run;
end ESP32P4_Link_Main;
