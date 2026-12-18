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

--  What a DMI's box sends of what DMI_Core queued before its link end
--  took the on-board's first frame: the picture request only (the
--  user's decision of 2026-12-18): the driver's touches and keys of that
--  time are dropped, never sent at the first frame without their age.
--  The rule of both boxes, the board's (ports/esp32p4/link) and the
--  joined bench's (test/src/evc_join_dmi.adb). Entry points: Drop_Early
--  with every outbox taken while the link end has taken no frame (each
--  cycle, and right before a datagram is handed to the link end), then
--  Put_Request with every outbox after it, which puts the kept request
--  first once. A frame is DMI_Protocol's: the type, then the payload's
--  length in four bytes little-endian, then the payload.

with Ada.Streams; use Ada.Streams;

package ESP32P4_Early_Outbox is

   --  DMI_Protocol's header (DMI_Protocol.Header_Length) and the picture
   --  request (DMI_Protocol.MSG_DMI_HELLO, no payload), both compared
   --  with DMI_Protocol's at the joined bench's box's compilation
   Header_Length : constant := 5;
   Hello_Type    : constant := 16#43#;

   --  Outbox, queued before the first frame: whether a picture request
   --  is among its frames is kept, every other frame is dropped and
   --  counted in Dropped (a part that is no whole frame counts one)
   procedure Drop_Early (Outbox : Stream_Element_Array; Dropped : out Natural);

   --  Outbox (Outbox'First .. Last), queued after the first frame: when a
   --  request was kept, it is put first and the requests of this outbox
   --  are taken out (the box sends one request at the first frame), then
   --  nothing is kept; else the outbox stays as it is
   procedure Put_Request (Outbox : in out Stream_Element_Array;
                          Last   : in out Stream_Element_Offset)
     with Pre => Outbox'First >= 1 and then Last >= Outbox'First - 1
                 and then Outbox'Last - Last >= Header_Length;

   --  True from a request dropped by Drop_Early to Put_Request
   function Request_Kept return Boolean;

   --  Nothing kept (a host's test starts each case with it)
   procedure Reset;

end ESP32P4_Early_Outbox;
