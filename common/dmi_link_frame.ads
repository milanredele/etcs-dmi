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

--  The frame of the link between the on-board and a DMI, one protocol
--  frame of DMI_Protocol in each, the same at both ends and over any
--  transport. Before its stuffing a link frame is
--
--     dmi      u8   the DMI it is for or from: the cab's end
--     sequence u16  little endian, the sender's count of its frames
--     frame         the protocol frame unchanged: type u8, length u32
--                   little endian, payload
--     check    u32  little endian, DMI_Link_CRC.CRC_32 of all before it
--
--  and on the wire it is COBS-encoded (no byte 0 inside) and ended by a
--  byte 0, the delimiter: a receiver of a byte stream finds the next
--  frame after the next 0 whatever came before it (a cut, a corrupted
--  length, bytes lost), without a reset; a datagram carries one or more
--  whole frames. A frame of up to 247 bytes costs 9 bytes more than its
--  protocol frame (3 + 4 of fields, 1 of COBS, 1 delimiter), one byte
--  more for every further 254.
--
--  The receiver drops a frame whose check fails or that was cut
--  (Corrupted), whose protocol frame's length is not its size
--  (Malformed), larger than its buffer (Oversized), for another DMI
--  (Foreign), whose sequence is not newer than the last one taken
--  (Stale: a repetition or a frame overtaken); it takes a newer one and
--  counts the frames missing before it (Lost), which its user is told
--  with the frame. The sender numbers its frames 0 at its start, then
--  1 .. 65535 and 1 again: 0 is never reused, so a receiver takes a 0 as
--  the sender's restart. A sequence is newer than the last within half
--  of the circle (32767 frames); a receiver that missed more stays
--  behind until its user resets it (the DMI does at the on-board's
--  silence, the restart of a sender does it at the other end). Pure:
--  no I/O, no time, no allocation; never raises on any byte sequence.

with Ada.Streams; use Ada.Streams;
with Interfaces;  use Interfaces;

package DMI_Link_Frame
  with SPARK_Mode
