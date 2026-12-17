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

procedure ESP32P4_Pack (Outbox   : Stream_Element_Array;
                        Datagram : in out Stream_Element_Array;
                        Frames   : out Natural;
                        Dropped  : out Natural)
is
   H     : constant := 5;
   First : Stream_Element_Offset := Outbox'First;
   Pos   : Stream_Element_Offset := Datagram'First;
   Frame_Last, Sent_Last : Stream_Element_Offset;
begin
   Frames := 0;
   Dropped := 0;
   while Outbox'Last - First + 1 >= H loop
      exit when Outbox (First + 3) /= 0 or else Outbox (First + 4) /= 0;
      Frame_Last := First + H - 1
        + Stream_Element_Offset (Outbox (First + 1))
        + 256 * Stream_Element_Offset (Outbox (First + 2));
      exit when Frame_Last > Outbox'Last;
      Send (Outbox (First .. Frame_Last),
            Datagram (Pos .. Datagram'Last), Sent_Last);
      if Sent_Last < Pos and then Pos > Datagram'First then
         --  the datagram is full: sent, the frame into the next
         Send_Datagram (Datagram (Datagram'First .. Pos - 1));
         Pos := Datagram'First;
         Send (Outbox (First .. Frame_Last), Datagram, Sent_Last);
      end if;
      if Sent_Last >= Pos then
         Pos := Sent_Last + 1;
         Frames := Frames + 1;
      else
         Dropped := Dropped + 1;
      end if;
      First := Frame_Last + 1;
   end loop;
   if First <= Outbox'Last then
      Dropped := Dropped + 1;
   end if;
   if Pos > Datagram'First then
      Send_Datagram (Datagram (Datagram'First .. Pos - 1));
   end if;
end ESP32P4_Pack;
