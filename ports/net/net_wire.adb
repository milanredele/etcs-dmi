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

package body Net_Wire
  with SPARK_Mode => On
is

   function Get_16 (Data : Octets; At_Index : Positive) return Unsigned_16
   is (Shift_Left (Unsigned_16 (Data (At_Index)), 8)
       or Unsigned_16 (Data (At_Index + 1)));

   function Get_32 (Data : Octets; At_Index : Positive) return Unsigned_32
   is (Shift_Left (Unsigned_32 (Data (At_Index)), 24)
       or Shift_Left (Unsigned_32 (Data (At_Index + 1)), 16)
       or Shift_Left (Unsigned_32 (Data (At_Index + 2)), 8)
       or Unsigned_32 (Data (At_Index + 3)));

   function Get_MAC (Data : Octets; At_Index : Positive) return MAC_T is
     (Data (At_Index), Data (At_Index + 1), Data (At_Index + 2),
      Data (At_Index + 3), Data (At_Index + 4), Data (At_Index + 5));

   procedure Put_16
     (Data : in out Octets; At_Index : Positive; Value : Unsigned_16) is
   begin
      Data (At_Index) := Octet (Shift_Right (Value, 8));
      Data (At_Index + 1) := Octet (Value and 16#FF#);
   end Put_16;

   procedure Put_32
     (Data : in out Octets; At_Index : Positive; Value : Unsigned_32) is
   begin
      Data (At_Index) := Octet (Shift_Right (Value, 24));
      Data (At_Index + 1) := Octet (Shift_Right (Value, 16) and 16#FF#);
      Data (At_Index + 2) := Octet (Shift_Right (Value, 8) and 16#FF#);
      Data (At_Index + 3) := Octet (Value and 16#FF#);
   end Put_32;

   procedure Put_MAC (Data : in out Octets; At_Index : Positive; MAC : MAC_T)
   is
   begin
      for I in MAC'Range loop
         pragma Loop_Invariant (True);
         Data (At_Index + I - 1) := MAC (I);
      end loop;
   end Put_MAC;

   function Sum (Data : Octets; Initial : Unsigned_16) return Unsigned_16 is
      Total : Unsigned_32 := Unsigned_32 (Initial);
      Word : Unsigned_32;
   begin
      for I in Data'Range loop
         pragma Loop_Invariant (Total <= 16#FFFF#);
         if (I - Data'First) mod 2 = 0 then
            Word := Shift_Left (Unsigned_32 (Data (I)), 8);
         else
            Word := Unsigned_32 (Data (I));
         end if;
         Total := Total + Word;
         Total := (Total and 16#FFFF#) + Shift_Right (Total, 16);
      end loop;
      return Unsigned_16 (Total);
   end Sum;

end Net_Wire;
