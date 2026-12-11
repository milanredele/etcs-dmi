--  ETCS DMI
--  WebAssembly host interface implementation.

with Ada.Streams; use Ada.Streams;
with DMI_Core;
with DMI_Link;
with DMI_Link_End;
with DMI_Link_Frame;
with DMI_Protocol;
with DMI_Windows;
with Display.Screen;
with General_Parameters;

package body DMI_Wasm is

   package Link is new DMI_Link (DMI_Core.Handle_Message);

   --  The link to the on-board: the protocol frames it takes to the
   --  reassembler, whole
   procedure To_Receiver (Frame   : Stream_Element_Array;
                          Sent_Ms : Unsigned_32) is
      pragma Unreferenced (Sent_Ms);
   begin
      if Frame'Length >= DMI_Protocol.Header_Length then
         DMI_Core.Handle_Message
           (DMI_Protocol.Msg_Type_T (Frame (Frame'First)),
            Frame (Frame'First + DMI_Protocol.Header_Length .. Frame'Last));
      end if;
   end To_Receiver;

   --  Frames of the on-board lost: the DMI's hello, so that the on-board
   --  sends again what it sends once
   procedure Missed (Lost : Positive) is
      pragma Unreferenced (Lost);
   begin
      DMI_Core.Request_Picture;
   end Missed;

   --  The on-board started again: the whole picture asked for
   procedure Restarted is
   begin
      DMI_Core.Request_Picture;
   end Restarted;

   package Link_End is new DMI_Link_End
     (DMI => 1, Role => DMI_Link_Frame.Follower,
      Capacity => 16_384, Handle => To_Receiver, Missed => Missed,
      Restarted => Restarted);

   Rx : Stream_Element_Array (1 .. 16384);
   Tx : Stream_Element_Array (1 .. DMI_Core.Outbox_Size);

   --  The link was lost at the last tick: the reassembler is reset once
   --  when DMI_Core declares the loss, so that what was left of a frame
   --  cut by the silence does not misframe the bytes that follow
   Was_Lost : Boolean := False;

   procedure Initialise is
   begin
      DMI_Core.Initialise;
      Link.Reset;
      Link_End.Reset_Receiver;
      --  the DMI's end a follower without an epoch until the on-board's
      --  end answers its start request
      Link_End.Restart_Follower;
      Was_Lost := False;
   end Initialise;

   function Rx_Buffer return System.Address is (Rx'Address);
   function Rx_Capacity return Unsigned_32 is (Rx'Length);

   procedure Receive (Length : Unsigned_32) is
   begin
      if Length in 1 .. Rx'Length then
         Link.Feed (Rx (1 .. Stream_Element_Offset (Length)));
      end if;
   end Receive;

   procedure Tick (Dt_Ms : Unsigned_32) is
   begin
      DMI_Core.Tick (Natural (Dt_Ms));
      --  no epoch from the on-board yet: the start request again (at
      --  most once a second), so that a lost one is sent again
      if not Link_End.Started then
         DMI_Core.Request_Picture;
      end if;
      if DMI_Core.EVC_Link_Lost and then not Was_Lost then
         Link.Reset;
         Link_End.Reset_Receiver;
      end if;
      Was_Lost := DMI_Core.EVC_Link_Lost;
   end Tick;

   procedure Render is
   begin
      DMI_Core.Render;
   end Render;

   function Frame_Address return System.Address is
     (Display.Screen.Frame_Address);
   function Frame_Width return Unsigned_32 is
     (Unsigned_32 (General_Parameters.Display_Resolution.Width));
   function Frame_Height return Unsigned_32 is
     (Unsigned_32 (General_Parameters.Display_Resolution.Height));

   function Tx_Buffer return System.Address is (Tx'Address);

   function Transmit return Unsigned_32 is
      Last : Stream_Element_Offset;
   begin
      DMI_Core.Take_Outbox (Tx, Last);
      return Unsigned_32 (Last - Tx'First + 1);
   end Transmit;

   procedure Enter_Failure is
   begin
      DMI_Core.Enter_Failure;
   end Enter_Failure;

   function Failed return Integer_32 is
     (if DMI_Core.Failed then 1 else 0);

   function Link_Lost return Integer_32 is
     (if DMI_Core.EVC_Link_Lost then 1 else 0);

   function Window_Top return Integer_32 is
     (if DMI_Windows.Is_Open
      then Integer_32 (DMI_Windows.Window_ID_T'Pos (DMI_Windows.Top))
      else -1);


   Link_Tx : Stream_Element_Array (1 .. 49_152);

   procedure Link_Receive (Length : Unsigned_32) is
   begin
      if Length in 1 .. Rx'Length then
         Link_End.Receive (Rx (1 .. Stream_Element_Offset (Length)));
      end if;
   end Link_Receive;

   function Link_Wrap (Length : Unsigned_32) return Unsigned_32 is
      Last : Stream_Element_Offset;
   begin
      if Length not in 1 .. Rx'Length then
         return 0;
      end if;
      Link_End.Send_Frames (Rx (1 .. Stream_Element_Offset (Length)),
                            Link_Tx, Last);
      return Unsigned_32 (Last - Link_Tx'First + 1);
   end Link_Wrap;

   function Link_Tx_Buffer return System.Address is (Link_Tx'Address);

   function Link_Count (Kind : Unsigned_32) return Unsigned_32 is
      C : constant DMI_Link_Frame.Counters_T := Link_End.Counters;
   begin
      return Unsigned_32
        (case Kind is
            when 0 => C.Accepted, when 1 => C.Corrupted,
            when 2 => C.Malformed, when 3 => C.Oversized,
            when 4 => C.Foreign, when 5 => C.Stale, when 6 => C.Lost,
            when 7 => C.Gaps, when 8 => C.Restarts, when others => 0);
   end Link_Count;

end DMI_Wasm;
