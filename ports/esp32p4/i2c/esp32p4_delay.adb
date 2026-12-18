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

with System.Machine_Code;

package body ESP32P4_Delay is

   function Cycles return Unsigned_64 is
      Lo, Hi, Again : Unsigned_32;
   begin
      loop
         System.Machine_Code.Asm
           ("csrr %0, mcycleh", Outputs => Unsigned_32'Asm_Output ("=r", Hi),
            Volatile => True);
         System.Machine_Code.Asm
           ("csrr %0, mcycle", Outputs => Unsigned_32'Asm_Output ("=r", Lo),
            Volatile => True);
         System.Machine_Code.Asm
           ("csrr %0, mcycleh",
            Outputs => Unsigned_32'Asm_Output ("=r", Again),
            Volatile => True);
         exit when Again = Hi;
      end loop;
      return Shift_Left (Unsigned_64 (Hi), 32) or Unsigned_64 (Lo);
   end Cycles;

   procedure Wait_Ms (Ms : Natural) is
      Until_C : constant Unsigned_64 :=
        Cycles + Unsigned_64 (Ms) * (Core_Hz / 1000);
   begin
      while Cycles < Until_C loop
         null;
      end loop;
   end Wait_Ms;

end ESP32P4_Delay;
