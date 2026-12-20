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
with ESP32P4_CPU_Clock;

package body ESP32P4_PSRAM is

   function Img (N : Natural) return String is
     (ESP32P4_Board.Image (Unsigned_64 (N)));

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

   --  pmu_reg.h: PMU_RF_PWC_REG (DR_REG_PMU_BASE 0x5011_5000 + 0x15C)
   RF_PWC : constant := 16#5011_515C#;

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

   --  The PSRAM's 20 pins of IOMUX_MSPI_PIN from 0x1C (D) to 0x68
   --  (DQS_1), four bytes apart, the DQS pins the 9th and the 20th; their
   --  words as Controller first read them (the reset's delays)
   subtype Pin_T is Unsigned_32 range 0 .. 19;
   DQS_0_Pin : constant Pin_T := (16#3C# - 16#1C#) / 4;
   DQS_1_Pin : constant Pin_T := (16#68# - 16#1C#) / 4;
   Pins       : array (Pin_T) of Unsigned_32 := (others => 0);
   Pins_Saved : Boolean := False;

   --  The rate and point in force, for a reset of the controller in a scan
   Current_Rate  : Rate_T := Crystal;
   Current_Phase : Phase_T := 0;
   Current_Point : Point_T := No_Delay;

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

   --  [PS]: the device's commands of 16 bits and their dummy bits by the
   --  latency codes in force (Fast: the 200 MHz branch of the speeds,
   --  else the "else" branch)
   Reg_Read    : constant := 16#4040#;
   Reg_Write   : constant := 16#C0C0#;
   Sync_Read   : constant := 16#0000#;
   Sync_Write  : constant := 16#8080#;
   Fast : Boolean := False;
   function Rd_Dummy return Unsigned_32 is
     (if Fast then 2 * (14 - 1) else 2 * (10 - 1));
   function Rd_Reg_Dummy return Unsigned_32 is
     (if Fast then 2 * (7 - 1) else 2 * (5 - 1));
   function Wr_Dummy return Unsigned_32 renames Rd_Reg_Dummy;

   --  The command configured started by SPI1_MEM_S_USR (bit 18 of CMD,
   --  cleared by the controller at the end) and awaited Command_Limit
   --  reads at most (a timeout counted, the controller left busy)
   procedure Run_Command is
   begin
      Set (S1_CMD, Shift_Left (1, 18));
      for Wait in 1 .. Command_Limit loop
         exit when (Reg (S1_CMD) and Shift_Left (1, 18)) = 0;
         if Wait = Command_Limit then
            Timeouts := Timeouts + 1;
            Tell ("command not ended: cmd " & Hex8 (Reg (S1_CMD)));
         end if;
      end loop;
   end Run_Command;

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
      Run_Command;
      R := (if Rx_Bits = 0 then 0 else Reg (S1_W0));
      Rx := R;
      T := 0;
      A := 0;
   end Command;

   --  One command of a block of the 64 B FIFO (W0 .. W15, [PL]
   --  PSRAM_CTRLR_LL_FIFO_MAX_BYTES), written from Block or read into it,
   --  as ESP-IDF's mspi_timing_config_psram_write_data / _read_data
   type Block_T is array (Unsigned_32 range 0 .. 15) of Unsigned_32;

   procedure Transfer (Cmd   : Unsigned_16;
                       Addr  : Unsigned_32;
                       Dummy : Unsigned_32;
                       Write : Boolean;
                       Block : in out Block_T)
   is
      A : aliased Unsigned_32 := Addr;
      C : constant Spi_Cmd_T :=
        (Cmd => Cmd, Cmd_Bit_Len => 16,
         Addr => A'Address, Addr_Bit_Len => 32,
         Tx_Data => (if Write then Block'Address else Null_Address),
         Tx_Bit_Len => (if Write then 512 else 0),
         Rx_Data => (if Write then Null_Address else Block'Address),
         Rx_Bit_Len => (if Write then 0 else 512),
         Dummy_Bit_Len => Dummy);
   begin
      if Timeouts > 0 then
         return;
      end if;
      ROM_Set_Op_Mode (Cmd_Spi, OPI_DTR);
      ROM_Cmd_Config (Cmd_Spi, C);
      Field (S1_MISC, 0, 2, 3 - CS_PSRAM);
      if Write then
         for I in Block'Range loop
            Set (S1_W0 + 4 * I, Block (I));
         end loop;
      end if;
      Run_Command;
      if not Write and then Timeouts = 0 then
         for I in Block'Range loop
            Block (I) := Reg (S1_W0 + 4 * I);
         end loop;
      end if;
      A := 0;
   end Transfer;

   function Byte (Word : Unsigned_32; N : Natural) return Unsigned_8 is
     (Unsigned_8 (Shift_Right (Word, 8 * N) and 16#FF#));

   --  [PS] s_init_psram_mode_reg with the codes of To_Fast (the 200 MHz
   --  values, else those of 80 MHz and below): MR0 fixed latency (bit
   --  5), read latency 4 or 2 (4:2), drive 0 (1:0); MR4 write latency 1
   --  or 2 (7:5); MR8 burst length 3 (1:0: 2048 B), wrap 0 (2), row
   --  boundary crossing 1 (3), x16 1 (6). MR1, MR5 and MR9 written back
   --  as read; the register reads after MR0's write with its new dummy
   procedure Set_Modes (To_Fast : Boolean := False) is
      W : Unsigned_32;
      MR0, MR4, MR8 : Unsigned_8;
   begin
      Command (Reg_Read, 0, Rd_Reg_Dummy, 0, 0, W, 16);
      MR0 := (Byte (W, 0) and 16#C0#) or 16#20#
             or Shift_Left (Unsigned_8'(if To_Fast then 4 else 2), 2);
      Command (Reg_Write, 0, 0, Unsigned_32 (MR0) or (W and 16#FF00#), 16, W, 0);
      Fast := To_Fast;
      Command (Reg_Read, 4, Rd_Reg_Dummy, 0, 0, W, 16);
      MR4 := (Byte (W, 0) and 16#1F#)
             or Shift_Left (Unsigned_8'(if To_Fast then 1 else 2), 5);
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
      if not Pins_Saved then
         for P in Pins'Range loop
            Pins (P) := Reg (IOMUX + 16#1C# + 4 * P);
         end loop;
         Pins_Saved := True;
      end if;
   end Controller;

   --  The rate's clocks: PSRAM_CORE_CLK_DIV_NUM (23:16) first, then
   --  PSRAM_CLK_SRC_SEL (13:12) of PERI_CLK_CTRL00 ([PL]
   --  _psram_ctrlr_ll_set_core_clock_div, _select_clk_source; [TC]
   --  mspi_timing_config_set_psram_clock: shared by both MSPIs), the bus
   --  divisor on both ([PL] psram_ctrlr_ll_set_bus_clock), the DLL's bit
   --  ([PL] psram_ctrlr_ll_enable_dll), then a pause of 1000 reads
   procedure Set_Clock (Rate : Rate_T) is
      Ignored : Unsigned_32;
   begin
      Field (PERI_CLK_CTRL00, 16, 8, Unsigned_32 (Rate.Core_Div - 1));
      Field (PERI_CLK_CTRL00, 12, 2, Rate.Source);
      Set (SRAM_CLK, Clock_Word (Rate.Bus_Div));
      Set (S1_CLOCK, Clock_Word (Rate.Bus_Div));
      Field (SMEM_TIMING_CALI, 5, 1, Boolean'Pos (Rate.DLL));
      Field (TIMING_CALI, 5, 1, Boolean'Pos (Rate.DLL));
      --  EXTRA_DUMMY_CYCLELEN [4:2] of both, then TIMING_CALI_UPDATE [6]
      --  of TIMING_CALI, which applies it (spi_mem_s_reg.h)
      Field (SMEM_TIMING_CALI, 2, 3, Unsigned_32 (Rate.Extra));
      Field (TIMING_CALI, 2, 3, Unsigned_32 (Rate.Extra));
      Field (TIMING_CALI, 6, 1, 1);
      for I in 1 .. 1_000 loop
         Ignored := Reg (CTRL1);
      end loop;
   end Set_Clock;

   --  The read timing's point ([ML] mspi_timing_ll_set_dqs_phase,
   --  mspi_timing_ll_set_delayline; iomux_mspi_pin_reg.h): the DQS pins
   --  (0x3C, 0x68) PHASE (2:1), DELAY_90 (10:7) and DELAY_270 (20:17);
   --  the 18 others (D .. DQ7, CK, CS, DQ8 .. DQ15) DLC (7:4)
   procedure Set_Point (Phase : Phase_T; Point : Point_T) is
   begin
      for P in Pins'Range loop
         if P = DQS_0_Pin or else P = DQS_1_Pin then
            Field (IOMUX + 16#1C# + 4 * P, 1, 2, Unsigned_32 (Phase));
            Field (IOMUX + 16#1C# + 4 * P, 7, 4, Unsigned_32 (DQS_Delay (Point)));
            Field (IOMUX + 16#1C# + 4 * P, 17, 4, Unsigned_32 (DQS_Delay (Point)));
         else
            Field (IOMUX + 16#1C# + 4 * P, 4, 4, Unsigned_32 (Data_Delay (Point)));
         end if;
      end loop;
   end Set_Point;

   --  The MPLL's start. The analog I2C master ([TRM] chapter 49:
   --  I2C0_CTRL at 0x5012_4000, the slave in 7:0, the register in 15:8,
   --  the data in 23:16, write bit 24, BUSY bit 25; ANA_CONF2 at 0x20,
   --  bit 9 the MSPI's PLL on I2C0, Register 49.3), its clock
   --  (LPPERI_CLK_EN 0x5012_0000 CK_EN_LP_I2CMST bit 26), the MPLL's
   --  slave 0x63 (49.1, regi2c_mpll.h), its clock enable
   --  (LP_CLKRST_HP_CLK_CTRL 0x5011_1040 HP_MPLL_500M_CLK_EN, bit 23 by
   --  the fields' order of Register 12.68) and its calibration
   --  (HP_SYS_CLKRST_ANA_PLL_CTRL0 0x500E_60BC: MSPI_CAL_END bit 8,
   --  MSPI_CAL_STOP bit 9, by the fields' order of Register 12.47)
   Ana_I2C0     : constant := 16#5012_4000#;
   Ana_Conf2    : constant := 16#5012_4020#;
   LP_Clk_En    : constant := 16#5012_0000#;
   HP_Clk_Ctrl  : constant := 16#5011_1040#;
   Ana_PLL_Ctrl : constant := CLKRST + 16#BC#;
   MPLL_Slave   : constant := 16#63#;
   Bus_Polls    : constant := 100_000;

   function Bus_Idle return Boolean is
   begin
      for I in 1 .. Bus_Polls loop
         if (Reg (Ana_I2C0) and Shift_Left (1, 25)) = 0 then
            return True;
         end if;
      end loop;
      return False;
   end Bus_Idle;

   --  The bits of Mask of the MPLL's register Reg_No to Value, the old
   --  byte read first (Old), the write told; nothing after a failure
   procedure Analog (Reg_No : Unsigned_32;
                     Value  : Unsigned_8;
                     Mask   : Unsigned_8;
                     Old    : out Unsigned_8;
                     OK     : in out Boolean)
   is
      New_Byte : Unsigned_8;
   begin
      Old := 0;
      if not OK then
         return;
      end if;
      Set (Ana_Conf2, Reg (Ana_Conf2) or Shift_Left (1, 9));
      OK := Bus_Idle;
      if OK then
         Set (Ana_I2C0, MPLL_Slave + Shift_Left (Reg_No, 8));
         OK := Bus_Idle;
      end if;
      if not OK then
         return;
      end if;
      Old := Unsigned_8 (Shift_Right (Reg (Ana_I2C0), 16) and 16#FF#);
      New_Byte := (Old and not Mask) or (Value and Mask);
      if Mask /= 0 then
         Set (Ana_I2C0, MPLL_Slave + Shift_Left (Reg_No, 8)
                        + Shift_Left (Unsigned_32 (New_Byte), 16) + Shift_Left (1, 24));
         OK := Bus_Idle;
         Tell ("mpll register " & Hex4 (Unsigned_16 (Reg_No)) & ": "
               & Hex4 (Unsigned_16 (Old)) & " -> " & Hex4 (Unsigned_16 (New_Byte)));
      end if;
   end Analog;

   --  The calibration started and its end awaited (ESP-IDF: 200 us),
   --  then stopped
   function Calibrated return Boolean is
      Ended : Boolean := False;
   begin
      Field (Ana_PLL_Ctrl, 9, 1, 0);
      for I in 1 .. Bus_Polls loop
         Ended := (Reg (Ana_PLL_Ctrl) and Shift_Left (1, 8)) /= 0;
         exit when Ended;
      end loop;
      Field (Ana_PLL_Ctrl, 9, 1, 1);
      return Ended;
   end Calibrated;

   MPLL_Up : Boolean := False;

   --  [CL] clk_ll_mpll_enable, then clk_ll_mpll_set_config_v3: the
   --  calibration stopped, IR_CAL_EXT_CAP (register 1, 1:0) 3, DHREF
   --  (3, 5:4) 3, IR_CAL_ENX_CAP (1, 2) 0, the divider (2, 7:3) for 500
   --  MHz, the analog reset IR_CAL_RSTB (1, 5) 0 then 1, calibrated;
   --  then the divider for MPLL_MHz, the reset, calibrated again; the
   --  rate read back. (ESP-IDF's second try at 200 MHz with ENX_CAP 1
   --  after a failed first calibration is not taken: the MPLL is then
   --  not used)
   procedure Analog_Reset (OK : in out Boolean) is
      Old : Unsigned_8;
   begin
      Analog (1, 0, 16#20#, Old, OK);
      Analog (1, 16#20#, 16#20#, Old, OK);
   end Analog_Reset;

   procedure Start_MPLL is
      OK  : Boolean := True;
      Old : Unsigned_8;
   begin
      if MPLL_Up then
         return;
      end if;
      Set (LP_Clk_En, Reg (LP_Clk_En) or Shift_Left (1, 26));
      Tell ("mpll: hp clk ctrl " & Hex8 (Reg (HP_Clk_Ctrl)) & ", ana pll ctrl0 "
            & Hex8 (Reg (Ana_PLL_Ctrl)));
      Field (HP_Clk_Ctrl, 23, 1, 1);
      Field (Ana_PLL_Ctrl, 9, 1, 1);
      Analog (1, 3, 3, Old, OK);
      Analog (3, 16#30#, 16#30#, Old, OK);
      Analog (1, 0, 4, Old, OK);
      Analog (2, MPLL_Div_Byte (500, 0), 16#F8#, Old, OK);
      Analog_Reset (OK);
      OK := OK and then Calibrated;
      Analog (2, MPLL_Div_Byte (MPLL_MHz, 0), 16#F8#, Old, OK);
      Analog_Reset (OK);
      OK := OK and then Calibrated;
      Analog (2, 0, 0, Old, OK);
      MPLL_Up := OK and then MPLL_Rate (Old) = MPLL_MHz;
      MPLL_Now := (if MPLL_Up then MPLL_MHz else 0);
      Tell ("mpll: " & (if MPLL_Up then "up" else "not up") & ", register 2 "
            & Hex4 (Unsigned_16 (Old)) & ", ana pll ctrl0 " & Hex8 (Reg (Ana_PLL_Ctrl)));
   end Start_MPLL;

   --  The pins' words as Controller first read them
   procedure Restore_Pins is
   begin
      for P in Pins'Range loop
         Set (IOMUX + 16#1C# + 4 * P, Pins (P));
      end loop;
   end Restore_Pins;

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
      Field (CACHE_SCTRL, 22, 6,
             (if Cache_Write_Dummy = 0 then Wr_Dummy
              else Unsigned_32 (Cache_Write_Dummy)) - 1);
      --  SRAM_DWR_CMD / SRAM_DRD_CMD: the value (15:0), its length
      --  (31:28) 16 - 1
      Set (SRAM_DWR_CMD, Shift_Left (15, 28) or Sync_Write);
      Set (SRAM_DRD_CMD, Shift_Left (15, 28) or Sync_Read);
      --  SMEM_DDR: SMEM_DDR_EN (0), SMEM_VAR_DUMMY (1), no swap (2, 3)
      Field (SMEM_DDR, 0, 4, (if Cache_Var_Dummy then 3 else 1));
      --  SRAM_CMD: SDIN_OCT (18), SDOUT_OCT (19), SADDR_OCT (20),
      --  SCMD_OCT (21), SDUMMY_WOUT (23), SDIN_HEX (26), SDOUT_HEX (27)
      Field (SRAM_CMD, 18, 4, 16#F#);
      Field (SRAM_CMD, 23, 1, Boolean'Pos (Cache_Dummy_Out));
      Field (SRAM_CMD, 26, 2, 3);
      --  CACHE_FCTRL: AXI_REQ_EN (0) set, CLOSE_AXI_INF_EN (31) cleared;
      --  CTRL1: AR_SPLICE_EN (25), AW_SPLICE_EN (26)
      Field (CACHE_FCTRL, 0, 1, 1);
      Field (CACHE_FCTRL, 31, 1, 0);
      Field (CTRL1, 25, 2, 3);
      --  MSPI1's DDR: FMEM_VAR_DUMMY (1)
      Field (S1_DDR, 1, 1, 1);
   end For_The_Cache;

   --  [MT] MSPI_TIMING_PSRAM_TEST_DATA_ADDR: the reference's 128 B at the
   --  device's 0x80, two blocks
   Reference_Addr : constant := 16#80#;

   --  Where the writes at the rate are checked (ours), and where the
   --  reference is written and read now
   Written_Addr : constant := 16#1000#;
   Ref_At : Unsigned_32 := Reference_Addr;

   --  The reference written at the rate in force ([TT]: once, at the low
   --  rate)
   procedure Write_Reference is
      B : Block_T;
   begin
      for Half in Unsigned_32 range 0 .. 1 loop
         for I in B'Range loop
            B (I) := Reference (Natural (16 * Half + I));
         end loop;
         Transfer (Sync_Write, Ref_At + 64 * Half, Wr_Dummy, True, B);
      end loop;
   end Write_Reference;

   --  The rate and point in force set again after a command that did not
   --  end: the controller reset (Controller), its clock and pins
   procedure Recover is
   begin
      Controller;
      Set_Clock (Current_Rate);
      if Current_Rate.Tuned then
         Set_Point (Current_Phase, Current_Point);
      else
         Restore_Pins;
      end if;
      Timeouts := 0;
      Last_Scan.Lost := Last_Scan.Lost + 1;
   end Recover;

   --  Of Reads reads of the reference, the ones equal in all 128 B; the
   --  reads stop at a command that did not end
   function Passes (Reads : Positive) return Natural is
      B     : Block_T;
      Count : Natural := 0;
      Equal : Boolean;
   begin
      for R in 1 .. Reads loop
         Equal := True;
         for Half in Unsigned_32 range 0 .. 1 loop
            B := (others => 0);
            Transfer (Sync_Read, Ref_At + 64 * Half, Rd_Dummy, False, B);
            for I in B'Range loop
               Equal := Equal and then B (I) = Reference (Natural (16 * Half + I));
            end loop;
            if not Equal and then Half = 0 then
               Last_Scan.Sample := Shift_Left (Unsigned_64 (B (0)), 32)
                                   or Unsigned_64 (B (1));
            end if;
         end loop;
         if Timeouts > 0 then
            Recover;
            return Count;
         end if;
         if Equal then
            Count := Count + 1;
         end if;
      end loop;
      return Count;
   end Passes;

   procedure Try_Rate (Rate : Rate_T) is
      S : Scan_T renames Last_Scan;
   begin
      S := (others => <>);
      if Rate.Source = 1 then
         Start_MPLL;
         if not MPLL_Up then
            return;
         end if;
      end if;
      --  the controller reset and the device's latency codes for the
      --  rate written from the crystal as at the start, at every rate:
      --  on the chip (2026-12-19) a scan right after another at the same
      --  rate without the reset failed at every point
      Controller;
      Restore_Pins;
      Set_Modes (Rate.Fast);
      Tell ("latency codes " & (if Fast then "of 200 MHz" else "of 80 MHz"));
      Current_Rate := Rate;
      Set_Clock (Rate);
      --  [TT] mspi_timing_psram_init: the command side's variable dummy
      --  off for the scan (FMEM_VAR_DUMMY, bit 1 of SPI1_MEM_S_DDR; on
      --  again by For_The_Cache)
      Field (S1_DDR, 1, 1, 0);
      if not Rate.Tuned then
         Restore_Pins;
         S.Point_Passes (No_Delay) := Passes (Reads_Per_Point);
         S.Margin := S.Point_Passes (No_Delay) = Reads_Per_Point;
         return;
      end if;
      --  [TT] the phase first, one read each, the delays none ...
      for P in Phase_T loop
         Current_Phase := P;
         Current_Point := No_Delay;
         Set_Point (P, No_Delay);
         S.Phase_Passes (P) := Passes (1);
      end loop;
      S.Phase := Best_Phase (S.Phase_Passes);
      --  ... then the delay line at that phase, Reads_Per_Point reads a
      --  point
      Current_Phase := S.Phase;
      for K in Point_T loop
         Current_Point := K;
         Set_Point (S.Phase, K);
         S.Point_Passes (K) := Passes (Reads_Per_Point);
      end loop;
      S.Point := Best_Point (S.Point_Passes, Reads_Per_Point);
      Current_Point := S.Point;
      Set_Point (S.Phase, S.Point);
      --  the writes at the rate (ours: ESP-IDF writes its reference at
      --  the low rate only): the reference written at Written_Addr by
      --  the command side and read back Reads_Per_Point times
      Ref_At := Written_Addr;
      Write_Reference;
      S.Written := Passes (Reads_Per_Point);
      Ref_At := Reference_Addr;
      S.Margin := Has_Margin (S.Point_Passes, Reads_Per_Point, S.Point)
                  and then S.Written = Reads_Per_Point;
   end Try_Rate;

   procedure Window (First, Length : out Natural) is
   begin
      Longest_Run (Rate_Scan.Point_Passes, Reads_Per_Point, First, Length);
   end Window;

   procedure Use_Rate (Rate : Rate_T; Fallback : Rate_T) is
      Allowed : Rate_T := Rate;
   begin
      Rate_Asked := MHz (Rate);
      Guard_Mem_MHz := ESP32P4_CPU_Clock.Mem_MHz;
      if not Unguarded then
         Allowed := Guarded (Rate, Fallback, Guard_Mem_MHz);
      end if;
      Guard_Refused := Allowed /= Rate;
      if Guard_Refused then
         ESP32P4_Board.Put ("psram: rate asked " & Img (Rate_Asked) & " MHz refused, ");
         ESP32P4_Board.Put_Line
           (Img (MHz (Allowed)) & " MHz tried: the memory clock "
            & Img (Guard_Mem_MHz) & " MHz carries a bus of at most "
            & Img (Max_Bus_Per_Mem * Guard_Mem_MHz) & " MHz");
      end if;
      Try_Rate (Allowed);
      Rate_Scan := Last_Scan;
      Fell_Back := not Last_Scan.Margin;
      Rate_Taken := MHz_At (Allowed, MPLL_Now);
      if not Last_Scan.Margin then
         Try_Rate (Fallback);
         Rate_Taken := MHz_At (Fallback, MPLL_Now);
         if not Last_Scan.Margin then
            Try_Rate (Crystal);
            Rate_Taken := MHz_At (Crystal, MPLL_Now);
         end if;
      end if;
      For_The_Cache;
   end Use_Rate;

   procedure Start (Talk  : Boolean;
                    Modes : out Mode_Registers_T;
                    Echo  : out Unsigned_32)
   is
      Ignored : Unsigned_32;
   begin
      Modes := (others => 0);
      Echo := 0;
      if Talk then
         --  The MSPI's PHY powered: PMU_MSPI_PHY_XPD (bit 24 of
         --  PMU_RF_PWC_REG, DR_REG_PMU_BASE + 0x15C, pmu_reg.h; default 0),
         --  which ESP-IDF sets in clk_ll_mpll_enable ([CL]) before the
         --  PSRAM's start: a power-down bit of the PHY, not a regulator
         Tell ("rf pwc " & Hex8 (Reg (RF_PWC)));
         Field (RF_PWC, 24, 1, 1);
         Tell ("rf pwc now " & Hex8 (Reg (RF_PWC)));
      end if;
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
         Write_Reference;
         Tell ("reference written");
         --  the scenario's rate for the cache's and the VDMA's accesses
         --  (ESP32P4_PSRAM_Target), its read timing scanned; the
         --  device's commands above ran from the crystal (on the chip,
         --  2026-12-18, with the SPLL / 6 from the start the mode
         --  registers read 0)
         Use_Rate (Start_Rate, ESP32P4_PSRAM_Target.Fallback);
      else
         Current_Rate := ESP32P4_PSRAM_Target.Rate;
         Set_Clock (Current_Rate);
         Rate_Taken := MHz (Current_Rate);
         For_The_Cache;
      end if;
      Tell ("set for the cache");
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

   procedure Modes_Now (Modes : out Mode_Registers_T) is
   begin
      Get_Modes (Modes);
      if Timeouts > 0 then
         Recover;
      end if;
   end Modes_Now;

   procedure Read_Line (Offset : Unsigned_32; Line : out Line_T; Line_Lost : out Boolean) is
      B : Block_T := (others => 0);
   begin
      Transfer (Sync_Read, Offset, Rd_Dummy, False, B);
      Line_Lost := Timeouts > 0;
      if Line_Lost then
         Recover;
      end if;
      for I in Line'Range loop
         Line (I) := B (I);
      end loop;
   end Read_Line;

   procedure Write_Line (Offset : Unsigned_32; Line : Line_T; Line_Lost : out Boolean) is
      B : Block_T;
   begin
      for I in Line'Range loop
         B (I) := Line (I);
      end loop;
      Transfer (Sync_Write, Offset, Wr_Dummy, True, B);
      Line_Lost := Timeouts > 0;
      if Line_Lost then
         Recover;
      end if;
   end Write_Line;

   procedure Set_MPLL (Rate_MHz : Positive) is
      OK  : Boolean := True;
      Old : Unsigned_8;
   begin
      if not MPLL_Up then
         Start_MPLL;
      end if;
      if not MPLL_Up or else MPLL_Now = Rate_MHz then
         return;
      end if;
      --  the PSRAM's core clock off the MPLL while it changes: the
      --  crystal, the bus at 20 MHz
      Field (PERI_CLK_CTRL00, 12, 2, 0);
      Field (PERI_CLK_CTRL00, 16, 8, 0);
      Set (SRAM_CLK, Clock_Word (2));
      Set (S1_CLOCK, Clock_Word (2));
      Current_Rate := Crystal;
      Field (Ana_PLL_Ctrl, 9, 1, 1);
      Analog (2, MPLL_Div_Byte (Rate_MHz, 0), 16#F8#, Old, OK);
      Analog_Reset (OK);
      OK := OK and then Calibrated;
      Analog (2, 0, 0, Old, OK);
      MPLL_Now := (if OK then MPLL_Rate (Old) else 0);
      Tell ("mpll: register 2 " & Hex4 (Unsigned_16 (Old)) & " for "
            & Hex4 (Unsigned_16 (Rate_MHz)) & " (hex) MHz");
   end Set_MPLL;

end ESP32P4_PSRAM;
