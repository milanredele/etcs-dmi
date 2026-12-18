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

package ESP32P4_DSI_Test is

   pragma Pure;

   Bars : constant Boolean := True;

end ESP32P4_DSI_Test;
