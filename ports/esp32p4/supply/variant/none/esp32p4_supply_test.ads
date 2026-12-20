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

--  The supply probe's test variant (ESP32P4_TEST): none, the supply read
--  only, the core switched as the box switches it (its twins: mem107,
--  the memory clock at 320 / 3 MHz; switch, the supply's switch to the
--  DCDC by ESP32P4_Supply_Chip, never run before the user's approval).

with ESP32P4_Clock_Plan;

package ESP32P4_Supply_Test is

   --  The core's rate and the memory clock's bound given to
   --  ESP32P4_CPU_Clock.Start
   --  (the rates the ROM's supply carries: this variant does not switch)
   Rate_MHz : constant := ESP32P4_Clock_Plan.Unswitched_Max_CPU_MHz;
   Mem_MHz  : constant := ESP32P4_Clock_Plan.Unswitched_Max_Mem_MHz;

   --  Whether the supply is switched to the DCDC before the core's clock
   Switch : constant Boolean := False;

   --  Whether the probe ends in the RTC watchdog's system reset, 300 ms
   --  after its last line, to start again (rst:0x10): many starts in one
   --  read of the board
   Repeat : constant Boolean := False;

end ESP32P4_Supply_Test;
