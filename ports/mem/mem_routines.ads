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

--  The copy and the fill of memory of the bare targets (memcpy and
--  memset under their C names: Mem_C), written as they run: the bytes up
--  to the destination's word boundary, blocks of eight words, words, the
--  bytes left; a source whose offset in a word differs from the
--  destination's is read by aligned words, each word of the destination
--  merged from two of them, in either byte order. Proved over the model
--  of Mem_Machine (ports/mem/mem.gpr, by evc/prove.sh): every byte of
--  the destination range is the source's (the value for a fill), no
--  other byte is written, no run-time error for any address, length and
--  alignment, termination, and no word is read that holds no byte of the
--  source. Not proved: that the machine's load and store are the model's
--  (Mem_Machine's body), and the C layer (Mem_C). Copy and Fill are
--  inlined into the C layer.
with Interfaces;              use Interfaces;
with Mem_Machine;             use Mem_Machine;
with System.Storage_Elements; use System.Storage_Elements;

package Mem_Routines
  with SPARK_Mode => On
is
   pragma Unevaluated_Use_Of_Old (Allow);

   --  [Dest, Dest + N) and [Src, Src + N) share no byte, and neither
   --  goes past the last address (a C object never does)
   function Disjoint (Dest, Src, N : Addr) return Boolean is
     (Dest <= Addr'Last - N and then Src <= Addr'Last - N
      and then (Dest + N <= Src or else Src + N <= Dest));

   --  M holds at [Dest, Dest + Done) the bytes Init holds at
   --  [Src, Src + Done), and everywhere else Init's
   function Copied (M, Init : Image; Dest, Src, Done : Addr) return Boolean
   is (for all X in Addr =>
         Get (M, X) = (if Within (X, Dest, Done)
                       then Get (Init, Src + (X - Dest))
                       else Get (Init, X)))
     with Ghost;

   --  M holds Value at [Dest, Dest + Done), and everywhere else Init's
   function Filled
     (M, Init : Image; Dest : Addr; Value : Byte; Done : Addr) return Boolean
   is (for all X in Addr =>
         Get (M, X) = (if Within (X, Dest, Done) then Value
                       else Get (Init, X)))
     with Ghost;

   --  The N bytes at Src copied to Dest (memcpy: the ranges do not
   --  overlap)
   procedure Copy (Dest, Src, N : Addr)
     with Global => (In_Out => Memory),
          Always_Terminates,
          Pre    => Disjoint (Dest, Src, N),
          Post   => Copied (Snapshot, Snapshot'Old, Dest, Src, N),
          Inline_Always;

   --  The N bytes at Dest set to Value (memset)
   procedure Fill (Dest : Addr; Value : Byte; N : Addr)
     with Global => (In_Out => Memory),
          Always_Terminates,
          Pre    => Dest <= Addr'Last - N,
          Post   => Filled (Snapshot, Snapshot'Old, Dest, Value, N),
          Inline_Always;

end Mem_Routines;
