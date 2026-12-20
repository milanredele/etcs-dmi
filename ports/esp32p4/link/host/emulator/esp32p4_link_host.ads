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

--  What the DMI's box does under the emulator (the default of
--  ESP32P4_HOST; the chip's twin in ../board): a display that did not
--  start is a line and the box runs on without a picture, since the
--  emulator has a panel only when run.sh link co-simulates one; a bench
--  without a panel runs this build.

package ESP32P4_Link_Host is

   Name : constant String := "emulator";

   Panel_Required : constant Boolean := False;

end ESP32P4_Link_Host;
