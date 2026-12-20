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

--  A test variant of the link program (ESP32P4_TEST=haltcache, never
--  shipped): twelve seconds after the box is ready, the panel's whole
--  frame drawn again with its write-back's operations given up after one
--  read of the control register (ESP32P4_Cache.Cut_Next): a write-back
--  that does not end, a halt of the box (its line, then the restart),
--  once in each run. The variants are told apart by Name
--  (ESP32P4_DMI_Link).

package ESP32P4_Test_Variant is

   Name : constant String := "haltcache";

   Overwrite_Guard    : constant Boolean := False;
   Raise_Exception    : constant Boolean := False;
   Touch_Before_First : constant Boolean := False;

end ESP32P4_Test_Variant;
