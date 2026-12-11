--  ETCS DMI test simulator
--  Live EVC simulator: connects to the test hub (tcp 1338), steps the
--  track/train/EVC model at 10 Hz and exchanges protocol v2 messages
--  with the DMI. Driver desk input arrives as MSG_DESK from the browser
--  (throttle demand and auto-drive), driver actions from the DMI.

with EVC_Mock;
with EVC_Driver;
with EVC_Train;

with GNAT.Sockets;  use GNAT.Sockets;
with Ada.Streams;   use Ada.Streams;
with Ada.Real_Time; use Ada.Real_Time;

with DMI_Link;
with DMI_Link_End;
with DMI_Link_Frame;
with Link_Stream;
with DMI_Protocol; use DMI_Protocol;
with Interfaces;   use Interfaces;

procedure EVC_Sim is
   Client  : Socket_Type;
   Address : Sock_Addr_Type;
   Channel : Stream_Access;

   Next_Step     : Time := Clock;
   Step_Interval : constant Time_Span := Milliseconds (100);

   Auto_Drive : Boolean := True;

   procedure Emit (The_Type : Msg_Type_T;
                   Payload  : Stream_Element_Array);

   procedure Handle (The_Type : Msg_Type_T;
                     Payload  : Stream_Element_Array) is
      Offset : Stream_Element_Offset := Payload'First;
   begin
      case The_Type is
         when MSG_DRIVER_ACTION =>
            if Payload'Length = Driver_Action_Length
              or else Payload'Length = Driver_Ack_Length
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
         when MSG_DRIVER_DATA =>
            EVC_Mock.Handle_Driver_Data (Payload);
         when MSG_DESK =>
            if Payload'Length = Desk_Length then
               declare
                  Demand : constant Unsigned_8 := Get_U8 (Payload, Offset);
                  Auto   : constant Unsigned_8 := Get_U8 (Payload, Offset);
               begin
                  Auto_Drive := Auto /= 0;
                  if not Auto_Drive then
                     EVC_Train.Demand :=
                       (if Demand >= 128
                        then Integer (Demand) - 256
                        else Integer (Demand));
                  end if;
               end;
            end if;
         when others =>
            null; -- frames, sounds etc. pass by
      end case;
   end Handle;

   -- Incoming frame reassembly, behind the link
   package Link is new DMI_Link (Handle);
   Chunk : Stream_Element_Array (1 .. 4096);

   --  A frame of the link taken: to the reassembler, whole
   procedure To_Reassembler (Frame   : Stream_Element_Array;
                             Sent_Ms : Interfaces.Unsigned_64) is
      pragma Unreferenced (Sent_Ms);
   begin
      Link.Feed (Frame);
   end To_Reassembler;

   --  A driver's action lost on the link is lost: pressed again
   procedure Ignore_Gap (Lost : Positive) is null;

   --  The DMI started again: the DMI asks for the picture itself
   procedure Ignore_Restart is null;

   --  The link to the DMI of cab A
   package Link_End is new DMI_Link_End
     (DMI => 1, Role => DMI_Link_Frame.Source,
      Capacity => 4096, Handle => To_Reassembler,
      Missed => Ignore_Gap, Restarted => Ignore_Restart);

   --  The simulator's time for its frames, advanced with its steps
   Now_Ms : Unsigned_32 := 0;

   --  One protocol frame as one link frame
   procedure Emit (The_Type : Msg_Type_T;
                   Payload  : Stream_Element_Array) is
      Header : Stream_Element_Array (1 .. Header_Length);
      Offset : Stream_Element_Offset := Header'First;
   begin
      Put_Header (Header, Offset, The_Type, Payload'Length);
      Link_Stream.Send_Frames
        (Header & Payload, Channel, Link_End.Send'Unrestricted_Access);
   end Emit;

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
   Link_End.Start_Sender (Link_Stream.Epoch_Now);
   Create_Socket (Client);
   Address.Addr := Inet_Addr ("127.0.0.1");
   Address.Port := 1338;
   Connect_Socket (Client, Address);
   Channel := Stream (Client);

   loop
      Receive_Available;
      Now_Ms := Now_Ms + 100;
      Link_End.Set_Time (Unsigned_64 (Now_Ms));

      if Auto_Drive then
         EVC_Driver.Auto_Drive;
      end if;

      EVC_Mock.Step (0.1, Emit'Unrestricted_Access);

      Next_Step := Next_Step + Step_Interval;
      delay until Next_Step;
   end loop;
end EVC_Sim;
