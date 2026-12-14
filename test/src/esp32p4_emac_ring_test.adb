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

--  The ESP32-P4 EMAC's ring bookkeeping (ports/esp32p4/eth,
--  ESP32P4_EMAC_Ring) on the host, the DMA played by the test: the
--  verdicts on every kind of receive descriptor, the descriptors' words
--  against the manual's bits, the chains closed, a frame through each
--  ring and around it, a full transmit ring, the lengths refused, the
--  receive descriptors given back whatever they held; and the emulator's
--  network adaptations (ESP32P4_Emu_Net) against Net_Box. Exit status 1
--  on a failure.

with Ada.Command_Line;
with Ada.Text_IO;
with Interfaces;         use Interfaces;
with ESP32P4_EMAC_Ring;  use ESP32P4_EMAC_Ring;
with ESP32P4_Emu_Net;
with Net_Box;
with Net_Ethernet;
with Net_Wire;

procedure ESP32P4_EMAC_Ring_Test is

   Checks, Failures : Natural := 0;

   procedure Check (Condition : Boolean; What : String) is
   begin
      Checks := Checks + 1;
      if not Condition then
         Failures := Failures + 1;
         Ada.Text_IO.Put_Line ("FAILED: " & What);
      end if;
   end Check;

   --  RDES0 as the DMA leaves it: the host's, first and last, length FL
   --  (the frame and its FCS)
   function Done (FL : Natural; Extra : Unsigned_32 := 0) return Unsigned_32
   is (Rx_FS or Rx_LS or Shift_Left (Unsigned_32 (FL), 16) or Extra);

   Rx       : Rx_Table_T;
   Tx       : Tx_Table_T;
   Rx_Buf   : Rx_Buffers_T := (others => (others => 0));
   Tx_Buf   : Tx_Buffers_T := (others => (others => 0));
   Rx_Addr  : constant Rx_Addresses_T := (16#1000#, 16#1600#, 16#1C00#,
                                          16#2200#, 16#2800#, 16#2E00#,
                                          16#3400#, 16#3A00#);
   Rx_Desc  : constant Rx_Addresses_T := (16#100#, 16#120#, 16#140#,
                                          16#160#, 16#180#, 16#1A0#,
                                          16#1C0#, 16#1E0#);
   Tx_Addr  : constant Tx_Addresses_T := (16#5000#, 16#5600#, 16#5C00#,
                                          16#6200#);
   Tx_Desc  : constant Tx_Addresses_T := (16#200#, 16#220#, 16#240#,
                                          16#260#);
   State    : Ring_State_T;
   Frame    : Buffer_T := (others => 0);
   Length   : Natural;
   Got      : Boolean;
   Back     : Natural;
   Sent     : Boolean;

   procedure Take is
   begin
      Take_Rx (Rx, Rx_Buf, Rx_Addr, Rx_Desc, State, Frame, Length, Got,
               Back);
   end Take;

   procedure Put (N : Natural) is
   begin
      Put_Tx (Tx, Tx_Buf, Tx_Addr, Tx_Desc, State, Frame, N, Sent);
   end Put;

begin
   --  the verdicts on RDES0 (Table 57.4-7)
   Check (Rx_Verdict (Own or Done (64)).Kind = Pending, "owned: pending");
   Check (Rx_Verdict (Done (64)) = (Whole, 60),
          "a frame of 60");
   Check (Rx_Verdict (Done (18)) = (Whole, 14),
          "a frame of 14");
   Check (Rx_Verdict (Done (1518)) = (Whole, 1514),
          "a frame of 1514");
   Check (Rx_Verdict (Done (1519)).Kind = Too_Long, "1515 and its FCS: too long");
   Check (Rx_Verdict (Done (1536)).Kind = Too_Long,
          "a buffer full: too long");
   Check (Rx_Verdict (Done (16383)).Kind = Too_Long, "FL at its maximum");
   Check (Rx_Verdict (Done (17)).Kind = Too_Short, "13 and its FCS: too short");
   Check (Rx_Verdict (Done (3)).Kind = Too_Short, "under an FCS: too short");
   Check (Rx_Verdict (Done (0)).Kind = Too_Short, "0: too short");
   Check (Rx_Verdict (Done (60, Rx_ES)).Kind = Error, "the error summary");
   Check (Rx_Verdict (Rx_FS or Shift_Left (60, 16)).Kind = Split,
          "first without last: split");
   Check (Rx_Verdict (Rx_LS or Shift_Left (60, 16)).Kind = Split,
          "last without first: split");
   Check (Rx_Verdict (16#FFFF_FFFF# and not Own).Kind = Error,
          "every bit but OWN: an error, no index from FL");

   --  the descriptors' words (Tables 57.4-1, 57.4-2, 57.4-7, 57.4-8)
   Check (Rx_Descriptor (16#1000#, 16#120#) =
            (16#8000_0000#, 16#0000_4600#, 16#1000#, 16#120#, 0, 0, 0, 0),
          "a receive descriptor: OWN, RCH, 1536, the buffer, the next");
   Check (Tx_Descriptor (16#5000#, 16#220#, 98) =
            (16#B010_0000#, 98, 16#5000#, 16#220#, 0, 0, 0, 0),
          "a transmit descriptor: OWN, LS, FS, TCH, 98, the buffer, the next");
   Check (Tx_Idle (16#5000#, 16#220#) =
            (16#0010_0000#, 0, 16#5000#, 16#220#, 0, 0, 0, 0),
          "an idle transmit descriptor: TCH only");

   --  the rings in their first state, the chains closed
   Init_Rx (Rx, State, Rx_Addr, Rx_Desc);
   Init_Tx (Tx, State, Tx_Addr, Tx_Desc);
   Check (Rx (7) (3) = Rx_Desc (0) and Rx (0) (3) = Rx_Desc (1),
          "the receive chain closed");
   Check (Tx (3) (3) = Tx_Desc (0) and Tx (2) (3) = Tx_Desc (3),
          "the transmit chain closed");
   Check ((for all I in Rx_Index => (Rx (I) (0) and Own) /= 0),
          "every receive descriptor the DMA's");
   Check ((for all I in Tx_Index => (Tx (I) (0) and Own) = 0),
          "every transmit descriptor the host's");

   --  nothing received yet
   Take;
   Check (not Got and Back = 0, "nothing while the DMA owns the next");

   --  the DMA writes a frame into descriptor 0
   for B in 0 .. 59 loop
      Rx_Buf (0) (B) := Unsigned_8 (B + 1);
   end loop;
   Rx (0) (0) := Done (64);
   Take;
   Check (Got and Length = 60 and Frame (0) = 1 and Frame (59) = 60,
          "a frame taken whole");
   Check (Back = 1 and (Rx (0) (0) and Own) /= 0 and Rx (0) (2) = Rx_Addr (0),
          "its descriptor given back");
   Check (State.Rx_Next = 1, "the next descriptor next");

   --  an error, a giant and a split ahead of a good frame: all given back
   Rx (1) (0) := Done (60, Rx_ES);
   Rx (2) (0) := Done (1600);
   Rx (3) (0) := Rx_FS or Shift_Left (1536, 16);
   Rx (4) (0) := Done (102);
   Take;
   Check (Got and Length = 98 and Back = 4,
          "three bad descriptors given back, the good frame taken");
   Check (State.Counters.Rx_Errors = 1 and State.Counters.Rx_Too_Long = 1
          and State.Counters.Rx_Split = 1 and State.Counters.Rx_Frames = 2,
          "each counted");
   Check ((for all I in Rx_Index => (Rx (I) (0) and Own) /= 0),
          "every receive descriptor the DMA's again");

   --  around the ring: a frame in each of the next eight
   for N in 1 .. Rx_Count loop
      Rx (State.Rx_Next) (0) := Done (64 + N);
      Take;
      Check (Got and Length = 60 + N, "around the ring, frame" & N'Image);
   end loop;
   Check (State.Rx_Next = 5, "the receive ring wrapped");

   --  a frame shorter than the wire's 60 bytes (an ARP answer of 42 and
   --  its FCS, unpadded as the emulator's network gives it): padded
   for B in 0 .. 49 loop
      Rx_Buf (State.Rx_Next) (B) := 16#AA#;
   end loop;
   Rx (State.Rx_Next) (0) := Done (46);
   Take;
   Check (Got and Length = 60 and Frame (41) = 16#AA# and Frame (42) = 0
          and Frame (59) = 0 and State.Counters.Rx_Padded = 1,
          "a short frame padded with zeros to 60, its FCS not taken");
   Check (State.Rx_Next = 6, "the next after it");

   --  a whole ring of bad descriptors: one call gives each back once
   for I in Rx_Index loop
      Rx (I) (0) := Done (5);
   end loop;
   Take;
   Check (not Got and Back = Rx_Count, "a ring of runts: all given back");

   --  transmit: four frames fill the ring, the fifth is dropped
   for B in 0 .. 99 loop
      Frame (B) := Unsigned_8 (200 - B);
   end loop;
   for N in 1 .. Tx_Count loop
      Put (60 + N);
      Check (Sent, "transmit, frame" & N'Image);
   end loop;
   Check (Tx (0) (1) = 61 and Tx_Buf (0) (0) = 200 and Tx_Buf (3) (63) = 137,
          "the frames in their buffers");
   Put (60);
   Check (not Sent and State.Counters.Tx_Full = 1, "a full ring: dropped");

   --  the DMA sends the first, one with an error: room for one again
   Tx (0) (0) := Tx_TCH or Tx_LS or Tx_FS or Tx_ES;
   Put (70);
   Check (Sent and State.Counters.Tx_Errors = 1 and Tx (0) (1) = 70,
          "the descriptor reused, its error counted");

   --  lengths outside 14 .. 1514
   Tx (1) (0) := Tx_TCH;
   Put (13);
   Check (not Sent, "13 bytes refused");
   Put (1515);
   Check (not Sent, "1515 bytes refused");
   Check (State.Counters.Tx_Refused = 2, "both counted");
   Put (Max_Frame);
   Check (Sent and Tx (1) (1) = 1514, "the largest frame sent");

   --  The emulator's adaptations (ESP32P4_Emu_Net): a datagram of
   --  Net_Box with its checksum cleared, as the emulator's network sends
   --  it, is refused by the partner's Net_Box; the checksum written in
   --  gives back the frame Net_Box made, which the partner takes; the
   --  source port read from the sender's address only
   declare
      use type Net_Box.Count_T;
      use type Net_Wire.Octets;
      A_Config : constant Net_Box.Config_T :=
        (MAC => (2, 0, 0, 0, 0, 1), IP => 16#0A00_0001#, Port => 5000,
         Partners => (1 => (IP => 16#0A00_0002#, Port => 5001,
                            Static => True, MAC => (2, 0, 0, 0, 0, 2)),
                      others => <>),
         Count => 1, others => <>);
      B_Config : constant Net_Box.Config_T :=
        (MAC => (2, 0, 0, 0, 0, 2), IP => 16#0A00_0002#, Port => 5001,
         Partners => (1 => (IP => 16#0A00_0001#, Port => 5000,
                            Static => True, MAC => (2, 0, 0, 0, 0, 1)),
                      others => <>),
         Count => 1, others => <>);
      A, B     : Net_Box.Box_T;
      Made, F  : Net_Ethernet.Frame_T := (others => 0);
      N        : Natural;
      Data     : constant Net_Wire.Octets (1 .. 5) := (1, 2, 3, 4, 5);
      Got      : Boolean;
      From     : Net_Box.Partner_Index;
      Payload  : Net_Wire.Octets (1 .. Net_Box.Max_Payload) :=
        (others => 0);
      Length   : Net_Box.Payload_Length_T;
      Filled   : Unsigned_32 := 0;
      Port     : Unsigned_16;
      Found    : Boolean;
      U        : constant := 15 + 20;  --  the UDP header, IHL 5
   begin
      Net_Box.Start (A, A_Config);
      Net_Box.Start (B, B_Config);
      Net_Box.Send (A, 1, Data, 0, Made, N);
      Check (N >= 14 + 20 + 8 + 5 and then Made (U + 6 .. U + 7) /= (0, 0),
             "Net_Box's datagram with its checksum");
      F := Made;
      F (U + 6 .. U + 7) := (0, 0);
      Net_Box.Receive (B, F (1 .. N), 0, Got, From, Payload, Length);
      Check (not Got and then Net_Box.Counters (B).UDP_No_Sum = 1,
             "the checksum 0 refused by Net_Box");
      ESP32P4_Emu_Net.Fill_UDP_Checksum (F, N, Filled);
      Check (F = Made and then Filled = 1, "the checksum written in");
      Net_Box.Receive (B, F (1 .. N), 0, Got, From, Payload, Length);
      Check (Got and then Length = 5 and then Payload (1 .. 5) = Data,
             "the filled datagram taken");
      ESP32P4_Emu_Net.Fill_UDP_Checksum (F, N, Filled);
      ESP32P4_Emu_Net.Fill_UDP_Checksum (F, N - 1, Filled);
      ESP32P4_Emu_Net.Fill_UDP_Checksum (F, 41, Filled);
      Check (F = Made and then Filled = 1,
             "a checksum present, a cut or a short frame: left alone");
      ESP32P4_Emu_Net.Source_Port (F, N, (10, 0, 0, 1), Port, Found);
      Check (Found and then Port = 5000, "the source port");
      ESP32P4_Emu_Net.Source_Port (F, N, (10, 0, 0, 2), Port, Found);
      Check (not Found and then Port = 0, "not from another address");
      F (13) := 16#86#;
      ESP32P4_Emu_Net.Source_Port (F, N, (10, 0, 0, 1), Port, Found);
      Check (not Found, "not from another ethertype");
   end;

   Ada.Text_IO.Put_Line ("esp32p4_emac_ring_test:" & Checks'Image
                         & " checks," & Failures'Image & " failures");
   if Failures /= 0 then
      Ada.Command_Line.Set_Exit_Status (1);
   end if;
end ESP32P4_EMAC_Ring_Test;
