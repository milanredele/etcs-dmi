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

--  The picture program's pixel clock: 0, ESP32P4_DSI_Timing.Kit_Panel's
--  (ESP32P4_Display.Use_Pixel_KHz); the project's choice for every
--  variant but pix80 (../80)

package ESP32P4_Picture_Pixel is

   pragma Pure;

   KHz : constant := 0;

end ESP32P4_Picture_Pixel;
