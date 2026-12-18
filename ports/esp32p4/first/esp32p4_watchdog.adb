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

   procedure Arm (Ms : Positive) is
      Count : constant Unsigned_32 :=
        Hold (Positive'Min (Ms, Max_Ms), Slow_Hz);
   begin
      Protect := Key;
      Config0 := Stopped (Config0);
      Config1 := Stage_0_Hold;
      Config2 := Count;
      Feed_Reg := Feed_Word;
      Config0 := Armed (Config0);
      Protect := 0;
   end Arm;

   procedure Feed is
   begin
      Protect := Key;
      Feed_Reg := Feed_Word;
      Protect := 0;
   end Feed;

   function Config return Unsigned_32 is (Config0);

   function Stage_1 return Unsigned_32 is (Config2);

end ESP32P4_Watchdog;
