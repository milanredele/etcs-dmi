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

package body ESP32P4_Brownout is

   function Judge (FIB, Mode_1 : Unsigned_32) return Verdict_T is
     (if FIB = Armed_FIB and then Mode_1 = Armed_Mode_1 then Already_Armed
      elsif (FIB = ROM_FIB or else FIB = Armed_FIB)
        and then Mode_1 = ROM_Mode_1
      then Ready
      else Refused);

   function Plan (FIB, Mode_1 : Unsigned_32) return Steps_T is
      Second : constant Step_T :=
        (Address => Mode_1_Address, Before => Mode_1, Value => Armed_Mode_1);
   begin
      if FIB = ROM_FIB then
         return (Count => 2,
                 List  => ((Address => FIB_Enable_Address,
                            Before  => FIB,
                            Value   => Armed_FIB),
                           Second));
      else
         return (Count => 1, List => (Second, (others => <>)));
      end if;
   end Plan;

end ESP32P4_Brownout;
