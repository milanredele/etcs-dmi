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

--  The host test of the memory routines of the bare targets
--  (ports/mem: Mem_Routines over Mem_Machine's loads and stores): every
--  offset of the destination and of the source in a double word (0 .. 7
--  each) and every length from 0 to 100 bytes (the head of up to three
--  bytes, two blocks of eight words, the words and the bytes left, twice
--  over), for Copy and for Fill with three values: the bytes of the
--  destination range are the expected ones, computed here, every other
--  byte of the destination's buffer (guards before and after) and of the
--  source's untouched. The host is little-endian: the big-endian merge is
--  covered by the proof (the byte order unknown to the prover) and by
--  ports/tms570/qemu/mem_check.adb on the on-board's emulated core.
--  Exits 1 on a failure.
with Ada.Command_Line;
with Ada.Text_IO;
with Interfaces;              use Interfaces;
with Mem_Machine;
with Mem_Routines;
with System.Storage_Elements; use System.Storage_Elements;

procedure Mem_Test is

   type Buffer is array (0 .. 159) of Unsigned_8
     with Alignment => 8;

   Max_Length : constant := 100;
   --  the destination range starts at Guard + its offset
   Guard      : constant := 16;
   Outside    : constant Unsigned_8 := 16#A5#;
   Values     : constant array (1 .. 3) of Mem_Machine.Byte :=
     (16#00#, 16#3C#, 16#FF#);

   Src, Dst : Buffer;
   Checks   : Natural := 0;
   Failures : Natural := 0;

   function Pattern (I : Natural) return Unsigned_8 is
     (Unsigned_8 ((I * 7 + 3) mod 256));

   procedure Check (OK : Boolean; What : String) is
   begin
      Checks := Checks + 1;
      if not OK then
         Failures := Failures + 1;
         if Failures <= 10 then
            Ada.Text_IO.Put_Line ("mem_test: FAILED " & What);
         end if;
      end if;
   end Check;

   function Image (D_Off, S_Off, N : Natural) return String is
     ("d" & D_Off'Image & " s" & S_Off'Image & " n" & N'Image);

   procedure Reset is
   begin
      for I in Buffer'Range loop
         Src (I) := Pattern (I);
         Dst (I) := Outside;
      end loop;
   end Reset;

   --  the source's buffer unchanged
   function Source_Kept return Boolean is
     (for all I in Buffer'Range => Src (I) = Pattern (I));

begin
   for D_Off in 0 .. 7 loop
      for S_Off in 0 .. 7 loop
         for N in 0 .. Max_Length loop
            Reset;
            Mem_Routines.Copy
              (To_Integer (Dst (Guard + D_Off)'Address),
               To_Integer (Src (Guard + S_Off)'Address),
               Integer_Address (N));
            Check ((for all I in Buffer'Range =>
                      Dst (I) =
                        (if I - Guard - D_Off in 0 .. N - 1
                         then Pattern (I - D_Off + S_Off)
                         else Outside))
                   and then Source_Kept,
                   "copy " & Image (D_Off, S_Off, N));
         end loop;
      end loop;
      for Value of Values loop
         for N in 0 .. Max_Length loop
            Reset;
            Mem_Routines.Fill
              (To_Integer (Dst (Guard + D_Off)'Address), Value,
               Integer_Address (N));
            Check ((for all I in Buffer'Range =>
                      Dst (I) =
                        (if I - Guard - D_Off in 0 .. N - 1 then Value
                         else Outside)),
                   "fill " & Image (D_Off, 0, N) & Value'Image);
         end loop;
      end loop;
   end loop;
   Ada.Text_IO.Put_Line
     ("mem_test:" & Checks'Image & " checks," & Failures'Image
      & " failures");
   if Failures /= 0 then
      Ada.Command_Line.Set_Exit_Status (1);
   end if;
end Mem_Test;
