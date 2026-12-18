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

--  The guard below the board programs' stack: sixteen words between the
--  .bss and the stack's bottom (__stack_guard of ports/esp32p4/dmi/
--  memory.ld), written with a pattern at the start and compared by the
--  program's loop. A stack that grows past its 32 KB writes the guard
--  before it writes the .bss, unless a frame skips the 64 B without
--  writing into them: the guard catches an overflow it sees, the bound
--  of ports/dmi/stack.sh is the argument that none comes. Entry points:
--  Arm once at the start, then Check where the program loops or ends.
--  A guard found overwritten is reported on UART0 and the chip restarted
--  (ESP32P4_Board.Restart; the user's decision of 2026-12-18: a frozen
--  picture misleads the driver, a restart is seen: no mode, then the
--  failure picture after 1000 ms until the on-board's next frame).

package ESP32P4_Stack_Guard is

   --  The pattern into every word of the guard
   procedure Arm;

   --  True when every word of the guard still holds the pattern
   function Intact return Boolean;

   --  Nothing while the guard is intact; else a line on UART0 naming the
   --  first word found overwritten, then the chip's restart
   procedure Check;

   --  The guard's first word overwritten (a test's variant of the dmi
   --  program, ESP32P4_Test_Variant.Overwrite_Guard)
   procedure Overwrite_For_Test;

end ESP32P4_Stack_Guard;
