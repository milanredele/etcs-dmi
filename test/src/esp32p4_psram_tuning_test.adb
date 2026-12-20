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

--  The PSRAM's tuning arithmetic and choice (ESP32P4_PSRAM_Tuning) on
--  made-up scans: the delay table's two halves, the bus clock's words,
--  the longest run and its tie, ESP-IDF's phase and point, the margin
--  at a window's edges and at the table's, and the reference's bits.

with Ada.Command_Line;
with Ada.Text_IO;
with Interfaces;           use Interfaces;
with ESP32P4_PSRAM_Tuning; use ESP32P4_PSRAM_Tuning;

procedure ESP32P4_PSRAM_Tuning_Test is

   Checks, Failures : Natural := 0;

   procedure Check (Condition : Boolean; What : String) is
   begin
      Checks := Checks + 1;
      if not Condition then
         Failures := Failures + 1;
         Ada.Text_IO.Put_Line ("FAILED: " & What);
      end if;
   end Check;

   N : constant := Reads_Per_Point;

   --  A scan of the delay line passing on First .. Last, the rest failed
   --  (a few reads equal: not a pass)
   function Window (First, Last : Natural) return Counts_T is
      C : Counts_T (Point_T) := (others => 3);
   begin
      for I in First .. Last loop
         C (I) := N;
      end loop;
      return C;
   end Window;

   First, Length : Natural;
   Ref_Or, Ref_And : Unsigned_32;

   type Offsets_T is array (Positive range <>) of Unsigned_32;

