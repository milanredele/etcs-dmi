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

--  The sending side of the link (DMI_Link_Frame) for the hosted mains:
--  the protocol frames a host writes to a stream (Display.Screen.Write,
--  DMI_Core.Flush_Outbox) are collected, then each is put on the TCP
--  stream as one link frame by the host's DMI_Link_End.Send.

with Ada.Streams; use Ada.Streams;
with Interfaces;

package Link_Stream is

   --  The epoch of an on-board's end that starts now (DMI_Link_Frame: the
   --  source; a DMI's end has none of its own): the wall clock in tenths
   --  of a second since 2020-01-01, on its circle
   function Epoch_Now return Interfaces.Unsigned_32;

   type Encoder_T is not null access procedure
     (Frame  : Stream_Element_Array;
      Output : in out Stream_Element_Array;
      Last   : out Stream_Element_Offset);

   --  Whole protocol frames written to it, kept until Flush
   type Collector (Capacity : Stream_Element_Count) is
     new Root_Stream_Type with record
      Data   : Stream_Element_Array (1 .. Capacity);
      Filled : Stream_Element_Count := 0;
   end record;

   overriding procedure Read (Stream : in out Collector;
                              Item   : out Stream_Element_Array;
                              Last   : out Stream_Element_Offset);

   --  What does not fit is dropped
   overriding procedure Write (Stream : in out Collector;
                               Item   : Stream_Element_Array);

   --  Every whole protocol frame of Frames as one link frame on To
   procedure Send_Frames (Frames : Stream_Element_Array;
                          To     : not null access Root_Stream_Type'Class;
                          Encode : Encoder_T);

   --  The frames collected sent (Send_Frames) and forgotten
   procedure Flush (Stream : in out Collector;
                    To     : not null access Root_Stream_Type'Class;
                    Encode : Encoder_T);

end Link_Stream;
