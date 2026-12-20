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

--  The host test of the caches' write-back plan (ESP32P4_Cache_Plan): the
--  registers' places, the sizes the chip's registers name (0x200 and 0x8
--  read on 2026-12-20), the whole lines of a range, the panel's rows as
--  a range, the uncached view, a sync operation's end; and the rows of
--  ESP32P4_Panel.Refresh, which name the range a frame's update wrote.

with Ada.Command_Line;
with Ada.Text_IO;
with Interfaces;         use Interfaces;
with ESP32P4_Cache_Plan; use ESP32P4_Cache_Plan;
with ESP32P4_Panel;      use ESP32P4_Panel;

procedure ESP32P4_Cache_Test is

   Checks, Failures : Natural := 0;

   procedure Check (Condition : Boolean; What : String) is
   begin
      Checks := Checks + 1;
      if not Condition then
         Failures := Failures + 1;
         Ada.Text_IO.Put_Line ("FAILED: " & What);
      end if;
   end Check;

   Row   : constant := Line_T'Length;
   Frame : constant := Row * (Panel_Y'Last + 1);
   Base  : constant := PSRAM_Cached;
   R     : Range_T;

   type Frame_Access is access Frame_T;
   type Panel_Access is access Panel_Frame_T;
   New_Frame : constant Frame_Access := new Frame_T'(others => 0);
   Kept      : constant Frame_Access := new Frame_T'(others => 0);
   Panel     : constant Panel_Access := new Panel_Frame_T;
   Changed   : Natural;
   First_Row : Natural;
   Last_Row  : Integer;
   Expected  : Line_T;
   Same      : Boolean := True;

   --  A write-back's steps against a model of the two operations: the
   --  maps asked in their order, the fences, each operation's end given
   L1_Ends, L2_Ends : Boolean := True;
   Asked  : String (1 .. 8);
   Last   : Natural := 0;
   Lines_Asked : Range_T;

   procedure Note (C : Character) is
   begin
      if Last < Asked'Last then
         Last := Last + 1;
         Asked (Last) := C;
      end if;
   end Note;

   procedure Model_Sync (Map   : Unsigned_32;
                         Lines : Range_T;
                         Done  : out Boolean) is
   begin
      Lines_Asked := Lines;
      if Map = Map_L1_DCache then
         Note ('1');
         Done := L1_Ends;
      elsif Map = Map_L2_Cache then
         Note ('2');
         Done := L2_Ends;
      else
         Note ('?');
         Done := True;
      end if;
   end Model_Sync;

   procedure Model_Fence is
   begin
      Note ('f');
   end Model_Fence;

   procedure Steps is new Write_Back_Steps (Model_Sync, Model_Fence);

   --  The steps over R with each operation's end given: the outcome and
   --  the steps taken, as "f12f"
   procedure Run_Steps (R : Range_T; L1, L2 : Boolean;
                        Outcome : out Outcome_T) is
   begin
      L1_Ends := L1;
      L2_Ends := L2;
      Last := 0;
      Steps (R, 64, Outcome);
   end Run_Steps;

   Outcome : Outcome_T;
begin
   --  the sizes: the chip's words, the others, none
   Check (L2_Size_Bytes (16#200#) = 131_072, "0x200: 128 KB (the chip)");
   Check (L2_Size_Bytes (16#400#) = 262_144, "0x400: 256 KB");
   Check (L2_Size_Bytes (16#800#) = 524_288, "0x800: 512 KB");
   Check (L2_Size_Bytes (16#0004_447F#) = 0, "the emulator's word: none");
   Check (L2_Line_Bytes (16#8#) = 64, "0x8: lines of 64 B (the chip)");
   Check (L2_Line_Bytes (16#10#) = 128, "0x10: 128 B");
   Check (L2_Line_Bytes (0) = 128, "neither: the larger");
   Check (Sync_Line (64) = 64 and Sync_Line (128) = 128,
          "the sync's line the larger of the levels'");
   --  the whole lines of a range
   R := Cover ((Base + 10, 20), 64);
   Check (R = (Base, 64), "10 .. 29 in the first line");
   R := Cover ((Base + 60, 8), 64);
   Check (R = (Base, 128), "60 .. 67 across two lines");
   R := Cover ((Base + 64, 64), 64);
   Check (R = (Base + 64, 64), "a whole line stays");
   R := Cover ((Base + 100, 0), 64);
   Check (R.Size = 0, "an empty range stays empty");
   R := Cover ((Base, Frame), 64);
   Check (R = (Base, Frame), "the frame: 43 200 whole lines");
   R := Cover ((Base, Frame), 128);
   Check (R = (Base, Frame), "the frame: 21 600 lines of 128 B");
   R := Cover ((Base + PSRAM_Window - 10, 10), 128);
   Check (R = (Base + PSRAM_Window - 128, 128), "the window's last line");
   Check (In_PSRAM ((Base, PSRAM_Window)), "the whole window");
   Check (not In_PSRAM ((Base, PSRAM_Window + 1)), "past the window");
   Check (not In_PSRAM ((Base - 4, 4)), "below the window");
   Check (not In_PSRAM ((PSRAM_Uncached, 4)), "the uncached view");
   --  the rows
   R := Rows (Base, Row, 0, Panel_Y'Last);
   Check (R = (Base, Frame), "every row: the frame");
   R := Rows (Base, Row, 3, 4);
   Check (R = (Base + 3 * Row, 2 * Row), "rows 3 and 4");
   R := Cover (R, 64);
   Check (R = (Base + 6464, 4352), "rows 3 and 4 in whole lines");
   R := Rows (Base, Row, 5, 4);
   Check (R.Size = 0, "no row");
   --  the uncached view and a sync's end
   Check (Uncached (Base) = 16#8800_0000#, "0x4800_0000 uncached");
   Check (Uncached (Base + Frame - 1) = 16#8800_0000# + Frame - 1,
          "the frame's last byte uncached");
   Check (Finished (16#10#), "0x10: ended (the chip's word)");
   Check (not Finished (16#14#), "the enable still set");
   Check (not Finished (16#04#), "started, not done");
   Check (not Finished (16#0004_447F#), "the emulator's word");
   --  the rows a refresh wrote: none, then a pixel, then two far apart,
   --  the panel first the picture of the frame kept
   for Y in Panel_Y loop
      Panel_Line (Default_Placement, Kept.all, Y, Panel (Y));
   end loop;
   Refresh (Default_Placement, New_Frame.all, Kept.all, Panel.all,
            Changed, First_Row, Last_Row);
   Check (Changed = 0 and Last_Row < First_Row, "nothing changed: no row");
   New_Frame (0) := 1;
   Refresh (Default_Placement, New_Frame.all, Kept.all, Panel.all,
            Changed, First_Row, Last_Row);
   Check (Changed = 1 and Last_Row >= First_Row
          and Last_Row - First_Row <= 1,
          "one DMI pixel: one or two panel rows");
   for Y in First_Row .. Last_Row loop
      Panel_Line (Default_Placement, New_Frame.all, Y, Expected);
      Same := Same and Panel (Y) = Expected;
   end loop;
   Check (Same, "the rows named hold the pixel");
   New_Frame (0) := 2;
   New_Frame (Frame_T'Last) := 3;
   Refresh (Default_Placement, New_Frame.all, Kept.all, Panel.all,
            Changed, First_Row, Last_Row);
   Check (Changed = 2 and Last_Row - First_Row > 600,
          "two corners: the rows between them" & First_Row'Image
          & Last_Row'Image);

   --  a write-back's steps and its outcome
   Run_Steps ((Base + 10, 20), True, True, Outcome);
   Check (Outcome = Written and then Asked (1 .. Last) = "f12f"
          and then Lines_Asked = (Base, 64),
          "both levels ended: written, L1 then L2 between fences ("
          & Asked (1 .. Last) & ")");
   Run_Steps ((Base, Frame), False, True, Outcome);
   Check (Outcome = L1_Not_Ended and then Asked (1 .. Last) = "f1f",
          "the L1's not ended: the L2's not started ("
          & Asked (1 .. Last) & ")");
   Run_Steps ((Base, Frame), True, False, Outcome);
   Check (Outcome = L2_Not_Ended and then Asked (1 .. Last) = "f12f",
          "the L2's not ended (" & Asked (1 .. Last) & ")");
   Run_Steps ((Base, Frame), False, False, Outcome);
   Check (Outcome = L1_Not_Ended and then Asked (1 .. Last) = "f1f",
          "neither ends: the L1's outcome, the L2's not started");
   Run_Steps ((Base - 4, 4), True, True, Outcome);
   Check (Outcome = Refused and then Last = 0,
          "below the window: refused, no operation, no fence");
   Run_Steps ((Base, PSRAM_Window + 1), True, True, Outcome);
   Check (Outcome = Refused and then Last = 0, "past the window: refused");
   Run_Steps ((Base + 100, 0), False, False, Outcome);
   Check (Outcome = Written and then Last = 0,
          "an empty range: nothing to write, no operation");

   Ada.Text_IO.Put_Line ("esp32p4_cache_test:" & Checks'Image & " checks,"
                         & Failures'Image & " failures");
   if Failures /= 0 then
      Ada.Text_IO.Put_Line ("FAILED");
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
   end if;
end ESP32P4_Cache_Test;
