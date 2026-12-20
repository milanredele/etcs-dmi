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

with System.Storage_Elements; use System.Storage_Elements;
with Interfaces;              use Interfaces;
with ESP32P4_Brownout;        use ESP32P4_Brownout;

package body ESP32P4_Brownout_Chip is

   FIB_Was    : Unsigned_32 := 0;
   Mode_1_Was : Unsigned_32 := 0;

   function Read (Address : Unsigned_32) return Unsigned_32 is
      Word : Unsigned_32
        with Import, Volatile,
             Address => To_Address (Integer_Address (Address));
   begin
      return Word;
   end Read;

   procedure Write (Address : Unsigned_32; Value : Unsigned_32) is
      Word : Unsigned_32
        with Import, Volatile,
             Address => To_Address (Integer_Address (Address));
   begin
      Word := Value;
   end Write;

   procedure Arm (Outcome : out Outcome_T) is
      Steps : Steps_T;
   begin
      FIB_Was := Read (FIB_Enable_Address);
      Mode_1_Was := Read (Mode_1_Address);
      case Judge (FIB_Was, Mode_1_Was) is
         when Already_Armed =>
            Outcome := Already_Armed;
         when Refused =>
            Outcome := Refused;
         when Ready =>
            Steps := Plan (FIB_Was, Mode_1_Was);
            Outcome := Armed;
            for I in 1 .. Steps.Count loop
               declare
                  S : constant Step_T := Steps.List (I);
               begin
                  if Read (S.Address) /= S.Before then
                     Outcome := Stopped;
                     exit;
                  end if;
                  Write (S.Address, S.Value);
                  if Read (S.Address) /= S.Value then
                     Outcome := Stopped;
                     exit;
                  end if;
               end;
            end loop;
      end case;
   end Arm;

   function FIB_Read return Unsigned_32 is (FIB_Was);
   function Mode_1_Read return Unsigned_32 is (Mode_1_Was);

end ESP32P4_Brownout_Chip;
