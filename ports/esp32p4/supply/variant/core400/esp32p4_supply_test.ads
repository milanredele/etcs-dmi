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

--  The supply probe's test variant core400: the core at 400 MHz with the
--  memory and system clocks at 200 and the APB at 100 (ESP-IDF's figures
--  for 400 MHz), the supply as the ROM leaves it, restarted by the RTC
--  watchdog again and again (its twin switch400 with the supply switched).

package ESP32P4_Supply_Test is

   pragma Pure;

   Rate_MHz : constant := 400;
   Mem_MHz  : constant := 200;
   Switch   : constant Boolean := False;
   Repeat   : constant Boolean := True;

end ESP32P4_Supply_Test;
