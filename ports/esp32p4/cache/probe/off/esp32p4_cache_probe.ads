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

--  The probe of a test variant (wboff): the frames' write-backs left
--  out, as before ESP32P4_Cache, so that the last write's test (the
--  picture program's) shows the fault it guards against

with ESP32P4_Cache_Plan;

package ESP32P4_Cache_Probe is

   Name : constant String := "off";

   Write_Back_Frames : constant Boolean := False;

   procedure Before_Draw (Range_Of : ESP32P4_Cache_Plan.Range_T) is null;

end ESP32P4_Cache_Probe;
