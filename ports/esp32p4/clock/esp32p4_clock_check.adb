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

package body ESP32P4_Clock_Check is

   function Judge
     (Ticks, Cycles, Cycles_Per_Ms : Unsigned_64;
      Tolerance_Percent            : Natural) return Verdict_T
   is
      --  the ticks the cycles give at the rate, times 100
      Expected : constant Unsigned_64 :=
        Cycles * Ticks_Per_Ms * 100 / Cycles_Per_Ms;
      Tol      : constant Unsigned_64 := Unsigned_64 (Tolerance_Percent);
      Seen     : constant Unsigned_64 := Unsigned_64'Min (Ticks, 2**40);
   begin
      if Ticks = 0 then
         return (if Cycles = 0 then Agree else Standing);
      elsif Tolerance_Percent = Standing_Only then
         return Agree;
      elsif Seen * 100 * 100 < Expected * (100 - Tol) then
         return Slow;
      elsif Seen * 100 * 100 > Expected * (100 + Tol) then
         return Fast;
      else
         return Agree;
      end if;
   end Judge;

   function Judge_Rate
     (Measured, Set       : Unsigned_64;
      Tolerance_Percent   : Natural) return Verdict_T
   is
      Tol : constant Unsigned_64 := Unsigned_64 (Tolerance_Percent);
   begin
      if Tolerance_Percent = Standing_Only then
         return Agree;
      elsif Measured * 100 > Set * (100 + Tol) then
         return Slow;
      elsif Measured * 100 < Set * (100 - Tol) then
         return Fast;
      else
         return Agree;
      end if;
   end Judge_Rate;

   procedure Step
     (W                : in out Window_T;
      Ticks, Cycles     : Unsigned_64;
      Cycles_Per_Ms     : Unsigned_64;
      Tolerance_Percent : Natural;
      Verdict           : out Verdict_T)
   is
      Dt : constant Unsigned_64 := Ticks - W.Ticks;
      Dc : constant Unsigned_64 := Cycles - W.Cycles;
   begin
      Verdict := Agree;
      if not W.Started then
         W := (Ticks => Ticks, Cycles => Cycles, Started => True);
      elsif Dc >= Window_Ms * Cycles_Per_Ms
        or else Dt >= Window_Ms * Ticks_Per_Ms
      then
         Verdict := Judge (Unsigned_64'Min (Dt, 2**40),
                           Unsigned_64'Min (Dc, 2**40 - 1),
                           Cycles_Per_Ms, Tolerance_Percent);
         W := (Ticks => Ticks, Cycles => Cycles, Started => True);
      end if;
   end Step;

end ESP32P4_Clock_Check;
