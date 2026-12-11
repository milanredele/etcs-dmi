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
--     epoch    u32  little endian, the source's start (below); 0 in a
--                   follower's start request
--     sequence u16  little endian, the sender's count of its frames in
--                   the epoch, from 0
--     time     u32  little endian, the source's time in milliseconds
--                   when the frame was made (wrapping); in a follower's
--                   frame the time of the newest frame of the source it
--                   took (an echo; 0 before any)
--     frame         the protocol frame unchanged: type u8, length u32
--                   little endian, payload
--     check    u32  little endian, DMI_Link_CRC.CRC_32 of all before it
--
--  and on the wire it is COBS-encoded (no byte 0 inside) and ended by a
--  byte 0, the delimiter: a receiver of a byte stream finds the next
--  frame after the next 0 whatever came before it (a cut, a corrupted
--  length, bytes lost), without a reset; a datagram carries one or more
--  whole frames. A frame of up to 239 bytes costs 17 bytes more than its
--  protocol frame (11 + 4 of fields, 1 of COBS, 1 delimiter), one byte
--  more for every further 254.
--
--  One clock source, the on-board's: the two ends have two roles. The
--  source (the on-board's end, one per DMI) has the epoch: its host
--  gives one at every start, newer than at the one before (on a PC the
--  wall clock in tenths of a second, on the board a count kept without
--  power), and the source steps it by one (0 skipped) at every start
--  request of its follower. The follower (a DMI's end) has no epoch and
--  no clock of its own: it sends in the epoch of the source it adopted,
--  from sequence 0 in each, and before it has one only its start
--  request (DMI_Link_End).
--
--  Every receiver drops a frame whose check fails or that was cut
--  (Corrupted), whose protocol frame's length is not its size
--  (Malformed), larger than its buffer (Oversized), for another DMI
--  (Foreign). Then by role:
--  - the source's receiver takes a frame of its current epoch with a
--    newer sequence (the first one of the epoch whatever its sequence),
--    counting the frames missing before it (Lost), and a frame of epoch
--    0, a follower's start request: taken, told (Start_Before), the
--    source's epoch stepped; it drops every other epoch (Stale: older or
--    newer, a copy from before a start request). Its receiving sequence
--    is new whenever its epoch is (Set_Epoch, the step): the invariant
--    the design rests on, a follower being new in every epoch it adopts;
--  - the follower's receiver takes a frame of a newer epoch as the
--    source's restart (told, Restart_Before, the frames of the epoch
--    before it counted Lost), a newer sequence of the same epoch as the
--    source's, and drops an older epoch or a sequence not newer (Stale:
--    a repetition, a frame overtaken, a copy from before a restart).
--  Epochs and sequences are compared on their circle: newer within half
--  of it (2**31 starts, 32767 frames); a receiver that missed more
--  frames of one epoch stays behind until its user resets it (the DMI
--  does at the on-board's silence): the next frame of the epoch is then
--  taken whatever its sequence. Nothing is forgotten on silence but the
--  sequence. A source whose host gives an epoch not newer than one its
--  follower holds (a PC's clock set back, or an on-board restarted on a
--  PC within as many tenths of a second as its DMI's starts stepped the
--  epoch) is dropped by that follower as stale; on the board the count
--  is kept when the epoch steps. Pure: no I/O, no clock, no allocation;
--  never raises on any byte sequence.

with Ada.Streams; use Ada.Streams;
with Interfaces;  use Interfaces;

package DMI_Link_Frame
  with SPARK_Mode
is

   --  the frame conditions on the epoch name a value before the call
   --  inside a condition (Push, Set_Epoch, Judge)
   pragma Unevaluated_Use_Of_Old (Allow);

   --  dmi, epoch, sequence and time, before the protocol frame
   Head_Length : constant := 11;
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

   --  The sender's start (the host's value, see the header)
   subtype Epoch_T is Unsigned_32;

   --  The sender's time in milliseconds, wrapping
   subtype Time_T is Unsigned_32;

   --  The epoch of a follower's frames before it has one: its start
   --  request
   No_Epoch : constant Epoch_T := 0;

   --  The source's epoch after E, No_Epoch skipped
   function Next_Epoch (E : Epoch_T) return Epoch_T is
     (if E = Epoch_T'Last then 1 else E + 1)
   with Post => Next_Epoch'Result /= No_Epoch;

   --  The roles of the two ends (see the header)
   type Role_T is (Source, Follower);

   --  A is newer than B on the circle of epochs (within half of it)
   function Newer_Epoch (A, B : Epoch_T) return Boolean is
     (A - B in 1 .. 2**31 - 1);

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
      DMI   : DMI_Id_T := 1;
      Epoch : Epoch_T := 0;
      Next  : Sequence_T := 0;
      Time  : Time_T := 0;
   end record;

   --  A sender for DMI that starts in Epoch (its next sequence 0)
   function Start (DMI : DMI_Id_T; Epoch : Epoch_T) return Sender_T is
     (DMI => DMI, Epoch => Epoch, Next => 0, Time => 0);

   --  The sender's time written into its next frames
   procedure Set_Time (S : in out Sender_T; Ms : Time_T)
   with Post => S.Time = Ms and then S.Epoch = S.Epoch'Old
                  and then S.Next = S.Next'Old and then S.DMI = S.DMI'Old;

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
      Stale     : Natural := 0;  -- an older epoch, a sequence not newer
      Lost      : Natural := 0;  -- frames missing in the sequence
      Gaps      : Natural := 0;  -- frames taken after missing ones
      Restarts  : Natural := 0;  -- frames of a newer epoch taken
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

   --  The role of D's end (Follower until set)
   procedure Set_Role (D : in out Decoder_T; Role : Role_T)
   with Post => Role_Of (D) = Role;

   function Role_Of (D : Decoder_T) return Role_T;

   --  The newest epoch taken (a follower), the current one (a source)
   function Epoch_Of (D : Decoder_T) return Epoch_T;

   --  An epoch is known: a frame taken (a follower), Set_Epoch (a source)
   function Has_Epoch (D : Decoder_T) return Boolean;

   --  A sequence was taken in the epoch: the next frame of it must be
   --  newer
   function In_Sequence (D : Decoder_T) return Boolean;

   --  A source's epoch E (No_Epoch read as 1), its receiving sequence new
   procedure Set_Epoch (D : in out Decoder_T; E : Epoch_T)
   with Post => Role_Of (D) = Role_Of (D)'Old
                  and then Has_Epoch (D) and then Epoch_Of (D) /= No_Epoch
                  and then not In_Sequence (D);

   --  Forget the frame being received and the last sequence, not the
   --  epoch: the next whole frame of that epoch or a newer one is taken
   --  whatever its sequence (a new connection, the other end silent too
   --  long)
   procedure Reset (D : in out Decoder_T);

   --  The end of a datagram: a frame begun in it is dropped (Corrupted),
   --  the sequence kept
   procedure End_Of_Datagram (D : in out Decoder_T);

   --  One byte of the transport; Ready when it ended a frame that is
   --  taken: Frame (D) and Lost_Before (D) until the next Push
   procedure Push (D     : in out Decoder_T;
                   Byte  : Stream_Element;
                   Ready : out Boolean)
   with Post => Role_Of (D) = Role_Of (D)'Old
                  and then (if Role_Of (D) = Source
                              and then Epoch_Of (D) /= Epoch_Of (D)'Old
                            then not In_Sequence (D));

   --  The protocol frame of the last Push that was Ready
   function Frame (D : Decoder_T) return Stream_Element_Array;

   --  The frames missing just before it (0: none, or the first frame)
   function Lost_Before (D : Decoder_T) return Natural;

   --  At a follower: it is the first taken of a newer epoch, the source
   --  restarted; at a source: it is a start request (as Start_Before)
   function Restart_Before (D : Decoder_T) return Boolean;

   --  At a source: it is a follower's start request (epoch No_Epoch),
   --  the source's epoch stepped
   function Start_Before (D : Decoder_T) return Boolean;

   --  The sender's time in it
   function Sent_Ms (D : Decoder_T) return Time_T;

   function Counters (D : Decoder_T) return Counters_T;

   --  What Feed tells with each frame taken: the frames missing just
   --  before it, the restart (Restart_Before), the start request
   --  (Start_Before), the receiver's epoch after it (Epoch_Of), the
   --  sender's time in it
   type Arrival_T is record
      Lost    : Natural := 0;
      Restart : Boolean := False;
      Start   : Boolean := False;
      Epoch   : Epoch_T := 0;
      Sent_Ms : Time_T := 0;
   end record;

   --  Every byte of Data pushed, Handle called with each frame taken
   generic
      with procedure Handle (Frame   : Stream_Element_Array;
                             Arrival : Arrival_T);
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
      --  the newest epoch taken (Known), the last sequence taken in it
      --  (Synced)
      Known     : Boolean := False;
      Epoch     : Epoch_T := 0;
      Synced    : Boolean := False;
      Last_Seq  : Sequence_T := 0;
      --  the frame of the last Push that was Ready
      Ready_Last : Stream_Element_Count := 0;
      Lost      : Natural := 0;
      Restart   : Boolean := False;
      Start     : Boolean := False;
      Sent      : Time_T := 0;
      Counts    : Counters_T;
      Role      : Role_T := Follower;
   end record;

   function Role_Of (D : Decoder_T) return Role_T is (D.Role);
   function Epoch_Of (D : Decoder_T) return Epoch_T is (D.Epoch);
   function Has_Epoch (D : Decoder_T) return Boolean is (D.Known);
   function In_Sequence (D : Decoder_T) return Boolean is (D.Synced);

end DMI_Link_Frame;
