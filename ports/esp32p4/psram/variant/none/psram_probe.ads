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

--  The test variants of the psram program, chosen by ESP32P4_TEST
--  (build.sh), one directory each: none, the program as it is (the
--  default: nothing done around the PSRAM's start); rom, the stack the
--  ROM's two SPI functions use below their caller measured over the
--  start, their first instructions printed and the rate after a restart
--  (variant/rom).

package PSRAM_Probe is

   --  Called right before and right after ESP32P4_PSRAM.Start
   procedure Before_Start is null;
   procedure After_Start is null;

end PSRAM_Probe;
