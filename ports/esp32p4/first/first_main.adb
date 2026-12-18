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

--  The first program for the DMI's board (Waveshare's ESP32-P4 kit): the
--  ROM loads it from flash offset 0x2000 into L2MEM as if it were the
--  second stage bootloader (ports/esp32p4/tools/esp_image.py packs it);
--  it stops the boot's watchdogs and writes a line on UART0, which the
--  kit's USB to UART port shows on the PC at 115200 bit/s, the second line
--  only if the elaboration of First_Text ran, a third from the panel's
--  mapping (ports/esp32p4/panel, built here for the bare core). Then it
--  waits for ever.

with ESP32P4_Board;
with ESP32P4_CPU_Clock;
with ESP32P4_Panel;      use ESP32P4_Panel;
with First_Text;
with Mem_C;
pragma Unreferenced (Mem_C);  --  memcpy and memset, ahead of the runtime's

procedure First_Main is
   P      : constant Placement_T := Default_Placement;
   Corner : constant Panel_Point_T := To_Panel (P, 0, 0);
   Back   : constant Point_T := To_DMI (P, Corner.X, Corner.Y);
begin
   ESP32P4_Board.Stop_Boot_Watchdogs;
   ESP32P4_CPU_Clock.Start;
   ESP32P4_Board.Put_Line ("etcs-dmi esp32p4: a line from Ada");
   ESP32P4_Board.Put_Line (ESP32P4_CPU_Clock.Report);
   if First_Text.Elaborated then
      ESP32P4_Board.Put_Line (First_Text.Greeting);
   else
      ESP32P4_Board.Put_Line ("etcs-dmi esp32p4: no elaboration");
   end if;
   if Back.Inside and then Back.X = 0 and then Back.Y = 0 then
      ESP32P4_Board.Put_Line ("etcs-dmi esp32p4: the panel's mapping holds");
   else
      ESP32P4_Board.Put_Line ("etcs-dmi esp32p4: the panel's mapping fails");
   end if;
   ESP32P4_Board.Idle;
end First_Main;
