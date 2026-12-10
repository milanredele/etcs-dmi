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

--  The IPv4 header (RFC 791) without fragmentation: version and header
--  length u8, type of service u8, total length u16, identification u16,
--  flags and fragment offset u16, time to live u8, protocol u8, header
--  checksum u16, source u32, destination u32, options, the payload.
--
--  Received: a header is taken when its version is 4, its length at
--  least 20 bytes and inside the data, its total length between the
--  header's and the data's (what follows it is the Ethernet padding),
--  its checksum right (RFC 1071 over the whole header). Options are
--  skipped by the header's length, not read (decision: RFC 1122 3.2.1.8
--  has a host ignore an option it does not know; the checksum covers
--  them, so skipping costs nothing and refuses nothing a partner may
--  send). A fragment (more fragments set or an offset) is refused: the
--  boxes never fragment and nothing is reassembled. The time to live is
--  not judged (RFC 1122 3.2.1.7: a host does not discard a datagram for
--  its time to live).
--
--  Sent: a header of 20 bytes, no options, type of service 0, don't
--  fragment set, the identification given by the caller, time to live
--  64, the checksum computed. Pure.
with Net_Wire; use Net_Wire;
with Interfaces; use Interfaces;

package Net_IPv4
  with SPARK_Mode => On, Pure
is

   Header_Length : constant := 20;
   Protocol_UDP : constant Octet := 17;
   Time_To_Live : constant Octet := 64;
   --  The payload of a datagram in one Ethernet frame
   Max_Payload : constant := 1500 - Header_Length;

   type Verdict_T is
     (Taken, Too_Short, Not_Version_4, Bad_Header_Length, Bad_Total_Length,
      Bad_Checksum, Fragment);

   type Header_T is record
      Source         : IPv4_T := 0;
      Destination    : IPv4_T := 0;
      Protocol       : Octet := 0;
      Payload_First  : Positive := 1;
      Payload_Length : Natural := 0;
   end record;

   --  Data is the payload of an Ethernet frame; when Taken, the
   --  datagram's payload is Data (Payload_First .. + Payload_Length - 1)
   procedure Parse
     (Data : Octets; Header : out Header_T; Verdict : out Verdict_T)
     with Pre  => Data'Last <= Max_Index,
          Post => (if Verdict = Taken then
                     Header.Payload_First >= Data'First
                     and then Header.Payload_Length
                              <= Data'Last + 1 - Header.Payload_First);

   --  Writes a header at Data (At_Index .. At_Index + 19) for a payload
   --  of Payload_Length bytes
   procedure Put
     (Data           : in out Octets;
      At_Index       : Positive;
      Source         : IPv4_T;
      Destination    : IPv4_T;
      Protocol       : Octet;
      Payload_Length : Natural;
      Identification : Unsigned_16)
     with Pre => At_Index >= Data'First and then Data'Last <= Max_Index
                 and then At_Index <= Max_Index
                 and then At_Index + Header_Length - 1 <= Data'Last
                 and then Payload_Length <= Max_Payload;

end Net_IPv4;
