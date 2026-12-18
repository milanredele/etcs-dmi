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

--  A test of the box's reaction to a fault of its clock under the
--  emulator (ESP32P4_HOST "fault"; the default is
--  ports/esp32p4/clock/emulator): the board's judgement, with the rate
--  measured at the start taken at half its value, so that the timer
--  runs twice as fast as the cycles say and the box finds the fault at
--  the end of its first window and shows its failure picture
--  (ports/esp32p4/README.md, The clock).

with ESP32P4_Clock_Check;

package ESP32P4_Clock_Host is

   Name : constant String := "emulator, the test of a fault";

   Tolerance_Percent : constant :=
     ESP32P4_Clock_Check.Board_Tolerance_Percent;

   Rate_Percent : constant := 50;

   --  The box's watchdog between two feeds: the emulator's
   Watchdog_Ms : constant := 10_000;

end ESP32P4_Clock_Host;
