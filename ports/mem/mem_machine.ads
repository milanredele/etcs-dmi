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

--  The machine under the memory routines (Mem_Routines): a byte and an
--  aligned word of the memory read and written at an address. This
--  specification is the model the routines are proved against: the
--  memory is an image of bytes (Image, Get, Snapshot: ghost, never
--  executed, an uninterpreted function of every address for the
--  prover), a word holds four of them in the target's byte order
--  (Byte_Of_Word). The byte order is a constant the prover does not
--  see (its value is in a part that is not SPARK), so the routines are
--  proved for both. The body, not SPARK, places the byte or the word on
--  the address: that the machine's load and store do what these
--  contracts say is the assumption of the proof, tested on the host
--  (test/src/mem_test.adb) and on the on-board's emulated core
--  (ports/tms570/qemu/mem_check.adb).
with Interfaces;              use Interfaces;
with System.Storage_Elements; use System.Storage_Elements;

package Mem_Machine
  with SPARK_Mode => On, Abstract_State => Memory,
       --  the machine's memory is there before the program: nothing of
       --  ours initialises it
       Initializes => Memory
is
   --  Snapshot'Old in a branch of a postcondition: Snapshot has no
   --  precondition, its value before the call is always defined
   pragma Unevaluated_Use_Of_Old (Allow);

   --  An address as a number: as wide as an address, modular, so that a
   --  range of addresses is the set of X with X - First < Length
   subtype Addr is Integer_Address;
   subtype Word is Unsigned_32;
   subtype Byte is Unsigned_8;
   --  The place of a byte in a word, from its lowest address
   subtype Byte_Index is Addr range 0 .. 3;

   --  True on a target whose word holds the byte of its lowest address
   --  in its most significant bits (the on-board's), False on one that
   --  holds it in its least significant (the DMI's cores, the host). A
   --  function whose body is not SPARK: the prover knows only that it
   --  gives one value, so the routines are proved for both; the
   --  compiler inlines it, a constant
   function Big_Endian return Boolean
     with Global => null, Inline_Always;

   --  The byte at place K of the word W (a shift by a constant for each
   --  place, so that the prover stays in the words' bits)
   function Byte_Of_Word (W : Word; K : Byte_Index) return Byte is
     (if Big_Endian then
        (case K is
            when 0 => Byte (Shift_Right (W, 24)),
            when 1 => Byte (Shift_Right (W, 16) and 16#FF#),
            when 2 => Byte (Shift_Right (W, 8) and 16#FF#),
            when 3 => Byte (W and 16#FF#))
      else
        (case K is
            when 0 => Byte (W and 16#FF#),
            when 1 => Byte (Shift_Right (W, 8) and 16#FF#),
            when 2 => Byte (Shift_Right (W, 16) and 16#FF#),
            when 3 => Byte (Shift_Right (W, 24))))
     with Ghost;

   --  A of the N bytes from First on, none of them past the last address
   function Within (A, First, N : Addr) return Boolean is
     (A >= First and then A - First < N)
     with Ghost;

   --  The content of the memory at one moment
   type Image is private with Ghost;

   --  The byte at the address A of the image M
   function Get (M : Image; A : Addr) return Byte
     with Ghost, Import, Global => null;

   --  The memory now
   function Snapshot return Image
     with Ghost, Import, Global => Memory;

   --  The byte at A
   function Load_Byte (A : Addr) return Byte
     with Global => Memory,
          Post   => Load_Byte'Result = Get (Snapshot, A),
          Inline_Always;

   --  B written at A, no other byte changed
   procedure Store_Byte (A : Addr; B : Byte)
     with Global => (In_Out => Memory),
          Always_Terminates,
          Post   => (for all X in Addr =>
                       Get (Snapshot, X) =
                         (if X = A then B else Get (Snapshot'Old, X))),
          Inline_Always;

   --  The word at the aligned address A
   function Load_Word (A : Addr) return Word
     with Global => Memory,
          Pre    => A mod 4 = 0 and then A <= Addr'Last - 3,
          Post   => (for all K in Byte_Index =>
                       Byte_Of_Word (Load_Word'Result, K) =
                         Get (Snapshot, A + K)),
          Inline_Always;

   --  W written at the aligned address A, no other byte changed
   procedure Store_Word (A : Addr; W : Word)
     with Global => (In_Out => Memory),
          Always_Terminates,
          Pre    => A mod 4 = 0 and then A <= Addr'Last - 3,
          Post   => (for all X in Addr =>
                       Get (Snapshot, X) =
                         (if Within (X, A, 4) then Byte_Of_Word (W, X - A)
                          else Get (Snapshot'Old, X))),
          Inline_Always;

   --  The bytes of a block
   Block : constant := 32;

   --  The 32 bytes at the aligned S copied to the aligned D, no other
   --  byte changed (the two ranges do not overlap)
   procedure Copy_Block (D, S : Addr)
     with Global => (In_Out => Memory),
          Always_Terminates,
          Pre    => D mod 4 = 0 and then S mod 4 = 0
                      and then D <= Addr'Last - Block
                      and then S <= Addr'Last - Block
                      and then (D + Block <= S or else S + Block <= D),
          Post   => (for all X in Addr =>
                       Get (Snapshot, X) =
                         (if Within (X, D, Block)
                          then Get (Snapshot'Old, S + (X - D))
                          else Get (Snapshot'Old, X))),
          Inline_Always;

   --  W written to the eight words at the aligned D, no other byte
   --  changed
   procedure Fill_Block (D : Addr; W : Word)
     with Global => (In_Out => Memory),
          Always_Terminates,
          Pre    => D mod 4 = 0 and then D <= Addr'Last - Block,
          Post   => (for all X in Addr =>
                       Get (Snapshot, X) =
                         (if Within (X, D, Block)
                          then Byte_Of_Word (W, (X - D) mod 4)
                          else Get (Snapshot'Old, X))),
          Inline_Always;

private
   pragma SPARK_Mode (Off);

   type Image is null record;

end Mem_Machine;
