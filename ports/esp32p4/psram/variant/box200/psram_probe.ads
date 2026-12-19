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

--  The psram program's variant box200 (ESP32P4_TEST=box200, never a
--  shipped program): the variant box with the bus at 200 MHz (the MPLL's
--  400 MHz by 2, the latency codes of 200 MHz) asked of the one
--  Use_Rate of ESP32P4_PSRAM.Start, the fallback as built.

with PSRAM_Map;

package PSRAM_Probe is

   procedure Before_Start;
   procedure After_Start (Passes : Positive := 10) renames PSRAM_Map.As_Started;

   As_The_Box : constant Boolean := True;
   Takes_Over : constant Boolean := True;

end PSRAM_Probe;
