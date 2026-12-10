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
--  hand every protocol frame taken to Handle with the sender's time in
--  it, after Restarted when it is the first of the sender's new start
--  (its epoch) or else after Missed when frames were lost just before
--  it; Send puts one protocol frame as one link frame into the host's
--  output, with the epoch given at Start_Sender and the time given at
--  Set_Time. The DMI's hosts answer Missed and Restarted with a request
--  for the whole picture (DMI_Core.Request_Picture: MSG_DMI_HELLO, at
--  most one a second), so that the on-board sends again what it sends
--  once; the on-board's hosts ignore them (a driver's action lost is
--  pressed again). A time-out is the user's.

with Ada.Streams;    use Ada.Streams;
with DMI_Link_Frame; use DMI_Link_Frame;
with Interfaces;     use Interfaces;

generic
   --  The DMI of this link (DMI_Link_Frame.DMI_Id_T)
   DMI : DMI_Id_T;
   --  The largest protocol frame received
   Capacity : Stream_Element_Count;
   with procedure Handle (Frame   : Stream_Element_Array;
                          Sent_Ms : Unsigned_32);
   with procedure Missed (Lost : Positive);
   with procedure Restarted;
package DMI_Link_End
  with SPARK_Mode
is

   --  Bytes of a stream, in whatever pieces
   procedure Receive (Data : Stream_Element_Array);

   --  One datagram: whole frames; a frame cut by its end is dropped
   procedure Receive_Datagram (Data : Stream_Element_Array);

   --  The receiver forgets the frame being received and the sequence,
   --  not the sender's epoch (the other end silent beyond its time-out)
   procedure Reset_Receiver;

   --  The sender starts in Epoch at sequence 0: once, at the host's
   --  start, before the first Send (DMI_Link_Frame: the epoch's source)
   procedure Start_Sender (Epoch : Unsigned_32);

   --  The host's time in milliseconds, written into the next frames sent
   procedure Set_Time (Ms : Unsigned_32);

   --  Frame as one link frame at Output (Output'First .. Last); nothing
   --  (Last = Output'First - 1) when Output is shorter than
   --  DMI_Link_Frame.Encoded_Max of it
   procedure Send (Frame  : Stream_Element_Array;
                   Output : in out Stream_Element_Array;
                   Last   : out Stream_Element_Offset)
   with Pre => Output'First >= 1
                 and then Output'Last < Stream_Element_Offset'Last / 2
                 and then Frame'First >= 1
                 and then Frame'Last < Stream_Element_Offset'Last / 2;

   --  Every whole protocol frame of Frames, in order, as one link frame
   --  each at Output (Output'First .. Last); a frame that does not fit
   --  ends the sending, and what is not a whole frame is not sent
   procedure Send_Frames (Frames : Stream_Element_Array;
                          Output : in out Stream_Element_Array;
                          Last   : out Stream_Element_Offset)
   with Pre => Output'First >= 1
                 and then Output'Last < Stream_Element_Offset'Last / 2
                 and then Frames'First >= 1
                 and then Frames'Last < Stream_Element_Offset'Last / 2;

   function Counters return Counters_T;

end DMI_Link_End;
