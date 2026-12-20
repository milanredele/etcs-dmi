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

--  A test variant of the link program (ESP32P4_TEST=haltpanel, never
--  shipped): the display's start is taken as failed in every run, after
--  the panel's sequence (as a panel that never comes): on the board's
--  build a halt of the box at each start, so the box restarts for ever.
--  Every run, not once: nothing the program may write keeps a mark over
--  its own restart. The variants are told apart by Name
--  (ESP32P4_DMI_Link).

package ESP32P4_Test_Variant is

   Name : constant String := "haltpanel";

   Overwrite_Guard    : constant Boolean := False;
   Raise_Exception    : constant Boolean := False;
   Touch_Before_First : constant Boolean := False;

end ESP32P4_Test_Variant;
