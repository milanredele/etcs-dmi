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

--  The display's first program on the ESP32-P4 kit: the boot's watchdogs
--  stopped, the DSI's clocks, the bridge set for the kit's panel, the
--  host and the D-PHY brought up (ESP32P4_DSI), the ILI9881C's
--  initialisation sent as DCS writes with their delays (ILI9881C_Init),
--  each outcome on UART0 (ESP32P4_Display). Under the emulator, a
--  co-simulated panel (ports/esp32p4/tools/dsi_panel.py) receives the
--  commands as the host sent them, compared by ports/esp32p4/run.sh dsi
--  with the sequence. Then the test picture (ESP32P4_DSI_Picture, every
--  colour in bands) drawn into the panel's frame in the PSRAM, the VDMA
--  started on it and the video on: the co-simulated panel receives the
--  frame's rows.

with Interfaces;
with ESP32P4_AXI_Monitor;
with ESP32P4_Board;       use ESP32P4_Board;
with ESP32P4_Clock;
with ESP32P4_CPU_Clock;
with ESP32P4_Display;
with ESP32P4_DSI;         use ESP32P4_DSI;
with ESP32P4_DSI_Picture;
with ESP32P4_DSI_Test;
with ESP32P4_VDMA;
with Mem_C;
pragma Unreferenced (Mem_C);

procedure ESP32P4_DSI_Main is
   Result   : Status_T := OK;
   Commands : Natural := 0;
   Bytes    : Natural := 0;
   Started  : Boolean := False;
   Ready    : Boolean;
   M        : ESP32P4_Display.Measure_T;
   Sum      : ESP32P4_Display.Measure_T;
   Seconds  : Natural := 0;

   function Hex2 (B : Interfaces.Unsigned_8) return String is
     (Hex (Interfaces.Unsigned_32 (B)) (9 .. 10));
