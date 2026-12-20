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

with ESP32P4_Board;     use ESP32P4_Board;
with Interfaces;        use Interfaces;
with System.Storage_Elements;

package body ESP32P4_Supply_Read is

   PMU    : constant := 16#5011_5000#;
   LP_Ana : constant := 16#5011_3000#;
   EFuse  : constant := 16#5012_D000#;

   function Reg (Address : Unsigned_32) return Unsigned_32 is
      R : Unsigned_32
        with Import, Volatile,
             Address => System.Storage_Elements.To_Address
                          (System.Storage_Elements.Integer_Address (Address));
   begin
      return R;
   end Reg;

   --  The field of Width bits at bit Low of Word, as a decimal number
   function Field (Word : Unsigned_32; Low, Width : Natural) return String
   is (Image (Unsigned_64 (Shift_Right (Word, Low)
                           and (Shift_Left (1, Width) - 1))));

   procedure Raw (Phase, Name : String; Address : Unsigned_32) is
   begin
      Put_Line ("supply: " & Phase & " " & Name & " @" & Hex (Address)
                & " = " & Hex (Reg (Address)));
   end Raw;

   procedure Show_PMU (Phase : String) is
      Bias   : constant Unsigned_32 := Reg (PMU + 16#18#);
      Reg0   : constant Unsigned_32 := Reg (PMU + 16#28#);
      LP0    : constant Unsigned_32 := Reg (PMU + 16#9C#);
      Dig    : constant Unsigned_32 := Reg (PMU + 16#00#);
      Switch : constant Unsigned_32 := Reg (PMU + 16#10C#);
      DCM    : constant Unsigned_32 := Reg (PMU + 16#204#);
   begin
      Raw (Phase, "HP_ACTIVE_DIG_POWER", PMU + 16#00#);
      Raw (Phase, "HP_ACTIVE_HP_CK_POWER", PMU + 16#14#);
      Raw (Phase, "HP_ACTIVE_BIAS", PMU + 16#18#);
      Raw (Phase, "HP_ACTIVE_HP_REGULATOR0", PMU + 16#28#);
      Raw (Phase, "HP_ACTIVE_HP_REGULATOR1", PMU + 16#2C#);
      Raw (Phase, "HP_SLEEP_DIG_POWER", PMU + 16#68#);
      Raw (Phase, "HP_SLEEP_BIAS", PMU + 16#80#);
      Raw (Phase, "HP_SLEEP_HP_REGULATOR0", PMU + 16#90#);
      Raw (Phase, "HP_SLEEP_LP_REGULATOR0", PMU + 16#9C#);
      Raw (Phase, "LP_SLEEP_LP_REGULATOR0", PMU + 16#B4#);
      Raw (Phase, "LP_SLEEP_BIAS", PMU + 16#C8#);
      Raw (Phase, "POWER_PD_TOP_CNTL", PMU + 16#F4#);
      Raw (Phase, "POWER_PD_HPMEM_CNTL", PMU + 16#FC#);
      Raw (Phase, "POWER_DCDC_SWITCH", PMU + 16#10C#);
      Raw (Phase, "POR_STATUS", PMU + 16#158#);
      Raw (Phase, "RF_PWC", PMU + 16#15C#);
      Raw (Phase, "HP_REGULATOR_CFG", PMU + 16#1A0#);
      Raw (Phase, "MAIN_STATE", PMU + 16#1A4#);
      Raw (Phase, "PWR_STATE", PMU + 16#1A8#);
      Raw (Phase, "DCM_CTRL", PMU + 16#204#);
      Raw (Phase, "DATE", PMU + 16#3FC#);
      Put_Line ("supply: " & Phase & " bias: dcm_vset " & Field (Bias, 18, 5)
                & " dcm_mode " & Field (Bias, 23, 2)
                & " xpd_bias " & Field (Bias, 25, 1)
                & " dbg_atten " & Field (Bias, 26, 4)
                & " pd_cur " & Field (Bias, 30, 1)
                & " bias_sleep " & Field (Bias, 31, 1));
      Put_Line ("supply: " & Phase & " hp regulator0: dbias "
                & Field (Reg0, 27, 5)
                & " xpd " & Field (Reg0, 18, 1)
                & " dbias_sel " & Field (Reg0, 14, 1)
                & " hp_dbias_vol " & Field (Reg0, 9, 5)
                & " lp_dbias_vol " & Field (Reg0, 4, 5)
                & " slp_logic_dbias " & Field (Reg0, 23, 4)
                & " slp_mem_dbias " & Field (Reg0, 19, 4));
      Put_Line ("supply: " & Phase & " lp regulator0 (hp_sleep): dbias "
                & Field (LP0, 27, 5) & " xpd " & Field (LP0, 22, 1)
                & " slp_dbias " & Field (LP0, 23, 4)
                & " slp_xpd " & Field (LP0, 21, 1));
      Put_Line ("supply: " & Phase & " dcdc: switch_pd_en "
                & Field (Dig, 21, 1)
                & " force_pu " & Field (Switch, 0, 1)
                & " force_pd " & Field (Switch, 1, 1)
                & " dcm_ctrl done_force " & Field (DCM, 7, 1)
                & " on_force_pu " & Field (DCM, 8, 1)
                & " on_force_pd " & Field (DCM, 9, 1)
                & " fb_res_force_pu " & Field (DCM, 10, 1)
                & " fb_res_force_pd " & Field (DCM, 11, 1));
   end Show_PMU;

   procedure Show_EFuse is
      Sys2 : constant Unsigned_32 := Reg (EFuse + 16#4C#);
      Sys4 : constant Unsigned_32 := Reg (EFuse + 16#54#);
      Sys5 : constant Unsigned_32 := Reg (EFuse + 16#58#);
   begin
      for Offset in Unsigned_32 range 0 .. 13 loop
         Raw ("efuse", "RD_" & (if Offset < 6 then "MAC_SYS_"
                                 & Image (Unsigned_64 (Offset))
                                 else "SYS_PART1_DATA"
                                 & Image (Unsigned_64 (Offset - 6))),
              EFuse + 16#44# + 4 * Offset);
      end loop;
      Put_Line ("supply: efuse wafer_version_minor " & Field (Sys2, 0, 4)
                & " major_lo " & Field (Sys2, 4, 2)
                & " major_hi " & Field (Sys2, 23, 1)
                & " blk_version_minor " & Field (Sys2, 8, 3)
                & " blk_version_major " & Field (Sys2, 11, 2)
                & " pkg_version " & Field (Sys2, 20, 3)
                & " psram_cap " & Field (Sys2, 13, 3)
                & " temp " & Field (Sys2, 16, 2));
      Put_Line ("supply: efuse active_hp_dbias " & Field (Sys4, 16, 4)
                & " active_lp_dbias " & Field (Sys4, 20, 4)
                & " dslp_dbg " & Field (Sys4, 28, 4)
                & " dslp_lp_dbias " & Field (Sys5, 0, 5)
                & " lp_dcdc_dbias_vol_gap " & Field (Sys5, 5, 5)
                & " pvt_400m_bias " & Field (Sys5, 11, 5)
                & " pvt_40m_bias " & Field (Sys5, 16, 5));
   end Show_EFuse;

   procedure Show_BOD (Phase : String) is
   begin
      Raw (Phase, "LP_ANA_BOD_MODE0_CNTL", LP_Ana + 16#00#);
      Raw (Phase, "LP_ANA_BOD_MODE1_CNTL", LP_Ana + 16#04#);
      Raw (Phase, "LP_ANA_VDD_SOURCE_CNTL", LP_Ana + 16#08#);
      Raw (Phase, "LP_ANA_VDDBAT_BOD_CNTL", LP_Ana + 16#0C#);
      --  fib_enable (ESP-IDF v5.5.4, lp_analog_peri_struct.h of hw_ver3:
      --  its bit 1 gates the brown-out's reset; 0xFFFFFFFF at the reset)
      Raw (Phase, "LP_ANA_FIB_ENABLE", LP_Ana + 16#1C#);
      Raw (Phase, "LP_ANA_INT_RAW", LP_Ana + 16#20#);
   end Show_BOD;

end ESP32P4_Supply_Read;
