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

--  The count is the system timer's unit 0 (SYSTIMER, its counter clocked
--  from the 40 MHz crystal through a fixed divider of 2.5: 16 MHz, TRM
--  17.4, not from the cores' clock, so it is time whatever clock the
--  cores run on). Its registers by ESP-IDF's sources (Apache-2.0, read as
--  documentation, nothing carried over but the numbers):
--  components/soc/esp32p4/register/hw_ver3/soc/reg_base.h,
--  DR_REG_SYSTIMER_BASE = DR_REG_HPPERIPH1_BASE (0x500C_0000) + 0x22000;
--  .../soc/systimer_reg.h, SYSTIMER_CONF_REG + 0x0 (SYSTIMER_CLK_EN bit
--  31, SYSTIMER_TIMER_UNIT0_WORK_EN bit 30), SYSTIMER_UNIT0_OP_REG + 0x4
--  (SYSTIMER_TIMER_UNIT0_UPDATE bit 30 written, then
--  SYSTIMER_TIMER_UNIT0_VALUE_VALID bit 29 read), SYSTIMER_UNIT0_VALUE_HI
--  _REG + 0x40 and _LO_REG + 0x44. On the board (2026-12-18) it counted
--  16 000 000 ticks a second of the host's, against 40 000 000 cycles of
--  the core on the crystal and 320 000 000 on the CPLL. The core's rate
--  is measured against it at Start, not assumed; the cross-check's
--  tolerance is the machine's (ESP32P4_Clock_Host, by ESP32P4_HOST).

with System;
with System.Machine_Code;
with System.Storage_Elements; use System.Storage_Elements;
with ESP32P4_Board;
with ESP32P4_Clock_Check;     use ESP32P4_Clock_Check;
with ESP32P4_Clock_Host;
with ESP32P4_CPU_Clock;

