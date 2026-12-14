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

--  memcpy, memmove and memset of the bare targets under their C names,
--  linked ahead of the light runtime's (System.Memory_Copy and
--  System.Memory_Set: a word a loop at aligned addresses only, a byte a
--  loop otherwise; System.Memory_Move a byte a loop); the compiler
--  calls them for every copy, overlapping slice assignment and default
--  initialisation of a large object. The C layer of Mem_Routines, not
--  SPARK (addresses as the C library passes them); a program of a bare
--  target withs this unit so that the binder links it. Never linked on
--  the host (the C library's are there; obj/mem_test tests
--  Mem_Routines). memcmp stays the runtime's.
with System;                  use System;
with System.Storage_Elements; use System.Storage_Elements;

package Mem_C
  with SPARK_Mode => Off
is

   --  void *memcpy (void *dst, const void *src, size_t n): size_t is an
   --  unsigned integer as wide as an address on every target of ours
   --  (ILP32), as Integer_Address is
   function Memcpy (Dest, Src : Address; N : Integer_Address) return Address
     with Export, Convention => C, External_Name => "memcpy";

   --  void *memmove (void *dst, const void *src, size_t n): the ranges
   --  may overlap
   function Memmove (Dest, Src : Address; N : Integer_Address) return Address
     with Export, Convention => C, External_Name => "memmove";

   --  void *memset (void *dst, int c, size_t n): c converted to a byte
   function Memset
     (Dest : Address; Value : Integer; N : Integer_Address) return Address
     with Export, Convention => C, External_Name => "memset";

end Mem_C;
