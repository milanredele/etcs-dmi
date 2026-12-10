--  ETCS DMI
--  The link between the on-board and a DMI: scenarios.

with Ada.Streams;     use Ada.Streams;
with DMI_Core;
with DMI_Link;
with DMI_Link_CRC;
with DMI_Link_End;
with DMI_Link_Frame;  use DMI_Link_Frame;
with DMI_Protocol;
with DMI_Test_Support;
with Interfaces;      use Interfaces;
with Test_Support;    use Test_Support;

package body DMI_Test_Link is

   Wire_Size : constant := 1024;
   subtype Wire_T is Stream_Element_Array (1 .. Wire_Size);

   --  A protocol frame of the type with Size bytes of payload, its length
   --  field Length (Size when negative: a true one)
   function Protocol_Frame (The_Type : Unsigned_8;
                            Size     : Stream_Element_Count;
                            Length   : Integer := -1)
                            return Stream_Element_Array
   is
      Result : Stream_Element_Array (1 .. Protocol_Header_Length + Size);
      Told   : constant Unsigned_32 :=
        (if Length < 0 then Unsigned_32 (Size) else Unsigned_32 (Length));
   begin
      Result (1) := Stream_Element (The_Type);
      for K in 0 .. 3 loop
         Result (Stream_Element_Offset (2 + K)) :=
           Stream_Element (Shift_Right (Told, 8 * K) and 16#FF#);
      end loop;
      for K in 1 .. Size loop
         --  zeros among the payload, so that the stuffing has work
         Result (Protocol_Header_Length + K) :=
           Stream_Element ((K * 37) mod 256);
      end loop;
      return Result;
   end Protocol_Frame;

   --  The link frame of Frame from S (its sequence advanced)
   function Link_Frame (S : in out Sender_T; Frame : Stream_Element_Array)
                        return Stream_Element_Array
   is
      Out_Buf : Wire_T := (others => 0);
      Last    : Stream_Element_Offset;
   begin
      Encode (S, Frame, Out_Buf, Last);
      return Out_Buf (1 .. Last);
   end Link_Frame;

   --  The receiving end under test: what it handed over, in order
   Taken      : Natural := 0;
   Last_Taken : Unsigned_8 := 0;
   Last_Size  : Stream_Element_Count := 0;
   Gap        : Natural := 0;

   procedure Note (Frame : Stream_Element_Array; Lost : Natural) is
   begin
      Taken := Taken + 1;
      Last_Taken := Unsigned_8 (Frame (Frame'First));
      Last_Size := Frame'Length;
      Gap := Lost;
   end Note;

   procedure Feed_Note is new Feed (Note);

   procedure Clear is
   begin
      Taken := 0;
      Last_Taken := 0;
      Last_Size := 0;
      Gap := 0;
   end Clear;

   function No_Zero (Data : Stream_Element_Array) return Boolean is
     (for all B of Data => B /= 0);

   --------------------------------------------------------------------
   --  The layout: the check value of the CRC, the bytes a frame costs,
   --  the frame back unchanged with its sequence
   --------------------------------------------------------------------

   procedure Scenario_Link_Layout is
      Digits_9 : constant Stream_Element_Array (1 .. 9) :=
        (49, 50, 51, 52, 53, 54, 55, 56, 57);
      S     : Sender_T := Start (1);
      D     : Decoder_T (Capacity_For (512));
      Hello : constant Stream_Element_Array := Protocol_Frame (16#43#, 0);
      Big   : constant Stream_Element_Array := Protocol_Frame (16#09#, 300);
      Small : constant Stream_Element_Array := Link_Frame (S, Hello);
      Large : constant Stream_Element_Array := Link_Frame (S, Big);
   begin
      Clear;
      Check (DMI_Link_CRC.CRC_32 (Digits_9) = 16#CBF4_3926#,
             "link: the CRC-32 of ""123456789"" is 16#CBF43926#");
      Check (Small'Length = Hello'Length + 9,
             "link: a protocol frame without payload costs 9 bytes more");
      Check (Large'Length = Big'Length + 10
               and then Large'Length <= Encoded_Max (Big'Length),
             "link: a frame of 305 bytes costs 10 bytes more");
      Check (Small (Small'Last) = 0 and then No_Zero (Small (1 .. Small'Last - 1))
               and then No_Zero (Large (1 .. Large'Last - 1)),
             "link: a frame ends on the delimiter and has no 0 inside");
      Feed_Note (D, Small);
      Check (Taken = 1 and then Last_Taken = 16#43# and then Last_Size = 5
               and then Gap = 0,
             "link: the first frame taken unchanged");
      Feed_Note (D, Large);
      Check (Taken = 2 and then Last_Size = Big'Length and then Gap = 0
               and then Frame (D) = Big,
             "link: a frame with zeros in its payload taken unchanged");
      Check (S.Next = 2, "link: the sender counts its frames from 0");
      Check (Counters (D).Accepted = 2 and then Counters (D).Corrupted = 0,
             "link: two frames accepted, none dropped");
   end Scenario_Link_Layout;

   --------------------------------------------------------------------
   --  Corruption: every single bit of a frame flipped in turn, between
   --  two good frames: never taken, the frame after it taken with the
   --  loss told, unless the bit was in its delimiter (the two merge)
   --------------------------------------------------------------------

   procedure Scenario_Link_Corruption is
      Payload : constant Stream_Element_Array := Protocol_Frame (16#01#, 21);
      Bad_Taken    : Natural := 0;
      Next_Missed  : Natural := 0;
      Told_Wrong   : Natural := 0;
      Flips        : Natural := 0;
      Uncounted    : Natural := 0;
   begin
      for Bit_At in 0 .. 8 * 40 - 1 loop
         declare
            S : Sender_T := Start (1);
            D : Decoder_T (Capacity_For (64));
            F0 : constant Stream_Element_Array := Link_Frame (S, Payload);
            F1 : Stream_Element_Array := Link_Frame (S, Payload);
            F2 : constant Stream_Element_Array := Link_Frame (S, Payload);
            Byte_At : constant Stream_Element_Offset :=
              F1'First + Stream_Element_Offset (Bit_At / 8);
         begin
            exit when Byte_At > F1'Last;
            Flips := Flips + 1;
            F1 (Byte_At) := F1 (Byte_At) xor
              Stream_Element (2 ** (Bit_At mod 8));
            Clear;
            Feed_Note (D, F0);
            Feed_Note (D, F1);
            if Taken /= 1 then
               Bad_Taken := Bad_Taken + 1;
            end if;
            Feed_Note (D, F2);
            if Byte_At = F1'Last then
               --  the delimiter lost: F1 and F2 are one corrupted frame
               if Taken /= 1 then
                  Next_Missed := Next_Missed + 1;
               end if;
            elsif Taken /= 2 then
               Next_Missed := Next_Missed + 1;
            elsif Gap /= 1 then
               Told_Wrong := Told_Wrong + 1;
            end if;
            if Counters (D).Corrupted = 0 then
               Uncounted := Uncounted + 1;
            end if;
         end;
      end loop;
      Check (Flips = 8 * (Payload'Length + 9),
             "link: every bit of a frame flipped once");
      Check (Bad_Taken = 0, "link: no corrupted frame taken");
      Check (Next_Missed = 0,
             "link: the frame after a corrupted one taken (but after a lost delimiter)");
      Check (Told_Wrong = 0,
             "link: the frame after a corrupted one tells one frame lost");
      Check (Uncounted = 0, "link: every corrupted frame counted");
   end Scenario_Link_Corruption;

   --------------------------------------------------------------------
   --  Repetition, reordering, loss, the wrap and the sender's restart
   --------------------------------------------------------------------

   procedure Scenario_Link_Sequence is
      Payload : constant Stream_Element_Array := Protocol_Frame (16#02#, 3);
      S  : Sender_T := Start (1);
      D  : Decoder_T (Capacity_For (64));
      F0 : constant Stream_Element_Array := Link_Frame (S, Payload);
      F1 : constant Stream_Element_Array := Link_Frame (S, Payload);
      F2 : constant Stream_Element_Array := Link_Frame (S, Payload);
      F3 : constant Stream_Element_Array := Link_Frame (S, Payload);
      F4 : constant Stream_Element_Array := Link_Frame (S, Payload);
   begin
      Clear;
      Feed_Note (D, F0);
      Feed_Note (D, F0);
      Check (Taken = 1 and then Counters (D).Stale = 1,
             "link: a repeated frame (sequence 0) dropped as stale");
      Feed_Note (D, F2);
      Check (Taken = 2 and then Gap = 1,
             "link: a frame overtaking one taken, one frame lost told");
      Feed_Note (D, F1);
      Check (Taken = 2 and then Counters (D).Stale = 2,
             "link: the overtaken frame dropped as stale");
      Feed_Note (D, F2);
      Check (Taken = 2 and then Counters (D).Stale = 3,
             "link: a repetition dropped as stale");
      Feed_Note (D, F4);
      Check (Taken = 3 and then Gap = 1 and then Counters (D).Lost = 2
               and then Counters (D).Gaps = 2,
             "link: a frame lost, the gap told and counted");
      Feed_Note (D, F3);
      Check (Taken = 3, "link: the lost frame arriving late dropped");

      --  the wrap: 65534, 65535, then 1 (0 is the start only)
      S.Next := 65_534;
      declare
         W1 : constant Stream_Element_Array := Link_Frame (S, Payload);
         W2 : constant Stream_Element_Array := Link_Frame (S, Payload);
         W3 : constant Stream_Element_Array := Link_Frame (S, Payload);
         W4 : constant Stream_Element_Array := Link_Frame (S, Payload);
      begin
         Check (S.Next = 3, "link: the sequence wraps from 65535 to 1");
         Clear;
         Reset (D);
         Feed_Note (D, W1);
         Feed_Note (D, W2);
         Feed_Note (D, W3);
         Check (Taken = 3 and then Gap = 0,
                "link: 65534, 65535, 1 taken without a loss");
         Feed_Note (D, W2);
         Check (Taken = 3, "link: 65535 after 1 dropped as stale");
         Clear;
         Reset (D);
         Feed_Note (D, W2);
         Feed_Note (D, W4);
         Check (Taken = 2 and then Gap = 1,
                "link: 65535 then 2 tells one frame lost");
      end;

      --  the sender restarts: its 0 is taken whatever came before
      Clear;
      S := Start (1);
      Feed_Note (D, Link_Frame (S, Payload));
      Check (Taken = 1 and then Gap = 0 and then Counters (D).Restarts = 1,
             "link: the sender's restart (sequence 0) taken");
      Feed_Note (D, Link_Frame (S, Payload));
      Check (Taken = 2 and then Gap = 0,
             "link: the frames after the restart taken");

      --  half the circle: a sequence 32768 ahead is not newer
      Reset (D);
      S.Next := 100;
      Feed_Note (D, Link_Frame (S, Payload));
      S.Next := 100 + 32_768;
      Clear;
      Feed_Note (D, Link_Frame (S, Payload));
      S.Next := 100 + 32_767;
      Feed_Note (D, Link_Frame (S, Payload));
      Check (Taken = 1 and then Gap = 32_766,
             "link: newer within half the circle, not beyond");
   end Scenario_Link_Sequence;

   --------------------------------------------------------------------
   --  The stream found again without a reset: a frame cut, garbage, a
   --  lying length (B7589); and datagrams
   --------------------------------------------------------------------

   procedure Scenario_Link_Resync is
      use DMI_Protocol;
      Payload : constant Stream_Element_Array := Protocol_Frame (16#03#, 10);
      S  : Sender_T := Start (1);
      D  : Decoder_T (Capacity_For (64));
      F0 : constant Stream_Element_Array := Link_Frame (S, Payload);
      F1 : constant Stream_Element_Array := Link_Frame (S, Payload);
      F2 : constant Stream_Element_Array := Link_Frame (S, Payload);
      F3 : constant Stream_Element_Array := Link_Frame (S, Payload);
      F4 : constant Stream_Element_Array := Link_Frame (S, Payload);
      F5 : constant Stream_Element_Array := Link_Frame (S, Payload);
      Garbage : constant Stream_Element_Array (1 .. 40) := (others => 16#A5#);

      Dispatched : Natural := 0;
      procedure Dispatch (The_Type : Msg_Type_T;
                          Payload  : Stream_Element_Array) is
         pragma Unreferenced (The_Type, Payload);
      begin
         Dispatched := Dispatched + 1;
      end Dispatch;
      package Reassembler is new DMI_Link (Dispatch, Capacity => 64);
      procedure To_Reassembler (Frame : Stream_Element_Array;
                                Lost  : Natural) is
         pragma Unreferenced (Lost);
      begin
         Reassembler.Feed (Frame);
      end To_Reassembler;
      procedure Feed_Reassembler is new Feed (To_Reassembler);
   begin
      Clear;
      Feed_Note (D, F0);
      --  the first half of F1, then F2 whole: one corrupted frame
      Feed_Note (D, F1 (F1'First .. F1'First + 6));
      Feed_Note (D, F2);
      Feed_Note (D, F3);
      Check (Taken = 2 and then Gap = 2 and then Counters (D).Corrupted = 1,
             "link: a cut frame, the next one after the delimiter taken");
      --  garbage without a 0, then a delimiter, then a frame
      Feed_Note (D, Garbage);
      Feed_Note (D, (1 => 0));
      Feed_Note (D, F4);
      Check (Taken = 3 and then Counters (D).Corrupted = 2,
             "link: garbage dropped at the next delimiter, the frame after it taken");
      --  bytes in every piece size: the frame taken whatever the pieces
      for K in F5'Range loop
         Feed_Note (D, F5 (K .. K));
      end loop;
      Check (Taken = 4 and then Gap = 0, "link: a frame fed byte by byte");

      --  B7589: a length that lies inside a frame whose check is good is
      --  dropped as malformed; the reassembler behind the link never
      --  sees it and needs no reset
      declare
         T : Sender_T := Start (1);
         R : Decoder_T (Capacity_For (64));
         Lying : constant Stream_Element_Array :=
           Protocol_Frame (16#05#, 4, Length => 20);
      begin
         Feed_Reassembler (R, Link_Frame (T, Protocol_Frame (16#05#, 4)));
         Feed_Reassembler (R, Link_Frame (T, Lying));
         Feed_Reassembler (R, Link_Frame (T, Protocol_Frame (16#06#, 2)));
         Check (Dispatched = 2 and then Counters (R).Malformed = 1,
                "link: a lying length dropped, the next frame dispatched without a reset (B7589)");
      end;

      --  datagrams: two whole frames in one; a datagram ending inside a
      --  frame; the next datagram taken
      declare
         T : Sender_T := Start (1);
         R : Decoder_T (Capacity_For (64));
         G0 : constant Stream_Element_Array := Link_Frame (T, Payload);
         G1 : constant Stream_Element_Array := Link_Frame (T, Payload);
         G2 : constant Stream_Element_Array := Link_Frame (T, Payload);
         G3 : constant Stream_Element_Array := Link_Frame (T, Payload);
      begin
         Clear;
         End_Of_Datagram (R);
         Feed_Note (R, G0 & G1);
         End_Of_Datagram (R);
         Check (Taken = 2, "link: a datagram of two frames, both taken");
         Feed_Note (R, G2 (G2'First .. G2'Last - 3));
         End_Of_Datagram (R);
         Feed_Note (R, G3);
         End_Of_Datagram (R);
         Check (Taken = 3 and then Gap = 1
                  and then Counters (R).Corrupted = 1,
                "link: a datagram cut inside a frame, the next datagram taken");
      end;
   end Scenario_Link_Resync;

   --------------------------------------------------------------------
   --  A frame for another DMI; a frame larger than the receiver's buffer
   --------------------------------------------------------------------

   procedure Scenario_Link_Foreign_And_Malformed is
      Payload : constant Stream_Element_Array := Protocol_Frame (16#04#, 2);
      Mine  : Sender_T := Start (1);
      Other : Sender_T := Start (2);
      D     : Decoder_T (Capacity_For (32));
   begin
      Clear;
      Feed_Note (D, Link_Frame (Other, Payload));
      Check (Taken = 0 and then Counters (D).Foreign = 1,
             "link: a frame for the DMI of the other cab dropped and counted");
      Feed_Note (D, Link_Frame (Mine, Payload));
      Check (Taken = 1, "link: the frame for this DMI taken");
      Feed_Note (D, Link_Frame (Mine, Protocol_Frame (16#04#, 200)));
      Feed_Note (D, Link_Frame (Mine, Payload));
      Check (Taken = 2 and then Gap = 1 and then Counters (D).Oversized = 1,
             "link: a frame larger than the buffer dropped, the next one taken");
      Set_DMI (D, 2);
      Reset (D);
      Feed_Note (D, Link_Frame (Other, Payload));
      Check (Taken = 3, "link: a receiver for the DMI of cab B takes its frames");
   end Scenario_Link_Foreign_And_Malformed;

   --------------------------------------------------------------------
   --  The DMI's answer to a gap: its hello, so that the on-board sends
   --  again what it sends once (the hosts' Missed)
   --------------------------------------------------------------------

   Hello_Due : Natural := 0;

   procedure To_DMI (Frame : Stream_Element_Array) is
   begin
      if Frame'Length >= Protocol_Header_Length then
         DMI_Core.Handle_Message
           (DMI_Protocol.Msg_Type_T (Frame (Frame'First)),
            Frame (Frame'First + Protocol_Header_Length .. Frame'Last));
      end if;
   end To_DMI;

   procedure Ask_Again (Lost : Positive) is
      pragma Unreferenced (Lost);
   begin
      Hello_Due := Hello_Due + 1;
      DMI_Core.Queue_Message (DMI_Protocol.MSG_DMI_HELLO, (1 .. 0 => 0));
   end Ask_Again;

   package DMI_End is new DMI_Link_End
     (DMI => 1, Capacity => 256, Handle => To_DMI, Missed => Ask_Again);

   --  The hellos in the DMI's outbox
   function Hellos return Natural is
      Box  : Stream_Element_Array (1 .. 4096);
      Last : Stream_Element_Offset;
      At_F : Stream_Element_Offset := Box'First;
      N    : Natural := 0;
   begin
      DMI_Core.Take_Outbox (Box, Last);
      while At_F + Protocol_Header_Length - 1 <= Last loop
         if Box (At_F) = Stream_Element (DMI_Protocol.MSG_DMI_HELLO) then
            N := N + 1;
         end if;
         At_F := At_F + Protocol_Header_Length
           + Stream_Element_Offset (Box (At_F + 1))
           + 256 * Stream_Element_Offset (Box (At_F + 2));
      end loop;
      return N;
   end Hellos;

   procedure Scenario_Link_Gap_Asks_Again is
      S      : Sender_T := Start (1);
      Status : constant Stream_Element_Array :=
        Protocol_Frame (Unsigned_8 (DMI_Protocol.MSG_SYSTEM_VERSION), 2);
      Wire   : Wire_T := (others => 0);
      Last   : Stream_Element_Offset;
   begin
      DMI_Test_Support.Reset;
      DMI_End.Reset_Receiver;
      DMI_Core.Take_Outbox (Wire, Last); -- what the reset queued
      DMI_End.Receive (Link_Frame (S, Status));
      DMI_End.Receive (Link_Frame (S, Status));
      Check (Hello_Due = 0 and then Hellos = 0,
             "link: no hello while no frame is lost");
      Last := Link_Frame (S, Status)'Length; -- one frame lost on the wire
      Check (Last > 0, "link: a frame lost");
      DMI_End.Receive (Link_Frame (S, Status));
      Check (Hello_Due = 1 and then Hellos = 1,
             "link: a gap makes the DMI send its hello");
      Check (DMI_End.Counters.Lost = 1 and then DMI_End.Counters.Gaps = 1,
             "link: the gap counted at the DMI's end");
      --  the DMI's end sends: one link frame per protocol frame
      DMI_End.Send (Protocol_Frame (16#43#, 0), Wire, Last);
      Check (Last = 14 and then Wire (Last) = 0,
             "link: the DMI's end sends its hello as one link frame");
   end Scenario_Link_Gap_Asks_Again;

end DMI_Test_Link;
