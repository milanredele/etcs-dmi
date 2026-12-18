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

with System;                  use System;
with System.Storage_Elements; use System.Storage_Elements;
with ESP32P4_Board;
with ESP32P4_PSRAM_Target;

package body ESP32P4_PSRAM is

   --  reg_base.h (hw_ver3): DR_REG_PSRAM_MSPI0_BASE, _MSPI1_BASE,
   --  DR_REG_HP_SYS_CLKRST_BASE, DR_REG_IOMUX_MSPI_PIN_BASE
   MSPI0  : constant := 16#5008_E000#;
   MSPI1  : constant := 16#5008_F000#;
   CLKRST : constant := 16#500E_6000#;
   IOMUX  : constant := 16#500E_1200#;

   --  hp_sys_clkrst_reg.h
   SOC_CLK_CTRL0  : constant := CLKRST + 16#14#;
   PERI_CLK_CTRL00 : constant := CLKRST + 16#30#;
   HP_RST_EN0     : constant := CLKRST + 16#C0#;

   --  spi_mem_s_reg.h (MSPI0, the AXI side)
   CTRL1         : constant := MSPI0 + 16#0C#;
   CACHE_FCTRL   : constant := MSPI0 + 16#3C#;
   CACHE_SCTRL   : constant := MSPI0 + 16#40#;
   SRAM_CMD      : constant := MSPI0 + 16#44#;
   SRAM_DRD_CMD  : constant := MSPI0 + 16#48#;
   SRAM_DWR_CMD  : constant := MSPI0 + 16#4C#;
   SRAM_CLK      : constant := MSPI0 + 16#50#;
   SMEM_DDR      : constant := MSPI0 + 16#D8#;
   SMEM_ECC_CTRL : constant := MSPI0 + 16#174#;
   TIMING_CALI   : constant := MSPI0 + 16#180#;
   SMEM_TIMING_CALI : constant := MSPI0 + 16#190#;
   SMEM_AC       : constant := MSPI0 + 16#1A0#;
   MMU_CONTENT   : constant := MSPI0 + 16#37C#;
   MMU_INDEX     : constant := MSPI0 + 16#380#;

   --  spi1_mem_s_reg.h (MSPI1, the command side)
   S1_CLOCK : constant := MSPI1 + 16#14#;
   S1_DDR   : constant := MSPI1 + 16#D4#;
   S1_CMD   : constant := MSPI1 + 16#00#;
   S1_ADDR  : constant := MSPI1 + 16#04#;
   S1_CTRL  : constant := MSPI1 + 16#08#;
   S1_USER  : constant := MSPI1 + 16#18#;
   S1_USER1 : constant := MSPI1 + 16#1C#;
   S1_USER2 : constant := MSPI1 + 16#20#;
   S1_MOSI_DLEN : constant := MSPI1 + 16#24#;
   S1_MISO_DLEN : constant := MSPI1 + 16#28#;
   S1_MISC  : constant := MSPI1 + 16#34#;
   S1_W0    : constant := MSPI1 + 16#58#;

   --  The reads of CMD a command may take: decision: 100 000, some
   --  milliseconds at the crystal's rate, a command at 20 MHz takes a few
   --  microseconds
   Command_Limit : constant := 100_000;

   --  The DLL's timing calibration of both MSPIs ([PL]
   --  psram_ctrlr_ll_enable_dll), which ESP-IDF sets at every rate
   Use_DLL : constant Boolean := False;

   function Reg (Address : Unsigned_32) return Unsigned_32 is
      Word : Unsigned_32
        with Import, Volatile, Address => To_Address (Integer_Address (Address));
   begin
      return Word;
   end Reg;

   procedure Set (Address : Unsigned_32; Value : Unsigned_32) is
      Word : Unsigned_32
        with Import, Volatile, Address => To_Address (Integer_Address (Address));
   begin
      Word := Value;
   end Set;

   --  Bits Low .. Low + Width - 1 of the register to Value, the rest kept
   procedure Field (Address : Unsigned_32;
                    Low     : Natural;
                    Width   : Natural;
                    Value   : Unsigned_32)
   is
      Mask : constant Unsigned_32 := Shift_Left (Shift_Left (1, Width) - 1, Low);
   begin
      Set (Address, (Reg (Address) and not Mask)
                    or (Shift_Left (Value, Low) and Mask));
   end Field;

   function Peek (Address : Unsigned_32) return Unsigned_32 renames Reg;

   procedure Tell (Text : String) is
   begin
      --  in two pieces: no frame of dynamic size
      if Talk_Steps then
         ESP32P4_Board.Put ("psram: ");
         ESP32P4_Board.Put_Line (Text);
      end if;
   end Tell;

   Digits_16 : constant String := "0123456789abcdef";

   function Hex4 (V : Unsigned_16) return String;

   function Hex8 (V : Unsigned_32) return String is
     (Hex4 (Unsigned_16 (Shift_Right (V, 16))) & Hex4 (Unsigned_16 (V and 16#FFFF#)));

   function Hex4 (V : Unsigned_16) return String is
     ((1 => Digits_16 (Natural (Shift_Right (V, 12)) + 1),
       2 => Digits_16 (Natural (Shift_Right (V, 8) and 15) + 1),
       3 => Digits_16 (Natural (Shift_Right (V, 4) and 15) + 1),
       4 => Digits_16 (Natural (V and 15) + 1)));

   --  The ROM's SPI command (opi_flash.h, esp_rom_spi_cmd_t), its
   --  pointers to words of ours
   type Spi_Cmd_T is record
      Cmd          : Unsigned_16;
      Cmd_Bit_Len  : Unsigned_16;
      Addr         : System.Address;
      Addr_Bit_Len : Unsigned_32;
      Tx_Data      : System.Address;
      Tx_Bit_Len   : Unsigned_32;
      Rx_Data      : System.Address;
      Rx_Bit_Len   : Unsigned_32;
      Dummy_Bit_Len : Unsigned_32;
   end record with Convention => C;

   --  The ROM's (esp32p4.rom.ld: 0x4FC0_0110, 0x4FC0_0108, 0x4FC0_010C)
   procedure ROM_Set_Op_Mode (Spi_Num : Integer; Mode : Integer)
     with Import, Convention => C, External_Name => "esp_rom_spi_set_op_mode";
   procedure ROM_Cmd_Config (Spi_Num : Integer; Cmd : Spi_Cmd_T)
     with Import, Convention => C, External_Name => "esp_rom_spi_cmd_config";

   --  esp_rom_spiflash.h: ESP_ROM_SPIFLASH_OPI_DTR_MODE; the PSRAM's
   --  command side is MSPI 3 ([PL] PSRAM_CTRLR_LL_MSPI_ID_3), its chip
   --  select the second ([PL] cs_mask 1 << 1)
   OPI_DTR  : constant := 7;
   Cmd_Spi  : constant := 3;
   CS_PSRAM : constant := 2;

   --  [PS]: the device's commands of 16 bits and their dummy bits at the
   --  20 MHz rate (the "else" branch of the speeds)
   Reg_Read    : constant := 16#4040#;
   Reg_Write   : constant := 16#C0C0#;
   Sync_Read   : constant := 16#0000#;
   Sync_Write  : constant := 16#8080#;
   Rd_Dummy     : constant := 2 * (10 - 1);
   Rd_Reg_Dummy : constant := 2 * (5 - 1);
   Wr_Dummy     : constant := 2 * (5 - 1);

   --  One command to the device through the ROM: 32-bit address, Tx_Bits
   --  of Tx out (little-endian bytes), Rx_Bits into Rx
   procedure Command (Cmd     : Unsigned_16;
                      Addr    : Unsigned_32;
                      Dummy   : Unsigned_32;
                      Tx      : Unsigned_32;
                      Tx_Bits : Unsigned_32;
                      Rx      : out Unsigned_32;
                      Rx_Bits : Unsigned_32)
   is
      A : aliased Unsigned_32 := Addr;
      T : aliased Unsigned_32 := Tx;
      R : aliased Unsigned_32 := 0;
      C : constant Spi_Cmd_T :=
        (Cmd => Cmd, Cmd_Bit_Len => 16,
         Addr => A'Address, Addr_Bit_Len => 32,
         Tx_Data => (if Tx_Bits = 0 then Null_Address else T'Address),
         Tx_Bit_Len => Tx_Bits,
         Rx_Data => (if Rx_Bits = 0 then Null_Address else R'Address),
         Rx_Bit_Len => Rx_Bits,
         Dummy_Bit_Len => Dummy);
   begin
      Rx := 0;
      --  after a command that did not end the controller is busy: the
      --  ROM's configuration would wait for it for ever
      if Timeouts > 0 then
         return;
      end if;
      Tell ("command " & Hex4 (Cmd) & " at " & Hex4 (Unsigned_16 (Addr)));
      ROM_Set_Op_Mode (Cmd_Spi, OPI_DTR);
      Tell ("op mode set");
      ROM_Cmd_Config (Cmd_Spi, C);
      Tell ("configured: user " & Hex8 (Reg (S1_USER)) & " user1 "
            & Hex8 (Reg (S1_USER1)) & " user2 " & Hex8 (Reg (S1_USER2))
            & " addr " & Hex8 (Reg (S1_ADDR)) & " miso " & Hex8 (Reg (S1_MISO_DLEN))
            & " mosi " & Hex8 (Reg (S1_MOSI_DLEN)) & " ctrl " & Hex8 (Reg (S1_CTRL))
            & " ddr " & Hex8 (Reg (S1_DDR)) & " misc " & Hex8 (Reg (S1_MISC)));
      --  What the ROM's esp_rom_spi_cmd_start does, with a limit: the
      --  chip select CS1 alone (SPI1_MEM_S_MISC: CS0_DIS bit 0 set,
      --  CS1_DIS bit 1 cleared), the data to send in W0 (0x58), the
      --  command started by SPI1_MEM_S_USR (bit 18 of CMD, cleared by the
      --  controller at the end), the data received from W0
      Field (S1_MISC, 0, 2, 3 - CS_PSRAM);
      if Tx_Bits /= 0 then
         Set (S1_W0, Tx);
      end if;
      Set (S1_CMD, Shift_Left (1, 18));
      for Wait in 1 .. Command_Limit loop
         exit when (Reg (S1_CMD) and Shift_Left (1, 18)) = 0;
         if Wait = Command_Limit then
            Timeouts := Timeouts + 1;
            Tell ("command not ended: cmd " & Hex8 (Reg (S1_CMD)));
         end if;
      end loop;
      R := (if Rx_Bits = 0 then 0 else Reg (S1_W0));
      Rx := R;
      T := 0;
      A := 0;
   end Command;

   function Byte (Word : Unsigned_32; N : Natural) return Unsigned_8 is
     (Unsigned_8 (Shift_Right (Word, 8 * N) and 16#FF#));

   --  [PS] s_init_psram_mode_reg with the 20 MHz values: MR0 fixed
   --  latency (bit 5), read latency 2 (4:2), drive 0 (1:0); MR4 write
   --  latency 2 (7:5); MR8 burst length 3 (1:0: 2048 B), wrap 0 (2),
   --  row boundary crossing 1 (3), x16 1 (6). MR1, MR5 and MR9 written
   --  back as read
   procedure Set_Modes is
      W : Unsigned_32;
      MR0, MR4, MR8 : Unsigned_8;
   begin
      Command (Reg_Read, 0, Rd_Reg_Dummy, 0, 0, W, 16);
      MR0 := (Byte (W, 0) and 16#C0#) or 16#20# or Shift_Left (2, 2);
      Command (Reg_Write, 0, 0, Unsigned_32 (MR0) or (W and 16#FF00#), 16, W, 0);
      Command (Reg_Read, 4, Rd_Reg_Dummy, 0, 0, W, 16);
      MR4 := (Byte (W, 0) and 16#1F#) or Shift_Left (2, 5);
      Command (Reg_Write, 4, 0, Unsigned_32 (MR4) or (W and 16#FF00#), 16, W, 0);
      Command (Reg_Read, 8, Rd_Reg_Dummy, 0, 0, W, 16);
      MR8 := (Byte (W, 0) and 16#B0#) or 3 or 16#08# or 16#40#;
      Command (Reg_Write, 8, 0, Unsigned_32 (MR8) or (W and 16#FF00#), 16, W, 0);
   end Set_Modes;

   --  [PS] s_get_psram_mode_reg
   procedure Get_Modes (M : out Mode_Registers_T) is
      W : Unsigned_32;
   begin
      Command (Reg_Read, 0, Rd_Reg_Dummy, 0, 0, W, 16);
      M.MR0 := Byte (W, 0);
      M.MR1 := Byte (W, 1);
      Command (Reg_Read, 2, Rd_Reg_Dummy, 0, 0, W, 16);
      M.MR2 := Byte (W, 0);
      M.MR3 := Byte (W, 1);
      Command (Reg_Read, 4, Rd_Reg_Dummy, 0, 0, W, 8);
      M.MR4 := Byte (W, 0);
      Command (Reg_Read, 8, Rd_Reg_Dummy, 0, 0, W, 8);
      M.MR8 := Byte (W, 0);
   end Get_Modes;

   --  The clocks, the reset, the pins and the timing of both MSPIs
   procedure Controller is
      --  iomux_mspi_pin_reg.h: PSRAM_D 0x1C .. CS 0x44, DQ8 0x48 .. DQ15
      --  0x64 (drive 13:12), DQS_0 0x3C and DQS_1 0x68 (drive 16:15, XPD 0)
      DQS_0 : constant := IOMUX + 16#3C#;
      DQS_1 : constant := IOMUX + 16#68#;
   begin
      --  [PL] psram_ctrlr_ll_enable_module_clock: PSRAM_SYS_CLK_EN (31 of
      --  SOC_CLK_CTRL0), PSRAM_PLL_CLK_EN (14) and PSRAM_CORE_CLK_EN (15)
      --  of PERI_CLK_CTRL00
      Field (SOC_CLK_CTRL0, 31, 1, 1);
      Field (PERI_CLK_CTRL00, 14, 2, 3);
      --  [PL] psram_ctrlr_ll_reset_module_clock: RST_EN_DUAL_MSPI_AXI (23)
      --  and _APB (25) of HP_RST_EN0 set, then cleared APB first
      Field (HP_RST_EN0, 23, 1, 1);
      Field (HP_RST_EN0, 25, 1, 1);
      Field (HP_RST_EN0, 25, 1, 0);
      Field (HP_RST_EN0, 23, 1, 0);
      --  PSRAM_CLK_SRC_SEL (13:12) 0, the crystal, where ESP-IDF takes the
      --  MPLL (1); PSRAM_CORE_CLK_DIV_NUM (23:16) 0, a divisor of 1
      --  ([MT] MSPI_TIMING_CORE_CLOCK_DIV 1); the scenario's faster
      --  clock only after the device's start (Start)
      Field (PERI_CLK_CTRL00, 12, 2, 0);
      Field (PERI_CLK_CTRL00, 16, 8, 0);
      Tell ("clocks and reset written");
      --  [ML] mspi_timing_ll_pin_drv_set (2), mspi_timing_ll_enable_dqs
      for Pin in Unsigned_32 range 0 .. 16#64# / 4 - 16#1C# / 4 loop
         if 16#1C# + 4 * Pin /= 16#3C# then
            Field (IOMUX + 16#1C# + 4 * Pin, 12, 2, 2);
         end if;
      end loop;
      Field (DQS_0, 15, 2, 2);
      Field (DQS_1, 15, 2, 2);
      Field (DQS_0, 0, 1, 1);
      Field (DQS_1, 0, 1, 1);
      --  [PS] s_set_psram_cs_timing: SMEM_AC's CS_SETUP (0) and
      --  CS_SETUP_TIME (6:2) 4 - 1, CS_HOLD (1) and CS_HOLD_TIME (11:7)
      --  4 - 1, CS_HOLD_DELAY (30:25) 3 - 1; SPLIT_TRANS_EN (31);
      --  SMEM_ECC_CTRL's PAGE_SIZE (19:18) 3, 2048 B
      Field (SMEM_AC, 0, 2, 3);
      Field (SMEM_AC, 2, 5, 3);
      Field (SMEM_AC, 7, 5, 3);
      Field (SMEM_AC, 25, 6, 2);
      Field (SMEM_AC, 31, 1, 1);
      Field (SMEM_ECC_CTRL, 18, 2, 3);
      --  [PL] psram_ctrlr_ll_set_bus_clock (2) on both: SCLKCNT_N (23:16)
      --  1, H (15:8) 0, L (7:0) 1, 20 MHz from the 40 MHz crystal
      Set (SRAM_CLK, 16#0001_0001#);
      Set (S1_CLOCK, 16#0001_0001#);
      --  [PL] psram_ctrlr_ll_enable_dll: DLL_TIMING_CALI (5) of
      --  SMEM_TIMING_CALI and of TIMING_CALI
      --  decision: off here; on the chip with it on (ESP-IDF's step) a
      --  register read did not end at 20 MHz from the crystal
      --  (2026-12-18), the run with it off in the README
      Field (SMEM_TIMING_CALI, 5, 1, Boolean'Pos (Use_DLL));
      Field (TIMING_CALI, 5, 1, Boolean'Pos (Use_DLL));
   end Controller;

   --  [PS] s_config_mspi_for_psram: MSPI0 as the cache's path
   procedure For_The_Cache is
   begin
      --  CACHE_SCTRL: CACHE_USR_SADDR_4BYTE (0), USR_WR_SRAM_DUMMY (3),
      --  USR_RD_SRAM_DUMMY (4), CACHE_SRAM_USR_RCMD (5),
      --  SRAM_RDUMMY_CYCLELEN (11:6) 18 - 1, SRAM_ADDR_BITLEN (19:14)
      --  32 - 1, CACHE_SRAM_USR_WCMD (20), SRAM_OCT (21),
      --  SRAM_WDUMMY_CYCLELEN (27:22) 8 - 1
      Field (CACHE_SCTRL, 0, 1, 1);
      Field (CACHE_SCTRL, 3, 3, 7);
      Field (CACHE_SCTRL, 6, 6, Rd_Dummy - 1);
      Field (CACHE_SCTRL, 14, 6, 31);
      Field (CACHE_SCTRL, 20, 2, 3);
      Field (CACHE_SCTRL, 22, 6, Wr_Dummy - 1);
      --  SRAM_DWR_CMD / SRAM_DRD_CMD: the value (15:0), its length
      --  (31:28) 16 - 1
      Set (SRAM_DWR_CMD, Shift_Left (15, 28) or Sync_Write);
      Set (SRAM_DRD_CMD, Shift_Left (15, 28) or Sync_Read);
      --  SMEM_DDR: SMEM_DDR_EN (0), SMEM_VAR_DUMMY (1), no swap (2, 3)
      Field (SMEM_DDR, 0, 4, 3);
      --  SRAM_CMD: SDIN_OCT (18), SDOUT_OCT (19), SADDR_OCT (20),
      --  SCMD_OCT (21), SDUMMY_WOUT (23), SDIN_HEX (26), SDOUT_HEX (27)
      Field (SRAM_CMD, 18, 4, 16#F#);
      Field (SRAM_CMD, 23, 1, 1);
      Field (SRAM_CMD, 26, 2, 3);
      --  CACHE_FCTRL: AXI_REQ_EN (0) set, CLOSE_AXI_INF_EN (31) cleared;
      --  CTRL1: AR_SPLICE_EN (25), AW_SPLICE_EN (26)
      Field (CACHE_FCTRL, 0, 1, 1);
      Field (CACHE_FCTRL, 31, 1, 0);
      Field (CTRL1, 25, 2, 3);
      --  MSPI1's DDR: FMEM_VAR_DUMMY (1)
      Field (S1_DDR, 1, 1, 1);
   end For_The_Cache;

   procedure Start (Talk  : Boolean;
                    Modes : out Mode_Registers_T;
                    Echo  : out Unsigned_32)
   is
      Ignored : Unsigned_32;
   begin
      Modes := (others => 0);
      Echo := 0;
      Tell ("controller next");
      Controller;
      Tell ("controller written");
      if Talk then
         --  a write first, which needs no strobe from the device: it
         --  ends when the controller runs, powered device or not
         Command (Sync_Write, 0, Wr_Dummy, Echo_Word, 32, Ignored, 0);
         Set_Modes;
         Command (Sync_Write, 0, Wr_Dummy, Echo_Word, 32, Ignored, 0);
         Command (Sync_Read, 0, Rd_Dummy, 0, 0, Echo, 32);
         Get_Modes (Modes);
      end if;
      For_The_Cache;
      Tell ("set for the cache");
      --  the scenario's core clock for the cache's and the VDMA's
      --  accesses (ESP32P4_PSRAM_Target): PSRAM_CORE_CLK_DIV_NUM (23:16),
      --  a divisor of DIV_NUM + 1, first, then PSRAM_CLK_SRC_SEL (13:12):
      --  0 the crystal, 2 the SPLL (480 MHz); the device's commands above
      --  ran from the crystal (on the chip, 2026-12-18, with the SPLL /
      --  6 from the start the mode registers read 0)
      Field (PERI_CLK_CTRL00, 16, 8, ESP32P4_PSRAM_Target.Core_Div_Num);
      Field (PERI_CLK_CTRL00, 12, 2, ESP32P4_PSRAM_Target.Core_Source);
   end Start;

   procedure Map (Bytes : Unsigned_32) is
   begin
      for N in 0 .. (Bytes + Page - 1) / Page - 1 loop
         Set (MMU_INDEX, N);
         Set (MMU_CONTENT, N or 16#800# or 16#400#);
      end loop;
   end Map;

   function Entry_Of (N : Unsigned_32) return Unsigned_32 is
   begin
      Set (MMU_INDEX, N);
      return Reg (MMU_CONTENT);
   end Entry_Of;

end ESP32P4_PSRAM;
