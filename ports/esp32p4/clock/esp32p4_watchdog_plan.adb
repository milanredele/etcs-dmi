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

package body ESP32P4_Watchdog_Plan is

   function Hold (Ms : Positive; Hz : Positive) return Unsigned_32 is
     (Unsigned_32 ((Unsigned_64 (Ms) * Unsigned_64 (Hz) + 999) / 1_000));

   function Time_Ms (Hold : Unsigned_32; Hz : Positive) return Unsigned_64 is
     (Unsigned_64 (Hold) * 1_000 / Unsigned_64 (Hz));

   --  The four stages' actions, bits 30:19
   Stages : constant Unsigned_32 := 2**31 - 2**19;

   function Armed
     (Old : Unsigned_32; Stage_1 : Unsigned_32 := System_Reset)
      return Unsigned_32 is
     ((Old and not (Stages or Flashboot)) or Enable
      or Shift_Left (No_Action, Stage_0_Low)
      or Shift_Left (Stage_1, Stage_1_Low)
      or Shift_Left (No_Action, Stage_2_Low)
      or Shift_Left (No_Action, Stage_3_Low));

   function Stopped (Old : Unsigned_32) return Unsigned_32 is
     (Old and not (Enable or Flashboot));

end ESP32P4_Watchdog_Plan;
