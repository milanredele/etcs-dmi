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

--  The PSRAM's bus of the dsi program's control pix100: held at 100 MHz,
--  the rate the board's scenario had before the 200 MHz were built in
--  (the MPLL's 400 MHz by 4, the DLL, the read timing scanned, the
--  device's latencies of 80 MHz and below), the stream known to starve
--  there at a pixel clock of 80 MHz with the memory clock at 80

with ESP32P4_PSRAM_Tuning; use ESP32P4_PSRAM_Tuning;

package ESP32P4_DSI_Bus is

   pragma Pure;

   Override : constant Boolean := True;
   Rate     : constant Rate_T :=
     (Source => 1, Core_Div => 1, Bus_Div => 4, DLL => True, Tuned => True,
      Extra => 0, Fast => False);

end ESP32P4_DSI_Bus;
