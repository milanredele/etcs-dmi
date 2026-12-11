--  ETCS DMI
--  Copyright (C) 2019  Milan Redele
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

--  Main entry point for the live DMI: connects to the test hub over TCP,
--  consumes protocol v2 messages and streams the rendered screen back,
--  each protocol frame as one frame of the link (DMI_Link_Frame) both
--  ways: the DMI of cab A.

with DMI_Core;
with DMI_Protocol;
with DMI_Link_End;
with DMI_Link_Frame;
with Ada.Text_IO;
with Display.Screen;
with Link_Stream;

with GNAT.Sockets;  use GNAT.Sockets;
with Ada.Streams;   use Ada.Streams;
with Interfaces;    use type Interfaces.Unsigned_32;
with Ada.Real_Time; use Ada.Real_Time;

procedure Dmi is
   Client  : Socket_Type;
   Address : Sock_Addr_Type;
   Channel : Stream_Access;

   Next_Frame     : Time := Clock;
   Frame_Interval : constant Time_Span := Milliseconds (50);

   Chunk : Stream_Element_Array (1 .. 4096);

   --  A frame of the link taken (one whole protocol frame, its length
   --  checked by the link) to DMI_Core (the time in it is not judged)
   procedure To_Reassembler (Frame   : Stream_Element_Array;
                             Sent_Ms : Interfaces.Unsigned_32) is
      pragma Unreferenced (Sent_Ms);
   begin
      if Frame'Length >= DMI_Protocol.Header_Length then
         DMI_Core.Handle_Message
           (DMI_Protocol.Msg_Type_T (Frame (Frame'First)),
            Frame (Frame'First + DMI_Protocol.Header_Length .. Frame'Last));
      end if;
   end To_Reassembler;

   --  Frames of the on-board lost: the DMI's hello, so that the
   --  on-board sends again what it sends once
   procedure Ask_Again (Lost : Positive) is
      pragma Unreferenced (Lost);
   begin
      DMI_Core.Request_Picture;
   end Ask_Again;

   --  The on-board started again: the whole picture asked for
   procedure Ask_All is
   begin
      DMI_Core.Request_Picture;
   end Ask_All;

   package Link_End is new DMI_Link_End
     (DMI => 1, Role => DMI_Link_Frame.Follower,
      Capacity => 65_536, Handle => To_Reassembler,
      Missed => Ask_Again, Restarted => Ask_All);

   --  The sum of the DMI's ticks, for the report every ten seconds (the
   --  DMI's end is a follower: its frames carry no time of the DMI)
   Now_Ms : Interfaces.Unsigned_32 := 0;

   --  What the link end counted, every ten seconds while it changes
   Last_Report : DMI_Link_Frame.Counters_T;
   procedure Report_Link is
      use type DMI_Link_Frame.Counters_T;
      C : constant DMI_Link_Frame.Counters_T := Link_End.Counters;
   begin
      if C /= Last_Report or else DMI_Core.EVC_Link_Lost then
         Ada.Text_IO.Put_Line
           ("dmi link: taken" & C.Accepted'Image & ", corrupted"
            & C.Corrupted'Image & ", malformed" & C.Malformed'Image
            & ", stale" & C.Stale'Image & ", lost" & C.Lost'Image
            & " in" & C.Gaps'Image & " gaps, restarts" & C.Restarts'Image
            & "; the on-board's speed too old: "
            & DMI_Core.EVC_Link_Lost'Image);
         Last_Report := C;
      end if;
   end Report_Link;


   --  The screen and the outbox, sent as link frames after each cycle
   Outgoing : aliased Link_Stream.Collector (400_000);

   -- The link was lost at the last tick: the reassembler is reset once
   -- when DMI_Core declares the loss, so that what was left of a frame
   -- cut by the silence does not misframe the bytes that follow
   Was_Lost : Boolean := False;

   procedure Receive_Available is
      Request : Request_Type (N_Bytes_To_Read);
      Last    : Stream_Element_Offset;
   begin
      loop
         Control_Socket (Client, Request);
         exit when Request.Size = 0;
         Receive_Socket (Client, Chunk, Last);
         exit when Last < Chunk'First; -- connection closed
         Link_End.Receive (Chunk (Chunk'First .. Last));
      end loop;
   end Receive_Available;

begin
   DMI_Core.Initialise;

   Create_Socket (Client);
   Address.Addr := Inet_Addr ("127.0.0.1");
   Address.Port := 1337;

   Connect_Socket (Client, Address);
   Channel := Stream (Client);

   loop
      begin
         -- 1. Consume everything the EVC / UI sent us
         Receive_Available;

         -- 2. Advance time dependent state (flashing, buttons)
         DMI_Core.Tick (50);
         Now_Ms := Now_Ms + 50;
         --  no epoch from the on-board yet: the start request again (at
         --  most once a second), so that a lost one is sent again
         if not Link_End.Started then
            DMI_Core.Request_Picture;
         end if;
         if Now_Ms mod 10_000 = 0 then
            Report_Link;
         end if;
         if DMI_Core.EVC_Link_Lost and then not Was_Lost then
            Link_End.Reset_Receiver;
         end if;
         Was_Lost := DMI_Core.EVC_Link_Lost;

         -- 3. Render one full screen
         DMI_Core.Render;
      exception
         when Socket_Error =>
            raise; -- the hub is gone: end the program as before
         when others =>
            -- a defect inside the DMI: show the failure picture instead
            -- of a frozen or half drawn screen (DMI_Core.Enter_Failure)
            DMI_Core.Enter_Failure;
            DMI_Core.Render;
      end;

      -- transmit the screen
      Display.Screen.Write (Outgoing'Access);

      -- 4. Send pending outbound messages (driver actions, sounds)
      DMI_Core.Flush_Outbox (Outgoing'Access);
      Link_Stream.Flush (Outgoing, Channel, Link_End.Send'Unrestricted_Access);

      -- 5. Precise frame timing
      Next_Frame := Next_Frame + Frame_Interval;
      delay until Next_Frame;
   end loop;
end Dmi;
