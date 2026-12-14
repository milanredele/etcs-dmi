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

with System.Storage_Elements; use System.Storage_Elements;
with ESP32P4_DSI_Timing;
with ESP32P4_VDMA;
with ESP32P4_Panel;      use ESP32P4_Panel;

package body ESP32P4_DSI_Picture is

   DMI_Frame : Frame_T;

   procedure Fill is
   begin
      for Y in DMI_Y loop
         for X in DMI_X loop
            DMI_Frame (Y * DMI_Width + X) :=
              ESP32P4_DSI_Timing.Pattern_Index (X, Y);
         end loop;
      end loop;
      for Y in Panel_Y loop
         declare
            Line : Line_T
              with Import, Volatile,
                   Address => To_Address (Integer_Address
                     (ESP32P4_VDMA.PSRAM_Base + Y * Line_T'Length));
            Made : Line_T;
         begin
            Panel_Line (Default_Placement, DMI_Frame, Y, Made);
            Line := Made;
         end;
      end loop;
   end Fill;

end ESP32P4_DSI_Picture;
