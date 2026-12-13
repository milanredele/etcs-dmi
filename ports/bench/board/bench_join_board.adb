--  ETCS on-board on the bench
--  The board as a box on the train's Ethernet: implementation.

with Ada.Streams;      use Ada.Streams;
with Bench_Board;
with Bench_Pieces;
with Bench_Tunnel;
with DMI_Link_End;
with DMI_Link_Frame;
with EVC_Core;
with EVC_Modes;
with EVC_Position;
with Net_UDP;

package body Bench_Join_Board is

   use type Interfaces.Unsigned_32;
   use type EVC_Position.Cab_T;
   use type EVC_Bytes.Byte;
   use type EVC_Bytes.Byte_Array;

   --  the buffers without an initial value: written before they are
   --  read, they stay out of the target's image of initialised data
   Box   : Net_Box.Box_T;
   Now   : constant Net_Box.Time_T := 0;
   Frame : Net_Box.Frame_T;

   Payload : Net_Wire.Octets (1 .. Net_UDP.Max_Payload);

   Sender   : Bench_Pieces.Sender_T;
   Receiver : Bench_Pieces.Receiver_T;
   Piece    : EVC_Bytes.Byte_Array (1 .. Bench_Pieces.Max_Piece);

   C : Counters_T;

   procedure Count (N : in out Natural) is
   begin
      if N < Natural'Last then
         N := N + 1;
      end if;
   end Count;

   procedure Add (N : in out Natural; M : Natural) is
   begin
      N := (if N <= Natural'Last - M then N + M else Natural'Last);
   end Add;

   --  A payload to a partner, its frame to the controller
   procedure Send_To (To : Positive; Data : Net_Wire.Octets) is
      Length : Natural;
   begin
      Net_Box.Send (Box, To, Data, Now, Frame, Length);
      if Length > 0 then
         Send_Frame (Frame (1 .. Length));
      end if;
   end Send_To;

   --  The tunnel's piece put so far, to the PC
   procedure Cut_Piece is
      Length : Natural;
   begin
      Bench_Pieces.Cut (Sender, Piece, Length);
      if Length > 0 then
         Count (C.Pieces_Out);
         Add (C.Bytes_PC, Length);
         Send_To (PC_Partner, Net_Wire.Octets (Piece (1 .. Length)));
      end if;
   end Cut_Piece;

   procedure Tunnel_Send (Data : EVC_Bytes.Byte_Array) is
      Pos   : Natural := Data'First;
      Taken : Natural;
   begin
      while Pos <= Data'Last loop
         Bench_Pieces.Put (Sender, Data (Pos .. Data'Last), Taken);
         Pos := Pos + Taken;
         if Pos <= Data'Last then
            Cut_Piece;
         end if;
      end loop;
   end Tunnel_Send;

   --  The datagram being filled for each DMI, whole link frames
   type Datagram_T is record
      Data : Net_Wire.Octets (1 .. Net_UDP.Max_Payload);
      Used : Natural range 0 .. Net_UDP.Max_Payload := 0;
   end record;
   Out_A, Out_B : Datagram_T;

   Link_Out : Stream_Element_Array (1 .. 2_048);

   procedure Flush (D : in out Datagram_T; To : Positive) is
   begin
      if D.Used > 0 then
         Count (C.Datagrams_DMI);
         Add (C.Bytes_DMI, D.Used);
         Send_To (To, D.Data (1 .. D.Used));
         D.Used := 0;
      end if;
   end Flush;

   procedure Append (D    : in out Datagram_T;
                     To   : Positive;
                     Last : Stream_Element_Offset) is
      N : constant Natural := Natural (Last);
   begin
      if N = 0 or else N > Net_UDP.Max_Payload then
         return;
      end if;
      if N > Net_UDP.Max_Payload - D.Used then
         Flush (D, To);
      end if;
      for I in 1 .. N loop
         D.Data (D.Used + I) :=
           Net_Wire.Octet (Link_Out (Stream_Element_Offset (I)));
      end loop;
      D.Used := D.Used + N;
   end Append;

   function To_Stream (Data : EVC_Bytes.Byte_Array)
     return Stream_Element_Array is
      S : Stream_Element_Array (1 .. Stream_Element_Offset (Data'Length));
   begin
      for I in S'Range loop
         S (I) := Stream_Element
           (Data (Data'First + Natural (I) - 1));
      end loop;
      return S;
   end To_Stream;

   function To_Bytes (Data : Stream_Element_Array)
     return EVC_Bytes.Byte_Array is
      B : EVC_Bytes.Byte_Array (1 .. Natural (Data'Length));
   begin
      for I in B'Range loop
         B (I) := EVC_Bytes.Byte
           (Data (Data'First + Stream_Element_Offset (I) - 1));
      end loop;
      return B;
   end To_Bytes;

   procedure Count_DMI_Dropped;
   procedure Take_From (Cab   : EVC_Position.Cab_T;
                        Frame : EVC_Bytes.Byte_Array);

   procedure Handle_A (Frame : Stream_Element_Array;
                       Sent_Ms : Interfaces.Unsigned_64) is
      pragma Unreferenced (Sent_Ms);
   begin
      Take_From (EVC_Position.Cab_A, To_Bytes (Frame));
   end Handle_A;

   procedure Handle_B (Frame : Stream_Element_Array;
                       Sent_Ms : Interfaces.Unsigned_64) is
      pragma Unreferenced (Sent_Ms);
   begin
      Take_From (EVC_Position.Cab_B, To_Bytes (Frame));
   end Handle_B;

   --  The on-board's ends ignore Missed (a driver's action lost is
   --  pressed again) and Restarted (a source never calls it)
   procedure Missed (Lost : Positive) is null;
   procedure Restarted is null;

   package Link_A is new DMI_Link_End
     (DMI => 1, Role => DMI_Link_Frame.Source, Capacity => 1_024,
      Handle => Handle_A, Missed => Missed, Restarted => Restarted);
   package Link_B is new DMI_Link_End
     (DMI => 2, Role => DMI_Link_Frame.Source, Capacity => 1_024,
      Handle => Handle_B, Missed => Missed, Restarted => Restarted);

   --  A protocol frame to the DMI of a cab, at the on-board's time now
   procedure Send_To_DMI (Cab : EVC_Position.Cab_T;
                          Data : Stream_Element_Array) is
      Last : Stream_Element_Offset;
      Ms   : constant Interfaces.Unsigned_64 :=
        Interfaces.Unsigned_64 (EVC_Core.Time_Ms);
   begin
      case Cab is
         when EVC_Position.Cab_A =>
            Link_A.Set_Time (Ms);
            Link_A.Send (Data, Link_Out, Last);
            Append (Out_A, Cab_A_Partner, Last);
         when EVC_Position.Cab_B =>
            Link_B.Set_Time (Ms);
            Link_B.Send (Data, Link_Out, Last);
            Append (Out_B, Cab_B_Partner, Last);
         when EVC_Position.No_Cab =>
            null;
      end case;
   end Send_To_DMI;

   --  MSG_MODE_LEVEL (16#02#) whose mode, the first byte after the
   --  frame's head of five, is IS (the protocol's position of the mode
   --  Isolation, Supplementary_Driving_Info.Mode_T'Pos (M_IS))
   Mode_Level : constant := 16#02#;
   Mode_IS    : constant := 17;

   function Tells_Isolation (Data : EVC_Bytes.Byte_Array) return Boolean is
     (Data'Length > 5
      and then Data (Data'First) = Mode_Level
      and then Data (Data'First + 5) = Mode_IS);

   --  A DMI record of the cycle to the DMI of the active cab; the mode
   --  IS to the DMI of every cab, whichever is active and when none is
   --  (the user's decision of 2026-12-13: every cab's DMI is told the
   --  isolation; SUBSET-026 4.4.3.1.2, 4.4.7.1.4)
   procedure DMI_Out (Data : EVC_Bytes.Byte_Array) is
   begin
      if Tells_Isolation (Data) then
         for Cab in EVC_Position.Cab_A .. EVC_Position.Cab_B loop
            Send_To_DMI (Cab, To_Stream (Data));
         end loop;
      elsif EVC_Position.Active_Cab = EVC_Position.No_Cab then
         Count (C.Not_Served);
      else
         Send_To_DMI (EVC_Position.Active_Cab, To_Stream (Data));
      end if;
   end DMI_Out;

   --  MSG_DARK_SCREEN without a payload (the on-board not isolated), and
   --  with the flag DMI_Protocol.Dark_Screen_Isolated (it is)
   Dark          : constant Stream_Element_Array := (16#13#, 0, 0, 0, 0);
   Dark_Isolated : constant Stream_Element_Array :=
     (16#13#, 1, 0, 0, 0, 1);

   --  The dark screen to the DMI of a cab, saying whether the on-board
   --  is isolated (its mode after the cycle: the mode IS told in the
   --  cycle's records and this frame after them agree)
   procedure Send_Dark (Cab : EVC_Position.Cab_T) is
      use type EVC_Modes.Mode_T;
   begin
      Send_To_DMI (Cab, (if EVC_Core.Mode = EVC_Modes.M_IS
                         then Dark_Isolated else Dark));
      if Cab = EVC_Position.Cab_A then
         Count (C.Dark_A);
      elsif Cab = EVC_Position.Cab_B then
         Count (C.Dark_B);
      end if;
   end Send_Dark;

   --  The cycles seen at the last turn's end
   Seen_Cycles : Natural := 0;

   function Board_Cycles return Natural;

   --  After a cycle that completed with an on-board that has not failed:
   --  the dark screen to the DMI of each cab that is not active. None
   --  from a failed on-board, whose cab is the one of its last cycle
   --  before the failure, and none in a failure state of the board,
   --  which completes no cycle: the DMIs show their failure picture
   --  after the silence
   procedure Dark_After_Cycle is
      Cycles : constant Natural := Board_Cycles;
   begin
      if Cycles = Seen_Cycles then
         return;
      end if;
      Seen_Cycles := Cycles;
      if EVC_Core.Failed then
         return;
      end if;
      for Cab in EVC_Position.Cab_A .. EVC_Position.Cab_B loop
         if Cab /= EVC_Position.Active_Cab then
            Send_Dark (Cab);
         end if;
      end loop;
   end Dark_After_Cycle;

   --  The board's turn ended: the dark screens, the DMIs' datagrams,
   --  then the tunnel's last piece (the status in it)
   procedure Turn_End is
   begin
      Dark_After_Cycle;
      Flush (Out_A, Cab_A_Partner);
      Flush (Out_B, Cab_B_Partner);
      Cut_Piece;
   end Turn_End;

   package Board is new Bench_Board
     (Send         => Tunnel_Send,
      Period_Ms    => Period_Ms,
      Max_Overruns => Max_Overruns,
      DMI_Link     => True,
      Send_DMI     => DMI_Out,
      End_Turn     => Turn_End,
      Carry_Kept   => True);

   function Board_Cycles return Natural is (Board.Cycles);

   --  The epoch of the links written to the PC's store
   procedure Write_Epoch (E : Interfaces.Unsigned_32) is
   begin
      Tunnel_Send (Bench_Tunnel.Header (Bench_Tunnel.Epoch, 4)
                   & (EVC_Bytes.Byte (E mod 256),
                      EVC_Bytes.Byte (E / 2**8 mod 256),
                      EVC_Bytes.Byte (E / 2**16 mod 256),
                      EVC_Bytes.Byte (E / 2**24)));
      Cut_Piece;
   end Write_Epoch;

   procedure Count_DMI_Dropped is
   begin
      Board.Count_DMI_Dropped;
   end Count_DMI_Dropped;

   --  The driver's isolation: MSG_DRIVER_ACTION (16#40#) whose action,
   --  the first byte after the frame's head of five, is 20 (the
   --  protocol's "isolate the ERTMS/ETCS on-board equipment")
   Driver_Action : constant := 16#40#;
   Head_Length   : constant := 5;
   Isolate       : constant := 20;

   function Is_Isolation (Frame : EVC_Bytes.Byte_Array) return Boolean is
     (Frame'Length > Head_Length
      and then Frame (Frame'First) = Driver_Action
      and then Frame (Frame'First + Head_Length) = Isolate);

   procedure Take_From (Cab : EVC_Position.Cab_T;
                        Frame : EVC_Bytes.Byte_Array) is
   begin
      if EVC_Position.Active_Cab = Cab or else Is_Isolation (Frame) then
         if EVC_Position.Active_Cab /= Cab then
            Count (C.Isolations);
         end if;
         Note_DMI (Board.Cycles, EVC_Position.Cab_T'Pos (Cab), Frame);
         Board.Take_DMI (Frame);
      else
         if Cab = EVC_Position.Cab_A then
            Count (C.Dropped_A);
         else
            Count (C.Dropped_B);
         end if;
         Count_DMI_Dropped;
      end if;
   end Take_From;

   --  Nothing to the DMIs: the first frame of the new run is the first
   --  cycle's (its dark screens, or the picture to the active cab's DMI)
   procedure Start (Config : Net_Box.Config_T;
                    Epoch  : Interfaces.Unsigned_32) is
   begin
      Net_Box.Start (Box, Config);
      Link_A.Start_Sender (Epoch + 1);
      Link_B.Start_Sender (Epoch + 1);
      Write_Epoch (Epoch + 1);
   end Start;

   procedure Receive_Frame (Frame : Net_Wire.Octets) is
      Got    : Boolean;
      From   : Net_Box.Partner_Index;
      Length : Net_Box.Payload_Length_T;
      Ok     : Boolean;
      Owed   : Natural;
   begin
      Net_Box.Receive (Box, Frame, Now, Got, From, Payload, Length);
      if Got then
         case From is
            when PC_Partner =>
               Bench_Pieces.Check
                 (Receiver, EVC_Bytes.Byte_Array (Payload (1 .. Length)),
                  Ok);
               if Ok then
                  Count (C.Pieces_In);
                  Board.Receive
                    (EVC_Bytes.Byte_Array
                       (Payload (Bench_Pieces.Head_Length + 1
                                 .. Length - Bench_Pieces.Check_Length)));
               end if;
            when Cab_A_Partner =>
               Link_A.Receive_Datagram
                 (To_Stream (EVC_Bytes.Byte_Array (Payload (1 .. Length))));
            when Cab_B_Partner =>
               Link_B.Receive_Datagram
                 (To_Stream (EVC_Bytes.Byte_Array (Payload (1 .. Length))));
         end case;
      end if;
      loop
         Net_Box.Take_Frame (Box, Bench_Join_Board.Frame, Owed);
         exit when Owed = 0;
         Send_Frame (Bench_Join_Board.Frame (1 .. Owed));
      end loop;
   end Receive_Frame;

   function Tunnel_Broken return Boolean is (Receiver.Broken);

   function Tunnel_Reason return String is (Bench_Pieces.Image (Receiver));

   function Counters return Counters_T is
      R : Counters_T := C;
   begin
      R.Cycles := Board_Cycles;
      R.Lost_A := Link_A.Counters.Lost;
      R.Stale_A := Link_A.Counters.Stale;
      R.Corrupted_A := Link_A.Counters.Corrupted;
      return R;
   end Counters;

end Bench_Join_Board;
