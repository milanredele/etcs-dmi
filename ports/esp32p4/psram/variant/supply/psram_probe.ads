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

--  The psram program's variant supply (ESP32P4_TEST=supply, never a
--  shipped program; it builds only with ports/esp32p4/supply of the
--  package e8/esp32p4-supply present): the variant map after the HP
--  system's supply is switched to the DC/DC by that package's
--  ESP32P4_Supply_Chip.Switch (called, nothing of it changed here),
--  before the PSRAM's start, the core left on the ROM's crystal.

with PSRAM_Map;

package PSRAM_Probe is

   procedure Before_Start;
   procedure After_Start renames PSRAM_Map.Experiments;

   As_The_Box : constant Boolean := False;
   Takes_Over : constant Boolean := True;

end PSRAM_Probe;
