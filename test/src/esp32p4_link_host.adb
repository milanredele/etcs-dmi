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

--  The on-board's side of ports/esp32p4/run.sh link: the source's end of
--  DMI_Link (common/, DMI_Link_End for the cab A's DMI) sending the
--  messages of the picture planning_fs (those ports/dmi's
--  DMI_Light_Pictures.Prepare gives DMI_Core for its golden: mode FS in
--  level 1, the on-board state, the speed state, the planning) as link
--  frames in UDP datagrams to the DMI's box under the ESP Emulator,
--  through the emulator's forwarded port on the host's loopback, and the
--  box's own frames taken back and checked.
--
--    esp32p4_link_host PORT [SOURCE_PORT [CYCLES [EPOCH [EVENTS]]]]
--
--  Sends from 127.0.0.1:SOURCE_PORT (5001 by default, the on-board's port
--  the box is configured with) to 127.0.0.1:PORT, binds nothing else and
--  sends nothing elsewhere (the loopback only). The link's epoch is EPOCH
--  (7 by default). EVENTS "start" (the default): CYCLES (3 by default)
--  cycles 100 ms apart, each the four messages in one datagram, as an
--  on-board sends them every cycle (a DMI that timed out before the first
--  one drops the mode until a speed state comes: the second cycle's mode
--  builds the picture); then 1.5 s of listening, then silence (the box's
--  silence bound is run.sh's to watch). "events": the same, then 1.5 s
--  more of silence, then the on-board back (cycles 200 ms apart for
--  2.5 s: the box asks for the picture), then one datagram dropped (the
--  box sees a gap and asks for the picture), 2.5 s of cycles more.
--  "restart": a restarted on-board (run with a newer EPOCH): 2.5 s of
--  cycles, the box asks for the picture. Checked: datagrams came; every
--  link frame
--  taken by the source's rule (the epoch sent, an echo not later than the
--  time sent, (echo, sequence) newer than the last) with none corrupted,
--  malformed, foreign, stale or lost; every echo is a time this program
--  sent; the DMI asked for the whole picture (MSG_DMI_HELLO, its answer
--  to the link's first frame); the box's first datagram holds one
--  request and no driver's action is ever sent (the box's build of
--  run.sh link queues one before the first frame, which the box drops).
--  One line per check and the protocol
--  frames' types; exit 0 when every check held, 1 else. Host only.

with Ada.Command_Line; use Ada.Command_Line;
with Ada.Real_Time;    use Ada.Real_Time;
with Ada.Streams;      use Ada.Streams;
with Ada.Text_IO;      use Ada.Text_IO;
with DMI_Link_End;
with DMI_Link_Frame;
with DMI_Protocol;     use DMI_Protocol;
with GNAT.Sockets;     use GNAT.Sockets;
with Interfaces;       use Interfaces;

procedure ESP32P4_Link_Host is

   Box_Port : constant Port_Type := Port_Type'Value (Argument (1));
   Own_Port : constant Port_Type :=
     (if Argument_Count >= 2 then Port_Type'Value (Argument (2)) else 5001);
   Cycles   : constant Positive :=
     (if Argument_Count >= 3 then Positive'Value (Argument (3)) else 3);
   Epoch    : constant Unsigned_32 :=
     (if Argument_Count >= 4 then Unsigned_32'Value (Argument (4)) else 7);
   Events   : constant String :=
     (if Argument_Count >= 5 then Argument (5) else "start");

   Start    : constant Time := Clock;
   Failures : Natural := 0;

   Types    : array (Msg_Type_T) of Natural := (others => 0);
   Times    : array (1 .. 1_000) of Unsigned_64 := (others => 0);
   N_Times  : Natural := 0;
   Echo_Bad : Natural := 0;
   Echoes   : Natural := 0;
   Last_Echo : Unsigned_64 := 0;
   --  the requests and the frames of the box's first datagram
   First_Requests : Natural := 0;
   First_Frames   : Natural := 0;
   Datagrams : Natural := 0;
   First_Answer : Duration := 0.0;

   function Ms return Unsigned_64 is
     (Unsigned_64 (To_Duration (Clock - Start) * 1000.0) + 1);

   procedure Handle (Frame : Stream_Element_Array; Sent_Ms : Unsigned_64) is
   begin
      if Frame'Length >= Header_Length then
         Types (Msg_Type_T (Frame (Frame'First))) :=
           Types (Msg_Type_T (Frame (Frame'First))) + 1;
      end if;
      Echoes := Echoes + 1;
      Last_Echo := Sent_Ms;
      if not (for some T of Times (1 .. N_Times) => T = Sent_Ms) then
         Echo_Bad := Echo_Bad + 1;
      end if;
   end Handle;

   procedure Missed (Lost : Positive) is null;
   procedure Restarted is null;

   package Link is new DMI_Link_End
     (DMI => 1, Role => DMI_Link_Frame.Source, Capacity => 4_096,
      Handle => Handle, Missed => Missed, Restarted => Restarted);

   procedure Report (OK : Boolean; What : String) is
   begin
      Put_Line ((if OK then "ok:     " else "FAILED: ") & What);
      if not OK then
         Failures := Failures + 1;
      end if;
   end Report;

   function Hex (N : Natural) return String is
      Digits_16 : constant String := "0123456789ABCDEF";
   begin
      return (if N >= 16 then Hex (N / 16) else "")
        & Digits_16 (N mod 16 + 1);
   end Hex;

   --  The four messages of planning_fs, as DMI_Light_Pictures.Prepare
   --  hands them to DMI_Core, each a protocol frame (DMI_Protocol's
   --  header), one after the other in Out_Frames
   Out_Frames : Stream_Element_Array (1 .. 512);
   Out_Last   : Stream_Element_Offset;

   procedure Put_Picture is
      O : Stream_Element_Offset := Out_Frames'First;
      Gradients : constant array (1 .. 3) of Integer := (12, -5, 0);
      Grad_At   : constant array (1 .. 3) of Natural := (0, 800, 1800);
      type Triple is array (1 .. 3) of Natural;
      Speeds    : constant array (1 .. 3) of Triple :=
        ((1000, 70, 0), (1700, 40, 0), (2500, 0, 1));
   begin
      --  MSG_MODE_LEVEL: FS, level 1, nothing to acknowledge or
      --  announced, no LSSMA
      Put_Header (Out_Frames, O, MSG_MODE_LEVEL, Mode_Level_Length);
      Put_U8 (Out_Frames, O, 2);
      Put_U8 (Out_Frames, O, 4);
      Put_U8 (Out_Frames, O, 16#FF#);
      Put_U8 (Out_Frames, O, 16#FF#);
      Put_U8 (Out_Frames, O, 0);
      Put_U8 (Out_Frames, O, 0);
      Put_U8 (Out_Frames, O, 0);
      Put_U16 (Out_Frames, O, 16#FFFF#);
      --  MSG_ONBOARD: the level valid, standstill, override speed,
      --  position, adhesion modifiable, override allowed
      Put_Header (Out_Frames, O, MSG_ONBOARD, Onboard_Length);
      Put_U8 (Out_Frames, O, 4);
      Put_U8 (Out_Frames, O, 0);
      Put_U8 (Out_Frames, O, 0);
      Put_U8 (Out_Frames, O, 1 + 2 + 32);
      Put_U8 (Out_Frames, O, 2 + 16);
      for I in 1 .. 6 loop
         Put_U8 (Out_Frames, O, 0);
      end loop;
      --  MSG_SPEED_STATE in ceiling speed monitoring
      Put_Header (Out_Frames, O, MSG_SPEED_STATE, Speed_State_Length);
      Put_U16 (Out_Frames, O, 100);
      Put_U16 (Out_Frames, O, 140);
      Put_U16 (Out_Frames, O, 0);
      Put_U16 (Out_Frames, O, 0);
      Put_U16 (Out_Frames, O, 155);
      Put_U16 (Out_Frames, O, 145);
      Put_U32 (Out_Frames, O, 2500);
      Put_U8 (Out_Frames, O, 0);
      Put_U8 (Out_Frames, O, 2);
      Put_U8 (Out_Frames, O, 0);
      Put_U8 (Out_Frames, O, 0);
      Put_U8 (Out_Frames, O, 0);
      --  MSG_PLANNING: the MA at 2500 m, three gradients, three speed
      --  changes, two orders
      Put_Header (Out_Frames, O, MSG_PLANNING, 11 + 3 * 3 + 3 * 4 + 2 * 3);
      Put_U16 (Out_Frames, O, 2500);
      Put_U16 (Out_Frames, O, 1200);
      Put_U16 (Out_Frames, O, 16#FFFF#);
      Put_U16 (Out_Frames, O, 140);
      Put_U8 (Out_Frames, O, 3);
      for I in Gradients'Range loop
         Put_U16 (Out_Frames, O, Unsigned_16 (Grad_At (I)));
         Put_U8 (Out_Frames, O, (if Gradients (I) < 0
                                 then Unsigned_8 (256 + Gradients (I))
                                 else Unsigned_8 (Gradients (I))));
      end loop;
      Put_U8 (Out_Frames, O, 3);
      for S of Speeds loop
         Put_U16 (Out_Frames, O, Unsigned_16 (S (1)));
         Put_U16 (Out_Frames, O, Unsigned_16 (S (2))
                                   or (if S (3) /= 0 then 16#8000# else 0));
      end loop;
      Put_U8 (Out_Frames, O, 2);
      Put_U8 (Out_Frames, O, 2);
      Put_U16 (Out_Frames, O, 600);
      Put_U8 (Out_Frames, O, 5);
      Put_U16 (Out_Frames, O, 1500);
      Out_Last := O - 1;
   end Put_Picture;

   Socket  : Socket_Type;
   Box     : Sock_Addr_Type (Family_Inet);
   Own     : Sock_Addr_Type (Family_Inet);
   From    : Sock_Addr_Type;
   Link_Out : Stream_Element_Array (1 .. 1_472);
   In_Data : Stream_Element_Array (1 .. 2_048);
   Last    : Stream_Element_Offset;

   --  Datagrams from the box until Until_Ms, each to the link end
   procedure Listen (Until_Ms : Unsigned_64) is
   begin
      while Ms < Until_Ms loop
         begin
            Receive_Socket (Socket, In_Data, Last, From);
            if Last >= In_Data'First then
               if Datagrams = 0 then
                  First_Answer := To_Duration (Clock - Start);
               end if;
               Datagrams := Datagrams + 1;
               Link.Set_Time (Ms);
               Link.Receive_Datagram (In_Data (In_Data'First .. Last));
               if Datagrams = 1 then
                  First_Requests := Types (MSG_DMI_HELLO);
                  First_Frames := Echoes;
               end if;
            end if;
         exception
            when Socket_Error => null;  --  the receive's time-out
         end;
      end loop;
   end Listen;

   --  One cycle of the on-board: the picture's four messages as link
   --  frames in one datagram, at the time now; with Drop the frames are
   --  made (the sequence advances) and the datagram is not sent
   procedure Send_Cycle (Drop : Boolean; Quiet : Boolean) is
      T    : constant Unsigned_64 := Ms;
      Pos  : Stream_Element_Offset := Link_Out'First;
      F    : Stream_Element_Offset := Out_Frames'First;
      L, Sent_Last : Stream_Element_Offset;
   begin
      if N_Times < Times'Last then
         N_Times := N_Times + 1;
      end if;
      Times (N_Times) := T;
      Link.Set_Time (T);
      while F <= Out_Last loop
         L := F + Header_Length - 1
           + Stream_Element_Offset (Out_Frames (F + 1))
           + 256 * Stream_Element_Offset (Out_Frames (F + 2));
         Link.Send (Out_Frames (F .. L), Link_Out (Pos .. Link_Out'Last),
                    Sent_Last);
         Pos := Sent_Last + 1;
         F := L + 1;
      end loop;
      if not Drop then
         Send_Socket (Socket, Link_Out (Link_Out'First .. Pos - 1), Last,
                      To => Box);
      end if;
      if not Quiet then
         Put_Line ("esp32p4_link_host: cycle" & N_Times'Image & " at"
                   & T'Image & " ms: the picture's four messages in"
                   & Stream_Element_Offset'Image (Pos - 1) & " B"
                   & (if Drop then ", dropped" else ""));
      end if;
   end Send_Cycle;

   --  Cycles of Period ms for For_Ms, listening between them
   procedure Run_Cycles (For_Ms, Period : Unsigned_64; Quiet : Boolean) is
      Until_Ms : constant Unsigned_64 := Ms + For_Ms;
   begin
      while Ms < Until_Ms loop
         Send_Cycle (Drop => False, Quiet => Quiet);
         Listen (Times (N_Times) + Period);
      end loop;
   end Run_Cycles;

begin
   Create_Socket (Socket, Family_Inet, Socket_Datagram);
   Own.Addr := Inet_Addr ("127.0.0.1");
   Own.Port := Own_Port;
   Bind_Socket (Socket, Own);
   Set_Socket_Option (Socket, Socket_Level, (Receive_Timeout, 0.02));
   Box.Addr := Inet_Addr ("127.0.0.1");
   Box.Port := Box_Port;

   Link.Start_Sender (Epoch => Epoch);
   Put_Picture;
   if Events = "restart" then
      --  a restarted on-board: a newer epoch than the box took last, the
      --  picture every cycle; the box asks for the picture (Restarted)
      Put_Line ("esp32p4_link_host: restarted in epoch" & Epoch'Image);
      Run_Cycles (2_500, 200, Quiet => False);
      Report (Types (MSG_DMI_HELLO) > 0,
              "restart: the box asked for the picture (MSG_DMI_HELLO"
              & Types (MSG_DMI_HELLO)'Image & ")");
   else
      for C in 1 .. Cycles loop
         Send_Cycle (Drop => False, Quiet => False);
         Listen (Times (N_Times) + 100);
      end loop;
      Listen (Ms + 1_500);
   end if;
   if Events = "events" then
      declare
         Asked : Natural;
      begin
         --  silent 3 s in all: the box shows the lost link's picture
         Listen (Ms + 1_500);
         --  back after the silence: the speed state ends the loss and the
         --  box asks for the picture (DMI_Core.Note_Speed_State)
         Put_Line ("esp32p4_link_host: back at" & Ms'Image & " ms");
         Asked := Types (MSG_DMI_HELLO);
         Run_Cycles (2_500, 200, Quiet => True);
         Report (Types (MSG_DMI_HELLO) > Asked,
                 "back after the silence: the box asked for the picture ("
                 & Natural'Image (Types (MSG_DMI_HELLO) - Asked) & ")");
         --  a datagram lost: its link frames made and not sent, the next
         --  one's sequence beyond; the box asks for the picture (Missed)
         Put_Line ("esp32p4_link_host: a datagram dropped at" & Ms'Image
                   & " ms");
         Asked := Types (MSG_DMI_HELLO);
         Send_Cycle (Drop => True, Quiet => False);
         Run_Cycles (2_500, 200, Quiet => True);
         Report (Types (MSG_DMI_HELLO) > Asked,
                 "a gap: the box asked for the picture ("
                 & Natural'Image (Types (MSG_DMI_HELLO) - Asked) & ")");
      end;
   end if;
   Close_Socket (Socket);

   declare
      C : constant DMI_Link_Frame.Counters_T := Link.Counters;
   begin
      Report (Datagrams > 0, "datagrams from the box:" & Datagrams'Image
              & " (the first" & Duration'Image (First_Answer)
              & " s after the start)");
      Report (C.Accepted > 0 and then C.Accepted = Echoes,
              "link frames taken by the source's rule:" & C.Accepted'Image);
      Report (C.Corrupted = 0 and then C.Malformed = 0
                and then C.Oversized = 0 and then C.Foreign = 0
                and then C.Stale = 0,
              "none corrupted, malformed, oversized, foreign or stale ("
              & C.Corrupted'Image & C.Malformed'Image & C.Oversized'Image
              & C.Foreign'Image & C.Stale'Image & " )");
      Report (C.Lost = 0 and then C.Gaps = 0,
              "the box's sequence without a gap (lost" & C.Lost'Image
              & ", gaps" & C.Gaps'Image & ")");
      Report (Echoes > 0 and then Echo_Bad = 0,
              "every echo a time sent:" & Echo_Bad'Image & " not, the last"
              & Last_Echo'Image & " ms (sent:" & Times (1)'Image & " .."
              & Times (N_Times)'Image & ")");
      Report (Types (MSG_DMI_HELLO) > 0,
              "the DMI asked for the whole picture (MSG_DMI_HELLO"
              & Types (MSG_DMI_HELLO)'Image & ")");
      --  the box's build of run.sh link (ESP32P4_TEST=touch) queues a
      --  driver's action before the on-board's first frame: never sent,
      --  and the box's first datagram holds one request, first
      Report (Types (MSG_DRIVER_ACTION) = 0,
              "no driver's action from before the first frame sent"
              & " (MSG_DRIVER_ACTION" & Types (MSG_DRIVER_ACTION)'Image
              & ")");
      if Events /= "restart" then
         Report (First_Requests = 1,
                 "the box's first datagram: one picture request ("
                 & Natural'Image (First_Requests) & " of"
                 & Natural'Image (First_Frames) & " frames)");
      end if;
      Put ("esp32p4_link_host: the box's protocol frames by type:");
      for T in Types'Range loop
         if Types (T) > 0 then
            Put (" 0x" & (if T < 16 then "0" else "")
                 & Hex (Natural (T)) & ":" & Types (T)'Image);
         end if;
      end loop;
      New_Line;
   end;
   Put_Line ("esp32p4_link_host:" & Failures'Image & " failures");
   Set_Exit_Status (if Failures = 0 then Ada.Command_Line.Success
                    else Ada.Command_Line.Failure);
end ESP32P4_Link_Host;
