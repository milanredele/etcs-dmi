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

--  The start of every program on the DMI's board, its steps in one place
--  so that no program leaves one out, each main's first call: the boot's
--  watchdogs stopped (ESP32P4_Board.Stop_Boot_Watchdogs: the ROM's reset
--  570 ms after the entry otherwise), the box's RTC watchdog armed when
--  the program asks for it, the supply switched from the HP system
--  regulator the ROM leaves to the board's DCDC (ESP32P4_Supply_Chip.
--  Switch: the words the user approved, nothing else written), its
--  outcome kept for the program's first line (Report), then the cores
--  on the CPLL (ESP32P4_CPU_Clock.Start), unless the program keeps the
--  crystal. decision (the user's, 2026-12-20): every board program
--  switches; a switch that reports neither Switched nor Already_Switched
--  (the registers not as approved: refused or stopped, nothing more
--  written; the emulator, which does not model the PMU) leaves the
--  supply as it is, and the clocks are then at most those run on the
--  ROM's supply (ESP32P4_Clock_Plan.Unswitched_Max_CPU_MHz and
--  Unswitched_Max_Mem_MHz, 320 / 80 MHz), never the higher rates: the
--  line says so.

with ESP32P4_Clock_Plan;
with ESP32P4_Supply_Chip;

package ESP32P4_Start is

   --  The program's start, as above; Arm_Ms the box's RTC watchdog armed
   --  before the switch (0: not armed); Clock False keeps the cores on
   --  the crystal (a probe of the RAM as the ROM leaves the clocks)
   procedure Start
     (Rate_MHz : Natural := ESP32P4_Clock_Plan.Target_CPU_MHz;
      Mem_MHz  : Natural := ESP32P4_Clock_Plan.Box_Max_Mem_MHz;
      Arm_Ms   : Natural := 0;
      Clock    : Boolean := True);

   --  A test's control only: the same start without the supply's switch,
   --  the rates as asked on the ROM's supply (the dependence on the
   --  switch kept visible); never called by a program's default
   procedure Start_Unswitched
     (Rate_MHz : Natural;
      Mem_MHz  : Natural;
      Arm_Ms   : Natural := 0);

   --  The switch's outcome (Stopped until Start ran it)
   function Supply return ESP32P4_Supply_Chip.Outcome_T;

   --  Whether the supply is on the DCDC: Switched or Already_Switched
   function Switched return Boolean;

   --  One line on UART0: the supply's outcome, then the clock's report
   --  (ESP32P4_CPU_Clock.Report)
   procedure Put_Report;

end ESP32P4_Start;
