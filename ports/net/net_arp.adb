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

with Interfaces; use Interfaces;

package body Net_ARP
  with SPARK_Mode => On
is

   Hardware_Ethernet : constant Unsigned_16 := 1;
   Protocol_IPv4 : constant Unsigned_16 := 16#0800#;

   procedure Parse (Data : Octets; Packet : out Packet_T; Valid : out Boolean)
   is
   begin
      Packet := (others => <>);
      Valid := False;
      if Data'Length < Packet_Length then
         return;
      end if;
      declare
         F : constant Positive := Data'First;
         Code : constant Unsigned_16 := Get_16 (Data, F + 6);
      begin
         if Get_16 (Data, F) /= Hardware_Ethernet
           or else Get_16 (Data, F + 2) /= Protocol_IPv4
           or else Data (F + 4) /= 6
           or else Data (F + 5) /= 4
           or else (Code /= 1 and then Code /= 2)
         then
            return;
         end if;
         Packet :=
           (Operation  => (if Code = 1 then Request else Reply),
            Sender_MAC => Get_MAC (Data, F + 8),
            Sender_IP  => Get_32 (Data, F + 14),
            Target_MAC => Get_MAC (Data, F + 18),
            Target_IP  => Get_32 (Data, F + 24));
      end;
      Valid := not Is_Group (Packet.Sender_MAC)
               and then Packet.Sender_MAC /= Zero_MAC;
   end Parse;

   procedure Put (Data : in out Octets; At_Index : Positive; Packet : Packet_T)
   is
      F : constant Positive := At_Index;
   begin
      Put_16 (Data, F, Hardware_Ethernet);
      Put_16 (Data, F + 2, Protocol_IPv4);
      Data (F + 4) := 6;
      Data (F + 5) := 4;
      Put_16 (Data, F + 6, (if Packet.Operation = Request then 1 else 2));
      Put_MAC (Data, F + 8, Packet.Sender_MAC);
      Put_32 (Data, F + 14, Packet.Sender_IP);
      Put_MAC (Data, F + 18, Packet.Target_MAC);
      Put_32 (Data, F + 24, Packet.Target_IP);
   end Put;

end Net_ARP;
