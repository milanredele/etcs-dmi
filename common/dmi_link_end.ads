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
--  hand every protocol frame taken to Handle with the on-board's time in
--  it, after Restarted or else after Missed when frames were lost just
--  before it; Send puts one protocol frame as one link frame into the
--  host's output. The on-board's time is the only clock of the link, its
--  host the only source of the epoch (DMI_Link_Frame's header). By Role:
--  - a Source (the on-board's end, one per DMI) sends in the epoch its
--    host gives at Start_Sender, newer at every start, with the host's
--    time (Set_Time, milliseconds since the on-board's start); it takes a
--    DMI's frame of that epoch whose echo is not later than that time and
--    whose (echo, sequence) is newer than the last taken's. Nothing of a
--    DMI's start reaches it but the DMI's frames: a DMI's request for the
--    picture is a protocol frame like any;
--  - a Follower (a DMI's end) has no epoch and no clock of its own:
--    Start_Sender and Set_Time do nothing. It takes the first frame it
--    hears, then a frame of a newer epoch (Restarted: the on-board
--    started again; the first frame after its own start is told so too)
--    or of the same epoch with a newer sequence; its frames carry the
--    newest epoch it took and the time of the newest frame it took in
--    it (the echo), and its own sequence from its start; before it took
--    a frame it sends nothing (Send: nothing written).
--  The DMI's hosts answer Missed and Restarted with a request for the
--  whole picture (DMI_Core.Request_Picture: MSG_DMI_HELLO, at most one a
--  second); the on-board's hosts ignore them (a driver's action lost is
--  pressed again). Nothing is forgotten on silence: Reset_Receiver
--  forgets the frame being received only, so a late copy from before a
--  silence is dropped as stale; a time-out is the user's.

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
                          Sent_Ms : Unsigned_64);
   with procedure Missed (Lost : Positive);
   with procedure Restarted;
package DMI_Link_End
  with SPARK_Mode
is

   --  Bytes of a stream, in whatever pieces
   procedure Receive (Data : Stream_Element_Array);

   --  One datagram: whole frames; a frame cut by its end is dropped
   procedure Receive_Datagram (Data : Stream_Element_Array);

   --  The receiver forgets the frame being received, not the order (a
   --  new connection of a stream)
   procedure Reset_Receiver;

   --  A source starts in Epoch (0 read as 1) at sequence 0 and time 0,
   --  its receiver in that epoch with no frame taken: at the host's
   --  start, before the first Send; nothing at a follower
   procedure Start_Sender (Epoch : Unsigned_32);

   --  A follower started again in the same memory (a DMI's Initialise):
   --  everything taken forgotten, its sequence from 0; nothing at a
   --  source
   procedure Restart_Follower;

   --  A source's host time in milliseconds since the on-board's start,
   --  written into the next frames sent and the time now against which a
   --  DMI's echo is judged; nothing at a follower (its frames carry the
   --  echo)
   procedure Set_Time (Ms : Unsigned_64);

   --  Frame as one link frame at Output (Output'First .. Last); nothing
   --  (Last = Output'First - 1) when Output is shorter than
   --  DMI_Link_Frame.Encoded_Max of it, or at a follower that took no
   --  frame yet
   procedure Send (Frame  : Stream_Element_Array;
                   Output : in out Stream_Element_Array;
                   Last   : out Stream_Element_Offset)
   with Pre => Output'First >= 1
                 and then Output'Last < Stream_Element_Offset'Last / 2
                 and then Frame'First >= 1
                 and then Frame'Last < Stream_Element_Offset'Last / 2;

   --  Every whole protocol frame of Frames, in order, as one link frame
   --  each at Output (Output'First .. Last); a frame that does not fit
   --  ends the sending, nothing is sent by a follower that took no frame
   --  yet, and what is not a whole frame is not sent
   procedure Send_Frames (Frames : Stream_Element_Array;
                          Output : in out Stream_Element_Array;
                          Last   : out Stream_Element_Offset)
   with Pre => Output'First >= 1
                 and then Output'Last < Stream_Element_Offset'Last / 2
                 and then Frames'First >= 1
                 and then Frames'Last < Stream_Element_Offset'Last / 2;

   --  The end sends: a source after Start_Sender, a follower once it
   --  took a frame
   function Started return Boolean;

   --  The epoch of the frames it sends (0: a follower that took none)
   function Sending_Epoch return Unsigned_32;

   function Counters return Counters_T;

end DMI_Link_End;
