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

--  The picture program's filter in its test variant area: each panel
--  pixel the mean of the DMI pixels it covers

with ESP32P4_Panel;

package ESP32P4_Picture_Filter is

   Filter : constant ESP32P4_Panel.Filter_T := ESP32P4_Panel.By_Area;

end ESP32P4_Picture_Filter;
