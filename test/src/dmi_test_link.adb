--  ETCS DMI
--  The link between the on-board and a DMI: scenarios.

with Ada.Streams;     use Ada.Streams;
with Ada.Text_IO;
with DMI_Core;
with DMI_Link;
with DMI_Link_CRC;
with DMI_Link_End;
with DMI_Link_Frame;  use DMI_Link_Frame;
with DMI_Protocol;
with DMI_Test_Support;
with DMI_Text_Messages;
with General_Parameters;
with Interfaces;      use Interfaces;
with Speed_And_Distance;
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

   --  S with its time set to Ms
   function Timed (S : Sender_T; Ms : Time_T) return Sender_T is
      Result : Sender_T := S;
   begin
      Set_Time (Result, Ms);
      return Result;
   end Timed;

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
   Restarted  : Boolean := False;
   Sent_At    : Time_T := 0;

   procedure Note (Frame : Stream_Element_Array; Arrival : Arrival_T) is
   begin
      Taken := Taken + 1;
      Last_Taken := Unsigned_8 (Frame (Frame'First));
      Last_Size := Frame'Length;
      Gap := Arrival.Lost;
      Restarted := Arrival.Restart;
      Sent_At := Arrival.Sent_Ms;
   end Note;

   procedure Feed_Note is new Feed (Note);

   procedure Clear is
   begin
      Taken := 0;
      Last_Taken := 0;
      Last_Size := 0;
      Gap := 0;
      Restarted := False;
      Sent_At := 0;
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
      S     : Sender_T := Timed (Start (1, 7), 16#0000_0005_0102_0304#);
      D     : Decoder_T (Capacity_For (512));
      Hello : constant Stream_Element_Array := Protocol_Frame (16#43#, 0);
      Big   : constant Stream_Element_Array := Protocol_Frame (16#09#, 300);
      Small : constant Stream_Element_Array := Link_Frame (S, Hello);
      Large : constant Stream_Element_Array := Link_Frame (S, Big);
   begin
      Clear;
      Check (DMI_Link_CRC.CRC_32 (Digits_9) = 16#CBF4_3926#,
             "link: the CRC-32 of ""123456789"" is 16#CBF43926#");
      Check (Small'Length = Hello'Length + 23,
             "link: a protocol frame without payload costs 23 bytes more");
      Check (Large'Length = Big'Length + 24
               and then Large'Length <= Encoded_Max (Big'Length),
             "link: a frame of 305 bytes costs 24 bytes more");
      Check (Small (Small'Last) = 0 and then No_Zero (Small (1 .. Small'Last - 1))
               and then No_Zero (Large (1 .. Large'Last - 1)),
             "link: a frame ends on the delimiter and has no 0 inside");
      Feed_Note (D, Small);
      Check (Taken = 1 and then Last_Taken = 16#43# and then Last_Size = 5
               and then Gap = 0 and then Restarted
               and then Sent_At = 16#0000_0005_0102_0304#,
             "link: the first frame taken unchanged (told as a start), the "
             & "sender's 64-bit time with it");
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
      for Bit_At in 0 .. 8 * 56 - 1 loop
         declare
            S : Sender_T := Start (1, 7);
            --  room for two frames merged by a lost delimiter
            D : Decoder_T (Capacity_For (128));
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
      Check (Flips = 8 * (Payload'Length + 23),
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
      S  : Sender_T := Start (1, 7);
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

      --  the wrap: 2**32 - 2, 2**32 - 1, then 0 and 1 (a receiver started
      --  again for each part: Forget)
      S.Next := 16#FFFF_FFFE#;
      declare
         W1 : constant Stream_Element_Array := Link_Frame (S, Payload);
         W2 : constant Stream_Element_Array := Link_Frame (S, Payload);
         W3 : constant Stream_Element_Array := Link_Frame (S, Payload);
         W4 : constant Stream_Element_Array := Link_Frame (S, Payload);
         W5 : constant Stream_Element_Array := Link_Frame (S, Payload);
      begin
         Check (S.Next = 3, "link: the sequence wraps from 2**32 - 1 to 0");
         Clear;
         Forget (D);
         Feed_Note (D, W1);
         Feed_Note (D, W2);
         Feed_Note (D, W3);
         Feed_Note (D, W4);
         Check (Taken = 4 and then Gap = 0 and then not Restarted,
                "link: 2**32 - 2, 2**32 - 1, 0, 1 taken without a loss");
         Feed_Note (D, W2);
         Check (Taken = 4, "link: 2**32 - 1 after 1 dropped as stale");
         Clear;
         Forget (D);
         Feed_Note (D, W2);
         Feed_Note (D, W5);
         Check (Taken = 2 and then Gap = 2,
                "link: 2**32 - 1 then 2 tells two frames lost");
      end;

      --  half the circle: a sequence 2**31 ahead is not newer
      Forget (D);
      S.Next := 100;
      Feed_Note (D, Link_Frame (S, Payload));
      S.Next := 100 + 2**31;
      Clear;
      Feed_Note (D, Link_Frame (S, Payload));
      S.Next := 100 + (2**31 - 1);
      Feed_Note (D, Link_Frame (S, Payload));
      Check (Taken = 1 and then Gap = 2**31 - 2,
             "link: newer within half the circle, not beyond");
   end Scenario_Link_Sequence;

   --------------------------------------------------------------------
   --  The stream found again without a reset: a frame cut, garbage, a
   --  lying length (B7589); and datagrams
   --------------------------------------------------------------------

   procedure Scenario_Link_Resync is
      use DMI_Protocol;
      Payload : constant Stream_Element_Array := Protocol_Frame (16#03#, 10);
      S  : Sender_T := Start (1, 7);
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
      procedure To_Reassembler (Frame   : Stream_Element_Array;
                                Arrival : Arrival_T) is
         pragma Unreferenced (Arrival);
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
         T : Sender_T := Start (1, 7);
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
         T : Sender_T := Start (1, 7);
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
      Mine  : Sender_T := Start (1, 7);
      Other : Sender_T := Start (2, 7);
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
      Forget (D);
      Feed_Note (D, Link_Frame (Other, Payload));
      Check (Taken = 3, "link: a receiver for the DMI of cab B takes its frames");
   end Scenario_Link_Foreign_And_Malformed;

   --------------------------------------------------------------------
   --  The DMI's answer to a gap: its hello, so that the on-board sends
   --  again what it sends once (the hosts' Missed)
   --------------------------------------------------------------------

   Hello_Due : Natural := 0;

   procedure To_DMI (Frame : Stream_Element_Array; Sent_Ms : Unsigned_64) is
      pragma Unreferenced (Sent_Ms);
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
      DMI_Core.Request_Picture;
   end Ask_Again;

   Restarts_Told : Natural := 0;

   procedure Ask_All is
   begin
      Restarts_Told := Restarts_Told + 1;
      Ask_Again (1);
   end Ask_All;

   package DMI_End is new DMI_Link_End
     (DMI => 1, Role => DMI_Link_Frame.Follower,
      Capacity => 256, Handle => To_DMI, Missed => Ask_Again,
      Restarted => Ask_All);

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
      S      : Sender_T := Start (1, 7);
      Status : constant Stream_Element_Array :=
        Protocol_Frame (Unsigned_8 (DMI_Protocol.MSG_SYSTEM_VERSION), 2);
      Wire   : Wire_T := (others => 0);
      Last   : Stream_Element_Offset;
   begin
      DMI_Test_Support.Reset;
      DMI_End.Restart_Follower;
      --  the first frame after the DMI's start asks for the picture
      DMI_End.Receive (Link_Frame (S, Status));
      for K in 1 .. 2 loop
         DMI_Core.Tick (General_Parameters.Picture_Request_Interval_Ms);
         DMI_Core.Take_Outbox (Wire, Last);
      end loop;
      Hello_Due := 0;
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
      Check (Last = 28 and then Wire (Last) = 0,
             "link: the DMI's end sends its hello as one link frame");
   end Scenario_Link_Gap_Asks_Again;

   --------------------------------------------------------------------
   --  The sender's start by its epoch: a copy from before a restart is
   --  never taken however many frames of the new start came, a restart
   --  whose first frames are lost is seen at the first frame that
   --  arrives, the epoch's circle
   --------------------------------------------------------------------

   procedure Scenario_Link_Epoch is
      Payload : constant Stream_Element_Array := Protocol_Frame (16#02#, 3);
      Old_Count : constant := 6;
      type Old_Frames is array (0 .. Old_Count - 1) of Wire_T;
      Old_Wire  : Old_Frames := (others => (others => 0));
      Old_Last  : array (0 .. Old_Count - 1) of Stream_Element_Offset :=
        (others => 0);
      Old_Taken : Natural := 0;
      Late_Seen : Natural := 0;
      Restart_Missed : Natural := 0;
      New_Missed : Natural := 0;
      Afters : constant array (1 .. 7) of Natural :=
        (1, 2, 100, 32_768, 40_000, 65_536, 200_000);
   begin
      for A of Afters loop
         declare
            Old : Sender_T := Start (1, 7);
            New_S : Sender_T := Start (1, 8);
            D   : Decoder_T (Capacity_For (64));
         begin
            Clear;
            for K in Old_Wire'Range loop
               Encode (Old, Payload, Old_Wire (K), Old_Last (K));
               Feed_Note (D, Old_Wire (K) (1 .. Old_Last (K)));
            end loop;
            --  the new start's first frame, then its frame A
            Feed_Note (D, Link_Frame (New_S, Payload));
            if not Restarted then
               Restart_Missed := Restart_Missed + 1;
            end if;
            --  A frames of the new start, every 16384th of them received
            for J in 1 .. (A - 1) / 16_384 loop
               New_S.Next := Sequence_T (J * 16_384);
               Feed_Note (D, Link_Frame (New_S, Payload));
            end loop;
            New_S.Next := Sequence_T (A);
            Feed_Note (D, Link_Frame (New_S, Payload));
            if Counters (D).Stale /= 0 then
               New_Missed := New_Missed + 1;
            end if;
            Late_Seen := Late_Seen + Taken;
            Clear;
            for K in Old_Wire'Range loop
               Feed_Note (D, Old_Wire (K) (1 .. Old_Last (K)));
            end loop;
            --  and after the receiver's reset at a silence
            Reset (D);
            for K in Old_Wire'Range loop
               Feed_Note (D, Old_Wire (K) (1 .. Old_Last (K)));
            end loop;
            Old_Taken := Old_Taken + Taken;
         end;
      end loop;
      Check (Restart_Missed = 0, "link: a newer epoch taken as a restart");
      Check (New_Missed = 0 and then Late_Seen > 0,
             "link: the new start's frames taken");
      Check (Old_Taken = 0,
             "link: no copy of the epoch before a restart taken, after 1 "
             & "to 200000 frames of the new one, before or after a reset");

      --  a restart whose first K frames are lost: seen at the first
      --  frame that arrives, the K frames told lost
      for K in Sequence_T'(1) .. 3 loop
         declare
            Old   : Sender_T := Start (1, 7);
            New_S : Sender_T := Start (1, 8);
            D     : Decoder_T (Capacity_For (64));
         begin
            Feed_Note (D, Link_Frame (Old, Payload));
            Feed_Note (D, Link_Frame (Old, Payload));
            Clear;
            New_S.Next := K * K * 10;
            Feed_Note (D, Link_Frame (New_S, Payload));
            Check (Taken = 1 and then Restarted
                     and then Gap = Natural (K * K * 10),
                   "link: a restart whose first"
                   & Sequence_T'Image (K * K * 10) & " frames are "
                   & "lost seen at the first that arrives");
         end;
      end loop;

      --  the epoch's circle: 16#FFFF_FFFF# then 0 is a restart; an epoch
      --  half the circle ahead is not newer (2**31 starts: a count of
      --  starts never gets there, a clock in tenths of a second in 6.8
      --  years of the receiver running while the sender is off)
      declare
         Last_E : Sender_T := Start (1, 16#FFFF_FFFF#);
         Zero_E : Sender_T := Start (1, 0);
         Far_E  : Sender_T := Start (1, 2**31);
         D      : Decoder_T (Capacity_For (64));
      begin
         Clear;
         Feed_Note (D, Link_Frame (Last_E, Payload));
         Feed_Note (D, Link_Frame (Zero_E, Payload));
         Check (Taken = 2 and then Restarted,
                "link: the epoch wraps from 16#FFFF_FFFF# to 0");
         Feed_Note (D, Link_Frame (Far_E, Payload));
         Check (Taken = 2 and then Counters (D).Stale = 1,
                "link: an epoch half the circle ahead dropped as stale");
      end;
   end Scenario_Link_Epoch;

   --------------------------------------------------------------------
   --  From the driver's seat: after an on-board restart the DMI asks
   --  for the whole picture and an old frame of the on-board is not
   --  shown (a DMI's restart: Scenario_Link_DMI_Starts)
   --------------------------------------------------------------------

   procedure Scenario_Link_Restart_Seen is
      Status : constant Stream_Element_Array :=
        Protocol_Frame (Unsigned_8 (DMI_Protocol.MSG_SYSTEM_VERSION), 2);
      EVC_Old : Sender_T := Start (1, 500);
      EVC_New : Sender_T := Start (1, 501);
      Wire    : Wire_T := (others => 0);
      Last    : Stream_Element_Offset;
      Stale_Before : Natural;
   begin
      --  the on-board restarts; its first frame is lost
      DMI_Test_Support.Reset;
      DMI_End.Restart_Follower;
      DMI_Core.Tick (General_Parameters.Picture_Request_Interval_Ms);
      DMI_Core.Take_Outbox (Wire, Last);
      Hello_Due := 0;
      Restarts_Told := 0;
      DMI_End.Receive (Link_Frame (EVC_Old, Status));
      DMI_End.Receive (Link_Frame (EVC_Old, Status));
      DMI_Core.Take_Outbox (Wire, Last);
      Restarts_Told := 0;
      Stale_Before := DMI_End.Counters.Stale;
      --  a second after the request of the restart seen above
      DMI_Core.Tick (General_Parameters.Picture_Request_Interval_Ms);
      Last := Link_Frame (EVC_New, Status)'Length;
      Check (Last > 0, "link: the on-board's first frame after its start lost");
      DMI_End.Receive (Link_Frame (EVC_New, Status));
      Check (Restarts_Told = 1 and then Hellos = 1,
             "link: after an on-board restart the DMI asks for the picture");
      EVC_Old.Next := 1;
      DMI_End.Receive (Link_Frame (EVC_Old, Status));
      Check (DMI_End.Counters.Stale = Stale_Before + 1
               and then Restarts_Told = 1,
             "link: a late copy from before the on-board's restart dropped");
   end Scenario_Link_Restart_Seen;

   --------------------------------------------------------------------
   --  The rate of the DMI's requests for the whole picture on a lossy
   --  link: 5 % of the on-board's frames with a bit flipped, 2 % lost,
   --  for 120 s of 100 ms cycles; the on-board sends its speed every
   --  cycle and a text once, again at every request
   --------------------------------------------------------------------

   --  The protocol frame of a speed state with the train speed V
   function Speed_Frame (V : Unsigned_16) return Stream_Element_Array is
      use DMI_Protocol;
      Result : Stream_Element_Array (1 .. Header_Length + Speed_State_Length);
      Offset : Stream_Element_Offset := Result'First;
   begin
      Put_Header (Result, Offset, MSG_SPEED_STATE, Speed_State_Length);
      Put_U16 (Result, Offset, V);
      for K in 1 .. 5 loop
         Put_U16 (Result, Offset, 120);
      end loop;
      Put_U32 (Result, Offset, 0);
      Put_U8 (Result, Offset, 0);
      Put_U8 (Result, Offset, 1);
      Put_U8 (Result, Offset, 0);
      Put_U8 (Result, Offset, 0);
      Put_U8 (Result, Offset, 0);
      return Result;
   end Speed_Frame;

   --  The protocol frame of the plain text ID "AB"
   function Text_Frame (ID : Unsigned_16) return Stream_Element_Array is
      use DMI_Protocol;
      Result : Stream_Element_Array (1 .. Header_Length + Text_Header_Length + 2);
      Offset : Stream_Element_Offset := Result'First;
   begin
      Put_Header (Result, Offset, MSG_TEXT, Text_Header_Length + 2);
      Put_U16 (Result, Offset, ID);
      Put_U8 (Result, Offset, 4);
      Put_U8 (Result, Offset, 10);
      Put_U8 (Result, Offset, 5);
      Put_U8 (Result, Offset, 2);
      Put_U8 (Result, Offset, 65);
      Put_U8 (Result, Offset, 66);
      return Result;
   end Text_Frame;

   procedure Scenario_Link_Lossy_Requests is
      Cycles  : constant := 1_200;
      Seed    : Unsigned_32 := 12_345;
      S       : Sender_T := Start (1, 900);
      Asked   : Natural := 0;
      Sent    : Natural := 0;
      Gaps_Before : constant Natural := DMI_End.Counters.Gaps;
      Resend  : Boolean := True;
      Last_V  : Unsigned_16 := 0;

      function Next_Random return Natural is
      begin
         Seed := Seed * 1_103_515_245 + 12_345;
         return Natural (Shift_Right (Seed, 16) mod 100);
      end Next_Random;

      --  one frame of the on-board on the faulty wire (none in the last
      --  two seconds, so that the picture settles)
      procedure Put (Frame : Stream_Element_Array; Cycle : Natural) is
         Wire : Stream_Element_Array := Link_Frame (S, Frame);
         R    : constant Natural := Next_Random;
         Bit  : constant Natural := Next_Random;
      begin
         Sent := Sent + 1;
         if Cycle <= Cycles - 20 and then R < 2 then
            return;
         elsif Cycle <= Cycles - 20 and then R < 7 then
            Wire (Wire'First + Stream_Element_Offset (Bit mod (Wire'Length - 1)))
              := Wire (Wire'First + Stream_Element_Offset (Bit mod (Wire'Length - 1)))
                 xor 16#10#;
         end if;
         DMI_End.Receive (Wire);
      end Put;
   begin
      DMI_Test_Support.Reset;
      DMI_End.Restart_Follower;
      General_Parameters.EVC_Link_Timeout_Ms := 1000;
      for Cycle in 1 .. Cycles loop
         --  the on-board's time in its frames (not judged by the DMI)
         Set_Time (S, Time_T (Cycle * 100));
         if Resend then
            Put (Text_Frame (7), Cycle);
            Resend := False;
         end if;
         --  three frames a cycle, as the on-board's status, mode and speed
         Last_V := Unsigned_16 (Cycle mod 100);
         Put (Speed_Frame (Last_V), Cycle);
         Put (Speed_Frame (Last_V), Cycle);
         Put (Speed_Frame (Last_V), Cycle);
         DMI_Core.Tick (50);
         DMI_Core.Tick (50);
         --  the on-board answers a request with what it sends once
         if Hellos > 0 then
            Asked := Asked + 1;
            Resend := True;
         end if;
      end loop;
      Check (DMI_End.Counters.Gaps - Gaps_Before > Cycles / 10,
             "link: the lossy run has more gaps than seconds ("
             & Natural'Image (DMI_End.Counters.Gaps - Gaps_Before) & " in"
             & Natural'Image (Cycles / 10) & " s)");
      Check (Asked <= 1 + Cycles / 10,
             "link: at most one request for the picture a second ("
             & Natural'Image (Asked) & " in" & Natural'Image (Cycles / 10)
             & " s, the first at the start)");
      declare
         Shown : constant Speed_And_Distance.Speed_T :=
           Speed_And_Distance.Get_Speed;
         Text_Held : constant Boolean := DMI_Text_Messages.Holds (7);
         Frame : constant Stream_Element_Array := Speed_Frame (Last_V);
      begin
         DMI_Core.Handle_Message
           (DMI_Protocol.MSG_SPEED_STATE,
            Frame (DMI_Protocol.Header_Length + 1 .. Frame'Last));
         Check (Text_Held and then not DMI_Core.EVC_Link_Lost
                  and then Speed_And_Distance."=" (Speed_And_Distance.Get_Speed, Shown),
                "link: the picture right at the end of the lossy run: the "
                & "text sent once held, the last speed shown");
      end;
      General_Parameters.EVC_Link_Timeout_Ms := 0;
   end Scenario_Link_Lossy_Requests;

   --------------------------------------------------------------------
   --  The order on the on-board's clock: the on-board's end is the
   --  source of the epoch and of the time, a DMI's end a follower that
   --  echoes the time (DMI_Link_End); every end below is one box's
   --  start, a new instance being a new start
   --------------------------------------------------------------------

   Speed_F  : constant Stream_Element_Array :=
     Protocol_Frame (Unsigned_8 (DMI_Protocol.MSG_SPEED_STATE), 4);
   Action_F : constant Stream_Element_Array :=
     Protocol_Frame (Unsigned_8 (DMI_Protocol.MSG_DRIVER_ACTION), 2);
   Hello_F  : constant Stream_Element_Array :=
     Protocol_Frame (Unsigned_8 (DMI_Protocol.MSG_DMI_HELLO), 0);

   --  One end under test and what it handed to its user
   generic
      Id : DMI_Id_T;
      R  : Role_T;
   package Probe is
      Handed    : Natural := 0;
      Restarts  : Natural := 0;
      Gaps      : Natural := 0;
      Last_Type : Stream_Element := 0;
      Last_Ms   : Unsigned_64 := 0;
      procedure Handle (Frame : Stream_Element_Array; Sent_Ms : Unsigned_64);
      procedure Missed (Lost : Positive);
      procedure Restarted;
      package E is new DMI_Link_End
        (DMI => Id, Role => R, Capacity => 256, Handle => Handle,
         Missed => Missed, Restarted => Restarted);
      --  Frame as the bytes it sends (none: not sent)
      function Put (Frame : Stream_Element_Array) return Stream_Element_Array;
   end Probe;

   package body Probe is
      procedure Handle (Frame : Stream_Element_Array; Sent_Ms : Unsigned_64)
      is
      begin
         Handed := Handed + 1;
         Last_Type := Frame (Frame'First);
         Last_Ms := Sent_Ms;
      end Handle;

      procedure Missed (Lost : Positive) is
      begin
         Gaps := Gaps + Lost;
      end Missed;

      procedure Restarted is
      begin
         Restarts := Restarts + 1;
      end Restarted;

      function Put (Frame : Stream_Element_Array) return Stream_Element_Array
      is
         Out_Buf : Wire_T := (others => 0);
         Last    : Stream_Element_Offset;
      begin
         E.Send (Frame, Out_Buf, Last);
         return Out_Buf (1 .. Last);
      end Put;
   end Probe;

   Hello_T  : constant Stream_Element :=
     Stream_Element (DMI_Protocol.MSG_DMI_HELLO);
   Action_T : constant Stream_Element :=
     Stream_Element (DMI_Protocol.MSG_DRIVER_ACTION);

   --  W with one byte inside changed (a corruption the check catches)
   function Damaged (W : Stream_Element_Array) return Stream_Element_Array
   is
      Result : Stream_Element_Array := W;
   begin
      Result (Result'First + 3) := Result (Result'First + 3) xor 16#21#;
      return Result;
   end Damaged;

   --  (1) The on-board's end in its run 1000 and two starts of DMI 1
   package Board is new Probe (1, Source);
   package DMI_1 is new Probe (1, Follower);
   package DMI_2 is new Probe (1, Follower);

   procedure Scenario_Link_Review_Sequence is
      Old_Run  : Sender_T := Timed (Start (1, 999), 40_000);
      Late     : constant Stream_Element_Array := Link_Frame (Old_Run, Speed_F);
      Flight_1 : Wire_T := (others => 0);
      Flight_2 : Wire_T := (others => 0);
      Last_1   : Stream_Element_Offset;
      Last_2   : Stream_Element_Offset;
   begin
      Board.E.Start_Sender (1_000);
      Board.E.Set_Time (100);
      Check (DMI_1.Put (Action_F)'Length = 0,
             "link order (1): a DMI that took no frame sends nothing");
      DMI_1.E.Receive (Board.Put (Speed_F));
      Check (DMI_1.Handed = 1 and then DMI_1.Restarts = 1
               and then DMI_1.E.Sending_Epoch = 1_000,
             "link order (1): a DMI's first frame taken, told as a start "
             & "(the picture asked for)");
      Board.E.Receive (DMI_1.Put (Action_F));
      Check (Board.Handed = 1 and then Board.Last_Type = Action_T
               and then Board.Last_Ms = 100,
             "link order (1): the earlier self's action taken, echoing the "
             & "on-board's time 100");
      --  two more actions of the earlier self, held by the wire
      DMI_1.E.Send (Action_F, Flight_1, Last_1);
      DMI_1.E.Send (Action_F, Flight_2, Last_2);
      --  the DMI restarts; its first frame is a late copy of the run 999
      DMI_2.E.Receive (Late);
      Check (DMI_2.Handed = 1 and then DMI_2.E.Sending_Epoch = 999,
             "link order (1): the restarted DMI takes the late copy of the "
             & "run 999 first (given up: shown until a newer frame)");
      --  its request for the picture echoes the run 999: dropped (lost)
      Board.E.Receive (DMI_2.Put (Hello_F));
      Check (Board.Handed = 1 and then Board.E.Counters.Stale = 1,
             "link order (1): the restarted DMI's request of the run 999 "
             & "dropped");
      --  the on-board's next cycle
      Board.E.Set_Time (200);
      DMI_2.E.Receive (Board.Put (Speed_F));
      Check (DMI_2.Restarts = 2 and then DMI_2.E.Sending_Epoch = 1_000,
             "link order (1): the run 1000 taken as newer, the picture "
             & "asked again");
      Board.E.Receive (DMI_2.Put (Hello_F));
      Check (Board.Handed = 2 and then Board.Last_Type = Hello_T
               and then Board.Last_Ms = 200,
             "link order (1): the new self's request taken, echoing 200");
      Board.E.Receive (Flight_1 (1 .. Last_1));
      Board.E.Receive (Flight_2 (1 .. Last_2));
      Check (Board.Handed = 2 and then Board.E.Counters.Stale = 3,
             "link order (1): the earlier self's actions in flight dropped "
             & "once the new self was heard with a later echo");
      Board.E.Receive (DMI_2.Put (Action_F));
      Check (Board.Handed = 3 and then Board.Last_Type = Action_T,
             "link order (1): the new self's action taken");
   end Scenario_Link_Review_Sequence;

   --  (2) A DMI restarting twice within one cycle of the on-board, and
   --  the corner the rule leaves
   package Board_C is new Probe (1, Source);
   package DMI_C1 is new Probe (1, Follower);
   package DMI_C2 is new Probe (1, Follower);
   package DMI_C3 is new Probe (1, Follower);
   package DMI_C4 is new Probe (1, Follower);

   procedure Scenario_Link_DMI_Restarts is
      F1 : Wire_T := (others => 0);
      F3 : Wire_T := (others => 0);
      L1 : Stream_Element_Offset;
      L3 : Stream_Element_Offset;
      X  : Wire_T := (others => 0);
      LX : Stream_Element_Offset;
   begin
      Board_C.E.Start_Sender (2_000);
      Board_C.E.Set_Time (1_000);
      Board_C.E.Send (Speed_F, F1, L1);
      DMI_C1.E.Receive (F1 (1 .. L1));
      Board_C.E.Receive (DMI_C1.Put (Action_F));
      Board_C.E.Receive (DMI_C1.Put (Action_F));
      Check (Board_C.Handed = 2,
             "link order (2): the earlier self's two actions taken");
      --  two restarts before the next frame of the on-board: the first
      --  hears nothing, the second a copy of the cycle's frame
      Check (DMI_C2.Put (Action_F)'Length = 0,
             "link order (2): the first restart, having heard nothing, "
             & "sends nothing");
      DMI_C3.E.Receive (F1 (1 .. L1));
      Board_C.E.Receive (DMI_C3.Put (Hello_F));
      Check (Board_C.Handed = 2,
             "link order (2): the second restart's request on the same "
             & "echo, sequence 0, dropped (older than the earlier self's)");
      Board_C.E.Set_Time (1_100);
      DMI_C3.E.Receive (Board_C.Put (Speed_F));
      Board_C.E.Receive (DMI_C3.Put (Hello_F));
      Check (Board_C.Handed = 3 and then Board_C.Last_Type = Hello_T
               and then Board_C.Last_Ms = 1_100,
             "link order (2): its frames taken again within the next "
             & "exchange");
      --  the corner: the earlier self heard 1300 and sent X; the new
      --  self is first heard with the older echo 1200
      Board_C.E.Set_Time (1_200);
      Board_C.E.Send (Speed_F, F3, L3);
      DMI_C3.E.Receive (F3 (1 .. L3));
      Board_C.E.Set_Time (1_300);
      DMI_C3.E.Receive (Board_C.Put (Speed_F));
      DMI_C3.E.Send (Action_F, X, LX);
      DMI_C4.E.Receive (F3 (1 .. L3));
      Board_C.E.Receive (DMI_C4.Put (Hello_F));
      Check (Board_C.Handed = 4 and then Board_C.Last_Ms = 1_200,
             "link order (2): a new self heard first with an old echo "
             & "(1200, a late copy) is taken");
      Board_C.E.Receive (X (1 .. LX));
      Check (Board_C.Handed = 5 and then Board_C.Last_Ms = 1_300,
             "link order (2): the corner given up: the earlier self's "
             & "action echoing 1300 still taken after it");
      Board_C.E.Set_Time (1_400);
      DMI_C4.E.Receive (Board_C.Put (Speed_F));
      Board_C.E.Receive (DMI_C4.Put (Action_F));
      Board_C.E.Receive (X (1 .. LX));
      Check (Board_C.Handed = 6 and then Board_C.Last_Ms = 1_400,
             "link order (2): once the new self echoes 1400, later than "
             & "every echo of the earlier self, the copy of X dropped");
   end Scenario_Link_DMI_Restarts;

   --  (3) The on-board restarts, a DMI staying up; both restart
   package Board_D1 is new Probe (1, Source);
   package Board_D2 is new Probe (1, Source);
   package Board_D3 is new Probe (1, Source);
   package DMI_D1 is new Probe (1, Follower);
   package DMI_D2 is new Probe (1, Follower);

   procedure Scenario_Link_Onboard_Restarts is
      Old_F  : Wire_T := (others => 0);
      Old_A  : Wire_T := (others => 0);
      L_F    : Stream_Element_Offset;
      L_A    : Stream_Element_Offset;
   begin
      Board_D1.E.Start_Sender (3_000);
      Board_D1.E.Set_Time (5_000);
      Board_D1.E.Send (Speed_F, Old_F, L_F);
      DMI_D1.E.Receive (Old_F (1 .. L_F));
      Board_D1.E.Receive (DMI_D1.Put (Action_F));
      DMI_D1.E.Send (Action_F, Old_A, L_A);
      Check (Board_D1.Handed = 1, "link order (3): the run 3000 in service");
      --  the on-board restarts: a newer run, its time from 0
      Board_D2.E.Start_Sender (3_001);
      Board_D2.E.Set_Time (100);
      DMI_D1.E.Receive (Board_D2.Put (Speed_F));
      Check (DMI_D1.Restarts = 2 and then DMI_D1.E.Sending_Epoch = 3_001,
             "link order (3): the DMI that stayed up takes the new run, the "
             & "picture asked for");
      DMI_D1.E.Receive (Old_F (1 .. L_F));
      Check (DMI_D1.Handed = 2,
             "link order (3): a late frame of the run before dropped at the "
             & "DMI");
      Board_D2.E.Receive (Old_A (1 .. L_A));
      Board_D2.E.Receive (DMI_D1.Put (Hello_F));
      Check (Board_D2.Handed = 1 and then Board_D2.Last_Type = Hello_T
               and then Board_D2.E.Counters.Stale = 1,
             "link order (3): the DMI's frame of the run before dropped, "
             & "its request in the new run taken");
      --  both restart
      Board_D3.E.Start_Sender (3_002);
      Board_D3.E.Set_Time (100);
      DMI_D2.E.Receive (Board_D3.Put (Speed_F));
      Board_D3.E.Receive (DMI_D2.Put (Hello_F));
      Board_D3.E.Receive (DMI_D1.Put (Action_F));
      Check (DMI_D2.Restarts = 1 and then Board_D3.Handed = 1
               and then Board_D3.Last_Type = Hello_T,
             "link order (3): both restarted: the new DMI's request taken, "
             & "the old run's echo dropped");
   end Scenario_Link_Onboard_Restarts;

   --  (4) Inside one run, both ways
   package Board_E is new Probe (1, Source);
   package DMI_E1 is new Probe (1, Follower);

   procedure Scenario_Link_Inside_A_Run is
      type Frames is array (0 .. 4) of Wire_T;
      type Lasts is array (0 .. 4) of Stream_Element_Offset;
      F  : Frames := (others => (others => 0));
      LF : Lasts := (others => 0);
      A  : Frames := (others => (others => 0));
      LA : Lasts := (others => 0);
   begin
      Board_E.E.Start_Sender (4_000);
      for K in F'Range loop
         Board_E.E.Set_Time (Unsigned_64 (100 * (K + 1)));
         Board_E.E.Send (Speed_F, F (K), LF (K));
      end loop;
      DMI_E1.E.Receive (F (0) (1 .. LF (0)));
      DMI_E1.E.Receive (F (2) (1 .. LF (2)));
      DMI_E1.E.Receive (F (1) (1 .. LF (1)));
      DMI_E1.E.Receive (F (2) (1 .. LF (2)));
      DMI_E1.E.Receive (Damaged (F (3) (1 .. LF (3))));
      DMI_E1.E.Receive (F (4) (1 .. LF (4)));
      Check (DMI_E1.Handed = 3 and then DMI_E1.Gaps = 2
               and then DMI_E1.E.Counters.Stale = 2
               and then DMI_E1.E.Counters.Corrupted = 1,
             "link order (4): at the DMI a frame overtaken and a copy "
             & "dropped, a corrupted one dropped, the losses told");
      for K in A'Range loop
         DMI_E1.E.Send (Action_F, A (K), LA (K));
      end loop;
      Board_E.E.Receive (A (1) (1 .. LA (1)));
      Board_E.E.Receive (A (0) (1 .. LA (0)));
      Board_E.E.Receive (A (1) (1 .. LA (1)));
      Board_E.E.Receive (Damaged (A (3) (1 .. LA (3))));
      Board_E.E.Receive (A (2) (1 .. LA (2)));
      Board_E.E.Receive (A (4) (1 .. LA (4)));
      Board_E.E.Receive (A (3) (1 .. LA (3)));
      Check (Board_E.Handed = 3 and then Board_E.Last_Ms = 500
               and then Board_E.E.Counters.Stale = 3
               and then Board_E.E.Counters.Corrupted = 1,
             "link order (4): at the on-board an action overtaken by a "
             & "later one dropped (the driver presses again), a copy and "
             & "a corrupted one dropped, none taken twice");
   end Scenario_Link_Inside_A_Run;

   --  (5) Copies 40000 and 70000 frames old, both ways
   package Board_F is new Probe (1, Source);
   package DMI_F1 is new Probe (1, Follower);

   procedure Scenario_Link_Old_Copies is
      To_DMI   : Sender_T := Timed (Start (1, 5_000), 10);
      From_DMI : Sender_T := Timed (Start (1, 5_000), 10);
      Copy_D   : Stream_Element_Array (1 .. 64);
      Copy_B   : Stream_Element_Array (1 .. 64);
      LD       : Stream_Element_Offset;
      LB       : Stream_Element_Offset;
      Ages     : constant array (1 .. 2) of Sequence_T := (40_000, 70_000);
   begin
      Board_F.E.Start_Sender (5_000);
      Board_F.E.Set_Time (10);
      To_DMI.Next := 5;
      Encode (To_DMI, Speed_F, Copy_D, LD);
      From_DMI.Next := 5;
      Encode (From_DMI, Action_F, Copy_B, LB);
      for Age of Ages loop
         To_DMI.Next := 5 + Age;
         DMI_F1.E.Receive (Link_Frame (To_DMI, Speed_F));
         DMI_F1.E.Receive (Copy_D (1 .. LD));
         From_DMI.Next := 5 + Age;
         Board_F.E.Receive (Link_Frame (From_DMI, Action_F));
         Board_F.E.Receive (Copy_B (1 .. LB));
      end loop;
      Check (DMI_F1.Handed = 2 and then DMI_F1.E.Counters.Stale = 2,
             "link order (5): copies 40000 and 70000 frames old dropped at "
             & "the DMI");
      Check (Board_F.Handed = 2 and then Board_F.E.Counters.Stale = 2,
             "link order (5): copies 40000 and 70000 frames old (the same "
             & "echo) dropped at the on-board");
   end Scenario_Link_Old_Copies;

   --  (6) Two DMIs on one on-board, each end its own state
   package Board_G1 is new Probe (1, Source);
   package Board_G2 is new Probe (2, Source);
   package DMI_G1 is new Probe (1, Follower);
   package DMI_G1_Again is new Probe (1, Follower);
   package DMI_G2 is new Probe (2, Follower);

   procedure Scenario_Link_Two_DMIs is
   begin
      Board_G1.E.Start_Sender (6_000);
      Board_G2.E.Start_Sender (6_000);
      Board_G1.E.Set_Time (100);
      Board_G2.E.Set_Time (100);
      DMI_G1.E.Receive (Board_G1.Put (Speed_F));
      DMI_G2.E.Receive (Board_G2.Put (Speed_F));
      Board_G1.E.Receive (DMI_G1.Put (Action_F));
      Board_G2.E.Receive (DMI_G2.Put (Action_F));
      Board_G1.E.Receive (DMI_G2.Put (Action_F));
      Check (Board_G1.Handed = 1 and then Board_G2.Handed = 1
               and then Board_G1.E.Counters.Foreign = 1,
             "link order (6): each DMI's action taken at its own end, the "
             & "other's frame foreign");
      --  DMI 1 restarts within the cycle: its end only
      DMI_G1_Again.E.Receive (Board_G1.Put (Speed_F));
      Board_G1.E.Receive (DMI_G1_Again.Put (Hello_F));
      Board_G2.E.Receive (DMI_G2.Put (Action_F));
      Check (Board_G1.Handed = 1 and then Board_G2.Handed = 2,
             "link order (6): DMI 1's restart on the same echo waits for "
             & "the next cycle; DMI 2's actions taken meanwhile");
      Board_G1.E.Set_Time (200);
      Board_G2.E.Set_Time (200);
      DMI_G1_Again.E.Receive (Board_G1.Put (Speed_F));
      Board_G1.E.Receive (DMI_G1_Again.Put (Hello_F));
      Board_G2.E.Receive (DMI_G2.Put (Action_F));
      Check (Board_G1.Handed = 2 and then Board_G2.Handed = 3,
             "link order (6): DMI 1's request taken in the next cycle, DMI "
             & "2's next action too");
   end Scenario_Link_Two_DMIs;

   --  (7) A DMI's frame echoing a time later than now, or another run
   package Board_H is new Probe (1, Source);

   procedure Scenario_Link_Echo_Judged is
      Ahead : Sender_T := Timed (Start (1, 7_000), 501);
      Now_S : Sender_T := Timed (Start (1, 7_000), 500);
      Other : Sender_T := Timed (Start (1, 6_999), 500);
      Zero  : Sender_T := Timed (Start (1, 0), 500);
   begin
      Board_H.E.Start_Sender (7_000);
      Board_H.E.Set_Time (500);
      Board_H.E.Receive (Link_Frame (Ahead, Action_F));
      Check (Board_H.Handed = 0 and then Board_H.E.Counters.Stale = 1,
             "link order (7): an echo later than the on-board's now "
             & "dropped");
      Other.Next := 9;
      Zero.Next := 9;
      Board_H.E.Receive (Link_Frame (Other, Action_F));
      Board_H.E.Receive (Link_Frame (Zero, Hello_F));
      Check (Board_H.Handed = 0 and then Board_H.E.Counters.Stale = 3,
             "link order (7): a frame of another run, and one of epoch 0, "
             & "dropped");
      Board_H.E.Receive (Link_Frame (Now_S, Action_F));
      Check (Board_H.Handed = 1,
             "link order (7): the echo of the time now taken");
   end Scenario_Link_Echo_Judged;

   --------------------------------------------------------------------
   --  The randomised model: both ends through restarts, losses, copies,
   --  corruption and delays; each frame carries its sender's run and
   --  count, and the receiver's taking is checked from outside
   --------------------------------------------------------------------

   Board_Run_Of  : constant Unsigned_8 := 16#30#;
   DMI_Run_Of    : constant Unsigned_8 := 16#31#;

   --  A protocol frame of Kind carrying A, B and C
   function Tag_Frame (Kind : Unsigned_8; A, B, C : Unsigned_32)
     return Stream_Element_Array
   is
      Result : Stream_Element_Array := Protocol_Frame (Kind, 12);
   begin
      for K in 0 .. 3 loop
         Result (6 + Stream_Element_Offset (K)) :=
           Stream_Element (Shift_Right (A, 8 * K) and 16#FF#);
         Result (10 + Stream_Element_Offset (K)) :=
           Stream_Element (Shift_Right (B, 8 * K) and 16#FF#);
         Result (14 + Stream_Element_Offset (K)) :=
           Stream_Element (Shift_Right (C, 8 * K) and 16#FF#);
      end loop;
      return Result;
   end Tag_Frame;

   function Tag (Frame : Stream_Element_Array; Index : Natural)
     return Unsigned_32
   is
      First : constant Stream_Element_Offset :=
        Frame'First + 5 + Stream_Element_Offset (4 * Index);
   begin
      return Unsigned_32 (Frame (First))
        or Shift_Left (Unsigned_32 (Frame (First + 1)), 8)
        or Shift_Left (Unsigned_32 (Frame (First + 2)), 16)
        or Shift_Left (Unsigned_32 (Frame (First + 3)), 24);
   end Tag;

   Max_Runs : constant := 8_000;
   type Run_Ks is array (1 .. Max_Runs) of Integer;

   --  the model's knowledge
   Board_Epoch : Unsigned_32 := 8_000;
   Board_Run   : Unsigned_32 := 1;
   DMI_Run     : Unsigned_32 := 1;
   DMI_Echo    : Unsigned_64 := 0;
   --  the largest echo the DMI's earlier runs sent in the on-board's run,
   --  the current run's, and whether a frame of the current run with an
   --  echo later than the earlier runs' was taken
   Earlier_Max : Unsigned_64 := 0;
   Current_Max : Unsigned_64 := 0;
   Fresh       : Boolean := False;
   Last_K      : Run_Ks := (others => -1);
   DMI_Has     : Boolean := False;
   Newest_B    : Unsigned_32 := 0;
   Newest_K    : Unsigned_32 := 0;
   --  what the checks found
   Bad_Board   : Natural := 0;
   Bad_DMI     : Natural := 0;
   Took_Now    : Natural := 0;
   Took_Before : Natural := 0;
   Took_At_DMI : Natural := 0;

   procedure Model_Board_Takes (Frame : Stream_Element_Array;
                                Sent_Ms : Unsigned_64) is
      Run : constant Unsigned_32 := Tag (Frame, 0);
      K   : constant Unsigned_32 := Tag (Frame, 1);
      Ep  : constant Unsigned_32 := Tag (Frame, 2);
   begin
      if Frame (Frame'First) /= Stream_Element (DMI_Run_Of)
        or else Ep /= Board_Epoch or else Run > DMI_Run
        or else Natural (Run) > Max_Runs
        or else Integer (K) <= Last_K (Natural (Run))
      then
         Bad_Board := Bad_Board + 1;
         return;
      end if;
      Last_K (Natural (Run)) := Integer (K);
      if Run = DMI_Run then
         Took_Now := Took_Now + 1;
         if Sent_Ms > Earlier_Max then
            Fresh := True;
         end if;
      elsif Fresh then
         --  a frame of an earlier self after the new self was heard with
         --  an echo later than every echo of the earlier selves
         Bad_Board := Bad_Board + 1;
      else
         Took_Before := Took_Before + 1;
      end if;
   end Model_Board_Takes;

   procedure Model_DMI_Takes (Frame : Stream_Element_Array;
                              Sent_Ms : Unsigned_64) is
      Run : constant Unsigned_32 := Tag (Frame, 0);
      K   : constant Unsigned_32 := Tag (Frame, 1);
   begin
      DMI_Echo := Sent_Ms;
      if Frame (Frame'First) /= Stream_Element (Board_Run_Of)
        or else (DMI_Has
                 and then (Run < Newest_B
                           or else (Run = Newest_B and then K <= Newest_K)))
      then
         Bad_DMI := Bad_DMI + 1;
      end if;
      DMI_Has := True;
      Newest_B := Run;
      Newest_K := K;
      Took_At_DMI := Took_At_DMI + 1;
   end Model_DMI_Takes;

   procedure Model_Missed (Lost : Positive) is null;
   procedure Model_Restarted is null;

   package Model_Board is new DMI_Link_End
     (DMI => 1, Role => Source, Capacity => 64,
      Handle => Model_Board_Takes, Missed => Model_Missed,
      Restarted => Model_Restarted);
   package Model_DMI is new DMI_Link_End
     (DMI => 1, Role => Follower, Capacity => 64,
      Handle => Model_DMI_Takes, Missed => Model_Missed,
      Restarted => Model_Restarted);

   procedure Scenario_Link_Random is
      Cycles : constant := 40_000;
      Seed   : Unsigned_32 := 20_261_211;
      type Slot is record
         Used : Boolean := False;
         Data : Stream_Element_Array (1 .. 64) := (others => 0);
         Last : Stream_Element_Offset := 0;
      end record;
      type Pool_T is array (1 .. 24) of Slot;
      To_Board : Pool_T;
      To_DMI   : Pool_T;
      Board_Time : Unsigned_64 := 0;
      Board_K    : Unsigned_32 := 0;
      DMI_K      : Unsigned_32 := 0;
      Restarts_B : Natural := 0;
      Restarts_D : Natural := 0;
      Took_Last  : Natural := 0;

      function Pick (N : Positive) return Natural is
      begin
         Seed := Seed * 1_103_515_245 + 12_345;
         return Natural (Shift_Right (Seed, 8) mod Unsigned_32 (N));
      end Pick;

      --  one frame onto the wire; a full wire loses a frame at random
      procedure Put (Pool : in out Pool_T; Data : Stream_Element_Array) is
         At_S : Positive := 1 + Pick (Pool'Length);
      begin
         for K in Pool'Range loop
            if not Pool (K).Used then
               At_S := K;
               exit;
            end if;
         end loop;
         Pool (At_S).Used := True;
         Pool (At_S).Last := Data'Length;
         Pool (At_S).Data (1 .. Data'Length) := Data;
      end Put;

      --  up to three frames off the wire at random: lost, copied (kept
      --  on the wire), corrupted or delivered
      procedure Deliver (Pool : in out Pool_T; Board_Side : Boolean;
                         Faults : Boolean) is
         S : Positive;
         R : Natural;
      begin
         for N in 1 .. Pick (4) loop
            S := 1 + Pick (Pool'Length);
            if Pool (S).Used then
               R := (if Faults then Pick (100) else 99);
               if R < 4 then
                  Pool (S).Used := False;
               else
                  declare
                     W : Stream_Element_Array :=
                       Pool (S).Data (1 .. Pool (S).Last);
                  begin
                     if R < 7 then
                        declare
                           I : constant Stream_Element_Offset :=
                             W'First + 1 + Stream_Element_Offset
                               (Pick (Natural (W'Length) - 2));
                        begin
                           W (I) := W (I) xor 16#5A#;
                        end;
                     end if;
                     if R >= 12 or else R < 7 then
                        Pool (S).Used := False;
                     end if;
                     if Board_Side then
                        Model_Board.Receive (W);
                     else
                        Model_DMI.Receive (W);
                     end if;
                  end;
               end if;
            end if;
         end loop;
      end Deliver;

      Out_Buf : Stream_Element_Array (1 .. 64);
      Last    : Stream_Element_Offset;
   begin
      Model_Board.Start_Sender (Board_Epoch);
      for Cycle in 1 .. Cycles loop
         declare
            Faults : constant Boolean := Cycle <= Cycles - 50;
         begin
            if Faults and then Pick (1_000) < 3 then
               --  the on-board restarts: a newer run, its time from 0
               Board_Epoch := Board_Epoch + 1;
               Board_Run := Board_Run + 1;
               Model_Board.Start_Sender (Board_Epoch);
               Board_Time := 0;
               Board_K := 0;
               Earlier_Max := 0;
               Current_Max := 0;
               Fresh := False;
               Restarts_B := Restarts_B + 1;
            end if;
            Board_Time := Board_Time + 100;
            Model_Board.Set_Time (Board_Time);
            Model_Board.Send
              (Tag_Frame (Board_Run_Of, Board_Run, Board_K, 0), Out_Buf, Last);
            Board_K := Board_K + 1;
            Put (To_DMI, Out_Buf (1 .. Last));
            if Faults and then Pick (1_000) < 10
              and then Natural (DMI_Run) < Max_Runs
            then
               --  the DMI restarts
               Model_DMI.Restart_Follower;
               Earlier_Max := Unsigned_64'Max (Earlier_Max, Current_Max);
               Current_Max := 0;
               Fresh := False;
               DMI_Run := DMI_Run + 1;
               DMI_K := 0;
               DMI_Echo := 0;
               DMI_Has := False;
               Restarts_D := Restarts_D + 1;
            end if;
            for N in 1 .. Pick (3) loop
               Model_DMI.Send
                 (Tag_Frame (DMI_Run_Of, DMI_Run, DMI_K,
                             Model_DMI.Sending_Epoch),
                  Out_Buf, Last);
               if Last >= Out_Buf'First then
                  if Model_DMI.Sending_Epoch = Board_Epoch then
                     Current_Max := Unsigned_64'Max (Current_Max, DMI_Echo);
                  end if;
                  DMI_K := DMI_K + 1;
                  Put (To_Board, Out_Buf (1 .. Last));
               end if;
            end loop;
            if Cycle = Cycles - 20 then
               Took_Last := Took_Now;
            end if;
            Deliver (To_DMI, False, Faults);
            Deliver (To_Board, True, Faults);
         end;
      end loop;
      Check (Bad_Board = 0 and then Bad_DMI = 0,
             "link order: random run of" & Natural'Image (Cycles)
             & " cycles," & Natural'Image (Restarts_B) & " on-board and"
             & Natural'Image (Restarts_D) & " DMI restarts: the on-board "
             & "took" & Natural'Image (Took_Now) & " frames of the DMI's "
             & "present run in order and" & Natural'Image (Took_Before)
             & " of an earlier run, none after the new run was heard with "
             & "a later echo; the DMI took" & Natural'Image (Took_At_DMI)
             & " in order (bad:" & Natural'Image (Bad_Board)
             & Natural'Image (Bad_DMI) & ")");
      Ada.Text_IO.Put_Line
        ("  link order, random:" & Natural'Image (Cycles) & " cycles,"
         & Natural'Image (Restarts_B) & " on-board and"
         & Natural'Image (Restarts_D) & " DMI restarts; the on-board took"
         & Natural'Image (Took_Now) & " of the present run,"
         & Natural'Image (Took_Before) & " of an earlier one; the DMI took"
         & Natural'Image (Took_At_DMI));
      Check (Restarts_B > 20 and then Restarts_D > 100
               and then Took_Now - Took_Last > 0,
             "link order: the random run restarted both ends and the "
             & "on-board took the DMI's frames at its end");
   end Scenario_Link_Random;

   --------------------------------------------------------------------
   --  The DMI's receiver keeps its place over a silence (the hosts no
   --  longer reset it; Reset_Receiver keeps the order)
   --------------------------------------------------------------------

   procedure Scenario_Link_Silence_Keeps_Place is
      S    : Sender_T := Timed (Start (1, 950), 100);
      Old  : Wire_T := (others => 0);
      L    : Stream_Element_Offset;
   begin
      DMI_Test_Support.Reset;
      DMI_End.Restart_Follower;
      General_Parameters.EVC_Link_Timeout_Ms := 1000;
      DMI_End.Receive (Link_Frame (S, Speed_Frame (30)));
      Encode (S, Speed_Frame (40), Old, L);
      DMI_End.Receive (Old (1 .. L));
      DMI_End.Receive (Link_Frame (S, Speed_Frame (50)));
      for K in 1 .. 25 loop
         DMI_Core.Tick (50);
      end loop;
      Check (DMI_Core.EVC_Link_Lost,
             "link silence: 1250 ms without a speed state, the failure "
             & "picture");
      --  what a host did at the loss, now harmless
      DMI_End.Reset_Receiver;
      DMI_End.Receive (Old (1 .. L));
      Check (DMI_Core.EVC_Link_Lost,
             "link silence: a copy from before the silence does not end the "
             & "failure picture");
      Set_Time (S, 1_400);
      DMI_End.Receive (Link_Frame (S, Speed_Frame (60)));
      Check (not DMI_Core.EVC_Link_Lost,
             "link silence: the next frame of the on-board ends it");
      General_Parameters.EVC_Link_Timeout_Ms := 0;
   end Scenario_Link_Silence_Keeps_Place;

end DMI_Test_Link;
