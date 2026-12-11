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

with DMI_Link_CRC;

package body DMI_Link_Frame
  with SPARK_Mode
is

   procedure Count (N : in out Natural) is
   begin
      if N < Natural'Last then
         N := N + 1;
      end if;
   end Count;

   procedure Add (N : in out Natural; More : Natural) is
   begin
      N := (if Natural'Last - N < More then Natural'Last else N + More);
   end Add;

   function Byte_Of (Value : Unsigned_32; Index : Natural)
     return Stream_Element
   is (Stream_Element (Shift_Right (Value, 8 * Index) and 16#FF#))
   with Pre => Index <= 3;

   --  The COBS encoding of Head & Frame & the check of both, delimited,
   --  at Output from its first byte
   procedure Stuff (Head   : Stream_Element_Array;
                    Frame  : Stream_Element_Array;
                    Check  : Unsigned_32;
                    Output : in out Stream_Element_Array;
                    Last   : out Stream_Element_Offset)
   with Pre => Head'First = 1 and then Head'Last = Head_Length
                 and then Frame'Length <= Max_Frame_Length
                 and then Frame'First >= 1
                 and then Frame'Last < Stream_Element_Offset'Last / 2
                 and then Output'First >= 1
                 and then Output'Last < Stream_Element_Offset'Last / 2
                 and then Output'Length >= Encoded_Max (Frame'Length),
        Post => Last in Output'Range
   is
      Raw_Length : constant Stream_Element_Count :=
        Head_Length + Frame'Length + Check_Length;

      function Raw_Byte (I : Stream_Element_Offset) return Stream_Element is
        (if I <= Head_Length then Head (I)
         elsif I <= Head_Length + Frame'Length
         then Frame (Frame'First + (I - Head_Length - 1))
         else Byte_Of (Check, Natural (I - Head_Length - Frame'Length - 1)))
      with Pre => I in 1 .. Raw_Length
                    and then Head'First = 1 and then Head'Last = Head_Length;

      --  Code_At the code byte of the open block, Code its value (one
      --  more than the bytes written in it), At_Out the next byte, Blocks
      --  the blocks closed full (254 bytes and no 0 after them)
      Code_At : Stream_Element_Offset := Output'First;
      Code    : Stream_Element_Offset := 1;
      At_Out  : Stream_Element_Offset := Output'First + 1;
      Blocks  : Stream_Element_Count := 0;
      B       : Stream_Element;
   begin
      for I in 1 .. Raw_Length loop
         pragma Loop_Invariant
           (Code in 1 .. 254
            and then Blocks * 254 + (Code - 1) <= I - 1
            and then At_Out = Output'First + I + Blocks
            and then Code_At in Output'First .. At_Out - 1);
         B := Raw_Byte (I);
         if B = 0 then
            Output (Code_At) := Stream_Element (Code);
            Code_At := At_Out;
            Code := 1;
            At_Out := At_Out + 1;
         else
            Output (At_Out) := B;
            At_Out := At_Out + 1;
            Code := Code + 1;
            if Code = 255 then
               Output (Code_At) := 255;
               Code_At := At_Out;
               At_Out := At_Out + 1;
               Blocks := Blocks + 1;
               Code := 1;
            end if;
         end if;
      end loop;
      Output (Code_At) := Stream_Element (Code);
      Output (At_Out) := Delimiter;
      Last := At_Out;
   end Stuff;

   ------------
   -- Encode --
   ------------

   procedure Encode (S      : in out Sender_T;
                     Frame  : Stream_Element_Array;
                     Output : in out Stream_Element_Array;
                     Last   : out Stream_Element_Offset)
   is
      Low  : constant Unsigned_32 := Unsigned_32 (S.Time and 16#FFFF_FFFF#);
      High : constant Unsigned_32 := Unsigned_32 (Shift_Right (S.Time, 32));
      Head : constant Stream_Element_Array (1 .. Head_Length) :=
        (Stream_Element (S.DMI),
         Byte_Of (S.Epoch, 0), Byte_Of (S.Epoch, 1),
         Byte_Of (S.Epoch, 2), Byte_Of (S.Epoch, 3),
         Byte_Of (S.Next, 0), Byte_Of (S.Next, 1),
         Byte_Of (S.Next, 2), Byte_Of (S.Next, 3),
         Byte_Of (Low, 0), Byte_Of (Low, 1),
         Byte_Of (Low, 2), Byte_Of (Low, 3),
         Byte_Of (High, 0), Byte_Of (High, 1),
         Byte_Of (High, 2), Byte_Of (High, 3));
   begin
      Last := Output'First - 1;
      if Frame'Length > Max_Frame_Length
        or else Output'Length < Encoded_Max (Frame'Length)
      then
         return;
      end if;
      Stuff (Head, Frame,
             DMI_Link_CRC.Final
               (DMI_Link_CRC.Update
                  (DMI_Link_CRC.Update (DMI_Link_CRC.Initial, Head), Frame)),
             Output, Last);
      S.Next := S.Next + 1;
   end Encode;

   --------------
   -- Set_Time --
   --------------

   procedure Set_Time (S : in out Sender_T; Ms : Time_T) is
   begin
      S.Time := Ms;
   end Set_Time;

   -------------
   -- Set_DMI --
   -------------

   procedure Set_DMI (D : in out Decoder_T; DMI : DMI_Id_T) is
   begin
      D.DMI := DMI;
   end Set_DMI;

   procedure Set_Role (D : in out Decoder_T; Role : Role_T) is
   begin
      D.Role := Role;
   end Set_Role;

   procedure Set_Epoch (D : in out Decoder_T; E : Epoch_T) is
   begin
      D.Order := (Known     => True,
                  Epoch     => (if E = No_Epoch then 1 else E),
                  Synced    => False,
                  Last_Seq  => 0,
                  Last_Echo => 0);
   end Set_Epoch;

   procedure Set_Now (D : in out Decoder_T; Ms : Time_T) is
   begin
      D.Now := Ms;
   end Set_Now;

   procedure Forget (D : in out Decoder_T) is
   begin
      D.Order := (Known => False, Epoch => No_Epoch, Synced => False,
                  Last_Seq => 0, Last_Echo => 0);
   end Forget;

   --  Ready for the next frame's first code byte
   procedure Begin_Frame (D : in out Decoder_T)
   with Post => D.Role = D.Role'Old and then D.Order = D.Order'Old
                  and then D.Now = D.Now'Old
                  and then D.Got_Epoch = D.Got_Epoch'Old
                  and then D.Got_Seq = D.Got_Seq'Old
                  and then D.Sent = D.Sent'Old
   is
   begin
      D.Count := 0;
      D.Remaining := 0;
      D.Zero_Due := False;
      D.In_Frame := False;
      D.Overflow := False;
   end Begin_Frame;

   -----------
   -- Reset --
   -----------

   procedure Reset (D : in out Decoder_T) is
   begin
      Begin_Frame (D);
      D.Ready_Last := 0;
      D.Lost := 0;
      D.Restart := False;
   end Reset;

   ---------------------
   -- End_Of_Datagram --
   ---------------------

   procedure End_Of_Datagram (D : in out Decoder_T) is
   begin
      if D.In_Frame then
         Count (D.Counts.Corrupted);
      end if;
      Begin_Frame (D);
   end End_Of_Datagram;

   --  One unstuffed byte of the frame being received
   procedure Append (D : in out Decoder_T; B : Stream_Element)
   with Post => D.Role = D.Role'Old and then D.Order = D.Order'Old
                  and then D.Now = D.Now'Old
   is
   begin
      if D.Count < D.Raw'Last then
         D.Count := D.Count + 1;
         D.Raw (D.Count) := B;
      else
         D.Overflow := True;
      end if;
   end Append;

   --  The frames missing between Last and Seq when Seq is newer (0 else)
   function Missing (Last, Seq : Sequence_T) return Natural is
     (if Newer_Seq (Seq, Last) then Natural (Seq - Last - 1) else 0);

   --  The little endian u32 of the frame being received at First
   function U32_At (D : Decoder_T; First : Stream_Element_Offset)
     return Unsigned_32
   is (Unsigned_32 (D.Raw (First))
       or Shift_Left (Unsigned_32 (D.Raw (First + 1)), 8)
       or Shift_Left (Unsigned_32 (D.Raw (First + 2)), 16)
       or Shift_Left (Unsigned_32 (D.Raw (First + 3)), 24))
   with Pre => First >= 1 and then First <= D.Count - 3
                 and then D.Count <= D.Raw'Last;

   --  The role's rule for a frame that passed the checks, its epoch,
   --  sequence and time in D (Got_Epoch, Got_Seq, Sent): taken (Ready,
   --  the order, Lost and Restart set) or Stale
   procedure Judge (D : in out Decoder_T; Ready : out Boolean)
   with Post =>
     D.Count = D.Count'Old and then D.Role = D.Role'Old
     and then D.Now = D.Now'Old and then D.Got_Epoch = D.Got_Epoch'Old
     and then D.Got_Seq = D.Got_Seq'Old and then D.Sent = D.Sent'Old
     and then
       (if Ready then
          Is_Taken (D.Role, D.Order.Known'Old, D.Order.Epoch'Old,
                    D.Order.Synced'Old, D.Order.Last_Seq'Old,
                    D.Order.Last_Echo'Old, D.Now, D.Got_Epoch, D.Got_Seq,
                    D.Sent)
          and then D.Order = (Known => True, Epoch => D.Got_Epoch,
                              Synced => True, Last_Seq => D.Got_Seq,
                              Last_Echo => D.Sent)
        else D.Order = D.Order'Old)
   is
      O : constant Order_T := D.Order;
   begin
      Ready := Is_Taken (D.Role, O.Known, O.Epoch, O.Synced, O.Last_Seq,
                         O.Last_Echo, D.Now, D.Got_Epoch, D.Got_Seq, D.Sent);
      D.Restart := False;
      if not Ready then
         Count (D.Counts.Stale);
         return;
      end if;
      if D.Role = Follower and then O.Epoch /= D.Got_Epoch then
         --  the first frame since the start, or the source restarted:
         --  its frames 0 .. Seq - 1 of the epoch missing (after a start
         --  of its own, not counted)
         D.Restart := True;
         D.Lost := (if O.Known and then D.Got_Seq < 2**31
                    then Natural (D.Got_Seq) else 0);
         Count (D.Counts.Restarts);
      elsif not O.Known or else not O.Synced then
         D.Restart := D.Role = Follower;
         D.Lost := 0;
      else
         D.Lost := Missing (O.Last_Seq, D.Got_Seq);
      end if;
      if D.Lost > 0 then
         Count (D.Counts.Gaps);
         Add (D.Counts.Lost, D.Lost);
      end if;
      D.Order := (Known => True, Epoch => D.Got_Epoch, Synced => True,
                  Last_Seq => D.Got_Seq, Last_Echo => D.Sent);
   end Judge;

   --  The frame ended by a delimiter: taken (Ready) or dropped and counted
   procedure Complete (D : in out Decoder_T; Ready : out Boolean)
   with Post =>
     D.Role = D.Role'Old and then D.Now = D.Now'Old
     and then
       (if Ready then
          Is_Taken (D.Role, D.Order.Known'Old, D.Order.Epoch'Old,
                    D.Order.Synced'Old, D.Order.Last_Seq'Old,
                    D.Order.Last_Echo'Old, D.Now, D.Got_Epoch, D.Got_Seq,
                    D.Sent)
          and then D.Order = (Known => True, Epoch => D.Got_Epoch,
                              Synced => True, Last_Seq => D.Got_Seq,
                              Last_Echo => D.Sent)
        else D.Order = D.Order'Old)
   is
      Received : Unsigned_32;
      Length   : Unsigned_32;
   begin
      Ready := False;
      if D.Overflow then
         Count (D.Counts.Oversized);
         return;
      end if;
      if D.Remaining /= 0 or else D.Count < Min_Raw_Length
        or else D.Count > D.Raw'Last
      then
         Count (D.Counts.Corrupted);
         return;
      end if;
      Received := U32_At (D, D.Count - 3);
      if DMI_Link_CRC.CRC_32 (D.Raw (1 .. D.Count - Check_Length))
        /= Received
      then
         Count (D.Counts.Corrupted);
         return;
      end if;
      Length := U32_At (D, Head_Length + 2);
      if Length /= Unsigned_32 (D.Count - Min_Raw_Length) then
         Count (D.Counts.Malformed);
         return;
      end if;
      if DMI_Id_T (D.Raw (1)) /= D.DMI then
         Count (D.Counts.Foreign);
         return;
      end if;
      D.Got_Epoch := U32_At (D, 2);
      D.Got_Seq := U32_At (D, 6);
      D.Sent := Time_T (U32_At (D, 10))
        or Shift_Left (Time_T (U32_At (D, 14)), 32);
      Judge (D, Ready);
      if Ready then
         D.Ready_Last := D.Count - Check_Length;
         Count (D.Counts.Accepted);
      end if;
   end Complete;

   ----------
   -- Push --
   ----------

   procedure Push (D     : in out Decoder_T;
                   Byte  : Stream_Element;
                   Ready : out Boolean)
   is
   begin
      Ready := False;
      if Byte = Delimiter then
         if D.In_Frame then
            Complete (D, Ready);
         end if;
         Begin_Frame (D);
         return;
      end if;
      if D.Ready_Last > 0 and then not D.In_Frame then
         --  the frame handed over is overwritten from here
         D.Ready_Last := 0;
      end if;
      D.In_Frame := True;
      if D.Overflow then
         return;
      elsif D.Remaining = 0 then
         if D.Zero_Due then
            Append (D, 0);
         end if;
         D.Remaining := Byte - 1;
         D.Zero_Due := Byte < 255;
      else
         Append (D, Byte);
         D.Remaining := D.Remaining - 1;
      end if;
   end Push;

   function Frame (D : Decoder_T) return Stream_Element_Array is
     (if D.Ready_Last > Head_Length and then D.Ready_Last <= D.Raw'Last
      then D.Raw (Head_Length + 1 .. D.Ready_Last)
      else D.Raw (1 .. 0));

   function Lost_Before (D : Decoder_T) return Natural is (D.Lost);

   function Restart_Before (D : Decoder_T) return Boolean is (D.Restart);

   function Counters (D : Decoder_T) return Counters_T is (D.Counts);

   ----------
   -- Feed --
   ----------

   procedure Feed (D : in out Decoder_T; Data : Stream_Element_Array) is
      Ready : Boolean;
   begin
      for I in Data'Range loop
         Push (D, Data (I), Ready);
         if Ready and then D.Ready_Last <= D.Raw'Last then
            Handle (D.Raw (Head_Length + 1 .. D.Ready_Last),
                    (Lost => D.Lost, Restart => D.Restart,
                     Epoch => D.Order.Epoch, Sent_Ms => D.Sent));
         end if;
      end loop;
   end Feed;

end DMI_Link_Frame;
