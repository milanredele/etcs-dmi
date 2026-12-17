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

--  The host test of the ESP32-P4 panel's picture and touch
--  (ports/esp32p4/panel): for both quarter turns and both scales, the
--  picture's extent, every panel pixel's source (each DMI pixel shown
--  1, 2 or 4 times when enlarged, once at 1:1, the border outside), every
--  DMI pixel's centre back through the touch's inverse, every panel line
--  drawn against the frame's colours, a one-pixel line's thickness, the
--  whole picture against a second derivation that owes nothing to
--  ESP32P4_Panel (Naive_Differences: the frame turned, scaled in floating
--  point, coloured by Table 4 written out), and the GT9271's report on
--  its documented layout.
--    obj/esp32p4_panel_test                          # the checks
--    obj/esp32p4_panel_test --pictures FRAME DIR     # also two PPM files
--  With --pictures it writes the frame FRAME (640 x 480, a byte a pixel,
--  as `DUMP=1 obj/dmi_test` leaves test/golden/<name>.actual) as the
--  panel shows it, turned clockwise, 1:1 and 3:2, to DIR/panel_1to1.ppm
--  and DIR/panel_3to2.ppm, after checking the default placement's
--  picture of FRAME against the second derivation (one check more).

with Ada.Command_Line;
with Ada.Directories;
with Ada.Streams.Stream_IO;
with Ada.Text_IO;
with ESP32P4_Panel;      use ESP32P4_Panel;
with General_Parameters;
with GT9271_Report;
with Interfaces;         use Interfaces;

