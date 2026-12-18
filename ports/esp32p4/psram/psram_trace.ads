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

--  The psram program's trace on UART0: the steps of ESP32P4_PSRAM.Start
--  (its Say), and the registers the bring-up depends on.

package PSRAM_Trace is

   --  The registers as they read: the clocks' and resets' of
   --  HP_SYS_CLKRST (SOC_CLK_CTRL0, PERI_CLK_CTRL00, HP_RST_EN0), MSPI0's
   --  SRAM_CLK and DATE, MSPI1's CMD, CTRL, CLOCK, USER and DATE
   procedure Registers;

   --  Text on a line; the registers after the controller's step
   procedure Say (Text : String);

end PSRAM_Trace;
