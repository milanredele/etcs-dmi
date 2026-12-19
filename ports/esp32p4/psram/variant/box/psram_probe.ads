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

--  The psram program's variant box (ESP32P4_TEST=box, never a shipped
--  program): the program starts as the box does (ESP32P4_CPU_Clock.Start,
--  ESP32P4_Clock.Start, one ESP32P4_PSRAM.Start with its one Use_Rate)
--  and tests the 32 MB through the cache at that point, ten passes, then
--  once through the uncached view (PSRAM_Map.As_Started).

with PSRAM_Map;

package PSRAM_Probe is

   procedure Before_Start is null;
   procedure After_Start (Passes : Positive := 10) renames PSRAM_Map.As_Started;

   As_The_Box : constant Boolean := True;
   Takes_Over : constant Boolean := True;

end PSRAM_Probe;
