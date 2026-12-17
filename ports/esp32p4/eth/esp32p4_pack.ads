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

--  The DMI's outbox packed into the datagrams of its link to the
--  on-board (the box of ports/esp32p4/link; tested on the host by
--  obj/esp32p4_pack_test): every protocol frame of the outbox (the type,
--  then the length in four bytes little-endian, DMI_Protocol's header)
--  made one link frame by the link end's Send, as many to a datagram as
--  Send finds room for (DMI_Link_Frame.Encoded_Max of the frame), the
--  datagram sent when the next frame does not fit in what is left of it
--  and at the end. A frame is never cut: one that does not fit in an
--  empty datagram is not sent, nor what is not a whole frame at the
--  outbox's end; both are counted in Dropped.

with Ada.Streams; use Ada.Streams;

generic
   --  The link end's Send (DMI_Link_End): Frame as one link frame at
   --  Output (Output'First .. Last), nothing when it may not fit
   with procedure Send (Frame  : Stream_Element_Array;
                        Output : in out Stream_Element_Array;
                        Last   : out Stream_Element_Offset);
   --  One datagram of whole link frames to the on-board
   with procedure Send_Datagram (Data : Stream_Element_Array);
procedure ESP32P4_Pack (Outbox   : Stream_Element_Array;
                        Datagram : in out Stream_Element_Array;
                        Frames   : out Natural;
                        Dropped  : out Natural)
  with Pre => Datagram'First >= 1;
