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

--  The count is the HP core's cycle counter (mcycle, mcycleh) over the
--  core's clock in kHz: 400 MHz, the clock the chip's HP cores run at
--  (the datasheet's "up to 400 MHz"; the clock the ROM leaves set is the
--  board's to show). Under the ESP Emulator a cycle is an instruction
--  (mcycle and minstret count alike), so its milliseconds are a count of
--  instructions, not time.

with System.Machine_Code;

package body ESP32P4_Clock is

   Cycles_Per_Ms : constant := 400_000;

   Origin : Unsigned_64 := 0;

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

   procedure Start is
   begin
      Origin := Cycles;
   end Start;

   function Milliseconds return Unsigned_64 is
     ((Cycles - Origin) / Cycles_Per_Ms);

end ESP32P4_Clock;
