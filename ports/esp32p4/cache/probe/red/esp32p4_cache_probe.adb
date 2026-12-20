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

with Interfaces;              use Interfaces;
with System.Storage_Elements; use System.Storage_Elements;
with ESP32P4_Board;           use ESP32P4_Board;
with ESP32P4_Cache;
with ESP32P4_Cache_Host;

package body ESP32P4_Cache_Probe is

   use ESP32P4_Cache_Plan;

   Done_Once : Boolean := False;

   type Words_T is array (Unsigned_32 range <>) of Unsigned_32
     with Volatile_Components;

   --  the pattern's word W, its complement when Second
   function Pattern (Salt, W : Unsigned_32; Second : Boolean)
     return Unsigned_32
   is (if Second then not (W * 16#9E37_79B1# xor Salt)
       else W * 16#9E37_79B1# xor Salt);

   procedure Write (R : Range_T; Salt : Unsigned_32; Second : Boolean) is
      Cached : Words_T (0 .. R.Size / 4 - 1)
        with Import, Address => To_Address (Integer_Address (R.First));
   begin
      for W in Cached'Range loop
         Cached (W) := Pattern (Salt, W, Second);
      end loop;
   end Write;

   --  The range read through the uncached view against the pattern:
   --  the bytes that differ, the words still holding the first pattern,
   --  the lines of 64 B with a difference, the first and last offset
   procedure Read (R : Range_T; Salt : Unsigned_32; Second : Boolean;
                   What : String) is
      Plain : Words_T (0 .. R.Size / 4 - 1)
        with Import, Address => To_Address
          (Integer_Address (Uncached (R.First)));
      V, E, X : Unsigned_32;
      Bytes, Stale, Lines : Natural := 0;
      First, Last : Unsigned_32 := 0;
      Line_Seen : Unsigned_32 := Unsigned_32'Last;
      Start : constant Unsigned_64 := ESP32P4_Cache.Cycles;
   begin
      for W in Plain'Range loop
         V := Plain (W);
         E := Pattern (Salt, W, Second);
         if V /= E then
            X := V xor E;
            for B in 0 .. 3 loop
               if (Shift_Right (X, 8 * B) and 16#FF#) /= 0 then
                  Bytes := Bytes + 1;
               end if;
            end loop;
            if Second and then V = Pattern (Salt, W, False) then
               Stale := Stale + 1;
            end if;
            if Lines = 0 then
               First := 4 * W;
            end if;
            Last := 4 * W + 3;
            if 4 * W / 64 /= Line_Seen then
               Line_Seen := 4 * W / 64;
               Lines := Lines + 1;
            end if;
         end if;
      end loop;
      Put ("wbred: " & What & ":");
      Put (Natural'Image (Bytes) & " B of");
      Put (Unsigned_32'Image (R.Size) & " differ through "
           & Hex (Uncached (R.First)) & ", in");
      Put (Natural'Image (Lines) & " lines of 64 B");
      if Bytes > 0 then
         Put (", offsets " & Hex (First) & " .. " & Hex (Last));
      end if;
      if Second then
         Put (Natural'Image (Stale) & " words still the first pattern's");
      end if;
      Put_Line (", read in "
                & Image (ESP32P4_Cache.Cycles - Start) & " cycles");
   end Read;

   procedure Timed_Write_Back (R : Range_T) is
      Start : constant Unsigned_64 := ESP32P4_Cache.Cycles;
      Outcome : Outcome_T;
      Took    : Unsigned_64;
   begin
      ESP32P4_Cache.Write_Back (R, Outcome);
      Took := ESP32P4_Cache.Cycles - Start;
      Put_Line ("wbred: write-back of" & Unsigned_32'Image (R.Size)
                & " B from " & Hex (R.First) & ": "
                & (if Outcome = Written then "done"
                   else "NOT ENDED " & Outcome_T'Image (Outcome)) & " in "
                & Image (Took) & " cycles, last sync polled"
                & Natural'Image (ESP32P4_Cache_Host.Last_Polls)
                & " times, ctrl " & Hex (ESP32P4_Cache_Host.Last_Ctrl));
   end Timed_Write_Back;

   procedure Before_Draw (Range_Of : Range_T) is
      Salt : constant Unsigned_32 :=
        Unsigned_32 (ESP32P4_Cache.Cycles mod 2 ** 32) or 1;
      Salt2 : constant Unsigned_32 := Salt * 3 + 16#1234_5678#;
   begin
      if Done_Once or else Range_Of.Size < 4 or else Range_Of.Size mod 4 /= 0
      then
         return;
      end if;
      Done_Once := True;
      Put_Line ("wbred: host " & ESP32P4_Cache_Host.Name & ", L2 cache"
                & Natural'Image (ESP32P4_Cache_Host.L2_Size_Bytes)
                & " B in lines of"
                & Positive'Image (ESP32P4_Cache_Host.L2_Line_Bytes)
                & " B, the write-back's line"
                & Positive'Image (ESP32P4_Cache.Line_Bytes) & " B, salt "
                & Hex (Salt));
      Write (Range_Of, Salt, False);
      Timed_Write_Back (Range_Of);
      Read (Range_Of, Salt, False, "first pattern after its write-back");
      Write (Range_Of, Salt, True);
      Read (Range_Of, Salt, True, "its complement before a write-back");
      Timed_Write_Back (Range_Of);
      Read (Range_Of, Salt, True, "its complement after the write-back");
      --  the L1 data cache's share: a third pattern written back by the
      --  L2 cache's operation alone, then by both
      Write (Range_Of, Salt2, False);
      declare
         Done : Boolean;
      begin
         ESP32P4_Cache_Host.Sync
           (Map_L2_Cache, Cover (Range_Of, ESP32P4_Cache.Line_Bytes),
            Max_Polls, Done);
         Put_Line ("wbred: the L2 cache's write-back alone: "
                   & (if Done then "done" else "NOT ENDED"));
      end;
      Read (Range_Of, Salt2, False, "a third pattern after the L2 alone");
      Timed_Write_Back (Range_Of);
      Read (Range_Of, Salt2, False, "the third after both levels");
   end Before_Draw;

end ESP32P4_Cache_Probe;
