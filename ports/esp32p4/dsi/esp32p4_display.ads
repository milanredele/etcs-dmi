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

--  The kit's panel for a program of the board, in the order a program
--  calls it: Prepare (the PSRAM's supply and controller, the panel's
--  power over I2C, the D-PHY's supply), Start_Panel (the DSI's clocks,
--  the bridge, the host and the D-PHY of ESP32P4_DSI, the ILI9881C's sequence of ILI9881C_Init with
--  its delays), Draw (the panel's frame in the PSRAM written from a DMI
--  frame, every line by ESP32P4_Panel.Panel_Line with the default
--  placement; the PSRAM's MMU entries written at the first call; the DMI
--  frame kept after the panel's frame), Start_Stream (the VDMA on that
--  frame, the video on), then Serve in the program's loop (the VDMA's
--  block given again after each frame) and Update after each Render (the
--  panel pixels of the DMI pixels that changed since the kept frame). The
--  state: the mapping's flag, the stream's, the kept DMI frame (PSRAM).

with Interfaces;
with ESP32P4_Cache_Plan;
with ESP32P4_DSI;
with ESP32P4_Panel;
with ESP32P4_VDMA_Plan;

package ESP32P4_Display is

   --  The panel's frame: 720 x 1280, three bytes a pixel, blue first
   Frame_Bytes : constant :=
     3 * ESP32P4_Panel.Panel_Width * ESP32P4_Panel.Panel_Height;

   --  What comes before the DSI, after ESP32P4_CPU_Clock.Start and
   --  ESP32P4_Clock.Start, each step a line on UART0: the PSRAM's supply
   --  (LDO VO2) and its controller (ESP32P4_PSRAM.Start; on the chip the
   --  device's identity and the echo checked), the panel's power over
   --  I2C when its microcontroller answers at 0x45
   --  (ESP32P4_Panel_Power.Start_Sequence with its waits), the D-PHY's
   --  supply (LDO VO3). Ready False, with its line, when the PSRAM or the
   --  D-PHY's supply did not come: then nothing of the DSI is started.
   --  The supplies are written only on the chip (ESP32P4_PSRAM_Target),
   --  each only with the words approved for this chip
   procedure Prepare (Ready : out Boolean);

   --  Whether the panel's microcontroller answered at Prepare
   function Panel_Found return Boolean;

   --  The backlight on at Percent (0: off) when the panel was found
   procedure Backlight (Percent : Natural);

   --  Whether the program runs on the chip (ESP32P4_PSRAM_Target)
   function On_Chip return Boolean;

   --  After the panel's sequence: the controller's identity read back
   --  over the DSI link (page 1 of the ILI9881C selected by 0xFF 0x98
   --  0x81 0x01, its registers 0x00, 0x01, 0x02 read by
   --  ESP32P4_DSI.DCS_Read: 0x98 0x81 0x5C for an ILI9881C, page 0
   --  selected again); Result the first failure
   type Identity_T is array (0 .. 2) of Interfaces.Unsigned_8;
   procedure Read_Identity (Id     : out Identity_T;
                            Result : out ESP32P4_DSI.Status_T);

   --  The DSI's clocks, the bridge, the host and the D-PHY brought up
   procedure Start_Panel (Result : out ESP32P4_DSI.Status_T);

   --  The panel's sequence sent with its delays; Commands and Bytes count
   --  what was sent, Result the first failure or OK
   procedure Send_Sequence (Result   : out ESP32P4_DSI.Status_T;
                            Commands : out Natural;
                            Bytes    : out Natural);

   --  The panel's frame drawn from the DMI's frame Frame, and Frame kept
   --  (in the PSRAM after the panel's frame) for Update; Outcome the
   --  write-back's from the core's caches (ESP32P4_Cache.Frame_Written:
   --  anything but Written leaves the glass's picture unknown)
   procedure Draw (Frame   : ESP32P4_Panel.Frame_T;
                   Outcome : out ESP32P4_Cache_Plan.Outcome_T);

   --  After a Draw: only the panel pixels of the DMI pixels that changed
   --  since the frame kept (ESP32P4_Panel.Refresh), which Frame then
   --  replaces; Changed counts those DMI pixels, Outcome as Draw's
   --  (Written when nothing changed)
   procedure Update (Frame   : ESP32P4_Panel.Frame_T;
                     Changed : out Natural;
                     Outcome : out ESP32P4_Cache_Plan.Outcome_T);

   --  The VDMA started on the panel's frame and the video on; Started
   --  False when the channel refused the block
   procedure Start_Stream (Started : out Boolean);

   --  The stream stopped and started again with the VDMA's settings S
   --  (a test's step; the bridge and the video run on)
   procedure Restart_Stream (S       : ESP32P4_VDMA_Plan.Settings_T;
                             Started : out Boolean);

   --  One poll of the stream, returning at once: the VDMA's done status
   --  cleared when it is raised (the channel stalls for it with the
   --  settings' Repeat By_Core; ESP32P4_VDMA_Plan), the stream's figure
   --  sampled when 5 ms passed since its last sample (the channel's source
   --  address, ESP32P4_VDMA_Plan.Figure_T) and the bridge's interrupts
   --  counted
   procedure Serve;

   --  Whether the stream runs: the VDMA's channel enabled and its source
   --  address moved in one of the last 20 samples (Serve, Measure; 100 ms
   --  when sampled every 5 ms), False when the channel stands with CH1_EN
   --  set; under the emulator, which does not move the address, the
   --  channel enabled
   function Streaming return Boolean;

   --  The channel's source address at the last sample
   function Source_Address return Interfaces.Unsigned_32;

   --  The stream's counts: Frames, the samples that found the channel's
   --  source address fallen (a frame read and the next begun; with samples
   --  5 ms apart every frame when the caller polls often enough), Stood,
   --  the samples that found it where it was (the channel standing),
   --  Longest, the most of them in a row, the bridge's raw interrupts by
   --  bit (Register 44.36: 0 underrun, 1 vsync), its FIFO status
   --  (RAW_BUF_DEPTH, Register 44.31)
   type Measure_T is record
      Frames, Stood, Longest, Underruns, Vsyncs : Natural := 0;
      FIFO_Status : Interfaces.Unsigned_32 := 0;
   end record;

   --  The stream polled for Ms milliseconds of the box's clock, counted as
   --  Measure_T (the bridge's interrupts cleared after each count), the
   --  bridge's FIFO status read last; Serve_VDMA False leaves the VDMA's
   --  done status alone (with By_Core the channel then stands)
   procedure Measure (Ms : Natural; M : out Measure_T;
                      Serve_VDMA : Boolean := True);

   --  What Serve has counted since the stream's start, as Measure_T (a
   --  poll counts one underrun and one vsync at most, and a caller that
   --  serves less often than a frame's time counts fewer of each than
   --  came); the bridge's FIFO status read now
   function Served_Counts return Measure_T;

   --  The panel's pixel clock for the next Start_Panel, in place of
   --  ESP32P4_DSI_Timing.Kit_Panel's (a divisor of 240 MHz: the display
   --  program's test variant axi80); 0 keeps Kit_Panel's
   procedure Use_Pixel_KHz (KHz : Natural);

   --  How the panel's pixels take their colours from the next Draw on, in
   --  place of the default placement's (the picture program's test variant
   --  area); called before Draw: Update draws over what Draw drew
   procedure Use_Filter (Filter : ESP32P4_Panel.Filter_T);

end ESP32P4_Display;