procedure ESP32P4_Panel_Test is

   Checks, Failures : Natural := 0;

   procedure Check (OK : Boolean; What : String) is
   begin
      Checks := Checks + 1;
      if not OK then
         Failures := Failures + 1;
         if Failures <= 20 then
            Ada.Text_IO.Put_Line ("FAILED: " & What);
         end if;
      end if;
   end Check;

   Frame : Frame_T;
   Line  : Line_T;

   type Hits_T is array (DMI_X, DMI_Y) of Natural;
   type Hits_Access is access Hits_T;
   Hits : constant Hits_Access := new Hits_T;

   type Panel_Access is access Panel_Frame_T;
   type Frame_Access is access Frame_T;
   type Bytes_T is array (0 .. Frame_T'Length) of Unsigned_8;
   type Bytes_Access is access Bytes_T;
   Refreshed : constant Panel_Access := new Panel_Frame_T;
   Whole     : constant Panel_Access := new Panel_Frame_T;
   Second    : constant Frame_Access := new Frame_T;
   Kept_At   : constant Frame_Access := new Frame_T;
   Odd       : constant Bytes_Access := new Bytes_T;

   --  The refresh of what changed against the whole picture: the picture
   --  of Frame, refreshed to a second frame (a rectangle, a diagonal of
   --  single pixels, the four corners, an index above the colours), then
   --  back to Frame; each time equal to the whole picture of Panel_Line,
   --  with the changed pixels counted and the kept frame equal to the new
   --  one. Aligned, the frames compared by words; with the kept frame at
   --  an odd address, by bytes.
   procedure Check_Refresh (P : Placement_T; Name : String; Aligned : Boolean)
   is
      Kept : Frame_T
        with Import,
             Address => (if Aligned then Kept_At.all'Address
                         else Odd (1)'Address);
      Changed  : Natural;
      Expected : Natural := 0;
   begin
      Second.all := Frame;
      for Y in 100 .. 139 loop
         for X in 200 .. 263 loop
            Second (Y * DMI_Width + X) := 3;
         end loop;
      end loop;
      for K in 0 .. DMI_Height - 1 loop
         Second (K * DMI_Width + K) := (Frame (K * DMI_Width + K) + 1) mod 12;
      end loop;
      Second (0) := 200;
      Second (DMI_Width - 1) := (Frame (DMI_Width - 1) + 5) mod 12;
      Second (Frame_T'Last) := (Frame (Frame_T'Last) + 7) mod 12;
      Second (Frame_T'Last - DMI_Width + 1) := 255;
      for I in Frame_T'Range loop
         if Second (I) /= Frame (I) then
            Expected := Expected + 1;
         end if;
      end loop;
      for Y in Panel_Y loop
         Panel_Line (P, Frame, Y, Refreshed (Y));
         Panel_Line (P, Second.all, Y, Whole (Y));
      end loop;
      Kept := Frame;
      Refresh (P, Second.all, Kept, Refreshed.all, Changed);
      Check (Changed = Expected and then Kept = Second.all,
             Name & ": refreshed," & Changed'Image & " pixels of"
             & Expected'Image & ", the kept frame the new one");
      Check (Refreshed.all = Whole.all,
             Name & ": the refreshed picture equal to the whole one");
      for Y in Panel_Y loop
         Panel_Line (P, Frame, Y, Whole (Y));
      end loop;
      Refresh (P, Frame, Kept, Refreshed.all, Changed);
      Check (Changed = Expected and then Refreshed.all = Whole.all,
             Name & ": refreshed back, equal to the whole picture");
      Refresh (P, Frame, Kept, Refreshed.all, Changed);
      Check (Changed = 0 and then Refreshed.all = Whole.all,
             Name & ": nothing changed, nothing written");
   end Check_Refresh;

   procedure Check_Placement (P : Placement_T; Name : String) is
      S       : Point_T;
      Inside  : Natural := 0;
      Bad     : Natural := 0;
      Back    : Point_T;
      Q       : Panel_Point_T;
      Colours : Natural := 0;
      C       : General_Parameters.RGB;
   begin
      --  the extent
      if P.Scale = One_To_One then
         Check (Left (P) = 120 and Top (P) = 320 and Width (P) = 480
                and Height (P) = 640, Name & ": extent 1:1");
      else
         Check (Left (P) = 0 and Top (P) = 160 and Width (P) = 720
                and Height (P) = 960, Name & ": extent 3:2");
      end if;

      --  every panel pixel's source; the border outside
      Hits.all := (others => (others => 0));
      for Y in Panel_Y loop
         for X in Panel_X loop
            S := Source (P, X, Y);
            if S.Inside then
               Inside := Inside + 1;
               Hits (S.X, S.Y) := Hits (S.X, S.Y) + 1;
               if X < Left (P) or else X >= Left (P) + Width (P)
                 or else Y < Top (P) or else Y >= Top (P) + Height (P)
               then
                  Bad := Bad + 1;
               end if;
            elsif X >= Left (P) and then X < Left (P) + Width (P)
              and then Y >= Top (P) and then Y < Top (P) + Height (P)
            then
               Bad := Bad + 1;
            end if;
         end loop;
      end loop;
      Check (Bad = 0 and Inside = Width (P) * Height (P),
             Name & ": the picture fills its extent, the border outside");
      Bad := 0;
      for X in DMI_X loop
         for Y in DMI_Y loop
            if (P.Scale = One_To_One and then Hits (X, Y) /= 1)
              or else (P.Scale = Three_Halves
                       and then Hits (X, Y) not in 1 | 2 | 4)
            then
               Bad := Bad + 1;
            end if;
         end loop;
      end loop;
      Check (Bad = 0, Name & ": every DMI pixel shown (once at 1:1; "
             & "1, 2 or 4 times at 3:2)");

      --  every DMI pixel's centre back through the touch's inverse
      Bad := 0;
      for X in DMI_X loop
         for Y in DMI_Y loop
            Q := To_Panel (P, X, Y);
            Back := To_DMI (P, Q.X, Q.Y);
            if not Back.Inside or else Back.X /= X or else Back.Y /= Y then
               Bad := Bad + 1;
            end if;
         end loop;
      end loop;
      Check (Bad = 0, Name & ": the touch's inverse at every pixel centre");

      --  the corners: the DMI's top left at the panel's top right
      --  (clockwise) or bottom left (counter-clockwise)
      Q := To_Panel (P, 0, 0);
      if P.Turn = Clockwise then
         Check (Q.X = Left (P) + Width (P) - 1 and Q.Y = Top (P),
                Name & ": the top left corner");
      else
         Check (Q.X = Left (P) and Q.Y = Top (P) + Height (P) - 1,
                Name & ": the top left corner");
      end if;

      --  the touch outside the panel and on the border
      Check (not To_DMI (P, -1, 600).Inside
             and not To_DMI (P, Panel_Width, 600).Inside
             and not To_DMI (P, 300, -5).Inside
             and not To_DMI (P, 300, Panel_Height).Inside
             and not To_DMI (P, Integer'First, Integer'Last).Inside
             and To_DMI (P, 360, 640).Inside,
             Name & ": the touch outside");
      if P.Scale = One_To_One then
         Check (not To_DMI (P, 119, 640).Inside
                and not To_DMI (P, 360, 319).Inside
                and To_DMI (P, 120, 320).Inside,
                Name & ": the touch on the border");
      end if;

      --  every line drawn: each pixel the colour of its source, black
      --  outside
      Bad := 0;
      for Y in Panel_Y loop
         Panel_Line (P, Frame, Y, Line);
         for X in Panel_X loop
            S := Source (P, X, Y);
            C := (0, 0, 0);
            if S.Inside and then Frame (S.Y * DMI_Width + S.X) <= 11 then
               C := General_Parameters.RGB_Colors
                      (General_Parameters.Color'Val
                         (Frame (S.Y * DMI_Width + S.X)));
               Colours := Colours + 1;
            end if;
            if Line (3 * X) /= Unsigned_8 (C.B)
              or else Line (3 * X + 1) /= Unsigned_8 (C.G)
              or else Line (3 * X + 2) /= Unsigned_8 (C.R)
            then
               Bad := Bad + 1;
            end if;
         end loop;
      end loop;
      Check (Bad = 0 and Colours > 0, Name & ": every line drawn");
   end Check_Placement;

   --  The panel pixels a DMI column X covers across, on the panel line
   --  of the DMI's line 200, clockwise
   function Thickness (P : Placement_T; X : DMI_X) return Natural is
      N : Natural := 0;
   begin
      for Y in Panel_Y loop
         declare
            S : constant Point_T :=
              Source (P, To_Panel (P, X, 200).X, Y);
         begin
            if S.Inside and then S.X = X and then S.Y = 200 then
               N := N + 1;
            end if;
         end;
      end loop;
      return N;
   end Thickness;

   procedure Check_Report is
      use GT9271_Report;
      --  status: ready, two points; then id 1 at (300, 1000) size 24, id 3
      --  at (719, 1279) size 0x0102
      Two : constant Byte_Array :=
        (16#82#,
         16#01#, 16#2C#, 16#01#, 16#E8#, 16#03#, 16#18#, 16#00#, 16#00#,
         16#13#, 16#CF#, 16#02#, 16#FF#, 16#04#, 16#02#, 16#01#, 16#00#);
      R : Report_T := Parse (Two);
   begin
      Check (R.Ready and R.Count = 2
             and R.Points (1) = (Id => 1, X => 300, Y => 1000, Size => 24)
             and R.Points (2) = (Id => 3, X => 719, Y => 1279,
                                 Size => 258),
             "GT9271: two points");
      R := Parse ((16#02#, 1, 2, 3, 4, 5, 6, 7, 8));
      Check (not R.Ready and R.Count = 0, "GT9271: not ready");
      R := Parse (Two (0 .. 12));
      Check (R.Ready and R.Count = 1, "GT9271: a short report");
      R := Parse ((0 => 16#8F#) & (1 .. 120 => 16#05#));
      Check (R.Ready and R.Count = 10 and R.Points (10).X = 16#0505#,
             "GT9271: 15 points told, 10 kept");
      R := Parse (Two (1 .. 0));
      Check (not R.Ready and R.Count = 0, "GT9271: nothing read");
      R := Parse ((0 => 16#80#));
      Check (R.Ready and R.Count = 0, "GT9271: ready, no point");
   end Check_Report;

   --  The panel's picture of Frame derived a second way, owing nothing to
   --  ESP32P4_Panel but the placement's two names: the frame turned first
   --  into a picture of its own (Clockwise: the DMI's top row becomes the
   --  right column), that picture scaled by a real factor (1.0 or 1.5)
   --  and centred, each panel pixel's centre divided back by the factor in
   --  floating point and truncated, the colour from Table 4 of DMI
   --  5.2.1.3.1 written out (an index above it black), blue first. The
   --  number of panel pixels where Panel_Line's picture differs.
   function Naive_Differences (P : Placement_T) return Natural is
      type Table_T is array (0 .. 11, 0 .. 2) of Unsigned_8;
      --  Table 4, Nr 1 to 12, red, green, blue
      Table : constant Table_T :=
        ((255, 255, 255), (0, 0, 0), (195, 195, 195), (150, 150, 150),
         (85, 85, 85), (3, 17, 34), (8, 24, 57), (223, 223, 0),
         (234, 145, 0), (191, 0, 2), (33, 49, 74), (41, 74, 107));
      Turned_W : constant := 480;
      Turned_H : constant := 640;
      Factor   : constant Float :=
        (if P.Scale = Three_Halves then 1.5 else 1.0);
      Shown_W  : constant Integer := Integer (Float (Turned_W) * Factor);
      Shown_H  : constant Integer := Integer (Float (Turned_H) * Factor);
      Off_X    : constant Integer := (720 - Shown_W) / 2;
      Off_Y    : constant Integer := (1280 - Shown_H) / 2;
      Made     : Line_T;
      N        : Natural := 0;
      Index    : Unsigned_8;
      C, R     : Integer;
      FX, FY   : Float;
      Want     : array (0 .. 2) of Unsigned_8;
   begin
      for PY in 0 .. 1279 loop
         Panel_Line (P, Frame, PY, Made);
         for PX in 0 .. 719 loop
            FX := (Float (PX) + 0.5 - Float (Off_X)) / Factor;
            FY := (Float (PY) + 0.5 - Float (Off_Y)) / Factor;
            Want := (0, 0, 0);
            if FX >= 0.0 and then FX < Float (Turned_W)
              and then FY >= 0.0 and then FY < Float (Turned_H)
            then
               C := Integer (Float'Floor (FX));
               R := Integer (Float'Floor (FY));
               --  the turned picture's column C, row R in the DMI's frame
               if P.Turn = Clockwise then
                  Index := Frame (640 * (479 - C) + R);
               else
                  Index := Frame (640 * C + (639 - R));
               end if;
               if Index <= 11 then
                  Want := (Table (Integer (Index), 2),
                           Table (Integer (Index), 1),
                           Table (Integer (Index), 0));
               end if;
            end if;
            if Made (3 * PX) /= Want (0) or else Made (3 * PX + 1) /= Want (1)
              or else Made (3 * PX + 2) /= Want (2)
            then
               N := N + 1;
            end if;
         end loop;
      end loop;
      return N;
   end Naive_Differences;

   procedure Write_Pictures (Frame_File, Dir : String) is
      use Ada.Streams;
      use Ada.Streams.Stream_IO;
      In_F : File_Type;
      Raw  : Stream_Element_Array (1 .. Frame_T'Length);
      Last : Stream_Element_Offset;
   begin
      Open (In_F, In_File, Frame_File);
      Read (In_F, Raw, Last);
      Close (In_F);
      for I in Raw'Range loop
         Frame (Natural (I) - 1) := Unsigned_8 (Raw (I));
      end loop;
      declare
         N : constant Natural := Naive_Differences (Default_Placement);
      begin
         Check (Last = Raw'Last and then N = 0,
                Frame_File & ": the naive derivation of the default "
                & "placement differs at" & N'Image & " panel pixels");
      end;
      for Scale in Scale_T loop
         declare
            Name : constant String :=
              Ada.Directories.Compose
                (Dir, (if Scale = One_To_One then "panel_1to1.ppm"
                       else "panel_3to2.ppm"));
            Head : constant String :=
              "P6" & ASCII.LF & "720 1280" & ASCII.LF & "255" & ASCII.LF;
            F    : File_Type;
            Out_Line : Stream_Element_Array (1 .. Line_T'Length);
         begin
            Create (F, Out_File, Name);
            String'Write (Stream (F), Head);
            for Y in Panel_Y loop
               Panel_Line ((Turn => Clockwise, Scale => Scale), Frame, Y,
                           Line);
               --  the panel's blue, green, red to the picture's red first
               for I in Line'Range loop
                  Out_Line (Stream_Element_Offset (I) + 1) :=
                    Stream_Element (Line (I - I mod 3 + 2 - I mod 3));
               end loop;
               Write (F, Out_Line);
            end loop;
            Close (F);
            Ada.Text_IO.Put_Line ("written: " & Name);
         end;
      end loop;
   end Write_Pictures;

begin
   --  a frame of every colour, and one index above them
   for I in Frame'Range loop
      Frame (I) := Unsigned_8 ((I mod DMI_Width + 3 * (I / DMI_Width)) mod 12);
   end loop;
   Frame (5 * DMI_Width + 7) := 200;

   --  the default placement is 3:2, and a record left to its defaults
   --  is that placement; 1:1 stays selectable (checked in the loop)
   Check (Default_Placement.Scale = Three_Halves,
          "the default placement enlarges by 3:2");
   Check (Placement_T'(others => <>) = Default_Placement,
          "a placement left to its defaults is the default placement");

   for Turn in Turn_T loop
      for Scale in Scale_T loop
         Check_Placement ((Turn => Turn, Scale => Scale),
                          Turn_T'Image (Turn) & " " & Scale_T'Image (Scale));
         declare
            N : constant Natural := Naive_Differences ((Turn, Scale));
         begin
            Check (N = 0, Turn_T'Image (Turn) & " " & Scale_T'Image (Scale)
                   & ": the naive derivation differs at" & N'Image
                   & " panel pixels");
         end;
         Check_Refresh ((Turn, Scale), Turn_T'Image (Turn) & " "
                        & Scale_T'Image (Scale) & " by words", True);
      end loop;
   end loop;
   Check_Refresh (Default_Placement, "the default placement by bytes", False);

   --  a one-pixel line: 1 panel pixel at 1:1; 1 or 2 at 3:2 by its parity
   Check (Thickness ((Clockwise, One_To_One), 100) = 1
          and Thickness ((Clockwise, One_To_One), 101) = 1,
          "a one-pixel line at 1:1");
   Check (Thickness ((Clockwise, Three_Halves), 100) = 1
          and Thickness ((Clockwise, Three_Halves), 101) = 2,
          "a one-pixel line at 3:2: 1 or 2 panel pixels");

   --  the index above the twelve colours drawn black
   declare
      P : constant Placement_T := (Clockwise, One_To_One);
      Q : constant Panel_Point_T := To_Panel (P, 7, 5);
   begin
      Panel_Line (P, Frame, Q.Y, Line);
      Check (Line (3 * Q.X) = 0 and Line (3 * Q.X + 1) = 0
             and Line (3 * Q.X + 2) = 0, "an index above the colours: black");
   end;

   Check_Report;

   if Ada.Command_Line.Argument_Count = 3
     and then Ada.Command_Line.Argument (1) = "--pictures"
   then
      Write_Pictures (Ada.Command_Line.Argument (2),
                      Ada.Command_Line.Argument (3));
   end if;

   Ada.Text_IO.Put_Line ("esp32p4_panel_test:" & Natural'Image (Checks)
                         & " checks," & Natural'Image (Failures)
                         & " failures");
   if Failures > 0 then
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
   end if;
end ESP32P4_Panel_Test;
