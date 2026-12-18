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

--  The ESP32-P4's four LDO channels VO1 .. VO4 as words of the PMU: the
--  arithmetic only, pure and tested on the host (obj/esp32p4_ldo_test);
--  ESP32P4_LDO_Chip reads and writes the registers. The manual (version
--  1.0) does not give these registers; the source is ESP-IDF (master of
--  2026-12-18, Apache-2.0, read as documentation):
--  components/esp_hal_pmu/esp32p4/include/hal/ldo_ll.h
--  (ldo_ll_voltage_to_dref_mul, ldo_ll_adjust_voltage, ldo_ll_set_owner,
--  ldo_ll_enable_ripple_suppression, ldo_ll_enable: the code's search,
--  the eFuse's trims and the fields written), the register layout of
--  components/soc/esp32p4/register/hw_ver3/soc/pmu_reg.h
--  (PMU_EXT_LDO_P0_0P1A_REG and its _ANA_REG ..., bits named below) and
--  efuse_reg.h (EFUSE_RD_MAC_SYS_2_REG .. _4_REG: LDO_VO1_DREF ..
--  LDO_VO4_C, BLK_VERSION_MAJOR / MINOR).
--
--  A wrong code can damage what the channel feeds: the code can make up
--  to 4.4 V. So every word is planned against the window of the device
--  on the channel of this kit (the schematic's nets: VO2 feeds
--  VDD_PSRAM_0 and _1, VO3 VDD_MIPI_DPHY; VO1 and VO4 feed nothing of
--  ours, the flash taking 3.3 V by R41): a request outside the window,
--  or a code whose output by the arithmetic falls outside it, is refused
--  and no word is given.

with Interfaces; use Interfaces;

package ESP32P4_LDO is

   pragma Pure;

   type Channel_T is range 1 .. 4;

   --  The PSRAM's supply on VO2: ESP-IDF's 1800 mV (Kconfig.ldo,
   --  ESP_LDO_VOLTAGE_PSRAM_1800_MV; 1900 mV in v5.5.1) with room for
   --  both and no more: decision: 1700 .. 1950 mV, inside a 1.8 V
   --  device's usual 1.62 .. 1.98 V (the PSRAM's data sheet not read)
   subtype PSRAM_Millivolts is Integer range 1_700 .. 1_950;

   --  The D-PHY's supply on VO3: 2500 mV by ESP-IDF's
   --  examples/peripherals/lcd/mipi_dsi (EXAMPLE_MIPI_DSI_PHY_PWR_LDO_*,
   --  "LDO_VO3 is connected to VDD_MIPI_DPHY"); decision: 2400 .. 2600
   subtype DPHY_Millivolts is Integer range 2_400 .. 2_600;

   --  The voltage's code: the reference's step and the multiplier
   type Dref_T is range 0 .. 15;
   type Mul_T is range 0 .. 7;

   --  The eFuse's three words that hold the LDOs' trims and the block
   --  version (EFUSE_RD_MAC_SYS_2_REG, _3_REG, _4_REG), as read
   type Fuses_T is record
      Sys_2, Sys_3, Sys_4 : Unsigned_32 := 0;
   end record;

   --  The channel's two PMU registers: PMU_EXT_LDO_xx_REG (the switch,
   --  the owner, the rail) and PMU_EXT_LDO_xx_ANA_REG (the code)
   type Words_T is record
      Ldo, Ana : Unsigned_32 := 0;
   end record;

   --  The channel's registers' addresses (ldo_ll.h's index_array
   --  {0, 3, 1, 4} into PMU.ext_ldo, eight bytes each from
   --  PMU_EXT_LDO_P0_0P1A_REG = DR_REG_PMU_BASE 0x5011_5000 + 0x1B8)
   function Ldo_Address (Channel : Channel_T) return Unsigned_32;
   function Ana_Address (Channel : Channel_T) return Unsigned_32;

   --  The output in mV x 80 000 of a code on a channel with the eFuse's
   --  trims (K, Vos, C for VO3 and VO4 when the block version is 1 or
   --  more; 1000, 0, 1000 otherwise): ldo_ll_voltage_to_dref_mul's sum
   function Output (Channel : Channel_T;
                    Dref    : Dref_T;
                    Mul     : Mul_T;
                    Fuses   : Fuses_T) return Long_Long_Integer;

   --  The code ESP-IDF chooses for Millivolts: the first nearest by
   --  Output, replaced by the eFuse's own code of VO1 or VO2 at 1800 mV
   --  when the block version is 1 or more and both fields are set
   procedure Code (Channel    : Channel_T;
                   Millivolts : Integer;
                   Fuses      : Fuses_T;
                   Dref       : out Dref_T;
                   Mul        : out Mul_T);

   --  Whether Millivolts is inside the window of the channel's device
   --  (none for VO1 and VO4)
   function In_Window (Channel : Channel_T; Millivolts : Integer)
     return Boolean;

   --  The words that set Channel to Millivolts and switch it on, from
   --  the words read before (their other bits kept): ANA's dref
   --  (31:28) and mul (25:23) and en_vdet (26) set; LDO's tieh (14)
   --  cleared (the output Vref x mul, not the 3.3 V rail), force_tieh_sel
   --  (7) set (the software the owner), tieh_sel (11:9) 0, xpd (8) set.
   --  Accepted False, and Words the words read, when the request or the
   --  code's output (Output / 80 000) is outside the window; Expected
   --  the code's output in mV
   procedure Plan (Channel    : Channel_T;
                   Millivolts : Integer;
                   Fuses      : Fuses_T;
                   Before     : Words_T;
                   Words      : out Words_T;
                   Expected   : out Integer;
                   Accepted   : out Boolean);

   --  Whether the channel is switched on by its LDO word (xpd, bit 8)
   function Switched_On (Ldo : Unsigned_32) return Boolean is
     ((Ldo and 16#100#) /= 0);

   --  The code held by an ANA word
   function Dref_Of (Ana : Unsigned_32) return Dref_T is
     (Dref_T (Shift_Right (Ana, 28) and 16#F#));
   function Mul_Of (Ana : Unsigned_32) return Mul_T is
     (Mul_T (Shift_Right (Ana, 23) and 16#7#));

end ESP32P4_LDO;
