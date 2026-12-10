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

with Net_IPv4;

package body Net_Box
  with SPARK_Mode => On
is

   use type Net_ARP.Operation_T;
   use type Net_IPv4.Verdict_T;
   use type Net_UDP.Verdict_T;

   --  Where the layers begin in a frame built here
   IP_First : constant := Net_Ethernet.Payload_First;
   UDP_First : constant := IP_First + Net_IPv4.Header_Length;
   Data_First : constant := UDP_First + Net_UDP.Header_Length;

   procedure Start (Box : out Box_T; Config : Config_T) is
   begin
      Box := (others => <>);
      Box.Config := Config;
      for P in Partner_Index loop
         pragma Loop_Invariant (True);
         if P <= Config.Count and then Config.Partners (P).Static then
            Box.Entries (P).Known := True;
            Box.Entries (P).MAC := Config.Partners (P).MAC;
         end if;
      end loop;
   end Start;

   --  The partner whose address is IP, 0 for none
   function Find (Config : Config_T; IP : IPv4_T) return Partner_Count is
   begin
      for P in 1 .. Config.Count loop
         pragma Loop_Invariant (True);
         if Config.Partners (P).IP = IP then
            return P;
         end if;
      end loop;
      return 0;
   end Find;

   --  A request for the partner's MAC is owed when none was sent since it
   --  was learnt or the last one is Retry_Ms old
   procedure Ask (Box : in out Box_T; To : Partner_Index; Now : Time_T) is
      E : Entry_T renames Box.Entries (To);
   begin
      if not E.Asked or else Now - E.Asked_At >= Box.Config.Retry_Ms then
         E.Asked := True;
         E.Asked_At := Now;
         E.Request_Due := True;
      end if;
   end Ask;

   --  The headers of a datagram to a partner around a payload of
   --  Payload_Length bytes already at Frame (Data_First ..)
   procedure Put_Datagram
     (Box            : in out Box_T;
      To             : Partner_Index;
      Payload_Length : Payload_Length_T;
      Frame          : in out Frame_T;
      Length         : out Natural)
   with Post => Length in 60 .. Frame'Last
   is
      C : Config_T renames Box.Config;
   begin
      Net_UDP.Put
        (Frame, UDP_First, C.IP, C.Partners (To).IP, C.Port,
         C.Partners (To).Port, Payload_Length);
      Net_IPv4.Put
        (Frame, IP_First, C.IP, C.Partners (To).IP, Net_IPv4.Protocol_UDP,
         Net_UDP.Header_Length + Payload_Length, Box.Identification);
      Box.Identification := Box.Identification + 1;
      Net_Ethernet.Finish
        (Frame,
         (Destination => Box.Entries (To).MAC,
          Source      => C.MAC,
          Kind        => Net_Ethernet.Type_IPv4),
         Net_IPv4.Header_Length + Net_UDP.Header_Length + Payload_Length,
         Length);
   end Put_Datagram;

   --  An ARP packet in a frame to Destination
   procedure Put_ARP
     (Packet      : Net_ARP.Packet_T;
      Destination : MAC_T;
      Frame       : in out Frame_T;
      Length      : out Natural)
   with Post => Length in 60 .. Frame'Last
   is
   begin
      Net_ARP.Put (Frame, IP_First, Packet);
      Net_Ethernet.Finish
        (Frame,
         (Destination => Destination,
          Source      => Packet.Sender_MAC,
          Kind        => Net_Ethernet.Type_ARP),
         Net_ARP.Packet_Length, Length);
   end Put_ARP;

   procedure Receive_ARP (Box : in out Box_T; Data : Octets; Now : Time_T)
   with Pre => Data'Last <= Max_Index
   is
      C : Config_T renames Box.Config;
      Packet : Net_ARP.Packet_T;
      Valid : Boolean;
      P : Partner_Count;
   begin
      Net_ARP.Parse (Data, Packet, Valid);
      if not Valid then
         Box.Counters.ARP_Invalid := Box.Counters.ARP_Invalid + 1;
         return;
      end if;
      if Packet.Sender_IP = C.IP then
         Box.Counters.ARP_Conflict := Box.Counters.ARP_Conflict + 1;
         return;
      end if;
      P := Find (C, Packet.Sender_IP);
      if P /= 0 then
         if not C.Partners (P).Static then
            Box.Entries (P).Known := True;
            Box.Entries (P).MAC := Packet.Sender_MAC;
            Box.Entries (P).Learnt_At := Now;
            Box.Entries (P).Asked := False;
            Box.Entries (P).Request_Due := False;
            Box.Counters.ARP_Learnt := Box.Counters.ARP_Learnt + 1;
         elsif Packet.Sender_MAC /= Box.Entries (P).MAC then
            Box.Counters.ARP_Static := Box.Counters.ARP_Static + 1;
         end if;
      end if;
      if Packet.Operation = Net_ARP.Request
        and then Packet.Target_IP = C.IP
      then
         Box.Reply_Due := True;
         Box.Reply :=
           (Operation  => Net_ARP.Reply,
            Sender_MAC => C.MAC,
            Sender_IP  => C.IP,
            Target_MAC => Packet.Sender_MAC,
            Target_IP  => Packet.Sender_IP);
         Box.Counters.ARP_Answered := Box.Counters.ARP_Answered + 1;
      elsif P = 0 then
         Box.Counters.ARP_Ignored := Box.Counters.ARP_Ignored + 1;
      end if;
   end Receive_ARP;

   procedure Receive_IPv4
     (Box     : in out Box_T;
      Data    : Octets;
      Got     : in out Boolean;
      From    : in out Partner_Index;
      Payload : in out Octets;
      Length  : in out Payload_Length_T)
   with Pre => Data'Last <= Max_Index and then Payload'Last <= Max_Index
               and then Payload'Length >= Max_Payload
   is
      C : Config_T renames Box.Config;
      IP : Net_IPv4.Header_T;
      IP_Verdict : Net_IPv4.Verdict_T;
      UDP : Net_UDP.Header_T;
      UDP_Verdict : Net_UDP.Verdict_T;
      P : Partner_Count;
   begin
      Net_IPv4.Parse (Data, IP, IP_Verdict);
      case IP_Verdict is
         when Net_IPv4.Taken =>
            null;
         when Net_IPv4.Bad_Checksum =>
            Box.Counters.IP_Checksum := Box.Counters.IP_Checksum + 1;
         when Net_IPv4.Fragment =>
            Box.Counters.IP_Fragment := Box.Counters.IP_Fragment + 1;
         when others =>
            Box.Counters.IP_Invalid := Box.Counters.IP_Invalid + 1;
      end case;
      if IP_Verdict /= Net_IPv4.Taken then
         return;
      end if;
      if IP.Destination /= C.IP then
         Box.Counters.IP_Not_For_Us := Box.Counters.IP_Not_For_Us + 1;
         return;
      end if;
      P := Find (C, IP.Source);
      if P = 0 then
         Box.Counters.IP_Not_Partner := Box.Counters.IP_Not_Partner + 1;
         return;
      end if;
      if IP.Protocol /= Net_IPv4.Protocol_UDP then
         Box.Counters.IP_Protocol := Box.Counters.IP_Protocol + 1;
         return;
      end if;
      Net_UDP.Parse
        (Data (IP.Payload_First .. IP.Payload_First + IP.Payload_Length - 1),
         IP.Source, IP.Destination, UDP, UDP_Verdict);
      case UDP_Verdict is
         when Net_UDP.Taken =>
            null;
         when Net_UDP.No_Checksum =>
            Box.Counters.UDP_No_Sum := Box.Counters.UDP_No_Sum + 1;
         when Net_UDP.Bad_Checksum =>
            Box.Counters.UDP_Checksum := Box.Counters.UDP_Checksum + 1;
         when others =>
            Box.Counters.UDP_Invalid := Box.Counters.UDP_Invalid + 1;
      end case;
      if UDP_Verdict /= Net_UDP.Taken then
         return;
      end if;
      if UDP.Destination_Port /= C.Port
        or else UDP.Source_Port /= C.Partners (P).Port
      then
         Box.Counters.UDP_Port := Box.Counters.UDP_Port + 1;
         return;
      end if;
      Payload (Payload'First .. Payload'First + UDP.Payload_Length - 1) :=
        Data (UDP.Payload_First .. UDP.Payload_First + UDP.Payload_Length - 1);
      Got := True;
      From := P;
      Length := UDP.Payload_Length;
      Box.Counters.Taken := Box.Counters.Taken + 1;
   end Receive_IPv4;

   procedure Receive
     (Box     : in out Box_T;
      Frame   : Octets;
      Now     : Time_T;
      Got     : out Boolean;
      From    : out Partner_Index;
      Payload : in out Octets;
      Length  : out Payload_Length_T)
   is
      Header : Net_Ethernet.Header_T;
      Valid : Boolean;
      Ours : Boolean;
      Body_First : Positive;
   begin
      Got := False;
      From := Partner_Index'First;
      Length := 0;
      Net_Ethernet.Parse (Frame, Header, Valid);
      if not Valid then
         Box.Counters.Bad_Length := Box.Counters.Bad_Length + 1;
         return;
      end if;
      Ours := Header.Destination = Box.Config.MAC;
      Body_First := Frame'First + Net_Ethernet.Header_Length;
      if Header.Kind = Net_Ethernet.Type_ARP
        and then (Ours or else Header.Destination = Broadcast_MAC)
      then
         Receive_ARP (Box, Frame (Body_First .. Frame'Last), Now);
      elsif Header.Kind = Net_Ethernet.Type_IPv4 and then Ours then
         Receive_IPv4
           (Box, Frame (Body_First .. Frame'Last), Got, From, Payload, Length);
      elsif Header.Kind = Net_Ethernet.Type_ARP
        or else Header.Kind = Net_Ethernet.Type_IPv4
      then
         Box.Counters.Not_For_Us := Box.Counters.Not_For_Us + 1;
      else
         Box.Counters.Other_Type := Box.Counters.Other_Type + 1;
      end if;
   end Receive;

   procedure Send
     (Box     : in out Box_T;
      To      : Positive;
      Payload : Octets;
      Now     : Time_T;
      Frame   : in out Frame_T;
      Length  : out Natural)
   is
   begin
      Length := 0;
      if To > Box.Config.Count or else Payload'Length > Max_Payload then
         Box.Counters.Send_Refused := Box.Counters.Send_Refused + 1;
         return;
      end if;
      declare
         E : Entry_T renames Box.Entries (To);
      begin
         if E.Known then
            if not Box.Config.Partners (To).Static
              and then Now - E.Learnt_At >= Box.Config.Lifetime_Ms
            then
               Ask (Box, To, Now);
            end if;
            Frame (Data_First .. Data_First + Payload'Length - 1) := Payload;
            Put_Datagram (Box, To, Payload'Length, Frame, Length);
            Box.Counters.Sent := Box.Counters.Sent + 1;
         else
            if E.Held then
               Box.Counters.Held_Dropped := Box.Counters.Held_Dropped + 1;
            end if;
            E.Held := True;
            E.Held_Length := Payload'Length;
            E.Held_Data (1 .. Payload'Length) := Payload;
            Box.Counters.Held := Box.Counters.Held + 1;
            Ask (Box, To, Now);
         end if;
      end;
   end Send;

   procedure Take_Frame
     (Box    : in out Box_T;
      Frame  : in out Frame_T;
      Length : out Natural)
   is
      C : Config_T renames Box.Config;
   begin
      Length := 0;
      if Box.Reply_Due then
         Box.Reply_Due := False;
         Put_ARP (Box.Reply, Box.Reply.Target_MAC, Frame, Length);
         return;
      end if;
      for P in 1 .. C.Count loop
         pragma Loop_Invariant (Length = 0);
         if Box.Entries (P).Request_Due then
            Box.Entries (P).Request_Due := False;
            Box.Counters.ARP_Requests := Box.Counters.ARP_Requests + 1;
            Put_ARP
              ((Operation  => Net_ARP.Request,
                Sender_MAC => C.MAC,
                Sender_IP  => C.IP,
                Target_MAC => Zero_MAC,
                Target_IP  => C.Partners (P).IP),
               Broadcast_MAC, Frame, Length);
            return;
         end if;
      end loop;
      for P in 1 .. C.Count loop
         pragma Loop_Invariant (Length = 0);
         if Box.Entries (P).Held and then Box.Entries (P).Known then
            declare
               N : constant Payload_Length_T := Box.Entries (P).Held_Length;
            begin
               Frame (Data_First .. Data_First + N - 1) :=
                 Box.Entries (P).Held_Data (1 .. N);
               Box.Entries (P).Held := False;
               Box.Counters.Released := Box.Counters.Released + 1;
               Put_Datagram (Box, P, N, Frame, Length);
               return;
            end;
         end if;
      end loop;
   end Take_Frame;

end Net_Box;
