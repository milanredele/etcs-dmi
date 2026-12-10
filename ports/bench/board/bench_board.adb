--  ETCS on-board on the bench
--  The board's side of the tunnel: implementation.

with Bench_Tunnel; use Bench_Tunnel;
with EVC_Config;
with EVC_Core;
with EVC_Outbox;
with EVC_Ports;
with Interfaces; use Interfaces;

package body Bench_Board is

   use type EVC_Config.Status_T;

   pragma Compile_Time_Error
     (EVC_Config.Max_Image_Length > Max_Payload,
      "an image of the largest format does not fit a record");
   pragma Compile_Time_Error
     (EVC_Outbox.Capacity > Max_Payload,
      "an output record does not fit a record");
   pragma Compile_Time_Error
     (EVC_Ports.Port_T'Pos (EVC_Ports.Port_T'Last) /= Natural (Last_Port),
      "the ports are not the kinds 0 .. Last_Port");

   Parser : Parser_T;

   --  One take of the cycle takes everything (EVC_Core.Take_Outputs)
   Outputs : EVC_Bytes.Byte_Array (1 .. EVC_Outbox.Take_Room) :=
     (others => 0);

   --  The last image offered was not accepted
   Image_Refused : Boolean := False;

   Answered : Natural := 0;

   function Records return Natural is (Parser.Records);
   function Dropped return Natural is (Parser.Dropped);
   function Turns return Natural is (Answered);

   function Sat_16 (N : Natural) return Unsigned_16 is
     (Unsigned_16 (Natural'Min (N, Natural (Unsigned_16'Last))));

   procedure Send_Status is
      S : constant Status_Record_T :=
        (Failed        => EVC_Core.Failed,
         Config_Status => EVC_Config.Status_T'Pos (EVC_Config.Last_Status),
         Loaded        => EVC_Config.Loaded,
         Rejections    => Sat_16 (EVC_Config.Rejections),
         Dropped       => Sat_16 (Parser.Dropped),
         Time_Ms       => Unsigned_64 (EVC_Core.Time_Ms));
   begin
      Send (Header (Status, Status_Length));
      Send (Encode (S));
      if Answered < Natural'Last then
         Answered := Answered + 1;
      end if;
   end Send_Status;

   procedure Cycle (Dt : Unsigned_32) is
      Last : Natural;
   begin
      if Image_Refused and then not EVC_Core.Failed then
         EVC_Core.Enter_Failure;
      end if;
      EVC_Core.Tick (Natural (Unsigned_32'Min (Dt,
                                               Unsigned_32 (Natural'Last))));
      EVC_Core.Take_Outputs (Outputs, Last);
      if Last >= Outputs'First then
         Send (Outputs (Outputs'First .. Last));
      end if;
      Send_Status;
   end Cycle;

   --  The record Parser holds
   procedure Act is
      Payload : EVC_Bytes.Byte_Array renames Parser.Data (1 .. Parser.Length);
   begin
      if Parser.Kind <= Last_Port then
         EVC_Core.Handle_Input
           (EVC_Ports.Port_T'Val (Natural (Parser.Kind)), Payload);
         return;
      end if;
      case Parser.Kind is
         when Initialise =>
            EVC_Core.Initialise;
         when Configure =>
            --  an image offered to a running on-board is refused and
            --  leaves it running on the image it has (EVC_Core.Configure)
            EVC_Core.Configure (Payload);
            if EVC_Config.Last_Status /= EVC_Config.Refused_In_Service then
               Image_Refused :=
                 EVC_Config.Last_Status /= EVC_Config.Accepted;
               if Image_Refused then
                  EVC_Core.Enter_Failure;
               end if;
            end if;
         when Set_UTC =>
            EVC_Core.Set_UTC (EVC_Bytes.Get_U32 (Payload, 1));
         when Enter_Failure =>
            EVC_Core.Enter_Failure;
         when Tick =>
            Cycle (EVC_Bytes.Get_U32 (Payload, 1));
         when Sync =>
            Send_Status;
         when others =>
            --  Valid admits no other kind from the PC
            null;
      end case;
   end Act;

   procedure Receive (Data : EVC_Bytes.Byte_Array) is
      Complete : Boolean;
   begin
      for B of Data loop
         Push (Parser, From_PC, B, Complete);
         if Complete then
            Act;
         end if;
      end loop;
   end Receive;

end Bench_Board;
