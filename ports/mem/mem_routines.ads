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

--  The copy, the move (memmove: the ranges may overlap; Copy's words in
--  either direction) and the fill of memory of the bare targets (memcpy,
--  memmove and memset under their C names: Mem_C), written as they run:
--  the bytes up
--  to the destination's word boundary, blocks of eight words, words, the
--  bytes left; a source whose offset in a word differs from the
--  destination's is read by aligned words, each word of the destination
--  merged from two of them, in either byte order. Proved over the model
--  of Mem_Machine (ports/mem/mem.gpr, by evc/prove.sh): no run-time
--  error for any address, length and alignment (every load and store at
--  an aligned address inside the ranges), termination, no word read that
--  holds no byte of the source, each merged word the bytes of the two
--  words as they were loaded, in order, in either byte order. That those
--  loaded words still hold the source's bytes when a move's ranges
--  overlap is not proved (it is the overlap property itself): the
--  direction that keeps them, forward below the source and backward
--  above it, rests on the preconditions of Move_Up and Move_Down, not
--  on a proof of the bytes. Not proved, tested over every alignment
--  and every length to 100 (test/src/mem_test.adb, and on the on-board's
--  core ports/tms570/qemu/mem_check.adb): that the whole destination
--  range ends with the source's bytes (the value for a fill) and no other
--  byte changes (the frame of every store over the whole memory took the
--  provers past the limit of steps); not proved either: that the
--  machine's load and store are the model's (Mem_Machine's body), and the
--  C layer (Mem_C). Copy and Fill are inlined into the C layer.
with Mem_Machine;             use Mem_Machine;
with System.Storage_Elements; use System.Storage_Elements;

package Mem_Routines
  with SPARK_Mode => On
is
   --  [Dest, Dest + N) and [Src, Src + N) share no byte, and neither
   --  goes past the last address (a C object never does)
   function Disjoint (Dest, Src, N : Addr) return Boolean is
     (Dest <= Addr'Last - N and then Src <= Addr'Last - N
      and then (Dest + N <= Src or else Src + N <= Dest));

   --  The N bytes at Src copied to Dest (memcpy: the ranges do not
   --  overlap)
   procedure Copy (Dest, Src, N : Addr)
     with Global => (In_Out => Memory),
          Always_Terminates,
          Pre    => Disjoint (Dest, Src, N),
          Inline_Always;

   --  The N bytes at Src copied to Dest, the two ranges allowed to
   --  overlap (memmove): Copy when they do not; else forward when the
   --  destination is below the source (each word stored over source
   --  bytes already loaded), backward from the ends when it is above;
   --  the blocks only where the distance between the two is a block or
   --  more
   procedure Move (Dest, Src, N : Addr)
     with Global => (In_Out => Memory),
          Always_Terminates,
          Pre    => Dest <= Addr'Last - N and then Src <= Addr'Last - N,
          Inline_Always;

   --  The N bytes at Dest set to Value (memset)
   procedure Fill (Dest : Addr; Value : Byte; N : Addr)
     with Global => (In_Out => Memory),
          Always_Terminates,
          Pre    => Dest <= Addr'Last - N,
          Inline_Always;

end Mem_Routines;
