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

package body ESP32P4_Early_Outbox is

   Kept : Boolean := False;

   --  The last index of the frame that starts at First, or Last + 1 when
   --  the part from First is no whole frame
   function Frame_Last (Outbox : Stream_Element_Array;
                        First, Last : Stream_Element_Offset)
     return Stream_Element_Offset
   is
      Length : Stream_Element_Offset := 0;
   begin
      if Last - First + 1 < Header_Length then
         return Last + 1;
      end if;
      --  the payload's length, its two low bytes (DMI_Core's outbox is
      --  1024 B: a larger length is no whole frame of it)
      Length := Stream_Element_Offset (Outbox (First + 1))
        + 256 * Stream_Element_Offset (Outbox (First + 2));
      if Outbox (First + 3) /= 0 or else Outbox (First + 4) /= 0
        or else Length > Last - First + 1 - Header_Length
      then
         return Last + 1;
      end if;
      return First + Header_Length - 1 + Length;
   end Frame_Last;

   function Is_Request (Outbox : Stream_Element_Array;
                        First, Last : Stream_Element_Offset) return Boolean
   is (Last = First + Header_Length - 1
       and then Outbox (First) = Hello_Type);

   procedure Drop_Early (Outbox : Stream_Element_Array; Dropped : out Natural)
   is
      First : Stream_Element_Offset := Outbox'First;
      L     : Stream_Element_Offset;
   begin
      Dropped := 0;
      while First <= Outbox'Last loop
         L := Frame_Last (Outbox, First, Outbox'Last);
         if L > Outbox'Last then
            Dropped := Dropped + 1;
            exit;
         end if;
         if Is_Request (Outbox, First, L) then
            Kept := True;
         else
            Dropped := Dropped + 1;
         end if;
         First := L + 1;
      end loop;
   end Drop_Early;

   procedure Put_Request (Outbox : in out Stream_Element_Array;
                          Last   : in out Stream_Element_Offset)
   is
      Read  : Stream_Element_Offset := Outbox'First;
      Write : Stream_Element_Offset := Outbox'First;
      L     : Stream_Element_Offset;
   begin
      if not Kept then
         return;
      end if;
      --  this outbox's requests taken out, the rest moved down in order
      while Read <= Last loop
         L := Frame_Last (Outbox, Read, Last);
         if L > Last then
            L := Last;  -- no whole frame: kept as it is, at the end
         end if;
         if not Is_Request (Outbox, Read, L) then
            Outbox (Write .. Write + (L - Read)) := Outbox (Read .. L);
            Write := Write + (L - Read) + 1;
         end if;
         Read := L + 1;
      end loop;
      --  then one request in front
      for I in reverse Outbox'First .. Write - 1 loop
         Outbox (I + Header_Length) := Outbox (I);
      end loop;
      Outbox (Outbox'First .. Outbox'First + Header_Length - 1) :=
        (Hello_Type, 0, 0, 0, 0);
      Last := Write - 1 + Header_Length;
      Kept := False;
   end Put_Request;

   function Request_Kept return Boolean is (Kept);

   procedure Reset is
   begin
      Kept := False;
   end Reset;

end ESP32P4_Early_Outbox;
