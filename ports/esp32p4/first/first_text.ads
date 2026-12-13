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

--  A line the first program prints only when the binder's elaboration ran:
--  Elaborated is False in the image and set by the body's statements, the
--  line is computed at the body's elaboration (not a constant of the image).

package First_Text is

   Elaborated : Boolean := False;

   --  The line computed at the elaboration
   function Greeting return String;

end First_Text;
