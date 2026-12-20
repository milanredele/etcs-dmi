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

--  The core's caches written back over a range of the PSRAM, so that a
--  reader that does not pass them (the VDMA that streams the panel's
--  frame) reads what the core wrote: the L1 data cache first, then the
--  L2 cache, each by one sync operation over the range's whole lines
--  (ESP32P4_Cache_Plan; ESP32P4_Cache_Host, the chip's registers or the
--  emulator's nothing: it models no cache). Entry points: Frame_Start
--  before a frame is drawn, Frame_Written after every write into it
--  (ESP32P4_Display's Draw and Update), Write_Back for any range; the
--  figures of the frames' write-backs after them. Frame_Start and the
--  frames' switch are the test variants' (ESP32P4_Cache_Probe).

with Interfaces; use Interfaces;
with ESP32P4_Cache_Plan;

package ESP32P4_Cache is

   --  Range's lines written back from both levels; Done False when a
   --  level's operation did not end within the bound of polls (the
   --  chip's), or Range is outside the PSRAM's cached window
   procedure Write_Back (Range_Of : ESP32P4_Cache_Plan.Range_T;
                         Done     : out Boolean);

   --  The panel's frame is about to be drawn over Range_Of (the test
   --  variants' probe; nothing in a shipped build)
   procedure Frame_Start (Range_Of : ESP32P4_Cache_Plan.Range_T);

   --  The bytes Range_Of of the panel's frame were written: written back
   --  (unless the test variant leaves the frames' write-backs out), the
   --  range and the write-back's core cycles kept for the figures below
   procedure Frame_Written (Range_Of : ESP32P4_Cache_Plan.Range_T);

   type Figures_T is record
      Calls      : Natural := 0;
      Failed     : Natural := 0;
      Last       : ESP32P4_Cache_Plan.Range_T;
      Last_Lines : ESP32P4_Cache_Plan.Range_T;
      Last_Cycles, Max_Cycles, Sum_Cycles : Unsigned_64 := 0;
      Max_Size   : Unsigned_32 := 0;
   end record;

   --  The frames' write-backs since the start
   function Figures return Figures_T;

   --  The line Write_Back aligns to (the larger of the two levels')
   function Line_Bytes return Positive;

   --  The core's cycle counter (mcycle), for a time around a write-back
   function Cycles return Unsigned_64;

end ESP32P4_Cache;
