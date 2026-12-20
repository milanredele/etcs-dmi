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

with ESP32P4_Board;
with ESP32P4_Cache_Plan;
with ESP32P4_Display;
with ESP32P4_DSI_Timing;
with ESP32P4_Panel;      use ESP32P4_Panel;

package body ESP32P4_DSI_Picture is

   DMI_Frame : Frame_T;

   procedure Fill is
      use type ESP32P4_Cache_Plan.Outcome_T;
      Outcome : ESP32P4_Cache_Plan.Outcome_T;
   begin
      for Y in DMI_Y loop
         for X in DMI_X loop
            DMI_Frame (Y * DMI_Width + X) :=
              ESP32P4_DSI_Timing.Pattern_Index (X, Y);
         end loop;
      end loop;
      ESP32P4_Display.Draw (DMI_Frame, Outcome);
      if Outcome /= ESP32P4_Cache_Plan.Written then
         ESP32P4_Board.Put_Line
           ("dsi: the frame's write-back did not end: "
            & ESP32P4_Cache_Plan.Outcome_T'Image (Outcome));
      end if;
   end Fill;

end ESP32P4_DSI_Picture;
