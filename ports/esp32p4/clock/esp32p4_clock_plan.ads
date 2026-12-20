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

--  The arithmetic of the ESP32-P4's HP clock tree, without a register:
--  the CPU PLL's (CPLL's) dividers for a rate, the tree's four dividers
--  for a core's rate, the bounds the manual sets, and the values of the
--  registers that carry them. ESP32P4_CPU_Clock writes what this unit
--  computes; obj/esp32p4_clock_test checks it on the host.
--
--  The tree (TRM 1.0, 12.2.4.1, pp. 1079-1080): ROOT_CLK (the crystal,
--  the CPLL or the RC oscillator, LP_CLKRST_HP_ROOT_CLK_SRC_SEL) divided
--  in turn into CPU_CLK, MEM_CLK, SYS_CLK and APB_CLK, at most 400, 200,
--  200 and 100 MHz; each divisor is its field plus one (ESP-IDF's
--  clk_tree_ll.h of esp32p4, clk_ll_cpu_set_divider: "integer - 1"), the
--  fields of HP_SYS_CLKRST_ROOT_CLK_CTRL0..2 (Registers 12.2 to 12.4).
--  The CPLL (ESP-IDF's sources, Apache-2.0, read as documentation; the
--  numbers only): soc/regi2c_cpll.h, registers 2 (OC_REF_DIV bits 3:0,
--  OC_DCHGP 6:4, OC_ENB_FCAL 7), 3 (OC_DIV_7_0) and 6 (OC_DCUR 2:0,
--  OC_DHREF_SEL 5:4, OC_DLREF_SEL 7:6) of the analog slave 0x67;
--  hal/clk_tree_ll.h, clk_ll_cpll_set_config and clk_ll_cpll_get_freq_mhz:
--  from revision 1 on, the rate is the crystal's times OC_DIV_7_0 over
--  OC_REF_DIV + 1 (10 for 400 MHz, 9 for 360 MHz from 40 MHz), DCHGP 5,
--  DCUR 3, DHREF_SEL 3, DLREF_SEL 1.

with Interfaces; use Interfaces;

