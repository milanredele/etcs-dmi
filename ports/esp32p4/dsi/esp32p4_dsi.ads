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
      Command_Not_Sent, No_Answer);

   procedure Start_Clocks (DPI_Divider : Positive);

   procedure Setup_Bridge (T : Video_Timing_T);

   procedure Start_Host
     (T : Video_Timing_T; Lanes : Positive; Lane_Mbps : Positive;
      Ref_KHz : Positive; Result : out Status_T);

   procedure Send (P : Packet_T; Result : out Status_T);

   procedure Start_Video;

   --  The host's video pattern generator in place of the DPI stream, for
   --  a test of the panel without the bridge, the VDMA and the PSRAM:
   --  VID_MODE_CFG (Register 44.49, 0x38) VPG_EN [16] set, VPG_MODE [20]
   --  0 (colour bars), VPG_ORIENTATION [24] 0 (vertical in the panel's
   --  own frame); 44.4.2.3.1: white, yellow, cyan, green, magenta, red,
   --  blue, black
   procedure Show_Pattern;

   --  DSI_HOST_PHY_STATUS_REG (Register 44.82) as read last
   function PHY_Status return Unsigned_32;

   --  DSI_HOST_VERSION_REG (Register 44.39)
   function Host_Version return Unsigned_32;

   --  A register of the host, the bridge or the clocks as it reads now
   function Peek (Address : Unsigned_32) return Unsigned_32;

   --  The registers read for the reports on UART0 (Table 44.7-1, 44.7-2;
   --  Registers 12.10 to 12.12, 12.15, 12.16, 12.68)
   Host_CMD_Pkt_Status : constant := 16#500A_0074#;
   Host_Int_St0        : constant := 16#500A_00BC#;
   Host_Int_St1        : constant := 16#500A_00C0#;
   Host_Vid_Pkt_Status : constant := 16#500A_0168#;
   Host_Vid_Mode_Cfg   : constant := 16#500A_0038#;
   Bridge_FIFO_Status  : constant := 16#500A_0814#;
   Bridge_Int_Raw      : constant := 16#500A_0858#;
   Bridge_Int_Clr      : constant := 16#500A_0854#;
   Bridge_Version      : constant := 16#500A_0900#;
   Ref_Clk_Ctrl0       : constant := 16#500E_6024#;
   Ref_Clk_Ctrl1       : constant := 16#500E_6028#;
   Ref_Clk_Ctrl2       : constant := 16#500E_602C#;
   Peri_Clk_Ctrl02     : constant := 16#500E_6038#;
   Peri_Clk_Ctrl03     : constant := 16#500E_603C#;
   LP_HP_Clk_Ctrl      : constant := 16#5011_1040#;

   --  A DCS read of one byte (44.6.6, 44.4.2.2): the maximum return
   --  packet size 1 (data type 0x37), the DCS read without parameter
   --  (0x06) with the bus turned around to the panel (BTA_EN of
   --  PCKHDL_CFG), the answer from GEN_PLD_DATA once GEN_PLD_R_EMPTY
   --  [4] falls; No_Answer when it does not within the bound
   procedure DCS_Read (Command : Unsigned_8;
                       Value   : out Unsigned_8;
                       Result  : out Status_T);

   --  The bridge's raw interrupts cleared (Register 44.34)
   procedure Clear_Bridge_Interrupts;

   --  A test code's register of the D-PHY read back through the test
   --  interface (TESTDOUT [15:8] of PHY_TST_CTRL1, the DesignWare
   --  layout's place, from memory)
   function Read_Code (Code : Unsigned_8) return Unsigned_8;

end ESP32P4_DSI;
