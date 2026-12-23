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

--  The picture program's filter of the enlarged picture: the default
--  placement's; the project's choice for every variant but area (../area)

with ESP32P4_Panel;

package ESP32P4_Picture_Filter is

   Filter : constant ESP32P4_Panel.Filter_T :=
     ESP32P4_Panel.Default_Placement.Filter;

end ESP32P4_Picture_Filter;
