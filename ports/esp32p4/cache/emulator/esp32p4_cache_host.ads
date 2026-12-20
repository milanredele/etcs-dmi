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

--  The emulator's side of ESP32P4_Cache: Espressif's ESP Emulator models
--  no cache (its cache registers all read 0x0004447F, a write changes
--  nothing: ports/esp32p4/README.md), so there is nothing to write back
--  and no register is touched: a sync has ended at once, the lines are
--  the L1 data cache's 64 B

with Interfaces; use Interfaces;
with ESP32P4_Cache_Plan;

package ESP32P4_Cache_Host is

   Name : constant String := "emulator";

   --  Done when Polls allows one read at least (none taken here): a
   --  bound of 0 is an operation not seen ended, as on the chip
   procedure Sync (Map   : Unsigned_32;
                   Lines : ESP32P4_Cache_Plan.Range_T;
                   Polls : Natural;
                   Done  : out Boolean);

   function Last_Polls return Natural is (0);
   function Last_Ctrl return Unsigned_32 is (0);

   --  The PSRAM's uncached view (0x8800_0000) can be read
   function Uncached_View return Boolean;

   function L2_Line_Bytes return Positive is
     (ESP32P4_Cache_Plan.L1_Line_Bytes);
   function L2_Size_Bytes return Natural is (0);

end ESP32P4_Cache_Host;
