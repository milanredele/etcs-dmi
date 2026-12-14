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
--  from the 40 MHz crystal through a fixed divider of 2.5: 16 MHz, not
--  from the cores' clock, so it is time whatever clock the ROM leaves to
--  the cores). Its registers by ESP-IDF's sources (Apache-2.0, read as
--  documentation, nothing carried over but the numbers):
--  components/soc/esp32p4/register/hw_ver3/soc/reg_base.h,
--  DR_REG_SYSTIMER_BASE = DR_REG_HPPERIPH1_BASE (0x500C_0000) + 0x22000;
--  .../soc/systimer_reg.h, SYSTIMER_CONF_REG + 0x0 (SYSTIMER_CLK_EN bit
--  31, SYSTIMER_TIMER_UNIT0_WORK_EN bit 30), SYSTIMER_UNIT0_OP_REG + 0x4
--  (SYSTIMER_TIMER_UNIT0_UPDATE bit 30 written, then
--  SYSTIMER_TIMER_UNIT0_VALUE_VALID bit 29 read), SYSTIMER_UNIT0_VALUE_HI
--  _REG + 0x40 and _LO_REG + 0x44; components/esp_hw_support/port/
--  esp32p4/systimer.c, "the resolution of the systimer is 40MHz/2.5 =
--  16MHz" (systimer_ticks_to_us: ticks / 16). Start turns the unit on
--  and takes its value; when the counter does not move within a bounded
--  wait (a model without it), the HP core's cycle counter over 400 000
--  is taken instead (400 MHz, the HP cores' clock by the datasheet; the
--  clock the ROM leaves is the board's to show) and Source says so.

with System;
with System.Machine_Code;
with System.Storage_Elements; use System.Storage_Elements;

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

   Ticks_Per_Ms  : constant := 16_000;
   Cycles_Per_Ms : constant := 400_000;

   Use_Timer : Boolean := False;
   Origin    : Unsigned_64 := 0;

   --  The unit's counter is 52 bits wide (its high register's 20 bits)
   Counter_Mask : constant Unsigned_64 := 2**52 - 1;

   Last_Raw  : Unsigned_64 := 0;
   Count     : Unsigned_64 := 0;
   Read_Once : Boolean := False;

   --  The ticks from the read Last to the read Now of the 52-bit counter:
   --  their difference modulo its width, so that a wrap is time that
   --  passed (Now below Last), not a clock that stands
   function Ticks_Between (Last, Now : Unsigned_64) return Unsigned_64 is
     ((Now - Last) and Counter_Mask);

   --  The ticks counted since the first read: each latched read adds its
   --  difference to the one before; when the value is not latched within
   --  a bounded wait the count stays as it was (a standing timer is not
   --  detected here)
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

   procedure Start is
      First : Unsigned_64;
      C     : constant Unsigned_64 := Cycles;
   begin
      Conf := Conf or Clk_En or Work_En;
      First := Timer;
      Use_Timer := False;
      --  a bounded wait, about a millisecond of the cores at 400 MHz
      while Cycles - C < Cycles_Per_Ms loop
         if Timer /= First then
            Use_Timer := True;
            exit;
         end if;
      end loop;
      Origin := (if Use_Timer then Timer else Cycles);
   end Start;

   function Milliseconds return Unsigned_64 is
     (if Use_Timer then (Timer - Origin) / Ticks_Per_Ms
      else (Cycles - Origin) / Cycles_Per_Ms);

   function Source return String is
     (if Use_Timer then "systimer" else "mcycle");

   function Core_Cycles return Unsigned_64 is (Cycles);

end ESP32P4_Clock;
