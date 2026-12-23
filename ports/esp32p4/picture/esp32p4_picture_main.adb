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

--  The DMI's reference picture on the kit's panel: the DMI renders
--  planning_fs as ports/esp32p4/dmi's program does (Initialise, the
--  picture's messages of DMI_Light_Pictures, one Tick, one Render; its
--  code from flash), the DMI frame's SHA-256 on UART0; then the panel
--  brought up (ESP32P4_Display: the DSI host, the D-PHY, the ILI9881C's
--  sequence), the DMI's frame drawn into the panel's frame in the PSRAM
--  (ESP32P4_Display.Draw, every line by ESP32P4_Panel.Panel_Line) and
--  streamed through the VDMA. The instructions (minstret) of the Render
--  and of the panel frame's refill are printed. Under the emulator,
--  ports/esp32p4/run.sh picture compares the DMI's digest with the golden
--  and the frame the co-simulated panel received with the host's picture
--  of the golden frame.

with Ada.Streams;     use Ada.Streams;
with DMI_Core;
with DMI_Light_Choice;
with DMI_Light_Pictures;
with DMI_Sounds;
with Display.Screen;
with ESP32P4_Board;   use ESP32P4_Board;
with ESP32P4_Cache;
with ESP32P4_Cache_Host;
with ESP32P4_Cache_Plan;
with ESP32P4_Cache_Probe;
with ESP32P4_Start;
with ESP32P4_Clock;
with ESP32P4_Display;
with ESP32P4_DSI;     use ESP32P4_DSI;
with ESP32P4_Panel;
with ESP32P4_Picture_Filter;
with ESP32P4_Picture_Pixel;
with ESP32P4_DMI_Outbox;
with ESP32P4_SHA256;
with ESP32P4_Stack_Guard;
with ESP32P4_VDMA;
with General_Parameters;
with Interfaces;      use Interfaces;
with Mem_C;
pragma Unreferenced (Mem_C);  --  the memory routines, ahead of the runtime's
with System.Machine_Code;
with System.Storage_Elements; use System.Storage_Elements;

