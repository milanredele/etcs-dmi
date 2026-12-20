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

--  What the DMI's box does on the chip that it does not under the
--  emulator (ESP32P4_HOST=board; the twin in ../emulator): a display
--  that did not start is a halt of the box (the user's decision of
--  2026-12-20: a line and the restart; a box without its panel restarts
--  for ever).

package ESP32P4_Link_Host is

   Name : constant String := "board";

   Panel_Required : constant Boolean := True;

end ESP32P4_Link_Host;
