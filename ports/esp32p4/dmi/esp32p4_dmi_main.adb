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
with ESP32P4_DMI_Outbox;
with ESP32P4_Stack_Guard;
with ESP32P4_Test_Variant;
with DMI_Light_Choice;
with DMI_Light_Pictures;
with Mem_C;
pragma Unreferenced (Mem_C);  --  memcpy and memset, ahead of the runtime's
with DMI_Sounds;
with Display.Screen;
with ESP32P4_Board;   use ESP32P4_Board;
with ESP32P4_Start;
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

   Last   : Stream_Element_Offset;
   Sound  : DMI_Sounds.Sound_T;
   I0, I1, I2, I3, C2, C3 : Unsigned_32;
begin
   ESP32P4_Stack_Guard.Arm;
   --  the boot's watchdogs stopped, the supply switched, the cores' clock
   ESP32P4_Start.Start;
   ESP32P4_Start.Put_Report;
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
   DMI_Core.Take_Outbox (ESP32P4_DMI_Outbox.Buffer, Last,
                         With_Sounds => False);
   I2 := Instructions;
   C2 := Cycles;
   DMI_Core.Render;
   I3 := Instructions;
   C3 := Cycles;

   --  the lines in pieces: no frame of dynamic size in the main
   Put ("etcs-dmi esp32p4: tick ");
   Put (Image (Unsigned_64 (I1 - I0)));
   Put (" instructions, render ");
   Put (Image (Unsigned_64 (I3 - I2)));
   Put (" instructions, ");
   Put (Image (Unsigned_64 (C3 - C2)));
   Put_Line (" cycles");
   Put ("etcs-dmi esp32p4: frame sha256 ");
   Put_Line (ESP32P4_SHA256.Digest (Display.Screen.Frame_Address,
                                    Display.Screen.Frame_Size));
   --  the restart's tests (ESP32P4_TEST=guard, raise; never in the
   --  shipped program): the guard found overwritten by the check below,
   --  or an exception without a handler (the runtime's last chance
   --  handler); either restarts the chip
   if ESP32P4_Test_Variant.Overwrite_Guard then
      Put_Line ("etcs-dmi esp32p4: test: the stack's guard overwritten");
      ESP32P4_Stack_Guard.Overwrite_For_Test;
   end if;
   if ESP32P4_Test_Variant.Raise_Exception then
      Put_Line ("etcs-dmi esp32p4: test: an exception raised");
      raise Program_Error;
   end if;
   ESP32P4_Stack_Guard.Check;
   Put_Line ("etcs-dmi esp32p4: the stack's guard intact");
   Put_Line ("etcs-dmi esp32p4: done");
   Idle;
end ESP32P4_DMI_Main;
