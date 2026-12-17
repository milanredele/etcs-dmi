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

--  The DMI's reference picture on the kit's panel: the DMI renders
--  planning_fs as ports/esp32p4/dmi's program does (Initialise, the
--  picture's messages of DMI_Light_Pictures, one Tick, one Render; its
--  code from flash), the DMI frame's SHA-256 on UART0; then the panel
--  brought up (ESP32P4_Display: the DSI host, the D-PHY, the ILI9881C's
--  sequence), the DMI's frame drawn into the panel's frame in the PSRAM
--  (ESP32P4_Display.Draw, every line by ESP32P4_Panel.Panel_Line) and
--  streamed through the VDMA. The instructions (minstret) of the Render
--  and of the panel frame's refill are printed. Under the emulator,
--  ports/esp32p4/run.sh picture compares the DMI's digest with the golden
--  and the frame the co-simulated panel received with the host's picture
--  of the golden frame.

with Ada.Streams;     use Ada.Streams;
with DMI_Core;
with DMI_Light_Choice;
with DMI_Light_Pictures;
with DMI_Sounds;
with Display.Screen;
with ESP32P4_Board;   use ESP32P4_Board;
with ESP32P4_Clock;
with ESP32P4_Display;
with ESP32P4_DSI;     use ESP32P4_DSI;
with ESP32P4_Panel;
with ESP32P4_DMI_Outbox;
with ESP32P4_SHA256;
with ESP32P4_Stack_Guard;
with ESP32P4_VDMA;
with General_Parameters;
with Interfaces;      use Interfaces;
with Mem_C;
pragma Unreferenced (Mem_C);  --  the memory routines, ahead of the runtime's
with System.Machine_Code;

procedure ESP32P4_Picture_Main is

   function Instructions return Unsigned_32 is
      V : Unsigned_32;
   begin
      System.Machine_Code.Asm
        ("csrr %0, minstret", Outputs => Unsigned_32'Asm_Output ("=r", V),
         Volatile => True);
      return V;
   end Instructions;

   --  the DMI's own frame, as ESP32P4_Panel reads it
   DMI_Frame : ESP32P4_Panel.Frame_T
     with Import, Address => Display.Screen.Frame_Address;

   Last     : Stream_Element_Offset;
   Sound    : DMI_Sounds.Sound_T;
   Result   : Status_T := OK;
   Commands : Natural := 0;
   Bytes    : Natural := 0;
   Started  : Boolean := False;
   I0, I1, I2, I3 : Unsigned_32;
begin
   ESP32P4_Stack_Guard.Arm;
   Stop_Boot_Watchdogs;
   ESP32P4_Clock.Start;
   Put_Line ("etcs-dmi esp32p4 picture: start");
   DMI_Core.Initialise;
   General_Parameters.EVC_Link_Timeout_Ms := 0;
   DMI_Light_Pictures.Prepare (DMI_Light_Choice.Picture);
   while DMI_Sounds.Pop (Sound) loop
      null;
   end loop;
   DMI_Core.Tick (50);
   DMI_Core.Take_Outbox (ESP32P4_DMI_Outbox.Buffer, Last,
                         With_Sounds => False);
   I0 := Instructions;
   DMI_Core.Render;
   I1 := Instructions;
   --  the lines in pieces: no frame of dynamic size in the main
   Put ("picture: render ");
   Put (Image (Unsigned_64 (I1 - I0)));
   Put_Line (" instructions");
   Put ("picture: frame sha256 ");
   Put_Line (ESP32P4_SHA256.Digest (Display.Screen.Frame_Address,
                                    Display.Screen.Frame_Size));

   ESP32P4_Display.Start_Panel (Result);
   Put ("dsi: host ");
   Put (Status_T'Image (Result));
   Put (", phy status ");
   Put_Line (Hex (PHY_Status));
   if Result = OK then
      ESP32P4_Display.Send_Sequence (Result, Commands, Bytes);
   end if;
   Put ("dsi: commands sent");
   Put (Natural'Image (Commands));
   Put (", bytes");
   Put (Natural'Image (Bytes));
   Put (", ");
   Put_Line (Status_T'Image (Result));
   if Result = OK then
      I2 := Instructions;
      ESP32P4_Display.Draw (DMI_Frame);
      I3 := Instructions;
      Put ("picture: panel frame drawn, ");
      Put (Image (Unsigned_64 (I3 - I2)));
      Put_Line (" instructions");
      ESP32P4_Display.Start_Stream (Started);
      Put ("dsi: video ");
      Put (if Started then "started" else "refused");
      Put (", vdma status ");
      Put_Line (Hex (ESP32P4_VDMA.Channel_Status));
   end if;
   ESP32P4_Stack_Guard.Check;
   Put_Line ("picture: the stack's guard intact");
   Put_Line ("picture: done");
   while ESP32P4_Display.Streaming loop
      ESP32P4_Display.Serve;
   end loop;
   Idle;
end ESP32P4_Picture_Main;
