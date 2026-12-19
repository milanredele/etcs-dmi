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

--  The PSRAM's memory probe on the chip (the psram program's variants
--  map, mapfast, box and soak; never a part of the box): the pattern of
--  ESP32P4_PSRAM_Tuning.Pattern_Word written and read through the cache
--  (0x4800_0000), the uncached view (0x8800_0000) or the command side
--  (MSPI1, 64 B a command), each read compared line by line (64 B). A
--  check prints, for its first differing lines, a map of the line's 32
--  beats of 16 bits (each wrong beat by its index and where its value
--  belongs, as a distance in bytes from the beat: "=" the beat read just
--  before it, "?" with the value when it belongs nowhere), then the
--  counts: the lines that differ, the bytes, the bytes by their position
--  in the line (0 .. 63), the lines by their position in a 2 KB page of
--  the device (0 .. 31) and the distances most found. Every rate change
--  comes after the cache is emptied of the region (2 MB read elsewhere),
--  every step under the RTC watchdog (a hang ends in a reset, the ROM's
--  rst: line), and the program ends in a line.

package PSRAM_Map is

   --  The questions of the fault at 200 MHz, one block of lines each
   procedure Experiments;

   --  The test of the rate the start took, as the box starts (the
   --  variant box: ESP32P4_CPU_Clock.Start first, one ESP32P4_PSRAM.Start
   --  with one Use_Rate): the 32 MB through the cache, Passes times
   procedure As_Started (Passes : Positive);

   --  As_Started's test repeated for Minutes, the counts each half minute
   procedure Soak (Minutes : Positive);

end PSRAM_Map;
