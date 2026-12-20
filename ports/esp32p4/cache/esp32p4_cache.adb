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

with System.Machine_Code;
with ESP32P4_Cache_Host;
with ESP32P4_Cache_Probe;

package body ESP32P4_Cache is

   use ESP32P4_Cache_Plan;

   Frames : Figures_T;

   function Line_Bytes return Positive is
     (Sync_Line (ESP32P4_Cache_Host.L2_Line_Bytes));

   function Cycles return Unsigned_64 is
      Hi, Lo, Hi2 : Unsigned_32;
   begin
      loop
         System.Machine_Code.Asm
           ("csrr %0, mcycleh", Outputs => Unsigned_32'Asm_Output ("=r", Hi),
            Volatile => True);
         System.Machine_Code.Asm
           ("csrr %0, mcycle", Outputs => Unsigned_32'Asm_Output ("=r", Lo),
            Volatile => True);
         System.Machine_Code.Asm
           ("csrr %0, mcycleh", Outputs => Unsigned_32'Asm_Output ("=r", Hi2),
            Volatile => True);
         exit when Hi = Hi2;
      end loop;
      return Shift_Left (Unsigned_64 (Hi), 32) or Unsigned_64 (Lo);
   end Cycles;

   procedure Write_Back (Range_Of : Range_T; Done : out Boolean) is
      Lines : Range_T;
      L1_Done, L2_Done : Boolean;
   begin
      if not In_PSRAM (Range_Of) or else Range_Of.Size > Max_Sync_Size then
         Done := False;
         return;
      end if;
      Lines := Cover (Range_Of, Line_Bytes);
      if Lines.Size = 0 then
         Done := True;
         return;
      end if;
      --  the core's stores ahead of the operation; the L1 data cache's
      --  lines to the L2 cache first, then the L2 cache's to the PSRAM
      System.Machine_Code.Asm ("fence rw, rw", Volatile => True);
      ESP32P4_Cache_Host.Sync (Map_L1_DCache, Lines, L1_Done);
      ESP32P4_Cache_Host.Sync (Map_L2_Cache, Lines, L2_Done);
      System.Machine_Code.Asm ("fence rw, rw", Volatile => True);
      Done := L1_Done and L2_Done;
   end Write_Back;

   procedure Frame_Start (Range_Of : Range_T) is
   begin
      ESP32P4_Cache_Probe.Before_Draw (Range_Of);
   end Frame_Start;

   procedure Frame_Written (Range_Of : Range_T) is
      Start, Took : Unsigned_64;
      Done        : Boolean := True;
   begin
      Start := Cycles;
      if ESP32P4_Cache_Probe.Write_Back_Frames then
         Write_Back (Range_Of, Done);
      end if;
      Took := Cycles - Start;
      Frames.Calls := Frames.Calls + 1;
      if not Done then
         Frames.Failed := Frames.Failed + 1;
      end if;
      Frames.Last := Range_Of;
      if In_PSRAM (Range_Of) then
         Frames.Last_Lines := Cover (Range_Of, Line_Bytes);
      end if;
      Frames.Last_Cycles := Took;
      Frames.Max_Cycles := Unsigned_64'Max (Frames.Max_Cycles, Took);
      Frames.Sum_Cycles := Frames.Sum_Cycles + Took;
      Frames.Max_Size := Unsigned_32'Max (Frames.Max_Size, Range_Of.Size);
   end Frame_Written;

   function Figures return Figures_T is (Frames);

end ESP32P4_Cache;
