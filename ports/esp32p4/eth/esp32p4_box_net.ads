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

--  The one place of the board's addresses on the bench's segment, for the
--  echo program and the DMI's box (ports/esp32p4/eth, ports/esp32p4/link):
--  those of the ESP Emulator's user network (run.sh echo, run.sh link),
--  kept for a cable to a PC whose interface its user set to 10.0.2.1
--  (tools/udp_echo.py's cable form). The box 02:00:00:00:00:02, 10.0.2.2
--  port 5000; its one partner, the on-board (the echo's peer), 10.0.2.1
--  port 5001, its MAC asked by ARP. On a train they are the
--  installation's (static MAC addresses, the user's decision of
--  2026-12-11), not read from anywhere yet.

with ESP32P4_EMAC;
with ESP32P4_Emu_Net;
with Net_Box;
with Net_Wire;

package ESP32P4_Box_Net is

   Box_MAC      : constant ESP32P4_EMAC.MAC_T := (16#02#, 0, 0, 0, 0, 16#02#);
   Box_IP       : constant := 16#0A00_0202#;
   Box_Port     : constant := 5000;
   Partner_IP   : constant := 16#0A00_0201#;
   Partner_Port : constant := 5001;

   --  The partner's address by its bytes, as ESP32P4_Emu_Net reads a frame
   Partner_Bytes : constant ESP32P4_Emu_Net.IPv4_Bytes := (10, 0, 2, 1);

   --  Net_Box's configuration of the box with its one partner
   Config : constant Net_Box.Config_T :=
     (MAC      => (16#02#, 0, 0, 0, 0, 16#02#),
      IP       => Box_IP,
      Port     => Box_Port,
      Partners => (1 => (IP => Partner_IP, Port => Partner_Port,
                         Static => False, MAC => Net_Wire.Zero_MAC),
                   others => <>),
      Count    => 1,
      others   => <>);

end ESP32P4_Box_Net;
