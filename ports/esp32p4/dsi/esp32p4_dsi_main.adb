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

with ESP32P4_Board;       use ESP32P4_Board;
with ESP32P4_Clock;
with ESP32P4_CPU_Clock;
with ESP32P4_Display;
with ESP32P4_DSI;         use ESP32P4_DSI;
with ESP32P4_DSI_Picture;
with ESP32P4_VDMA;
with Mem_C;
pragma Unreferenced (Mem_C);

procedure ESP32P4_DSI_Main is
   Result   : Status_T := OK;
   Commands : Natural := 0;
   Bytes    : Natural := 0;
   Started  : Boolean := False;
begin
   Stop_Boot_Watchdogs;
   ESP32P4_CPU_Clock.Start;
   Put_Line (ESP32P4_CPU_Clock.Report);
   ESP32P4_Clock.Start;
   Put_Line ("etcs-dmi esp32p4 dsi: start, host version "
             & Hex (Host_Version));
   ESP32P4_Display.Start_Panel (Result);
   Put_Line ("dsi: host " & Status_T'Image (Result) & ", phy status "
             & Hex (PHY_Status));
   if Result = OK then
      ESP32P4_Display.Send_Sequence (Result, Commands, Bytes);
   end if;
   Put_Line ("dsi: commands sent" & Natural'Image (Commands) & ", bytes"
             & Natural'Image (Bytes) & ", " & Status_T'Image (Result));
   if Result = OK then
      ESP32P4_DSI_Picture.Fill;
      ESP32P4_Display.Start_Stream (Started);
      Put_Line ("dsi: video " & (if Started then "started" else "refused")
                & ", vdma status " & Hex (ESP32P4_VDMA.Channel_Status));
   end if;
   Put_Line ("dsi: done");
   while ESP32P4_Display.Streaming loop
      ESP32P4_Display.Serve;
   end loop;
   Idle;
end ESP32P4_DSI_Main;
