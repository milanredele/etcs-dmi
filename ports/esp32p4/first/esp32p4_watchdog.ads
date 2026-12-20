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
   --  system reset, enabled, then fed; its registers locked again
   procedure Arm (Ms : Positive);

   --  The RWDT back to its stage 0, its count from 0
   procedure Feed;

   --  RTC_WDT_CONFIG0_REG and the stage 1's count as read, for a line
   function Config return Interfaces.Unsigned_32;
   function Stage_1 return Interfaces.Unsigned_32;

   --  The system timer's count as latched (SYSTIMER unit 0, 16 MHz from
   --  the crystal; its registers as ESP32P4_Clock of ports/esp32p4/link
   --  names them), 0 when no value is latched in a bounded wait
   function Ticks return Interfaces.Unsigned_64;

   --  The system timer's ticks from the last but one Arm to the last (0
   --  before the second Arm), for the line of the box's loop
   function Between_Arms return Interfaces.Unsigned_64;

   --  A test's control only, never called by a program's default: the
   --  RWDT armed for Ms with Stage_1's action (ESP32P4_Watchdog_Plan:
   --  Interrupt sees a stage's end without a reset), fed while it is
   --  stopped (Fed_Stopped) or after its enable
   procedure Arm_Test
     (Ms          : Positive;
      Stage_1     : Interfaces.Unsigned_32;
      Fed_Stopped : Boolean);

   --  A test's control only: the RWDT stopped, its configuration kept
   procedure Stop;

   --  A test's control only: whether RTC_WDT_RWDT_INT_RAW is set, and its
   --  clear
   function Interrupted return Boolean;
   procedure Clear_Interrupt;

end ESP32P4_Watchdog;
