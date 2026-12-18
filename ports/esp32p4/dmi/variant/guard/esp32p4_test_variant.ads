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

--  The test variants of the board's dmi and link programs, chosen by
--  ESP32P4_TEST (build.sh), one directory each: none, the shipped
--  programs (the default); guard,
--  the dmi program overwrites the guard below its stack after the
--  picture; raise, the dmi program raises after the picture (the
--  runtime's last chance handler); touch, the box queues a driver's
--  action before the on-board's first frame (run.sh link).

package ESP32P4_Test_Variant is

   Name : constant String := "guard";

   Overwrite_Guard    : constant Boolean := True;
   Raise_Exception    : constant Boolean := False;
   Touch_Before_First : constant Boolean := False;

end ESP32P4_Test_Variant;
