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

   --  The polls of the channel's enable bit before a block is refused or
   --  a stop fails: a channel disabled while it runs ends only after the
   --  bridge took the data it holds (7.5.7.2), up to a frame's time (on
   --  the chip, 2026-12-19, 100 000 polls were too few)
   Enable_Polls : constant := 2_000_000;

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
   STATUS_EN0 : constant := Ch + 16#80#;
   INTSTATUS0 : constant := Ch + 16#88#;
   INTCLEAR0  : constant := Ch + 16#98#;

   function Default_Settings return Settings_T is (Self_Settings);

   Current : Settings_T := Self_Settings;

   procedure Use_Settings (S : Settings_T) is
   begin
      Current := S;
   end Use_Settings;

   function Settings return Settings_T is (Current);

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
      W : constant Words_T := Words (Current);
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
      --  layout; the manual lists the fields without widths), the words
      --  and their fields in ESP32P4_VDMA_Plan. 7.3: the controller on,
      --  its interrupt as the settings have it
      Set (DMAC_CFG0, W.DMAC_CFG);
      Set (INTCLEAR0, 16#FFFF_FFFF#);
      Set (STATUS_EN0, (Reg (STATUS_EN0) or W.Status_On) and not W.Status_Off);
      Set (CFG0, W.CFG0);
      Set (CFG1, W.CFG1);
      Set (SAR0, Source);
      Set (SAR1, 0);
      Set (DAR0, Bridge_Input);
      Set (DAR1, 0);
      --  7.10: the block in transfers of 64 bits, less one
      Set (BLOCK_TS0, Unsigned_32 (Bytes / 8 - 1));
      Set (CTL0, W.CTL0);
      Set (CTL1, W.CTL1);
      --  7.4: CH1_EN [0] with its write enable [8]
      Set (DMAC_CHEN0, 16#101#);
      Started := True;
   end Start_Frame;

   procedure Stop (Stopped : out Boolean) is
   begin
      Set (DMAC_CHEN0, 16#100#);
      for Poll in 1 .. Enable_Polls loop
         exit when not Enabled;
      end loop;
      Stopped := not Enabled;
   end Stop;

   function Block_Done return Boolean is ((Reg (INTSTATUS0) and 1) /= 0);

   function Enabled return Boolean is ((Reg (DMAC_CHEN0) and 1) /= 0);

   function Channel_Status return Unsigned_32 is (Reg (STATUS0));

   function Source_Address return Unsigned_32 is (Reg (SAR0));

   function Enables return Unsigned_32 is (Reg (DMAC_CHEN0));

   function Interrupts return Unsigned_32 is (Reg (INTSTATUS0));

   procedure Next_Frame (Running : out Boolean) is
   begin
      Set (INTCLEAR0, 16#FFFF_FFFF#);
      Running := Enabled;
   end Next_Frame;

end ESP32P4_VDMA;
