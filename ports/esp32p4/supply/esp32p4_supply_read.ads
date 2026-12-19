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

--  The ESP32-P4's supply read and printed on UART0, nothing written: the
--  PMU's registers of the HP system's supply (the HP and LP system
--  regulators, the external DCDC's control, the power switches) with
--  their fields named, the eFuse's read data registers that hold the
--  calibration ESP-IDF reads for them and the chip's revision, and the
--  brown-out detector's registers. The addresses and fields are [TRM]
--  chapter 16 (PMU at 0x5011_5000, Registers 16.1, 16.5, 16.9 and the
--  summary of 16.7), chapter 26 (LP_ANA at 0x5011_3000) and, where the
--  manual has no drawing, ESP-IDF's soc/esp32p4 headers pmu_reg.h,
--  pmu_struct.h and efuse_struct.h (master of 2026-12-18) as
--  documentation. Every line begins with "supply: " and the phase.
package ESP32P4_Supply_Read is

   --  The PMU's supply registers, raw and by field
   procedure Show_PMU (Phase : String);

   --  The eFuse's read data registers of BLOCK1 (the MAC and system
   --  data, 0x5012_D044 .. 0x5012_D058), the revision and the active
   --  DBIAS fields by name; read only, the controller never written
   procedure Show_EFuse;

   --  The brown-out detector's registers (LP_ANA, 0x5011_3000)
   procedure Show_BOD (Phase : String);

end ESP32P4_Supply_Read;
