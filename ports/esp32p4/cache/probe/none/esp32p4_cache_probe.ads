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

--  The probe of ESP32P4_Cache in a shipped build: nothing before a frame
--  is drawn, the frames written back. The test variants' probes are the
--  directories beside this one (red: the frame read back through the
--  uncached view before and after a write-back; off: the frames' write-
--  backs left out, the control of the last write's test)

with ESP32P4_Cache_Plan;

package ESP32P4_Cache_Probe is

   Name : constant String := "none";

   Write_Back_Frames : constant Boolean := True;

   procedure Before_Draw (Range_Of : ESP32P4_Cache_Plan.Range_T) is null;

end ESP32P4_Cache_Probe;
