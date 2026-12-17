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
--  calls it: Start_Panel (the DSI's clocks, the bridge, the host and the
--  D-PHY of ESP32P4_DSI, the ILI9881C's sequence of ILI9881C_Init with
--  its delays), Draw (the panel's frame in the PSRAM written from a DMI
--  frame, every line by ESP32P4_Panel.Panel_Line with the default
--  placement; the PSRAM's MMU entries written at the first call; the DMI
--  frame kept after the panel's frame), Start_Stream (the VDMA on that
--  frame, the video on), then Serve in the program's loop (the VDMA's
--  block given again after each frame) and Update after each Render (the
--  panel pixels of the DMI pixels that changed since the kept frame). The
--  state: the mapping's flag, the stream's, the kept DMI frame (PSRAM).

with ESP32P4_DSI;
with ESP32P4_Panel;

package ESP32P4_Display is

   --  The panel's frame: 720 x 1280, three bytes a pixel, blue first
   Frame_Bytes : constant :=
     3 * ESP32P4_Panel.Panel_Width * ESP32P4_Panel.Panel_Height;

   --  The DSI's clocks, the bridge, the host and the D-PHY brought up
   procedure Start_Panel (Result : out ESP32P4_DSI.Status_T);

   --  The panel's sequence sent with its delays; Commands and Bytes count
   --  what was sent, Result the first failure or OK
   procedure Send_Sequence (Result   : out ESP32P4_DSI.Status_T;
                            Commands : out Natural;
                            Bytes    : out Natural);

   --  The panel's frame drawn from the DMI's frame Frame, and Frame kept
   --  (in the PSRAM after the panel's frame) for Update
   procedure Draw (Frame : ESP32P4_Panel.Frame_T);

   --  After a Draw: only the panel pixels of the DMI pixels that changed
   --  since the frame kept (ESP32P4_Panel.Refresh), which Frame then
   --  replaces; Changed counts those DMI pixels
   procedure Update (Frame : ESP32P4_Panel.Frame_T; Changed : out Natural);

   --  The VDMA started on the panel's frame and the video on; Started
   --  False when the channel refused the block
   procedure Start_Stream (Started : out Boolean);

   --  The VDMA's block given again when the last frame's is done (the
   --  channel stops after each block, 7.5.4.1); returns at once
   procedure Serve;

   --  Whether the stream runs
   function Streaming return Boolean;

end ESP32P4_Display;
