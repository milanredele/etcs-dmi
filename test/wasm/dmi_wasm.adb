--  ETCS DMI
--  WebAssembly host interface implementation.

with Ada.Streams; use Ada.Streams;
with DMI_Core;
with DMI_Link;
with DMI_Windows;
with Display.Screen;
with General_Parameters;

package body DMI_Wasm is

   package Link is new DMI_Link (DMI_Core.Handle_Message);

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
      if DMI_Core.EVC_Link_Lost and then not Was_Lost then
         Link.Reset;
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

end DMI_Wasm;
