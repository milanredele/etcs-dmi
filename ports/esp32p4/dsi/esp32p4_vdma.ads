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

--  The panel's frame in the ESP32-P4's PSRAM and its way to the DSI
--  bridge, for the bare board, polled. Map_PSRAM writes the PSRAM's MMU
--  entries that place the first pages of the PSRAM at 0x4800_0000 (the
--  manual version 1.0 describes the MMU in 9.3.3 without registers: the
--  registers SPI_MEM_S_MMU_ITEM_INDEX / CONTENT at 0x5008_E380 / 37C,
--  by analogy with the flash's SPI_MEM_C pair of ESP-IDF's
--  spi_mem_c_reg.h at the PSRAM's MSPI base 0x5008_E000 of reg_base.h,
--  and the entry's bits SOC_MMU_PSRAM_VALID (11) and SOC_MMU_ACCESS_PSRAM
--  (10) of ESP-IDF's ext_mem_defs.h, Apache-2.0, read as documentation).
--  The PSRAM's controller is not brought up: the emulator needs none, the
--  board does. Start_Frame gives the frame to the VDMA (chapter 7, the
--  DesignWare AXI DMA at 0x5008_1000, 7.7.4: one block, from memory to
--  the bridge's input at 0x5010_5000 by the hardware handshake 0 of
--  Table 7.4-1, the VDMA the flow controller), repeated by auto reloading
--  at both ends with the words of ESP32P4_VDMA_Plan for the settings in
--  use (Use_Settings: Default_Settings unless a test sets others). The
--  fields' places of the channel's registers are the manual's lists
--  (Registers 7.3 to 7.27) put on the DesignWare layout (from memory).

with Interfaces;        use Interfaces;
with ESP32P4_VDMA_Plan; use ESP32P4_VDMA_Plan;

package ESP32P4_VDMA is

   PSRAM_Base : constant := 16#4800_0000#;

   --  The settings of the stream unless a test sets others: the board's
   --  and the emulator's (ESP32P4_PSRAM_Target.On_Chip)
   function Default_Settings return Settings_T;

   --  The settings the next Start_Frame writes, and those in use
   procedure Use_Settings (S : Settings_T);
   function Settings return Settings_T;

   procedure Map_PSRAM (Bytes : Natural);

   procedure Start_Frame (Source : Unsigned_32; Bytes : Natural;
                          Started : out Boolean);

   --  The channel disabled ([TRM] 7.5.7.2: CH1_EN written 0 with its write
   --  enable, then the enable bit polled until it falls)
   procedure Stop (Stopped : out Boolean);

   --  The block's done status (CH1_INTSTATUS0 [0]), raised unless the
   --  settings' Repeat is No_Status
   function Block_Done return Boolean;

   --  After a Block_Done: the status cleared, which lets the channel go on
   --  to the next frame when it stalls for it (By_Core)
   procedure Next_Frame (Running : out Boolean);

   --  The channel's enable bit (DMAC_CHEN0 [0])
   function Enabled return Boolean;

   --  DMAC_CHn_STATUS0_REG of the channel (Register 7.27, 0x130 + n): the
   --  size the previous block completed, which with No_Status reads the
   --  same in a running and in a standing stream
   function Channel_Status return Unsigned_32;

   --  DMAC_CHn_SAR0_REG of the channel (Register 7.8, 0x100 * n: "updated
   --  after each source transfer"), the stream's figure
   --  (ESP32P4_VDMA_Plan.Sample)
   function Source_Address return Unsigned_32;

   --  DMAC_CHEN0_REG and the channel's DMAC_CHn_INTSTATUS0_REG as read
   function Enables return Unsigned_32;
   function Interrupts return Unsigned_32;

end ESP32P4_VDMA;