package ESP32P4_Clock_Plan is

   --  The crystal, 40 MHz on the kit (seen on the board on 2026-12-18)
   Crystal_MHz : constant := 40;

   --  The tree's bounds in MHz (TRM 12.2.4.1)
   Max_CPU_MHz : constant := 400;
   Max_Mem_MHz : constant := 200;
   Max_Sys_MHz : constant := 200;
   Max_APB_MHz : constant := 100;

   --  The core's rate this box asks for: the CPLL's 320 MHz as the ROM
   --  leaves it configured and locked (its register 3 reads 8), undivided.
   --  decision: not the datasheet's 400 MHz for revision 3: on the board
   --  (2026-12-18) a switch to 360 or 400 MHz hangs the chip with the HP
   --  domain's voltage as the ROM leaves it (ESP-IDF's rtc_clk_init raises
   --  it from the eFuse's calibration before its switch; the manual does
   --  not document the steps), while 320 MHz runs
   Target_CPU_MHz : constant := 320;

   --  The memory clock (L2MEM, the L2 cache, the ROM) this box keeps to,
   --  below the manual's 200 MHz. decision: on the board (2026-12-18), a
   --  program running from L2MEM hung at the root's switch to the CPLL in
   --  three runs of four with MEM_CLK at 160 MHz and ran in every run
   --  with it at 80 MHz (the DMI's program, from flash, ran at 160 MHz);
   --  the voltage the ROM leaves is the likely cause, as above
   Box_Max_Mem_MHz : constant := 100;

   --  The highest rates run on the supply the ROM leaves (the HP system
   --  regulator): the core and the memory clock's bound of the box before
   --  the supply's switch to the DCDC (ESP32P4_Supply_Chip). decision: on
   --  the board (2026-12-18) the root's switch from the crystal to the
   --  CPLL at 360 or 400 MHz hung the chip on that supply, and with the
   --  memory clock at 160 MHz in three runs of four, while 320 / 80 MHz
   --  ran in every run
   Unswitched_Max_CPU_MHz : constant := 320;
   Unswitched_Max_Mem_MHz : constant := 100;

   --  The core's rate and the memory clock's bound a start asks for, the
   --  ones given if the supply is switched to the DCDC, else at most the
   --  unswitched ones. decision (the user's, 2026-12-20): the higher
   --  rates only on the switched supply
   function Start_CPU_MHz (Switched : Boolean; Rate_MHz : Natural)
                           return Natural is
     (if Switched then Rate_MHz
      else Natural'Min (Rate_MHz, Unswitched_Max_CPU_MHz));
   function Start_Mem_MHz (Switched : Boolean; Mem_MHz : Natural)
                           return Natural is
     (if Switched then Mem_MHz
      else Natural'Min (Mem_MHz, Unswitched_Max_Mem_MHz));

   --  The CPLL's two dividers
   type PLL_T is record
      Ref_Div : Unsigned_8 := 0;
      Div_7_0 : Unsigned_8 := 0;
   end record;

   --  The CPLL's rate in MHz from its dividers (revision 1 and later)
   function PLL_MHz (P : PLL_T; Xtal_MHz : Natural) return Natural;

   --  The dividers for a CPLL rate: Ref_Div 0 and the rate over the
   --  crystal's; OK False when the rate is not a whole multiple of the
   --  crystal's between 2 and 255 times, or above the CPLL's 400 MHz
   procedure PLL_For
     (Rate_MHz, Xtal_MHz : Natural; P : out PLL_T; OK : out Boolean);

   --  The bytes written to the CPLL's analog registers 2, 3 and 6
   function Ref_Div_Byte (P : PLL_T) return Unsigned_8;
   function Div_Byte (P : PLL_T) return Unsigned_8;
   function Dcur_Byte return Unsigned_8;

   subtype Divisor_T is Natural range 1 .. 256;

   --  The tree's divisors, each of the clock before it
   type Tree_T is record
      CPU : Divisor_T := 1;
      Mem : Divisor_T := 2;
      Sys : Divisor_T := 1;
      APB : Divisor_T := 2;
   end record;

   --  The four clocks of the tree in MHz, truncated
   type Rates_T is record
      CPU, Mem, Sys, APB : Natural := 0;
   end record;

   function Rates (Root_MHz : Natural; T : Tree_T) return Rates_T;

   --  The tree's clocks within the manual's bounds
   function Within_Bounds (Root_MHz : Natural; T : Tree_T) return Boolean;

   --  The divisors for a core's rate from a root: the core's divisor the
   --  root's over the core's, then the smallest memory and APB divisors
   --  that keep the bounds, the memory's at most Mem_MHz (the system clock
   --  undivided, as ESP-IDF's rtc_clk_cpu_freq_to_cpll_mhz); OK False when
   --  the core's rate does not divide the root's or no divisor keeps the
   --  bounds
   procedure Tree_For
     (Root_MHz, CPU_MHz : Natural; T : out Tree_T; OK : out Boolean;
      Mem_MHz : Natural := Max_Mem_MHz);

   --  HP_SYS_CLKRST_ROOT_CLK_CTRL0..2 with the tree's integer divisors
   --  (the fractional parts cleared, the update bit clear): CTRL0
   --  CPU_CLK_DIV_NUM 12:5, NUMERATOR 20:13, DENOMINATOR 28:21, the rest
   --  of Old kept (CPUICM_DELAY_NUM 3:0); CTRL1 MEM_CLK_DIV_NUM 7:0, its
   --  fraction 23:8, SYS_CLK_DIV_NUM 31:24; CTRL2 SYS's fraction 15:0,
   --  APB_CLK_DIV_NUM 23:16, its numerator 31:24
   function Ctrl0 (Old : Unsigned_32; T : Tree_T) return Unsigned_32;
   function Ctrl1 (T : Tree_T) return Unsigned_32;
   function Ctrl2 (T : Tree_T) return Unsigned_32;

   --  The tree's integer divisors read back from the three registers
   function Tree_Of (C0, C1, C2 : Unsigned_32) return Tree_T;

   --  The core's cycles in a millisecond at a rate in MHz
   function Cycles_Per_Ms (CPU_MHz : Natural) return Unsigned_64 is
     (Unsigned_64 (CPU_MHz) * 1_000);

end ESP32P4_Clock_Plan;
