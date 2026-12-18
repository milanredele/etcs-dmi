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

--  The PSRAM's program: the supply's registers read and printed with the
--  words a setting of VO2 at 1800 mV would write (none is written), the
--  controller and the device brought up (ESP32P4_PSRAM), the device's
--  identity printed, the MMU mapped, then a memory test an addressing
--  fault cannot pass, its lines on UART0 (ports/esp32p4/board.sh on the
--  chip, ports/esp32p4/run.sh psram under the emulator):
--  each word written with its own address and read back; a walking bit
--  over the address lines (a word at every power of two); the first and
--  last word of every 64 KB page of the MMU; the complement of the
--  first pattern written and read back, and read again after a pause of
--  a second (a refresh that fails shows then); on the chip the same
--  through the uncached view 0x8800_0000. The differences counted, the
--  first three with their address, the word written and the word read;
--  each pass's time by the system timer and the core's cycles.

with ESP32P4_Board;        use ESP32P4_Board;
with ESP32P4_Clock;
with ESP32P4_LDO;          use ESP32P4_LDO;
with ESP32P4_LDO_Chip;
with ESP32P4_PSRAM;
with ESP32P4_PSRAM_Target; use ESP32P4_PSRAM_Target;
with PSRAM_Probe;
with PSRAM_Trace;
with Interfaces;           use Interfaces;
with Mem_C;
pragma Unreferenced (Mem_C);  --  memcpy and memset, ahead of the runtime's
with System.Storage_Elements; use System.Storage_Elements;

