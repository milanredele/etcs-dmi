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

--  The waits of the I2C program and of the panel's start, by the box's
--  clock (ESP32P4_Clock: the system timer, 16 MHz from the crystal,
--  whatever the core's clock), and the core's rate as that clock
--  measured it against the timer at its start (320 MHz on the chip
--  after ESP32P4_CPU_Clock.Start, 40 MHz on the crystal and under the
--  emulator, where mcycle counts instructions). ESP32P4_Clock.Start
--  comes before the first use.

with Interfaces; use Interfaces;

package ESP32P4_Delay is

   --  The core's cycles a second, as measured by ESP32P4_Clock
   function Core_Hz return Unsigned_64;

   --  mcycle, 64 bits
   function Cycles return Unsigned_64;

   procedure Wait_Ms (Ms : Natural);

end ESP32P4_Delay;
