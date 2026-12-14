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

--  The copy and the fill (mem_routines.ads). Compiled for the bare
--  targets with -fno-tree-loop-distribute-patterns, so that no loop of
--  them becomes a call of memcpy or memset, that is of itself.
with Interfaces; use Interfaces;

package body Mem_Routines
  with SPARK_Mode => On
is

   --  The word at the aligned A holds a byte of [First, First + N)
   function Touches (A, First, N : Addr) return Boolean is
     (Within (A, First, N) or else Within (A + 1, First, N)
      or else Within (A + 2, First, N) or else Within (A + 3, First, N))
     with Ghost;

   --  The word of the destination whose bytes are those of the source at
   --  Off, Off + 1, ... of W0 and on into W1 (W0 and W1 the source's
   --  aligned words in the order of their addresses)
   function Merge (W0, W1 : Word; Off : Byte_Index) return Word is
     (if Big_Endian
      then Shift_Left (W0, 8 * Natural (Off))
           or Shift_Right (W1, 32 - 8 * Natural (Off))
      else Shift_Right (W0, 8 * Natural (Off))
           or Shift_Left (W1, 32 - 8 * Natural (Off)))
     with Pre => Off >= 1, Inline_Always;

   --  The bytes of a merged word, in either byte order: proved for each
   --  offset apart, where its shifts are by constants
   procedure Lemma_Merge (W0, W1 : Word; Off : Byte_Index)
     with Ghost,
          Global => null,
          Always_Terminates,
          Pre    => Off >= 1,
          Post   => (for all J in Byte_Index =>
                       Byte_Of_Word (Merge (W0, W1, Off), J) =
                         (if Off + J <= 3 then Byte_Of_Word (W0, Off + J)
                          else Byte_Of_Word (W1, Off + J - 4)))
   is
   begin
      case Off is
         when 1 =>
            pragma Assert
              (for all J in Byte_Index =>
                 Byte_Of_Word (Merge (W0, W1, Off), J) =
                   (if Off + J <= 3 then Byte_Of_Word (W0, Off + J)
                    else Byte_Of_Word (W1, Off + J - 4)));
         when 2 =>
            pragma Assert
              (for all J in Byte_Index =>
                 Byte_Of_Word (Merge (W0, W1, Off), J) =
                   (if Off + J <= 3 then Byte_Of_Word (W0, Off + J)
                    else Byte_Of_Word (W1, Off + J - 4)));
         when 3 =>
            pragma Assert
              (for all J in Byte_Index =>
                 Byte_Of_Word (Merge (W0, W1, Off), J) =
                   (if Off + J <= 3 then Byte_Of_Word (W0, Off + J)
                    else Byte_Of_Word (W1, Off + J - 4)));
         when 0 =>
            null;
      end case;
   end Lemma_Merge;

   procedure Copy (Dest, Src, N : Addr) is
      D    : Addr := Dest;
      S    : Addr := Src;
      Left : Addr := N;
   begin
      --  the bytes up to the destination's word boundary (at most three:
      --  a loop the compiler unrolls without a remainder)
      for I in 1 .. Addr'Min (N, (0 - Dest) mod 4) loop
         pragma Loop_Invariant
           (Left <= N and then N - Left = I - 1
            and then D = Dest + (N - Left) and then S = Src + (N - Left));
         Store_Byte (D, Load_Byte (S));
         D := D + 1;
         S := S + 1;
         Left := Left - 1;
      end loop;
      pragma Assert (Left = 0 or else D mod 4 = 0);
      if S mod 4 = 0 then
         --  the same offset in a word: blocks, then words
         while Left >= Block loop
            pragma Loop_Invariant
              (Left <= N and then D = Dest + (N - Left)
               and then S = Src + (N - Left)
               and then D mod 4 = 0 and then S mod 4 = 0);
            pragma Loop_Variant (Decreases => Left);
            Copy_Block (D, S);
            D := D + Block;
            S := S + Block;
            Left := Left - Block;
         end loop;
         while Left >= 4 loop
            pragma Loop_Invariant
              (Left <= N and then D = Dest + (N - Left)
               and then S = Src + (N - Left)
               and then D mod 4 = 0 and then S mod 4 = 0);
            pragma Loop_Variant (Decreases => Left);
            Store_Word (D, Load_Word (S));
            D := D + 4;
            S := S + 4;
            Left := Left - 4;
         end loop;
      elsif Left >= 4 then
         --  another offset: each word of the destination merged from the
         --  two aligned words of the source that hold its bytes
         declare
            Off : constant Byte_Index := S mod 4;
            SW  : Addr := S - Off;
            W0  : Word;
            W1  : Word;
         begin
            pragma Assert (Touches (SW, Src, N));
            W0 := Load_Word (SW);
            while Left >= 4 loop
               pragma Loop_Invariant
                 (Left <= N and then D = Dest + (N - Left)
                  and then S = Src + (N - Left)
                  and then D mod 4 = 0 and then SW mod 4 = 0
                  and then S = SW + Off);
               pragma Loop_Variant (Decreases => Left);
               pragma Assert (Touches (SW + 4, Src, N));
               W1 := Load_Word (SW + 4);
               Lemma_Merge (W0, W1, Off);
               Store_Word (D, Merge (W0, W1, Off));
               --  the word written holds the source's bytes in order: from
               --  Off on in W0, then from 0 on in W1
               pragma Assert
                 (for all J in Byte_Index =>
                    Get (Snapshot, D + J) =
                      (if Off + J <= 3 then Byte_Of_Word (W0, Off + J)
                       else Byte_Of_Word (W1, Off + J - 4)));
               W0 := W1;
               SW := SW + 4;
               D := D + 4;
               S := S + 4;
               Left := Left - 4;
            end loop;
         end;
      end if;
      --  the bytes left: fewer than four once words were copied
      pragma Assert (Left <= 3);
      declare
         --  Left itself, the mod telling the compiler it is below four
         Tail : constant Addr := Left mod 4;
      begin
         for I in 1 .. Tail loop
            pragma Loop_Invariant (Left = Tail - (I - 1));
            Store_Byte (D, Load_Byte (S));
            D := D + 1;
            S := S + 1;
            Left := Left - 1;
         end loop;
      end;
   end Copy;

   --  Move's forward copy, the destination below the source: Copy's
   --  order (a word stored at D overwrites only source bytes below S + 3,
   --  all of them loaded already), the blocks only when the source is a
   --  block or more above
   procedure Move_Up (Dest, Src, N : Addr)
     with Global => (In_Out => Memory),
          Always_Terminates,
          Pre    => Dest <= Addr'Last - N and then Src <= Addr'Last - N
                      and then Dest < Src,
          Inline_Always
   is
      --  the distance of the source above the destination, kept
      Far  : constant Boolean := Src - Dest >= Block;
      D    : Addr := Dest;
      S    : Addr := Src;
      Left : Addr := N;
   begin
      for I in 1 .. Addr'Min (N, (0 - Dest) mod 4) loop
         pragma Loop_Invariant
           (Left <= N and then N - Left = I - 1
            and then D = Dest + (N - Left) and then S = Src + (N - Left));
         Store_Byte (D, Load_Byte (S));
         D := D + 1;
         S := S + 1;
         Left := Left - 1;
      end loop;
      pragma Assert (Left = 0 or else D mod 4 = 0);
      if S mod 4 = 0 then
         if Far then
            while Left >= Block loop
               pragma Loop_Invariant
                 (Left <= N and then D = Dest + (N - Left)
                  and then S = Src + (N - Left)
                  and then D mod 4 = 0 and then S mod 4 = 0);
               pragma Loop_Variant (Decreases => Left);
               Copy_Block (D, S);
               D := D + Block;
               S := S + Block;
               Left := Left - Block;
            end loop;
         end if;
         while Left >= 4 loop
            pragma Loop_Invariant
              (Left <= N and then D = Dest + (N - Left)
               and then S = Src + (N - Left)
               and then D mod 4 = 0 and then S mod 4 = 0);
            pragma Loop_Variant (Decreases => Left);
            Store_Word (D, Load_Word (S));
            D := D + 4;
            S := S + 4;
            Left := Left - 4;
         end loop;
      elsif Left >= 4 then
         declare
            Off : constant Byte_Index := S mod 4;
            SW  : Addr := S - Off;
            W0  : Word;
            W1  : Word;
         begin
            pragma Assert (Touches (SW, Src, N));
            W0 := Load_Word (SW);
            while Left >= 4 loop
               pragma Loop_Invariant
                 (Left <= N and then D = Dest + (N - Left)
                  and then S = Src + (N - Left)
                  and then D mod 4 = 0 and then SW mod 4 = 0
                  and then S = SW + Off);
               pragma Loop_Variant (Decreases => Left);
               pragma Assert (Touches (SW + 4, Src, N));
               W1 := Load_Word (SW + 4);
               Lemma_Merge (W0, W1, Off);
               Store_Word (D, Merge (W0, W1, Off));
               pragma Assert
                 (for all J in Byte_Index =>
                    Get (Snapshot, D + J) =
                      (if Off + J <= 3 then Byte_Of_Word (W0, Off + J)
                       else Byte_Of_Word (W1, Off + J - 4)));
               W0 := W1;
               SW := SW + 4;
               D := D + 4;
               S := S + 4;
               Left := Left - 4;
            end loop;
         end;
      end if;
      pragma Assert (Left <= 3);
      declare
         Tail : constant Addr := Left mod 4;
      begin
         for I in 1 .. Tail loop
            pragma Loop_Invariant (Left = Tail - (I - 1));
            Store_Byte (D, Load_Byte (S));
            D := D + 1;
            S := S + 1;
            Left := Left - 1;
         end loop;
      end;
   end Move_Up;

   --  Move's backward copy, the destination above the source: from the
   --  ends down, the bytes down to the destination's word boundary,
   --  blocks (when the destination is a block or more above), words
   --  (merged from the source's two aligned words where the offsets
   --  differ: each word stored at DE - 4 overwrites only source bytes
   --  above SE - 4, all of them loaded already), the bytes left
   procedure Move_Down (Dest, Src, N : Addr)
     with Global => (In_Out => Memory),
          Always_Terminates,
          Pre    => Dest <= Addr'Last - N and then Src <= Addr'Last - N
                      and then Src < Dest,
          Inline_Always
   is
      Far  : constant Boolean := Dest - Src >= Block;
      --  the ends of what is left to copy: [Dest, DE) from [Src, SE)
      DE   : Addr := Dest + N;
      SE   : Addr := Src + N;
      Left : Addr := N;
   begin
      for I in 1 .. Addr'Min (N, (Dest + N) mod 4) loop
         pragma Loop_Invariant
           (Left <= N and then N - Left = I - 1
            and then DE = Dest + Left and then SE = Src + Left);
         DE := DE - 1;
         SE := SE - 1;
         Left := Left - 1;
         Store_Byte (DE, Load_Byte (SE));
      end loop;
      pragma Assert (Left = 0 or else DE mod 4 = 0);
      if SE mod 4 = 0 then
         if Far then
            while Left >= Block loop
               pragma Loop_Invariant
                 (Left <= N and then DE = Dest + Left
                  and then SE = Src + Left
                  and then DE mod 4 = 0 and then SE mod 4 = 0);
               pragma Loop_Variant (Decreases => Left);
               DE := DE - Block;
               SE := SE - Block;
               Left := Left - Block;
               Copy_Block (DE, SE);
            end loop;
         end if;
         while Left >= 4 loop
            pragma Loop_Invariant
              (Left <= N and then DE = Dest + Left
               and then SE = Src + Left
               and then DE mod 4 = 0 and then SE mod 4 = 0);
            pragma Loop_Variant (Decreases => Left);
            DE := DE - 4;
            SE := SE - 4;
            Left := Left - 4;
            Store_Word (DE, Load_Word (SE));
         end loop;
      elsif Left >= 4 then
         --  W1 the source's aligned word that holds SE - 1, W0 the one
         --  below it: the destination's word at DE - 4 is the bytes from
         --  Off on in W0, then from 0 on in W1
         declare
            Off : constant Byte_Index := SE mod 4;
            SW  : Addr := SE - Off;
            W0  : Word;
            W1  : Word;
         begin
            pragma Assert (Touches (SW, Src, N));
            W1 := Load_Word (SW);
            while Left >= 4 loop
               pragma Loop_Invariant
                 (Left <= N and then DE = Dest + Left
                  and then SE = Src + Left
                  and then DE mod 4 = 0 and then SW mod 4 = 0
                  and then SE = SW + Off);
               pragma Loop_Variant (Decreases => Left);
               pragma Assert (Touches (SW - 4, Src, N));
               W0 := Load_Word (SW - 4);
               DE := DE - 4;
               Lemma_Merge (W0, W1, Off);
               Store_Word (DE, Merge (W0, W1, Off));
               pragma Assert
                 (for all J in Byte_Index =>
                    Get (Snapshot, DE + J) =
                      (if Off + J <= 3 then Byte_Of_Word (W0, Off + J)
                       else Byte_Of_Word (W1, Off + J - 4)));
               W1 := W0;
               SW := SW - 4;
               SE := SE - 4;
               Left := Left - 4;
            end loop;
         end;
      end if;
      pragma Assert (Left <= 3);
      declare
         Head : constant Addr := Left mod 4;
      begin
         for I in 1 .. Head loop
            pragma Loop_Invariant
              (Left = Head - (I - 1) and then DE = Dest + Left
               and then SE = Src + Left);
            DE := DE - 1;
            SE := SE - 1;
            Left := Left - 1;
            Store_Byte (DE, Load_Byte (SE));
         end loop;
      end;
   end Move_Down;

   procedure Move (Dest, Src, N : Addr) is
   begin
      if Disjoint (Dest, Src, N) then
         Copy (Dest, Src, N);
      elsif Dest < Src then
         Move_Up (Dest, Src, N);
      elsif Src < Dest then
         Move_Down (Dest, Src, N);
      end if;
   end Move;

   procedure Fill (Dest : Addr; Value : Byte; N : Addr) is
      --  Value in each byte of a word
      Pattern : constant Word := Word (Value) * 16#0101_0101#;
      D       : Addr := Dest;
      Left    : Addr := N;
   begin
      pragma Assert (for all K in Byte_Index =>
                       Byte_Of_Word (Pattern, K) = Value);
      --  the bytes up to the word boundary (at most three)
      for I in 1 .. Addr'Min (N, (0 - Dest) mod 4) loop
         pragma Loop_Invariant
           (Left <= N and then N - Left = I - 1
            and then D = Dest + (N - Left));
         Store_Byte (D, Value);
         D := D + 1;
         Left := Left - 1;
      end loop;
      pragma Assert (Left = 0 or else D mod 4 = 0);
      while Left >= Block loop
         pragma Loop_Invariant
           (Left <= N and then D = Dest + (N - Left) and then D mod 4 = 0);
         pragma Loop_Variant (Decreases => Left);
         Fill_Block (D, Pattern);
         D := D + Block;
         Left := Left - Block;
      end loop;
      while Left >= 4 loop
         pragma Loop_Invariant
           (Left <= N and then D = Dest + (N - Left) and then D mod 4 = 0);
         pragma Loop_Variant (Decreases => Left);
         Store_Word (D, Pattern);
         D := D + 4;
         Left := Left - 4;
      end loop;
      --  the bytes left: fewer than four
      pragma Assert (Left <= 3);
      declare
         --  Left itself, the mod telling the compiler it is below four
         Tail : constant Addr := Left mod 4;
      begin
         for I in 1 .. Tail loop
            pragma Loop_Invariant
              (Left <= N and then Left = Tail - (I - 1)
               and then D = Dest + (N - Left));
            Store_Byte (D, Value);
            D := D + 1;
            Left := Left - 1;
         end loop;
      end;
   end Fill;

end Mem_Routines;
