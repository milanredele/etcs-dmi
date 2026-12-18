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

end ESP32P4_PSRAM_Tuning;
