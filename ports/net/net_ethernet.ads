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

--  An Ethernet II frame (IEEE 802.3, the type field form) as the
--  controller hands it over and takes it: destination u48, source u48,
--  type u16, the payload of 46 to 1500 bytes; the preamble and the frame
--  check sequence are the controller's (it appends the FCS on sending
--  and checks and strips it on receiving), so a frame here is 60 to 1514
--  bytes. A frame shorter than 60 (a runt, which the controller does not
--  deliver) or longer than 1514 (a tagged or a jumbo frame, not taken)
--  is refused; a payload shorter than 46 is padded with 0 on sending.
--  Pure: no state, no I/O.
with Net_Wire; use Net_Wire;
with Interfaces; use Interfaces;

package Net_Ethernet
  with SPARK_Mode => On, Pure
is

   Header_Length : constant := 14;
   Min_Frame : constant := 60;
   Max_Payload : constant := 1500;
   Max_Frame : constant := Header_Length + Max_Payload;
   --  The first index of the payload in a frame that begins at 1
   Payload_First : constant := Header_Length + 1;

   Type_IPv4 : constant Unsigned_16 := 16#0800#;
   Type_ARP : constant Unsigned_16 := 16#0806#;

   subtype Frame_T is Octets (1 .. Max_Frame);

   type Header_T is record
      Destination : MAC_T := Zero_MAC;
      Source      : MAC_T := Zero_MAC;
      Kind        : Unsigned_16 := 0;
   end record;

   --  The header of Frame; Valid is False for a length outside 60 .. 1514
   procedure Parse (Frame : Octets; Header : out Header_T; Valid : out Boolean)
     with Pre  => Frame'Last <= Max_Index,
          Post => Valid = (Frame'Length in Min_Frame .. Max_Frame);

   --  Writes the header into Frame, pads a payload of Payload_Length
   --  bytes already in place with 0 up to the minimum, and gives the
   --  frame's length
   procedure Finish
     (Frame          : in out Frame_T;
      Header         : Header_T;
      Payload_Length : Natural;
      Length         : out Natural)
     with Pre  => Payload_Length <= Max_Payload,
          Post => Length in Min_Frame .. Max_Frame
                  and then Length >= Header_Length + Payload_Length;

end Net_Ethernet;
