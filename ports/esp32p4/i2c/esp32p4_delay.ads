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

--  The waits of the I2C program, by the HP core's cycle counter mcycle
--  at Core_Hz: the rate the ROM leaves the core at, the 40 MHz crystal
--  (README, On the board, 2026-12-18); the program starts no PLL. A
--  program that starts the core's PLL first must give its rate here, or
--  every wait shortens by the PLL's factor (the panel's resets among
--  them). Under the emulator mcycle counts instructions: a wait there is
--  Core_Hz instructions a second, not time.

with Interfaces; use Interfaces;

package ESP32P4_Delay is

   Core_Hz : constant := 40_000_000;

   --  mcycle, 64 bits
   function Cycles return Unsigned_64;

   procedure Wait_Ms (Ms : Natural);

end ESP32P4_Delay;
