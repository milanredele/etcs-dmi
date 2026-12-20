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

with System;
with ESP32P4_Watchdog_Plan; use ESP32P4_Watchdog_Plan;
with Interfaces;            use Interfaces;

package body ESP32P4_Watchdog is

   --  [TRM] 19.5, p. 1559: the RWDT's registers from its base
   Base : constant := 16#5011_6000#;

   Config0 : Unsigned_32
     with Import, Volatile, Address => System'To_Address (Base + 16#00#);
   Config1 : Unsigned_32  -- RTC_WDT_STG0_HOLD
     with Import, Volatile, Address => System'To_Address (Base + 16#04#);
   Config2 : Unsigned_32  -- RTC_WDT_STG1_HOLD
     with Import, Volatile, Address => System'To_Address (Base + 16#08#);
   Feed_Reg : Unsigned_32
     with Import, Volatile, Address => System'To_Address (Base + 16#14#);
   Protect : Unsigned_32
     with Import, Volatile, Address => System'To_Address (Base + 16#18#);
   Int_Raw : Unsigned_32
     with Import, Volatile, Address => System'To_Address (Base + 16#24#);
   Int_Clr : Unsigned_32
     with Import, Volatile, Address => System'To_Address (Base + 16#30#);

   --  SYSTIMER (0x500E_2000): UNIT0_OP + 0x4 (bit 30 the update written,
   --  bit 29 the value valid), UNIT0_VALUE_HI + 0x40, _LO + 0x44
   Timer_Base : constant := 16#500E_2000#;
   Timer_Op : Unsigned_32
     with Import, Volatile, Address => System'To_Address (Timer_Base + 16#04#);
   Timer_Hi : Unsigned_32
     with Import, Volatile, Address => System'To_Address (Timer_Base + 16#40#);
   Timer_Lo : Unsigned_32
     with Import, Volatile, Address => System'To_Address (Timer_Base + 16#44#);

   Last_Arm     : Unsigned_64 := 0;
   Between      : Unsigned_64 := 0;
   Armed_Before : Boolean := False;

   function Ticks return Unsigned_64 is
   begin
      Timer_Op := 2**30;
      for I in 1 .. 1_000 loop
         if (Timer_Op and 2**29) /= 0 then
            return Shift_Left (Unsigned_64 (Timer_Hi and 16#000F_FFFF#), 32)
              or Unsigned_64 (Timer_Lo);
         end if;
      end loop;
      return 0;
   end Ticks;

   procedure Note_Arm is
      Now : constant Unsigned_64 := Ticks;
   begin
      Between := (if Armed_Before and then Now >= Last_Arm
                  then Now - Last_Arm else 0);
      Last_Arm := Now;
      Armed_Before := True;
   end Note_Arm;

   procedure Arm_Order
     (Ms          : Positive;
      Stage_1     : Unsigned_32;
      Fed_Stopped : Boolean)
   is
      Count : constant Unsigned_32 :=
        Hold (Positive'Min (Ms, Max_Ms), Slow_Hz);
   begin
      Note_Arm;
      Protect := Key;
      Config0 := Stopped (Config0);
      Config1 := Stage_0_Hold;
      Config2 := Count;
      if Fed_Stopped then
         Feed_Reg := Feed_Word;
      end if;
      Config0 := Armed (Config0, Stage_1);
      if not Fed_Stopped then
         Feed_Reg := Feed_Word;
      end if;
      Protect := 0;
   end Arm_Order;

   --  The feed after the enable: written between the stop and the enable
   --  the chip drops it in most re-arms of a running RWDT (2026-12-20, the
   --  watchdog probe: lost 33 of 40, the count running on from the arm
   --  before; after the enable taken 40 of 40), and the stage then ends at
   --  the new time counted from the earlier arm (ports/esp32p4/README.md,
   --  "The watchdog")
   procedure Arm (Ms : Positive) is
   begin
      Arm_Order (Ms, System_Reset, Fed_Stopped => False);
   end Arm;

   procedure Arm_Test
     (Ms          : Positive;
      Stage_1     : Unsigned_32;
      Fed_Stopped : Boolean) is
   begin
      Arm_Order (Ms, Unsigned_32'Min (Stage_1, System_Reset), Fed_Stopped);
   end Arm_Test;

   procedure Stop is
   begin
      Protect := Key;
      Config0 := Stopped (Config0);
      Protect := 0;
   end Stop;

   function Interrupted return Boolean is ((Int_Raw and RWDT_Int) /= 0);

   procedure Clear_Interrupt is
   begin
      Protect := Key;
      Int_Clr := RWDT_Int;
      Protect := 0;
   end Clear_Interrupt;

   function Between_Arms return Unsigned_64 is (Between);

   procedure Feed is
   begin
      Protect := Key;
      Feed_Reg := Feed_Word;
      Protect := 0;
   end Feed;

   function Config return Unsigned_32 is (Config0);

   function Stage_1 return Unsigned_32 is (Config2);

end ESP32P4_Watchdog;
