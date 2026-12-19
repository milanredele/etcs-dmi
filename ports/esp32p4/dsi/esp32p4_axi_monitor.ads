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

--  The AXI performance monitor ([TRM] chapter 24, base 0x500A_8000 by
--  ESP-IDF's reg_base.h) on the panel's stream, for the display's test
--  variants axi and axi80: its two units on the PSRAM's port and on one
--  of the VDMA's masters (Table 24.5-3: 7 psram, 2 vdma_mst1, 3
--  vdma_mst2), each counting the reads' outstanding maximum, address
--  channel latency, transaction latency and data channel latency (Table
--  24.5-1 metrics 2, 4, 8, 6; result: minimum [15:0], maximum [31:16])
--  and either the average bandwidth (metrics 10 and 11, every 256th
--  cycle and beat, 24.7.2) or the instantaneous one (metrics 14 and 15,
--  the last four windows, 24.7.3). The bit positions the drawings do not
--  give in text are ESP-IDF's soc/esp32p4/register/hw_ver3/soc/
--  axi_perf_mon_reg.h (master of 2026-12-19). Also the bus matrix's
--  arbitration registers as found ([TRM] 22, HP_SYSTEM_ICM at
--  0x500A_4000). Only the monitor's own registers and its clock
--  (HP_SYS_CLKRST_AXI_PERF_MON_CLKRST_CTRL0_REG bit 0, Register 12.58)
--  are written.
package ESP32P4_AXI_Monitor is

   --  The monitor's clock on and the bus matrix's registers printed
   procedure Start;

   type Pass_T is (Average, Instant);

   --  One pass of Ms milliseconds over the PSRAM's port (unit 0) and the
   --  VDMA's master Master (unit 1, 1 or 2), the stream polled meanwhile
   --  by ESP32P4_Display.Measure (the VDMA served unless Serve is False);
   --  the counters printed after it with the frames, vsyncs and underruns
   --  of the same window
   procedure Pass (Kind : Pass_T; Master : Positive; Ms : Natural;
                   Serve : Boolean := True);

end ESP32P4_AXI_Monitor;
