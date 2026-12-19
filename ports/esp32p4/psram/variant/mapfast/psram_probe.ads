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

--  The psram program's variant mapfast (ESP32P4_TEST=mapfast, never a
--  shipped program): the questions of PSRAM_Map.Experiments with the
--  core on its PLL as the box has it (ESP32P4_CPU_Clock.Start first: the
--  core at 320 MHz, the memory clock at 80 MHz).

with PSRAM_Map;

package PSRAM_Probe is

   procedure Before_Start is null;
   procedure After_Start renames PSRAM_Map.Experiments;

   As_The_Box : constant Boolean := True;
   Takes_Over : constant Boolean := True;

end PSRAM_Probe;
