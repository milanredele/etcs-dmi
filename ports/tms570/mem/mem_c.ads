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

--  memcpy and memset of the on-board's target in assembly
--  (tms570_mem.S, in this directory): this unit has nothing of its own;
--  it stands for the Ada unit of the same name (ports/mem/mem_c.ads)
--  when a project takes this directory in place of ports/mem, so that a
--  program withs Mem_C whichever of the two it links.
package Mem_C is
   pragma Pure;
end Mem_C;
