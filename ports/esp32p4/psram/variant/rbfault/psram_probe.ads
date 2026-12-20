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

--  The psram program's variant rbfault (ESP32P4_TEST=rbfault, never a
--  shipped program): the control of the memory test's "0 differences":
--  the core left on the ROM's crystal (the memory clock at 20 MHz) and
--  the guard overridden (ESP32P4_PSRAM.Unguarded), so that the rate
--  built in, 200 MHz, is taken where the cache's write burst lands late;
--  the program's own test must count the differences.

package PSRAM_Probe is

   procedure Before_Start;
   procedure After_Start is null;

   As_The_Box : constant Boolean := False;
   Takes_Over : constant Boolean := False;

end PSRAM_Probe;
