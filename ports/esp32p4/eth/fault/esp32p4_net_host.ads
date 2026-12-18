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

--  The network of ESP32P4_HOST "fault" (run.sh link's red case of the
--  clock, ports/esp32p4/clock/fault): the emulator's, with its
--  adaptations, as ports/esp32p4/eth/emulator.

package ESP32P4_Net_Host is

   Name : constant String := "fault";

   Emulated_Network : constant Boolean := True;

end ESP32P4_Net_Host;
