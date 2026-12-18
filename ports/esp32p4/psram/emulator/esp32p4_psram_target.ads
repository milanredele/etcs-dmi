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

--  The psram program under Espressif's ESP Emulator
--  (ESP32P4_HOST=emulator, the default, ports/esp32p4/run.sh psram; its twin under
--  ../board): the emulator models no PSRAM controller and gives the
--  memory at once, so no command goes to the device; the uncached view,
--  a bus fault there for the flash's, is not tried.

with ESP32P4_PSRAM_Tuning; use ESP32P4_PSRAM_Tuning;

package ESP32P4_PSRAM_Target is

   pragma Pure;

   Name : constant String := "emulator";

   --  The device answers the controller's commands
   On_Chip : constant Boolean := False;

   --  The bytes the memory test covers
   --  bytes: the emulator's PSRAM as run.sh starts it holds 16 MB (above
   --  0x4900_0000 a word written reads 0)
   Test_Bytes : constant := 16 * 2**20;

   --  The bus's rate (the board's twin explains): the crystal, a bus of
   --  20 MHz, untuned (the emulator models no controller)
   Rate     : constant Rate_T := (others => <>);
   Fallback : constant Rate_T := (others => <>);

end ESP32P4_PSRAM_Target;
