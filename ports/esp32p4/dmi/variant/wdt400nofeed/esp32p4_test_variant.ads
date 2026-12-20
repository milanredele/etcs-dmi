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

--  The box's test variant wdt400nofeed (ESP32P4_TEST=wdt400nofeed, never
--  a shipped program): the variant wdt400 (400 / 200 / 200 / 100 MHz, the
--  supply switched) whose loop never feeds the RTC watchdog
--  (ESP32P4_DMI_Link): the time from the loop's arm to the reset.

package ESP32P4_Test_Variant is

   pragma Pure;

   Name : constant String := "wdt400nofeed";

   Overwrite_Guard    : constant Boolean := False;
   Raise_Exception    : constant Boolean := False;
   Touch_Before_First : constant Boolean := False;

end ESP32P4_Test_Variant;
