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

--  Where the programs that render without a link (ports/esp32p4/dmi and
--  ports/esp32p4/picture) empty DMI_Core's outbox: in the .bss, not on
--  their 32 KB stack

with Ada.Streams;
with DMI_Core;

package ESP32P4_DMI_Outbox is

   Buffer : Ada.Streams.Stream_Element_Array (1 .. DMI_Core.Outbox_Size);

end ESP32P4_DMI_Outbox;
