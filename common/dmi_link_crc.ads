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

--  The check of a frame of the link between the on-board and its DMIs
--  (DMI_Link_Frame): the CRC-32 of IEEE 802.3, the polynomial
--  16#04C11DB7# in its reflected form, the register preset to all ones
--  and inverted at the end; the check value of the nine characters
--  "123456789" is 16#CBF43926#. It finds every error of up to three bits
--  in a frame of the link's size and every burst of up to 32 bits; it
--  is not a safety code. Table driven, one table of 1 kB; pure, no state.

with Ada.Streams;
with Interfaces;

package DMI_Link_CRC
  with SPARK_Mode, Pure
is

   use type Interfaces.Unsigned_32;

   --  The register before the first byte
   Initial : constant Interfaces.Unsigned_32 := 16#FFFF_FFFF#;

   --  The register after Data, from Register (Initial for a new run):
   --  a check over several pieces is one Update after the other
   function Update (Register : Interfaces.Unsigned_32;
                    Data     : Ada.Streams.Stream_Element_Array)
     return Interfaces.Unsigned_32;

   --  The CRC-32 of a register after its last piece
   function Final (Register : Interfaces.Unsigned_32)
     return Interfaces.Unsigned_32 is (not Register);

   --  The CRC-32 of Data
   function CRC_32 (Data : Ada.Streams.Stream_Element_Array)
     return Interfaces.Unsigned_32 is (Final (Update (Initial, Data)));

end DMI_Link_CRC;
