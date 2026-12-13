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

with Display.Frame_Buffer;

package Display.B_Area is
   
   package B_Buffer is new Display.Frame_Buffer (B);
   
   -- Draw the current state
   procedure Draw;

   -- Draw nothing but the system failure symbol MO18 in B7 on an empty
   -- area B (8.2.3.1.2); used by the DMI's own failure presentation,
   -- deliberately independent of every other drawing path
   procedure Draw_Failure;

   -- The indication of the mode IS in B7, drawn over what is under it
   -- (the area's background, the failure picture of a lost link, the
   -- dark screen). Decision of the user of 2026-12-13 (a DMI that runs
   -- shows the isolation, best effort): 8.2.3.1.2 has no symbol of IS
   -- and 8.2.3.1.2.2 leaves its indication to "any means", so the
   -- form is ours: the abbreviation of the mode (SUBSET-026 4.3.2) as
   -- plain text, language-free, in the grey of the mode symbols. Its
   -- constants are in the body, in one place.
   procedure Draw_Isolation;

private
   
   The_Area   : constant Area_T := Get_Area (B);
   The_Center : constant Position_T := (The_Area.Width  / 2,
                                        The_Area.Height / 2);

   subtype Radius_T is Natural range 0 .. 137;
   -- DMI 6.3.1.2.a
   B0_Radius : constant Radius_T := 125;
   -- DMI 6.3.1.2.c
   B2_Radius_Inner : constant Radius_T := 128;
   B2_Radius_Outer : constant Radius_T := 137;
   
   procedure Draw_B7;
   
end Display.B_Area;
