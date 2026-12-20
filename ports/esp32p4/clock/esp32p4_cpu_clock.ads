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

--  The ESP32-P4's HP cores on their PLL: the ROM leaves them on the 40 MHz
--  crystal (seen on the board, 2026-12-18); Start brings the CPU PLL (the
--  CPLL) up at ESP32P4_Clock_Plan.Target_CPU_MHz and switches the root
--  clock to it with the tree's dividers of ESP32P4_Clock_Plan. Every step
--  that can fail is bounded by a count; a step that fails leaves the
--  cores on the crystal with the dividers as they were, and Outcome and
--  Report say which step it was (the box runs slow, it does not hang).
--  Called by every program's main right after the boot's watchdogs are
--  stopped, before anything takes a time. The flash, UART0 and the system
--  timer keep their own sources (the crystal: HP_SYS_CLKRST_PERI_CLK_
--  CTRL00 FLASH_CLK_SRC_SEL, UART0_CLK_SRC_SEL, SYSTIMER_CLK_SRC_SEL, TRM
--  12.4), so the switch changes neither the flash's timing, nor UART0's
--  divisor, nor the system timer's 16 MHz.

with Interfaces; use Interfaces;
with ESP32P4_Clock_Plan;

package ESP32P4_CPU_Clock is

   type Outcome_T is
     (Not_Started,     --  Start not called
      On_PLL,          --  the cores on the CPLL at the target rate
      Already_On_PLL,  --  the root was the CPLL at Start: nothing written
      No_Plan,         --  the plan's dividers break a bound: nothing written
      No_Analog_Bus,   --  the analog I2C master stayed busy
      No_Calibration,  --  the CPLL's calibration did not end
      No_Lock,         --  the CPLL calibrated but did not report its lock
      No_Divider);     --  a divider's update did not end

   --  The CPLL up at Rate_MHz (a multiple of the crystal's 40 MHz) and the
   --  root clock switched to it with the core undivided, else the crystal
   --  kept; the memory clock at most Mem_MHz (a test's variant may try
   --  another bound than the box's). This unit does not know the supply:
   --  its defaults are the rates the ROM's supply carries, and
   --  ESP32P4_Start, which switches the supply first, gives the box's
   procedure Start
     (Rate_MHz : Natural := ESP32P4_Clock_Plan.Unswitched_Max_CPU_MHz;
      Mem_MHz  : Natural := ESP32P4_Clock_Plan.Unswitched_Max_Mem_MHz);

   function Outcome return Outcome_T;

   --  The cores' rate as set, in MHz: the target on the CPLL, else the
   --  crystal's over the core's divisor as found
   function CPU_MHz return Natural;

   --  One line for UART0: the outcome, the rates of the tree, the CPLL's
   --  registers as read
   function Report return String;

   --  A register of the CPLL's analog slave read through the analog I2C
   --  master (TRM 49.5); OK False when the master stayed busy
   procedure Analog_Read
     (Reg_No : Unsigned_8; Value : out Unsigned_8; OK : out Boolean);

   --  The memory clock in force in MHz, read from the chip, not from
   --  Start's plan: the root's source (HP_ROOT_CLK_SRC_SEL), the CPLL's
   --  dividers on the analog bus when the root is the CPLL (registers 2
   --  and 3), the core's and the memory's divisors (ROOT_CLK_CTRL0 and
   --  CTRL1); 0 when the root is another source or a divider is not read
   function Mem_MHz return Natural;

end ESP32P4_CPU_Clock;
