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

with DMI_Link_Frame;
with DMI_Protocol;

with Ada.Calendar.Formatting;

package body Link_Stream is

   function Epoch_Now return Interfaces.Unsigned_32 is
      Since : constant Duration :=
        Ada.Calendar."-" (Ada.Calendar.Clock,
                          Ada.Calendar.Formatting.Time_Of
                            (2020, 1, 1, 0.0, Time_Zone => 0));
   begin
      return Interfaces.Unsigned_32
        (Long_Long_Integer (Since * 10) mod 2**32);
   end Epoch_Now;

   overriding procedure Read (Stream : in out Collector;
                              Item   : out Stream_Element_Array;
                              Last   : out Stream_Element_Offset)
   is
      pragma Unreferenced (Stream);
   begin
      Item := (others => 0);
      Last := Item'First - 1;
   end Read;

   overriding procedure Write (Stream : in out Collector;
                               Item   : Stream_Element_Array) is
   begin
      if Item'Length <= Stream.Capacity - Stream.Filled then
         Stream.Data (Stream.Filled + 1 .. Stream.Filled + Item'Length) :=
           Item;
         Stream.Filled := Stream.Filled + Item'Length;
      end if;
   end Write;

   procedure Send_Frames (Frames : Stream_Element_Array;
                          To     : not null access Root_Stream_Type'Class;
                          Encode : Encoder_T)
   is
      At_F : Stream_Element_Offset := Frames'First;
      Size : Stream_Element_Offset;
   begin
      while Frames'Last - At_F + 1 >= DMI_Protocol.Header_Length loop
         Size := DMI_Protocol.Header_Length;
         for K in 0 .. 3 loop
            Size := Size + 256 ** K
              * Stream_Element_Offset (Frames (At_F + 1 + Stream_Element_Offset (K)));
         end loop;
         exit when Size > Frames'Last - At_F + 1
           or else Size > DMI_Link_Frame.Max_Frame_Length;
         declare
            Wire : Stream_Element_Array
              (1 .. DMI_Link_Frame.Encoded_Max (Size));
            Last : Stream_Element_Offset;
         begin
            Encode (Frames (At_F .. At_F + Size - 1), Wire, Last);
            Write (To.all, Wire (1 .. Last));
         end;
         At_F := At_F + Size;
      end loop;
   end Send_Frames;

   procedure Flush (Stream : in out Collector;
                    To     : not null access Root_Stream_Type'Class;
                    Encode : Encoder_T) is
   begin
      Send_Frames (Stream.Data (1 .. Stream.Filled), To, Encode);
      Stream.Filled := 0;
   end Flush;

end Link_Stream;
