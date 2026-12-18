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

with System.Storage_Elements; use System.Storage_Elements;

package body ESP32P4_VDMA is

   --  reg_base.h: DR_REG_DMAC_BASE (Table 9.3-2 "VDMA Controller"),
   --  DR_REG_PSRAM_MSPI0_BASE, MIPI_DSI_BRG_MEM_BASE (9.3: "MIPI DSI
   --  internal memory", reached by the VDMA's master 1)
   DMAC_Base    : constant := 16#5008_1000#;
   MSPI_Base    : constant := 16#5008_E000#;
   Bridge_Input : constant := 16#5010_5000#;

   MMU_ITEM_CONTENT : constant := MSPI_Base + 16#37C#;
   MMU_ITEM_INDEX   : constant := MSPI_Base + 16#380#;
   Page             : constant := 65_536;

   --  The polls of the channel's enable bit before a block is refused
   Enable_Polls : constant := 100_000;

   --  SRC_MSIZE of CH1_CTL (17:14): the reads from the PSRAM in bursts
   --  of 2 ** (Src_MSize + 1) transfers of 64 bits for a code of 1 or
   --  more (the DesignWare encoding: 3 is 16, 128 B); on the chip
   --  (2026-12-18, the PSRAM's bus at 80 MHz) 5, 512 B, read as many
   --  frames a second as 3
   Src_MSize : constant Unsigned_32 := 3;

   --  7.8: the common registers, channel 1's at 0x100
   DMAC_CFG0  : constant := DMAC_Base + 16#10#;
   DMAC_CHEN0 : constant := DMAC_Base + 16#18#;
   Ch         : constant := DMAC_Base + 16#100#;
   SAR0       : constant := Ch + 16#00#;
   SAR1       : constant := Ch + 16#04#;
   DAR0       : constant := Ch + 16#08#;
   DAR1       : constant := Ch + 16#0C#;
   BLOCK_TS0  : constant := Ch + 16#10#;
   CTL0       : constant := Ch + 16#18#;
   CTL1       : constant := Ch + 16#1C#;
   CFG0       : constant := Ch + 16#20#;
   CFG1       : constant := Ch + 16#24#;
   STATUS0    : constant := Ch + 16#30#;
   INTSTATUS0 : constant := Ch + 16#88#;
   INTCLEAR0  : constant := Ch + 16#98#;

   function Reg (Address : Unsigned_32) return Unsigned_32 is
      R : Unsigned_32
        with Import, Volatile,
             Address => To_Address (Integer_Address (Address));
   begin
      return R;
   end Reg;

   procedure Set (Address : Unsigned_32; Value : Unsigned_32) is
      R : Unsigned_32
        with Import, Volatile,
             Address => To_Address (Integer_Address (Address));
   begin
      R := Value;
   end Set;

   procedure Map_PSRAM (Bytes : Natural) is
   begin
      for N in 0 .. (Bytes + Page - 1) / Page - 1 loop
         Set (MMU_ITEM_INDEX, Unsigned_32 (N));
         Set (MMU_ITEM_CONTENT,
              Unsigned_32 (N) or 16#800# or 16#400#);
      end loop;
   end Map_PSRAM;

   procedure Start_Frame (Source : Unsigned_32; Bytes : Natural;
                          Started : out Boolean) is
   begin
      Started := False;
      if Bytes < 8 or else Bytes mod 8 /= 0 then
         return;
      end if;
      --  on the chip (2026-12-18) the block's done status comes before
      --  the channel's enable bit falls: a bounded wait for it
      for Poll in 1 .. Enable_Polls loop
         exit when (Reg (DMAC_CHEN0) and 1) = 0;
      end loop;
      if (Reg (DMAC_CHEN0) and 1) /= 0 then
         return;
      end if;
      --  Every place below is from memory (the DesignWare AXI DMA's
      --  layout; the manual lists the fields without widths), each to
      --  check on the board. 7.3: the controller and its interrupts'
      --  status on (DMAC_EN [0], INT_EN [1])
      Set (DMAC_CFG0, 3);
      Set (INTCLEAR0, 16#FFFF_FFFF#);
      --  7.13: one contiguous block at both ends (MULTBLK_TYPE 0), or
      --  auto reloading at both ends (SRC_MULTBLK_TYPE [1:0] 1,
      --  DST_MULTBLK_TYPE [3:2] 1: places from memory)
      Set (CFG0, (if Reload then 5 else 0));
      --  7.14: memory to peripheral, the VDMA the flow controller
      --  (TT_FC 1, bits 2:0), the source's handshake by software (bit 3),
      --  the destination's by the hardware interface 0, the DSI
      --  (HS_SEL_DST 0, bit 4; DST_PER bits 15:12)
      Set (CFG1, 1 or 16#8#);
      Set (SAR0, Source);
      Set (SAR1, 0);
      Set (DAR0, Bridge_Input);
      Set (DAR1, 0);
      --  7.10: the block in transfers of 64 bits, less one
      Set (BLOCK_TS0, Unsigned_32 (Bytes / 8 - 1));
      --  7.11: AXI master 1 both sides (SMS, DMS 0), the source
      --  incremented, the destination fixed (DINC bit 6), 64-bit
      --  transfers (SRC_TR_WIDTH 10:8, DST_TR_WIDTH 13:11 = 3), bursts of
      --  16 (SRC_MSIZE 17:14, DST_MSIZE 21:18 = 3)
      Set (CTL0, 16#40# or 16#300# or 16#1800# or Shift_Left (Src_MSize, 14)
                 or 16#C_0000#);
      --  7.12: the block's done status (IOC_BLKTFR, bit 26 of the high
      --  word)
      Set (CTL1, 16#0400_0000#);
      --  7.4: CH1_EN [0] with its write enable [8]
      Set (DMAC_CHEN0, 16#101#);
      Started := True;
   end Start_Frame;

   function Block_Done return Boolean is ((Reg (INTSTATUS0) and 1) /= 0);

   function Channel_Status return Unsigned_32 is (Reg (STATUS0));

   function Enables return Unsigned_32 is (Reg (DMAC_CHEN0));

   function Interrupts return Unsigned_32 is (Reg (INTSTATUS0));

   procedure Next_Frame (Source : Unsigned_32; Bytes : Natural;
                         Running : out Boolean) is
   begin
      if Reload then
         Set (INTCLEAR0, 16#FFFF_FFFF#);
         Running := (Reg (DMAC_CHEN0) and 1) /= 0;
      else
         Start_Frame (Source, Bytes, Running);
      end if;
   end Next_Frame;

end ESP32P4_VDMA;
