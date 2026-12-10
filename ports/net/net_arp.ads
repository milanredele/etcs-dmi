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

--  An ARP packet for IPv4 over Ethernet (RFC 826), the payload of an
--  Ethernet frame of type 16#0806#: hardware type u16 1, protocol type
--  u16 16#0800#, hardware length u8 6, protocol length u8 4, operation
--  u16 (1 request, 2 reply), sender MAC, sender IP, target MAC, target
--  IP: 28 bytes (the frame's padding after them is ignored). A packet of
--  another hardware or protocol, another length or operation, or whose
--  sender MAC is a group address or zero is refused. Pure.
with Net_Wire; use Net_Wire;

package Net_ARP
  with SPARK_Mode => On, Pure
is

   Packet_Length : constant := 28;

   type Operation_T is (Request, Reply);

   type Packet_T is record
      Operation  : Operation_T := Request;
      Sender_MAC : MAC_T := Zero_MAC;
      Sender_IP  : IPv4_T := 0;
      Target_MAC : MAC_T := Zero_MAC;
      Target_IP  : IPv4_T := 0;
   end record;

   procedure Parse (Data : Octets; Packet : out Packet_T; Valid : out Boolean)
     with Pre => Data'Last <= Max_Index;

   --  Writes Packet at Data (At_Index .. At_Index + 27)
   procedure Put (Data : in out Octets; At_Index : Positive; Packet : Packet_T)
     with Pre => At_Index >= Data'First and then Data'Last <= Max_Index
                 and then At_Index <= Max_Index
                 and then At_Index + Packet_Length - 1 <= Data'Last;

end Net_ARP;
