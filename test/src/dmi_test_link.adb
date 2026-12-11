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
      S     : Sender_T := Timed (Start (1, 7), 16#0102_0304#);
      D     : Decoder_T (Capacity_For (512));
      Hello : constant Stream_Element_Array := Protocol_Frame (16#43#, 0);
      Big   : constant Stream_Element_Array := Protocol_Frame (16#09#, 300);
      Small : constant Stream_Element_Array := Link_Frame (S, Hello);
      Large : constant Stream_Element_Array := Link_Frame (S, Big);
   begin
      Clear;
      Check (DMI_Link_CRC.CRC_32 (Digits_9) = 16#CBF4_3926#,
             "link: the CRC-32 of ""123456789"" is 16#CBF43926#");
      Check (Small'Length = Hello'Length + 17,
             "link: a protocol frame without payload costs 17 bytes more");
      Check (Large'Length = Big'Length + 18
               and then Large'Length <= Encoded_Max (Big'Length),
             "link: a frame of 305 bytes costs 18 bytes more");
      Check (Small (Small'Last) = 0 and then No_Zero (Small (1 .. Small'Last - 1))
               and then No_Zero (Large (1 .. Large'Last - 1)),
             "link: a frame ends on the delimiter and has no 0 inside");
      Feed_Note (D, Small);
      Check (Taken = 1 and then Last_Taken = 16#43# and then Last_Size = 5
               and then Gap = 0 and then not Restarted
               and then Sent_At = 16#0102_0304#,
             "link: the first frame taken unchanged, the sender's time with it");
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
      for Bit_At in 0 .. 8 * 48 - 1 loop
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
      Check (Flips = 8 * (Payload'Length + 17),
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

      --  the wrap: 65534, 65535, then 0 and 1 (the epoch marks a start)
      S.Next := 65_534;
      declare
         W1 : constant Stream_Element_Array := Link_Frame (S, Payload);
         W2 : constant Stream_Element_Array := Link_Frame (S, Payload);
         W3 : constant Stream_Element_Array := Link_Frame (S, Payload);
         W4 : constant Stream_Element_Array := Link_Frame (S, Payload);
         W5 : constant Stream_Element_Array := Link_Frame (S, Payload);
      begin
         Check (S.Next = 3, "link: the sequence wraps from 65535 to 0");
         Clear;
         Reset (D);
         Feed_Note (D, W1);
         Feed_Note (D, W2);
         Feed_Note (D, W3);
         Feed_Note (D, W4);
         Check (Taken = 4 and then Gap = 0 and then not Restarted,
                "link: 65534, 65535, 0, 1 taken without a loss");
         Feed_Note (D, W2);
         Check (Taken = 4, "link: 65535 after 1 dropped as stale");
         Clear;
         Reset (D);
         Feed_Note (D, W2);
         Feed_Note (D, W5);
         Check (Taken = 2 and then Gap = 2,
                "link: 65535 then 2 tells two frames lost");
      end;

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
      Reset (D);
      Feed_Note (D, Link_Frame (Other, Payload));
      Check (Taken = 3, "link: a receiver for the DMI of cab B takes its frames");
   end Scenario_Link_Foreign_And_Malformed;

   --------------------------------------------------------------------
   --  The DMI's answer to a gap: its hello, so that the on-board sends
   --  again what it sends once (the hosts' Missed)
   --------------------------------------------------------------------

   Hello_Due : Natural := 0;

   procedure To_DMI (Frame : Stream_Element_Array; Sent_Ms : Unsigned_32) is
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
      DMI_End.Reset_Receiver;
      DMI_Core.Tick (General_Parameters.Picture_Request_Interval_Ms);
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
      Check (Last = 22 and then Wire (Last) = 0,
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
               New_S.Next := Sequence_T ((J * 16_384) mod 65_536);
               Feed_Note (D, Link_Frame (New_S, Payload));
            end loop;
            New_S.Next := Sequence_T (A mod 65_536);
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
      DMI_End.Reset_Receiver;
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
      DMI_End.Reset_Receiver;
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
   --  The two roles: the on-board's end is the source of the epoch, a
   --  DMI's end a follower that adopts it (DMI_Link_End); every end
   --  below is one box's start, a new instance being a new start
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
      Last_Ms   : Unsigned_32 := 0;
      procedure Handle (Frame : Stream_Element_Array; Sent_Ms : Unsigned_32);
      procedure Missed (Lost : Positive);
      procedure Restarted;
      --  the default start request, DMI_Protocol.MSG_DMI_HELLO
      package E is new DMI_Link_End
        (DMI => Id, Role => R, Capacity => 256, Handle => Handle,
         Missed => Missed, Restarted => Restarted);
      --  Frame as the bytes it sends (none: not sent)
      function Put (Frame : Stream_Element_Array) return Stream_Element_Array;
   end Probe;

   package body Probe is
      procedure Handle (Frame : Stream_Element_Array; Sent_Ms : Unsigned_32)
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

   --  The on-board's end for DMI 1 and four starts of that DMI
   package Board is new Probe (1, Source);
   package DMI_A is new Probe (1, Follower);
   package DMI_B is new Probe (1, Follower);
   package DMI_C is new Probe (1, Follower);
   package DMI_D is new Probe (1, Follower);
   package DMI_E is new Probe (1, Follower);

   procedure Scenario_Link_DMI_Starts is
      Kept_Action : Wire_T := (others => 0);
      Kept_Last   : Stream_Element_Offset;
      Kept_Hello  : Wire_T := (others => 0);
      Kept_H_Last : Stream_Element_Offset;
      Handed      : Natural;
      Stale       : Natural;
      Old_Rule    : Sender_T;
   begin
      Board.E.Start_Sender (1_000);
      Board.E.Set_Time (12_345);

      --  (5) a DMI without an epoch: nothing before a frame of the
      --  on-board, then its start request alone
      Check (DMI_A.Put (Action_F)'Length = 0
               and then DMI_A.Put (Hello_F)'Length = 0,
             "link roles: a DMI that took nothing sends nothing, not even "
             & "its request");
      DMI_A.E.Receive (Board.Put (Speed_F));
      Check (DMI_A.Handed = 1 and then not DMI_A.E.Started,
             "link roles: the on-board's frame is handed on while the DMI "
             & "has no epoch (the on-board's current picture)");
      Check (DMI_A.Put (Action_F)'Length = 0,
             "link roles: a driver's action while the DMI has no epoch is "
             & "not sent");
      Board.E.Receive (DMI_A.Put (Hello_F));
      Check (Board.Handed = 1 and then Board.Last_Type = Hello_T
               and then Board.Restarts = 1
               and then Board.E.Sending_Epoch = 1_001,
             "link roles: the DMI's start request (epoch 0) taken and "
             & "handed on, the on-board's epoch stepped to 1001");
      DMI_A.E.Receive (Board.Put (Speed_F));
      Check (DMI_A.E.Started and then DMI_A.E.Sending_Epoch = 1_001
               and then DMI_A.Restarts = 1,
             "link roles: the DMI adopts the stepped epoch (told as a "
             & "restart: the picture asked again)");
      for K in 1 .. 50 loop
         Board.E.Receive (DMI_A.Put (Action_F));
      end loop;
      Check (Board.Handed = 51 and then Board.Last_Type = Action_T
               and then Board.Last_Ms = 12_345,
             "link roles: the DMI's actions taken, each carrying the "
             & "on-board's time it took last (the echo)");
      declare
         Late : constant Stream_Element_Array := DMI_A.Put (Action_F);
      begin
         Kept_Action (1 .. Late'Length) := Late;
         Kept_Last := Late'Length;
      end;

      --  (1) the DMI restarts and takes the on-board's frames before its
      --  first send
      DMI_B.E.Receive (Board.Put (Speed_F));
      DMI_B.E.Receive (Board.Put (Speed_F));
      --  the brief's first rule (adopt the newest epoch taken at once,
      --  sequence 0) would send in 1001 from 0: dropped as stale
      Stale := Board.E.Counters.Stale;
      Old_Rule := Start (1, 1_001);
      Board.E.Receive (Link_Frame (Old_Rule, Action_F));
      Check (Board.E.Counters.Stale = Stale + 1,
             "link roles: a restarted DMI sending in the epoch it took, "
             & "from sequence 0, would be dropped (the on-board's sequence "
             & "is past it)");
      Board.E.Receive (DMI_B.Put (Hello_F));
      Check (Board.E.Sending_Epoch = 1_002,
             "link roles: the restarted DMI's start request steps the "
             & "epoch to 1002");
      Handed := Board.Handed;
      Board.E.Receive (Kept_Action (1 .. Kept_Last));
      Check (Board.Handed = Handed,
             "link roles: a frame of the DMI from before its restart, "
             & "delivered late, dropped");
      DMI_B.E.Receive (Board.Put (Speed_F));
      Board.E.Receive (DMI_B.Put (Action_F));
      Check (DMI_B.E.Sending_Epoch = 1_002
               and then Board.Handed = Handed + 1
               and then Board.Last_Type = Action_T,
             "link roles: the restarted DMI's action taken within the "
             & "next exchange");

      --  (1) twice within a tenth of a second (a clock set back has no
      --  part: the DMI has no clock): C's request taken, C gone, D starts
      DMI_C.E.Receive (Board.Put (Speed_F));
      declare
         C_Hello : constant Stream_Element_Array := DMI_C.Put (Hello_F);
      begin
         Kept_Hello (1 .. C_Hello'Length) := C_Hello;
         Kept_H_Last := C_Hello'Length;
         Board.E.Receive (C_Hello);
      end;
      DMI_D.E.Receive (Board.Put (Speed_F));
      Board.E.Receive (DMI_D.Put (Hello_F));
      DMI_D.E.Receive (Board.Put (Speed_F));
      Handed := Board.Handed;
      Board.E.Receive (DMI_D.Put (Action_F));
      Check (Board.E.Sending_Epoch = 1_004
               and then DMI_D.E.Sending_Epoch = 1_004
               and then Board.Handed = Handed + 1,
             "link roles: two restarts of the DMI in a row: the second's "
             & "action taken in epoch 1004");

      --  (1) the start request lost: the epoch is not stepped, the DMI
      --  adopts nothing (not newer than the one it took before it asked)
      --  and sends nothing; its host asks again within the second
      DMI_E.E.Receive (Board.Put (Speed_F));
      Check (DMI_E.Put (Hello_F)'Length > 0,
             "link roles: E's start request sent (and lost)");
      DMI_E.E.Receive (Board.Put (Speed_F));
      Check (not DMI_E.E.Started and then DMI_E.Put (Action_F)'Length = 0,
             "link roles: after a lost start request the DMI adopts not the "
             & "epoch its earlier self used and sends no action");
      Stale := Board.E.Counters.Stale;
      Old_Rule := Start (1, 1_004);
      Board.E.Receive (Link_Frame (Old_Rule, Action_F));
      Check (Board.E.Counters.Stale = Stale + 1,
             "link roles: adopting it (the brief's first rule) would have "
             & "the DMI's frames dropped");
      Board.E.Receive (DMI_E.Put (Hello_F));
      DMI_E.E.Receive (Board.Put (Speed_F));
      Handed := Board.Handed;
      Board.E.Receive (DMI_E.Put (Action_F));
      Check (DMI_E.E.Sending_Epoch = 1_005
               and then Board.Handed = Handed + 1,
             "link roles: the request sent again: epoch 1005, the action "
             & "taken");

      --  (4) a late copy of C's start request: a new epoch and the
      --  picture asked again, a hiccup; E's action in flight in 1005
      --  dropped, not taken twice
      declare
         In_Flight : constant Stream_Element_Array := DMI_E.Put (Action_F);
      begin
         Handed := Board.Handed;
         Board.E.Receive (Kept_Hello (1 .. Kept_H_Last));
         Check (Board.E.Sending_Epoch = 1_006
                  and then Board.Handed = Handed + 1
                  and then Board.Last_Type = Hello_T,
                "link roles: a late copy of a start request steps the "
                & "epoch (1006) and hands the picture request on again");
         Board.E.Receive (In_Flight);
         Check (Board.Handed = Handed + 1,
                "link roles: the DMI's action of the epoch before, in "
                & "flight, dropped (pressed again, never taken twice)");
      end;
      Handed := DMI_E.Restarts;
      DMI_E.E.Receive (Board.Put (Speed_F));
      Board.E.Receive (DMI_E.Put (Action_F));
      Check (DMI_E.E.Sending_Epoch = 1_006 and then DMI_E.Restarts = Handed + 1
               and then Board.Last_Type = Action_T,
             "link roles: the DMI adopts 1006 directly (told: the picture "
             & "asked), its next action taken");
   end Scenario_Link_DMI_Starts;

   --  Two starts of the on-board for DMI 1, its end for DMI 2 on the
   --  same host, and the DMIs
   package Board_2 is new Probe (1, Source);
   package Board_3 is new Probe (1, Source);
   package Board_3_DMI_2 is new Probe (2, Source);
   package DMI_F is new Probe (1, Follower);
   package DMI_G is new Probe (1, Follower);
   package DMI_2 is new Probe (2, Follower);
   package DMI_2b is new Probe (2, Follower);

   procedure Scenario_Link_Onboard_Starts is
      Handed : Natural;
      Stale  : Natural;
      Old    : Wire_T := (others => 0);
      Old_Last : Stream_Element_Offset;
   begin
      --  DMI F with the on-board's start 2 (epoch 5000)
      Board_2.E.Start_Sender (5_000);
      DMI_F.E.Receive (Board_2.Put (Speed_F));
      Board_2.E.Receive (DMI_F.Put (Hello_F));
      DMI_F.E.Receive (Board_2.Put (Speed_F));
      declare
         Late : constant Stream_Element_Array := Board_2.Put (Speed_F);
      begin
         Old (1 .. Late'Length) := Late;
         Old_Last := Late'Length;
      end;
      Check (DMI_F.E.Sending_Epoch = 5_001,
             "link roles: DMI F in the on-board's epoch 5001");

      --  (2) the on-board restarts (start 3, epoch 6000): F takes it as a
      --  restart, asks for the picture, adopts it; the old start's frames
      --  dropped
      Board_3.E.Start_Sender (6_000);
      Handed := DMI_F.Restarts;
      DMI_F.E.Receive (Board_3.Put (Speed_F));
      Check (DMI_F.Restarts = Handed + 1
               and then DMI_F.E.Sending_Epoch = 6_000,
             "link roles: after the on-board's restart the DMI asks for the "
             & "picture and sends in its new epoch");
      Board_3.E.Receive (DMI_F.Put (Action_F));
      Check (Board_3.Handed = 1 and then Board_3.Last_Type = Action_T,
             "link roles: the restarted on-board takes the DMI's action");
      Stale := DMI_F.E.Counters.Stale;
      Handed := DMI_F.Handed;
      DMI_F.E.Receive (Old (1 .. Old_Last));
      Check (DMI_F.E.Counters.Stale = Stale + 1
               and then DMI_F.Handed = Handed,
             "link roles: a frame of the on-board's start before, late, "
             & "dropped");

      --  (6) the same host's end for DMI 2: its own epoch; the frames of
      --  the other DMI's link are foreign at each end
      Board_3_DMI_2.E.Start_Sender (6_000);
      DMI_2.E.Receive (Board_3.Put (Speed_F));
      Check (DMI_2.Handed = 0 and then DMI_2.E.Counters.Foreign = 1,
             "link roles: DMI 2 drops the frames for DMI 1");
      DMI_2.E.Receive (Board_3_DMI_2.Put (Speed_F));
      Board_3_DMI_2.E.Receive (DMI_2.Put (Hello_F));
      DMI_2.E.Receive (Board_3_DMI_2.Put (Speed_F));
      Board_3_DMI_2.E.Receive (DMI_2.Put (Action_F));
      Check (DMI_2.E.Sending_Epoch = 6_001
               and then Board_3.E.Sending_Epoch = 6_000
               and then Board_3_DMI_2.Last_Type = Action_T,
             "link roles: DMI 2's start steps the epoch of its own link "
             & "(6001), DMI 1's stays (6000)");
      --  DMI 1 restarts (G): DMI 2 undisturbed
      DMI_G.E.Receive (Board_3.Put (Speed_F));
      Board_3.E.Receive (DMI_G.Put (Hello_F));
      DMI_G.E.Receive (Board_3.Put (Speed_F));
      Board_3.E.Receive (DMI_G.Put (Action_F));
      Handed := Board_3_DMI_2.Handed;
      Board_3_DMI_2.E.Receive (DMI_2.Put (Action_F));
      DMI_2.E.Receive (Board_3_DMI_2.Put (Speed_F));
      Check (Board_3.E.Sending_Epoch = 6_001
               and then Board_3.Last_Type = Action_T
               and then Board_3_DMI_2.E.Sending_Epoch = 6_001
               and then Board_3_DMI_2.Handed = Handed + 1
               and then DMI_2.E.Sending_Epoch = 6_001
               and then Board_3.E.Counters.Foreign = 0
               and then Board_3_DMI_2.E.Counters.Foreign = 0,
             "link roles: DMI 1's restart steps its link only; DMI 2's "
             & "action taken, its epoch kept");

      --  (3) both restart: the on-board (start 4 for DMI 2, epoch 7000)
      --  and DMI 2 (2b) at once; 2b takes the new start's frame first
      declare
         package Board_4 is new Probe (2, Source);
      begin
         Board_4.E.Start_Sender (7_000);
         DMI_2b.E.Receive (Board_3_DMI_2.Put (Speed_F)); -- the old, late
         DMI_2b.E.Receive (Board_4.Put (Speed_F));
         Board_4.E.Receive (DMI_2b.Put (Hello_F));
         DMI_2b.E.Receive (Board_4.Put (Speed_F));
         Board_4.E.Receive (DMI_2b.Put (Action_F));
         Check (DMI_2b.E.Sending_Epoch = 7_001
                  and then Board_4.Handed = 2
                  and then Board_4.Last_Type = Action_T,
                "link roles: both restarted: the DMI's request steps the "
                & "new start's epoch (7001), its action taken");

         --  (7) inside the epoch: a copy, an overtaken frame, a loss and
         --  a corrupted frame at the on-board's end, as on master
         declare
            A1 : constant Stream_Element_Array := DMI_2b.Put (Action_F);
            A2 : constant Stream_Element_Array := DMI_2b.Put (Action_F);
            A3 : constant Stream_Element_Array := DMI_2b.Put (Action_F);
            A4 : Stream_Element_Array := DMI_2b.Put (Action_F);
            A5 : constant Stream_Element_Array := DMI_2b.Put (Action_F);
            pragma Unreferenced (A3); -- made and lost on the wire
         begin
            Board_4.E.Receive (A2);
            Board_4.E.Receive (A2);
            Board_4.E.Receive (A1);
            A4 (A4'First + 3) := A4 (A4'First + 3) xor 16#10#;
            Board_4.E.Receive (A4);
            Board_4.E.Receive (A5);
            Check (Board_4.Handed = 4
                     and then Board_4.E.Counters.Stale = 2
                     and then Board_4.E.Counters.Corrupted = 1
                     and then Board_4.Gaps = 3,
                   "link roles: inside an epoch at the on-board's end: "
                   & "the copy and the overtaken frame stale, the flipped "
                   & "one corrupted, the gaps counted (A1, A3, A4)");
         end;
      end;
   end Scenario_Link_Onboard_Starts;

end DMI_Test_Link;
