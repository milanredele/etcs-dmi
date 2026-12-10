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

package body Net_Ethernet
  with SPARK_Mode => On
is

   procedure Parse (Frame : Octets; Header : out Header_T; Valid : out Boolean)
   is
      F : constant Positive := Frame'First;
   begin
      Header := (others => <>);
      Valid := Frame'Length >= Min_Frame and then Frame'Length <= Max_Frame;
      if Valid then
         Header :=
           (Destination => Get_MAC (Frame, F),
            Source      => Get_MAC (Frame, F + 6),
            Kind        => Get_16 (Frame, F + 12));
      end if;
   end Parse;

   procedure Finish
     (Frame          : in out Frame_T;
      Header         : Header_T;
      Payload_Length : Natural;
      Length         : out Natural)
   is
   begin
      Put_MAC (Frame, 1, Header.Destination);
      Put_MAC (Frame, 7, Header.Source);
      Put_16 (Frame, 13, Header.Kind);
      Length := Natural'Max (Header_Length + Payload_Length, Min_Frame);
      for I in Header_Length + Payload_Length + 1 .. Length loop
         pragma Loop_Invariant (True);
         Frame (I) := 0;
      end loop;
   end Finish;

end Net_Ethernet;
