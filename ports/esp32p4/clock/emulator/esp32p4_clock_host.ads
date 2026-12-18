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

--  What the clock's cross-check takes from the machine it runs on: here
--  Espressif's ESP Emulator (the projects' default, ESP32P4_HOST
--  "emulator"; the board's twin is ports/esp32p4/clock/board). Under the
--  emulator the system timer follows the host's time and the cycle
--  counter the instructions, whose rate against that time changes with
--  the code translated and the host's load: only a standing timer is a
--  fault there.

with ESP32P4_Clock_Check;

package ESP32P4_Clock_Host is

   Name : constant String := "emulator";

   Tolerance_Percent : constant := ESP32P4_Clock_Check.Standing_Only;

   --  The share of the rate measured at the start that the check takes
   Rate_Percent : constant := 100;

end ESP32P4_Clock_Host;
