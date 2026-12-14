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
--  Net_Box's ARP entries, nothing else.

with Interfaces; use Interfaces;

package ESP32P4_Clock is

   --  The count's source taken at the box's start
   procedure Start;

   --  Milliseconds since Start, never decreasing
   function Milliseconds return Unsigned_64;

   --  The count's source: "systimer", or "mcycle" where the system timer
   --  did not move at Start
   function Source return String;

   --  The HP core's cycle counter (mcycle), to compare with Milliseconds
   function Core_Cycles return Unsigned_64;

end ESP32P4_Clock;
