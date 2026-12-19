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

--  The words of the VDMA's channel that streams the panel's frame
--  (ESP32P4_VDMA), pure so that the host tests them. The channel repeats
--  one block, the frame, by auto reloading at both ends ([TRM] 7.5.4.2,
--  Table 7.5-1, CFG0 SRC_MULTBLK_TYPE and DST_MULTBLK_TYPE 1). How the
--  next block starts is the Repeat setting: [TRM] 7.5.4.2 "Auto
--  Reloading" (p. 785) has the channel wait until the core clears the
--  block's completion, and "Suspension of Transfers Between Blocks"
--  (p. 788) has that stall follow the block's done interrupt, generated
--  only with DMAC_INT_EN, the channel's status enable and IOC_BLKTFR all
--  1; the two readings are tried on the chip by the settings below.
--  ESP-IDF's DPI panel (esp_lcd_panel_dpi.c, master and v5.5.4, read as
--  documentation, Apache-2.0) takes a third way: one linked-list item,
--  valid and last, the channel enabled again from the transfer-done
--  interrupt of every frame (mipi_dsi_dma_trans_done_cb), with 5
--  outstanding source reads, 2 destination ones, bursts of 512 and 256
--  items and the channel's priority 1 (dw_gdma_channel_alloc_config_t,
--  dw_gdma_block_transfer_config_t of dpi_panel_create_dma_link and
--  dpi_panel_init): IDF_Settings carries its numbers over to our block.

with Interfaces; use Interfaces;

package ESP32P4_VDMA_Plan is

   pragma Pure;

   --  By_Core: the done status raised and its interrupt enabled
   --  (DMAC_INT_EN 1, IOC_BLKTFR 1): the channel stalls after each frame
   --  until the core clears the status. No_Signal: the status raised for
   --  counting, the controller's interrupt off (DMAC_INT_EN 0). No_Status:
   --  no done status at all (IOC_BLKTFR 0, the channel's enables of the
   --  block's done and of the source's and destination's completions 0)
   type Repeat_T is (By_Core, No_Signal, No_Status);

   --  CFG1's SRC_OSR_LMT [26:23] and DST_OSR_LMT [30:27] hold the limit
   --  less one (Register 7.14, p. 812: at most 16)
   subtype Outstanding_T is Positive range 1 .. 16;
   --  CTL0's SRC_MSIZE [17:14] and DST_MSIZE [21:18], the DesignWare
   --  code: 0 one item, N 2 ** (N + 1) items of 64 bits (3: 16, 128 B)
   subtype MSize_T is Natural range 0 .. 9;
   --  CFG1's CH_PRIOR [19:17] (Register 7.14: 0 .. 3, 3 the highest)
   subtype Priority_T is Natural range 0 .. 3;

   type Settings_T is record
      Repeat          : Repeat_T      := By_Core;
      Src_Outstanding : Outstanding_T := 1;
      Dst_Outstanding : Outstanding_T := 1;
      Src_MSize       : MSize_T       := 3;
      Dst_MSize       : MSize_T       := 3;
      Priority        : Priority_T    := 0;
   end record;

   --  The channel as it was before these settings (one outstanding read
   --  each way, bursts of 16, the core clearing each frame)
   Core_Settings : constant Settings_T := (others => <>);

   --  The frame repeated by the channel alone: on the chip (2026-12-19,
   --  the dsi program's variants repeat and selfrun) By_Core and
   --  No_Signal stall after the frame until the core clears its status
   --  (the AXI monitor's windows of the VDMA's reads 0 from the first
   --  second unserved), No_Status reads on unserved (windows of 0x600
   --  beats, as served, ten seconds after the start)
   Self_Settings : constant Settings_T := (Repeat => No_Status, others => <>);

   --  ESP-IDF's numbers on our block, the core clearing each frame
   IDF_Settings : constant Settings_T :=
     (Repeat => By_Core, Src_Outstanding => 5, Dst_Outstanding => 2,
      Src_MSize => 8, Dst_MSize => 7, Priority => 1);

   --  The words Start_Frame writes: DMAC_CFG0 (Register 7.3), CH1_CFG0
   --  and CFG1 (7.13, 7.14), CH1_CTL0 and CTL1 (7.11, 7.12), and the
   --  bits of CH1_INTSTATUS_ENABLE0 (7.23) set (On) and cleared (Off)
   type Words_T is record
      DMAC_CFG, CFG0, CFG1, CTL0, CTL1 : Unsigned_32 := 0;
      Status_On, Status_Off            : Unsigned_32 := 0;
   end record;

   function Words (S : Settings_T) return Words_T;

   --  CH1_STATUS0's DMAC_CHn_CMPLTD_BLK_TFR_SIZE [21:0] (Register 7.27)
   --  fell from Before to After: a block ended and the next began
   function Wrapped (Before, After : Unsigned_32) return Boolean is
     ((After and 16#3F_FFFF#) < (Before and 16#3F_FFFF#));

   --  A test's step of the stream: the settings, whether the core serves
   --  the channel, and for how many seconds
   type Phase_T is record
      Settings : Settings_T;
      Serve    : Boolean  := True;
      Seconds  : Positive := 10;
   end record;

   type Phases_T is array (Positive range <>) of Phase_T;

   --  The tests' step of the stream at a pixel clock of 80 MHz: the
   --  channel as it was but for the repeat, by itself from the stream's
   --  start and not served, for half a minute. A step that restarts a
   --  running channel is not taken: on the chip (2026-12-19) a channel
   --  restarted with 5 outstanding reads read one frame and stood, and
   --  every later stop failed (CH1_EN held, nothing read)
   Phases_80 : constant Phases_T :=
     (1 => (Settings => (Repeat => No_Status, others => <>),
            Serve    => False, Seconds => 30));

end ESP32P4_VDMA_Plan;
