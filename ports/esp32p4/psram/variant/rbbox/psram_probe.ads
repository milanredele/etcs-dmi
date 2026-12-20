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

--  The psram program's variant rbbox (ESP32P4_TEST=rbbox, never a
--  shipped program): the program's own memory test (the 32 MB through
--  the cache and the uncached view) with the clocks started as the box
--  starts them (ESP32P4_CPU_Clock.Start first), at the rate built in
--  as its guard lets it through.

package PSRAM_Probe is

   procedure Before_Start is null;
   procedure After_Start is null;

   As_The_Box : constant Boolean := True;
   Takes_Over : constant Boolean := False;

end PSRAM_Probe;
