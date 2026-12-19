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

--  The dsi program's test variant osr80 (ESP32P4_TEST=osr80, never a
--  shipped program): the panel's pixel clock at 80 MHz, the clocks and
--  the PSRAM as the box has them, the VDMA's settings one change at a
--  time (ESP32P4_VDMA_Plan.Phases_80), each with the AXI monitor's
--  second. Its twins: switch80 (the supply switched, the memory clock at
--  160 MHz), switch400 (the core at 400 MHz, the memory at 200), ram200
--  and ram200s (the PSRAM asked 200 MHz, without and with the switch).
--  Only the dsi project has this directory.

with ESP32P4_VDMA_Plan; use ESP32P4_VDMA_Plan;

--  Not pure: its steps name the settings' constants
package ESP32P4_DSI_Test is

   Bars : constant Boolean := False;
   Axi  : constant Boolean := True;

   Pixel_KHz : constant := 80_000;

   Switch     : constant Boolean := False;
   Rate_MHz   : constant := 0;
   Mem_MHz    : constant := 0;
   Own_Clocks : constant Boolean := False;
   PSRAM_200  : constant Boolean := False;

   Steps  : constant Boolean := True;
   Start_Settings : constant Settings_T := Self_Settings;
   Phases : constant Phases_T := Phases_80;

end ESP32P4_DSI_Test;
