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

package body ESP32P4_PSRAM_Tuning is

   procedure Longest_Run (Counts : Counts_T;
                          Need   : Natural;
                          First  : out Natural;
                          Length : out Natural)
   is
      Run_First : Natural := Counts'First;
      Run       : Natural := 0;
   begin
      First := Counts'First;
      Length := 0;
      for I in Counts'Range loop
         if Counts (I) = Need then
            if Run = 0 then
               Run_First := I;
            end if;
            Run := Run + 1;
            if Run > Length then
               First := Run_First;
               Length := Run;
            end if;
         else
            Run := 0;
         end if;
      end loop;
   end Longest_Run;

   function Best_Phase (Counts : Counts_T) return Natural is
      First, Length : Natural;
   begin
      Longest_Run (Counts, 1, First, Length);
      return (if Length = 0 then Counts'First else First);
   end Best_Phase;

   function Best_Point (Counts : Counts_T; Need : Natural) return Natural is
      First, Length : Natural;
   begin
      Longest_Run (Counts, Need, First, Length);
      if Length <= 1 then
         return Counts'First;
      end if;
      return First + Length - 1 - Length / 2;
   end Best_Point;

   function Has_Margin (Counts : Counts_T;
                        Need   : Natural;
                        Chosen : Natural) return Boolean
   is
      First, Length : Natural;
   begin
      Longest_Run (Counts, Need, First, Length);
      return Length > 0
        and then Chosen >= First + Margin
        and then Chosen + Margin <= First + Length - 1;
   end Has_Margin;

   function Clock_Word (D : Positive) return Unsigned_32 is
   begin
      if D = 1 then
         return 2**31;
      end if;
      return Shift_Left (Unsigned_32 (D - 1), 16)
        or Shift_Left (Unsigned_32 (D / 2 - 1), 8)
        or Unsigned_32 (D - 1);
   end Clock_Word;

   --  A byte's lane (its two top bits) and field (its six low bits)
   function Lane (B : Unsigned_32) return Unsigned_32 is (Shift_Right (B, 6) and 3);
   function Low6 (B : Unsigned_32) return Unsigned_32 is (B and 63);

   function Beat_Origin (At_Offset : Unsigned_32; Beat : Unsigned_16) return Origin_T is
      Lo   : constant Unsigned_32 := Unsigned_32 (Beat) and 16#FF#;
      Hi   : constant Unsigned_32 := Shift_Right (Unsigned_32 (Beat), 8);
      Base : constant Unsigned_32 := At_Offset and not 16#3FFF#;
      W, K1 : Unsigned_32;
   begin
      if Lane (Lo) = 0 and then Lane (Hi) = 1 then
         W := Low6 (Lo);
         K1 := (Low6 (Hi) - W) and 63;
         return (True, Base or Shift_Left (K1, 8) or Shift_Left (W, 2));
      elsif Lane (Lo) = 2 and then Lane (Hi) = 3 then
         --  43 is the inverse of 3 modulo 64
         W := ((Low6 (Lo) - Field_Of (At_Offset, 14)) * 43) and 63;
         K1 := (Low6 (Hi) - Field_Of (At_Offset, 20) - 5 * W) and 63;
         return (True, Base or Shift_Left (K1, 8) or Shift_Left (W, 2) or 2);
      else
         return (False, 0);
      end if;
   end Beat_Origin;

   function Word_Origin (Word : Unsigned_32) return Origin_T is
      B0 : constant Unsigned_32 := Word and 16#FF#;
      B1 : constant Unsigned_32 := Shift_Right (Word, 8) and 16#FF#;
      B2 : constant Unsigned_32 := Shift_Right (Word, 16) and 16#FF#;
      B3 : constant Unsigned_32 := Shift_Right (Word, 24);
      W, K1, K2, K3 : Unsigned_32;
   begin
      if Lane (B0) /= 0 or else Lane (B1) /= 1 or else Lane (B2) /= 2
        or else Lane (B3) /= 3
      then
         return (False, 0);
      end if;
      W := Low6 (B0);
      K1 := (Low6 (B1) - W) and 63;
      K2 := (Low6 (B2) - 3 * W) and 63;
      K3 := (Low6 (B3) - 5 * W - K1) and 63;
      return (True, Shift_Left (K3, 20) or Shift_Left (K2, 14) or Shift_Left (K1, 8)
                    or Shift_Left (W, 2));
   end Word_Origin;

   function Guarded (Asked, Fallback : Rate_T; Mem_MHz : Natural) return Rate_T is
      type Below_T is array (1 .. 3) of Rate_T;
      Below : constant Below_T := (Step_Down, Fallback, Crystal);
   begin
      if Carried (MHz (Asked), Mem_MHz) then
         return Asked;
      end if;
      for R of Below loop
         if MHz (R) < MHz (Asked) and then Carried (MHz (R), Mem_MHz) then
            return R;
         end if;
      end loop;
      return Crystal;
   end Guarded;

end ESP32P4_PSRAM_Tuning;
