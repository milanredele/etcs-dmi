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

--  The two deviations of the ESP Emulator's user network from the
--  segment Net_Box is made for (decision of the user, 2026-12-14:
--  Net_Box stays strict, the emulator's programs adapt), for the board's
--  programs that run under
--  it (the echo, the DMI's link): its UDP datagrams over IPv4 carry the
--  checksum 0 ("none", which RFC 768 allows and Net_Box refuses), and its
--  NAT gives the host's datagrams a source port of its own, not the host
--  socket's. A frame is as Net_Ethernet.Frame_T holds it (1-based, N
--  bytes long); every bound is checked, nothing raises.

with Interfaces;   use Interfaces;
with Net_Ethernet;

package ESP32P4_Emu_Net is

   --  Write the UDP checksum into a frame of N bytes that is UDP over
   --  IPv4 with the checksum 0; any other frame is left as it is. Filled
   --  counts the frames written.
   procedure Fill_UDP_Checksum (F      : in out Net_Ethernet.Frame_T;
                                N      : Natural;
                                Filled : in out Unsigned_32);

   type IPv4_Bytes is array (1 .. 4) of Unsigned_8;

   --  The source port of a frame of N bytes that is UDP over IPv4 from
   --  the address From (Found), else Found False
   procedure Source_Port (F     : Net_Ethernet.Frame_T;
                          N     : Natural;
                          From  : IPv4_Bytes;
                          Port  : out Unsigned_16;
                          Found : out Boolean);

end ESP32P4_Emu_Net;
