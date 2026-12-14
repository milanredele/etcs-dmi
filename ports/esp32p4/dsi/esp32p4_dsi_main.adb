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
--  each outcome on UART0. Under the emulator, a co-simulated panel
--  (ports/esp32p4/tools/dsi_panel.py) receives the commands as the host
--  sent them, compared by ports/esp32p4/run.sh dsi with the sequence.
--  Then the test picture (ESP32P4_DSI_Picture) drawn into the panel's
--  frame in the PSRAM, the VDMA started on it and the video on: the
--  co-simulated panel receives the frame's rows.

with Interfaces;          use Interfaces;
with ESP32P4_Board;       use ESP32P4_Board;
with ESP32P4_Clock;
with ESP32P4_DSI;         use ESP32P4_DSI;
with ESP32P4_DSI_Timing;  use ESP32P4_DSI_Timing;
with ESP32P4_DSI_Picture;
with ESP32P4_VDMA;
with ILI9881C_Init;       use ILI9881C_Init;
with Mem_C;
pragma Unreferenced (Mem_C);

procedure ESP32P4_DSI_Main is

   --  PLL_F240M_CLK / 3: the panel's 80 MHz DPI clock
   DPI_Divider : constant := 240_000 / 80_000;
   XTAL_KHz    : constant := 40_000;

   Result   : Status_T := OK;
   Commands : Natural := 0;
   Bytes    : Natural := 0;
   Started  : Boolean := False;
   I        : Positive := Sequence'First;

   procedure Wait_Ms (Ms : Natural) is
      Until_Ms : constant Unsigned_64 :=
        ESP32P4_Clock.Milliseconds + Unsigned_64 (Ms);
   begin
      while ESP32P4_Clock.Milliseconds < Until_Ms loop
         null;
      end loop;
   end Wait_Ms;

begin
   Stop_Boot_Watchdogs;
   ESP32P4_Clock.Start;
   Put_Line ("etcs-dmi esp32p4 dsi: start, host version "
             & Hex (Host_Version));
   Start_Clocks (DPI_Divider);
   Setup_Bridge (Kit_Panel);
   Start_Host (Kit_Panel, Kit_Lanes, Kit_Lane_Mbps, XTAL_KHz, Result);
   Put_Line ("dsi: host " & Status_T'Image (Result) & ", phy status "
             & Hex (PHY_Status));
   while Result = OK and then I + 1 <= Sequence'Last loop
      declare
         Command : constant Unsigned_8 := Sequence (I);
         Count   : constant Natural := Natural (Sequence (I + 1));
         Last    : constant Natural := I + 1 + Count;
         P       : Packet_T;
      begin
         exit when Last + 1 > Sequence'Last;
         P := DCS_Write (Command, Bytes_T (Sequence (I + 2 .. Last)));
         Send (P, Result);
         if Result = OK then
            Commands := Commands + 1;
            Bytes := Bytes + 1 + Count;
            Wait_Ms (Natural (Sequence (Last + 1)));
         end if;
         I := Last + 2;
      end;
   end loop;
   Put_Line ("dsi: commands sent" & Natural'Image (Commands) & ", bytes"
             & Natural'Image (Bytes) & ", " & Status_T'Image (Result));
   if Result = OK then
      --  the frame in the PSRAM, the VDMA on it, the video on
      ESP32P4_VDMA.Map_PSRAM (ESP32P4_DSI_Picture.Frame_Bytes);
      ESP32P4_DSI_Picture.Fill;
      ESP32P4_VDMA.Start_Frame
        (ESP32P4_VDMA.PSRAM_Base, ESP32P4_DSI_Picture.Frame_Bytes, Started);
      Start_Video;
      Put_Line ("dsi: video " & (if Started then "started" else "refused")
                & ", vdma status " & Hex (ESP32P4_VDMA.Channel_Status));
   end if;
   Put_Line ("dsi: done");
   --  the channel stops after each frame's block (7.5.4.1): given again
   while Started loop
      if ESP32P4_VDMA.Block_Done then
         ESP32P4_VDMA.Start_Frame
           (ESP32P4_VDMA.PSRAM_Base, ESP32P4_DSI_Picture.Frame_Bytes,
            Started);
      end if;
   end loop;
   Idle;
end ESP32P4_DSI_Main;
