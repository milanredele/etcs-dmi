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

--  The supply probe's test variant switch: the supply switched to the
--  DCDC by ESP32P4_Supply_Chip (the user's approval of 2026-12-19, a
--  test variant only), then the core as the box switches it, once.

package ESP32P4_Supply_Test is

   pragma Pure;

   Rate_MHz : constant := 320;
   Mem_MHz  : constant := 100;
   Switch   : constant Boolean := True;
   Repeat   : constant Boolean := False;

end ESP32P4_Supply_Test;
