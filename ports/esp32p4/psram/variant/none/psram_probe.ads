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

--  The test variants of the psram program, chosen by ESP32P4_TEST
--  (build.sh), one directory each: none, the program as it is (the
--  default: nothing done around the PSRAM's start); rom, the stack the
--  ROM's two SPI functions use below their caller measured over the
--  start, their first instructions printed and the rate after a restart
--  (variant/rom); map, mapfast, box and soak, the memory probe of
--  PSRAM_Map after the start (map the questions of the fault at 200 MHz
--  with the core on the ROM's crystal, mapfast the same with the core on
--  its PLL, box the 32 MB as the box starts, soak the same for minutes).

package PSRAM_Probe is

   --  Called right before and right after ESP32P4_PSRAM.Start
   procedure Before_Start is null;
   procedure After_Start is null;

   --  Whether the program starts as the box does: ESP32P4_CPU_Clock.Start
   --  first (the box's rates, ESP32P4_Clock_Plan.Target_CPU_MHz and
   --  Box_Max_Mem_MHz), so that the PSRAM's guard sees the box's memory
   --  clock and the rate built in is the one tested
   As_The_Box : constant Boolean := True;

   --  Whether After_Start never returns (the program's own test left out)
   Takes_Over : constant Boolean := False;

end PSRAM_Probe;
