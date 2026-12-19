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

--  The dsi program's test variant bars (ESP32P4_TEST=bars, never a
--  shipped program): the DSI host's colour bars in place of the frame
--  for the whole run (ESP32P4_DSI.Show_Pattern), the panel, its
--  commands and the timings shown without the bridge, the VDMA and the
--  PSRAM. Only the dsi project has this directory.

with ESP32P4_VDMA_Plan; use ESP32P4_VDMA_Plan;

package ESP32P4_DSI_Test is

   pragma Pure;

   Bars : constant Boolean := True;

   --  The AXI performance monitor's passes after the stream's start
   --  (ESP32P4_AXI_Monitor; variants axi and axi80)
   Axi : constant Boolean := False;

   --  The panel's pixel clock in kHz, 0 for ESP32P4_DSI_Timing.Kit_Panel's
   --  (axi80: 80 MHz, the maker's rate, PLL_F240M_CLK by 3)
   Pixel_KHz : constant := 0;

   --  The supply switched to the DCDC first (ESP32P4_Supply_Chip.Switch),
   --  and the core's and memory's clocks (0: ESP32P4_CPU_Clock's)
   Switch   : constant Boolean := False;
   Rate_MHz : constant := 0;
   Mem_MHz  : constant := 0;
   Own_Clocks : constant Boolean := False;
   --  the PSRAM's bus asked 200 MHz (not the rate built in)
   PSRAM_200  : constant Boolean := False;

   --  The stream's steps after its start (none: the default settings)
   Steps  : constant Boolean := False;
   Start_Settings : constant Settings_T := (others => <>);
   Phases : constant Phases_T (1 .. 0) := (others => <>);

end ESP32P4_DSI_Test;
