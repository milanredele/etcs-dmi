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

--  The psram program on the chip (ESP32P4_TARGET=board, the project's
--  default; its twin under ../emulator): the device is spoken to and
--  the whole PSRAM tested, the uncached view tried.

package ESP32P4_PSRAM_Target is

   pragma Pure;

   Name : constant String := "board";

   --  The device answers the controller's commands
   On_Chip : constant Boolean := True;

   --  The bytes the memory test covers
   Test_Bytes : constant := 32 * 2**20;

end ESP32P4_PSRAM_Target;
