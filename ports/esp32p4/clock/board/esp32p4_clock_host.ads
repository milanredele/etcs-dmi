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
--  the ESP32-P4 itself (ESP32P4_HOST "board", given by the board's runs;
--  the emulator's twin is ports/esp32p4/clock/emulator). On the chip both
--  counters come from the one crystal: the system timer slower or faster
--  than the cycles beyond the tolerance is a fault too.

with ESP32P4_Clock_Check;
with ESP32P4_Watchdog_Plan;

package ESP32P4_Clock_Host is

   Name : constant String := "board";

   Tolerance_Percent : constant :=
     ESP32P4_Clock_Check.Board_Tolerance_Percent;

   --  The share of the rate measured at the start that the check takes
   Rate_Percent : constant := 100;

   --  The box's watchdog between two feeds: the proposal
   Watchdog_Ms : constant := ESP32P4_Watchdog_Plan.Box_Ms;

end ESP32P4_Clock_Host;