procedure ESP32P4_Picture_Main is

   function Instructions return Unsigned_32 is
      V : Unsigned_32;
   begin
      System.Machine_Code.Asm
        ("csrr %0, minstret", Outputs => Unsigned_32'Asm_Output ("=r", V),
         Volatile => True);
      return V;
   end Instructions;

   --  the DMI's own frame, as ESP32P4_Panel reads it
   DMI_Frame : ESP32P4_Panel.Frame_T
     with Import, Address => Display.Screen.Frame_Address;

   --  Core cycles in microseconds, by the rate measured against the
   --  system timer at the clock's start
   function Micros (Cycles : Unsigned_64) return Unsigned_64 is
     (Cycles * 1000 / Unsigned_64'Max (ESP32P4_Clock.Cycles_Per_Ms, 1));

   --  The panel's rows the last frame's write-back named, read through
   --  the uncached view of the PSRAM against the panel's lines of the
   --  DMI frame: the bytes and rows that differ (on the chip: the
   --  emulator models no cache and no such view)
   procedure Read_Back (What : String) is
      use ESP32P4_Cache_Plan;
      Row       : constant := ESP32P4_Panel.Line_T'Length;
      Last      : constant Range_T := ESP32P4_Cache.Figures.Last;
      First_Row : constant Natural :=
        Natural ((Last.First - ESP32P4_VDMA.PSRAM_Base) / Row);
      Count     : constant Natural := Natural (Last.Size / Row);
      Expected  : ESP32P4_Panel.Line_T;
      Bytes, Rows : Natural := 0;
   begin
      Put ("picture: ");
      Put (What);
      if not ESP32P4_Cache_Host.Uncached_View then
         Put_Line (": not read back (the emulator's build)");
         return;
      end if;
      for Y in First_Row .. First_Row + Count - 1 loop
         ESP32P4_Panel.Panel_Line
           ((Turn   => ESP32P4_Panel.Default_Placement.Turn,
             Scale  => ESP32P4_Panel.Default_Placement.Scale,
             Filter => ESP32P4_Picture_Filter.Filter),
            DMI_Frame, Y, Expected);
         declare
            Plain : ESP32P4_Panel.Line_T
              with Import, Volatile, Address => To_Address
                (Integer_Address (Uncached (ESP32P4_VDMA.PSRAM_Base
                                            + Unsigned_32 (Y) * Row)));
            Before : constant Natural := Bytes;
         begin
            for I in Expected'Range loop
               if Plain (I) /= Expected (I) then
                  Bytes := Bytes + 1;
               end if;
            end loop;
            if Bytes /= Before then
               Rows := Rows + 1;
            end if;
         end;
      end loop;
      Put (": rows");
      Put (Natural'Image (First_Row));
      Put (" ..");
      Put (Natural'Image (First_Row + Count - 1));
      Put (" read uncached,");
      Put (Natural'Image (Bytes));
      Put (" B in");
      Put (Natural'Image (Rows));
      Put_Line (" rows differ from the DMI frame's lines");
   end Read_Back;

   --  A write-back of the frame that did not end, a line (a test program:
   --  the box makes it a halt)
   procedure Note_Write_Back (Outcome : ESP32P4_Cache_Plan.Outcome_T) is
      use type ESP32P4_Cache_Plan.Outcome_T;
   begin
      if Outcome /= ESP32P4_Cache_Plan.Written then
         Put ("picture: the frame's write-back did not end: ");
         Put_Line (ESP32P4_Cache_Plan.Outcome_T'Image (Outcome));
      end if;
   end Note_Write_Back;

   --  The frame's update after a change, and its rows read back at once
   --  and, when Wait, after a second with the loop standing
   procedure Changed_Once (What : String; Wait : Boolean) is
      Changed  : Natural;
      Start_Ms : Unsigned_64;
      Outcome  : ESP32P4_Cache_Plan.Outcome_T;
   begin
      ESP32P4_Display.Update (DMI_Frame, Changed, Outcome);
      Note_Write_Back (Outcome);
      Put ("picture: one more frame, ");
      Put (What);
      Put (",");
      Put (Natural'Image (Changed));
      Put_Line (" DMI pixels changed, no refresh after it");
      Read_Back ("at once");
      if Wait then
         Start_Ms := ESP32P4_Clock.Milliseconds;
         while ESP32P4_Clock.Milliseconds - Start_Ms < 1000 loop
            null;
         end loop;
         Read_Back ("after 1000 ms");
      end if;
   end Changed_Once;

   --  One more change after the dial and nothing after it: a speed of
   --  37 (the dial, in the DMI frame's upper half), then the DMI frame's
   --  last eight rows changed (the end of Refresh's scan: nothing of the
   --  scan follows them), then both undone, planning_fs again
   procedure Last_Write is
      Edge : constant Natural :=
        DMI_Frame'Last - 8 * ESP32P4_Panel.DMI_Width + 1;

      procedure Flip_Edge is
      begin
         for I in Edge .. DMI_Frame'Last loop
            DMI_Frame (I) := DMI_Frame (I) xor 1;
         end loop;
      end Flip_Edge;

      procedure Speed (S : Unsigned_16) is
      begin
         DMI_Light_Pictures.Send_Speed_State (S, 140, 155, 145, 2500, 2);
         DMI_Core.Tick (50);
         DMI_Core.Render;
      end Speed;
   begin
      Speed (37);
      Changed_Once ("speed 37", True);
      Flip_Edge;
      Changed_Once ("the last 8 DMI rows", True);
      Flip_Edge;
      Changed_Once ("the last 8 DMI rows back", False);
      Speed (100);
      Changed_Once ("speed 100", False);
   end Last_Write;

   --  A moving speed dial on the panel: Dial_Cycles cycles of 50 ms with
   --  the speed 2 km/h more each (60 to 98), every Render followed by the
   --  panel's refresh of what changed, then planning_fs's speed (100)
   --  again; the largest Render, refresh and cycle in instructions and in
   --  the clock's ms, and the last frame's digest
   Dial_Cycles : constant := 20;

   procedure Move_Dial is
      Render_Max, Update_Max, Cycle_Max, Changed_Max : Unsigned_32 := 0;
      Ms_Max : Unsigned_64 := 0;
      Changed : Natural;
      Outcome : ESP32P4_Cache_Plan.Outcome_T;
      Speed   : Unsigned_16;
      A, B, C : Unsigned_32;
      Start_Ms : Unsigned_64;
      U0, Took, Update_Cycles_Max : Unsigned_64 := 0;
      WB_Max, WB_Sum : Unsigned_64 := 0;
      WB_Bytes_Max   : Unsigned_32 := 0;
      Calls, Before  : Natural := 0;
   begin
      for K in 1 .. Dial_Cycles + 1 loop
         Speed := (if K > Dial_Cycles then 100 else Unsigned_16 (58 + 2 * K));
         Start_Ms := ESP32P4_Clock.Milliseconds;
         A := Instructions;
         DMI_Light_Pictures.Send_Speed_State (Speed, 140, 155, 145, 2500, 2);
         DMI_Core.Tick (50);
         DMI_Core.Render;
         B := Instructions;
         Before := ESP32P4_Cache.Figures.Calls;
         U0 := ESP32P4_Cache.Cycles;
         ESP32P4_Display.Update (DMI_Frame, Changed, Outcome);
         Took := ESP32P4_Cache.Cycles - U0;
         Note_Write_Back (Outcome);
         if ESP32P4_Cache.Figures.Calls > Before then
            Calls := Calls + 1;
            WB_Max := Unsigned_64'Max
              (WB_Max, ESP32P4_Cache.Figures.Last_Cycles);
            WB_Sum := WB_Sum + ESP32P4_Cache.Figures.Last_Cycles;
            WB_Bytes_Max := Unsigned_32'Max
              (WB_Bytes_Max, ESP32P4_Cache.Figures.Last_Lines.Size);
         end if;
         C := Instructions;
         Update_Cycles_Max := Unsigned_64'Max (Update_Cycles_Max, Took);
         ESP32P4_Display.Serve;
         Render_Max := Unsigned_32'Max (Render_Max, B - A);
         Update_Max := Unsigned_32'Max (Update_Max, C - B);
         Cycle_Max := Unsigned_32'Max (Cycle_Max, C - A);
         Changed_Max := Unsigned_32'Max (Changed_Max, Unsigned_32 (Changed));
         Ms_Max := Unsigned_64'Max
           (Ms_Max, ESP32P4_Clock.Milliseconds - Start_Ms);
      end loop;
      Put ("picture: the dial moved");
      Put (Natural'Image (Dial_Cycles));
      Put (" cycles, the largest: render and message ");
      Put (Image (Unsigned_64 (Render_Max)));
      Put (", refresh ");
      Put (Image (Unsigned_64 (Update_Max)));
      Put (" instructions for ");
      Put (Image (Unsigned_64 (Changed_Max)));
      Put (" DMI pixels, the cycle ");
      Put (Image (Unsigned_64 (Cycle_Max)));
      Put (" instructions, ");
      Put (Image (Ms_Max));
      Put_Line (" ms of the clock");
      Put ("picture: the dial's write-backs (probe ");
      Put (ESP32P4_Cache_Probe.Name);
      Put ("):");
      Put (Natural'Image (Calls));
      Put (", the largest ");
      Put (Image (WB_Max));
      Put (" cycles (");
      Put (Image (Micros (WB_Max)));
      Put (" us) for up to");
      Put (Unsigned_32'Image (WB_Bytes_Max));
      Put (" B, the mean ");
      Put (Image (WB_Sum / Unsigned_64 (Natural'Max (Calls, 1))));
      Put (" cycles; the frame's at the draw ");
      Put (Image (ESP32P4_Cache.Figures.Max_Cycles));
      Put (" cycles (");
      Put (Image (Micros (ESP32P4_Cache.Figures.Max_Cycles)));
      Put (" us) for");
      Put (Unsigned_32'Image (ESP32P4_Cache.Figures.Max_Size));
      Put (" B, the largest update with it ");
      Put (Image (Update_Cycles_Max));
      Put (" cycles (");
      Put (Image (Micros (Update_Cycles_Max)));
      Put_Line (" us)");
      Put ("picture: the dial's last frame sha256 ");
      Put_Line (ESP32P4_SHA256.Digest (Display.Screen.Frame_Address,
                                       Display.Screen.Frame_Size));
   end Move_Dial;

   Last     : Stream_Element_Offset;
   Sound    : DMI_Sounds.Sound_T;
   Result   : Status_T := OK;
   Commands : Natural := 0;
   Bytes    : Natural := 0;
   Started  : Boolean := False;
   Ready    : Boolean;
   I0, I1, I2, I3 : Unsigned_32;
   Drawn    : ESP32P4_Cache_Plan.Outcome_T;
begin
   ESP32P4_Stack_Guard.Arm;
   ESP32P4_Start.Start;
   ESP32P4_Start.Put_Report;
   ESP32P4_Clock.Start;
   Put_Line ("etcs-dmi esp32p4 picture: start");
   DMI_Core.Initialise;
   General_Parameters.EVC_Link_Timeout_Ms := 0;
   DMI_Light_Pictures.Prepare (DMI_Light_Choice.Picture);
   while DMI_Sounds.Pop (Sound) loop
      null;
   end loop;
   DMI_Core.Tick (50);
   DMI_Core.Take_Outbox (ESP32P4_DMI_Outbox.Buffer, Last,
                         With_Sounds => False);
   I0 := Instructions;
   DMI_Core.Render;
   I1 := Instructions;
   --  the lines in pieces: no frame of dynamic size in the main
   Put ("picture: render ");
   Put (Image (Unsigned_64 (I1 - I0)));
   Put_Line (" instructions");
   Put ("picture: frame sha256 ");
   Put_Line (ESP32P4_SHA256.Digest (Display.Screen.Frame_Address,
                                    Display.Screen.Frame_Size));

   ESP32P4_Display.Prepare (Ready);
   if not Ready then
      Put_Line ("picture: done");
      Idle;
   end if;
   --  the panel's pixel clock: Kit_Panel's, or the variant pix80's
   ESP32P4_Display.Use_Pixel_KHz (ESP32P4_Picture_Pixel.KHz);
   ESP32P4_Display.Start_Panel (Result);
   Put ("dsi: host ");
   Put (Status_T'Image (Result));
   Put (", phy status ");
   Put_Line (Hex (PHY_Status));
   if Result = OK then
      ESP32P4_Display.Send_Sequence (Result, Commands, Bytes);
   end if;
   Put ("dsi: commands sent");
   Put (Natural'Image (Commands));
   Put (", bytes");
   Put (Natural'Image (Bytes));
   Put (", ");
   Put_Line (Status_T'Image (Result));
   if Result = OK then
      --  nearest, or by area in the variant area
      ESP32P4_Display.Use_Filter (ESP32P4_Picture_Filter.Filter);
      Put ("picture: the panel's filter ");
      Put_Line (ESP32P4_Panel.Filter_T'Image (ESP32P4_Picture_Filter.Filter));
      I2 := Instructions;
      ESP32P4_Display.Draw (DMI_Frame, Drawn);
      I3 := Instructions;
      Note_Write_Back (Drawn);
      Put ("picture: panel frame drawn, ");
      Put (Image (Unsigned_64 (I3 - I2)));
      Put_Line (" instructions");
      ESP32P4_Display.Start_Stream (Started);
      Put ("dsi: video ");
      Put (if Started then "started" else "refused");
      Put (", vdma status ");
      Put_Line (Hex (ESP32P4_VDMA.Channel_Status));
      ESP32P4_Display.Backlight (100);
      Move_Dial;
      Last_Write;
   end if;
   ESP32P4_Stack_Guard.Check;
   Put_Line ("picture: the stack's guard intact");
   Put_Line ("picture: done");
   --  the stream served and its figure printed every 10 s (the frames
   --  the VDMA read against the panel's vertical syncs)
   while ESP32P4_Display.Streaming loop
      declare
         M : ESP32P4_Display.Measure_T;
      begin
         ESP32P4_Display.Measure (10_000, M);
         Put ("picture: in 10 s");
         Put (Natural'Image (M.Frames));
         Put (" frames read,");
         Put (Natural'Image (M.Stood));
         Put (" stood (");
         Put (Natural'Image (M.Longest));
         Put (" in a row),");
         Put (Natural'Image (M.Vsyncs));
         Put (" vsyncs,");
         Put (Natural'Image (M.Underruns));
         Put_Line (" underruns");
      end;
   end loop;
   Idle;
end ESP32P4_Picture_Main;
