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

--  A generic is proved per instance (common/link_proof, etcs_link.gpr)
pragma Warnings
  (GNATprove, Off, "generic compilation unit is not analyzed",
   Reason => "proved in the instances of DMI_Link_Proof");

package body DMI_Link_End
  with SPARK_Mode
is

   Size : constant Capacity_T :=
     (if Capacity < Protocol_Header_Length
      then Capacity_For (Protocol_Header_Length)
      elsif Capacity > Max_Frame_Length
      then Capacity_For (Max_Frame_Length)
      else Capacity_For (Capacity));

   Decoder : Decoder_T (Size);
   Sender  : Sender_T := Start (DMI, 0);

   procedure Take (Frame : Stream_Element_Array; Arrival : Arrival_T) is
   begin
      if Arrival.Restart then
         Restarted;
      elsif Arrival.Lost > 0 then
         Missed (Arrival.Lost);
      end if;
      Handle (Frame, Arrival.Sent_Ms);
   end Take;

   procedure Feed_All is new Feed (Take);

   procedure Receive (Data : Stream_Element_Array) is
   begin
      Feed_All (Decoder, Data);
   end Receive;

   procedure Receive_Datagram (Data : Stream_Element_Array) is
   begin
      End_Of_Datagram (Decoder);
      Feed_All (Decoder, Data);
      End_Of_Datagram (Decoder);
   end Receive_Datagram;

   procedure Reset_Receiver is
   begin
      Reset (Decoder);
   end Reset_Receiver;

   procedure Start_Sender (Epoch : Unsigned_32) is
   begin
      Sender := Start (DMI, Epoch);
   end Start_Sender;

   procedure Set_Time (Ms : Unsigned_32) is
   begin
      DMI_Link_Frame.Set_Time (Sender, Ms);
   end Set_Time;

   procedure Send (Frame  : Stream_Element_Array;
                   Output : in out Stream_Element_Array;
                   Last   : out Stream_Element_Offset) is
   begin
      Encode (Sender, Frame, Output, Last);
   end Send;

   procedure Send_Frames (Frames : Stream_Element_Array;
                          Output : in out Stream_Element_Array;
                          Last   : out Stream_Element_Offset)
   is
      At_F : Stream_Element_Offset := Frames'First;
      Size : Stream_Element_Offset;
      Sent : Stream_Element_Offset;
   begin
      Last := Output'First - 1;
      while At_F <= Frames'Last
        and then Frames'Last - At_F >= Protocol_Header_Length - 1
      loop
         pragma Loop_Invariant
           (At_F >= Frames'First
            and then (Last = Output'First - 1 or else Last in Output'Range));
         --  the length of the protocol frame, little endian
         Size := Stream_Element_Offset (Frames (At_F + 1))
           + 256 * Stream_Element_Offset (Frames (At_F + 2))
           + 65_536 * Stream_Element_Offset (Frames (At_F + 3))
           + 16_777_216 * Stream_Element_Offset (Frames (At_F + 4));
         exit when Size > Frames'Last - At_F - Protocol_Header_Length + 1
           or else Last >= Output'Last;
         Size := Size + Protocol_Header_Length;
         Encode (Sender, Frames (At_F .. At_F + Size - 1),
                 Output (Last + 1 .. Output'Last), Sent);
         exit when Sent = Last;
         Last := Sent;
         At_F := At_F + Size;
      end loop;
   end Send_Frames;

   function Counters return Counters_T is (DMI_Link_Frame.Counters (Decoder));

begin
   Set_DMI (Decoder, DMI);
end DMI_Link_End;
