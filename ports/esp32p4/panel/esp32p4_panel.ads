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

--  The DMI's picture on the kit's panel and the panel's touch back to the
--  DMI: the DMI's frame (640 x 480, a byte a pixel holding the index of
--  General_Parameters.Color, row major, as Display.Screen keeps it) shown
--  on the 7-DSI-TOUCH-A (720 x 1280, portrait) turned by a quarter turn
--  either way, 1:1 in a border or enlarged by 3:2 to 960 x 720 (the
--  panel's width filled), centred. One mapping serves both ways: Source
--  gives, for the centre of a panel pixel, the DMI pixel under it or
--  "outside"; the picture is drawn with it a panel line at a time
--  (Panel_Line, RGB888: the 24-bit values of DMI 5.2.1.3.1 kept exactly,
--  three bytes a pixel), and the touch IC's point, in the panel's pixels,
--  goes back through it (To_DMI). To_Panel is the forward direction of a
--  DMI pixel's centre, for the tests and for a cursor. The enlarged
--  picture can be drawn by area instead (Filter_T: each panel pixel the
--  mean of the DMI pixels it covers); the touch's mapping is the same.
--  decision: the border is black, outside the DMI's display area (the
--  user's to change).
--  Pure computation: no state, no allocation, nothing raised for any
--  input (an index above the 12 colours is drawn black).

with Interfaces;

package ESP32P4_Panel is

   DMI_Width    : constant := 640;
   DMI_Height   : constant := 480;
   Panel_Width  : constant := 720;
   Panel_Height : constant := 1280;

   subtype DMI_X is Natural range 0 .. DMI_Width - 1;
   subtype DMI_Y is Natural range 0 .. DMI_Height - 1;
   subtype Panel_X is Natural range 0 .. Panel_Width - 1;
   subtype Panel_Y is Natural range 0 .. Panel_Height - 1;

   type Frame_T is array (0 .. DMI_Width * DMI_Height - 1)
     of Interfaces.Unsigned_8;

   --  One panel line in RGB888 as the DSI bridge reads it from memory:
   --  blue, green, red (the manual version 1.0, Table 44.4-1)
   type Line_T is array (0 .. 3 * Panel_Width - 1) of Interfaces.Unsigned_8;

   --  The quarter turn: Clockwise brings the DMI's top edge to the
   --  panel's right edge, Counter_Clockwise to its left edge
   type Turn_T is (Clockwise, Counter_Clockwise);

   --  1:1, or every DMI pixel 1.5 panel pixels wide and high
   type Scale_T is (One_To_One, Three_Halves);

   --  How a panel pixel takes its colour when enlarged (at 1:1 the two are
   --  the same picture). Nearest: the colour of the DMI pixel under its
   --  centre, so a line of one DMI pixel is one or two panel pixels wide
   --  by where it lies. By_Area: the mean of the DMI pixels it covers,
   --  weighted by the area covered, for each of red, green and blue after
   --  the palette. Of three panel pixels in a direction the first lies in
   --  one DMI pixel, the second half in each of two, the third in the
   --  second of these, so the weights are quarters (1; 1/2 and 1/2; four
   --  times 1/4) and a line of one DMI pixel adds up to one and a half
   --  panel pixels wherever it lies.
   --  decision: the mean is (S + 2) / 4 truncated, S the sum of the four
   --  quarters' 24-bit values: to the nearest, a half upwards. Four equal
   --  values give that value, so within one colour the values of
   --  DMI 5.2.1.3.1 stay exact.
   type Filter_T is (Nearest, By_Area);

   type Placement_T is record
      Turn   : Turn_T := Clockwise;
      Scale  : Scale_T := Three_Halves;
      Filter : Filter_T := Nearest;
   end record;

   --  The placement a box takes unless told otherwise: enlarged by 3:2
   --  (decision: the user's, the width filled; 1:1 in a black border
   --  stays selectable by Scale => One_To_One), each panel pixel the
   --  nearest DMI pixel's colour; the turn is the box's
   Default_Placement : constant Placement_T :=
     (Turn => Clockwise, Scale => Three_Halves, Filter => Nearest);

   type Point_T is record
      Inside : Boolean := False;
      X      : DMI_X := 0;
      Y      : DMI_Y := 0;
   end record;

   type Panel_Point_T is record
      X : Panel_X := 0;
      Y : Panel_Y := 0;
   end record;

   --  The DMI picture's extent on the panel: its first column and line
   --  and its width and height in panel pixels
   function Left (P : Placement_T) return Panel_X;
   function Top (P : Placement_T) return Panel_Y;
   function Width (P : Placement_T) return Positive;
   function Height (P : Placement_T) return Positive;

   --  The DMI pixel under the centre of the panel pixel (X, Y), or not
   --  Inside (the border); any integers accepted
   function Source (P : Placement_T; X, Y : Integer) return Point_T;

   --  The panel pixel under the centre of the DMI pixel (X, Y)
   function To_Panel (P : Placement_T; X : DMI_X; Y : DMI_Y)
                      return Panel_Point_T;

   --  A point of the touch IC, in the panel's pixels, to the DMI's
   --  640 x 480 or "outside" (not Inside): Source itself
   function To_DMI (P : Placement_T; X, Y : Integer) return Point_T
     renames Source;

   --  The panel line Y of the picture of Frame
   procedure Panel_Line (P     : Placement_T;
                         Frame : Frame_T;
                         Y     : Panel_Y;
                         Line  : out Line_T);

   --  The panel's whole picture, line by line (2 764 800 B)
   type Panel_Frame_T is array (Panel_Y) of Line_T;

   --  Only what changed since the picture Panel shows of Kept: every DMI
   --  pixel whose index differs between Frame and Kept written to the
   --  panel pixels that show it, Kept then equal to Frame; Panel is then
   --  every line of Panel_Line of Frame if it was every line of
   --  Panel_Line of Kept before. The panel pixels written are, by the
   --  nearest DMI pixel, those whose centres fall on it (the 1, 2 or 4 of
   --  Source's rule); by area, the 3 x 3 panel pixels of the 2 x 2 DMI
   --  pixels it lies in, which hold every mean it has a part in and
   --  nothing of a DMI pixel outside the four. Changed counts the DMI pixels that differed.
   --  Frame and Kept are compared four bytes at a time when both are at
   --  an address that is a multiple of 4.
   procedure Refresh (P       : Placement_T;
                      Frame   : Frame_T;
                      Kept    : in out Frame_T;
                      Panel   : in out Panel_Frame_T;
                      Changed : out Natural);

   --  Refresh, and the first and the last of the panel's rows it wrote
   --  (Last_Row below First_Row when it wrote none): the rows a reader
   --  that does not pass the core's caches needs written back
   procedure Refresh (P         : Placement_T;
                      Frame     : Frame_T;
                      Kept      : in out Frame_T;
                      Panel     : in out Panel_Frame_T;
                      Changed   : out Natural;
                      First_Row : out Natural;
                      Last_Row  : out Integer);

end ESP32P4_Panel;
