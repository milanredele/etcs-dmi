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

--  The probe of the ESP32-P4's clocks (ports/esp32p4/build.sh clock, run
--  on the board by ports/esp32p4/board.sh): the clock tree's registers as
--  the ROM leaves them, then five seconds of the system timer's unit 0
--  against the core's cycle counter (a line a second by the timer: the
--  ticks and the cycles between two latched reads and the cycles per
--  millisecond they give if the timer runs at 16 MHz), then the cores
--  switched to the CPLL by ESP32P4_CPU_Clock, its line, the registers
--  again and five seconds more. The time base is the crystal: the system
--  timer counts its 40 MHz over 2.5 (TRM 17.4), and UART0's divisor of
--  347 + 3/16 gives 115 200 bit/s from 40 MHz, which the PC reads; the
--  host's milliseconds of each line (uart_capture.py --times) are a
--  second, independent measure of the five seconds.

with ESP32P4_Board;     use ESP32P4_Board;
with ESP32P4_Clock;
with ESP32P4_Clock_Plan;
with ESP32P4_CPU_Clock;
with Mem_C;
pragma Unreferenced (Mem_C);  --  memcpy and memset, ahead of the runtime's
with Interfaces;        use Interfaces;
with System.Machine_Code;
with System.Storage_Elements;

procedure Clock_Main is

   function Reg (Address : Unsigned_32) return Unsigned_32 is
      R : Unsigned_32
        with Import, Volatile,
             Address => System.Storage_Elements.To_Address
                          (System.Storage_Elements.Integer_Address (Address));
   begin
      return R;
   end Reg;

   procedure Set (Address : Unsigned_32; Value : Unsigned_32) is
      R : Unsigned_32
        with Import, Volatile,
             Address => System.Storage_Elements.To_Address
                          (System.Storage_Elements.Integer_Address (Address));
   begin
      R := Value;
   end Set;

   function Cycles return Unsigned_64 is
      L, H, Again : Unsigned_32;
   begin
      loop
         System.Machine_Code.Asm
           ("csrr %0, mcycleh", Outputs => Unsigned_32'Asm_Output ("=r", H),
            Volatile => True);
         System.Machine_Code.Asm
           ("csrr %0, mcycle", Outputs => Unsigned_32'Asm_Output ("=r", L),
            Volatile => True);
         System.Machine_Code.Asm
           ("csrr %0, mcycleh",
            Outputs => Unsigned_32'Asm_Output ("=r", Again),
            Volatile => True);
         exit when Again = H;
      end loop;
      return Shift_Left (Unsigned_64 (H), 32) or Unsigned_64 (L);
   end Cycles;

   --  The system timer's unit 0 latched (ESP32P4_Clock's registers), and
   --  the cycle counter read right after the latch
   procedure Latch (Ticks, At_Cycle : out Unsigned_64) is
   begin
      Set (16#500E_2004#, 2**30);
      Ticks := 0;
      for I in 1 .. 1_000 loop
         if (Reg (16#500E_2004#) and 2**29) /= 0 then
            Ticks := Shift_Left (Unsigned_64 (Reg (16#500E_2040#)
                                              and 16#000F_FFFF#), 32)
              or Unsigned_64 (Reg (16#500E_2044#));
            exit;
         end if;
      end loop;
      At_Cycle := Cycles;
   end Latch;

   procedure Show (Name : String; Address : Unsigned_32) is
   begin
      Put_Line ("clock: " & Name & " " & Hex (Reg (Address)));
   end Show;

   procedure Show_Tree is
      V  : Unsigned_8;
      OK : Boolean;
   begin
      Show ("root clk ctrl0", 16#500E_6004#);
      Show ("root clk ctrl1", 16#500E_6008#);
      Show ("root clk ctrl2", 16#500E_600C#);
      Show ("root clk ctrl3", 16#500E_6010#);
      Show ("peri clk ctrl00 (flash)", 16#500E_6030#);
      Show ("peri clk ctrl21 (systimer?)", 16#500E_6084#);
      Show ("ana pll ctrl0", 16#500E_60BC#);
      Show ("lp hp clk ctrl", 16#5011_1040#);
      Show ("lpperi clk en", 16#5012_0000#);
      Show ("ana i2c conf2", 16#5012_4020#);
      Show ("ana i2c date", 16#5012_4038#);
      Show ("systimer conf", 16#500E_2000#);
      Show ("uart0 clkdiv", 16#500C_A014#);
      for R in Unsigned_8 range 0 .. 10 loop
         ESP32P4_CPU_Clock.Analog_Read (R, V, OK);
         Put_Line ("clock: cpll reg " & Image (Unsigned_64 (R)) & " "
                   & Hex (Unsigned_32 (V))
                   & (if OK then "" else " (bus busy)"));
      end loop;
   end Show_Tree;

   --  Count lines Step seconds apart by the system timer, each with the
   --  ticks and cycles since the first latch
   procedure Measure (Phase : String; Count, Step : Positive) is
      T0, C0, T1, C1, T, C : Unsigned_64;
      S : Unsigned_64;
   begin
      Latch (T0, C0);
      for Line in 1 .. Count loop
         S := Unsigned_64 (Line * Step);
         loop
            Latch (T1, C1);
            exit when T1 - T0 >= 16_000_000 * S
              or else C1 - C0 >= 800_000_000 * S;
         end loop;
         T := T1 - T0;
         C := C1 - C0;
         Put_Line ("clock: " & Phase & " second " & Image (S)
                   & ": systimer " & Image (T) & " ticks, mcycle "
                   & Image (C) & " cycles, "
                   & Image ((if T = 0 then 0 else C * 16_000 / T))
                   & " cycles per ms at 16 MHz, "
                   & Image ((if T = 0 then 0 else C * 16_000_000 / T))
                   & " per s");
      end loop;
   end Measure;

   --  The box's clock: a line at each of its first five seconds
   procedure Box_Seconds is
      Ms : Unsigned_64;
   begin
      ESP32P4_Clock.Start;
      Put_Line ("clock: the box's clock from " & ESP32P4_Clock.Source
                & ", " & Image (ESP32P4_Clock.Cycles_Per_Ms)
                & " cycles a ms measured at its start");
      for Second in Unsigned_64 range 1 .. 5 loop
         loop
            Ms := ESP32P4_Clock.Milliseconds;
            exit when Ms >= 1_000 * Second;
         end loop;
         Put_Line ("clock: the box's " & Image (Ms) & " ms, fault "
                   & ESP32P4_Clock.Fault_Text);
      end loop;
   end Box_Seconds;

begin
   Stop_Boot_Watchdogs;
   Put_Line ("clock: the probe, the clock tree as the ROM leaves it");
   Show_Tree;
   Measure ("before", 5, 1);
   Put_Line ("clock: to the CPLL at "
             & Image (Unsigned_64 (ESP32P4_Clock_Plan.Target_CPU_MHz))
             & " MHz");
   ESP32P4_CPU_Clock.Start;
   Put_Line (ESP32P4_CPU_Clock.Report);
   Show_Tree;
   Measure ("after", 5, 1);
   Box_Seconds;
   Measure ("minute", 6, 10);
   Put_Line ("clock: done");
   Idle;
end Clock_Main;
