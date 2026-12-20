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

with System.Storage_Elements; use System.Storage_Elements;

package body ESP32P4_Cache_Host is

   use ESP32P4_Cache_Plan;

   Polled : Natural := 0;
   Ctrl   : Unsigned_32 := 0;

   function Peek (Address : Unsigned_32) return Unsigned_32 is
      R : Unsigned_32
        with Import, Volatile, Address => To_Address (Integer_Address (Address));
   begin
      return R;
   end Peek;

   procedure Poke (Address : Unsigned_32; Value : Unsigned_32) is
      R : Unsigned_32
        with Import, Volatile, Address => To_Address (Integer_Address (Address));
   begin
      R := Value;
   end Poke;

   procedure Sync (Map   : Unsigned_32;
                   Lines : Range_T;
                   Polls : Natural;
                   Done  : out Boolean) is
   begin
      Poke (Sync_Map, Map);
      Poke (Sync_Addr, Lines.First);
      Poke (Sync_Size, Lines.Size);
      Poke (Sync_Ctrl, Writeback_Ena);
      Done := False;
      Polled := 0;
      while Polled < Polls loop
         Polled := Polled + 1;
         Ctrl := Peek (Sync_Ctrl);
         if Finished (Ctrl) then
            Done := True;
            exit;
         end if;
      end loop;
   end Sync;

   function Last_Polls return Natural is (Polled);
   function Last_Ctrl return Unsigned_32 is (Ctrl);

   function L2_Line_Bytes return Positive is
     (ESP32P4_Cache_Plan.L2_Line_Bytes (Peek (L2_Block_Conf)));

   function L2_Size_Bytes return Natural is
     (ESP32P4_Cache_Plan.L2_Size_Bytes (Peek (L2_Size_Conf)));

   function Uncached_View return Boolean is (True);

end ESP32P4_Cache_Host;
