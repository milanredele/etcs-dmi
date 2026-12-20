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

package body ESP32P4_VDMA_Plan is

   --  CH1_INTSTATUS_ENABLE0's bits of the block's done [0] and of the
   --  source's [3] and destination's [4] transaction completions
   Completion_Bits : constant Unsigned_32 := 16#19#;

   function Words (S : Settings_T) return Words_T is
      W : Words_T;
   begin
      --  DMAC_EN [0], INT_EN [1]
      W.DMAC_CFG := (if S.Repeat = No_Signal then 1 else 3);
      --  SRC_MULTBLK_TYPE [1:0] and DST_MULTBLK_TYPE [3:2] 1: auto reloading
      W.CFG0 := 5;
      --  memory to peripheral, the VDMA the flow controller (TT_FC [2:0]
      --  1), the source's handshake by software (HS_SEL_SRC [3]), the
      --  destination's by the hardware interface 0, the DSI (HS_SEL_DST
      --  [4] 0, DST_PER 0)
      W.CFG1 := 1 or (if S.HS_Sel_Src then 16#8# else 0)
        or Shift_Left (Unsigned_32 (S.Priority), 17)
        or Shift_Left (Unsigned_32 (S.Src_Outstanding - 1), 23)
        or Shift_Left (Unsigned_32 (S.Dst_Outstanding - 1), 27);
      --  AXI master 1 both sides (SMS [0], DMS [2] 0), the source
      --  incremented (SINC [4] 0), the destination fixed (DINC [6] 1),
      --  64-bit transfers (SRC_TR_WIDTH [10:8], DST_TR_WIDTH [13:11] 3),
      --  the bursts' items (SRC_MSIZE [17:14], DST_MSIZE [21:18])
      W.CTL0 := 16#40# or 16#300# or 16#1800#
        or Shift_Left (Unsigned_32 (S.Src_MSize), 14)
        or Shift_Left (Unsigned_32 (S.Dst_MSize), 18);
      --  IOC_BLKTFR [26] (bit 58 of the channel's CTL)
      W.CTL1 := (if S.Repeat = No_Status then 0 else 16#0400_0000#);
      if S.Repeat = No_Status then
         W.Status_Off := Completion_Bits;
      else
         W.Status_On := Completion_Bits;
      end if;
      return W;
   end Words;

   procedure Sample (F : in out Figure_T; Source : Unsigned_32) is
   begin
      F.Moved := Source /= F.Last;
      if Source < F.Last then
         F.Frames := F.Frames + 1;
      elsif not F.Moved then
         F.Stood := F.Stood + 1;
      end if;
      if F.Moved then
         F.Still := 0;
      elsif F.Still < Natural'Last then
         F.Still := F.Still + 1;
      end if;
      F.Last := Source;
   end Sample;

end ESP32P4_VDMA_Plan;
