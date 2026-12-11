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

   --  Capacity_For's sum written out: static in an instance with a static
   --  Capacity, so that the decoder has a fixed size (no implicit heap
   --  allocation under the on-board's restrictions)
   Size : constant Capacity_T :=
     (if Capacity < Protocol_Header_Length
      then Protocol_Header_Length + Head_Length + Check_Length
      elsif Capacity > Max_Frame_Length
      then Max_Frame_Length + Head_Length + Check_Length
      else Capacity + Head_Length + Check_Length);

   Decoder : Decoder_T (Size);

   --  The end's role, the formal's, set at the elaboration: a variable,
   --  so that the analysis of each instance keeps the other role's
   --  branches
   Mode : Role_T;
   Sender  : Sender_T := Start (DMI, No_Epoch);

   --  A source: Start_Sender called. A follower: its epoch adopted, its
   --  first start request sent (Asked) and the epoch it had taken then
   --  (Floor)
   Has_Started : Boolean := False;
   Asked       : Boolean := False;
   Floor       : Epoch_T := No_Epoch;

   --  The sender in Epoch from sequence 0, its time kept
   procedure Restart_Sender (Epoch : Epoch_T) is
      Time : constant Time_T := Sender.Time;
   begin
      Sender := Start (DMI, Epoch);
      DMI_Link_Frame.Set_Time (Sender, Time);
   end Restart_Sender;

   procedure Take (Frame : Stream_Element_Array; Arrival : Arrival_T) is
   begin
      if Mode = Source then
         if Arrival.Start then
            --  the follower's start request: the epoch stepped
            Restart_Sender (Arrival.Epoch);
         end if;
      else
         DMI_Link_Frame.Set_Time (Sender, Arrival.Sent_Ms);
         if (if Has_Started then Arrival.Epoch /= Sender.Epoch
             else Asked and then Newer_Epoch (Arrival.Epoch, Floor))
         then
            Restart_Sender (Arrival.Epoch);
            Has_Started := True;
         end if;
      end if;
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
      if Mode = Source then
         Set_Epoch (Decoder, Epoch);
         Sender := Start (DMI, Epoch_Of (Decoder));
         Has_Started := True;
      end if;
   end Start_Sender;

   procedure Restart_Follower is
   begin
      if Mode = Follower then
         Restart_Sender (No_Epoch);
         Has_Started := False;
         Asked := False;
      end if;
   end Restart_Follower;

   procedure Set_Time (Ms : Unsigned_32) is
   begin
      if Mode = Source then
         DMI_Link_Frame.Set_Time (Sender, Ms);
      end if;
   end Set_Time;

   --  Frame may be sent now: always by a source or a follower with an
   --  epoch; by a follower without one only its start request, once it
   --  has taken a frame of the source
   function May_Send (Frame : Stream_Element_Array) return Boolean is
     (Mode = Source or else Has_Started
      or else (Has_Epoch (Decoder) and then Frame'Length > 0
               and then Frame (Frame'First) = Request));

   --  A frame went out: a follower's first start request fixes its floor
   procedure Note_Sent is
   begin
      if Mode = Follower and then not Has_Started and then not Asked then
         Asked := True;
         Floor := Epoch_Of (Decoder);
      end if;
   end Note_Sent;

   procedure Send (Frame  : Stream_Element_Array;
                   Output : in out Stream_Element_Array;
                   Last   : out Stream_Element_Offset) is
   begin
      Last := Output'First - 1;
      if May_Send (Frame) then
         Encode (Sender, Frame, Output, Last);
         if Last >= Output'First then
            Note_Sent;
         end if;
      end if;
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
         if May_Send (Frames (At_F .. At_F + Size - 1)) then
            Encode (Sender, Frames (At_F .. At_F + Size - 1),
                    Output (Last + 1 .. Output'Last), Sent);
            exit when Sent = Last;
            Note_Sent;
            Last := Sent;
         end if;
         At_F := At_F + Size;
      end loop;
   end Send_Frames;

   function Started return Boolean is (Has_Started);

   function Sending_Epoch return Unsigned_32 is (Sender.Epoch);

   function Counters return Counters_T is (DMI_Link_Frame.Counters (Decoder));

begin
   Mode := Role;
   Set_DMI (Decoder, DMI);
   Set_Role (Decoder, Role);
end DMI_Link_End;
