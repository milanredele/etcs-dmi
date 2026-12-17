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

--  The host test of ESP32P4_Pack (ports/esp32p4/eth), the DMI box's
--  outbox into datagrams: a follower's link end (the box) sends through
--  it to a source's link end (the on-board), which takes every datagram.
--  For each outbox: every whole frame arrives once, in order, whole (its
--  length and its bytes); no datagram is longer than the buffer; each
--  datagram but the last is followed by a frame that did not fit in what
--  was left of it (DMI_Link_Frame.Encoded_Max, the link end's rule); the
--  on-board's end counts nothing corrupted, malformed or lost. The
--  outboxes: frames filling one datagram exactly, the same with one byte
--  more, a frame that would straddle the border, a frame larger than a
--  datagram (dropped, never cut), a cut frame at the end, and 1 to 200
--  frames of mixed lengths against 1472 B (Net_Box.Max_Payload).
--    obj/esp32p4_pack_test

with Ada.Command_Line;
with Ada.Streams;      use Ada.Streams;
with Ada.Text_IO;
with DMI_Link_End;
with DMI_Link_Frame;   use DMI_Link_Frame;
with ESP32P4_Pack;
with Interfaces;       use Interfaces;

procedure ESP32P4_Pack_Test is

   Checks, Failures : Natural := 0;

   procedure Check (OK : Boolean; What : String) is
   begin
      Checks := Checks + 1;
      if not OK then
         Failures := Failures + 1;
         if Failures <= 20 then
            Ada.Text_IO.Put_Line ("FAILED: " & What);
         end if;
      end if;
   end Check;

   Max_Frames : constant := 400;
   type Lengths_T is array (1 .. Max_Frames) of Stream_Element_Count;

   --  what the on-board's end took, in order, numbered in all and in
   --  the outbox under test (from Run_Base)
   Taken     : Natural := 0;
   Run_Base  : Natural := 0;
   Taken_Len : Lengths_T := (others => 0);
   Bad_Bytes : Natural := 0;

   procedure Took (Frame : Stream_Element_Array; Sent_Ms : Unsigned_64) is
      pragma Unreferenced (Sent_Ms);
   begin
      Taken := Taken + 1;
      if Taken - Run_Base <= Max_Frames then
         Taken_Len (Taken - Run_Base) := Frame'Length;
         --  the payload's bytes: the frame's number, then its offsets
         for I in Frame'First + 5 .. Frame'Last loop
            if Frame (I) /= Stream_Element
              ((Taken + Natural (I - Frame'First - 5)) mod 256)
            then
               Bad_Bytes := Bad_Bytes + 1;
            end if;
         end loop;
      end if;
   end Took;

   Lost_Frames : Natural := 0;
   procedure Lost (N : Positive) is
   begin
      Lost_Frames := Lost_Frames + N;
   end Lost;
   procedure Again is null;
   procedure Ignore (Frame : Stream_Element_Array; Sent_Ms : Unsigned_64)
   is null;

   package Board is new DMI_Link_End
     (DMI => 1, Role => Source, Capacity => 4_096,
      Handle => Took, Missed => Lost, Restarted => Again);
   package Box is new DMI_Link_End
     (DMI => 1, Role => Follower, Capacity => 4_096,
      Handle => Ignore, Missed => Lost, Restarted => Again);

   --  the datagrams of one outbox: their lengths and the frames taken
   --  before each
   Datagrams  : Natural := 0;
   Gram_Len   : Lengths_T := (others => 0);
   Gram_First : array (1 .. Max_Frames) of Natural := (others => 0);

   procedure To_Board (Data : Stream_Element_Array) is
   begin
      Datagrams := Datagrams + 1;
      if Datagrams <= Max_Frames then
         Gram_Len (Datagrams) := Data'Length;
         Gram_First (Datagrams) := Taken + 1;
      end if;
      Board.Receive_Datagram (Data);
   end To_Board;

   procedure Pack is new ESP32P4_Pack (Box.Send, To_Board);

   Outbox : Stream_Element_Array (1 .. 64 * 1024);

   --  The protocol frames of Payloads (their payloads' lengths), numbered
   --  from Taken + 1, then Extra bytes of a cut frame, packed into
   --  datagrams of Size; Fit the frames expected sent (the first ones)
   procedure Run (Name     : String;
                  Payloads : Lengths_T;
                  Count    : Natural;
                  Size     : Stream_Element_Count;
                  Fit      : Natural;
                  Grams    : Natural := 0;
                  Extra    : Stream_Element_Count := 0) is
      Last     : Stream_Element_Offset := 0;
      Base     : constant Natural := Taken;
      Datagram : Stream_Element_Array (1 .. Size);
      Frames, Dropped : Natural;
      C0       : constant Counters_T := Board.Counters;
      C1       : Counters_T;
      Greedy, Whole : Boolean := True;
   begin
      Datagrams := 0;
      Run_Base := Base;
      for K in 1 .. Count loop
         Outbox (Last + 1) := 16#41#;
         Outbox (Last + 2) := Stream_Element (Payloads (K) mod 256);
         Outbox (Last + 3) := Stream_Element (Payloads (K) / 256);
         Outbox (Last + 4) := 0;
         Outbox (Last + 5) := 0;
         for I in 1 .. Payloads (K) loop
            Outbox (Last + 5 + I) :=
              Stream_Element ((Base + K + Natural (I - 1)) mod 256);
         end loop;
         Last := Last + 5 + Payloads (K);
      end loop;
      for I in 1 .. Extra loop
         Outbox (Last + I) := 7;
      end loop;
      Last := Last + Extra;
      Bad_Bytes := 0;
      Pack (Outbox (1 .. Last), Datagram, Frames, Dropped);
      C1 := Board.Counters;
      for K in 1 .. Fit loop
         Whole := Whole and then Taken_Len (K) = 5 + Payloads (K);
      end loop;
      for G in 1 .. Datagrams - 1 loop
         --  the frame that opened the next datagram did not fit
         Greedy := Greedy and then Gram_Len (G) <= Size
           and then Gram_Len (G)
             + Encoded_Max (5 + Payloads (Gram_First (G + 1) - Base)) > Size;
      end loop;
      Check (Frames = Fit and then Taken - Base = Fit and then Whole
             and then Bad_Bytes = 0,
             Name & ":" & Frames'Image & " frames sent," & Natural'Image
               (Taken - Base) & " taken whole, of" & Fit'Image);
      Check (Dropped = Count - Fit + (if Extra > 0 then 1 else 0),
             Name & ":" & Dropped'Image & " dropped");
      Check (Greedy and then (Datagrams = 0 or else
                              Gram_Len (Datagrams) <= Size),
             Name & ": every datagram at most" & Size'Image
               & " B, each followed by a frame that did not fit in it");
      Check (Grams = 0 or else Datagrams = Grams,
             Name & ":" & Datagrams'Image & " datagrams, expected"
               & Grams'Image);
      Check (C1.Corrupted = C0.Corrupted and then C1.Malformed = C0.Malformed
             and then Lost_Frames = 0,
             Name & ": nothing corrupted, malformed or lost on the on-board");
   end Run;

   P      : Lengths_T := (others => 0);
   First_Frame : constant Stream_Element_Array (1 .. 6) := (1, 1, 0, 0, 0, 9);
   Start  : Stream_Element_Array (1 .. 64);
   S_Last : Stream_Element_Offset;
   Seed   : Unsigned_32 := 12_345;
begin
   --  the on-board's first frame: a follower sends after it took one
   Board.Start_Sender (1);
   Board.Send (First_Frame, Start, S_Last);
   Box.Receive_Datagram (Start (1 .. S_Last));
   Check (Box.Started, "the box's end sends after the on-board's frame");

   --  three frames whose largest encodings fill 1472 B exactly: one
   --  datagram; the same with one byte more in the last: still whole
   P (1 .. 3) := (400, 500, 0);
   while Encoded_Max (405) + Encoded_Max (505) + Encoded_Max (5 + P (3))
     < 1472
   loop
      P (3) := P (3) + 1;
   end loop;
   Check (Encoded_Max (405) + Encoded_Max (505) + Encoded_Max (5 + P (3))
          = 1472, "three frames' largest encodings sum to 1472");
   Run ("exactly one datagram", P, 3, 1472, Fit => 3, Grams => 1);
   P (3) := P (3) + 1;
   Run ("one byte more", P, 3, 1472, Fit => 3);

   --  a frame that would straddle the border goes whole into the next
   P (1 .. 2) := (1000, 600);
   Run ("a frame across the border", P, 2, 1472, Fit => 2, Grams => 2);

   --  a frame whose largest encoding is the datagram: sent alone; one
   --  byte larger: dropped, never cut
   P (1) := 0;
   while Encoded_Max (5 + P (1)) < 1472 loop
      P (1) := P (1) + 1;
   end loop;
   Run ("a frame of the datagram's size", P, 1, 1472, Fit => 1, Grams => 1);
   P (1) := P (1) + 1;
   Run ("a frame larger than a datagram", P, 1, 1472, Fit => 0, Grams => 0);

   --  a frame cut at the outbox's end: the whole ones sent, it dropped
   P (1 .. 2) := (20, 30);
   Run ("a cut frame at the end", P, 2, 1472, Fit => 2, Grams => 1,
        Extra => 4);

   --  1 to 200 frames of mixed lengths (0 to 299 B of payload)
   for N in 1 .. 200 loop
      for K in 1 .. N loop
         Seed := Seed * 1_103_515_245 + 12_345;
         P (K) := Stream_Element_Count ((Seed / 65_536) mod 300);
      end loop;
      Run (N'Image & " frames", P, N, 1472, Fit => N);
   end loop;

   Ada.Text_IO.Put_Line ("esp32p4_pack_test:" & Natural'Image (Checks)
                         & " checks," & Natural'Image (Failures)
                         & " failures");
   if Failures > 0 then
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
   end if;
end ESP32P4_Pack_Test;
