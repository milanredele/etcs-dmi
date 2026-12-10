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

--  A box's end of a closed Ethernet segment: UDP datagrams to and from
--  two or three fixed partners, each an IPv4 address and a UDP port, the
--  box having one of each and its MAC. Entry points, in the order of a
--  host's cycle: Start (the addresses, from the configuration), then any
--  number of Receive (a frame from the controller: zero or one payload
--  with its partner), Send (a payload to a partner: its frame, or held)
--  and Take_Frame (the frames the box owes: an ARP answer, a request, a
--  held datagram now resolved; called until it gives none), all with the
--  caller's clock in ms, which may wrap. Everything dropped is counted
--  (Counters); nothing is answered with ICMP (decision: no echo, no port
--  unreachable: code a closed segment does not need; a bench sees a box
--  by its ARP answer and its datagrams).
--
--  The partners' MACs (decision, the user's to confirm: recommended
--  static): a partner configured with its MAC (Static) is never asked
--  and never changed by ARP, a conflicting answer counted; one without
--  is asked by a broadcast request at its first datagram, at most once
--  per Retry_Ms, and its datagram held meanwhile, one per partner (a
--  newer one replaces it, the older counted as dropped: the link above
--  repeats nothing, its sequence tells the loss), sent when the answer
--  comes. A learnt MAC older than Lifetime_Ms is still used and asked
--  again every Retry_Ms until an answer refreshes it. The box learns a
--  partner's MAC from any ARP packet whose sender is the partner's
--  address (request, reply, gratuitous: RFC 826's merge), never another
--  station's; it answers every request for its own address; a packet
--  that claims the box's own address is counted (Conflict) and not
--  answered. Ages are differences of the wrapping clock: right below
--  2**32 ms (49 days) between two calls about the same partner.
--
--  Bounds: a frame 60 .. 1514 bytes (Net_Ethernet), a payload 0 .. 1472
--  (Net_UDP.Max_Payload: one Ethernet frame, no fragmentation); a box's
--  state is about 4.5 kB (the three held payloads). Pure in the sense of
--  its callers: no I/O, no time of its own, never raises on any bytes.
with Net_Wire; use Net_Wire;
with Net_Ethernet;
with Net_ARP;
with Net_UDP;
with Interfaces; use Interfaces;

package Net_Box
  with SPARK_Mode => On
is

   Max_Partners : constant := 3;
   subtype Partner_Index is Positive range 1 .. Max_Partners;
   subtype Partner_Count is Natural range 0 .. Max_Partners;

   Max_Payload : constant := Net_UDP.Max_Payload;
   subtype Payload_Length_T is Natural range 0 .. Max_Payload;
   subtype Frame_T is Net_Ethernet.Frame_T;

   type Time_T is mod 2**32;  -- the caller's clock, ms

   type Partner_Config_T is record
      IP     : IPv4_T := 0;
      Port   : Unsigned_16 := 0;
      --  Static: MAC is the partner's, ARP is never needed for it
      Static : Boolean := False;
      MAC    : MAC_T := Zero_MAC;
   end record;

   type Partner_Configs_T is array (Partner_Index) of Partner_Config_T;

   type Config_T is record
      MAC         : MAC_T := Zero_MAC;
      IP          : IPv4_T := 0;
      Port        : Unsigned_16 := 0;
      Partners    : Partner_Configs_T := (others => <>);
      Count       : Partner_Count := 0;
      --  Proposed, the user's to decide: a learnt MAC is asked again
      --  after a minute (a replaced box is found within it), a request
      --  is not repeated within a second (a partner's stack answers in
      --  well under it)
      Lifetime_Ms : Time_T := 60_000;
      Retry_Ms    : Time_T := 1_000;
   end record;

   type Count_T is mod 2**32;

   type Counters_T is record
      --  Datagrams
      Taken          : Count_T := 0;  -- payloads given by Receive
      Sent           : Count_T := 0;  -- frames given by Send at once
      Held           : Count_T := 0;  -- payloads held for an address
      Released       : Count_T := 0;  -- held payloads sent
      Held_Dropped   : Count_T := 0;  -- held payloads replaced
      Send_Refused   : Count_T := 0;  -- no such partner, too long
      --  Frames
      Bad_Length     : Count_T := 0;  -- outside 60 .. 1514
      Not_For_Us     : Count_T := 0;  -- another MAC, or a group's
      Other_Type     : Count_T := 0;  -- neither IPv4 nor ARP
      --  ARP
      ARP_Invalid    : Count_T := 0;
      ARP_Answered   : Count_T := 0;
      ARP_Learnt     : Count_T := 0;  -- a partner's MAC set
      ARP_Static     : Count_T := 0;  -- an answer against a static MAC
      ARP_Conflict   : Count_T := 0;  -- another station with our IP
      ARP_Ignored    : Count_T := 0;  -- neither for us nor a partner's
      ARP_Requests   : Count_T := 0;  -- requests sent
      --  IPv4
      IP_Invalid     : Count_T := 0;  -- short, version, lengths
      IP_Checksum    : Count_T := 0;
      IP_Fragment    : Count_T := 0;
      IP_Not_For_Us  : Count_T := 0;
      IP_Not_Partner : Count_T := 0;
      IP_Protocol    : Count_T := 0;  -- not UDP (ICMP included)
      --  UDP
      UDP_Invalid    : Count_T := 0;  -- short, length
      UDP_No_Sum     : Count_T := 0;  -- checksum 0
      UDP_Checksum   : Count_T := 0;
      UDP_Port       : Count_T := 0;  -- not our port, not the partner's
   end record;

   type Box_T is private;

   procedure Start (Box : out Box_T; Config : Config_T);

   --  A frame received; Got with the payload, its length and partner
   procedure Receive
     (Box     : in out Box_T;
      Frame   : Octets;
      Now     : Time_T;
      Got     : out Boolean;
      From    : out Partner_Index;
      Payload : in out Octets;
      Length  : out Payload_Length_T)
     with Pre => Frame'Last <= Max_Index and then Payload'Last <= Max_Index
                 and then Payload'Length >= Max_Payload;

   --  A payload to a partner: Length > 0 with its frame, or 0 (held for
   --  the partner's MAC, or refused: no such partner, or longer than
   --  Max_Payload)
   procedure Send
     (Box     : in out Box_T;
      To      : Positive;
      Payload : Octets;
      Now     : Time_T;
      Frame   : in out Frame_T;
      Length  : out Natural)
     with Post => Length = 0 or else Length in 60 .. Frame'Last;

   --  The next frame the box owes, Length 0 when none
   procedure Take_Frame
     (Box    : in out Box_T;
      Frame  : in out Frame_T;
      Length : out Natural)
     with Post => Length = 0 or else Length in 60 .. Frame'Last;

   function Counters (Box : Box_T) return Counters_T;

   --  The partner's MAC is known (configured or learnt)
   function Resolved (Box : Box_T; Partner : Partner_Index) return Boolean;

private

   type Entry_T is record
      Known       : Boolean := False;
      MAC         : MAC_T := Zero_MAC;
      Learnt_At   : Time_T := 0;
      Asked_At    : Time_T := 0;
      Asked       : Boolean := False;  -- a request sent since learnt
      Request_Due : Boolean := False;
      Held        : Boolean := False;
      Held_Length : Payload_Length_T := 0;
      Held_Data   : Octets (1 .. Max_Payload) := (others => 0);
   end record;

   type Entries_T is array (Partner_Index) of Entry_T;

   type Box_T is record
      Config         : Config_T := (others => <>);
      Entries        : Entries_T := (others => <>);
      Reply_Due      : Boolean := False;
      Reply          : Net_ARP.Packet_T := (others => <>);
      Identification : Unsigned_16 := 0;
      Counters       : Counters_T := (others => <>);
   end record;

   function Counters (Box : Box_T) return Counters_T is (Box.Counters);

   function Resolved (Box : Box_T; Partner : Partner_Index) return Boolean is
     (Box.Entries (Partner).Known);

end Net_Box;
