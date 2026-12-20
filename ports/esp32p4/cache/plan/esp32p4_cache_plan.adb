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

package body ESP32P4_Cache_Plan is

   function L2_Line_Bytes (Conf : Unsigned_32) return Positive is
   begin
      case Conf and 2#11_1111# is
         when 2#00_1000# => return 64;
         when others     => return 128;
      end case;
   end L2_Line_Bytes;

   function L2_Size_Bytes (Conf : Unsigned_32) return Natural is
   begin
      case Conf and 16#1FFF# is
         when 16#200# => return 128 * 1024;
         when 16#400# => return 256 * 1024;
         when 16#800# => return 512 * 1024;
         when others  => return 0;
      end case;
   end L2_Size_Bytes;

   function Cover (R : Range_T; Line : Positive) return Range_T is
      L     : constant Unsigned_32 := Unsigned_32 (Line);
      First : constant Unsigned_32 := R.First - R.First mod L;
      Last  : Unsigned_32;
   begin
      if R.Size = 0 then
         return (First => R.First, Size => 0);
      end if;
      --  the end, one past the last byte, rounded up: inside the 32 bits,
      --  the window ending at 0x4C00_0000
      Last := R.First + R.Size;
      if Last mod L /= 0 then
         Last := Last + (L - Last mod L);
      end if;
      return (First => First, Size => Last - First);
   end Cover;

   function Rows (Base      : Unsigned_32;
                  Row_Bytes : Positive;
                  First_Row : Natural;
                  Last_Row  : Integer) return Range_T is
   begin
      if Last_Row < First_Row then
         return (First => Base + Unsigned_32 (First_Row)
                                 * Unsigned_32 (Row_Bytes),
                 Size  => 0);
      end if;
      return (First => Base + Unsigned_32 (First_Row) * Unsigned_32 (Row_Bytes),
              Size  => Unsigned_32 (Last_Row - First_Row + 1)
                       * Unsigned_32 (Row_Bytes));
   end Rows;

   function Uncached (Address : Unsigned_32) return Unsigned_32 is
     (Address - PSRAM_Cached + PSRAM_Uncached);

   procedure Write_Back_Steps (Range_Of : Range_T;
                               Line     : Positive;
                               Outcome  : out Outcome_T) is
      Lines : Range_T;
      Done  : Boolean;
   begin
      if not In_PSRAM (Range_Of) or else Range_Of.Size > Max_Sync_Size then
         Outcome := Refused;
         return;
      end if;
      Lines := Cover (Range_Of, Line);
      if Lines.Size = 0 then
         Outcome := Written;
         return;
      end if;
      Fence;
      Sync (Map_L1_DCache, Lines, Done);
      if not Done then
         Outcome := L1_Not_Ended;
      else
         Sync (Map_L2_Cache, Lines, Done);
         Outcome := (if Done then Written else L2_Not_Ended);
      end if;
      Fence;
   end Write_Back_Steps;

end ESP32P4_Cache_Plan;
