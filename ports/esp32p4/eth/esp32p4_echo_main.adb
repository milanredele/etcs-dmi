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

--  The ESP32-P4's Ethernet with the network's layers of ports/net: the
--  EMAC and the PHY brought up (ESP32P4_EMAC), a box's end of the segment
--  (Net_Box: ARP answered and asked, IPv4, UDP) with one partner, and
--  every datagram from it echoed back; the payload "stats" is answered
--  with the counters instead (also printed on UART0). Polled, forever.
--  The addresses are those of the ESP Emulator's user network
--  (ports/esp32p4/run.sh echo): the box 10.0.2.2 port 5000, the partner
--  the gateway 10.0.2.1 port 5001 (the host's 127.0.0.1 behind it),
--  its MAC asked by ARP. The clock of Net_Box: the core's cycle counter
--  over 400 000 (ms at 400 MHz; under the emulator a cycle is an
--  instruction, so its ms are not time).

with Interfaces;     use Interfaces;
with System.Machine_Code;
with ESP32P4_Board;  use ESP32P4_Board;
with ESP32P4_EMAC;
with ESP32P4_EMAC_Ring;
with Mem_C;
pragma Unreferenced (Mem_C);  --  memcpy and memset, ahead of the runtime's
with Net_Box;
with Net_Ethernet;
with Net_Wire;       use Net_Wire;

procedure ESP32P4_Echo_Main is


   function Now return Net_Box.Time_T is
      Lo, Hi, Again : Unsigned_32;
   begin
      loop
         System.Machine_Code.Asm
           ("csrr %0, mcycleh", Outputs => Unsigned_32'Asm_Output ("=r", Hi),
            Volatile => True);
         System.Machine_Code.Asm
           ("csrr %0, mcycle", Outputs => Unsigned_32'Asm_Output ("=r", Lo),
            Volatile => True);
         System.Machine_Code.Asm
           ("csrr %0, mcycleh",
            Outputs => Unsigned_32'Asm_Output ("=r", Again),
            Volatile => True);
         exit when Again = Hi;
      end loop;
      return Net_Box.Time_T
        ((Shift_Left (Unsigned_64 (Hi), 32) or Unsigned_64 (Lo)) / 400_000
         mod 2**32);
   end Now;

   Own_MAC : constant ESP32P4_EMAC.MAC_T := (16#02#, 0, 0, 0, 0, 16#02#);
   Config  : Net_Box.Config_T :=
     (MAC      => (16#02#, 0, 0, 0, 0, 16#02#),
      IP       => 16#0A00_0202#,
      Port     => 5000,
      Partners => (1 => (IP => 16#0A00_0201#, Port => 5001,
                         Static => False, MAC => Zero_MAC),
                   others => <>),
      Count    => 1,
      others   => <>);

   Box       : Net_Box.Box_T;
   Learnt    : Boolean := False;
   Raw       : ESP32P4_EMAC_Ring.Buffer_T;
   Out_Raw   : ESP32P4_EMAC_Ring.Buffer_T := (others => 0);
   In_Frame  : Net_Ethernet.Frame_T := (others => 0);
   Out_Frame : Net_Ethernet.Frame_T := (others => 0);
   Payload   : Octets (1 .. Net_Box.Max_Payload) := (others => 0);
   Length    : Natural;
   Got       : Boolean;
   Got_Data  : Boolean;
   From      : Net_Box.Partner_Index;
   P_Length  : Net_Box.Payload_Length_T;
   Out_Len   : Natural;
   Sent      : Boolean;
   PHY       : ESP32P4_EMAC.PHY_Address;
   Id_1      : Unsigned_16;
   Id_2      : Unsigned_16;
   Found     : Boolean;
   Link      : ESP32P4_EMAC.Link_T;
   OK        : Boolean;
   Echoed    : Unsigned_32 := 0;
   Reported  : Natural := 0;

   --  A frame of Net_Box to the EMAC
   procedure Transmit (N : Natural) is
   begin
      for I in 1 .. N loop
         Out_Raw (I - 1) := Out_Frame (I);
      end loop;
      ESP32P4_EMAC.Send (Out_Raw, N, Sent);
   end Transmit;

   function Img (C : Unsigned_32) return String is (Image (Unsigned_64 (C)));

   --  The emulator's user network sends UDP over IPv4 with the checksum 0
   --  ("none", which RFC 768 allows); Net_Box refuses such a datagram
   --  (decision of ports/net: the boxes' partners always send one). Under
   --  the emulator only, the echo program writes the checksum into such
   --  a frame before Net_Box reads it, every bound checked; counted.
   Fill_Checksums : constant Boolean := True;
   Filled         : Unsigned_32 := 0;

   procedure Fill_UDP_Checksum (F : in out Net_Ethernet.Frame_T;
                                N : Natural) is
      IHL, U, U_Len : Natural;
      Sum : Unsigned_32 := 0;
   begin
      if N < 42 or else N > F'Last
        or else F (13) /= 16#08# or else F (14) /= 16#00#
        or else F (24) /= 17
      then
         return;
      end if;
      IHL := Natural (F (15) and 16#0F#) * 4;
      U := 15 + IHL;                         -- the UDP header's first
      if IHL < 20 or else U + 7 > N then
         return;
      end if;
      U_Len := Natural (F (U + 4)) * 256 + Natural (F (U + 5));
      if U_Len < 8 or else U + U_Len - 1 > N
        or else F (U + 6) /= 0 or else F (U + 7) /= 0
      then
         return;
      end if;
      --  the pseudo-header: the addresses, the protocol, the length
      for I in 0 .. 3 loop
         Sum := Sum + Unsigned_32 (F (27 + 2 * I)) * 256
                    + Unsigned_32 (F (28 + 2 * I));
      end loop;
      Sum := Sum + 17 + Unsigned_32 (U_Len);
      for I in 0 .. U_Len - 1 loop
         Sum := Sum + (if I mod 2 = 0 then Unsigned_32 (F (U + I)) * 256
                       else Unsigned_32 (F (U + I)));
      end loop;
      while Sum > 16#FFFF# loop
         Sum := (Sum and 16#FFFF#) + Shift_Right (Sum, 16);
      end loop;
      Sum := (not Sum) and 16#FFFF#;
      if Sum = 0 then
         Sum := 16#FFFF#;
      end if;
      F (U + 6) := Unsigned_8 (Shift_Right (Sum, 8));
      F (U + 7) := Unsigned_8 (Sum and 16#FF#);
      Filled := Filled + 1;
   end Fill_UDP_Checksum;

   --  The counters as one line
   function Stats return String is
      R : constant ESP32P4_EMAC_Ring.Counters_T := ESP32P4_EMAC.Counters;
      B : constant Net_Box.Counters_T := Net_Box.Counters (Box);
   begin
      return "stats echoed " & Img (Echoed)
        & " sums_filled " & Img (Filled)
        & " rx " & Img (Unsigned_32 (R.Rx_Frames))
        & " rx_err " & Img (Unsigned_32 (R.Rx_Errors))
        & " rx_long " & Img (Unsigned_32 (R.Rx_Too_Long))
        & " rx_short " & Img (Unsigned_32 (R.Rx_Too_Short))
        & " rx_split " & Img (Unsigned_32 (R.Rx_Split))
        & " rx_padded " & Img (Unsigned_32 (R.Rx_Padded))
        & " tx " & Img (Unsigned_32 (R.Tx_Frames))
        & " tx_full " & Img (Unsigned_32 (R.Tx_Full))
        & " tx_err " & Img (Unsigned_32 (R.Tx_Errors))
        & " missed " & Img (ESP32P4_EMAC.Missed_Frames)
        & " box_taken " & Img (Unsigned_32 (B.Taken))
        & " box_bad_len " & Img (Unsigned_32 (B.Bad_Length))
        & " box_not_us " & Img (Unsigned_32 (B.Not_For_Us))
        & " arp_answered " & Img (Unsigned_32 (B.ARP_Answered))
        & " arp_learnt " & Img (Unsigned_32 (B.ARP_Learnt))
        & " ip_invalid " & Img (Unsigned_32 (B.IP_Invalid))
        & " ip_not_partner " & Img (Unsigned_32 (B.IP_Not_Partner))
        & " udp_port " & Img (Unsigned_32 (B.UDP_Port))
        & " udp_sum " & Img (Unsigned_32 (B.UDP_Checksum))
        & " udp_no_sum " & Img (Unsigned_32 (B.UDP_No_Sum))
        & " udp_invalid " & Img (Unsigned_32 (B.UDP_Invalid))
        & " ip_sum " & Img (Unsigned_32 (B.IP_Checksum))
        & " ip_not_us " & Img (Unsigned_32 (B.IP_Not_For_Us))
        & " ip_fragment " & Img (Unsigned_32 (B.IP_Fragment))
        & " other_type " & Img (Unsigned_32 (B.Other_Type))
        & " held_dropped " & Img (Unsigned_32 (B.Held_Dropped));
   end Stats;

   procedure Answer (Text : String) is
      T : Octets (1 .. Text'Length);
   begin
      for I in Text'Range loop
         T (I - Text'First + 1) := Character'Pos (Text (I));
      end loop;
      Net_Box.Send (Box, From, T, Now, Out_Frame, Out_Len);
      if Out_Len > 0 then
         Transmit (Out_Len);
      end if;
   end Answer;

   function Is_Stats return Boolean is
     (P_Length = 5
      and then Payload (1 .. 5) = (115, 116, 97, 116, 115));  -- "stats"

begin
   Stop_Boot_Watchdogs;
   ESP32P4_EMAC.Start_Clocks_And_Pins;
   ESP32P4_EMAC.Find_PHY (PHY, Id_1, Id_2, Found);
   Put_Line ("etcs-dmi esp32p4 eth: phy "
             & (if Found then "found" else "not found") & " at "
             & Img (PHY) & ", id " & Hex (Unsigned_32 (Id_1)) & " "
             & Hex (Unsigned_32 (Id_2)));
   Link := ESP32P4_EMAC.Link (PHY);
   Put_Line ("etcs-dmi esp32p4 eth: link "
             & (if Link.Up then "up" else "down")
             & (if Link.Fast then " 100" else " 10")
             & (if Link.Full then " full" else " half"));
   ESP32P4_EMAC.Start (Own_MAC, Link, OK);
   if not OK then
      Put_Line ("etcs-dmi esp32p4 eth: the DMA's reset did not end");
      Idle;
   end if;
   Net_Box.Start (Box, Config);
   --  a first datagram to the partner: the box asks for the partner's
   --  MAC by ARP, which also tells the segment the box's own (the
   --  emulator's network learns the chip's MAC from what the chip sends)
   From := 1;
   P_Length := 0;
   Answer ("etcs-dmi echo: ready");
   loop
      Net_Box.Take_Frame (Box, Out_Frame, Out_Len);
      exit when Out_Len = 0;
      Transmit (Out_Len);
   end loop;
   declare
      S : constant ESP32P4_EMAC.Snapshot_T := ESP32P4_EMAC.Snapshot;
      T : constant Net_Box.Time_T := Now;
      L : String (1 .. 8 * 11) := (others => ' ');
   begin
      while Net_Box."<" (Net_Box."-" (Now, T), 50) loop
         null;
      end loop;
      for I in S'Range loop
         L (I * 11 - 9 .. I * 11) := Hex (S (I));
      end loop;
      Put_Line ("etcs-dmi esp32p4 eth: registers" & L & ", " & Stats);
   end;
   Put_Line ("etcs-dmi esp32p4 eth: ready, 10.0.2.2 port 5000, DMA status "
             & Hex (ESP32P4_EMAC.DMA_Status));

   loop
      ESP32P4_EMAC.Receive (Raw, Length, Got);
      if Got then
         for I in 1 .. Length loop
            In_Frame (I) := Raw (I - 1);
         end loop;
         if Fill_Checksums then
            Fill_UDP_Checksum (In_Frame, Length);
         end if;
         Net_Box.Receive (Box, In_Frame (1 .. Length), Now, Got_Data, From,
                          Payload, P_Length);
         --  The emulator's network gives the host's datagrams a source
         --  port of its own (its NAT's), not the host socket's: under the
         --  emulator the partner's port is taken from the first datagram
         --  refused for its port that comes from the partner's address,
         --  the box started again with it and the frame read again
         if Fill_Checksums and then not Got_Data and then not Learnt
           and then Net_Box."<" (0, Net_Box.Counters (Box).UDP_Port)
           and then Length >= 42 and then In_Frame (24) = 17
           and then In_Frame (27 .. 30) = (10, 0, 2, 1)
         then
            Learnt := True;
            Config.Partners (1).Port :=
              Unsigned_16 (In_Frame (15 + Natural (In_Frame (15) and 15) * 4))
              * 256
              + Unsigned_16 (In_Frame (16 + Natural (In_Frame (15) and 15)
                                         * 4));
            Put_Line ("etcs-dmi esp32p4 eth: the partner's port is "
                      & Img (Unsigned_32 (Config.Partners (1).Port)));
            Net_Box.Start (Box, Config);
            Net_Box.Receive (Box, In_Frame (1 .. Length), Now, Got_Data,
                             From, Payload, P_Length);
         end if;
         if Got_Data and then Is_Stats then
            Put_Line ("etcs-dmi esp32p4 eth: " & Stats);
            Answer (Stats);
         elsif Got_Data then
            Net_Box.Send (Box, From, Payload (1 .. P_Length), Now, Out_Frame,
                          Out_Len);
            if Out_Len > 0 then
               Transmit (Out_Len);
            end if;
            Echoed := Echoed + 1;
         elsif Reported < 4 then
            --  the first frames that bring no datagram, told on UART0
            Reported := Reported + 1;
            Put_Line ("etcs-dmi esp32p4 eth: a frame of " & Img (Unsigned_32
                      (Length)) & " B, type " & Hex (Unsigned_32 (Raw (12))
                      * 256 + Unsigned_32 (Raw (13))) & ", no datagram; "
                      & Stats);
         end if;
      end if;
      loop
         Net_Box.Take_Frame (Box, Out_Frame, Out_Len);
         exit when Out_Len = 0;
         Transmit (Out_Len);
      end loop;
   end loop;
end ESP32P4_Echo_Main;