package body ESP32P4_Clock is

   Base : constant := 16#500E_2000#;

   Conf : Unsigned_32
     with Volatile, Import, Address => To_Address (Base + 16#00#);
   Op   : Unsigned_32
     with Volatile, Import, Address => To_Address (Base + 16#04#);
   Hi   : Unsigned_32
     with Volatile, Import, Address => To_Address (Base + 16#40#);
   Lo   : Unsigned_32
     with Volatile, Import, Address => To_Address (Base + 16#44#);

   Clk_En    : constant Unsigned_32 := 2**31;
   Work_En   : constant Unsigned_32 := 2**30;
   Update    : constant Unsigned_32 := 2**30;
   Valid     : constant Unsigned_32 := 2**29;

   --  The stretch over which the core's rate is measured at Start
   Rate_Ms : constant := 20;

   --  The turns of Start's wait before both counters are taken as
   --  standing: a turn reads both (the timer's latch polled up to 1000
   --  times), so at most a few seconds; the stretch of 20 ms ends far
   --  sooner on a counter that moves
   Wait_Turns : constant := 4_000_000;

   --  Where the program runs, read at Start: CACHE_L2_CACHE_CACHESIZE_
   --  CONF_REG (0x3FF1_0278, DR_REG_CACHE_BASE 0x3FF1_0000 of [IDF]
   --  reg_base.h; not in [TRM]) reads 0x0004_447F under the ESP Emulator,
   --  which models no cache register (every cache register reads so), and
   --  0x200 on the chip (2026-12-18, the probe). decision: the board's
   --  check wherever this word is not the emulator's, whatever the build
   --  (ESP32P4_HOST): a build of the emulator's flashed on the chip judges
   --  as the board's; the emulator's word on a chip would only keep the
   --  emulator's check, as before
   L2_Cache_Size : Unsigned_32
     with Volatile, Import, Address => To_Address (16#3FF1_0278#);
   Emulator_Word : constant Unsigned_32 := 16#0004_447F#;

   On_Chip   : Boolean := False;
   Tolerance : Natural := Standing_Only;

   Use_Timer : Boolean := False;
   Origin    : Unsigned_64 := 0;
   Rate      : Unsigned_64 := 1;

   Last_Raw  : Unsigned_64 := 0;
   Count     : Unsigned_64 := 0;
   Read_Once : Boolean := False;

   --  The count's continuation on the cycle counter after a fault
   Last_Ms     : Unsigned_64 := 0;
   Base_Cycles : Unsigned_64 := 0;

   Window      : Window_T;
   Found       : Verdict_T := Agree;
   Judged_T    : Unsigned_64 := 0;
   Judged_C    : Unsigned_64 := 0;

   --  The ticks counted since the first read: each latched read adds its
   --  difference to the one before; when the value is not latched within
   --  a bounded wait the count stays as it was (a standing timer, found
   --  by the cross-check)
   function Timer return Unsigned_64 is
      V : Unsigned_64;
   begin
      Op := Update;
      for I in 1 .. 1_000 loop
         if (Op and Valid) /= 0 then
            V := Shift_Left (Unsigned_64 (Hi and 16#000F_FFFF#), 32)
              or Unsigned_64 (Lo);
            if Read_Once then
               Count := Count + Ticks_Between (Last_Raw, V);
            end if;
            Last_Raw := V;
            Read_Once := True;
            exit;
         end if;
      end loop;
      return Count;
   end Timer;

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

   --  The fault latched: the count goes on by the cycles from now
   procedure Take_Fault (V : Verdict_T; C : Unsigned_64) is
   begin
      Found := V;
      Use_Timer := False;
      Base_Cycles := C;
   end Take_Fault;

   procedure Start is
      Set_Rate : constant Unsigned_64 :=
        Unsigned_64 (ESP32P4_CPU_Clock.CPU_MHz) * 1_000;
      T0, C0, T, C : Unsigned_64;
      V            : Verdict_T;
   begin
      Conf := Conf or Clk_En or Work_En;
      Found := Agree;
      Window := (others => <>);
      Last_Ms := 0;
      On_Chip := L2_Cache_Size /= Emulator_Word;
      Tolerance := (if On_Chip then Board_Tolerance_Percent
                    else ESP32P4_Clock_Host.Tolerance_Percent);
      T0 := Timer;
      C0 := Cycles;
      --  a bounded wait: four times the stretch at the rate set, and a
      --  count of turns for both counters standing
      for Turn in 1 .. Wait_Turns loop
         T := Timer;
         C := Cycles;
         exit when T - T0 >= Rate_Ms * Ticks_Per_Ms
           or else C - C0 >= 4 * Rate_Ms * Set_Rate;
      end loop;
      if T = T0 and then C = C0 then
         --  neither counter moved: the box has no time at all, a fault
         --  that knows itself (the user's decision of 2026-12-18: a
         --  restart on every halt of the box)
         ESP32P4_Board.Put_Line
           ("clock: neither the system timer nor the core's cycles move");
         ESP32P4_Board.Put_Line ("clock: restart");
         ESP32P4_Board.Restart;
      end if;
      Origin := T;
      if T - T0 >= Rate_Ms * Ticks_Per_Ms then
         Rate := Unsigned_64'Max
           (ESP32P4_Clock_Check.Rate (T - T0, C - C0)
            * ESP32P4_Clock_Host.Rate_Percent / 100, 1);
         Use_Timer := True;
         --  the rate measured against the rate set, on the chip only
         --  (under the emulator the cycles count instructions)
         V := Judge_Rate (Unsigned_64'Min (Rate, 2**40 - 1),
                          Unsigned_64'Min (Set_Rate, 2**40 - 1),
                          (if On_Chip then Tolerance else Standing_Only));
         if V /= Agree then
            Judged_T := T - T0;
            Judged_C := C - C0;
            Rate := Unsigned_64'Max (Set_Rate, 1);
            Take_Fault (V, C);
         end if;
      else
         Rate := Unsigned_64'Max (Set_Rate, 1);
         Judged_T := T - T0;
         Judged_C := C - C0;
         Take_Fault (Standing, C);
      end if;
   end Start;

   function Milliseconds return Unsigned_64 is
      T, C : Unsigned_64;
      V    : Verdict_T;
   begin
      if Use_Timer then
         T := Timer;
         C := Cycles;
         Judged_T := T - Window.Ticks;
         Judged_C := C - Window.Cycles;
         Step (Window, T, C, Unsigned_64'Min (Rate, 2**32 - 1),
               Tolerance, V);
         if V = Agree then
            Last_Ms := Unsigned_64'Max (Last_Ms, (T - Origin) / Ticks_Per_Ms);
         else
            Take_Fault (V, C);
         end if;
      else
         C := Cycles;
         Last_Ms := Last_Ms + (C - Base_Cycles) / Rate;
         Base_Cycles := C - (C - Base_Cycles) mod Rate;
      end if;
      return Last_Ms;
   end Milliseconds;

   function Source return String is
     (if Use_Timer then "systimer" else "mcycle");

   function Core_Cycles return Unsigned_64 is (Cycles);

   function Cycles_Per_Ms return Unsigned_64 is (Rate);

   function Fault return Boolean is (Found /= Agree);

   function Fault_Text return String is
     ((case Found is
         when Agree    => "none",
         when Standing => "standing",
         when Slow     => "slow",
         when Fast     => "fast")
      & ", systimer " & ESP32P4_Board.Image (Judged_T) & " ticks, mcycle "
      & ESP32P4_Board.Image (Judged_C) & " cycles at "
      & ESP32P4_Board.Image (Rate) & " a ms, the host "
      & ESP32P4_Clock_Host.Name & ", judged as "
      & Judged_As);

   function Judged_As return String is
     ((if On_Chip then "the chip" else "the emulator") & " within "
      & ESP32P4_Board.Image (Unsigned_64 (Tolerance)) & " %");

end ESP32P4_Clock;
