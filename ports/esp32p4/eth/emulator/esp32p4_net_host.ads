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
--  program and the DMI's box: here Espressif's ESP Emulator (ESP32P4_HOST
--  "emulator", the projects' default and run.sh's; the chip's twin is
--  ports/esp32p4/eth/board). Its user network deviates from the
--  segment's rules (ESP32P4_Emu_Net): its UDP checksum is 0 (written in
--  by the box), its NAT gives the host's datagrams a source port of its
--  own (learnt from the first datagram refused for its port), and it
--  learns the box's MAC only from a frame the box sends (a first
--  datagram at the start).

package ESP32P4_Net_Host is

   Name : constant String := "emulator";

   Emulated_Network : constant Boolean := True;

end ESP32P4_Net_Host;
