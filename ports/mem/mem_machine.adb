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

--  The machine's load and store (not SPARK: an object placed on an
--  address). Each one is a single load or store of the processor once
--  inlined, as the light runtime's own System.Memory_Copy places a byte
--  and a word.
package body Mem_Machine
  with SPARK_Mode => Off, Refined_State => (Memory => null)
is

   --  The words' precondition (A mod 4 = 0) is proved at every call
   --  (Mem_Routines): the alignment check of their address clauses is
   --  not made
   pragma Suppress (Alignment_Check);

   function Big_Endian return Boolean is
     (System."=" (System.Default_Bit_Order, System.High_Order_First));

   function Load_Byte (A : Addr) return Byte is
      --  the byte at A, read once by the return
      B : Byte with Import, Address => To_Address (A);
   begin
      return B;
   end Load_Byte;

   procedure Store_Byte (A : Addr; B : Byte) is
      --  the byte at A, written once
      Place : Byte with Import, Address => To_Address (A);
   begin
      Place := B;
   end Store_Byte;

   function Load_Word (A : Addr) return Word is
      --  the word at A, aligned (the precondition): one load of a word
      W : Word with Import, Address => To_Address (A);
   begin
      return W;
   end Load_Word;

   procedure Store_Word (A : Addr; W : Word) is
      --  the word at A, aligned (the precondition): one store of a word
      Place : Word with Import, Address => To_Address (A);
   begin
      Place := W;
   end Store_Word;

   --  Eight words as one object: its assignment is one block move of
   --  the compiler (a record, so that the move is a copy, not the
   --  memmove an array assignment may be); for an aligned 32-byte record
   --  GCC expands it inline, load-multiples and store-multiples where the
   --  processor has them, never a call of memcpy (the disassembly of the
   --  linked memcpy shows it; ports/tms570/stack.sh finds no recursion)
   type Words_8 is record
      W0, W1, W2, W3, W4, W5, W6, W7 : Word;
   end record;

   procedure Copy_Block (D, S : Addr) is
      --  eight words, aligned (the precondition)
      To   : Words_8 with Import, Address => To_Address (D);
      From : Words_8 with Import, Address => To_Address (S);
   begin
      To := From;
   end Copy_Block;

   procedure Fill_Block (D : Addr; W : Word) is
      --  eight words, aligned (the precondition)
      To : Words_8 with Import, Address => To_Address (D);
   begin
      To.W0 := W;
      To.W1 := W;
      To.W2 := W;
      To.W3 := W;
      To.W4 := W;
      To.W5 := W;
      To.W6 := W;
      To.W7 := W;
   end Fill_Block;

end Mem_Machine;
