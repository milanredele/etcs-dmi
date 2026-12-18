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

--  What the network of the machine the box runs on asks of the echo
--  program and the DMI's box: here the chip on a real segment
--  (ESP32P4_HOST "board", what board.sh is given; the emulator's twin is
--  ports/esp32p4/eth/emulator): none of the emulator's adaptations, the
--  segment's rules as Net_Box keeps them (a UDP checksum of 0 refused,
--  the partner's port as configured, the partner's MAC by ARP when the
--  box first sends to it).

package ESP32P4_Net_Host is

   Name : constant String := "board";

   Emulated_Network : constant Boolean := False;

end ESP32P4_Net_Host;
