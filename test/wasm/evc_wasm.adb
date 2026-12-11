--  ETCS DMI test simulator
--  WebAssembly host interface implementation.

with Ada.Streams;  use Ada.Streams;
with DMI_Link;
with DMI_Link_End;
with DMI_Link_Frame;
with DMI_Protocol; use DMI_Protocol;
with EVC_Mock;
with EVC_Driver;
with EVC_Train;

package body EVC_Wasm is

   Rx : Stream_Element_Array (1 .. 4096);
   Tx : Stream_Element_Array (1 .. 8192);
   Tx_Filled : Stream_Element_Offset := 0;

   Auto : Boolean := True;

   -- Sink for EVC_Mock: frames accumulate until the host collects them
   procedure Emit (The_Type : Msg_Type_T;
                   Payload  : Stream_Element_Array) is
      Needed : constant Stream_Element_Offset :=
        Header_Length + Payload'Length;
      Offset : Stream_Element_Offset := Tx_Filled + 1;
   begin
      if Tx_Filled + Needed > Tx'Last then
         return; -- host did not collect in time; drop
      end if;
      Put_Header (Tx, Offset, The_Type, Payload'Length);
      Tx (Offset .. Offset + Payload'Length - 1) := Payload;
      Tx_Filled := Tx_Filled + Needed;
   end Emit;

   procedure Handle (The_Type : Msg_Type_T;
                     Payload  : Stream_Element_Array) is
      Offset : Stream_Element_Offset := Payload'First;
   begin
      if The_Type = MSG_DRIVER_DATA then
         EVC_Mock.Handle_Driver_Data (Payload);
      elsif The_Type = MSG_DRIVER_ACTION
        and then (Payload'Length = Driver_Action_Length
                  or else Payload'Length = Driver_Ack_Length)
      then
         declare
            Action : constant Unsigned_8 := Get_U8 (Payload, Offset);
            Arg    : constant Unsigned_16 := Get_U16 (Payload, Offset);
            -- an acknowledgement also names the text message
            ID     : constant Unsigned_16 :=
              (if Payload'Length = Driver_Ack_Length
               then Get_U16 (Payload, Offset) else 0);
         begin
            -- an acknowledgement always comes in the long form
            if (Action = 2) = (Payload'Length = Driver_Ack_Length) then
               EVC_Mock.Handle_Driver_Action
                 (Natural (Action), Natural (Arg), Natural (ID));
            end if;
         end;
      end if;
   end Handle;

   package Link is new DMI_Link (Handle, Capacity => 4096);

   --  The link to the DMI: the protocol frames it takes to the
   --  reassembler, whole
   procedure To_Receiver (Frame   : Stream_Element_Array;
                          Sent_Ms : Unsigned_64) is
      pragma Unreferenced (Sent_Ms);
   begin
      Link.Feed (Frame);
   end To_Receiver;

   --  A driver's action lost is lost: the driver presses again
   procedure Missed (Lost : Positive) is null;

   --  The DMI started again: it asks for the picture itself
   procedure Restarted is null;

   package Link_End is new DMI_Link_End
     (DMI => 1, Role => DMI_Link_Frame.Source,
      Capacity => 4096, Handle => To_Receiver, Missed => Missed,
      Restarted => Restarted);

   --  The mock's time, advanced by Step
   Now_Ms : Unsigned_32 := 0;

   procedure Reset is
   begin
      EVC_Mock.Reset;
      Link.Reset;
      Link_End.Reset_Receiver;
      --  the source of the link's epoch: newer than every one it gave
      --  before in this module, the steps of the DMI's start requests
      --  included (the page loads both ends afresh)
      Link_End.Start_Sender
        (DMI_Link_Frame.Next_Epoch (Link_End.Sending_Epoch));
      Tx_Filled := 0;
      Auto := True;
   end Reset;

   function Rx_Buffer return System.Address is (Rx'Address);
   function Rx_Capacity return Unsigned_32 is (Rx'Length);

   procedure Receive (Length : Unsigned_32) is
   begin
      if Length in 1 .. Rx'Length then
         Link.Feed (Rx (1 .. Stream_Element_Offset (Length)));
      end if;
   end Receive;

   procedure Set_Desk (Demand : Integer_32; Auto_Drive : Integer_32) is
   begin
      Auto := Auto_Drive /= 0;
      if not Auto and then Demand in -100 .. 100 then
         EVC_Train.Demand := Integer (Demand);
      end if;
   end Set_Desk;

   procedure Step (Dt_Ms : Unsigned_32) is
   begin
      if Auto then
         EVC_Driver.Auto_Drive;
      end if;
      EVC_Mock.Step (Float (Dt_Ms) / 1000.0, Emit'Access);
      Now_Ms := Now_Ms + Dt_Ms;
      Link_End.Set_Time (Unsigned_64 (Now_Ms));
   end Step;

   function Tx_Buffer return System.Address is (Tx'Address);

   function Transmit return Unsigned_32 is
      Count : constant Stream_Element_Offset := Tx_Filled;
   begin
      Tx_Filled := 0;
      return Unsigned_32 (Count);
   end Transmit;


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

end EVC_Wasm;
