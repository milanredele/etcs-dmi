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

--  The arithmetic of the DMI box's watchdog, without a register: the
--  times, the stage's count for a time and the configuration's words of
--  the RTC watchdog (RWDT, [TRM] 19.2, pp. 1553-1557; its registers 19.1
--  to 19.7, pp. 1560-1563). ESP32P4_Watchdog (ports/esp32p4/first) writes
--  them; obj/esp32p4_watchdog_test checks this unit on the host.
--
--  decision: the RWDT, not a timer group's MWDT: the RWDT counts
--  LP_DYN_SLOW_CLK, in the active mode the frequency of LP_SLOW_CLK, the
--  internal RC_SLOW_CLK of 150 kHz ([TRM] 12.2.4.2, Table 12.2-2, p. 1080;
--  12.2.2 p. 1078), a clock of the LP system that neither the crystal (the
--  system timer's source and the core's PLL's) nor the core's clock
--  drive; an MWDT counts PLL_F80M_CLK, RC_FAST_CLK or XTAL_CLK, so with
--  the crystal's or the PLL's failure it could stop with what it guards.
--  And the RWDT alone has the system reset among its actions (Table
--  19.2-1: "the whole digital system, including the LP system"; an MWDT
--  resets the HP core at most), so the box comes up as from the power-on,
--  the display's stream ended. It has no prescaler: a stage's count is
--  in cycles of the slow clock.

with Interfaces; use Interfaces;

package ESP32P4_Watchdog_Plan is

   --  RTC_WDT_WKEY's value that opens the registers (19.2.2.3)
   Key : constant Unsigned_32 := 16#50D8_3AA1#;

   --  RC_SLOW_CLK as measured on the chip (2026-12-18, the link's test
   --  variant hang: a stage of 150 000 counts ended in the reset 1262 ms
   --  and 1260 ms after the last feed, 119 kHz; ports/esp32p4/README.md
   --  "The watchdog"); [TRM] 12.2.2 says 150 kHz, an RC oscillator not
   --  calibrated here, so a time is the chip's within tens of per cent
   Slow_Hz : constant := 119_000;

   --  decision: the time from the program's first instructions to the
   --  box's loop (the start, the display's included: 745 ms on the chip,
   --  2026-12-18), one stage long enough for any start that ends
   Start_Ms : constant := 3_000;

   --  decision: the time the box's loop has between two feeds, the
   --  proposal the user confirms or changes: the loop feeds every cycle of
   --  50 ms; its longest cycle seen on the chip, a digest and its lines,
   --  about 110 ms; 1000 ms is the DMI's own bound on a silent link
   --  (General_Parameters.EVC_Link_Timeout_Ms): a frozen picture lasts no
   --  longer than a lost link takes to show
   Box_Ms : constant := 1_000;

   --  The longest time this unit computes for
   Max_Ms : constant := 60_000;

   --  The cycles of a clock of Hz for Ms, rounded up, at least 1
   function Hold (Ms : Positive; Hz : Positive) return Unsigned_32
     with Pre => Ms <= Max_Ms and then Hz <= 1_000_000;

   --  The milliseconds a stage of Hold cycles of a clock of Hz lasts,
   --  rounded down
   function Time_Ms (Hold : Unsigned_32; Hz : Positive) return Unsigned_64;

   --  RTC_WDT_CONFIG0_REG's fields (Register 19.1, p. 1560)
   Enable       : constant Unsigned_32 := 2**31;
   Flashboot    : constant Unsigned_32 := 2**12;
   Stage_0_Low  : constant := 28;  -- STG0 30:28
   Stage_1_Low  : constant := 25;  -- STG1 27:25
   Stage_2_Low  : constant := 22;  -- STG2 24:22
   Stage_3_Low  : constant := 19;  -- STG3 21:19
   No_Action    : constant Unsigned_32 := 0;
   Interrupt    : constant Unsigned_32 := 1;
   System_Reset : constant Unsigned_32 := 4;

   --  RTC_WDT_INT_RAW_REG and RTC_WDT_INT_CLR_REG: the RWDT's bit 31
   --  (Registers 19.10 and 19.13), set by a stage whose action is the
   --  interrupt, with or without its enable
   RWDT_Int : constant Unsigned_32 := 2**31;

   --  The stage 0's count: a stage of no action and one count. Stage 0's
   --  time is RTC_WDT_STG0_HOLD shifted left by the eFuse's
   --  EFUSE_WDT_DELAY_SEL + 1 (19.2.2.2, p. 1556), stage 1's is its count
   --  as written: so the time is stage 1's, the eFuse not read
   Stage_0_Hold : constant Unsigned_32 := 1;

   --  RTC_WDT_FEED_REG: bit 31 written feeds (Register 19.6)
   Feed_Word : constant Unsigned_32 := 2**31;

   --  RTC_WDT_CONFIG0_REG armed from its value Old: enabled, stage 0 no
   --  action, stage 1 the system reset, stages 2 and 3 no action, the
   --  flash boot's protection off; the reset lengths and the rest of Old
   --  kept; Stage_1 another action for a test (the interrupt: a stage's
   --  end seen without a reset)
   function Armed
     (Old : Unsigned_32; Stage_1 : Unsigned_32 := System_Reset)
      return Unsigned_32
     with Pre => Stage_1 <= System_Reset;

   --  RTC_WDT_CONFIG0_REG stopped from Old: not enabled, no flash boot's
   --  protection, the rest kept
   function Stopped (Old : Unsigned_32) return Unsigned_32;

end ESP32P4_Watchdog_Plan;
