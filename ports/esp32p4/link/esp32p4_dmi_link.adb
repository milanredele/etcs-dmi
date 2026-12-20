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

--  The addresses are ESP32P4_Box_Net's (the ESP Emulator's user network
--  of ports/esp32p4/run.sh link, kept for the bench's cable): the box
--  10.0.2.2 port 5000, the on-board 10.0.2.1 port 5001, its MAC asked
--  by ARP. On a train they are the installation's (static MAC addresses,
--  the user's decision of 2026-12-11).

with Ada.Streams;     use Ada.Streams;
with DMI_Core;
with DMI_Link_End;
with DMI_Link_Frame;
with DMI_Protocol;
with DMI_Sounds;
with Display.Screen;
with ESP32P4_Board;   use ESP32P4_Board;
with ESP32P4_Box_Net;
with ESP32P4_Clock;
with ESP32P4_Display;
with ESP32P4_DSI;
with ESP32P4_Early_Outbox;
with ESP32P4_EMAC;
with ESP32P4_EMAC_Ring;
with ESP32P4_Emu_Net;
with ESP32P4_Net_Host;
with ESP32P4_Pack;
with ESP32P4_SHA256;
with ESP32P4_Stack_Guard;
with ESP32P4_Test_Variant;
with ESP32P4_Cache;
with ESP32P4_Cache_Plan;
with ESP32P4_Link_Host;
with ESP32P4_VDMA;
with ESP32P4_Watchdog;
with ESP32P4_Clock_Host;
with Interfaces;      use Interfaces;
with Net_Box;
with Net_Ethernet;
with Net_Wire;        use Net_Wire;
with ESP32P4_Panel;
with System.Machine_Code;

