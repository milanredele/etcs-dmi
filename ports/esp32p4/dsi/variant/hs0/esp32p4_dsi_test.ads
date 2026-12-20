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

--  The dsi program's test variant hs0 (never a shipped program): the
--  channel's CFG1 bit 3 (DesignWare's HS_SEL_SRC, drawn reserved by the
--  manual) left 0, in the pair of selfrun and repeat: 10 s repeating by
--  itself unserved (the stream runs), then 10 s By_Core unserved (the
--  stream stands after its frame). Only the dsi project has this
--  directory.

with ESP32P4_VDMA_Plan; use ESP32P4_VDMA_Plan;

--  Not pure: its steps name the settings' constants
package ESP32P4_DSI_Test is

   Bars : constant Boolean := False;
   Axi  : constant Boolean := False;

   Pixel_KHz : constant := 0;

   Switch     : constant Boolean := False;
   Rate_MHz   : constant := 0;
   Mem_MHz    : constant := 0;
   Own_Clocks : constant Boolean := False;
   PSRAM_200  : constant Boolean := False;

   Self_0 : constant Settings_T :=
     (Repeat => No_Status, HS_Sel_Src => False, others => <>);
   Core_0 : constant Settings_T :=
     (Repeat => By_Core, HS_Sel_Src => False, others => <>);

   Steps  : constant Boolean := True;
   Start_Settings : constant Settings_T := Self_0;
   Phases : constant Phases_T :=
     ((Self_0, False, 10), (Core_0, False, 10));

end ESP32P4_DSI_Test;
