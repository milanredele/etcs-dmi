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

--  The DMI box's watchdog on the chip: the RTC watchdog (RWDT, the LP
--  watchdog at 0x5011_6000, [TRM] Table 9.3-2; why this one, and its
--  words, in ESP32P4_Watchdog_Plan). A halt that does not know itself (a
--  core parked by a trap that could not restart it, a loop outside the
--  box's loop, both of the clock's counters standing) ends in the chip's
--  system reset when the box's loop stops feeding it (the user's decision
--  of 2026-12-18: a restart on every halt of the box). Entry points, in
--  the program's order: Arm with the start's time right after
--  ESP32P4_Board.Stop_Boot_Watchdogs, Arm again with the loop's time
--  when the loop begins, then Feed once a cycle.

with Interfaces;

package ESP32P4_Watchdog is

   --  The RWDT stopped, its stage 1 set to Ms of the slow clock with the
   --  system reset, fed, then enabled; its registers locked again
   procedure Arm (Ms : Positive);

   --  The RWDT back to its stage 0, its count from 0
   procedure Feed;

   --  RTC_WDT_CONFIG0_REG and the stage 1's count as read, for a line
   function Config return Interfaces.Unsigned_32;
   function Stage_1 return Interfaces.Unsigned_32;

end ESP32P4_Watchdog;
