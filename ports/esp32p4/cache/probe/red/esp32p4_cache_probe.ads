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

--  The probe of a test variant (wbred): before the first frame is drawn,
--  a pattern written over the frame's range through the cache as Draw
--  writes, written back and read through the uncached view (its control:
--  0 differences); then its complement written through the cache and
--  read through the uncached view before any write-back (how many bytes
--  are still only in the caches, and where), and after a write-back of
--  the range (0); then a third pattern written back by the L2 cache's
--  operation alone (what the L1 data cache still holds), then by both;
--  each count on UART0. The frames are written back.

with ESP32P4_Cache_Plan;

package ESP32P4_Cache_Probe is

   Name : constant String := "red";

   Write_Back_Frames : constant Boolean := True;

   procedure Before_Draw (Range_Of : ESP32P4_Cache_Plan.Range_T);

end ESP32P4_Cache_Probe;
