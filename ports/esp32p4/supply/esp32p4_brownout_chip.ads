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

--  The brown-out detector's mode-1 reset armed on the chip, at every
--  board program's start after the supply's switch (ESP32P4_Start): the
--  two words of LP_ANA read, ESP32P4_Brownout's judgement, and, when it is
--  Ready, its steps written in order, each after its register was read
--  back equal to the word the plan expects before it, and read back after
--  it (else the run stops there and writes nothing more). The words it
--  can write are the plan's, the user's approval of 2026-12-20: no other
--  register of LP_ANA. Armed already is left as it is. The reset itself
--  is not exercised on the bench (nobody lowers the supply): the arming
--  is read back, not shown to act.

with Interfaces;

package ESP32P4_Brownout_Chip is

   type Outcome_T is (Armed, Already_Armed, Refused, Stopped, Not_Run);

   procedure Arm (Outcome : out Outcome_T);

   --  The two words as read before any write (0 before Arm)
   function FIB_Read return Interfaces.Unsigned_32;
   function Mode_1_Read return Interfaces.Unsigned_32;

end ESP32P4_Brownout_Chip;
