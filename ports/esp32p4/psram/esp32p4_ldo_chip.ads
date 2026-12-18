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

--  The ESP32-P4's LDO channels on the chip: the PMU's two words of a
--  channel and the eFuse's trims read (the addresses of ESP32P4_LDO; the
--  eFuse's words EFUSE_RD_MAC_SYS_2_REG .. _4_REG at 0x5012_D04C ..
--  0x5012_D054, ESP-IDF's hw_ver3 efuse_reg.h and reg_base.h,
--  DR_REG_EFUSE_BASE 0x5012_D000), and a plan's words written. Set is
--  given only words ESP32P4_LDO.Plan accepted, the analog word first and
--  the switch second, as ESP-IDF's esp_ldo_acquire_channel orders them
--  (esp_hw_support/ldo/esp_ldo_regulator.c: adjust, owner, ripple
--  suppression, enable), then waits for the output to settle
--  (ESP_LDO_VOLTAGE_STABLE_DELAY_US 200 of Kconfig.ldo, here by the
--  system timer, not the core's rate).

with ESP32P4_LDO; use ESP32P4_LDO;

package ESP32P4_LDO_Chip is

   --  The channel's two PMU words as they are
   function Read (Channel : Channel_T) return Words_T;

   --  The eFuse's three words of the LDOs' trims
   function Fuses return Fuses_T;

   --  Channel to Millivolts and on, when ESP32P4_LDO.Plan accepts it from
   --  the words read now and gives exactly Approved (the words a person
   --  checked before the first write; Done True); nothing written
   --  otherwise. The words read back right after the write and after
   --  the wait
   procedure Set (Channel    : Channel_T;
                  Millivolts : Integer;
                  Approved   : Words_T;
                  Done       : out Boolean;
                  After_Write, After_Wait : out Words_T);

end ESP32P4_LDO_Chip;