begin
   --  the delay table: DQS delayed 15 .. 1, nothing, then the data 1 .. 15
   Check (DQS_Delay (0) = 15 and then Data_Delay (0) = 0, "point 0: the DQS by 15");
   Check (DQS_Delay (14) = 1 and then Data_Delay (14) = 0, "point 14: the DQS by 1");
   Check (DQS_Delay (No_Delay) = 0 and then Data_Delay (No_Delay) = 0,
          "point 15: no delay");
   Check (DQS_Delay (16) = 0 and then Data_Delay (16) = 1, "point 16: the data by 1");
   Check (DQS_Delay (30) = 0 and then Data_Delay (30) = 15, "point 30: the data by 15");
   for P in Point_T loop
      Check (DQS_Delay (P) = 0 or else Data_Delay (P) = 0,
             "point" & P'Image & ": one side delayed at most");
   end loop;

   --  the bus clock: 20 MHz from the crystal as on master (N 1 H 0 L 1),
   --  the divisors of 60, 80 and 120 MHz from 480, the core clock itself
   Check (Clock_Word (2) = 16#0001_0001#, "divisor 2: N 1, H 0, L 1 (master's word)");
   Check (Clock_Word (4) = 16#0003_0103#, "divisor 4: N 3, H 1, L 3");
   Check (Clock_Word (6) = 16#0005_0205#, "divisor 6: N 5, H 2, L 5");
   Check (Clock_Word (8) = 16#0007_0307#, "divisor 8: N 7, H 3, L 7");
   Check (Clock_Word (24) = 16#0017_0B17#, "divisor 24: 20 MHz from 480");
   Check (Clock_Word (1) = 16#8000_0000#, "divisor 1: CLK_EQU_SYSCLK");

   --  the rates: 80 MHz from the SPLL by 6, 200 from the MPLL by 2, the
   --  crystal's 20; the MPLL's divider for 500 and 400 MHz with the
   --  reference divider 1 kept, and its rate read back
   Check (MHz ((Source => 2, Core_Div => 1, Bus_Div => 6, others => <>)) = 80,
          "SPLL / 1 / 6: 80 MHz");
   Check (MHz ((Source => 1, Core_Div => 1, Bus_Div => 2, others => <>)) = 200,
          "MPLL / 1 / 2: 200 MHz");
   Check (MHz (Crystal) = 20, "the crystal: 20 MHz");
   Check (MPLL_Div_Byte (500, 16#C1#) = 16#C1#, "MPLL 500: div 24, ref 1");
   Check (MPLL_Div_Byte (400, 16#C1#) = 16#99#, "MPLL 400: div 19, ref 1");
   Check (MPLL_Rate (16#C1#) = 500 and then MPLL_Rate (16#99#) = 400,
          "MPLL's rate read back");

   --  the longest run, the first on a tie, none
   Longest_Run ((1, 1, 0, 1, 1, 1, 0), 1, First, Length);
   Check (First = 3 and then Length = 3, "longest run 3 .. 5");
   Longest_Run ((1, 1, 0, 1, 1), 1, First, Length);
   Check (First = 0 and then Length = 2, "a tie: the first run");
   Longest_Run ((0, 0, 0, 0), 1, First, Length);
   Check (Length = 0, "no pass: no run");
   Longest_Run ((5, 5, 5), 1, First, Length);
   Check (Length = 0, "a count other than Need is no pass");
   Longest_Run ((1, 0, 1, 1), 1, First, Length);
   Check (First = 2 and then Length = 2, "a run to the end");

   --  ESP-IDF's phase: the first of the longest run; none: phase 0
   Check (Best_Phase ((0, 1, 1, 1)) = 1, "phase: the first of 1 .. 3");
   Check (Best_Phase ((1, 0, 1, 1)) = 2, "phase: the first of the longer run");
   Check (Best_Phase ((0, 0, 0, 0)) = 0, "phase: none passed, 0");

   --  ESP-IDF's point: end - length / 2
   Check (Best_Point (Window (10, 13), N) = 11, "point: 10 .. 13 gives 13 - 2 = 11");
   Check (Best_Point (Window (10, 14), N) = 12, "point: 10 .. 14 gives the middle 12");
   Check (Best_Point (Window (7, 7), N) = 0, "point: one point is a failure, 0");
   Check (Best_Point ((Point_T => 0), N) = 0, "point: none, 0");
   Check (Best_Point (Window (0, 30), N) = 15, "point: all pass, the middle 15");

   --  the margin: two passes on each side of the chosen point
   Check (Has_Margin (Window (10, 14), N, 12), "10 .. 14 at 12: two each side");
   Check (not Has_Margin (Window (10, 13), N, 11), "10 .. 13 at 11: one below");
   Check (Has_Margin (Window (9, 13), N, 11), "9 .. 13 at 11: two each side");
   Check (not Has_Margin (Window (10, 14), N, 13), "10 .. 14 at 13: one above");
   Check (not Has_Margin ((Point_T => 0), N, 0), "no window: no margin");
   Check (Has_Margin (Window (0, 30), N, Best_Point (Window (0, 30), N)),
          "the whole table: margin");
   --  a window at the table's edge: the chosen point near it lacks margin
   Check (Best_Point (Window (0, 2), N) = 1
          and then not Has_Margin (Window (0, 2), N, 1),
          "0 .. 2: point 1, no margin");
   --  a longer second window is the one judged
   declare
      C : Counts_T := Window (20, 26);
   begin
      C (3) := N;
      C (4) := N;
      Check (Best_Point (C, N) = 23 and then Has_Margin (C, N, 23),
             "two windows: the longer, 23 with margin");
      Check (not Has_Margin (C, N, 3), "two windows: the shorter is not judged");
   end;

   --  the reference: every bit is 0 and 1 in some word, neighbours
   --  complementary in pairs
   Ref_Or := 0;
   Ref_And := 16#FFFF_FFFF#;
   for I in 0 .. 31 loop
      Ref_Or := Ref_Or or Reference (I);
      Ref_And := Ref_And and Reference (I);
   end loop;
   Check (Ref_Or = 16#FFFF_FFFF# and then Ref_And = 0, "the reference: every bit both ways");
   for I in 0 .. 15 loop
      Check (Reference (2 * I + 1) = not Reference (2 * I),
             "the reference: pair" & I'Image & " complementary");
   end loop;

   --  The memory probe's pattern: every byte of an aligned 256 B block
   --  distinct, every word and every beat naming its own offset, a beat
   --  from elsewhere naming where it belongs
   for Block of Offsets_T'(0, 16#30_0000# + 16#1_2300#, 16#1FF_FF00#) loop
      declare
         Seen : array (Unsigned_32 range 0 .. 255) of Boolean := (others => False);
         Distinct : Boolean := True;
         B : Unsigned_32;
      begin
         for O in 0 .. Unsigned_32'(255) loop
            B := Shift_Right (Pattern_Word (Block + O - O mod 4), 8 * Natural (O mod 4))
                 and 16#FF#;
            Distinct := Distinct and then not Seen (B);
            Seen (B) := True;
         end loop;
         Check (Distinct, "pattern: the 256 bytes of the block at" & Block'Image & " distinct");
      end;
   end loop;
   for O of Offsets_T'(0, 4, 16#3C#, 16#40#, 16#7FC#, 16#800#, 16#4000#,
                       16#10_0030#, 16#1FF_FFFC#)
   loop
      Check (Word_Origin (Pattern_Word (O)) = (True, O), "pattern: the word at" & O'Image);
      Check (Beat_Origin (O, Unsigned_16 (Pattern_Word (O) and 16#FFFF#)) = (True, O)
             and then Beat_Origin (O + 2, Unsigned_16 (Shift_Right (Pattern_Word (O), 16)))
                      = (True, O + 2),
             "pattern: the two beats at" & O'Image);
   end loop;
   Check (Beat_Origin (16#10_0030#, Unsigned_16 (Pattern_Word (16#10_0070#) and 16#FFFF#))
          = (True, 16#10_0070#), "pattern: a lower beat from the next line");
   Check (Beat_Origin (16#10_0832#, Unsigned_16 (Shift_Right (Pattern_Word (16#10_0030#), 16)))
          = (True, 16#10_0032#), "pattern: an upper beat from 2 KB below");
   Check (Beat_Origin (16#10_0030#, Unsigned_16 (Shift_Right (Pattern_Word (16#10_002C#), 16)))
          = (True, 16#10_002E#), "pattern: the upper beat of the word before, held");
   Check (not Beat_Origin (16#40#, 0).Known and then not Beat_Origin (16#40#, 16#FFFF#).Known,
          "pattern: a beat of zeros or ones names no origin");
   Check (not Word_Origin (Rotate_Left (Pattern_Word (16#40#), 16)).Known,
          "pattern: a word with its halves swapped is no word of the pattern");

   --  the bus's rate from the MPLL as set (the map variant's 150 MHz
   --  printed 200 with the MPLL taken at its constant 400)
   declare
      R200 : constant Rate_T := (1, 1, 2, True, True, 0, True);
      Fall : constant Rate_T := (2, 8, 2, False, False, 0, False);
   begin
      Check (MHz_At (R200, 300) = 150 and then MHz (R200) = 200,
             "rate: the bus from the MPLL as set, 300 / 2");
      Check (MHz_At (R200, 0) = 0, "rate: no MPLL, no bus");
      Check (MHz_At (Fall, 0) = 30 and then MHz_At (Crystal, 0) = 20,
             "rate: the SPLL's and the crystal's rates without the MPLL");
      --  the guard: the bus at most Max_Bus_Per_Mem (4) times the memory
      --  clock; on the chip the slip came from 7.5 (2026-12-20)
      Check (Carried (200, 50) and then not Carried (200, 49),
             "guard: 200 MHz needs a memory clock of 50 MHz");
      Check (Guarded (R200, Fall, 80) = R200, "guard: the box's 80 MHz carries 200");
      Check (Guarded (R200, Fall, 200) = R200, "guard: ESP-IDF's 200 MHz carries 200");
      Check (Guarded (R200, Fall, 106) = R200, "guard: 320 / 3 carries 200");
      Check (Guarded (R200, Fall, 40) = Step_Down,
             "guard: a memory clock of 40 MHz: the next rate down, 100 MHz");
      Check (Guarded (R200, Fall, 26) = Step_Down and then MHz (Step_Down) = 100,
             "guard: 26 MHz still carries 100 (at most 104)");
      Check (Guarded (R200, Fall, 20) = Fall,
             "guard: the ROM's 20 MHz: 100 refused, the fallback's 30");
      Check (Guarded (R200, Fall, 0) = Crystal,
             "guard: a memory clock not read: the crystal's 20 MHz");
      Check (Guarded (Step_Down, Fall, 20) = Fall,
             "guard: 100 asked at 20 MHz: the fallback");
      Check (Guarded (Fall, Fall, 20) = Fall, "guard: the fallback carried as asked");
   end;

   Ada.Text_IO.Put_Line ("esp32p4_psram_tuning_test:" & Checks'Image & " checks,"
                         & Failures'Image & " failures");
   if Failures /= 0 then
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
   end if;
end ESP32P4_PSRAM_Tuning_Test;
