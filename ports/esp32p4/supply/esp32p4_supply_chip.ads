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

--  The supply's switch to the DCDC on the chip, a test variant only: the
--  registers read, ESP32P4_Supply's judgement, and, when it is Ready, the
--  steps of ESP32P4_Supply.Plan written in order, each after its register
--  was read back equal to what the plan expects (else the run stops there
--  and writes nothing more), each printed on UART0 before the next. The
--  words it can write are the plan's, from the state the user approved
--  (2026-12-19): no other supply word. A switched supply is left as it is.
package ESP32P4_Supply_Chip is

   type Outcome_T is (Switched, Already_Switched, Refused, Stopped);

   procedure Switch (Outcome : out Outcome_T);

end ESP32P4_Supply_Chip;
