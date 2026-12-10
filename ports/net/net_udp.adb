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

package body Net_UDP
  with SPARK_Mode => On
is

   Protocol_UDP : constant := 17;

   --  The sum of the pseudo-header of a UDP datagram of Length bytes
   function Pseudo_Sum
     (Source, Destination : IPv4_T; Length : Unsigned_16) return Unsigned_16
   is
      Pseudo : Octets (1 .. 12) := (others => 0);
   begin
      Put_32 (Pseudo, 1, Source);
      Put_32 (Pseudo, 5, Destination);
      Pseudo (10) := Protocol_UDP;
      Put_16 (Pseudo, 11, Length);
      return Sum (Pseudo, 0);
   end Pseudo_Sum;

   procedure Parse
     (Data        : Octets;
      Source      : IPv4_T;
      Destination : IPv4_T;
      Header      : out Header_T;
      Verdict     : out Verdict_T)
   is
      F : constant Positive := Data'First;
      Length : Natural;
   begin
      Header := (others => <>);
      if Data'Length < Header_Length then
         Verdict := Too_Short;
         return;
      end if;
      Length := Natural (Get_16 (Data, F + 4));
      if Length /= Data'Length or else Length > Header_Length + Max_Payload
      then
         Verdict := Bad_Length;
         return;
      end if;
      if Get_16 (Data, F + 6) = 0 then
         Verdict := No_Checksum;
         return;
      end if;
      if Sum (Data, Pseudo_Sum (Source, Destination, Unsigned_16 (Length)))
        /= 16#FFFF#
      then
         Verdict := Bad_Checksum;
         return;
      end if;
      Header :=
        (Source_Port      => Get_16 (Data, F),
         Destination_Port => Get_16 (Data, F + 2),
         Payload_First    => F + Header_Length,
         Payload_Length   => Length - Header_Length);
      Verdict := Taken;
   end Parse;

   procedure Put
     (Data             : in out Octets;
      At_Index         : Positive;
      Source           : IPv4_T;
      Destination      : IPv4_T;
      Source_Port      : Unsigned_16;
      Destination_Port : Unsigned_16;
      Payload_Length   : Natural)
   is
      F : constant Positive := At_Index;
      Length : constant Unsigned_16 :=
        Unsigned_16 (Header_Length + Payload_Length);
      Field : Unsigned_16;
   begin
      Put_16 (Data, F, Source_Port);
      Put_16 (Data, F + 2, Destination_Port);
      Put_16 (Data, F + 4, Length);
      Put_16 (Data, F + 6, 0);
      Field := Checksum
        (Sum (Data (F .. F + Header_Length + Payload_Length - 1),
              Pseudo_Sum (Source, Destination, Length)));
      if Field = 0 then
         Field := 16#FFFF#;
      end if;
      Put_16 (Data, F + 6, Field);
   end Put;

end Net_UDP;
