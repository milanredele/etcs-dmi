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

--  The dsi program's test variant pix100 (never a shipped program), the
--  control of the pixel clock's figure: the shipped program at a pixel
--  clock of 80 MHz with the PSRAM's bus held at 100 MHz (the project
--  takes ../../bus/100) and the clocks at 320 / 80 MHz with the supply
--  switched (the box's rates until 2026-12-20; at the default 400 / 200
--  the stream is clean with the bus at 100 MHz too):
--  a stream known to starve, about every second frame. Only the dsi
--  project has this directory.

with ESP32P4_VDMA_Plan; use ESP32P4_VDMA_Plan;

package ESP32P4_DSI_Test is

   pragma Pure;

   Bars : constant Boolean := False;
   Axi  : constant Boolean := False;

   Pixel_KHz : constant := 80_000;

   Switch     : constant Boolean := True;
   Rate_MHz   : constant := 320;
   Mem_MHz    : constant := 80;
   Own_Clocks : constant Boolean := True;
   PSRAM_200  : constant Boolean := False;

   Steps  : constant Boolean := False;
   Start_Settings : constant Settings_T := (others => <>);
   Phases : constant Phases_T (1 .. 0) := (others => <>);

end ESP32P4_DSI_Test;