package body ESP32P4_DMI_Link is

   --  The emulator's network deviates from the segment's rules
   --  (ESP32P4_Emu_Net): under the emulator only (ESP32P4_Net_Host of
   --  ports/esp32p4/eth/emulator; the board's twin has none), the checksum
   --  is written into its datagrams, the on-board's port is learnt from
   --  the first datagram refused for its port, and a first datagram (one
   --  byte 0, an empty link frame) teaches the emulator the box's MAC
   Emulated_Network : constant Boolean := ESP32P4_Net_Host.Emulated_Network;

   Cycle_Ms : constant := 50;

   --  The halts of the test variants by the variant's name (ports/
   --  esp32p4/dmi/variant: illegal, hang, ethernet; never shipped)
   Test_Illegal  : constant Boolean := ESP32P4_Test_Variant.Name = "illegal";
   Test_Hang     : constant Boolean := ESP32P4_Test_Variant.Name = "hang";
   --  the loop never feeds the watchdog: the reset's time from the
   --  loop's arm, the box cycling on
   Test_No_Feed  : constant Boolean :=
     ESP32P4_Test_Variant.Name = "wdtnofeed"
     or else ESP32P4_Test_Variant.Name = "wdt400nofeed";
   Test_Ethernet : constant Boolean :=
     ESP32P4_Test_Variant.Name = "ethernet";
   --  the halts of the picture made on purpose: the stream stopped, the
   --  display's start taken as failed, a write-back that does not end
   Test_Halt_Stream : constant Boolean :=
     ESP32P4_Test_Variant.Name = "haltstream";
   Test_Halt_Panel  : constant Boolean :=
     ESP32P4_Test_Variant.Name = "haltpanel";
   Test_Halt_Cache  : constant Boolean :=
     ESP32P4_Test_Variant.Name = "haltcache";

   --  At most this many frames are read from the EMAC between two looks
   --  at the clock (the receive ring holds eight)
   Frames_Per_Look : constant := 16;

   Config : Net_Box.Config_T := ESP32P4_Box_Net.Config;

   Box         : Net_Box.Box_T;
   Raw         : ESP32P4_EMAC_Ring.Buffer_T;
   Out_Raw     : ESP32P4_EMAC_Ring.Buffer_T := (others => 0);
   In_Frame    : Net_Ethernet.Frame_T := (others => 0);
   Out_Frame   : Net_Ethernet.Frame_T := (others => 0);
   Payload     : Octets (1 .. Net_Box.Max_Payload) := (others => 0);
   Out_Payload : Octets (1 .. Net_Box.Max_Payload) := (others => 0);
   Datagram    : Stream_Element_Array (1 .. Net_Box.Max_Payload) :=
     (others => 0);
   Link_Out    : Stream_Element_Array (1 .. Net_Box.Max_Payload) :=
     (others => 0);
   --  room for the picture request put in front (ESP32P4_Early_Outbox)
   Outbox      : Stream_Element_Array
     (1 .. DMI_Core.Outbox_Size + ESP32P4_Early_Outbox.Header_Length) :=
     (others => 0);
   Early_Dropped : Unsigned_32 := 0;  -- frames queued before the first

   Learnt       : Boolean := False;
   Filled       : Unsigned_32 := 0;
   Taken        : Unsigned_32 := 0;  -- messages handed on in the cycle
   Messages     : Unsigned_32 := 0;  -- messages handed on in all
   Datagrams_In : Unsigned_32 := 0;
   Datagrams    : Unsigned_32 := 0;  -- datagrams sent to the on-board
   Frames_Sent  : Unsigned_32 := 0;  -- protocol frames among them
   Frames_Dropped : Unsigned_32 := 0;  -- not whole, or beyond a datagram
   Requests     : Unsigned_32 := 0;  -- Missed and Restarted
   Now_Ms       : Unsigned_64 := 0;
   Last_Tick    : Unsigned_64 := 0;  -- DMI_Core's time, the clock's ms
   Last_Message : Unsigned_64 := 0;  -- the clock's ms of the last taken
   Draw_Max     : Unsigned_32 := 0;  -- the largest Render and refresh
   Draw_Max_Ms  : Unsigned_64 := 0;  -- of a cycle, in the clock's ms
   Changed_Max  : Unsigned_32 := 0;  -- DMI pixels refreshed at most

   --  DMI_Core's time brought to the clock's: before a datagram is
   --  handed on (a message taken is of age 0 when it is taken, not aged
   --  by the part of the cycle before it came) and at a cycle's end
   procedure Advance is
   begin
      Now_Ms := ESP32P4_Clock.Milliseconds;
      --  a fault of the box's clock (B11055): the box can no longer
      --  measure the silence, so it shows the DMI's own failure picture
      --  (DMI_Core.Enter_Failure, held until a restart) and says so
      if ESP32P4_Clock.Fault and then not DMI_Core.Failed then
         Put_Line ("box: clock fault: " & ESP32P4_Clock.Fault_Text);
         DMI_Core.Enter_Failure;
      end if;
      if Now_Ms > Last_Tick then
         DMI_Core.Tick
           (Natural (Unsigned_64'Min (Now_Ms - Last_Tick, 600_000)));
         Last_Tick := Now_Ms;
      end if;
   end Advance;

   function Img (C : Unsigned_32) return String is (Image (Unsigned_64 (C)));

   function Net_Now return Net_Box.Time_T is
     (Net_Box.Time_T (Now_Ms mod 2**32));

   --  A protocol frame the link end took, to DMI_Core
   procedure Handle (Frame : Stream_Element_Array; Sent_Ms : Unsigned_64) is
      pragma Unreferenced (Sent_Ms);
   begin
      if Frame'Length >= DMI_Protocol.Header_Length then
         DMI_Core.Handle_Message
           (DMI_Protocol.Msg_Type_T (Frame (Frame'First)),
            Frame (Frame'First + DMI_Protocol.Header_Length .. Frame'Last));
         Taken := Taken + 1;
         Messages := Messages + 1;
      end if;
   end Handle;

   procedure Missed (Lost : Positive) is
      pragma Unreferenced (Lost);
   begin
      Requests := Requests + 1;
      DMI_Core.Request_Picture;
   end Missed;

   procedure Restarted is
   begin
      Requests := Requests + 1;
      DMI_Core.Request_Picture;
   end Restarted;

   package Link is new DMI_Link_End
     (DMI => 1, Role => DMI_Link_Frame.Follower, Capacity => 4_096,
      Handle => Handle, Missed => Missed, Restarted => Restarted);

   --  A frame of Net_Box to the EMAC
   procedure Transmit (N : Natural) is
      Sent : Boolean;
   begin
      for I in 1 .. N loop
         Out_Raw (I - 1) := Out_Frame (I);
      end loop;
      ESP32P4_EMAC.Send (Out_Raw, N, Sent);
   end Transmit;

   --  What Net_Box has to send by itself (ARP, a datagram held for it)
   procedure Flush is
      N : Natural;
   begin
      loop
         Net_Box.Take_Frame (Box, Out_Frame, N);
         exit when N = 0;
         Transmit (N);
      end loop;
   end Flush;

   --  Data as one datagram to the on-board
   procedure Send_Datagram (Data : Stream_Element_Array) is
      L : Natural;
   begin
      for I in Data'Range loop
         Out_Payload (Natural (I - Data'First) + 1) := Octet (Data (I));
      end loop;
      Net_Box.Send (Box, 1, Out_Payload (1 .. Data'Length), Net_Now,
                    Out_Frame, L);
      if L > 0 then
         Transmit (L);
      end if;
      Datagrams := Datagrams + 1;
   end Send_Datagram;

   procedure Pack is new ESP32P4_Pack (Link.Send, Send_Datagram);

   --  Before the link end took the on-board's first frame (a follower
   --  sends nothing before it), what DMI_Core queued is dropped but the
   --  picture request (ESP32P4_Early_Outbox, the user's decision of
   --  2026-12-18): the driver's actions of that time are not sent
   procedure Drop_Early is
      Last    : Stream_Element_Offset;
      Dropped : Natural;
   begin
      DMI_Core.Take_Outbox (Outbox, Last, With_Sounds => False);
      ESP32P4_Early_Outbox.Drop_Early (Outbox (Outbox'First .. Last),
                                       Dropped);
      Early_Dropped := Early_Dropped + Unsigned_32 (Dropped);
   end Drop_Early;

   --  DMI_Core's outbox, a link frame per protocol frame, as many to a
   --  datagram as fit; the request kept from before the first frame put
   --  first once
   procedure Service is
      Last    : Stream_Element_Offset;
      Frames  : Natural;
      Dropped : Natural;
   begin
      if Link.Counters.Accepted = 0 then
         Drop_Early;
         Flush;
         return;
      end if;
      DMI_Core.Take_Outbox
        (Outbox (Outbox'First .. DMI_Core.Outbox_Size), Last,
         With_Sounds => False);
      ESP32P4_Early_Outbox.Put_Request (Outbox, Last);
      Pack (Outbox (Outbox'First .. Last), Link_Out, Frames, Dropped);
      Frames_Sent := Frames_Sent + Unsigned_32 (Frames);
      Frames_Dropped := Frames_Dropped + Unsigned_32 (Dropped);
      Flush;
   end Service;

   --  Every frame the EMAC has, at most Frames_Per_Look
   procedure Receive_All is
      Length   : Natural;
      Got      : Boolean;
      Got_Data : Boolean;
      From     : Net_Box.Partner_Index;
      P_Length : Net_Box.Payload_Length_T;
      Port     : Unsigned_16;
      Found    : Boolean;
      Before   : Unsigned_32;
   begin
      for Count in 1 .. Frames_Per_Look loop
         ESP32P4_EMAC.Receive (Raw, Length, Got);
         exit when not Got;
         for I in 1 .. Length loop
            In_Frame (I) := Raw (I - 1);
         end loop;
         if Emulated_Network then
            ESP32P4_Emu_Net.Fill_UDP_Checksum (In_Frame, Length, Filled);
         end if;
         Net_Box.Receive (Box, In_Frame (1 .. Length), Net_Now, Got_Data,
                          From, Payload, P_Length);
         if Emulated_Network and then not Got_Data and then not Learnt
           and then Net_Box."<" (0, Net_Box.Counters (Box).UDP_Port)
         then
            ESP32P4_Emu_Net.Source_Port
              (In_Frame, Length, ESP32P4_Box_Net.Partner_Bytes, Port, Found);
            if Found then
               Learnt := True;
               Config.Partners (1).Port := Port;
               Put_Line ("etcs-dmi esp32p4 link: the on-board's port is "
                         & Img (Unsigned_32 (Port)));
               Net_Box.Start (Box, Config);
               Net_Box.Receive (Box, In_Frame (1 .. Length), Net_Now,
                                Got_Data, From, Payload, P_Length);
            end if;
         end if;
         if Got_Data then
            Datagrams_In := Datagrams_In + 1;
            for I in 1 .. P_Length loop
               Datagram (Stream_Element_Offset (I)) :=
                 Stream_Element (Payload (I));
            end loop;
            Before := Messages;
            Advance;
            if Link.Counters.Accepted = 0 then
               Drop_Early;
            end if;
            Link.Receive_Datagram
              (Datagram (1 .. Stream_Element_Offset (P_Length)));
            if Messages /= Before then
               Last_Message := Now_Ms;
            end if;
         end if;
      end loop;
      Flush;
   end Receive_All;

   --  A name and its count on UART0, without a frame of dynamic size
   procedure Put_Count (Name : String; Count : Unsigned_32) is
   begin
      Put (Name);
      Put (Img (Count));
   end Put_Count;

   --  The box's counters on one line, put in pieces
   procedure Put_Stats is
      C : constant DMI_Link_Frame.Counters_T := Link.Counters;
      R : constant ESP32P4_EMAC_Ring.Counters_T := ESP32P4_EMAC.Counters;
      S : constant ESP32P4_Display.Measure_T :=
        ESP32P4_Display.Served_Counts;
   begin
      Put_Count ("etcs-dmi esp32p4 link: stats messages ", Messages);
      Put_Count (" datagrams_in ", Datagrams_In);
      Put_Count (" accepted ", Unsigned_32 (C.Accepted));
      Put_Count (" corrupted ", Unsigned_32 (C.Corrupted));
      Put_Count (" malformed ", Unsigned_32 (C.Malformed));
      Put_Count (" foreign ", Unsigned_32 (C.Foreign));
      Put_Count (" stale ", Unsigned_32 (C.Stale));
      Put_Count (" lost ", Unsigned_32 (C.Lost));
      Put_Count (" restarts ", Unsigned_32 (C.Restarts));
      Put_Count (" requests ", Requests);
      Put_Count (" frames_sent ", Frames_Sent);
      Put_Count (" frames_dropped ", Frames_Dropped);
      Put_Count (" early_dropped ", Early_Dropped);
      Put_Count (" datagrams_out ", Datagrams);
      Put_Count (" sums_filled ", Filled);
      Put_Count (" rx ", Unsigned_32 (R.Rx_Frames));
      Put_Count (" rx_long ", Unsigned_32 (R.Rx_Too_Long));
      Put_Count (" tx ", Unsigned_32 (R.Tx_Frames));
      Put_Count (" box_taken ", Unsigned_32 (Net_Box.Counters (Box).Taken));
      Put_Count (" draw_max ", Draw_Max);
      Put_Count (" draw_max_ms ", Unsigned_32 (Draw_Max_Ms));
      Put_Count (" changed_max ", Changed_Max);
      Put_Count (" frames_read ", Unsigned_32 (S.Frames));
      Put_Count (" stood ", Unsigned_32 (S.Stood));
      Put_Count (" vsyncs ", Unsigned_32 (S.Vsyncs));
      Put_Count (" underruns ", Unsigned_32 (S.Underruns));
      Put_Line ("");
   end Put_Stats;

   --  The stream's counts since its start (ESP32P4_Display.Served_Counts:
   --  the frames read and the samples of the stream's figure that found it
   --  standing, the most of them in a row; a poll of the loop counts one
   --  vsync and one underrun at most) and the box's milliseconds, a line
   --  every Stream_Print_Ms while the stream runs, whether or not the
   --  on-board speaks
   procedure Put_Stream (Now : Unsigned_64) is
      S : constant ESP32P4_Display.Measure_T :=
        ESP32P4_Display.Served_Counts;
   begin
      Put ("etcs-dmi esp32p4 link: stream at ");
      Put (Image (Now));
      Put_Count (" ms, frames read ", Unsigned_32 (S.Frames));
      Put_Count (" stood ", Unsigned_32 (S.Stood));
      Put_Count (" longest ", Unsigned_32 (S.Longest));
      Put_Count (" vsyncs ", Unsigned_32 (S.Vsyncs));
      Put_Count (" underruns ", Unsigned_32 (S.Underruns));
      Put (", bridge fifo ");
      Put_Line (Hex (S.FIFO_Status));
   end Put_Stream;

   --  A halt of the box that knows itself (a start that failed, the
   --  stream standing, a write-back that did not end): its line, then the
   --  chip's restart (ESP32P4_Board.Restart, which does not return; this
   --  procedure is not marked so, for the test variants' calls). The
   --  user's decision of 2026-12-18 and 2026-12-20: a restart on every
   --  halt of the box, no count and no limit
   procedure Halt (What : String; More : String := "";
                   Last : String := "") is
   begin
      --  in pieces: a concatenation would be a frame of a size the stack
      --  tool cannot bound
      Put ("etcs-dmi esp32p4 link: halt: ");
      Put (What);
      Put (More);
      Put_Line (Last);
      Put_Line ("etcs-dmi esp32p4 link: restart");
      Restart;
   end Halt;

   --  A write-back of the panel's frame that did not end (Outcome not
   --  Written) is a halt: the glass's picture is no longer known
   procedure Check_Written (Outcome : ESP32P4_Cache_Plan.Outcome_T) is
      use type ESP32P4_Cache_Plan.Outcome_T;
   begin
      if Outcome /= ESP32P4_Cache_Plan.Written then
         Halt ("the frame's write-back did not end, ",
               ESP32P4_Cache_Plan.Outcome_T'Image (Outcome));
      end if;
   end Check_Written;

   procedure Start_Ethernet is
      PHY  : ESP32P4_EMAC.PHY_Address;
      Id_1 : Unsigned_16;
      Id_2 : Unsigned_16;
      Found : Boolean;
      Link_State : ESP32P4_EMAC.Link_T;
      OK   : Boolean;
   begin
      ESP32P4_EMAC.Start_Clocks_And_Pins;
      ESP32P4_EMAC.Find_PHY (PHY, Id_1, Id_2, Found);
      Link_State := ESP32P4_EMAC.Link (PHY);
      Put_Line ("etcs-dmi esp32p4 link: phy "
                & (if Found then "found" else "not found") & " at "
                & Img (PHY) & ", id " & Hex (Unsigned_32 (Id_1)) & " "
                & Hex (Unsigned_32 (Id_2)) & ", link "
                & (if Link_State.Up then "up" else "down")
                & (if Link_State.Fast then " 100" else " 10")
                & (if Link_State.Full then " full" else " half"));
      ESP32P4_EMAC.Start (ESP32P4_Box_Net.Box_MAC, Link_State, OK);
      --  a start that cannot end restarts the box, for ever (the user's
      --  decision of 2026-12-18: a restart on every halt of the box, no
      --  count and no limit)
      if not OK then
         Halt ("the DMA's reset did not end");
      end if;
      if Test_Ethernet then
         Halt ("test: the Ethernet's start taken as failed");
      end if;
      Net_Box.Start (Box, Config);
   end Start_Ethernet;

   --  The DMI's frame as the panel's units read it
   DMI_Frame : ESP32P4_Panel.Frame_T
     with Import, Address => Display.Screen.Frame_Address;

   Panel_Up : Boolean := False;

   function Instructions return Unsigned_32 is
      V : Unsigned_32;
   begin
      System.Machine_Code.Asm
        ("csrr %0, minstret", Outputs => Unsigned_32'Asm_Output ("=r", V),
         Volatile => True);
      return V;
   end Instructions;

   --  A display's start that failed at What: on the board's build a halt
   --  (ESP32P4_Link_Host.Panel_Required), under the emulator a line and
   --  the box runs on without a picture
   procedure Panel_Failed (What : String; Status : String := "") is
   begin
      Panel_Up := False;
      if ESP32P4_Link_Host.Panel_Required then
         Halt ("the panel did not start, ", What, Status);
      end if;
      Put ("etcs-dmi esp32p4 link: the panel is not up, ");
      Put (What);
      Put_Line (Status);
   end Panel_Failed;

   --  The panel brought up with the DMI's first picture (no mode yet) and
   --  streamed; a step that fails is Panel_Failed's
   procedure Start_Display is
      use type ESP32P4_DSI.Status_T;
      Result   : ESP32P4_DSI.Status_T;
      Commands : Natural;
      Bytes    : Natural;
      Started  : Boolean := False;
      Ready    : Boolean;
      Drawn    : ESP32P4_Cache_Plan.Outcome_T;
   begin
      --  the supplies, the external RAM and the panel's power first: on
      --  the chip nothing of the display works before them
      ESP32P4_Display.Prepare (Ready);
      if not Ready then
         Panel_Failed ("the PSRAM or the D-PHY's supply not ready");
         return;
      end if;
      --  a panel that does not answer on its I2C address (no power, not
      --  attached): the display's unit goes on without it for the test
      --  programs, the box does not where its picture is its purpose
      if ESP32P4_Link_Host.Panel_Required
        and then not ESP32P4_Display.Panel_Found
      then
         Panel_Failed ("no panel answered on the I2C bus");
         return;
      end if;
      ESP32P4_Display.Start_Panel (Result);
      if Result /= ESP32P4_DSI.OK then
         Panel_Failed ("the DSI's start ",
                       ESP32P4_DSI.Status_T'Image (Result));
         return;
      end if;
      ESP32P4_Display.Send_Sequence (Result, Commands, Bytes);
      if Test_Halt_Panel then
         Panel_Failed ("test: the panel's sequence taken as failed, ",
                       ESP32P4_DSI.Status_T'Image (Result));
         return;
      end if;
      if Result /= ESP32P4_DSI.OK then
         Panel_Failed ("the panel's sequence ",
                       ESP32P4_DSI.Status_T'Image (Result));
         return;
      end if;
      DMI_Core.Render;
      ESP32P4_Display.Draw (DMI_Frame, Drawn);
      Check_Written (Drawn);
      ESP32P4_Display.Start_Stream (Started);
      if not Started then
         Panel_Failed ("the stream not started");
         return;
      end if;
      Panel_Up := True;
      --  the backlight only now, with a picture behind it (the start
      --  sequence leaves it dark); full, as the picture program's: the
      --  brightness is not adjusted yet
      ESP32P4_Display.Backlight (100);
      Put ("etcs-dmi esp32p4 link: the panel streams at ");
      Put (Image (ESP32P4_Clock.Milliseconds));
      Put_Line (" ms");
   end Start_Display;

   --  Render, then the panel's pixels of what changed; the largest of
   --  both together kept in instructions and in the clock's ms
   procedure Draw_Cycle is
      A, B    : Unsigned_32;
      Start   : constant Unsigned_64 := ESP32P4_Clock.Milliseconds;
      Changed : Natural := 0;
      Outcome : ESP32P4_Cache_Plan.Outcome_T;
   begin
      A := Instructions;
      DMI_Core.Render;
      if Panel_Up then
         ESP32P4_Display.Update (DMI_Frame, Changed, Outcome);
         Check_Written (Outcome);
      end if;
      B := Instructions;
      Draw_Max := Unsigned_32'Max (Draw_Max, B - A);
      Draw_Max_Ms := Unsigned_64'Max
        (Draw_Max_Ms, ESP32P4_Clock.Milliseconds - Start);
      Changed_Max := Unsigned_32'Max (Changed_Max, Unsigned_32 (Changed));
   end Draw_Cycle;

   --  A digest of the frame costs the emulator about 700 ms of the host's
   --  time: printed when the link is lost or back, and while messages
   --  come at most once in this many ms of the clock
   Print_Ms : constant := 1_000;

   --  The stream's counts while the stream runs, a line every ten seconds
   Stream_Print_Ms : constant := 10_000;

   --  The cycle after which a test variant acts: two seconds of the loop
   Test_Cycle : constant := 40;

   --  The cycle after which the picture's halts are made on purpose:
   --  twelve seconds of the loop, after the first stream line
   Halt_Test_Cycle : constant := 240;

   --  The halts of the test variants (ESP32P4_TEST, never shipped): an
   --  illegal instruction (the core's exception), or the loop parked
   --  with the interrupts off (the watchdog's reset)
   procedure Run_Test is
   begin
      if Test_Illegal then
         Put_Line ("etcs-dmi esp32p4 link: test: an illegal instruction");
         System.Machine_Code.Asm (".4byte 0", Volatile => True);
      elsif Test_Hang then
         Put_Line ("etcs-dmi esp32p4 link: test: the loop stops feeding"
                   & " the watchdog, the core parked");
         Idle;
      end if;
   end Run_Test;

   --  The picture's halts of the test variants: the VDMA's channel
   --  stopped (the stream then stands: the loop's check), or the whole
   --  frame drawn again with its write-back's operations given up after
   --  one read of the control register
   procedure Run_Halt_Test is
      Stopped : Boolean;
      Drawn   : ESP32P4_Cache_Plan.Outcome_T;
   begin
      if Test_Halt_Stream then
         ESP32P4_VDMA.Stop (Stopped);
         Put ("etcs-dmi esp32p4 link: test: the VDMA's channel stopped");
         if Stopped then
            Put_Line ("");
         else
            Put_Line (" (still enabled)");
         end if;
      elsif Test_Halt_Cache and then Panel_Up then
         Put_Line ("etcs-dmi esp32p4 link: test: the frame drawn again,"
                   & " its write-back given up after one poll");
         ESP32P4_Cache.Cut_Next (1);
         ESP32P4_Display.Draw (DMI_Frame, Drawn);
         Check_Written (Drawn);
         Put_Line ("etcs-dmi esp32p4 link: test: the write-back ended");
      end if;
   end Run_Halt_Test;

   procedure Run is
      Cycle_Start : Unsigned_64;
      Last_Print  : Unsigned_64 := 0;
      Last_Stream : Unsigned_64 := 0;
      Cycles    : Unsigned_32 := 0;
      Was_Lost  : Boolean;
      --  the stream's state at the last cycle (ESP32P4_Display.Streaming)
      Was_Streaming : Boolean;
      Sound     : DMI_Sounds.Sound_T;
   begin
      ESP32P4_Stack_Guard.Arm;
      ESP32P4_Clock.Start;
      Put_Line ("etcs-dmi esp32p4 link: the DMI's code runs from flash");
      DMI_Core.Initialise;
      if ESP32P4_Test_Variant.Touch_Before_First then
         --  the test's driver's action before the on-board's first frame
         --  (run.sh link, ESP32P4_TEST=touch): dropped by the box
         DMI_Core.Queue_Message (DMI_Protocol.MSG_DRIVER_ACTION, (1 => 2));
         Put_Line ("etcs-dmi esp32p4 link: test: a driver's action queued"
                   & " before the on-board's first frame");
      end if;
      Start_Display;
      Start_Ethernet;
      if Emulated_Network then
         Link_Out (1) := 0;
         Send_Datagram (Link_Out (1 .. 1));
         Flush;
      end if;
      Put_Line ("etcs-dmi esp32p4 link: ready, 10.0.2.2 port 5000, the "
                & "on-board 10.0.2.1 port 5001, the network "
                & ESP32P4_Net_Host.Name & ", the clock "
                & ESP32P4_Clock.Source & " checked on "
                & ESP32P4_Clock.Judged_As & ", at "
                & Image (ESP32P4_Clock.Milliseconds) & " ms, mcycle "
                & Image (ESP32P4_Clock.Core_Cycles));
      --  the watchdog from the start's time to the loop's, fed once a
      --  cycle: a loop that stops cycling (a parked core, both of the
      --  clock's counters standing) ends in the chip's system reset
      ESP32P4_Watchdog.Arm (ESP32P4_Clock_Host.Watchdog_Ms);
      --  in pieces: no frame of dynamic size on the loop's stack
      Put ("etcs-dmi esp32p4 link: watchdog ");
      Put (Image (ESP32P4_Clock_Host.Watchdog_Ms));
      Put (" ms, config ");
      Put (Hex (ESP32P4_Watchdog.Config));
      Put (" stage 1 ");
      Put (Image (Unsigned_64 (ESP32P4_Watchdog.Stage_1)));
      Put (" of the slow clock, ");
      Put (Image (ESP32P4_Watchdog.Between_Arms / 16_000));
      Put_Line (" ms after the start's arm");
      Last_Tick := ESP32P4_Clock.Milliseconds;
      Cycle_Start := Last_Tick;
      Was_Lost := DMI_Core.EVC_Link_Lost;
      Was_Streaming := ESP32P4_Display.Streaming;
      loop
         Receive_All;
         ESP32P4_Display.Serve;
         if ESP32P4_Clock.Milliseconds - Cycle_Start >= Cycle_Ms then
            Advance;
            Cycle_Start := Now_Ms;
            Service;
            --  no sound device yet: the sounds' queue emptied
            while DMI_Sounds.Pop (Sound) loop
               null;
            end loop;
            Draw_Cycle;
            Cycles := Cycles + 1;
            if DMI_Core.EVC_Link_Lost /= Was_Lost
              or else (Taken > 0 and then Now_Ms - Last_Print >= Print_Ms)
            then
               Was_Lost := DMI_Core.EVC_Link_Lost;
               Last_Print := Now_Ms;
               Put_Count ("etcs-dmi esp32p4 link: cycle ", Cycles);
               Put (" at ");
               Put (Image (Now_Ms));
               Put (" ms (mcycle ");
               Put (Image (ESP32P4_Clock.Core_Cycles));
               Put_Count ("), ", Taken);
               Put (" messages, the last at ");
               Put (Image (Last_Message));
               Put (" ms, the link ");
               Put (if Was_Lost then "lost" else "up");
               Put (", frame sha256 ");
               Put_Line (ESP32P4_SHA256.Digest
                           (Display.Screen.Frame_Address,
                            Display.Screen.Frame_Size));
               Put_Stats;
               Taken := 0;
            end if;
            if ESP32P4_Display.Streaming
              and then Now_Ms - Last_Stream >= Stream_Print_Ms
            then
               Last_Stream := Now_Ms;
               Put_Stream (Now_Ms);
            end if;
            --  a stream that ran and stands (ESP32P4_Display.Streaming:
            --  its figure still for 100 ms) is a halt: its counts, then
            --  the halt's line and the restart; one that never ran was
            --  the display's start's (Start_Display)
            if ESP32P4_Display.Streaming /= Was_Streaming then
               Was_Streaming := not Was_Streaming;
               Put_Stream (Now_Ms);
               if not Was_Streaming then
                  Halt ("the stream stands, source ",
                        Hex (ESP32P4_Display.Source_Address));
               end if;
            end if;
            ESP32P4_Stack_Guard.Check;
            if not Test_No_Feed then
               ESP32P4_Watchdog.Feed;
            end if;
            if Cycles = Test_Cycle then
               Run_Test;
            end if;
            if Cycles = Halt_Test_Cycle then
               Run_Halt_Test;
            end if;
         end if;
      end loop;
   end Run;

end ESP32P4_DMI_Link;
