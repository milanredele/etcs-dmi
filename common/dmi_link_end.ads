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

--  One end of the link between the on-board and a DMI, as a host holds
--  it: the receiver and the sender of DMI_Link_Frame for the DMI named
--  DMI, between the host's transport and the user of the protocol
--  frames. Receive and Receive_Datagram take what the transport got and
--  hand every protocol frame taken to Handle with the time in it, after
--  Restarted or else after Missed when frames were lost just before it;
--  Send puts one protocol frame as one link frame into the host's
--  output. The on-board's time is the only clock of the link, its host
--  the only source of the epoch. By Role:
--  - a Source (the on-board's end, one per DMI) sends in the epoch its
--    host gives at Start_Sender, newer at every start, with the host's
--    time (Set_Time); it takes its follower's frames of that epoch only,
--    and at a follower's start request (a frame of epoch 0) it steps
--    its epoch by one, its sequences new both ways, says Restarted and
--    hands the request on (it is the DMI's request for the whole
--    picture: answered, the on-board sends what it sends once, as at any
--    request, so a late copy of a start request is a new epoch and the
--    picture sent again, a hiccup; no driver's action is taken twice,
--    those of the old epoch in flight being dropped as stale);
--  - a Follower (a DMI's end) has no epoch and no clock: Start_Sender
--    and Set_Time do nothing. Once it has taken a frame of the source it
--    sends its start request (the protocol frame Request alone, epoch
--    0); before it has an epoch nothing else is sent (Send: nothing
--    written). It adopts the first epoch it takes that is newer than the
--    one it had taken when it sent its first request (a DMI restarted
--    takes the source's frames of the epoch its earlier self used: that
--    epoch is never adopted, the source's sequence being past it), then
--    every newer one it takes (the source's restart, or a late copy of a
--    start request stepping it), from sequence 0 in each; its frames
--    carry the time of the newest frame it took (an echo, 0 before any:
--    the source hands it on and judges nothing; the round trip is not
--    measured). The frames it takes are handed on whether it has an
--    epoch or not: the picture is the on-board's current one. While it
--    has no epoch (Started false) its host asks for the picture once a
--    second (DMI_Core.Request_Picture), so that a lost start request is
--    sent again.
--  The DMI's hosts answer Missed and Restarted with a request for the
--  whole picture (DMI_Core.Request_Picture: MSG_DMI_HELLO, at most one a
--  second); the on-board's hosts ignore them (a driver's action lost is
--  pressed again). Nothing is forgotten on silence (Reset_Receiver
--  forgets the sequence, not the epoch); a time-out is the user's.

with Ada.Streams;    use Ada.Streams;
with DMI_Link_Frame; use DMI_Link_Frame;
with Interfaces;     use Interfaces;

generic
   --  The DMI of this link (DMI_Link_Frame.DMI_Id_T)
   DMI : DMI_Id_T;
   --  The on-board's ends are sources, a DMI's end is a follower
   Role : Role_T;
   --  The largest protocol frame received
   Capacity : Stream_Element_Count;
   with procedure Handle (Frame   : Stream_Element_Array;
                          Sent_Ms : Unsigned_32);
   with procedure Missed (Lost : Positive);
   with procedure Restarted;
   --  The type of the protocol frame a follower sends before it has an
   --  epoch: the request for the whole picture (DMI_Protocol's
   --  MSG_DMI_HELLO; the link knows no protocol, DMI_Test_Link checks
   --  that they agree)
   Request : Stream_Element := 16#43#;
package DMI_Link_End
  with SPARK_Mode
is

   --  Bytes of a stream, in whatever pieces
   procedure Receive (Data : Stream_Element_Array);

   --  One datagram: whole frames; a frame cut by its end is dropped
   procedure Receive_Datagram (Data : Stream_Element_Array);

   --  The receiver forgets the frame being received and the sequence,
   --  not the epoch (the other end silent beyond its time-out)
   procedure Reset_Receiver;

   --  A source starts in Epoch (0 read as 1) at sequence 0, its receiver
   --  in that epoch: once, at the host's start, before the first Send;
   --  nothing at a follower
   procedure Start_Sender (Epoch : Unsigned_32);

   --  A follower started again in the same memory (a DMI's Initialise):
   --  no epoch until it adopts one after its next start request; nothing
   --  at a source
   procedure Restart_Follower;

   --  A source's host time in milliseconds, written into the next frames
   --  sent; nothing at a follower (its frames carry the echo)
   procedure Set_Time (Ms : Unsigned_32);

   --  Frame as one link frame at Output (Output'First .. Last); nothing
   --  (Last = Output'First - 1) when Output is shorter than
   --  DMI_Link_Frame.Encoded_Max of it, or at a follower without an
   --  epoch when Frame is not its start request or no frame of the source
   --  was taken yet
   procedure Send (Frame  : Stream_Element_Array;
                   Output : in out Stream_Element_Array;
                   Last   : out Stream_Element_Offset)
   with Pre => Output'First >= 1
                 and then Output'Last < Stream_Element_Offset'Last / 2
                 and then Frame'First >= 1
                 and then Frame'Last < Stream_Element_Offset'Last / 2;

   --  Every whole protocol frame of Frames, in order, as one link frame
   --  each at Output (Output'First .. Last); a frame that does not fit
   --  ends the sending, a frame a follower may not send yet is skipped,
   --  and what is not a whole frame is not sent
   procedure Send_Frames (Frames : Stream_Element_Array;
                          Output : in out Stream_Element_Array;
                          Last   : out Stream_Element_Offset)
   with Pre => Output'First >= 1
                 and then Output'Last < Stream_Element_Offset'Last / 2
                 and then Frames'First >= 1
                 and then Frames'Last < Stream_Element_Offset'Last / 2;

   --  The end sends in an epoch: a source after Start_Sender, a
   --  follower once it adopted one
   function Started return Boolean;

   --  The epoch of the frames it sends (0: a follower without one)
   function Sending_Epoch return Unsigned_32;

   function Counters return Counters_T;

end DMI_Link_End;