procedure PSRAM_Main is

   Words : constant Unsigned_32 := Test_Bytes / 4;

   type Word_Array is array (Unsigned_32 range 0 .. Words - 1) of Unsigned_32
     with Volatile_Components;

   Differences : Natural := 0;

   procedure Note (Address, Written, Read : Unsigned_32) is
   begin
      Differences := Differences + 1;
      if Differences <= 3 then
         Put_Line ("psram: difference at " & Hex (Address) & " wrote "
                   & Hex (Written) & " read " & Hex (Read));
      end if;
   end Note;

   --  The pattern of the word at byte offset 4 x I
   function Pattern (I : Unsigned_32; Inverted : Boolean) return Unsigned_32 is
     (if Inverted then not (ESP32P4_PSRAM.Base + 4 * I)
      else ESP32P4_PSRAM.Base + 4 * I);

   Mark_Ms     : Unsigned_64 := 0;
   Mark_Cycles : Unsigned_64 := 0;

   procedure Mark is
   begin
      Mark_Ms := ESP32P4_Clock.Milliseconds;
      Mark_Cycles := ESP32P4_Clock.Core_Cycles;
   end Mark;

   function Since return String is
     (Image (ESP32P4_Clock.Milliseconds - Mark_Ms) & " ms, "
      & Image (ESP32P4_Clock.Core_Cycles - Mark_Cycles) & " cycles");

   --  Every word of the view at Base written with its pattern
   procedure Fill (Base : Unsigned_32; Inverted : Boolean) is
      Mem : Word_Array with Import, Address => To_Address (Integer_Address (Base));
   begin
      for I in Mem'Range loop
         Mem (I) := Pattern (I, Inverted);
      end loop;
   end Fill;

   --  Every word of the view at Base compared with its pattern
   procedure Compare (Base : Unsigned_32; Inverted : Boolean) is
      Mem : Word_Array with Import, Address => To_Address (Integer_Address (Base));
      W : Unsigned_32;
   begin
      for I in Mem'Range loop
         W := Mem (I);
         if W /= Pattern (I, Inverted) then
            Note (Base + 4 * I, Pattern (I, Inverted), W);
         end if;
      end loop;
   end Compare;

   --  A word at offset 0 and at every power of two from 4 below
   --  Test_Bytes, each its own value, then all read: two address lines
   --  shorted or open leave one overwritten by another
   procedure Walking_Bit (Base : Unsigned_32) is
      Mem : Word_Array with Import, Address => To_Address (Integer_Address (Base));
      function Value (K : Natural) return Unsigned_32 is
        (16#B170_0000# + Unsigned_32 (K));
      Offset : Unsigned_32;
   begin
      Mem (0) := 16#C0FF_EE00#;
      Offset := 4;
      for K in 2 .. 31 loop
         exit when Offset >= Test_Bytes;
         Mem (Offset / 4) := Value (K);
         Offset := Offset * 2;
      end loop;
      if Mem (0) /= 16#C0FF_EE00# then
         Note (Base, 16#C0FF_EE00#, Mem (0));
      end if;
      Offset := 4;
      for K in 2 .. 31 loop
         exit when Offset >= Test_Bytes;
         if Mem (Offset / 4) /= Value (K) then
            Note (Base + Offset, Value (K), Mem (Offset / 4));
         end if;
         Offset := Offset * 2;
      end loop;
   end Walking_Bit;

   --  The first and the last word of every 64 KB page of the MMU, each
   --  with its page's number, then all read
   procedure Page_Ends (Base : Unsigned_32) is
      Mem : Word_Array with Import, Address => To_Address (Integer_Address (Base));
      Per_Page : constant Unsigned_32 := ESP32P4_PSRAM.Page / 4;
   begin
      for P in 0 .. Words / Per_Page - 1 loop
         Mem (P * Per_Page) := 16#F000_0000# + P;
         Mem (P * Per_Page + Per_Page - 1) := 16#0F00_0000# + P;
      end loop;
      for P in 0 .. Words / Per_Page - 1 loop
         if Mem (P * Per_Page) /= 16#F000_0000# + P then
            Note (Base + 4 * P * Per_Page, 16#F000_0000# + P, Mem (P * Per_Page));
         end if;
         if Mem (P * Per_Page + Per_Page - 1) /= 16#0F00_0000# + P then
            Note (Base + 4 * (P * Per_Page + Per_Page - 1), 16#0F00_0000# + P,
                  Mem (P * Per_Page + Per_Page - 1));
         end if;
      end loop;
   end Page_Ends;

   procedure Supply (Channel : Channel_T) is
      W : constant Words_T := ESP32P4_LDO_Chip.Read (Channel);
   begin
      Put_Line ("psram: VO" & Image (Unsigned_64 (Channel)) & " ldo "
                & Hex (W.Ldo) & " ana " & Hex (W.Ana)
                & (if Switched_On (W.Ldo) then " (xpd on" else " (xpd off")
                & ", dref " & Image (Unsigned_64 (Dref_Of (W.Ana)))
                & ", mul " & Image (Unsigned_64 (Mul_Of (W.Ana))) & ")");
   end Supply;

   procedure Supplies is
      F : constant Fuses_T := ESP32P4_LDO_Chip.Fuses;
      W : Words_T;
      Expected : Integer;
      Accepted : Boolean;
   begin
      Supply (2);
      Supply (3);
      Put_Line ("psram: efuse sys2 " & Hex (F.Sys_2) & " sys3 " & Hex (F.Sys_3)
                & " sys4 " & Hex (F.Sys_4));
      Plan (2, 1_800, F, ESP32P4_LDO_Chip.Read (2), W, Expected, Accepted);
      Put_Line ("psram: VO2 at 1800 mV would be ldo " & Hex (W.Ldo) & " ana "
                & Hex (W.Ana) & ", " & Image (Unsigned_64 (Expected)) & " mV"
                & (if Accepted then ", accepted" else ", refused")
                & "; not written");
   end Supplies;

   --  VO2 to 1800 mV and on: the eFuse's own code dref 5, mul 6 (1875
   --  mV by the untrimmed arithmetic) and these two words only, as the
   --  coordinator approved them on 2026-12-18 from the words this chip
   --  read (0x4020_0000, 0xA000_0000) and its eFuse; any other result of
   --  the plan writes nothing. The regulator is left on
   procedure Supply_On is
      Approved : constant Words_T := (Ldo => 16#4020_0180#, Ana => 16#5700_0000#);
      Done : Boolean;
      After_Write, After_Wait : Words_T;
   begin
      ESP32P4_LDO_Chip.Set (2, 1_800, Approved, Done, After_Write, After_Wait);
      if not Done then
         Put_Line ("psram: VO2 not written: the plan is not the approved words");
         return;
      end if;
      Put_Line ("psram: VO2 written, read back ldo " & Hex (After_Write.Ldo)
                & " ana " & Hex (After_Write.Ana) & "; after 2 ms ldo "
                & Hex (After_Wait.Ldo) & " ana " & Hex (After_Wait.Ana));
   end Supply_On;

   Modes : ESP32P4_PSRAM.Mode_Registers_T;
   Echo  : Unsigned_32;
   Size  : Unsigned_32;

   function H8 (B : Unsigned_8) return String is
     (Hex (Unsigned_32 (B)) (9 .. 10));

begin
   Stop_Boot_Watchdogs;
   ESP32P4_Clock.Start;
   Put_Line ("psram: target " & Name & ", time by " & ESP32P4_Clock.Source);
   Supplies;
   if On_Chip then
      Supply_On;
   end if;
   PSRAM_Trace.Registers;
   ESP32P4_PSRAM.Talk_Steps := True;
   Mark;
   PSRAM_Probe.Before_Start;
   ESP32P4_PSRAM.Start (On_Chip, Modes, Echo);
   PSRAM_Probe.After_Start;
   PSRAM_Trace.Registers;
   Put_Line ("psram: controller up, bus " & Image (Bus_MHz) & " MHz ("
             & "source " & Image (Core_Source) & " / "
             & Image (Core_Div_Num + 1) & " / 2), " & Since);
   if On_Chip then
      Put_Line ("psram: MR0 " & H8 (Modes.MR0) & " MR1 " & H8 (Modes.MR1)
                & " MR2 " & H8 (Modes.MR2) & " MR3 " & H8 (Modes.MR3)
                & " MR4 " & H8 (Modes.MR4) & " MR8 " & H8 (Modes.MR8)
                & ", echo " & Hex (Echo));
      Size := ESP32P4_PSRAM.Size (Modes);
      Put_Line ("psram: identity vendor " & H8 (ESP32P4_PSRAM.Vendor (Modes))
                & ", generation "
                & Image (Unsigned_64 (ESP32P4_PSRAM.Generation (Modes)) + 1)
                & ", density " & Image (Unsigned_64 (ESP32P4_PSRAM.Density (Modes)))
                & " (" & Image (Unsigned_64 (Size)) & " B), good die "
                & Image (Unsigned_64 (ESP32P4_PSRAM.Good_Die (Modes))));
      if Echo /= ESP32P4_PSRAM.Echo_Word or else Size < Test_Bytes then
         Put_Line ("psram: no identity: the test is not run");
         Supplies;
         Idle;
      end if;
   else
      Put_Line ("psram: identity not asked (emulator)");
   end if;
   ESP32P4_PSRAM.Map (Test_Bytes);
   Put_Line ("psram: mapped " & Image (Unsigned_64 (Test_Bytes / ESP32P4_PSRAM.Page))
             & " pages, entry 0 " & Hex (ESP32P4_PSRAM.Entry_Of (0)) & ", last "
             & Hex (ESP32P4_PSRAM.Entry_Of (Test_Bytes / ESP32P4_PSRAM.Page - 1)));

   Mark;
   Fill (ESP32P4_PSRAM.Base, False);
   Put_Line ("psram: address pattern written, " & Since);
   Mark;
   Compare (ESP32P4_PSRAM.Base, False);
   Put_Line ("psram: address pattern read, " & Since);
   Walking_Bit (ESP32P4_PSRAM.Base);
   Page_Ends (ESP32P4_PSRAM.Base);
   Put_Line ("psram: walking bit and page ends done");
   Mark;
   Fill (ESP32P4_PSRAM.Base, True);
   Compare (ESP32P4_PSRAM.Base, True);
   Put_Line ("psram: complement written and read, " & Since);
   Mark;
   while ESP32P4_Clock.Milliseconds < Mark_Ms + 1_000 loop
      null;
   end loop;
   Compare (ESP32P4_PSRAM.Base, True);
   Put_Line ("psram: complement read after a pause of a second, " & Since);
   Put_Line ("psram: " & Image (Unsigned_64 (Test_Bytes)) & " B through 0x48000000, "
             & Image (Unsigned_64 (Differences)) & " differences");
   if On_Chip then
      Put_Line ("psram: the uncached view 0x88000000 next");
      Mark;
      Compare (ESP32P4_PSRAM.Uncached_Base, True);
      Put_Line ("psram: complement read through 0x88000000, " & Since);
   end if;
   Put_Line ("psram: done, " & Image (Unsigned_64 (Differences)) & " differences");
   Idle;
end PSRAM_Main;