begin
   Stop_Boot_Watchdogs;
   ESP32P4_CPU_Clock.Start;
   Put_Line (ESP32P4_CPU_Clock.Report);
   ESP32P4_Clock.Start;
   ESP32P4_Display.Prepare (Ready);
   if not Ready then
      Put_Line ("dsi: done");
      Idle;
   end if;
   --  the host's registers only after its bus clock (Start_Panel's
   --  first step): a read before it hangs the chip
   ESP32P4_Display.Use_Pixel_KHz (ESP32P4_DSI_Test.Pixel_KHz);
   Put_Line ("etcs-dmi esp32p4 dsi: start");
   ESP32P4_Display.Start_Panel (Result);
   Put_Line ("dsi: host " & Status_T'Image (Result) & ", phy status "
             & Hex (PHY_Status) & ", host version " & Hex (Host_Version));
   Put_Line ("dsi: clocks peri ctrl02 " & Hex (Peek (Peri_Clk_Ctrl02))
             & " ctrl03 " & Hex (Peek (Peri_Clk_Ctrl03)) & ", bridge version "
             & Hex (Peek (Bridge_Version)));
   if Result /= OK then
      Put_Line ("dsi: test codes read back 0x44 " & Hex2 (Read_Code (16#44#))
                & " 0x17 " & Hex2 (Read_Code (16#17#)) & " 0x18 "
                & Hex2 (Read_Code (16#18#)) & " 0x19 "
                & Hex2 (Read_Code (16#19#)) & " 0x10 "
                & Hex2 (Read_Code (16#10#)) & " 0x11 "
                & Hex2 (Read_Code (16#11#)) & " 0x12 "
                & Hex2 (Read_Code (16#12#)));
   end if;
   if Result = OK then
      ESP32P4_Display.Send_Sequence (Result, Commands, Bytes);
   end if;
   Put_Line ("dsi: commands sent" & Natural'Image (Commands) & ", bytes"
             & Natural'Image (Bytes) & ", " & Status_T'Image (Result));
   Put_Line ("dsi: after the commands cmd pkt status "
             & Hex (Peek (Host_CMD_Pkt_Status)) & ", int st0 "
             & Hex (Peek (Host_Int_St0)) & " st1 " & Hex (Peek (Host_Int_St1)));
   --  the identity read back when the panel's microcontroller answered:
   --  on the chip without a panel (2026-12-18) the read is never
   --  answered, the host stays busy (GEN_RD_CMD_BUSY) and no video
   --  follows: the host's turn-around time-out is not set (B11480)
   if Result = OK and then ESP32P4_Display.Panel_Found then
      declare
         Id : ESP32P4_Display.Identity_T;
         R  : Status_T;
      begin
         ESP32P4_Display.Read_Identity (Id, R);
         Put_Line ("dsi: panel identity (page 1, 0x00 0x01 0x02): "
                   & Hex2 (Id (0)) & " " & Hex2 (Id (1)) & " "
                   & Hex2 (Id (2)) & ", " & Status_T'Image (R)
                   & ", cmd pkt status " & Hex (Peek (Host_CMD_Pkt_Status))
                   & ", int st0 " & Hex (Peek (Host_Int_St0)) & " st1 "
                   & Hex (Peek (Host_Int_St1)));
      end;
   end if;
   if Result = OK then
      ESP32P4_DSI_Picture.Fill;
      ESP32P4_Display.Start_Stream (Started);
      Put_Line ("dsi: video " & (if Started then "started" else "refused")
                & ", vdma status " & Hex (ESP32P4_VDMA.Channel_Status));
      if ESP32P4_DSI_Test.Bars then
         ESP32P4_DSI.Show_Pattern;
         Put_Line ("dsi: the host's colour bars in place of the frame (test "
                   & "variant bars), vid mode cfg " & Hex (Peek (Host_Vid_Mode_Cfg)));
      end if;
      ESP32P4_Display.Backlight (100);
   end if;
   if Started and then ESP32P4_DSI_Test.Axi then
      ESP32P4_AXI_Monitor.Start;
      for Master in 1 .. 2 loop
         ESP32P4_AXI_Monitor.Pass (ESP32P4_AXI_Monitor.Average, Master, 100);
         ESP32P4_AXI_Monitor.Pass (ESP32P4_AXI_Monitor.Average, Master, 1000);
         ESP32P4_AXI_Monitor.Pass (ESP32P4_AXI_Monitor.Instant, Master, 1000);
      end loop;
   end if;
   Put_Line ("dsi: done");
   --  every second of the stream counted and printed, and the sums of
   --  each minute
   while ESP32P4_Display.Streaming loop
      ESP32P4_Display.Measure (1000, M);
      Seconds := Seconds + 1;
      Sum.Frames := Sum.Frames + M.Frames;
      Sum.Vsyncs := Sum.Vsyncs + M.Vsyncs;
      Sum.Underruns := Sum.Underruns + M.Underruns;
      Put_Line ("dsi: in 1000 ms" & Natural'Image (M.Frames)
                & " frames read," & Natural'Image (M.Vsyncs) & " vsyncs,"
                & Natural'Image (M.Underruns) & " underruns; bridge fifo "
                & Hex (M.FIFO_Status) & ", vdma status "
                & Hex (ESP32P4_VDMA.Channel_Status) & ", vid pkt status "
                & Hex (Peek (Host_Vid_Pkt_Status)));
      if Seconds mod 60 = 0 then
         Put_Line ("dsi: in the minute to second" & Natural'Image (Seconds)
                   & Natural'Image (Sum.Frames) & " frames read,"
                   & Natural'Image (Sum.Vsyncs) & " vsyncs,"
                   & Natural'Image (Sum.Underruns) & " underruns");
         Sum := (others => <>);
      end if;
   end loop;
   if Started then
      Put_Line ("dsi: the stream stopped, vdma status "
                & Hex (ESP32P4_VDMA.Channel_Status) & ", chen "
                & Hex (ESP32P4_VDMA.Enables) & ", intstatus "
                & Hex (ESP32P4_VDMA.Interrupts));
   end if;
   Idle;
end ESP32P4_DSI_Main;
