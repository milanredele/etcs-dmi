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

with ESP32P4_Board;
with ESP32P4_CPU_Clock;
with ESP32P4_DMI_Link;
with Mem_C;
pragma Unreferenced (Mem_C);  --  memcpy and memset, ahead of the runtime's

procedure ESP32P4_Link_Main is
begin
   --  the cores on their PLL before the box takes its first time (Run
   --  stops the watchdogs again: harmless)
   ESP32P4_Board.Stop_Boot_Watchdogs;
   ESP32P4_CPU_Clock.Start;
   ESP32P4_Board.Put_Line (ESP32P4_CPU_Clock.Report);
   ESP32P4_DMI_Link.Run;
end ESP32P4_Link_Main;
