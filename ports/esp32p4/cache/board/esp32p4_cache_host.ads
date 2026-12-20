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

--  The chip's side of ESP32P4_Cache: a sync operation on the cache's
--  registers (ESP32P4_Cache_Plan's: the map, the address, the size, then
--  CACHE_WRITEBACK_ENA, polled until it has ended) and the L2 cache's
--  line read from its block size register

with Interfaces; use Interfaces;
with ESP32P4_Cache_Plan;

package ESP32P4_Cache_Host is

   Name : constant String := "board";

   --  A write-back by the caches of Map over Lines; Done False when it
   --  had not ended after Polls reads of the control register
   --  (ESP32P4_Cache_Plan.Max_Polls, or a test variant's 0 or 1)
   procedure Sync (Map   : Unsigned_32;
                   Lines : ESP32P4_Cache_Plan.Range_T;
                   Polls : Natural;
                   Done  : out Boolean);

   --  The polls of the last Sync and its control register at its end
   function Last_Polls return Natural;
   function Last_Ctrl return Unsigned_32;

   --  The PSRAM's uncached view (0x8800_0000) can be read
   function Uncached_View return Boolean;

   function L2_Line_Bytes return Positive;
   function L2_Size_Bytes return Natural;

end ESP32P4_Cache_Host;
