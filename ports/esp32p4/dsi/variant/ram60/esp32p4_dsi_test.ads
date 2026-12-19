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

--  The dsi program's test variant ram60 (never a shipped program): the
--  kit's pixel clock, the PSRAM's bus asked 200 MHz, the frame repeated
--  by the channel alone and left alone for a minute (its twin ram60s
--  with the supply switched and the memory clock at 160 MHz). Only the
--  dsi project has this directory.

with ESP32P4_VDMA_Plan; use ESP32P4_VDMA_Plan;

--  Not pure: its steps name the settings' constants
package ESP32P4_DSI_Test is

   Bars : constant Boolean := False;
   Axi  : constant Boolean := True;

   Pixel_KHz : constant := 0;

   Switch     : constant Boolean := False;
   Rate_MHz   : constant := 0;
   Mem_MHz    : constant := 0;
   Own_Clocks : constant Boolean := False;
   PSRAM_200  : constant Boolean := True;

   Steps  : constant Boolean := True;
   Start_Settings : constant Settings_T := Self_Settings;
   Phases : constant Phases_T := (1 => (Self_Settings, False, 60));

end ESP32P4_DSI_Test;
