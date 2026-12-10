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

package body Net_IPv4
  with SPARK_Mode => On
is

   --  Don't fragment, the second bit of the flags
   Flag_DF : constant Unsigned_16 := 16#4000#;
   --  More fragments and the fragment offset
   Fragment_Bits : constant Unsigned_16 := 16#3FFF#;

   procedure Parse
     (Data : Octets; Header : out Header_T; Verdict : out Verdict_T)
   is
      F : constant Positive := Data'First;
      Head : Natural;
      Total : Natural;
   begin
      Header := (others => <>);
      if Data'Length < Header_Length then
         Verdict := Too_Short;
         return;
      end if;
      if Shift_Right (Data (F), 4) /= 4 then
         Verdict := Not_Version_4;
         return;
      end if;
      Head := 4 * Natural (Data (F) and 16#0F#);
      if Head < Header_Length or else Head > Data'Length then
         Verdict := Bad_Header_Length;
         return;
      end if;
      Total := Natural (Get_16 (Data, F + 2));
      if Total < Head or else Total > Data'Length then
         Verdict := Bad_Total_Length;
         return;
      end if;
      if Sum (Data (F .. F + Head - 1), 0) /= 16#FFFF# then
         Verdict := Bad_Checksum;
         return;
      end if;
      if (Get_16 (Data, F + 6) and Fragment_Bits) /= 0 then
         Verdict := Fragment;
         return;
      end if;
      Header :=
        (Source         => Get_32 (Data, F + 12),
         Destination    => Get_32 (Data, F + 16),
         Protocol       => Data (F + 9),
         Payload_First  => F + Head,
         Payload_Length => Total - Head);
      Verdict := Taken;
   end Parse;

   procedure Put
     (Data           : in out Octets;
      At_Index       : Positive;
      Source         : IPv4_T;
      Destination    : IPv4_T;
      Protocol       : Octet;
      Payload_Length : Natural;
      Identification : Unsigned_16)
   is
      F : constant Positive := At_Index;
   begin
      Data (F) := 16#45#;
      Data (F + 1) := 0;
      Put_16 (Data, F + 2, Unsigned_16 (Header_Length + Payload_Length));
      Put_16 (Data, F + 4, Identification);
      Put_16 (Data, F + 6, Flag_DF);
      Data (F + 8) := Time_To_Live;
      Data (F + 9) := Protocol;
      Put_16 (Data, F + 10, 0);
      Put_32 (Data, F + 12, Source);
      Put_32 (Data, F + 16, Destination);
      Put_16 (Data, F + 10,
              Checksum (Sum (Data (F .. F + Header_Length - 1), 0)));
   end Put;

end Net_IPv4;
