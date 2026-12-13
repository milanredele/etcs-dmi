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

--  The DMI on the ESP32-P4 (the second stage of the board's first
--  program): its code executed in place from flash through the MMU
--  (ports/esp32p4/dmi/esp32p4_dmi_start.S maps it before the
--  elaboration), its variables and frame in L2MEM. As
--  ports/dmi/dmi_light_main.adb does on QEMU: Initialise, the messages
--  of the picture chosen by the build
--  (DMI_Light_Choice, ports/dmi/pictures/<name>), one Tick of the 50 ms
--  cycle and one Render; then the frame's SHA-256 and the counters of the
--  Tick and the Render on UART0, which ports/esp32p4/run.sh compares
--  with the golden. The counters are minstret and mcycle of the core.

with Ada.Streams;   use Ada.Streams;
with DMI_Core;
with DMI_Light_Choice;
with DMI_Light_Pictures;
with DMI_Memset;
pragma Unreferenced (DMI_Memset);  --  linked in place of the runtime's memset
with DMI_Sounds;
with Display.Screen;
with ESP32P4_Board;   use ESP32P4_Board;
with ESP32P4_SHA256;
with General_Parameters;
with Interfaces;      use Interfaces;
with System.Machine_Code;

procedure ESP32P4_DMI_Main is

   function Instructions return Unsigned_32 is
      V : Unsigned_32;
   begin
      System.Machine_Code.Asm
        ("csrr %0, minstret", Outputs => Unsigned_32'Asm_Output ("=r", V),
         Volatile => True);
      return V;
   end Instructions;

   function Cycles return Unsigned_32 is
      V : Unsigned_32;
   begin
      System.Machine_Code.Asm
        ("csrr %0, mcycle", Outputs => Unsigned_32'Asm_Output ("=r", V),
         Volatile => True);
      return V;
   end Cycles;

   Outbox : Stream_Element_Array (1 .. 4096);
   Last   : Stream_Element_Offset;
   Sound  : DMI_Sounds.Sound_T;
   I0, I1, I2, I3, C2, C3 : Unsigned_32;
begin
   Stop_Boot_Watchdogs;
   Put_Line ("etcs-dmi esp32p4: the DMI's code runs from flash");
   DMI_Core.Initialise;
   General_Parameters.EVC_Link_Timeout_Ms := 0;
   DMI_Light_Pictures.Prepare (DMI_Light_Choice.Picture);
   while DMI_Sounds.Pop (Sound) loop
      null;
   end loop;

   I0 := Instructions;
   DMI_Core.Tick (50);
   I1 := Instructions;
   DMI_Core.Take_Outbox (Outbox, Last, With_Sounds => False);
   I2 := Instructions;
   C2 := Cycles;
   DMI_Core.Render;
   I3 := Instructions;
   C3 := Cycles;

   Put_Line ("etcs-dmi esp32p4: tick " & Image (Unsigned_64 (I1 - I0))
             & " instructions, render " & Image (Unsigned_64 (I3 - I2))
             & " instructions, " & Image (Unsigned_64 (C3 - C2))
             & " cycles");
   Put_Line ("etcs-dmi esp32p4: frame sha256 "
             & ESP32P4_SHA256.Digest (Display.Screen.Frame_Address,
                                      Display.Screen.Frame_Size));
   Put_Line ("etcs-dmi esp32p4: done");
   Idle;
end ESP32P4_DMI_Main;
