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

--  The psram program's variant rb20 (ESP32P4_TEST=rb20, never a shipped
--  program): PSRAM_Map.Slip_Table with the core at 320 MHz and the
--  memory clock at 20 MHz (320 / 16): the memory clock the ROM leaves
--  (the crystal's 40 MHz by 2) with a fast core.

with PSRAM_Map;

package PSRAM_Probe is

   procedure Before_Start is null;
   procedure After_Start is new PSRAM_Map.Slip_Table (Core_MHz => 320, Mem_MHz => 20);

   As_The_Box : constant Boolean := False;
   Takes_Over : constant Boolean := True;

end PSRAM_Probe;
