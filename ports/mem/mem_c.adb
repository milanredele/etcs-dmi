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

--  The C layer (mem_c.ads): each line converts an argument or returns
--  the destination, as the C library's contract asks; the copy and the
--  fill are Mem_Routines', inlined here.
with Mem_Machine;
with Mem_Routines;

package body Mem_C
  with SPARK_Mode => Off
is

   function Memcpy (Dest, Src : Address; N : Integer_Address) return Address
   is
   begin
      --  memcpy's caller passes ranges that do not overlap (the C
      --  contract, Mem_Routines.Copy's precondition)
      Mem_Routines.Copy (To_Integer (Dest), To_Integer (Src), N);
      return Dest;
   end Memcpy;

   function Memmove (Dest, Src : Address; N : Integer_Address) return Address
   is
   begin
      --  neither range goes past the last address (C objects; Move's
      --  precondition)
      Mem_Routines.Move (To_Integer (Dest), To_Integer (Src), N);
      return Dest;
   end Memmove;

   function Memset
     (Dest : Address; Value : Integer; N : Integer_Address) return Address
   is
   begin
      --  C converts c to unsigned char: the low byte, also of a
      --  negative int
      Mem_Routines.Fill
        (To_Integer (Dest), Mem_Machine.Byte (Value mod 256), N);
      return Dest;
   end Memset;

end Mem_C;
