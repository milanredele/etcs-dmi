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

--  The touch report of the panel's GT9271, as read over I2C from its
--  status register (0x814E, from memory; the data sheet was not read):
--  byte 0 the status, bit 7 "buffer ready", bits 3..0 the number of
--  points; then 8 bytes a point: the track id in the low nibble, x, y and
--  the size as little-endian 16-bit values, a reserved byte (the layout
--  of the Linux driver goodix.c, which serves the GT9271 as the GT911;
--  read for the facts only). The host writes 0 to the status after
--  reading a ready report. Parse never raises: a report shorter than its
--  count gives the whole points it holds, a count above 10 is cut to 10.

with Interfaces;

package GT9271_Report is

   Status_Register : constant := 16#814E#;
   Max_Points      : constant := 10;
   Point_Size      : constant := 8;

   type Byte_Array is array (Natural range <>) of Interfaces.Unsigned_8;

   type Touch_Point_T is record
      Id   : Natural range 0 .. 15 := 0;
      X, Y : Natural range 0 .. 65_535 := 0;
      Size : Natural range 0 .. 65_535 := 0;
   end record;

   type Points_T is array (1 .. Max_Points) of Touch_Point_T;

   type Report_T is record
      Ready  : Boolean := False;
      Count  : Natural range 0 .. Max_Points := 0;
      Points : Points_T;
   end record;

   --  The bytes read from Status_Register onwards: at most
   --  1 + Max_Points * Point_Size are looked at
   function Parse (Data : Byte_Array) return Report_T;

end GT9271_Report;
