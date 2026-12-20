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

--  The host's test of the DMI board's clock arithmetic
--  (ports/esp32p4/clock): the CPLL's dividers and bytes for a rate, the
--  clock tree's divisors, bounds and register values, and the cross-check
--  of the system timer against the core's cycle counter (a timer that
--  stands, runs slow or fast, the counters' wraps, the emulator's
--  standing-only variant). Prints the counts; exit status 1 on a failure.

with Ada.Command_Line;
with Ada.Text_IO;
with ESP32P4_Clock_Check; use ESP32P4_Clock_Check;
with ESP32P4_Clock_Plan;  use ESP32P4_Clock_Plan;
with Interfaces;          use Interfaces;

procedure ESP32P4_Clock_Test is

   Checks, Failures : Natural := 0;

   procedure Check (OK : Boolean; What : String) is
   begin
      Checks := Checks + 1;
      if not OK then
         Failures := Failures + 1;
         Ada.Text_IO.Put_Line ("FAILED: " & What);
      end if;
   end Check;

   procedure Test_PLL is
      P  : PLL_T;
      OK : Boolean;
   begin
      --  clk_ll_cpll_set_config from revision 1: 400 MHz div 10, 360 div 9
      PLL_For (400, 40, P, OK);
      Check (OK and P = (Ref_Div => 0, Div_7_0 => 10), "400 MHz: div 10");
      PLL_For (360, 40, P, OK);
      Check (OK and P.Div_7_0 = 9, "360 MHz: div 9");
      --  the ROM's own setting on the board: register 3 reads 8
      PLL_For (320, 40, P, OK);
      Check (OK and P.Div_7_0 = 8 and PLL_MHz (P, 40) = 320,
             "320 MHz: div 8, read back 320");
      Check (PLL_MHz ((Ref_Div => 1, Div_7_0 => 8), 40) = 160,
             "the reference divider halves");
      PLL_For (330, 40, P, OK);
      Check (not OK and P.Div_7_0 = 0, "330 MHz is no multiple: refused");
      PLL_For (440, 40, P, OK);
      Check (not OK, "440 MHz above the CPLL's 400: refused");
      PLL_For (40, 40, P, OK);
      Check (not OK, "a multiple of 1: refused");
      PLL_For (400, 0, P, OK);
      Check (not OK, "no crystal: refused");
      --  the bytes of clk_ll_cpll_set_config: DCHGP 5 in 6:4, DLREF 1 in
      --  7:6, DHREF 3 in 5:4, DCUR 3 in 2:0 (the board read 0x50 and,
      --  after our write, 0x73)
      Check (Ref_Div_Byte ((Ref_Div => 0, Div_7_0 => 8)) = 16#50#,
             "register 2 is 0x50");
      Check (Div_Byte ((Ref_Div => 0, Div_7_0 => 8)) = 8, "register 3 is 8");
      Check (Dcur_Byte = 16#73#, "register 6 is 0x73");
   end Test_PLL;

   procedure Test_Tree is
      T  : Tree_T;
      OK : Boolean;
      R  : Rates_T;
   begin
      Tree_For (400, 400, T, OK);
      Check (OK and T = (CPU => 1, Mem => 2, Sys => 1, APB => 2),
             "400 MHz: 400 200 200 100 (rtc_clk_cpu_freq_to_cpll_mhz)");
      R := Rates (400, T);
      Check (R = (400, 200, 200, 100), "400 MHz: the rates");
      Tree_For (320, 320, T, OK);
      Check (OK and T = (CPU => 1, Mem => 2, Sys => 1, APB => 2),
             "320 MHz: the same divisors");
      Check (Rates (320, T) = (320, 160, 160, 80), "320 MHz: the rates");
      Tree_For (320, 320, T, OK, Unswitched_Max_Mem_MHz);
      Check (OK and T = (CPU => 1, Mem => 4, Sys => 1, APB => 1),
             "320 MHz on the ROM's supply: 320 80 80 80");
      Tree_For (Target_CPU_MHz, Target_CPU_MHz, T, OK, Box_Max_Mem_MHz);
      Check (OK and Rates (Target_CPU_MHz, T) = (400, 200, 200, 100),
             "the box's rates: 400 200 200 100");
      Tree_For (400, 400, T, OK, 300);
      Check (OK and T.Mem = 2, "a memory bound above the manual's: 200");
      Tree_For (400, 200, T, OK);
      Check (OK and T = (CPU => 2, Mem => 1, Sys => 1, APB => 2),
             "200 MHz of 400: 200 200 200 100");
      Tree_For (400, 100, T, OK);
      Check (OK and T = (CPU => 4, Mem => 1, Sys => 1, APB => 1),
             "100 MHz of 400: undivided below");
      Tree_For (40, 40, T, OK);
      Check (OK and T = (CPU => 1, Mem => 1, Sys => 1, APB => 1),
             "the crystal: all 40");
      Tree_For (400, 300, T, OK);
      Check (not OK, "300 does not divide 400: refused");
      Tree_For (400, 0, T, OK);
      Check (not OK, "a core of 0 MHz: refused");
      Check (Within_Bounds (400, (1, 2, 1, 2)), "400 200 200 100 within");
      Check (not Within_Bounds (400, (1, 1, 1, 2)), "a memory of 400 MHz");
      Check (not Within_Bounds (400, (1, 2, 1, 1)), "an APB of 200 MHz");
      Check (not Within_Bounds (480, (1, 2, 1, 2)), "a core of 480 MHz");
      Check (not Within_Bounds (402, (1, 2, 1, 2)),
             "402 MHz is above, truncation not withstanding");
      --  the registers (TRM Registers 12.2 to 12.4; the board read
      --  CTRL0 0, CTRL1 1, CTRL2 0x10000: the divisors 1 2 1 2)
      T := (CPU => 1, Mem => 2, Sys => 1, APB => 2);
      Check (Ctrl0 (0, T) = 0 and Ctrl1 (T) = 1 and Ctrl2 (T) = 16#1_0000#,
             "the ROM's registers are the divisors 1 2 1 2");
      Check (Tree_Of (0, 1, 16#1_0000#) = T, "read back as 1 2 1 2");
      T := (CPU => 4, Mem => 3, Sys => 2, APB => 5);
      Check (Ctrl0 (16#E000_000F#, T) = 16#E000_006F#,
             "CTRL0: the divisor in 12:5, the delay and 31:29 kept");
      Check (Ctrl0 (16#1FFF_FFF0#, T) = 16#0000_0060#,
             "CTRL0: the fraction and the update bit cleared");
      Check (Ctrl1 (T) = 16#0100_0002#, "CTRL1: memory 7:0, system 31:24");
      Check (Ctrl2 (T) = 16#0004_0000#, "CTRL2: APB 23:16");
      Check (Tree_Of (Ctrl0 (0, T), Ctrl1 (T), Ctrl2 (T)) = T,
             "every divisor read back");
      Check (Cycles_Per_Ms (320) = 320_000, "320 MHz: 320 000 cycles a ms");
   end Test_Tree;

   procedure Test_Judge is
      Rate_320 : constant Unsigned_64 := 320_000;
   begin
      Check (Rate (16_000_000, 320_000_000) = 320_000,
             "the board after the switch: 320 000 cycles per ms");
      Check (Rate (16_000_064, 40_000_160) = 40_000,
             "the board before: 40 000");
      Check (Rate (0, 5) = 0, "no tick: no rate");
      --  a second at 320 MHz
      Check (Judge (16_000_000, 320_000_000, Rate_320, 5) = Agree,
             "exact: agree");
      Check (Judge (16_000_006, 319_999_992, Rate_320, 5) = Agree,
             "the board's skew: agree");
      Check (Judge (0, 320_000_000, Rate_320, 5) = Standing, "standing");
      Check (Judge (0, 0, Rate_320, 5) = Agree, "nothing passed: agree");
      Check (Judge (8_000_000, 320_000_000, Rate_320, 5) = Slow,
             "half the ticks: slow");
      Check (Judge (15_100_000, 320_000_000, Rate_320, 5) = Slow,
             "5.6 % slow: slow");
      Check (Judge (15_300_000, 320_000_000, Rate_320, 5) = Agree,
             "4.4 % slow: agree");
      Check (Judge (16_700_000, 320_000_000, Rate_320, 5) = Agree,
             "4.4 % fast: agree");
      Check (Judge (16_900_000, 320_000_000, Rate_320, 5) = Fast,
             "5.6 % fast: fast");
      Check (Judge (32_000_000, 320_000_000, Rate_320, 5) = Fast,
             "twice the ticks: fast");
      Check (Judge (1, 320_000_000, Rate_320, Standing_Only) = Agree,
             "the emulator's variant: slow is not judged");
      Check (Judge (99_000_000, 320_000_000, Rate_320, Standing_Only)
             = Agree, "the emulator's variant: fast is not judged");
      Check (Judge (0, 320_000_000, Rate_320, Standing_Only) = Standing,
             "the emulator's variant: standing is");
      Check (Judge (16_000_000, 40_000_000, 40_000, 5) = Agree,
             "on the crystal: agree");
   end Test_Judge;

   procedure Test_Window is
      W : Window_T;
      V : Verdict_T;
      T : Unsigned_64 := 0;
      C : Unsigned_64 := 0;
      Found : Boolean := False;
   begin
      Step (W, 5, 7, 320_000, 5, V);
      Check (V = Agree and W.Started and W.Ticks = 5 and W.Cycles = 7,
             "the first call opens the window");
      --  a cycle of the box every 50 ms, agreeing, for ten seconds
      W := (others => <>);
      for I in 1 .. 200 loop
         Step (W, T, C, 320_000, 5, V);
         Found := Found or V /= Agree;
         T := T + 50 * 16_000;
         C := C + 50 * 320_000;
      end loop;
      Check (not Found, "ten seconds agreeing: no verdict");
      --  then the timer stands: found within the window and a cycle
      Found := False;
      for I in 1 .. 22 loop
         Step (W, T, C, 320_000, 5, V);
         if V = Standing then
            Found := True;
            exit;
         end if;
         C := C + 50 * 320_000;
      end loop;
      Check (Found, "a standing timer found within 1.1 s");
      --  a timer at half speed: Slow at the window's end
      W := (others => <>);
      Found := False;
      for I in 1 .. 50 loop
         Step (W, T, C, 320_000, 5, V);
         Found := Found or V = Slow;
         T := T + 25 * 16_000;
         C := C + 50 * 320_000;
      end loop;
      Check (Found, "a timer at half speed: slow");
      --  a timer twice as fast: Fast, the window closed by the ticks
      W := (others => <>);
      Found := False;
      for I in 1 .. 50 loop
         Step (W, T, C, 320_000, 5, V);
         Found := Found or V = Fast;
         T := T + 100 * 16_000;
         C := C + 50 * 320_000;
      end loop;
      Check (Found, "a timer twice as fast: fast");
      --  the cycle counter wraps at 2**64 within a window: no verdict
      W := (others => <>);
      T := 0;
      C := Unsigned_64'Last - 30 * 320_000;
      Found := False;
      for I in 1 .. 100 loop
         Step (W, T, C, 320_000, 5, V);
         Found := Found or V /= Agree;
         T := T + 50 * 16_000;
         C := C + 50 * 320_000;
      end loop;
      Check (not Found, "the cycle counter's wrap: agree");
      --  a box whose reads are seconds apart: judged over the long window
      W := (others => <>);
      Step (W, 0, 0, 320_000, 5, V);
      Step (W, 5_000 * 16_000, 5_000 * 320_000, 320_000, 5, V);
      Check (V = Agree, "five seconds between two reads, agreeing");
      Step (W, 5_000 * 16_000, 10_000 * 320_000, 320_000, 5, V);
      Check (V = Standing, "five seconds standing between two reads");
   end Test_Window;

   procedure Test_Wrap is
   begin
      Check (Ticks_Between (10, 25) = 15, "ticks between two reads");
      Check (Ticks_Between (Counter_Mask - 4, 5) = 10,
             "the 52-bit counter's wrap is ten ticks");
      Check (Ticks_Between (25, 10) = Counter_Mask - 14,
             "a read lower than the last is a wrap, not a standstill");
      Check (Ticks_Between (7, 7) = 0, "the same read: no tick");
   end Test_Wrap;

   --  The rate measured at the start against the rate set: a timer wrong
   --  from the power-up, which the windows judged at the measured rate
   --  never find
   procedure Test_Rate is
   begin
      Check (Judge_Rate (320_000, 320_000, 5) = Agree, "the PLL's rate");
      Check (Judge_Rate (319_999, 320_000, 5) = Agree,
             "the PLL's rate as measured on the chip");
      Check (Judge_Rate (40_000, 40_000, 5) = Agree, "the crystal's rate");
      Check (Judge_Rate (336_000, 320_000, 5) = Agree, "5 % slow: agree");
      Check (Judge_Rate (336_001, 320_000, 5) = Slow, "beyond 5 %: slow");
      Check (Judge_Rate (304_000, 320_000, 5) = Agree, "5 % fast: agree");
      Check (Judge_Rate (303_999, 320_000, 5) = Fast, "beyond 5 %: fast");
      Check (Judge_Rate (640_000, 320_000, 5) = Slow,
             "a timer at half its rate from the power-up: slow");
      Check (Judge_Rate (160_000, 320_000, 5) = Fast,
             "the rate taken at half (the fault's build): fast");
      Check (Judge_Rate (320_000, 40_000, 5) = Slow,
             "the PLL's cycles against the crystal's rate set: slow");
      Check (Judge_Rate (40_000, 320_000, 5) = Fast,
             "the crystal's cycles against the PLL's rate set: fast");
      Check (Judge_Rate (640_000, 320_000, Standing_Only) = Agree,
             "the emulator's tolerance: no rate judged");
   end Test_Rate;

   --  The rates a start asks for, by the supply's switch
   procedure Test_Start_Rates is
   begin
      Check (Start_CPU_MHz (True, 400) = 400 and Start_Mem_MHz (True, 200)
             = 200, "switched: 400 / 200 MHz as asked");
      Check (Start_CPU_MHz (False, 400) = 320
             and Start_Mem_MHz (False, 200) = 100,
             "not switched: at most 320 MHz and a memory bound of 100");
      Check (Start_CPU_MHz (False, 160) = 160
             and Start_Mem_MHz (False, 80) = 80,
             "not switched: lower rates as asked");
      declare
         T  : Tree_T;
         OK : Boolean;
      begin
         Tree_For (320, Start_CPU_MHz (False, 400), T, OK,
                   Start_Mem_MHz (False, 200));
         Check (OK and Rates (320, T) = (320, 80, 80, 80),
                "not switched: the tree of 320 / 80 MHz");
      end;
   end Test_Start_Rates;

begin
   Test_PLL;
   Test_Tree;
   Test_Judge;
   Test_Window;
   Test_Wrap;
   Test_Rate;
   Test_Start_Rates;
   Ada.Text_IO.Put_Line ("esp32p4_clock_test:" & Natural'Image (Checks)
                         & " checks," & Natural'Image (Failures)
                         & " failures");
   if Failures > 0 then
      Ada.Command_Line.Set_Exit_Status (1);
   end if;
end ESP32P4_Clock_Test;
