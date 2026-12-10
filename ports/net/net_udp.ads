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

--  The UDP header (RFC 768): source port u16, destination port u16,
--  length u16 (header and payload), checksum u16, the payload. The
--  checksum is RFC 1071's over the pseudo-header (source and destination
--  address, a zero byte, the protocol 17, the UDP length), the header
--  and the payload; a computed 0 is sent as 16#FFFF#.
--
--  Received: taken when the length is at least 8 and equals the IP
--  payload's (decision: a partner's stack sends them equal; a shorter
--  UDP length would leave bytes no checksum of this layer covers) and
--  the checksum is right. A checksum of 0, "none computed" by RFC 768,
--  is refused (decision: every partner computes it, the hosts' stacks
--  by default over IPv4; taking 0 would let a corruption that zeroes the
--  field carry a payload past this layer; the link frame's CRC-32 above
--  is a second check, not a reason to drop the first). Pure.
with Net_Wire; use Net_Wire;
with Interfaces; use Interfaces;

package Net_UDP
  with SPARK_Mode => On, Pure
is

   Header_Length : constant := 8;
   --  The largest payload of a datagram in one Ethernet frame: 1472
   Max_Payload : constant := 1500 - 20 - Header_Length;

   type Verdict_T is (Taken, Too_Short, Bad_Length, No_Checksum, Bad_Checksum);

   type Header_T is record
      Source_Port      : Unsigned_16 := 0;
      Destination_Port : Unsigned_16 := 0;
      Payload_First    : Positive := 1;
      Payload_Length   : Natural := 0;
   end record;

   --  Data is the IP payload of a datagram from Source to Destination;
   --  when Taken, the UDP payload is Data (Payload_First ..
   --  Payload_First + Payload_Length - 1)
   procedure Parse
     (Data        : Octets;
      Source      : IPv4_T;
      Destination : IPv4_T;
      Header      : out Header_T;
      Verdict     : out Verdict_T)
     with Pre  => Data'Last <= Max_Index,
          Post => (if Verdict = Taken then
                     Header.Payload_First >= Data'First
                     and then Header.Payload_Length <= Max_Payload
                     and then Header.Payload_Length
                              <= Data'Last + 1 - Header.Payload_First);

   --  Writes the header at Data (At_Index .. At_Index + 7) for the
   --  payload of Payload_Length bytes already in place after it, its
   --  checksum included
   procedure Put
     (Data             : in out Octets;
      At_Index         : Positive;
      Source           : IPv4_T;
      Destination      : IPv4_T;
      Source_Port      : Unsigned_16;
      Destination_Port : Unsigned_16;
      Payload_Length   : Natural)
     with Pre => At_Index >= Data'First and then Data'Last <= Max_Index
                 and then At_Index <= Max_Index
                 and then Payload_Length <= Max_Payload
                 and then At_Index + Header_Length + Payload_Length - 1
                          <= Data'Last;

end Net_UDP;
