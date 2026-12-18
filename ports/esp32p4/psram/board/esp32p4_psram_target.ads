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

--  The psram program on the chip (ESP32P4_HOST=board; its twin under
--  ../emulator, the project's default): the device is spoken to and
--  the whole PSRAM tested, the uncached view tried.

package ESP32P4_PSRAM_Target is

   pragma Pure;

   Name : constant String := "board";

   --  The device answers the controller's commands
   On_Chip : constant Boolean := True;

   --  The bytes the memory test covers
   Test_Bytes : constant := 32 * 2**20;

   --  The controller's core clock: its source (PSRAM_CLK_SRC_SEL: 0 the
   --  40 MHz crystal, 2 the SPLL's 480 MHz) and its divisor less one;
   --  the bus is half the core clock: 30 MHz, the SPLL / 8, which passed
   --  the memory test over the 32 MB on the chip (2026-12-18; README, The
   --  external RAM); at 40 MHz (/ 6) the cache's first access hung: above
   --  it ESP-IDF tunes the read timing
   Core_Source  : constant := 2;
   Core_Div_Num : constant := 7;
   Bus_MHz      : constant := 480 / (Core_Div_Num + 1) / 2;

end ESP32P4_PSRAM_Target;
