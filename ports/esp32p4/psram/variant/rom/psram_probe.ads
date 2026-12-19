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

--  The psram program's variant rom (ESP32P4_TEST=rom, never a shipped
--  program): the ROM's esp_rom_spi_set_op_mode and esp_rom_spi_cmd_config
--  are reached through a wrapper of this unit (the project's linker gives
--  the ROM's addresses to other names), which paints 4 KB below its own
--  stack pointer, calls the ROM and finds the deepest word overwritten:
--  the bytes the ROM's function uses below its caller, over every
--  command of ESP32P4_PSRAM.Start on the chip, over the start's four
--  shapes of command called directly under the emulator (whose program
--  sends none). Then the core's rate, the ROM's jump table and the first
--  bytes of both functions (the whole ROM under the emulator) on UART0,
--  and on the chip a restart (ESP32P4_Board.Restart), again and again:
--  every boot after the first is one after a software reset.

package PSRAM_Probe is

   --  Called right before and right after ESP32P4_PSRAM.Start
   procedure Before_Start;
   procedure After_Start;

   --  The core left on the ROM's crystal
   As_The_Box : constant Boolean := False;
   Takes_Over : constant Boolean := False;

end PSRAM_Probe;
