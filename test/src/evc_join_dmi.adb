--  ETCS on-board on the bench, host test
--  A DMI's box of the joined bench as a program of its own: DMI_Core,
--  a link end of the follower's role for its DMI (1 the cab A, 2 the
--  cab B), one Net_Box, its Ethernet port the harness's pipe on its
--  standard input and output (Join_Net); obj/evc_tunnel_test starts it.
--
--    evc_join_dmi 1 | 2
--
--  The host's rules (those of ports/hosted/dmi.adb): every protocol
--  frame the link end hands on goes to DMI_Core.Handle_Message (and to
--  the harness as Shown: what the screen took, the automatic driver's
--  view); Missed and Restarted ask for the whole picture
--  (DMI_Core.Request_Picture, at most one a second); while the link end
--  has no epoch, the request at every tick once a frame of the on-board
--  was taken (before it the link would not send it and the second would
--  be spent); after every message of the harness DMI_Core's outbox goes
--  to the link end and the board. A Tick is DMI_Core's time; a Driver
--  message is the driver's action, queued as the touch's frame is
--  (DMI_Core.Queue_Message). A Sync is answered with the state (u32
--  each: started, the link lost (the failure picture by silence), the
--  link end's frames accepted, restarts, lost, stale, foreign,
--  corrupted, the datagrams sent). Host only.

with Ada.Command_Line;
with Ada.Streams;  use Ada.Streams;
with DMI_Core;
with DMI_Link_End;
with DMI_Link_Frame;
with DMI_Protocol;
with EVC_Bytes;    use EVC_Bytes;
with Interfaces;
with Join_Net;
with Net_Box;
with Net_UDP;
with Net_Wire;

procedure Evc_Join_DMI is

   use type Interfaces.Unsigned_8;

   Id : constant DMI_Link_Frame.DMI_Id_T :=
     (if Ada.Command_Line.Argument_Count >= 1
         and then Ada.Command_Line.Argument (1) = "2" then 2 else 1);

   Box     : Net_Box.Box_T;
   Frame   : Net_Box.Frame_T := (others => 0);
   Payload : Net_Wire.Octets (1 .. Net_UDP.Max_Payload) := (others => 0);
   Sent    : Natural := 0;

   function To_Bytes (Data : Stream_Element_Array) return Byte_Array is
      B : Byte_Array (1 .. Natural (Data'Length));
   begin
      for I in B'Range loop
         B (I) := Byte (Data (Data'First + Stream_Element_Offset (I) - 1));
      end loop;
      return B;
   end To_Bytes;

   function To_Stream (Data : Byte_Array) return Stream_Element_Array is
      S : Stream_Element_Array (1 .. Stream_Element_Offset (Data'Length));
   begin
      for I in S'Range loop
         S (I) := Stream_Element (Data (Data'First + Natural (I) - 1));
      end loop;
      return S;
   end To_Stream;

   procedure Handle (Frame : Stream_Element_Array;
                     Sent_Ms : Interfaces.Unsigned_64) is
      pragma Unreferenced (Sent_Ms);
   begin
      if Frame'Length >= 5 then
         DMI_Core.Handle_Message
           (DMI_Protocol.Msg_Type_T (Frame (Frame'First)),
            Frame (Frame'First + 5 .. Frame'Last));
      end if;
      Join_Net.Write (Join_Net.Shown, To_Bytes (Frame));
   end Handle;

   procedure Missed (Lost : Positive) is
      pragma Unreferenced (Lost);
   begin
      DMI_Core.Request_Picture;
   end Missed;

   procedure Restarted is
   begin
      DMI_Core.Request_Picture;
   end Restarted;

   package Link is new DMI_Link_End
     (DMI => Id, Role => DMI_Link_Frame.Follower, Capacity => 65_536,
      Handle => Handle, Missed => Missed, Restarted => Restarted);

   Outbox   : Stream_Element_Array (1 .. DMI_Core.Outbox_Size);
   Link_Out : Stream_Element_Array (1 .. 4_096);
   Was_Lost : Boolean := False;

   procedure Service is
      Last, Out_Last : Stream_Element_Offset;
      Length : Natural;
   begin
      DMI_Core.Take_Outbox (Outbox, Last);
      if Last < Outbox'First then
         return;
      end if;
      Link.Send_Frames (Outbox (Outbox'First .. Last), Link_Out, Out_Last);
      if Out_Last >= Link_Out'First then
         Net_Box.Send (Box, 1, Net_Wire.Octets
                         (To_Bytes (Link_Out (1 .. Out_Last))),
                       0, Frame, Length);
         if Length > 0 then
            Sent := Sent + 1;
            Join_Net.Write (Join_Net.Frame, Byte_Array (Frame (1 .. Length)));
         end if;
      end if;
   end Service;

   Kind : Byte;
   Data : Byte_Array (1 .. Join_Net.Max_Message);
   Last : Natural;
   Ok   : Boolean;

   procedure Take_Frame is
      Got    : Boolean;
      From   : Net_Box.Partner_Index;
      Length : Net_Box.Payload_Length_T;
   begin
      Net_Box.Receive (Box, Net_Wire.Octets (Data (1 .. Last)), 0, Got,
                       From, Payload, Length);
      if Got then
         Link.Receive_Datagram
           (To_Stream (Byte_Array (Payload (1 .. Length))));
      end if;
   end Take_Frame;

   procedure Answer_Sync is
      C : constant DMI_Link_Frame.Counters_T := Link.Counters;
      use Join_Net;
   begin
      Write (Sync, U32 (Boolean'Pos (Link.Started))
             & U32 (Boolean'Pos (DMI_Core.EVC_Link_Lost))
             & U32 (C.Accepted) & U32 (C.Restarts) & U32 (C.Lost)
             & U32 (C.Stale) & U32 (C.Foreign) & U32 (C.Corrupted)
             & U32 (Sent));
   end Answer_Sync;

begin
   DMI_Core.Initialise;
   Net_Box.Start (Box, Join_Net.Config
                         (if Id = 2 then Join_Net.DMI_B else Join_Net.DMI_A));
   loop
      Join_Net.Read (Kind, Data, Last, Ok);
      exit when not Ok;
      if Kind = Join_Net.Frame then
         Take_Frame;
      elsif Kind = Join_Net.Tick and then Last = 4 then
         DMI_Core.Tick (Natural (Get_U32 (Data, 1)));
         if not Link.Started and then Link.Counters.Accepted > 0 then
            DMI_Core.Request_Picture;
         end if;
         if DMI_Core.EVC_Link_Lost and then not Was_Lost then
            Link.Reset_Receiver;
         end if;
         Was_Lost := DMI_Core.EVC_Link_Lost;
      elsif Kind = Join_Net.Driver and then Last >= 5 then
         DMI_Core.Queue_Message (DMI_Protocol.Msg_Type_T (Data (1)),
                                 To_Stream (Data (6 .. Last)));
      elsif Kind = Join_Net.Sync then
         Answer_Sync;
      end if;
      if Kind = Join_Net.Frame and then not Link.Started
        and then Link.Counters.Accepted > 0
      then
         DMI_Core.Request_Picture;
      end if;
      if Kind /= Join_Net.Sync then
         Service;
      end if;
   end loop;
end Evc_Join_DMI;
