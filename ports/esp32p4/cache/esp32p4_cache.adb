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

   --  The bound of the next write-back's operations (Cut_Next), then the
   --  plan's again
   Next_Polls : Natural := Max_Polls;

   procedure Cut_Next (Polls : Natural) is
   begin
      Next_Polls := Polls;
   end Cut_Next;

   procedure Sync (Map : Unsigned_32; Lines : Range_T; Done : out Boolean) is
   begin
      ESP32P4_Cache_Host.Sync (Map, Lines, Next_Polls, Done);
   end Sync;

   --  the core's stores ahead of the operations, and theirs ahead of
   --  what follows
   procedure Fence is
   begin
      System.Machine_Code.Asm ("fence rw, rw", Volatile => True);
   end Fence;

   procedure Steps is new Write_Back_Steps (Sync, Fence);

   procedure Write_Back (Range_Of : Range_T; Outcome : out Outcome_T) is
   begin
      Steps (Range_Of, Line_Bytes, Outcome);
      Next_Polls := Max_Polls;
   end Write_Back;

   procedure Frame_Start (Range_Of : Range_T) is
   begin
      ESP32P4_Cache_Probe.Before_Draw (Range_Of);
   end Frame_Start;

   procedure Frame_Written (Range_Of : Range_T; Outcome : out Outcome_T) is
      Start, Took : Unsigned_64;
   begin
      Outcome := Written;
      Start := Cycles;
      if ESP32P4_Cache_Probe.Write_Back_Frames then
         Write_Back (Range_Of, Outcome);
      end if;
      Took := Cycles - Start;
      Frames.Calls := Frames.Calls + 1;
      if Outcome /= Written then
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
