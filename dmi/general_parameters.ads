--  ETCS DMI
--  Copyright (C) 2019  Milan Redele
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

with Ada.Streams;

package General_Parameters is
   
   -- DMI 5.2.1.2
   type Display_Resolution_T is 
      record
         Width : Integer range 640 .. 4096;
         Height : Integer range 480 .. 4096;
      end record;
   
   Display_Resolution : constant Display_Resolution_T := (Width => 640,
                                                          Height => 480);
   
   -- DMI 5.2.1.3
   type Color is (WHITE, BLACK, GREY, MEDIUM_GREY, DARK_GREY, DARK_BLUE,
                  SHADOW, YELLOW, ORANGE, RED, PASP_DARK, PASP_LIGHT);
   for Color'Size use 8;
   
   procedure Write_Color
     (Stream : not null access Ada.Streams.Root_Stream_Type'Class;
      Item   : in  Color);
   
   for Color'Write use Write_Color;
   
   type Pixel_T is mod 2**8;
   
   type RGB is
      record
         R, G, B : Pixel_T;
      end record;
   
   procedure Write_RGB 
     (Stream : not null access Ada.Streams.Root_Stream_Type'Class;
      Item   : in  RGB);
   
   for RGB'Write use Write_RGB;
   
   type RGB_Colors_T is array (Color) of RGB;
   
   -- DMI 5.2.1.3.1
   RGB_Colors : constant RGB_Colors_T 
     := (WHITE       => (255, 255, 255),
         BLACK       => (0, 0, 0),
         GREY        => (195, 195, 195),
         MEDIUM_GREY => (150, 150, 150),
         DARK_GREY   => (85, 85, 85),
         DARK_BLUE   => (3, 17, 34),
         SHADOW      => (8, 24, 57),
         YELLOW      => (223, 223, 0),
         ORANGE      => (234, 145, 0),
         RED         => (191, 0, 2),
         PASP_DARK   => (33, 49, 74),
         PASP_LIGHT  => (41, 74, 107));
   
  
   -- DMI 5.2.1.3.3
   Background_Color : constant Color := DARK_BLUE;
   
   -- EVC link supervision. The DMI specification does not cover the
   -- DMI-EVC interface itself; it only says how a system failure is
   -- shown (8.2.3.1.2, MO18) and that any other means is acceptable when
   -- MO18 cannot be displayed (8.2.3.1.2.1). Implementation choice: once
   -- the EVC has been heard, silence longer than this is treated as a
   -- failure of the on-board equipment; the EVC provided picture is
   -- discarded and mode SF is shown until the EVC talks again. A
   -- configuration value; 0 disables the supervision (regression
   -- scenarios drive the DMI without a cyclic EVC).
   EVC_Link_Timeout_Ms : Natural := 1000;

   -- The shortest time between two requests of the DMI for the whole
   -- picture (MSG_DMI_HELLO) after frames of the on-board were lost: a
   -- request asked for within it is held until it has passed (one goes
   -- then, however many were asked for). decision of the user of
   -- 2026-12-10: at most one a second; 0 sends every request at once.
   Picture_Request_Interval_Ms : constant Natural := 1000;
   
   -- DMI 5.2.2: driver adjustable (Brightness window, 11.3.8), median
   -- as default (5.2.2.2). The range is outside the scope of the DMI
   -- specification (5.2.2.3): eleven levels of the display unit, 0 its
   -- lowest luminance that is still readable, never dark. The display
   -- unit applies it (DMI_Protocol.MSG_SETTINGS); the frame carries
   -- colour indices only.
   -- Stored on board: DMI_Core.Initialise and a loss of the EVC link
   -- keep the value (5.2.2.2 "the last stored luminance").
   type Display_Luminance_T is range 0 .. 10;
   Display_Luminance : Display_Luminance_T := 5;

   -- DMI 5.2.3: the same for the volume of the loudspeaker (Volume
   -- window, 11.3.7); 0 is the lowest volume that still draws the
   -- driver's attention (14.1.1.1), never mute.
   type Loudspeaker_Volume_T is range 0 .. 10;
   Loudspeaker_Volume : Loudspeaker_Volume_T := 5;
   
   
   

end General_Parameters;
