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

--  The plan of the ESP32-P4's supply switch from the HP system regulator
--  to the external DCDC, pure and tested on the host (obj/esp32p4_supply_
--  test): the sequence of ESP-IDF's rtc_clk_init for a chip above revision
--  3.01 (components/esp_hw_support/port/esp32p4/rtc_clk_init.c, master of
--  2026-12-18 and v5.5.4, the factory bootloader's) and the steady word of
--  pmu_init's PMU_HP_ACTIVE_ANALOG_CONFIG_DEFAULT (pmu_param.c), with the
--  DBIAS of get_act_hp_dbias (the eFuse's ACTIVE_HP_DBIAS + 16, at most
--  31) and HP_CALI_ACTIVE_DCM_VSET_DEFAULT 27 ("about 1.25v"). The fields
--  are [TRM] Registers 16.5 and 16.9 and ESP-IDF's pmu_reg.h. Only the
--  user's approved values (2026-12-19: DBIAS 22, DCM_VSET 27, the words
--  from the state the chip showed) pass the judgement: any other state is
--  refused, a switched one is recognised and left as it is.
with Interfaces; use Interfaces;

package ESP32P4_Supply
  with Pure
is

   PMU_Reg0   : constant := 16#5011_5028#;  --  PMU_HP_ACTIVE_HP_REGULATOR0
   PMU_Bias   : constant := 16#5011_5018#;  --  PMU_HP_ACTIVE_BIAS
   PMU_Switch : constant := 16#5011_510C#;  --  PMU_POWER_DCDC_SWITCH
   PMU_DCM    : constant := 16#5011_5204#;  --  PMU_DCM_CTRL
   LP_Sys     : constant := 16#5011_0008#;  --  LP_SYSTEM_REG_SYS_CTRL_REG

   --  The approved values (the user, 2026-12-19)
   Approved_DBIAS : constant := 22;
   Approved_VSET  : constant := 27;

   --  The field of Width bits at Low, and Word with it replaced
   function Field (Word : Unsigned_32; Low, Width : Natural)
     return Unsigned_32
     with Pre => Width in 1 .. 31 and then Low <= 31 - Width + 1;
   function With_Field (Word : Unsigned_32; Low, Width : Natural;
                        Value : Unsigned_32) return Unsigned_32
     with Pre => Width in 1 .. 31 and then Low <= 31 - Width + 1;

   --  ESP-IDF's get_act_hp_dbias from the eFuse's RD_MAC_SYS_2 (the
   --  block's version) and RD_MAC_SYS_4 (ACTIVE_HP_DBIAS [19:16]): the
   --  field + 16 at most 31 when the block's version is 2 or more and not
   --  100 and the field not 0, else the default 24
   function HP_DBIAS (Sys2, Sys4 : Unsigned_32) return Natural;

   --  ESP-IDF's DCM_VSET: HP_CALI_ACTIVE_DCM_VSET_DEFAULT (27), or the
   --  regulator's present voltage code (HP_DBIAS_VOL [13:9]) if larger
   function DCM_VSET (Reg0 : Unsigned_32) return Natural;

   --  The registers as read before the switch
   type State_T is record
      Reg0, Bias, Switch, DCM, Sys_Ctrl, Sys2, Sys4 : Unsigned_32 := 0;
   end record;

   type Verdict_T is
     (Ready,             --  the ROM's state, the approved values: switch
      Already_Switched,  --  the regulator off, the bias's steady word
      Unexpected);       --  anything else: nothing written

   function Judge (S : State_T) return Verdict_T;

   --  One write: the register, the word read before it (masked by
   --  Compare, the bits that are not write-triggers or read-only), the
   --  word written, then the wait in microseconds
   type Step_T is record
      Address, Before, Compare, Value : Unsigned_32 := 0;
      Wait_Us                         : Natural := 0;
   end record;
   type Steps_T is array (1 .. 9) of Step_T;

   --  The approved eight steps (the DCM's second as two writes): the
   --  DBIAS, the feedback's resistor forced off, the DCDC requested on,
   --  the switch's forces cleared, DCM_VSET and 1000 us, LP_FIB_SEL's bit
   --  4 cleared, the feedback released and 10 us, the regulator off, the
   --  bias's steady word
   function Plan (S : State_T) return Steps_T
     with Pre => Judge (S) = Ready;

end ESP32P4_Supply;
