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

with ESP32P4_Board;  use ESP32P4_Board;
with ESP32P4_Supply; use ESP32P4_Supply;
with Interfaces;     use Interfaces;
with System.Machine_Code;
with System.Storage_Elements;

package body ESP32P4_Supply_Chip is

   EFuse_Sys2 : constant := 16#5012_D04C#;
   EFuse_Sys4 : constant := 16#5012_D054#;

   function Reg (Address : Unsigned_32) return Unsigned_32 is
      R : Unsigned_32
        with Import, Volatile,
             Address => System.Storage_Elements.To_Address
                          (System.Storage_Elements.Integer_Address (Address));
   begin
      return R;
   end Reg;

   procedure Set (Address : Unsigned_32; Value : Unsigned_32) is
      R : Unsigned_32
        with Import, Volatile,
             Address => System.Storage_Elements.To_Address
                          (System.Storage_Elements.Integer_Address (Address));
   begin
      R := Value;
   end Set;

   --  At least Us microseconds: counted in cycles of a 400 MHz core, so
   --  ten times as long on the crystal the ROM leaves
   procedure Wait_Us (Us : Natural) is
      Start, Now : Unsigned_32;
   begin
      System.Machine_Code.Asm
        ("csrr %0, mcycle", Outputs => Unsigned_32'Asm_Output ("=r", Start),
         Volatile => True);
      loop
         System.Machine_Code.Asm
           ("csrr %0, mcycle", Outputs => Unsigned_32'Asm_Output ("=r", Now),
            Volatile => True);
         exit when Now - Start >= Unsigned_32 (Us) * 400;
      end loop;
   end Wait_Us;

   procedure Switch (Outcome : out Outcome_T) is
      S : constant State_T :=
        (Reg0 => Reg (PMU_Reg0), Bias => Reg (PMU_Bias),
         Switch => Reg (PMU_Switch), DCM => Reg (PMU_DCM),
         Sys_Ctrl => Reg (LP_Sys), Sys2 => Reg (EFuse_Sys2),
         Sys4 => Reg (EFuse_Sys4));
      V : constant Verdict_T := Judge (S);
      Read, Written : Unsigned_32;
      DCM_Cur_St    : constant Unsigned_32 := 16#00FF_0000#;
   begin
      Put_Line ("supply: switch: read reg0 " & Hex (S.Reg0) & " bias "
                & Hex (S.Bias) & " dcdc switch " & Hex (S.Switch) & " dcm "
                & Hex (S.DCM) & " lp sys ctrl " & Hex (S.Sys_Ctrl)
                & ", hp dbias " & Image (Unsigned_64 (HP_DBIAS (S.Sys2, S.Sys4)))
                & " dcm vset " & Image (Unsigned_64 (DCM_VSET (S.Reg0)))
                & ": " & Verdict_T'Image (V));
      case V is
         when Already_Switched =>
            Outcome := Already_Switched;
            return;
         when Unexpected =>
            Outcome := Refused;
            return;
         when Ready =>
            null;
      end case;
      declare
         P : constant Steps_T := Plan (S);
      begin
         for I in P'Range loop
            Read := Reg (P (I).Address);
            if (Read and P (I).Compare) /= (P (I).Before and P (I).Compare)
            then
               Put_Line ("supply: switch: step " & Image (Unsigned_64 (I))
                         & " @" & Hex (P (I).Address) & " read "
                         & Hex (Read) & ", expected " & Hex (P (I).Before)
                         & ": stopped, nothing more written");
               Outcome := Stopped;
               return;
            end if;
            if I = 8 then
               --  the line before the regulator goes off is out first
               Put_Line ("supply: switch: the regulator off next");
               Wait_Us (20_000);
            end if;
            --  the value just read with only the plan's fields changed:
            --  DCM_CTRL's read-only DCM_CUR_ST [23:16] as read now
            Written := P (I).Value;
            if P (I).Address = PMU_DCM then
               Written := (Written and not DCM_Cur_St) or (Read and DCM_Cur_St);
            end if;
            Set (P (I).Address, Written);
            Wait_Us (P (I).Wait_Us);
            Put_Line ("supply: switch: step " & Image (Unsigned_64 (I))
                      & " @" & Hex (P (I).Address) & " read " & Hex (Read)
                      & " wrote " & Hex (Written) & " now "
                      & Hex (Reg (P (I).Address)));
         end loop;
      end;
      Outcome := Switched;
   end Switch;

end ESP32P4_Supply_Chip;
