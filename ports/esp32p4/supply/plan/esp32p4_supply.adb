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

package body ESP32P4_Supply is

   function Mask (Width : Natural) return Unsigned_32 is
     (Shift_Left (1, Width) - 1);

   function Field (Word : Unsigned_32; Low, Width : Natural)
     return Unsigned_32 is (Shift_Right (Word, Low) and Mask (Width));

   function With_Field (Word : Unsigned_32; Low, Width : Natural;
                        Value : Unsigned_32) return Unsigned_32 is
     ((Word and not Shift_Left (Mask (Width), Low))
      or Shift_Left (Value and Mask (Width), Low));

   function HP_DBIAS (Sys2, Sys4 : Unsigned_32) return Natural is
      Blk : constant Natural :=
        Natural (Field (Sys2, 11, 2)) * 100 + Natural (Field (Sys2, 8, 3));
      E   : constant Natural := Natural (Field (Sys4, 16, 4));
   begin
      if Blk >= 2 and then Blk /= 100 and then E /= 0 then
         return Natural'Min (E + 16, 31);
      end if;
      return 24;
   end HP_DBIAS;

   function DCM_VSET (Reg0 : Unsigned_32) return Natural is
     (Natural'Max (27, Natural (Field (Reg0, 9, 5))));

   --  The ROM's words as the chip showed them (2026-12-19)
   ROM_Reg0   : constant Unsigned_32 := 16#C667_7180#;
   ROM_Bias   : constant Unsigned_32 := 16#0050_0000#;
   ROM_Switch : constant Unsigned_32 := 16#0000_0001#;

   FB_Res_PD  : constant Unsigned_32 := 2**11;
   Done_Force : constant Unsigned_32 := 2**7;
   Requests   : constant Unsigned_32 := 16#F#;      --  bits 0 .. 3, WT
   --  compared: not the requests (write-triggers) nor CUR_ST (read-only)
   DCM_Bits   : constant Unsigned_32 := 16#0000_FFF0#;
   Sys_Trig   : constant Unsigned_32 := 2#110#;     --  SW_RST, DOWNLOAD
   FIB_Bit4   : constant Unsigned_32 := 2**25;      --  LP_FIB_SEL [28:21]

   function Steady (Bias : Unsigned_32) return Unsigned_32 is
     (With_Field (With_Field (Bias, 23, 2, 1), 25, 1, 1));

   function Judge (S : State_T) return Verdict_T is
   begin
      if Field (S.Reg0, 18, 1) = 0
        and then S.Bias = Steady (With_Field (ROM_Bias, 18, 5,
                                              Approved_VSET))
      then
         return Already_Switched;
      elsif S.Reg0 = ROM_Reg0 and then S.Bias = ROM_Bias
        and then S.Switch = ROM_Switch
        and then (S.DCM and 16#0FFF#) = 0
        and then Field (S.Sys_Ctrl, 21, 8) = 16#FF#
        and then HP_DBIAS (S.Sys2, S.Sys4) = Approved_DBIAS
        and then DCM_VSET (S.Reg0) = Approved_VSET
      then
        return Ready;
      end if;
      return Unexpected;
   end Judge;

   function Plan (S : State_T) return Steps_T is
      Reg0_1 : constant Unsigned_32 :=
        With_Field (S.Reg0, 27, 5, Unsigned_32 (Approved_DBIAS));
      DCM_FB : constant Unsigned_32 := (S.DCM or FB_Res_PD) and not Requests;
      DCM_On : constant Unsigned_32 :=
        (DCM_FB and not Done_Force and not Requests) or 1;
      Bias_V : constant Unsigned_32 :=
        With_Field (S.Bias, 18, 5, Unsigned_32 (Approved_VSET));
      Sys    : constant Unsigned_32 :=
        S.Sys_Ctrl and not FIB_Bit4 and not Sys_Trig;
      Full   : constant Unsigned_32 := 16#FFFF_FFFF#;
   begin
      return
        (1 => (PMU_Reg0, S.Reg0, Full, Reg0_1, 0),
         2 => (PMU_DCM, S.DCM, DCM_Bits, DCM_FB, 0),
         3 => (PMU_DCM, DCM_FB, DCM_Bits, DCM_On, 0),
         4 => (PMU_Switch, S.Switch, Full, S.Switch and not 3, 0),
         5 => (PMU_Bias, S.Bias, Full, Bias_V, 1000),
         6 => (LP_Sys, S.Sys_Ctrl, not Sys_Trig, Sys, 0),
         7 => (PMU_DCM, DCM_On and not 1, DCM_Bits,
               DCM_On and not (FB_Res_PD or Requests), 10),
         8 => (PMU_Reg0, Reg0_1, Full, With_Field (Reg0_1, 18, 1, 0), 0),
         9 => (PMU_Bias, Bias_V, Full, Steady (Bias_V), 0));
   end Plan;

end ESP32P4_Supply;
