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

--  The bytes of the network layers between the boxes (Ethernet II, ARP,
--  IPv4, UDP): the octet arrays, the addresses, the fields of network
--  byte order (big endian) read and written byte by byte, whatever the
--  machine's own order (the TMS570 is big endian, the host little: no
--  overlay and no representation clause for a header anywhere), and the
--  Internet checksum of RFC 1071. Pure: no state, no I/O.
with Interfaces; use Interfaces;

package Net_Wire
  with SPARK_Mode => On, Pure
is

   subtype Octet is Unsigned_8;
   type Octets is array (Positive range <>) of Octet;

   --  The largest index of a buffer handed to the layers: every offset
   --  inside a frame stays far below Positive'Last
   Max_Index : constant := 2**30;

   type MAC_T is array (1 .. 6) of Octet;
   subtype IPv4_T is Unsigned_32;

   Broadcast_MAC : constant MAC_T := (others => 16#FF#);
   Zero_MAC : constant MAC_T := (others => 0);

   --  A group address (multicast or broadcast): the I/G bit, the lowest
   --  bit of the first octet
   function Is_Group (MAC : MAC_T) return Boolean is
     ((MAC (1) and 1) = 1);

   function Get_16 (Data : Octets; At_Index : Positive) return Unsigned_16
     with Pre => At_Index >= Data'First and then At_Index < Data'Last;

   function Get_32 (Data : Octets; At_Index : Positive) return Unsigned_32
     with Pre => At_Index >= Data'First and then Data'Last <= Max_Index
                 and then At_Index <= Max_Index
                 and then At_Index + 3 <= Data'Last;

   function Get_MAC (Data : Octets; At_Index : Positive) return MAC_T
     with Pre => At_Index >= Data'First and then Data'Last <= Max_Index
                 and then At_Index <= Max_Index
                 and then At_Index + 5 <= Data'Last;

   procedure Put_16
     (Data : in out Octets; At_Index : Positive; Value : Unsigned_16)
     with Pre => At_Index >= Data'First and then At_Index < Data'Last;

   procedure Put_32
     (Data : in out Octets; At_Index : Positive; Value : Unsigned_32)
     with Pre => At_Index >= Data'First and then Data'Last <= Max_Index
                 and then At_Index <= Max_Index
                 and then At_Index + 3 <= Data'Last;

   procedure Put_MAC (Data : in out Octets; At_Index : Positive; MAC : MAC_T)
     with Pre => At_Index >= Data'First and then Data'Last <= Max_Index
                 and then At_Index <= Max_Index
                 and then At_Index + 5 <= Data'Last;

   --  The sum of RFC 1071: the 16-bit words of Data in one's complement
   --  added to Initial (a byte left over is the high byte of a last word
   --  padded with 0), the carries folded back at every step so that the
   --  result stays below 2**16 whatever the length
   function Sum (Data : Octets; Initial : Unsigned_16) return Unsigned_16;

   --  The checksum field from a sum: its one's complement
   function Checksum (Total : Unsigned_16) return Unsigned_16 is
     (not Total);

end Net_Wire;