is

   --  dmi and sequence, before the protocol frame
   Head_Length : constant := 3;
   --  the CRC-32 after it
   Check_Length : constant := 4;
   --  type and length of the protocol frame (DMI_Protocol.Header_Length)
   Protocol_Header_Length : constant := 5;
   --  the smallest link frame before stuffing: a protocol frame without
   --  payload
   Min_Raw_Length : constant :=
     Head_Length + Protocol_Header_Length + Check_Length;

   --  The largest protocol frame a link frame carries (the DMI's screen
   --  frames to a test hub are the largest, 300 kB)
   Max_Frame_Length : constant := 1_048_576;

   Delimiter : constant Stream_Element := 0;

   --  The DMI of a frame: decision: 1 the DMI of cab A, 2 that of cab B
   --  (EVC_Position's cab ends); any value is carried, a receiver takes
   --  its own only
   subtype DMI_Id_T is Unsigned_8;

   subtype Sequence_T is Unsigned_16;

   --  The sequence after S: 0 is only the first after a start
   function Next_Sequence (S : Sequence_T) return Sequence_T is
     (if S = Sequence_T'Last then 1 else S + 1);

   --  The bytes on the wire of a frame carrying a protocol frame of
   --  Frame_Length bytes, at most (the delimiter included)
   function Encoded_Max (Frame_Length : Stream_Element_Count)
     return Stream_Element_Count
   is (Frame_Length + Head_Length + Check_Length
       + (Frame_Length + Head_Length + Check_Length) / 254 + 2)
   with Pre => Frame_Length <= Max_Frame_Length;

   ---------------------------------------------------------------------
   --  Sending
   ---------------------------------------------------------------------

   type Sender_T is record
      DMI  : DMI_Id_T := 1;
      Next : Sequence_T := 0;
   end record;

   --  A sender for DMI that starts (its next sequence 0)
   function Start (DMI : DMI_Id_T) return Sender_T is
     (DMI => DMI, Next => 0);

   --  Frame as one link frame at Output (Output'First .. Last), the
   --  sequence advanced; nothing written (Last = Output'First - 1) and
   --  the sequence kept when Frame is larger than Max_Frame_Length or
   --  Output is shorter than Encoded_Max of it
   procedure Encode (S      : in out Sender_T;
                     Frame  : Stream_Element_Array;
                     Output : in out Stream_Element_Array;
                     Last   : out Stream_Element_Offset)
   with Pre => Output'First >= 1
                 and then Output'Last < Stream_Element_Offset'Last / 2
                 and then Frame'First >= 1
                 and then Frame'Last < Stream_Element_Offset'Last / 2,
        Post => Last = Output'First - 1 or else Last in Output'Range;

   ---------------------------------------------------------------------
   --  Receiving
   ---------------------------------------------------------------------

   --  What a receiver counted since its declaration (saturating)
   type Counters_T is record
      Accepted  : Natural := 0;  -- protocol frames handed over
      Corrupted : Natural := 0;  -- the check failed, or cut
      Malformed : Natural := 0;  -- the protocol frame's length wrong
      Oversized : Natural := 0;  -- larger than the receiver's buffer
      Foreign   : Natural := 0;  -- for or from another DMI
      Stale     : Natural := 0;  -- a sequence not newer
      Lost      : Natural := 0;  -- frames missing in the sequence
      Gaps      : Natural := 0;  -- frames taken after missing ones
      Restarts  : Natural := 0;  -- the sender's start seen again
   end record;

   --  The receiving end for one DMI; Capacity is the largest link frame
   --  it takes before stuffing, Capacity_For the largest protocol frame
   subtype Capacity_T is Stream_Element_Count
     range Min_Raw_Length .. Max_Frame_Length + Head_Length + Check_Length;
   type Decoder_T (Capacity : Capacity_T) is private;

   function Capacity_For (Frame_Length : Stream_Element_Count)
     return Capacity_T
   is (Frame_Length + Head_Length + Check_Length)
   with Pre => Frame_Length in Protocol_Header_Length .. Max_Frame_Length;

   --  The DMI whose frames D takes (1 until set)
   procedure Set_DMI (D : in out Decoder_T; DMI : DMI_Id_T);

   --  Forget the frame being received and the last sequence: the next
   --  whole frame is taken whatever its sequence (a new connection, the
   --  other end silent too long)
   procedure Reset (D : in out Decoder_T);

   --  The end of a datagram: a frame begun in it is dropped (Corrupted),
   --  the sequence kept
   procedure End_Of_Datagram (D : in out Decoder_T);

   --  One byte of the transport; Ready when it ended a frame that is
   --  taken: Frame (D) and Lost_Before (D) until the next Push
   procedure Push (D     : in out Decoder_T;
                   Byte  : Stream_Element;
                   Ready : out Boolean);

   --  The protocol frame of the last Push that was Ready
   function Frame (D : Decoder_T) return Stream_Element_Array;

   --  The frames missing just before it (0: none, or the first frame)
   function Lost_Before (D : Decoder_T) return Natural;

   function Counters (D : Decoder_T) return Counters_T;

   --  Every byte of Data pushed, Handle called with each frame taken and
   --  the frames missing just before it
   generic
      with procedure Handle (Frame : Stream_Element_Array; Lost : Natural);
   procedure Feed (D : in out Decoder_T; Data : Stream_Element_Array);

private

   type Decoder_T (Capacity : Capacity_T) is record
      DMI       : DMI_Id_T := 1;
      --  the frame being unstuffed
      Raw       : Stream_Element_Array (1 .. Capacity) := (others => 0);
      Count     : Stream_Element_Count := 0;
      --  bytes left in the current COBS block, 0 before a code byte
      Remaining : Stream_Element := 0;
      --  the block before ended on a byte 0 of the frame
      Zero_Due  : Boolean := False;
      In_Frame  : Boolean := False;
      Overflow  : Boolean := False;
      --  the last sequence taken
      Synced    : Boolean := False;
      Last_Seq  : Sequence_T := 0;
      --  the frame of the last Push that was Ready
      Ready_Last : Stream_Element_Count := 0;
      Lost      : Natural := 0;
      Counts    : Counters_T;
   end record;

end DMI_Link_Frame;
