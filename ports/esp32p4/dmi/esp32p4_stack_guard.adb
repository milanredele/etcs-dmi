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

with ESP32P4_Board; use ESP32P4_Board;
with Interfaces;    use Interfaces;

package body ESP32P4_Stack_Guard is

   Words   : constant := 16;
   Pattern : constant Unsigned_32 := 16#5741_C6D3#;

   type Guard_T is array (1 .. Words) of Unsigned_32
     with Volatile_Components;

   Guard : Guard_T
     with Import, Convention => C, External_Name => "__stack_guard";

   procedure Arm is
   begin
      for I in Guard'Range loop
         Guard (I) := Pattern;
      end loop;
   end Arm;

   function First_Overwritten return Natural is
   begin
      for I in Guard'Range loop
         if Guard (I) /= Pattern then
            return I;
         end if;
      end loop;
      return 0;
   end First_Overwritten;

   function Intact return Boolean is (First_Overwritten = 0);

   procedure Overwrite_For_Test is
   begin
      Guard (1) := 0;
   end Overwrite_For_Test;

   --  The line is put in pieces: no frame of dynamic size on a stack
   --  that has just overflowed
   procedure Check is
      I : constant Natural := First_Overwritten;
   begin
      if I /= 0 then
         Put ("etcs-dmi esp32p4: the stack's guard overwritten, word ");
         Put (Image (Unsigned_64 (I)));
         Put (" of 16 holds ");
         Put_Line (Hex (Guard (I)));
         Put_Line ("etcs-dmi esp32p4: restart");
         Restart;
      end if;
   end Check;

end ESP32P4_Stack_Guard;
