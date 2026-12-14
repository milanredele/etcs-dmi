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

--  The ESP32-P4's MIPI DSI host, bridge and D-PHY (the technical
--  reference manual version 1.0, chapter 44) for the bare board: polled,
--  no interrupt, every wait bounded. The registers only: the arithmetic
--  (the PLL, the porches in the units the registers want, the packets)
--  is ESP32P4_DSI_Timing's, tested on the host. Entry points, in the
--  order of 44.6: Start_Clocks (Registers 12.6, 12.7, 12.15, 12.16: the
--  bus clocks, the D-PHY's configuration and reference clocks, the DPI
--  clock), Setup_Bridge (44.6.1: the colour, the DPI timing, the frame's
--  size, the VDMA as the flow controller; the bridge and its DPI stream
--  left off), Start_Host (44.6.3 with 44.6.2: the lanes, the timing,
--  the D-PHY's PLL by test codes, its lock and stop states, the host out
--  of shutdown, in command mode), then any number of Send (44.6.6: a DCS
--  write through the generic interface, in low power), then Start_Video
--  (the host in video mode, the bridge and its DPI stream on: the frame
--  is read by the VDMA, which the caller has started). Last_Status says
--  where a step stopped. The base addresses: the host's of Table 9.3-2
--  (0x500A_0000), the bridge's from ESP-IDF's reg_base.h
--  (DR_REG_DSI_BRG_BASE, 0x500A_0800: the table gives the host's window
--  only), the fields' places of the bridge from ESP-IDF's
--  mipi_dsi_bridge_struct.h (Apache-2.0, read as documentation), those of
--  the host put from memory on the DesignWare layout (the manual lists
--  its fields in the order of their bits, without widths: each place is
--  marked where it is written, and on the board's list in README.md).
--  Not written, the board's: the LDO VO3 that feeds the D-PHY
--  (VDD_MIPI_DPHY, 2.5 V: the PMU's registers, not read), the panel's
--  reset and backlight (over I2C on this kit).

with Interfaces; use Interfaces;
with ESP32P4_DSI_Timing; use ESP32P4_DSI_Timing;

package ESP32P4_DSI is

   type Status_T is
     (OK, PLL_Not_Valid, PLL_No_Lock, No_Stop_State, Command_FIFO_Full,
      Command_Not_Sent);

   procedure Start_Clocks (DPI_Divider : Positive);

   procedure Setup_Bridge (T : Video_Timing_T);

   procedure Start_Host
     (T : Video_Timing_T; Lanes : Positive; Lane_Mbps : Positive;
      Ref_KHz : Positive; Result : out Status_T);

   procedure Send (P : Packet_T; Result : out Status_T);

   procedure Start_Video;

   --  DSI_HOST_PHY_STATUS_REG (Register 44.82) as read last
   function PHY_Status return Unsigned_32;

   --  DSI_HOST_VERSION_REG (Register 44.39)
   function Host_Version return Unsigned_32;

end ESP32P4_DSI;
