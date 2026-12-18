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

with ESP32P4_Clock;
with Interfaces;              use Interfaces;
with System.Storage_Elements; use System.Storage_Elements;

package body ESP32P4_LDO_Chip is

   Efuse_Sys_2 : constant := 16#5012_D04C#;

   function Reg (Address : Unsigned_32) return Unsigned_32 is
      Word : Unsigned_32
        with Import, Volatile, Address => To_Address (Integer_Address (Address));
   begin
      return Word;
   end Reg;

   procedure Set_Reg (Address : Unsigned_32; Value : Unsigned_32) is
      Word : Unsigned_32
        with Import, Volatile, Address => To_Address (Integer_Address (Address));
   begin
      Word := Value;
   end Set_Reg;

   function Read (Channel : Channel_T) return Words_T is
     ((Ldo => Reg (Ldo_Address (Channel)), Ana => Reg (Ana_Address (Channel))));

   function Fuses return Fuses_T is
     ((Sys_2 => Reg (Efuse_Sys_2), Sys_3 => Reg (Efuse_Sys_2 + 4),
       Sys_4 => Reg (Efuse_Sys_2 + 8)));

   procedure Set (Channel    : Channel_T;
                  Millivolts : Integer;
                  Approved   : Words_T;
                  Done       : out Boolean;
                  After_Write, After_Wait : out Words_T)
   is
      Words    : Words_T;
      Expected : Integer;
      Start    : Unsigned_64;
   begin
      Plan (Channel, Millivolts, Fuses, Read (Channel), Words, Expected, Done);
      Done := Done and then Words = Approved;
      After_Write := Read (Channel);
      After_Wait := After_Write;
      if not Done then
         return;
      end if;
      Set_Reg (Ana_Address (Channel), Words.Ana);
      Set_Reg (Ldo_Address (Channel), Words.Ldo);
      After_Write := Read (Channel);
      --  200 us at least: the next whole millisecond and one more
      Start := ESP32P4_Clock.Milliseconds;
      while ESP32P4_Clock.Milliseconds < Start + 2 loop
         null;
      end loop;
      After_Wait := Read (Channel);
   end Set;

end ESP32P4_LDO_Chip;
