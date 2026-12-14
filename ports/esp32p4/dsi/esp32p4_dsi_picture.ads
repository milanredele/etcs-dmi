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

--  The display program's DMI frame (640 x 480 colour indices, in .bss in
--  L2MEM) and the panel's frame (720 x 1280 x 3 bytes in the PSRAM at
--  0x4800_0000, ESP32P4_VDMA.Map_PSRAM), each line written by
--  ESP32P4_Panel.Panel_Line with the default placement (3:2, turned
--  clockwise): Fill draws ESP32P4_DSI_Timing.Pattern_Index into the DMI
--  frame and the whole panel's frame from it.

with ESP32P4_Panel;

package ESP32P4_DSI_Picture is

   Frame_Bytes : constant :=
     3 * ESP32P4_Panel.Panel_Width * ESP32P4_Panel.Panel_Height;

   procedure Fill;

end ESP32P4_DSI_Picture;
