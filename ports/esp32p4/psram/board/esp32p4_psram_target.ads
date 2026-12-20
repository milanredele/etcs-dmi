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

with ESP32P4_PSRAM_Tuning; use ESP32P4_PSRAM_Tuning;

package ESP32P4_PSRAM_Target is

   pragma Pure;

   Name : constant String := "board";

   --  The device answers the controller's commands
   On_Chip : constant Boolean := True;

   --  The bytes the memory test covers
   Test_Bytes : constant := 32 * 2**20;

   --  The bus's rate after the device's start (ESP32P4_PSRAM.Use_Rate):
   --  200 MHz, the device's and ESP-IDF's, the MPLL at 400 MHz undivided
   --  as the core clock, the bus divided by 2, the DLL on, the device's
   --  latency codes of 200 MHz, the read timing scanned (README, The
   --  external RAM); refused by ESP32P4_PSRAM_Tuning.Guarded below a
   --  memory clock of 50 MHz (the ROM's 20 MHz among them), where the
   --  cache's write burst would land late
   Rate : constant Rate_T :=
     (Source => 1, Core_Div => 1, Bus_Div => 2, DLL => True, Tuned => True,
      Extra => 0, Fast => True);

   --  The rate when Rate's scan has no margin: 30 MHz, the SPLL / 8 as
   --  the core clock, half of it the bus, untuned, which passed the
   --  memory test over the 32 MB on the chip (2026-12-18)
   Fallback : constant Rate_T :=
     (Source => 2, Core_Div => 8, Bus_Div => 2, DLL => False, Tuned => False,
      Extra => 0, Fast => False);

end ESP32P4_PSRAM_Target;
