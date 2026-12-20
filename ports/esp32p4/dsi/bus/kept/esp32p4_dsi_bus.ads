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

--  The PSRAM's bus of the dsi program: the scenario's rate kept
--  (ESP32P4_PSRAM_Target.Rate, behind its guard); the project's choice for
--  every test variant but the control pix100 (../100)

with ESP32P4_PSRAM_Tuning; use ESP32P4_PSRAM_Tuning;

package ESP32P4_DSI_Bus is

   pragma Pure;

   Override : constant Boolean := False;
   Rate     : constant Rate_T := (others => <>);

end ESP32P4_DSI_Bus;
