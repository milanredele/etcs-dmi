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

--  The dsi program's test variant switch400 (never a shipped program):
--  as osr80, with the supply switched to the DCDC first, the core at 400
--  MHz and the memory clock at 200 (ESP32P4_CPU_Clock: system 200, APB
--  100). Only the dsi project has this directory.

with ESP32P4_VDMA_Plan; use ESP32P4_VDMA_Plan;

--  Not pure: its steps name the settings' constants
package ESP32P4_DSI_Test is

   Bars : constant Boolean := False;
   Axi  : constant Boolean := True;

   Pixel_KHz : constant := 80_000;

   Switch     : constant Boolean := True;
   Rate_MHz   : constant := 400;
   Mem_MHz    : constant := 200;
   Own_Clocks : constant Boolean := True;
   PSRAM_200  : constant Boolean := False;

   Steps  : constant Boolean := True;
   Start_Settings : constant Settings_T := Self_Settings;
   Phases : constant Phases_T := Phases_80;

end ESP32P4_DSI_Test;
