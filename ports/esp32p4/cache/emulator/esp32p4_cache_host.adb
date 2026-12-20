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

package body ESP32P4_Cache_Host is

   procedure Sync (Map   : Unsigned_32;
                   Lines : ESP32P4_Cache_Plan.Range_T;
                   Polls : Natural;
                   Done  : out Boolean) is
      pragma Unreferenced (Map, Lines);
   begin
      Done := Polls > 0;
   end Sync;

   function Uncached_View return Boolean is (False);

end ESP32P4_Cache_Host;
