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

--  The DMI's box's milliseconds since its start: what DMI_Core.Tick and
--  Net_Box are given. One clock source, the on-board's (the user,
--  2026-12-11): the box compares this count with no clock of the
--  on-board's and takes no start value from anywhere; it measures the
--  time since the last message (DMI_Core's silence bound) and the ages of
--  Net_Box's ARP entries, nothing else. The count is the system timer's;
--  its own health is checked against the core's cycle counter at every
--  read (ESP32P4_Clock_Check, B11055): a timer that stands, or runs slow
--  or fast beyond the tolerance, is a fault of the box's clock, latched,
--  after which the count goes on by the cycle counter so that time still
--  moves. Entry points: Start once, after ESP32P4_CPU_Clock.Start; then
--  Milliseconds at will, Fault after it.

with Interfaces; use Interfaces;

package ESP32P4_Clock is

   --  The system timer started and the core's rate measured against it
   --  over a stretch; a timer that does not move is a fault from here,
   --  and on the chip a rate off the rate set (ESP32P4_CPU_Clock.CPU_MHz)
   --  beyond the tolerance too; neither counter moving within a
   --  bounded wait restarts the chip (ESP32P4_Board.Restart)
   procedure Start;

   --  Milliseconds since Start, never decreasing
   function Milliseconds return Unsigned_64;

   --  The count's source: "systimer", or "mcycle" after a fault
   function Source return String;

   --  The HP core's cycle counter (mcycle), to compare with Milliseconds
   function Core_Cycles return Unsigned_64;

   --  The core's cycles per millisecond measured at Start (the rate set
   --  by ESP32P4_CPU_Clock where the timer did not move)
   function Cycles_Per_Ms return Unsigned_64;

   --  A fault of the box's clock found, latched until the next start
   function Fault return Boolean;

   --  What was found ("none", "standing", "slow", "fast") and the ticks
   --  and cycles of the stretch judged
   function Fault_Text return String;

   --  Where Start found the program to run and the tolerance it judges
   --  with: "the chip within 5 %" (the rate at Start against the rate
   --  set, and every window), or "the emulator within 0 %" (a standing
   --  timer only; the fault's build: 5 %)
   function Judged_As return String;

end ESP32P4_Clock;
