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

--  The dsi program's test variant repeat (ESP32P4_TEST=repeat, never a
--  shipped program): at the kit's pixel clock, the frame's repeat By_Core
--  and No_Signal (ESP32P4_VDMA_Plan.Repeat_T), each ten seconds served by
--  the core and ten seconds left alone, with the AXI monitor's second on
--  the VDMA's reads at the start of each, so that a channel that stalls
--  without the core shows itself by reads that stop. Only the dsi
--  project has this directory.

with ESP32P4_VDMA_Plan; use ESP32P4_VDMA_Plan;

--  Not pure: its steps name the settings' constants
package ESP32P4_DSI_Test is

   Bars : constant Boolean := False;

   --  The AXI performance monitor's pass on the VDMA's master per step
   Axi : constant Boolean := True;

   --  The panel's pixel clock in kHz, 0 for ESP32P4_DSI_Timing.Kit_Panel's
   Pixel_KHz : constant := 0;

   --  The supply switched to the DCDC first (ESP32P4_Supply_Chip.Switch),
   --  and the core's and memory's clocks (0: ESP32P4_CPU_Clock's)
   Switch   : constant Boolean := False;
   Rate_MHz : constant := 0;
   Mem_MHz  : constant := 0;
   Own_Clocks : constant Boolean := False;
   --  the PSRAM's bus asked 200 MHz (not the rate built in)
   PSRAM_200  : constant Boolean := False;

   Signal : constant Settings_T := (Repeat => No_Signal, others => <>);

   Steps  : constant Boolean := True;
   Start_Settings : constant Settings_T := Core_Settings;
   Phases : constant Phases_T :=
     ((Core_Settings, True, 10), (Core_Settings, False, 10),
      (Signal, True, 10), (Signal, False, 10));

end ESP32P4_DSI_Test;
