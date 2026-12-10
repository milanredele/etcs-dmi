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

--  The test of the network layers of ports/net (Net_Wire, Net_Ethernet,
--  Net_ARP, Net_IPv4, Net_UDP, Net_Box) on the host, in four parts:
--
--  Vectors   the RFC 1071 example, a well known IPv4 header and the
--            CRC-32 check value, byte for byte, and the frames' layout
--  Back      three boxes on one segment in memory (a hub: every frame
--            reaches the two others), ARP resolving, payloads of every
--            length 0 .. 1472 both ways, then the same with frames lost,
--            repeated and damaged, with and without the controller's
--            frame check sequence (modelled here: the units leave it to
--            the controller)
--  Fuzz      random, shaped random and damaged frames into Receive
--  Bounds    the largest payload and frame, the table full, the cases
--            each counter is for, the clock wrapping
--
--  Loop      two boxes back to back by Net_Loop, the digest of their
--            frames, which ports/net/qemu/run.sh compares with the target's
--
--  "net_test --dump" prints the frames built here, one a line, for
--  test/tools/net_frames.py, which checks them with an implementation of
--  its own (python3's struct and zlib, independent of these units).
with Ada.Text_IO; use Ada.Text_IO;
with Ada.Command_Line;
with Ada.Strings.Fixed;
with Interfaces; use Interfaces;
with Net_Wire; use Net_Wire;
with Net_Ethernet;
with Net_ARP;
with Net_IPv4;
with Net_UDP;
with Net_Box; use Net_Box;
with Net_Loop;

procedure Net_Test is

   use type Net_IPv4.Verdict_T;

   Dump : constant Boolean :=
     Ada.Command_Line.Argument_Count >= 1
     and then Ada.Command_Line.Argument (1) = "--dump";

   Checks : Natural := 0;
   Failures : Natural := 0;

   procedure Check (Condition : Boolean; What : String) is
   begin
      Checks := Checks + 1;
      if not Condition then
         Failures := Failures + 1;
         Put_Line (Standard_Error, "FAILED: " & What);
      end if;
   end Check;

   function Img (Value : Unsigned_32) return String is
     (Ada.Strings.Fixed.Trim (Unsigned_32'Image (Value), Ada.Strings.Both));

   function Img (Value : Natural) return String is
     (Img (Unsigned_32 (Value)));

   function Img (Value : Count_T) return String is
     (Img (Unsigned_32 (Value)));

   type Natural_Array is array (Positive range <>) of Natural;

   Hex_Digits : constant String := "0123456789abcdef";

   function Hex (Data : Octets) return String is
      Text : String (1 .. 2 * Data'Length);
   begin
      for I in Data'Range loop
         Text (2 * (I - Data'First) + 1) :=
           Hex_Digits (Natural (Data (I) / 16) + 1);
         Text (2 * (I - Data'First) + 2) :=
           Hex_Digits (Natural (Data (I) mod 16) + 1);
      end loop;
      return Text;
   end Hex;

   function Hex (MAC : MAC_T) return String is
     (Hex (Octets (MAC)));

   procedure Emit (Line : String) is
   begin
      if Dump then
         Put_Line (Line);
      end if;
   end Emit;

   --  The frame check sequence of IEEE 802.3 (CRC-32, reflected,
   --  16#EDB88320#), as the controller computes it
   function FCS (Data : Octets) return Unsigned_32 is
      CRC : Unsigned_32 := 16#FFFF_FFFF#;
   begin
      for B of Data loop
         CRC := CRC xor Unsigned_32 (B);
         for K in 1 .. 8 loop
            if (CRC and 1) = 1 then
               CRC := Shift_Right (CRC, 1) xor 16#EDB8_8320#;
            else
               CRC := Shift_Right (CRC, 1);
            end if;
         end loop;
      end loop;
      return not CRC;
   end FCS;

   State : Unsigned_64 := 16#9E37_79B9_7F4A_7C15#;

   function Random return Unsigned_32 is
   begin
      State := State xor Shift_Left (State, 13);
      State := State xor Shift_Right (State, 7);
      State := State xor Shift_Left (State, 17);
      return Unsigned_32 (Shift_Right (State, 32));
   end Random;

   function Below (N : Positive) return Natural is
     (Natural (Random mod Unsigned_32 (N)));

   --  Three boxes: A (an on-board) with the partners B and C (its DMIs)
   MAC_A : constant MAC_T := (16#02#, 16#00#, 16#5E#, 16#10#, 0, 16#01#);
   MAC_B : constant MAC_T := (16#02#, 16#00#, 16#5E#, 16#10#, 0, 16#02#);
   MAC_C : constant MAC_T := (16#02#, 16#00#, 16#5E#, 16#10#, 0, 16#03#);
   MAC_X : constant MAC_T := (16#02#, 16#00#, 16#5E#, 16#10#, 0, 16#09#);
   IP_A : constant IPv4_T := 16#C0A8_0A01#;
   IP_B : constant IPv4_T := 16#C0A8_0A02#;
   IP_C : constant IPv4_T := 16#C0A8_0A03#;
   IP_X : constant IPv4_T := 16#C0A8_0A09#;
   Port_A : constant Unsigned_16 := 5100;
   Port_B : constant Unsigned_16 := 5101;
   Port_C : constant Unsigned_16 := 5102;

   function Config_A (Static : Boolean) return Config_T is
     (MAC => MAC_A, IP => IP_A, Port => Port_A,
      Partners => (1 => (IP_B, Port_B, Static, MAC_B),
                   2 => (IP_C, Port_C, Static, MAC_C),
                   3 => <>),
      Count => 2, Lifetime_Ms => 60_000, Retry_Ms => 1_000);

   function Config_Of
     (MAC : MAC_T; IP : IPv4_T; Port : Unsigned_16; Static : Boolean)
      return Config_T is
     (MAC => MAC, IP => IP, Port => Port,
      Partners => (1 => (IP_A, Port_A, Static, MAC_A), others => <>),
      Count => 1, Lifetime_Ms => 60_000, Retry_Ms => 1_000);

   function Pattern (Length : Natural; Code : Natural; I : Positive)
     return Octet is (Octet ((I * 31 + Length * 7 + Code) mod 256));

   procedure Fill (Data : out Octets; Code : Natural) is
   begin
      for I in Data'Range loop
         Data (I) := Pattern (Data'Length, Code, I - Data'First + 1);
      end loop;
   end Fill;

   function Matches (Data : Octets; Code : Natural) return Boolean is
   begin
      for I in Data'Range loop
         if Data (I) /= Pattern (Data'Length, Code, I - Data'First + 1) then
            return False;
         end if;
      end loop;
      return True;
   end Matches;

   --  The counters of what was refused or dropped, summed
   function Drops (C : Counters_T) return Count_T is
     (C.Held_Dropped + C.Send_Refused + C.Bad_Length + C.Not_For_Us
      + C.Other_Type + C.ARP_Invalid + C.ARP_Static + C.ARP_Conflict
      + C.ARP_Ignored + C.IP_Invalid + C.IP_Checksum + C.IP_Fragment
      + C.IP_Not_For_Us + C.IP_Not_Partner + C.IP_Protocol
      + C.UDP_Invalid + C.UDP_No_Sum + C.UDP_Checksum + C.UDP_Port);

   Frame : Frame_T := (others => 0);
   Length : Natural;
   Payload : Octets (1 .. Max_Payload) := (others => 0);
   Got : Boolean;
   From : Partner_Index;
   Got_Length : Payload_Length_T;

   ---------------------------------------------------------------------

   procedure Vectors is
      RFC_1071 : constant Octets :=
        (16#00#, 16#01#, 16#F2#, 16#03#, 16#F4#, 16#F5#, 16#F6#, 16#F7#);
      Known : constant Octets :=
        (16#45#, 0, 0, 16#73#, 0, 0, 16#40#, 0, 16#40#, 16#11#, 16#B8#,
         16#61#, 16#C0#, 16#A8#, 0, 1, 16#C0#, 16#A8#, 0, 16#C7#);
      Check_Value : constant Octets :=
        (16#31#, 16#32#, 16#33#, 16#34#, 16#35#, 16#36#, 16#37#, 16#38#,
         16#39#);
      Header : Octets (1 .. 16#73#) := (others => 0);
      IP : Net_IPv4.Header_T;
      Verdict : Net_IPv4.Verdict_T;
      A, B : Box_T;
      Request : constant Octets :=
        (16#FF#, 16#FF#, 16#FF#, 16#FF#, 16#FF#, 16#FF#)
        & Octets (MAC_A) & (16#08#, 16#06#, 0, 1, 16#08#, 0, 6, 4, 0, 1)
        & Octets (MAC_A) & (16#C0#, 16#A8#, 16#0A#, 16#01#)
        & (0, 0, 0, 0, 0, 0) & (16#C0#, 16#A8#, 16#0A#, 16#02#)
        & (1 .. 18 => 0);
   begin
      Check (Sum (RFC_1071, 0) = 16#DDF2#, "RFC 1071 3: the sum DDF2");
      Check (Checksum (Sum (RFC_1071, 0)) = 16#220D#,
             "RFC 1071 3: the checksum 220D");
      Net_IPv4.Put (Header, 1, 16#C0A8_0001#, 16#C0A8_00C7#, 17,
                    16#73# - 20, 0);
      Check (Header (1 .. 20) = Known, "the IPv4 header with checksum B861");
      Net_IPv4.Parse (Header, IP, Verdict);
      Check (Verdict = Net_IPv4.Taken and then IP.Payload_First = 21
             and then IP.Payload_Length = 95
             and then IP.Source = 16#C0A8_0001#
             and then IP.Destination = 16#C0A8_00C7#
             and then IP.Protocol = 17, "the IPv4 header parsed back");
      Check (FCS (Check_Value) = 16#CBF4_3926#,
             "the CRC-32 check value CBF43926");
      Emit ("fcs " & Hex (Check_Value) & " " & Img (FCS (Check_Value)));

      --  A dynamic box's first datagram is held and asks by broadcast
      Start (A, Config_A (False));
      Fill (Payload (1 .. 10), 12);
      Send (A, 1, Payload (1 .. 10), 0, Frame, Length);
      Check (Length = 0 and then Counters (A).Held = 1, "held unresolved");
      Take_Frame (A, Frame, Length);
      Check (Length = 60 and then Frame (1 .. 60) = Request,
             "the ARP request's bytes (RFC 826), padded to 60");
      Emit ("arp " & Hex (Frame (1 .. Length)));
      --  B answers it, unicast to A
      Start (B, Config_Of (MAC_B, IP_B, Port_B, False));
      Receive (B, Frame (1 .. Length), 0, Got, From, Payload, Got_Length);
      Take_Frame (B, Frame, Length);
      Check (Length = 60 and then Frame (1 .. 6) = Octets (MAC_A)
             and then Frame (21 .. 22) = (0, 2) and then Resolved (B, 1),
             "the request answered by B, which learnt A");
      Emit ("arp " & Hex (Frame (1 .. Length)));

      --  Datagrams of the lengths around the padding and the bounds
      Start (A, Config_A (True));
      for N of Natural_Array'(0, 1, 17, 18, 19, 100, 1471, 1472) loop
         Fill (Payload (1 .. N), 12);
         Send (A, 1, Payload (1 .. N), 0, Frame, Length);
         Check (Length = Natural'Max (60, 42 + N),
                "a frame of" & N'Image & " bytes of payload");
         Check (Frame (13 .. 14) = (16#08#, 0) and then Frame (1 .. 6)
                = Octets (MAC_B) and then Frame (7 .. 12) = Octets (MAC_A),
                "the Ethernet header of a datagram");
         Emit ("udp " & Hex (MAC_B) & " " & Hex (MAC_A) & " " & Img (IP_A)
               & " " & Img (IP_B) & " " & Img (Natural (Port_A)) & " "
               & Img (Natural (Port_B)) & " "
               & Img (Natural (Counters (A).Sent) - 1) & " "
               & "p" & Hex (Payload (1 .. N)) & " "
               & Hex (Frame (1 .. Length)));
         Emit ("fcs " & Hex (Frame (1 .. Length)) & " "
               & Img (FCS (Frame (1 .. Length))));
      end loop;
   end Vectors;

   ---------------------------------------------------------------------
   --  Back to back: three boxes on a hub in memory

   type Slot_T is record
      Data   : Frame_T := (others => 0);
      Length : Natural := 0;
      From   : Positive := 1;
   end record;

   Queue : array (1 .. 64) of Slot_T;
   Queued : Natural := 0;
   Boxes : array (1 .. 3) of Box_T;
   Now : Time_T := 0;

   type Run_T is record
      Lose, Repeat, Corrupt : Natural := 0;  -- per thousand deliveries
      With_FCS, Damage_ARP, Static : Boolean := False;
   end record;

   type Seen_T is array (1 .. 3, 1 .. 3, 0 .. Max_Payload) of Natural;
   Seen : Seen_T;

   type Stats_T is record
      Deliveries, Lost, Repeated, Damaged, FCS_Dropped : Natural := 0;
      Got_Clean, Got_Damaged, Escaped_Covered, Wrong, Silent : Natural := 0;
      Wrong_Partner : Natural := 0;
   end record;
   Stats : Stats_T;

   --  The box a partner index of a box names
   function Box_Of (Receiver : Positive; P : Partner_Index) return Positive
   is (if Receiver = 1 then P + 1 else 1);

   procedure Push (Data : Octets; From_Box : Positive) is
   begin
      if Queued = Queue'Last then
         raise Program_Error with "the wire's queue is full";
      end if;
      Queued := Queued + 1;
      Queue (Queued).Data (1 .. Data'Length) := Data;
      Queue (Queued).Length := Data'Length;
      Queue (Queued).From := From_Box;
   end Push;

   procedure Drain (B : Positive) is
      Out_Frame : Frame_T := (others => 0);
      N : Natural;
   begin
      loop
         Take_Frame (Boxes (B), Out_Frame, N);
         exit when N = 0;
         Push (Out_Frame (1 .. N), B);
      end loop;
   end Drain;

   procedure Deliver
     (To : Positive; Data : Octets; Sender : Positive; Damage_At : Natural)
   is
      Before : constant Count_T := Drops (Counters (Boxes (To)));
      IPv4 : constant Boolean := Data (13) = 16#08# and then Data (14) = 0;
   begin
      Stats.Deliveries := Stats.Deliveries + 1;
      Receive (Boxes (To), Data, Now, Got, From, Payload, Got_Length);
      if Got then
         if Box_Of (To, From) /= Sender then
            Stats.Wrong_Partner := Stats.Wrong_Partner + 1;
         end if;
         if not Matches (Payload (1 .. Got_Length), 10 * Sender + To) then
            Stats.Wrong := Stats.Wrong + 1;
         elsif Damage_At > 0 then
            Stats.Got_Damaged := Stats.Got_Damaged + 1;
            --  Only the source MAC and the padding are covered by no
            --  checksum of the layers
            if Damage_At not in 7 .. 12
              and then Damage_At <= 42 + Got_Length
            then
               Stats.Escaped_Covered := Stats.Escaped_Covered + 1;
            end if;
         else
            Stats.Got_Clean := Stats.Got_Clean + 1;
         end if;
         Seen (Sender, To, Got_Length) := Seen (Sender, To, Got_Length) + 1;
      elsif IPv4 and then Drops (Counters (Boxes (To))) = Before then
         Stats.Silent := Stats.Silent + 1;
      end if;
      Drain (To);
   end Deliver;

   procedure Transmit (Slot : Slot_T; Run : Run_T) is
      Copy : Frame_T;
      Damage_At : Natural;
      IPv4 : constant Boolean := Slot.Data (13) = 16#08#
                                 and then Slot.Data (14) = 0;
   begin
      for To in Boxes'Range loop
         if To = Slot.From then
            null;
         elsif Below (1000) < Run.Lose then
            Stats.Lost := Stats.Lost + 1;
         else
            Copy := Slot.Data;
            Damage_At := 0;
            if (IPv4 or else Run.Damage_ARP) and then Below (1000) < Run.Corrupt
            then
               Damage_At := 1 + Below (Slot.Length);
               Copy (Damage_At) :=
                 Copy (Damage_At) xor Octet (1 + Below (255));
               Stats.Damaged := Stats.Damaged + 1;
            end if;
            if Run.With_FCS and then Damage_At > 0
              and then FCS (Copy (1 .. Slot.Length))
                       /= FCS (Slot.Data (1 .. Slot.Length))
            then
               Stats.FCS_Dropped := Stats.FCS_Dropped + 1;
            else
               Deliver (To, Copy (1 .. Slot.Length), Slot.From, Damage_At);
               if Below (1000) < Run.Repeat then
                  Stats.Repeated := Stats.Repeated + 1;
                  Deliver (To, Copy (1 .. Slot.Length), Slot.From, Damage_At);
               end if;
            end if;
         end if;
      end loop;
   end Transmit;

   procedure Pump (Run : Run_T) is
      Slot : Slot_T;
   begin
      while Queued > 0 loop
         Slot := Queue (1);
         Queue (1 .. Queued - 1) := Queue (2 .. Queued);
         Queued := Queued - 1;
         Transmit (Slot, Run);
      end loop;
   end Pump;

   procedure Send_One (Sender : Positive; P : Partner_Index; Size : Natural;
                       Run : Run_T) is
      Data : Octets (1 .. Size);
      Out_Frame : Frame_T := (others => 0);
      N : Natural;
   begin
      Fill (Data, 10 * Sender + Box_Of (Sender, P));
      Send (Boxes (Sender), P, Data, Now, Out_Frame, N);
      if N > 0 then
         Push (Out_Frame (1 .. N), Sender);
      end if;
      Drain (Sender);
      Pump (Run);
   end Send_One;

   procedure Back_To_Back (Name : String; Run : Run_T) is
      Clean : constant Boolean :=
        Run.Lose = 0 and then Run.Repeat = 0 and then Run.Corrupt = 0;
      Crossed : Natural := 0;
   begin
      Stats := (others => <>);
      Seen := (others => (others => (others => 0)));
      Start (Boxes (1), Config_A (Run.Static));
      Start (Boxes (2), Config_Of (MAC_B, IP_B, Port_B, Run.Static));
      Start (Boxes (3), Config_Of (MAC_C, IP_C, Port_C, Run.Static));
      Now := Time_T'Last - 5_000;  -- the clock wraps during the run
      for Size in 0 .. Max_Payload loop
         Now := Now + 50;
         Send_One (1, 1, Size, Run);
         Send_One (2, 1, Size, Run);
         if Size mod 8 = 0 then
            Send_One (1, 2, Size, Run);
            Send_One (3, 1, Size, Run);
         end if;
      end loop;
      for Size in 0 .. Max_Payload loop
         if Seen (1, 2, Size) > 0 and then Seen (2, 1, Size) > 0 then
            Crossed := Crossed + 1;
         end if;
      end loop;
      Check (Stats.Wrong = 0, Name & ": no wrong payload");
      Check (Stats.Wrong_Partner = 0, Name & ": no wrong partner");
      Check (Stats.Escaped_Covered = 0,
             Name & ": a damaged frame yields only through its source MAC"
             & " or its padding");
      Check (Stats.Silent = 0, Name & ": every datagram dropped counted");
      if Run.With_FCS then
         Check (Stats.Got_Damaged = 0, Name & ": the FCS drops the damage");
      end if;
      if Clean then
         Check (Crossed = Max_Payload + 1, Name & ": every length both ways");
         for Size in 0 .. Max_Payload loop
            if Seen (1, 2, Size) /= 1 or else Seen (2, 1, Size) /= 1
              or else (Size mod 8 = 0
                       and then (Seen (1, 3, Size) /= 1
                                 or else Seen (3, 1, Size) /= 1))
            then
               Check (False, Name & ": length" & Size'Image & " once");
            end if;
         end loop;
         if Run.Static then
            Check (Counters (Boxes (1)).ARP_Requests = 0
                   and then Counters (Boxes (1)).Held = 0,
                   Name & ": static, never asked, nothing held");
         else
            --  Two first requests, then the re-asking after the lifetime
            Check (Counters (Boxes (1)).Held = 2
                   and then Counters (Boxes (1)).Released = 2
                   and then Counters (Boxes (1)).ARP_Requests >= 3,
                   Name & ": two held and released, asked again when aged");
         end if;
      else
         Check (Crossed > (Max_Payload + 1) * 3 / 4,
                Name & ": most lengths cross both ways");
      end if;
      Put_Line ("net_test: " & Name & ": deliveries "
                & Img (Stats.Deliveries) & ", crossed both ways "
                & Img (Crossed) & ", lost " & Img (Stats.Lost)
                & ", repeated " & Img (Stats.Repeated) & ", damaged "
                & Img (Stats.Damaged) & ", dropped by the FCS "
                & Img (Stats.FCS_Dropped) & ", taken damaged (source MAC or"
                & " padding) " & Img (Stats.Got_Damaged) & ", requests "
                & Img (Counters (Boxes (1)).ARP_Requests) & ", held dropped "
                & Img (Counters (Boxes (1)).Held_Dropped
                       + Counters (Boxes (2)).Held_Dropped)
                & ", IP checksum " & Img (Counters (Boxes (1)).IP_Checksum
                                          + Counters (Boxes (2)).IP_Checksum)
                & ", UDP checksum "
                & Img (Counters (Boxes (1)).UDP_Checksum
                       + Counters (Boxes (2)).UDP_Checksum));
   end Back_To_Back;

   ---------------------------------------------------------------------

   procedure Fuzz is
      A : Box_T;
      Pool : Frame_T := (others => 0);
      Original : Octets (1 .. Max_Payload);
      B : Box_T;
      Junk : Frame_T;
      N, Pool_Length : Natural;
      Random_Taken, Shaped_Taken, Raised : Natural := 0;
      Damaged_Right, Wrong_One, Wrong_Many, Damaged_Runs : Natural := 0;
      Runs : constant := 200_000;
   begin
      Start (A, Config_A (True));
      Start (B, Config_Of (MAC_B, IP_B, Port_B, True));
      for I in 1 .. Runs loop
         begin
            for J in Junk'Range loop
               Junk (J) := Octet (Random and 16#FF#);
            end loop;
            N := Below (Junk'Length + 100);
            if N > Junk'Length then
               N := Junk'Length;
            end if;
            Receive (A, Junk (1 .. N), Time_T (I), Got, From, Payload,
                     Got_Length);
            if Got then
               Random_Taken := Random_Taken + 1;
            end if;
            --  Shaped: for A, of a type taken, an IPv4 header's start
            Junk (1 .. 6) := Octets (MAC_A);
            Junk (13 .. 14) := (if I mod 2 = 0 then (16#08#, 0)
                                else (16#08#, 16#06#));
            Junk (15) := 16#45#;
            Junk (24) := 17;
            Junk (27 .. 30) := (16#C0#, 16#A8#, 16#0A#, 16#02#);
            Junk (31 .. 34) := (16#C0#, 16#A8#, 16#0A#, 16#01#);
            N := 60 + Below (Junk'Length - 59);
            Junk (17 .. 18) :=
              (Octet ((N - 14) / 256), Octet ((N - 14) mod 256));
            Receive (A, Junk (1 .. N), Time_T (I), Got, From, Payload,
                     Got_Length);
            if Got then
               Shaped_Taken := Shaped_Taken + 1;
            end if;
            --  Damaged: a datagram from B with one to four bytes changed
            Pool_Length := Below (Max_Payload + 1);
            Fill (Original (1 .. Pool_Length), I mod 200);
            Send (B, 1, Original (1 .. Pool_Length), 0, Pool, N);
            declare
               Changes : constant Positive := 1 + Below (4);
            begin
               for K in 1 .. Changes loop
                  declare
                     At_Index : constant Positive := 1 + Below (N);
                  begin
                     Pool (At_Index) :=
                       Pool (At_Index) xor Octet (1 + Below (255));
                  end;
               end loop;
               Damaged_Runs := Damaged_Runs + 1;
               Receive (A, Pool (1 .. N), Time_T (I), Got, From, Payload,
                        Got_Length);
               if Got then
                  if Got_Length = Pool_Length
                    and then Payload (1 .. Got_Length)
                             = Original (1 .. Pool_Length)
                  then
                     Damaged_Right := Damaged_Right + 1;
                  elsif Changes = 1 then
                     Wrong_One := Wrong_One + 1;
                  else
                     Wrong_Many := Wrong_Many + 1;
                  end if;
               end if;
            end;
         exception
            when others =>
               Raised := Raised + 1;
         end;
      end loop;
      Check (Raised = 0, "fuzz: raised 0");
      Check (Random_Taken = 0, "fuzz: no random frame taken");
      Check (Shaped_Taken = 0, "fuzz: no shaped random frame taken");
      Check (Wrong_One = 0, "fuzz: one byte changed never yields a wrong"
             & " payload");
      Put_Line ("net_test: fuzz:" & Runs'Image & " random,"
                & Runs'Image & " shaped," & Damaged_Runs'Image
                & " damaged frames; raised" & Raised'Image
                & ", taken: random" & Random_Taken'Image & ", shaped"
                & Shaped_Taken'Image & ", damaged with the right payload"
                & Damaged_Right'Image & ", with a wrong payload (one byte)"
                & Wrong_One'Image & ", (two to four bytes, the checksums'"
                & " limit, the FCS's job)" & Wrong_Many'Image);
   end Fuzz;

   ---------------------------------------------------------------------
   --  Bounds and the cases of each counter

   --  A datagram built field by field: Head_Words the IHL, Flags the
   --  flags and offset, Zero_Sum a UDP checksum of 0
   subtype Raw_T is Octets (1 .. 1600);

   procedure Raw
     (Data         : out Raw_T;
      N            : out Natural;
      Size         : Natural;
      Head_Words   : Natural := 5;
      Flags        : Unsigned_16 := 16#4000#;
      Protocol     : Octet := 17;
      TTL          : Octet := 64;
      Source       : IPv4_T := IP_B;
      Destination  : IPv4_T := IP_A;
      Source_Port  : Unsigned_16 := Port_B;
      Target_Port  : Unsigned_16 := Port_A;
      Zero_Sum     : Boolean := False;
      Target_MAC   : MAC_T := MAC_A)
   is
      Head : constant Natural := 4 * Head_Words;
      U : constant Positive := 15 + Head;
   begin
      Data := (others => 0);
      Fill (Data (U + 8 .. U + 7 + Size), 21);
      Net_UDP.Put (Data, U, Source, Destination, Source_Port, Target_Port,
                   Size);
      if Zero_Sum then
         Data (U + 6 .. U + 7) := (0, 0);
      end if;
      Data (15) := 16#40# + Octet (Head_Words);
      Put_16 (Data, 17, Unsigned_16 (Head + 8 + Size));
      Put_16 (Data, 21, Flags);
      Data (23) := TTL;
      Data (24) := Protocol;
      Put_32 (Data, 27, Source);
      Put_32 (Data, 31, Destination);
      for I in 35 .. 14 + Head loop
         Data (I) := 1;  -- options: no operation
      end loop;
      Put_16 (Data, 25, Checksum (Sum (Data (15 .. 14 + Head), 0)));
      Data (1 .. 6) := Octets (Target_MAC);
      Data (7 .. 12) := Octets (MAC_B);
      Data (13 .. 14) := (16#08#, 0);
      N := Natural'Max (60, 14 + Head + 8 + Size);
   end Raw;

   procedure Bounds is
      A : Box_T;
      Raw_Frame : Raw_T;
      N : Natural;
      Big : constant Octets (1 .. Max_Payload + 1) := (others => 7);

      --  Receive the raw frame; Expect_Got and the counter that moved
      procedure Try (What : String; Expect_Got : Boolean;
                     Counter : access function (C : Counters_T)
                                         return Count_T) is
         Before : constant Count_T := Counter (Counters (A));
      begin
         Receive (A, Raw_Frame (1 .. N), Now, Got, From, Payload,
                  Got_Length);
         Check (Got = Expect_Got
                and then Counter (Counters (A)) = Before + 1, What);
      end Try;

      function Taken (C : Counters_T) return Count_T is (C.Taken);
      function Fragment (C : Counters_T) return Count_T is (C.IP_Fragment);
      function No_Sum (C : Counters_T) return Count_T is (C.UDP_No_Sum);
      function Port (C : Counters_T) return Count_T is (C.UDP_Port);
      function Protocol (C : Counters_T) return Count_T is (C.IP_Protocol);
      function Not_Ours (C : Counters_T) return Count_T is (C.IP_Not_For_Us);
      function Stranger (C : Counters_T) return Count_T is
        (C.IP_Not_Partner);
      function IP_Sum (C : Counters_T) return Count_T is (C.IP_Checksum);
      function UDP_Sum (C : Counters_T) return Count_T is (C.UDP_Checksum);
      function Invalid (C : Counters_T) return Count_T is (C.IP_Invalid);
      function UDP_Invalid (C : Counters_T) return Count_T is
        (C.UDP_Invalid);
      function Not_For_Us (C : Counters_T) return Count_T is (C.Not_For_Us);
      function Other (C : Counters_T) return Count_T is (C.Other_Type);
      function Bad_Length (C : Counters_T) return Count_T is (C.Bad_Length);
      function Ignored (C : Counters_T) return Count_T is (C.ARP_Ignored);
      function Answered (C : Counters_T) return Count_T is (C.ARP_Answered);
      function Conflict (C : Counters_T) return Count_T is (C.ARP_Conflict);
      function Static (C : Counters_T) return Count_T is (C.ARP_Static);
      function Learnt (C : Counters_T) return Count_T is (C.ARP_Learnt);
      function ARP_Invalid_Count (C : Counters_T) return Count_T is
        (C.ARP_Invalid);

      procedure ARP_Frame (Operation : Net_ARP.Operation_T;
                           Sender_MAC : MAC_T; Sender_IP : IPv4_T;
                           Target_IP : IPv4_T) is
      begin
         Raw_Frame := (others => 0);
         Net_ARP.Put (Raw_Frame, 15, (Operation, Sender_MAC, Sender_IP,
                                      Zero_MAC, Target_IP));
         Raw_Frame (1 .. 6) := Octets (Broadcast_MAC);
         Raw_Frame (7 .. 12) := Octets (Sender_MAC);
         Raw_Frame (13 .. 14) := (16#08#, 16#06#);
         N := 60;
      end ARP_Frame;
   begin
      Now := 0;
      Start (A, Config_A (True));
      --  The largest payload, one too many, no such partner
      Send (A, 1, Big (1 .. Max_Payload), Now, Frame, Length);
      Check (Length = Net_Ethernet.Max_Frame, "1472 bytes: a frame of 1514");
      Send (A, 1, Big, Now, Frame, Length);
      Check (Length = 0 and then Counters (A).Send_Refused = 1,
             "1473 bytes refused");
      Send (A, 3, Big (1 .. 1), Now, Frame, Length);
      Send (A, 4, Big (1 .. 1), Now, Frame, Length);
      Check (Length = 0 and then Counters (A).Send_Refused = 3,
             "partners 3 (not configured) and 4 (beyond the table) refused");

      --  The receiving cases
      Raw (Raw_Frame, N, 1472);
      Try ("the largest datagram taken", True, Taken'Access);
      Check (Got_Length = 1472 and then Matches (Payload (1 .. 1472), 21),
             "the largest datagram's payload");
      Raw (Raw_Frame, N, 30);
      Raw_Frame (N + 1) := 0;
      N := N + 1;
      Raw_Frame (N) := 0;
      Try ("bytes after the datagram ignored", True, Taken'Access);
      Raw (Raw_Frame, N, 30, Head_Words => 6);
      Try ("options skipped by the header's length", True, Taken'Access);
      Check (Got_Length = 30 and then Matches (Payload (1 .. 30), 21),
             "the payload after the options");
      Raw (Raw_Frame, N, 30, TTL => 0);
      Try ("a time to live of 0 taken (RFC 1122 3.2.1.7)", True,
           Taken'Access);
      Raw (Raw_Frame, N, 0);
      Try ("an empty payload taken", True, Taken'Access);
      Raw (Raw_Frame, N, 30, Flags => 16#6000#);
      Try ("more fragments: dropped", False, Fragment'Access);
      Raw (Raw_Frame, N, 30, Flags => 16#0010#);
      Try ("a fragment's offset: dropped", False, Fragment'Access);
      Raw (Raw_Frame, N, 30, Zero_Sum => True);
      Try ("a UDP checksum of 0: dropped", False, No_Sum'Access);
      Raw (Raw_Frame, N, 30, Target_Port => 5999);
      Try ("another port: dropped", False, Port'Access);
      Raw (Raw_Frame, N, 30, Source_Port => 5999);
      Try ("from another port of the partner: dropped", False, Port'Access);
      Raw (Raw_Frame, N, 30, Protocol => 1);
      Try ("ICMP: dropped, not answered", False, Protocol'Access);
      Raw (Raw_Frame, N, 30, Destination => IP_X);
      Try ("for another address: dropped", False, Not_Ours'Access);
      Raw (Raw_Frame, N, 30, Source => IP_X);
      Try ("from a station not a partner: dropped", False, Stranger'Access);
      Raw (Raw_Frame, N, 30);
      Raw_Frame (23) := Raw_Frame (23) + 1;
      Try ("a header's checksum wrong: dropped", False, IP_Sum'Access);
      Raw (Raw_Frame, N, 30);
      Raw_Frame (50) := Raw_Frame (50) + 1;
      Try ("a payload changed: dropped", False, UDP_Sum'Access);
      Raw (Raw_Frame, N, 30);
      Raw_Frame (15) := 16#65#;
      Try ("version 6: dropped", False, Invalid'Access);
      Raw (Raw_Frame, N, 30);
      Put_16 (Raw_Frame, 17, 1500);
      Put_16 (Raw_Frame, 25, 0);
      Put_16 (Raw_Frame, 25, Checksum (Sum (Raw_Frame (15 .. 34), 0)));
      Try ("a total length beyond the frame: dropped", False,
           Invalid'Access);
      Raw (Raw_Frame, N, 30);
      Put_16 (Raw_Frame, 17, 20 + 8 + 20);
      Put_16 (Raw_Frame, 25, 0);
      Put_16 (Raw_Frame, 25, Checksum (Sum (Raw_Frame (15 .. 34), 0)));
      Try ("a UDP length beyond the IP payload's: dropped", False,
           UDP_Invalid'Access);
      Raw (Raw_Frame, N, 30, Target_MAC => MAC_X);
      Try ("another MAC: dropped", False, Not_For_Us'Access);
      Raw (Raw_Frame, N, 30, Target_MAC => Broadcast_MAC);
      Try ("a broadcast datagram: dropped", False, Not_For_Us'Access);
      Raw (Raw_Frame, N, 30);
      Raw_Frame (13 .. 14) := (16#86#, 16#DD#);
      Try ("IPv6: dropped", False, Other'Access);
      Raw (Raw_Frame, N, 0);
      N := 59;
      Try ("a runt of 59: dropped", False, Bad_Length'Access);
      Raw (Raw_Frame, N, 1472);
      N := 1515;
      Try ("a frame of 1515: dropped", False, Bad_Length'Access);

      --  ARP: a stranger asking is answered, not learnt; a conflict; a
      --  static partner's MAC kept; the table never grows
      ARP_Frame (Net_ARP.Request, MAC_X, IP_X, IP_A);
      Try ("a stranger's request answered", False, Answered'Access);
      Take_Frame (A, Frame, Length);
      Check (Length = 60 and then Frame (1 .. 6) = Octets (MAC_X)
             and then Frame (21 .. 22) = (0, 2)
             and then Frame (23 .. 28) = Octets (MAC_A),
             "the answer to the stranger, unicast, a reply");
      Emit ("arp " & Hex (Frame (1 .. Length)));
      ARP_Frame (Net_ARP.Request, MAC_X, IP_X, IP_B);
      Try ("a stranger's request for another: ignored", False,
           Ignored'Access);
      ARP_Frame (Net_ARP.Reply, MAC_X, IP_A, IP_A);
      Try ("a station claiming our address: counted", False,
           Conflict'Access);
      ARP_Frame (Net_ARP.Reply, MAC_X, IP_B, IP_A);
      Try ("a static partner's MAC contradicted: kept", False,
           Static'Access);
      Send (A, 1, Big (1 .. 1), Now, Frame, Length);
      Check (Length > 0 and then Frame (1 .. 6) = Octets (MAC_B),
             "the static MAC still used");
      ARP_Frame (Net_ARP.Reply, Broadcast_MAC, IP_B, IP_A);
      Try ("a group sender MAC refused", False, ARP_Invalid_Count'Access);

      --  Dynamic: gratuitous ARP of a partner learnt; ageing over the
      --  clock's wrap; the retry over the wrap
      Start (A, Config_A (False));
      Now := Time_T'Last - 99;
      ARP_Frame (Net_ARP.Request, MAC_B, IP_B, IP_B);
      Try ("a partner's gratuitous ARP learnt", False, Learnt'Access);
      Check (Resolved (A, 1), "partner 1 resolved");
      Take_Frame (A, Frame, Length);
      Check (Length = 0, "a gratuitous ARP not answered");
      Now := 50;
      Send (A, 1, Big (1 .. 1), Now, Frame, Length);
      Take_Frame (A, Frame, Length);
      Check (Length = 0, "150 ms after the wrap: not aged");
      Now := 59_899;
      Send (A, 1, Big (1 .. 1), Now, Frame, Length);
      Take_Frame (A, Frame, Length);
      Check (Length = 0, "59999 ms over the wrap: not aged");
      Now := Now + 1;
      Send (A, 1, Big (1 .. 1), Now, Frame, Length);
      Check (Length > 0, "an aged MAC still used");
      Take_Frame (A, Frame, Length);
      Check (Length = 60 and then Frame (21 .. 22) = (0, 1),
             "60000 ms over the wrap: asked again");
      Now := Now + 999;
      Send (A, 1, Big (1 .. 1), Now, Frame, Length);
      Take_Frame (A, Frame, Length);
      Check (Length = 0, "not asked again within the second");
      Now := Now + 1;
      Send (A, 1, Big (1 .. 1), Now, Frame, Length);
      Take_Frame (A, Frame, Length);
      Check (Length = 60, "asked again after the second");
      Now := Time_T'Last - 499;
      Send (A, 2, Big (1 .. 5), Now, Frame, Length);
      Send (A, 2, Big (1 .. 6), Now, Frame, Length);
      Check (Counters (A).Held_Dropped = 1, "a newer held payload replaces");
      Take_Frame (A, Frame, Length);
      Check (Length = 60, "partner 2 asked");
      Now := 499;
      Send (A, 2, Big (1 .. 6), Now, Frame, Length);
      Take_Frame (A, Frame, Length);
      Check (Length = 0, "999 ms over the wrap: not asked again");
      Now := 500;
      Send (A, 2, Big (1 .. 6), Now, Frame, Length);
      Take_Frame (A, Frame, Length);
      Check (Length = 60, "1000 ms over the wrap: asked again");
      ARP_Frame (Net_ARP.Reply, MAC_C, IP_C, IP_A);
      Try ("partner 2's answer learnt", False, Learnt'Access);
      Take_Frame (A, Frame, Length);
      Check (Length = 60 and then Frame (1 .. 6) = Octets (MAC_C)
             and then Frame (17) = 0 and then Frame (18) = 20 + 8 + 6,
             "the held payload sent on the answer");
      Take_Frame (A, Frame, Length);
      Check (Length = 0, "nothing more owed");
   end Bounds;

   Loop_Result : Net_Loop.Result_T;

begin
   Vectors;
   if Dump then
      return;
   end if;
   --  Two boxes back to back, as under QEMU (ports/net/qemu/run.sh)
   Net_Loop.Run (Loop_Result);
   Check (Loop_Result.Crossed = Net_Loop.Expected
          and then Loop_Result.Wrong = 0, "the loop: every length both ways");
   Put_Line ("net_test: loop " & Net_Loop.Image (Loop_Result));
   Back_To_Back ("dynamic, clean", (Static => False, others => <>));
   Back_To_Back ("static, clean", (Static => True, others => <>));
   Back_To_Back ("dynamic, lost, repeated, damaged datagrams, no FCS",
                 (Lose => 20, Repeat => 20, Corrupt => 50, others => <>));
   Back_To_Back ("dynamic, lost, repeated, every frame damaged, FCS",
                 (Lose => 20, Repeat => 20, Corrupt => 50, With_FCS => True,
                  Damage_ARP => True, Static => False));
   Fuzz;
   Bounds;
   Put_Line ("net_test:" & Checks'Image & " checks," & Failures'Image
             & " failed");
   if Failures > 0 then
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
   end if;
end Net_Test;
