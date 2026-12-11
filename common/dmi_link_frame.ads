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
--     epoch    u32  little endian, the on-board's run (below); in a
--                   DMI's frame the newest epoch it took (0 before any)
--     sequence u32  little endian, the sender's count of its frames: the
--                   on-board's in its run, a DMI's from its start
--     time     u64  little endian, the on-board's time in milliseconds
--                   since its start when the frame was made; in a DMI's frame
--                   the time of the newest frame of the on-board it took
--                   in that epoch (the echo)
--     frame         the protocol frame unchanged: type u8, length u32
--                   little endian, payload
--     check    u32  little endian, DMI_Link_CRC.CRC_32 of all before it
--
--  and on the wire it is COBS-encoded (no byte 0 inside) and ended by a
--  byte 0, the delimiter: a receiver of a byte stream finds the next
--  frame after the next 0 whatever came before it (a cut, a corrupted
--  length, bytes lost), without a reset; a datagram carries one or more
--  whole frames. A frame of up to 233 bytes costs 23 bytes more than its
--  protocol frame (17 + 4 of fields, 1 of COBS, 1 delimiter), one byte
--  more for every further 254.
--
--  One clock, the on-board's; a DMI's box has none, no store and no
--  source of chance, so only values the on-board makes can order a
--  DMI's frames (a restarted DMI fed again what its earlier self heard
--  sends the same heads). The two ends have two roles:
--  - the source (the on-board's end, one per DMI) has the epoch its host
--    gives at the start, newer at every start (on a PC the wall clock in
--    tenths of a second, on the board a count kept without power), and
--    the host's time (Set_Now). It takes a DMI's frame only when (a) its
--    epoch is the current one, (b) its echo is not later than the time
--    now and (c) the pair (echo, sequence) is strictly newer, in that
--    order, than that of the last frame taken (Is_Taken): a restarted
--    DMI's frames are taken once it echoes a time later than its earlier
--    self's last, and from then every frame of the earlier self is older;
--  - the follower (a DMI's end) takes a frame whose epoch is newer than
--    the newest it took (the on-board restarted: Restart_Before; the
--    first frame after its own start too), or of the same epoch with a
--    newer sequence.
--  The time is 64 bits of milliseconds since the on-board's start
--  (EVC_Core.Time_Ms; the epoch separates the runs): (b) is Echo <= Now
--  and (c) the plain order of the echo, then the sequence on its circle
--  among the frames of one echo, so no wrap of time is reached. The exact
--  reach of (c): no frame of a DMI's earlier self is taken after a frame
--  of the new self whose echo is strictly later than every echo the
--  earlier self sent; a new self first heard with an old echo (its first
--  frame taken was a late copy) leaves a frame of the earlier self with a
--  later echo newer still, taken if it comes. Sequences and epochs are
--  newer within half their circle: a copy 2**31 frames old or more (248
--  days at 100 frames a second) reads as newer.
--  Every receiver drops a frame whose check fails or that was cut
--  (Corrupted), whose protocol frame's length is not its size
--  (Malformed), larger than its buffer (Oversized), for another DMI
--  (Foreign), or not taken by its role's rule (Stale). Nothing is
--  forgotten on silence. Given up: the echo's age is judged by nobody (a
--  late action is taken late); a DMI just started takes the first frame
--  it hears, which a wire that delays can make an old one (shown until a
--  newer one comes); a late frame of a DMI's earlier self is taken if it
--  comes before the new self's first frame with a later echo. Pure: no
--  I/O, no clock, no allocation; never raises on any byte sequence.

with Ada.Streams; use Ada.Streams;
with Interfaces;  use Interfaces;

package DMI_Link_Frame
  with SPARK_Mode
is

   --  the frame conditions of Push name the order's values before the
   --  call inside a condition
   pragma Unevaluated_Use_Of_Old (Allow);

   --  dmi, epoch, sequence and time, before the protocol frame
   Head_Length : constant := 17;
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

   subtype Sequence_T is Unsigned_32;

   --  The on-board's run (the host's value, see the header)
   subtype Epoch_T is Unsigned_32;

   --  The on-board's time in milliseconds since its start
   subtype Time_T is Unsigned_64;

   --  The epoch of a DMI's frames before it took one
   No_Epoch : constant Epoch_T := 0;

   --  The epoch after E, No_Epoch skipped (a host starting after its own
   --  last epoch)
   function Next_Epoch (E : Epoch_T) return Epoch_T is
     (if E = Epoch_T'Last then 1 else E + 1)
   with Post => Next_Epoch'Result /= No_Epoch;

   --  The roles of the two ends (see the header)
   type Role_T is (Source, Follower);

   --  A is newer than B on the circle of epochs (within half of it)
   function Newer_Epoch (A, B : Epoch_T) return Boolean is
     (A - B in 1 .. 2**31 - 1);

   --  A is newer than B on the circle of sequences (within half of it)
   function Newer_Seq (A, B : Sequence_T) return Boolean is
     (A - B in 1 .. 2**31 - 1);

   --  The pair (Echo, Seq) is strictly newer than (Last_Echo, Last_Seq):
   --  a later echo, or the same echo and a newer sequence
   function Newer_Pair (Echo      : Time_T;
                        Seq       : Sequence_T;
                        Last_Echo : Time_T;
                        Last_Seq  : Sequence_T) return Boolean
   is (Echo > Last_Echo
       or else (Echo = Last_Echo and then Newer_Seq (Seq, Last_Seq)));

   --  The rule of a role (see the header) for a frame of epoch Epoch,
   --  sequence Seq and time Echo, given the receiver's state before it:
   --  Known (an epoch), Current (that epoch), Synced (a frame taken in
   --  it), the last frame's sequence and time, and the time now (Now, a
   --  source's)
   function Is_Taken (Role      : Role_T;
                      Known     : Boolean;
                      Current   : Epoch_T;
                      Synced    : Boolean;
                      Last_Seq  : Sequence_T;
                      Last_Echo : Time_T;
                      Now       : Time_T;
                      Epoch     : Epoch_T;
                      Seq       : Sequence_T;
                      Echo      : Time_T) return Boolean
   is (if Role = Source
       then Known and then Epoch = Current and then Echo <= Now
            and then (not Synced
                      or else Newer_Pair (Echo, Seq, Last_Echo, Last_Seq))
       else not Known or else Newer_Epoch (Epoch, Current)
            or else (Epoch = Current
                     and then (not Synced or else Newer_Seq (Seq, Last_Seq))));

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

   --  Time: the on-board's now at a source, the echo at a follower
   type Sender_T is record
      DMI   : DMI_Id_T := 1;
      Epoch : Epoch_T := 0;
      Next  : Sequence_T := 0;
      Time  : Time_T := 0;
   end record;

   --  A sender for DMI that starts in Epoch (its next sequence 0)
   function Start (DMI : DMI_Id_T; Epoch : Epoch_T) return Sender_T is
     (DMI => DMI, Epoch => Epoch, Next => 0, Time => 0);

   --  The time written into the sender's next frames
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
      Stale     : Natural := 0;  -- not taken by the role's rule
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

   --  The order's state of a receiver (below), for the contracts
   type Order_T is private;
   function Order_Of (D : Decoder_T) return Order_T
   with Ghost;

   function Role_Of (D : Decoder_T) return Role_T;

   --  The newest epoch taken (a follower), the current one (a source)
   function Epoch_Of (D : Decoder_T) return Epoch_T;

   --  An epoch is known: a frame taken (a follower), Set_Epoch (a source)
   function Has_Epoch (D : Decoder_T) return Boolean;

   --  A frame was taken in the epoch: the next must be newer than it
   function In_Sequence (D : Decoder_T) return Boolean;

   --  The sequence and the time of the last frame taken
   function Last_Seq (D : Decoder_T) return Sequence_T;
   function Last_Echo (D : Decoder_T) return Time_T;

   --  A source's time now (Set_Now)
   function Now_Of (D : Decoder_T) return Time_T;

   --  The DMI whose frames D takes (1 until set)
   procedure Set_DMI (D : in out Decoder_T; DMI : DMI_Id_T)
   with Post => Order_Of (D) = Order_Of (D)'Old
                  and then Role_Of (D) = Role_Of (D)'Old
                  and then Now_Of (D) = Now_Of (D)'Old;

   --  The role of D's end (Follower until set)
   procedure Set_Role (D : in out Decoder_T; Role : Role_T)
   with Post => Role_Of (D) = Role;

   --  A source's epoch E (No_Epoch read as 1), no frame taken in it
   procedure Set_Epoch (D : in out Decoder_T; E : Epoch_T)
   with Post => Role_Of (D) = Role_Of (D)'Old
                  and then Has_Epoch (D) and then Epoch_Of (D) /= No_Epoch
                  and then not In_Sequence (D)
                  and then Now_Of (D) = Now_Of (D)'Old;

   --  A source's time now, against which an echo is judged
   procedure Set_Now (D : in out Decoder_T; Ms : Time_T)
   with Post => Now_Of (D) = Ms and then Role_Of (D) = Role_Of (D)'Old
                  and then Order_Of (D) = Order_Of (D)'Old;

   --  Everything taken forgotten (a DMI started again in the same
   --  memory): the next frame of the source is taken
   procedure Forget (D : in out Decoder_T)
   with Post => Role_Of (D) = Role_Of (D)'Old and then not Has_Epoch (D)
                  and then not In_Sequence (D);

   --  Forget the frame being received, not the order: what was left of a
   --  frame cut by a new connection
   procedure Reset (D : in out Decoder_T)
   with Post => Order_Of (D) = Order_Of (D)'Old
                  and then Role_Of (D) = Role_Of (D)'Old
                  and then Now_Of (D) = Now_Of (D)'Old;

   --  The end of a datagram: a frame begun in it is dropped (Corrupted),
   --  the order kept
   procedure End_Of_Datagram (D : in out Decoder_T)
   with Post => Order_Of (D) = Order_Of (D)'Old
                  and then Role_Of (D) = Role_Of (D)'Old
                  and then Now_Of (D) = Now_Of (D)'Old;

   --  The epoch, the sequence and the time of the frame of the last Push
   --  that was Ready
   function Frame_Epoch (D : Decoder_T) return Epoch_T;
   function Frame_Seq (D : Decoder_T) return Sequence_T;
   function Sent_Ms (D : Decoder_T) return Time_T;

   --  One byte of the transport; Ready when it ended a frame that is
   --  taken: Frame (D) and Lost_Before (D) until the next Push. The
   --  property the link rests on: a frame is taken only by its role's
   --  rule (Is_Taken) on the order before it (a source: of its current
   --  epoch, its echo not later than now, its (echo, sequence) strictly
   --  newer than the last taken's; a follower: a newer epoch, or the
   --  same and a newer sequence), and it is then the last taken; Push
   --  changes the order in no other case
   procedure Push (D     : in out Decoder_T;
                   Byte  : Stream_Element;
                   Ready : out Boolean)
   with Post =>
     Role_Of (D) = Role_Of (D)'Old and then Now_Of (D) = Now_Of (D)'Old
     and then
       (if Ready then
          Is_Taken (Role_Of (D), Has_Epoch (D)'Old, Epoch_Of (D)'Old,
                    In_Sequence (D)'Old, Last_Seq (D)'Old, Last_Echo (D)'Old,
                    Now_Of (D), Frame_Epoch (D), Frame_Seq (D), Sent_Ms (D))
          and then Has_Epoch (D) and then In_Sequence (D)
          and then Epoch_Of (D) = Frame_Epoch (D)
          and then Last_Seq (D) = Frame_Seq (D)
          and then Last_Echo (D) = Sent_Ms (D)
        else Order_Of (D) = Order_Of (D)'Old);

   --  The protocol frame of the last Push that was Ready
   function Frame (D : Decoder_T) return Stream_Element_Array;

   --  The frames missing just before it (0: none, or the first frame)
   function Lost_Before (D : Decoder_T) return Natural;

   --  At a follower: it is the first taken after its start or of a newer
   --  epoch (the source restarted); never at a source
   function Restart_Before (D : Decoder_T) return Boolean;

   function Counters (D : Decoder_T) return Counters_T;

   --  What Feed tells with each frame taken: the frames missing just
   --  before it, the restart (Restart_Before), the receiver's epoch after
   --  it (Epoch_Of), the time in it
   type Arrival_T is record
      Lost    : Natural := 0;
      Restart : Boolean := False;
      Epoch   : Epoch_T := 0;
      Sent_Ms : Time_T := 0;
   end record;

   --  Every byte of Data pushed, Handle called with each frame taken
   generic
      with procedure Handle (Frame   : Stream_Element_Array;
                             Arrival : Arrival_T);
   procedure Feed (D : in out Decoder_T; Data : Stream_Element_Array);

private

   --  The newest epoch taken or the current one (Known), the last frame
   --  taken in it (Synced: its sequence and time)
   type Order_T is record
      Known     : Boolean := False;
      Epoch     : Epoch_T := 0;
      Synced    : Boolean := False;
      Last_Seq  : Sequence_T := 0;
      Last_Echo : Time_T := 0;
   end record;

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
      Order     : Order_T;
      Now       : Time_T := 0;
      --  the frame of the last Push that was Ready
      Ready_Last : Stream_Element_Count := 0;
      Got_Epoch : Epoch_T := 0;
      Got_Seq   : Sequence_T := 0;
      Sent      : Time_T := 0;
      Lost      : Natural := 0;
      Restart   : Boolean := False;
      Counts    : Counters_T;
      Role      : Role_T := Follower;
   end record;

   function Order_Of (D : Decoder_T) return Order_T is (D.Order);
   function Role_Of (D : Decoder_T) return Role_T is (D.Role);
   function Epoch_Of (D : Decoder_T) return Epoch_T is (D.Order.Epoch);
   function Has_Epoch (D : Decoder_T) return Boolean is (D.Order.Known);
   function In_Sequence (D : Decoder_T) return Boolean is (D.Order.Synced);
   function Last_Seq (D : Decoder_T) return Sequence_T is
     (D.Order.Last_Seq);
   function Last_Echo (D : Decoder_T) return Time_T is (D.Order.Last_Echo);
   function Now_Of (D : Decoder_T) return Time_T is (D.Now);
   function Frame_Epoch (D : Decoder_T) return Epoch_T is (D.Got_Epoch);
   function Frame_Seq (D : Decoder_T) return Sequence_T is (D.Got_Seq);
   function Sent_Ms (D : Decoder_T) return Time_T is (D.Sent);

end DMI_Link_Frame;
