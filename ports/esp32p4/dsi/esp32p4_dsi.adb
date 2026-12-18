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

package body ESP32P4_DSI is

   --  Table 9.3-2: DSI Host, Reset and Clock; reg_base.h: the bridge
   Host_Base   : constant := 16#500A_0000#;
   Bridge_Base : constant := 16#500A_0800#;
   Clkrst_Base : constant := 16#500E_6000#;

   --  12.8, Registers 12.6, 12.7, 12.15, 12.16
   SOC_CLK_CTRL0  : constant := Clkrst_Base + 16#14#;
   SOC_CLK_CTRL1  : constant := Clkrst_Base + 16#18#;
   --  PERI_CLK_CTRL02 and _03 (0x38, 0x3C) are in the spec

   --  44.7.1, the bridge's registers (Registers 44.1 to 44.26)
   BRG_CLK_EN          : constant := Bridge_Base + 16#00#;
   BRG_EN              : constant := Bridge_Base + 16#04#;
   BRG_DMA_REQ_CFG     : constant := Bridge_Base + 16#08#;
   BRG_RAW_NUM_CFG     : constant := Bridge_Base + 16#0C#;
   BRG_PIXEL_TYPE      : constant := Bridge_Base + 16#18#;
   BRG_DPI_V_CFG0      : constant := Bridge_Base + 16#30#;
   BRG_DPI_V_CFG1      : constant := Bridge_Base + 16#34#;
   BRG_DPI_H_CFG0      : constant := Bridge_Base + 16#38#;
   BRG_DPI_H_CFG1      : constant := Bridge_Base + 16#3C#;
   BRG_DPI_MISC_CONFIG : constant := Bridge_Base + 16#40#;
   BRG_DPI_CONFIG_UPDATE : constant := Bridge_Base + 16#44#;
   BRG_HOST_CTRL       : constant := Bridge_Base + 16#80#;
   BRG_DMA_FLOW_CTRL   : constant := Bridge_Base + 16#88#;
   BRG_RAW_BUF_ALMOST_EMPTY_THRD : constant := Bridge_Base + 16#8C#;

   --  44.7.2, the host's registers (Registers 44.39 to 44.82)
   HOST_VERSION_REG      : constant := Host_Base + 16#00#;
   HOST_PWR_UP           : constant := Host_Base + 16#04#;
   HOST_CLKMGR_CFG       : constant := Host_Base + 16#08#;
   HOST_DPI_VCID         : constant := Host_Base + 16#0C#;
   HOST_DPI_COLOR_CODING : constant := Host_Base + 16#10#;
   HOST_DPI_CFG_POL      : constant := Host_Base + 16#14#;
   HOST_PCKHDL_CFG       : constant := Host_Base + 16#2C#;
   HOST_MODE_CFG         : constant := Host_Base + 16#34#;
   HOST_VID_PKT_SIZE     : constant := Host_Base + 16#3C#;
   HOST_VID_NUM_CHUNKS   : constant := Host_Base + 16#40#;
   HOST_VID_NULL_SIZE    : constant := Host_Base + 16#44#;
   HOST_VID_HSA_TIME     : constant := Host_Base + 16#48#;
   HOST_VID_HBP_TIME     : constant := Host_Base + 16#4C#;
   HOST_VID_HLINE_TIME   : constant := Host_Base + 16#50#;
   HOST_VID_VSA_LINES    : constant := Host_Base + 16#54#;
   HOST_VID_VBP_LINES    : constant := Host_Base + 16#58#;
   HOST_VID_VFP_LINES    : constant := Host_Base + 16#5C#;
   HOST_VID_VACTIVE_LINES : constant := Host_Base + 16#60#;
   HOST_CMD_MODE_CFG     : constant := Host_Base + 16#68#;
   HOST_GEN_HDR          : constant := Host_Base + 16#6C#;
   HOST_GEN_PLD_DATA     : constant := Host_Base + 16#70#;
   HOST_LPCLK_CTRL       : constant := Host_Base + 16#94#;
   HOST_PHY_TMR_LPCLK_CFG : constant := Host_Base + 16#98#;
   HOST_PHY_TMR_CFG      : constant := Host_Base + 16#9C#;
   HOST_PHY_RSTZ         : constant := Host_Base + 16#A0#;
   HOST_PHY_IF_CFG       : constant := Host_Base + 16#A4#;
   HOST_PHY_STATUS       : constant := Host_Base + 16#B0#;
   HOST_PHY_TST_CTRL0    : constant := Host_Base + 16#B4#;
   HOST_PHY_TST_CTRL1    : constant := Host_Base + 16#B8#;
   HOST_PHY_TMR_RD_CFG   : constant := Host_Base + 16#F4#;

   --  A bound on every wait for the hardware, in polls
   Max_Polls : constant := 2_000_000;

   Last_PHY_Status : Unsigned_32 := 0;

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

   --  The field of Width bits at bit First of a register set to Value,
   --  the other bits kept
   procedure Set_Field
     (Address : Unsigned_32; First, Width : Natural; Value : Unsigned_32)
   is
      Mask : constant Unsigned_32 := Shift_Left (2**Width - 1, First);
   begin
      Set (Address,
           (Reg (Address) and not Mask)
           or (Shift_Left (Value, First) and Mask));
   end Set_Field;

   --  Two fields of 12 bits, the second at bit 16 (the bridge's DPI_*_CFG)
   function Pair (Low, High : Natural) return Unsigned_32 is
     ((Unsigned_32 (Low) and 16#FFF#)
      or Shift_Left (Unsigned_32 (High) and 16#FFF#, 16));

   function PHY_Status return Unsigned_32 is (Last_PHY_Status);

   function Host_Version return Unsigned_32 is (Reg (HOST_VERSION_REG));

   function Peek (Address : Unsigned_32) return Unsigned_32 is
     (Reg (Address));

   procedure Clear_Bridge_Interrupts is
   begin
      Set (Bridge_Int_Clr, 16#FFFF_FFFF#);
   end Clear_Bridge_Interrupts;

   function Read_Code (Code : Unsigned_8) return Unsigned_8 is
   begin
      Set (HOST_PHY_TST_CTRL0, 2);
      Set (HOST_PHY_TST_CTRL1, 16#1_0000# or Unsigned_32 (Code));
      Set (HOST_PHY_TST_CTRL0, 0);
      Set (HOST_PHY_TST_CTRL1, 0);
      return Unsigned_8 (Shift_Right (Reg (HOST_PHY_TST_CTRL1), 8) and 16#FF#);
   end Read_Code;

   procedure Start_Clocks (DPI_Divider : Positive) is
   begin
      --  Register 12.6: GDMA_CPU_CLK_EN [13], the VDMA's bus clock;
      --  Register 12.7: GDMA_SYS_CLK_EN [5], DSI_SYS_CLK_EN [12]
      Set_Field (SOC_CLK_CTRL0, 13, 1, 1);
      Set_Field (SOC_CLK_CTRL1, 5, 1, 1);
      Set_Field (SOC_CLK_CTRL1, 12, 1, 1);
      --  Register 12.15: MIPI_DSI_DPHY_CLK_SRC_SEL [31:30] 0, PLL_F20M_CLK
      --  for DSI_DPHY_CFG_CLK
      Set_Field (PERI_CLK_CTRL02, 30, 2, 0);
      --  Register 12.16: the PLL's reference from XTAL_CLK [18:16] 0,
      --  undivided [26:19] 0 (a divisor of DIV_NUM + 1, from memory); the
      --  DPI clock from PLL_F240M_CLK [6:5] 1, divided [15:8]; the
      --  enables [0] CFG_CLK, [1] PLL_REFCLK, [7] DPICLK
      Set_Field (PERI_CLK_CTRL03, 16, 3, 0);
      Set_Field (PERI_CLK_CTRL03, 19, 8, 0);
      Set_Field (PERI_CLK_CTRL03, 5, 2, 1);
      Set_Field (PERI_CLK_CTRL03, 8, 8, Unsigned_32 (DPI_Divider - 1));
      Set_Field (PERI_CLK_CTRL03, 0, 1, 1);
      Set_Field (PERI_CLK_CTRL03, 1, 1, 1);
      Set_Field (PERI_CLK_CTRL03, 7, 1, 1);
   end Start_Clocks;

   procedure Setup_Bridge (T : Video_Timing_T) is
      Burst : constant := 256;
   begin
      --  44.6.1: the clock (Register 44.1), RGB888 in and out (44.6:
      --  RAW_TYPE 0, DPI_CONFIG 0, DATA_IN_TYPE 0, DPI_TYPE 0)
      Set (BRG_CLK_EN, 1);
      Set (BRG_PIXEL_TYPE, 0);
      --  44.4.4: the DPI timing in DPI clocks and lines (44.11 to 44.14)
      Set (BRG_DPI_H_CFG0, Pair (H_Total (T), T.H_Active));
      Set (BRG_DPI_H_CFG1, Pair (T.HBP, T.HSA));
      Set (BRG_DPI_V_CFG0, Pair (V_Total (T), T.V_Active));
      Set (BRG_DPI_V_CFG1, Pair (T.VBP, T.VSA));
      --  44.4: the frame's pixel bits / 64, reloaded (RAW_NUM_TOTAL_SET)
      Set (BRG_RAW_NUM_CFG,
           (Unsigned_32 (Raw_Words (T)) and 16#3F_FFFF#) or 16#8000_0000#);
      --  44.6.1: the VDMA the flow controller (44.25), the burst and the
      --  almost-empty threshold 1024 - burst (44.3, 44.26)
      Set (BRG_DMA_FLOW_CTRL, 0);
      Set (BRG_DMA_REQ_CFG, Burst);
      Set (BRG_RAW_BUF_ALMOST_EMPTY_THRD, 1024 - Burst);
      --  44.23: the host's reference and configuration clocks
      Set (BRG_HOST_CTRL, 1);
      Set (BRG_DPI_CONFIG_UPDATE, 1);
   end Setup_Bridge;

   --  One test code and its data through the interface of 43.5.3.1
   --  (Registers 44.76, 44.77): the code latched on TESTCLK's falling
   --  edge with TESTEN, the data on its rising edge without; the places
   --  TESTCLR [0] and TESTCLK [1] of TST_CTRL0, TESTDIN [7:0] and TESTEN
   --  [16] of TST_CTRL1 are from memory (the DesignWare layout)
   procedure Test_Code (Code, Data : Unsigned_8) is
   begin
      Set (HOST_PHY_TST_CTRL0, 2);
      Set (HOST_PHY_TST_CTRL1, 16#1_0000# or Unsigned_32 (Code));
      Set (HOST_PHY_TST_CTRL0, 0);
      Set (HOST_PHY_TST_CTRL1, Unsigned_32 (Code));
      Set (HOST_PHY_TST_CTRL1, Unsigned_32 (Data));
      Set (HOST_PHY_TST_CTRL0, 2);
      Set (HOST_PHY_TST_CTRL0, 0);
   end Test_Code;

   --  Whether all the bits of Mask come in PHY_STATUS within the bound
   function Wait_PHY (Mask : Unsigned_32) return Boolean is
   begin
      for I in 1 .. Max_Polls loop
         Last_PHY_Status := Reg (HOST_PHY_STATUS);
         if (Last_PHY_Status and Mask) = Mask then
            return True;
         end if;
      end loop;
      return False;
   end Wait_PHY;

   procedure Start_Host
     (T : Video_Timing_T; Lanes : Positive; Lane_Mbps : Positive;
      Ref_KHz : Positive; Result : out Status_T)
   is
      P : constant PLL_T := PLL_For (Ref_KHz, Lane_Mbps);
   begin
      Result := OK;
      if not P.Valid then
         Result := PLL_Not_Valid;
         return;
      end if;
      --  44.6.3: the host in reset (44.40), the lanes and the stop
      --  state's wait (44.73), the timing (44.53 to 44.59) in lane byte
      --  clocks and lines, 24 bits (44.43: code 5, from memory), virtual
      --  channel 0, no end-of-transmission packets nor bus turn-around.
      --  From memory (the DesignWare layout; the manual lists the fields
      --  in the order of their bits without widths): N_LANES [1:0] and
      --  PHY_STOP_WAIT_TIME [15:8] of PHY_IF_CFG, each other value a
      --  field from bit 0 of its register with a width that holds it
      Set (HOST_PWR_UP, 0);
      Set (HOST_PHY_IF_CFG,
           Unsigned_32 (Lanes - 1) or Shift_Left (16#28#, 8));
      Set (HOST_DPI_VCID, 0);
      Set (HOST_DPI_COLOR_CODING, 5);
      Set (HOST_DPI_CFG_POL, 0);
      --  the bus turn-around for the panel's answers (BTA_EN [2], the
      --  DesignWare layout's place, from memory)
      Set (HOST_PCKHDL_CFG, 4);
      Set (HOST_VID_PKT_SIZE, Unsigned_32 (T.H_Active));
      Set (HOST_VID_NUM_CHUNKS, 0);
      Set (HOST_VID_NULL_SIZE, 0);
      Set (HOST_VID_HSA_TIME,
           Unsigned_32 (Byte_Clocks (T.HSA, Lane_Mbps, T.Pixel_KHz)));
      Set (HOST_VID_HBP_TIME,
           Unsigned_32 (Byte_Clocks (T.HBP, Lane_Mbps, T.Pixel_KHz)));
      Set (HOST_VID_HLINE_TIME,
           Unsigned_32 (Byte_Clocks (H_Total (T), Lane_Mbps, T.Pixel_KHz)));
      Set (HOST_VID_VSA_LINES, Unsigned_32 (T.VSA));
      Set (HOST_VID_VBP_LINES, Unsigned_32 (T.VBP));
      Set (HOST_VID_VFP_LINES, Unsigned_32 (T.VFP));
      Set (HOST_VID_VACTIVE_LINES, Unsigned_32 (T.V_Active));
      --  the commands in low power (44.60: bits 8 to 19, the maximum
      --  read size at 24: both places from memory), the host in command
      --  mode (44.48)
      Set (HOST_CMD_MODE_CFG, 16#010F_7F00#);
      Set (HOST_MODE_CFG, 1);
      --  the lanes' switching times in lane byte clocks (44.70, 44.71,
      --  44.79; ours, the board's to tune; the two halves at [9:0] and
      --  [25:16], the read time at [14:0]: places from memory)
      Set (HOST_PHY_TMR_LPCLK_CFG, 40 or Shift_Left (40, 16));
      Set (HOST_PHY_TMR_CFG, 40 or Shift_Left (40, 16));
      Set (HOST_PHY_TMR_RD_CFG, 10_000);
      --  44.6.2: the D-PHY shut down and reset (44.72), a TESTCLR pulse
      --  (44.76), the frequency range and the PLL by test codes
      --  (44.4.3.3), the escape clock (44.41: TX_ESC_CLK_DIVISION [7:0],
      --  TO_CLK_DIVISION [15:8], places from memory)
      Set (HOST_PHY_RSTZ, 0);
      Set (HOST_PHY_TST_CTRL0, 1);
      Set (HOST_PHY_TST_CTRL0, 0);
      Test_Code (16#44#, Code_44 (Lane_Mbps));
      Test_Code (16#17#, Code_17 (P));
      Test_Code (16#18#, Code_18_Low (P));
      Test_Code (16#18#, Code_18_High (P));
      Test_Code (16#19#, Code_19);
      Test_Code (16#10#, Code_10 (P));
      Test_Code (16#11#, Code_11 (P));
      Test_Code (16#12#, Code_12 (P));
      Set (HOST_CLKMGR_CFG,
           Unsigned_32 (Escape_Divider (Lane_Mbps)) or Shift_Left (10, 8));
      --  out of shutdown and reset, the clock enabled (44.72: SHUTDOWNZ
      --  [0], RSTZ [1], ENABLECLK [2]); the PLL's lock [0], the stop
      --  states of the clock lane [2] and of the data lanes 0 [4] and 1
      --  [7] (44.82); these places from memory
      Set (HOST_PHY_RSTZ, 7);
      if not Wait_PHY (1) then
         Result := PLL_No_Lock;
         return;
      end if;
      if not Wait_PHY (2#1001_0100#) then
         Result := No_Stop_State;
         return;
      end if;
      Set (HOST_PWR_UP, 1);
   end Start_Host;

   procedure Send (P : Packet_T; Result : out Status_T) is
      --  Register 44.81: GEN_CMD_EMPTY [0], GEN_CMD_FULL [1],
      --  GEN_PLD_W_EMPTY [2], GEN_PLD_W_FULL [3] (places from memory)
      function Bit (N : Natural) return Boolean is
        ((Reg (HOST_CMD_PKT_STATUS) and Shift_Left (1, N)) /= 0);
      Waited : Natural := 0;
   begin
      Result := OK;
      while Bit (1) loop
         Waited := Waited + 1;
         if Waited > Max_Polls then
            Result := Command_FIFO_Full;
            return;
         end if;
      end loop;
      if P.Long then
         for I in 1 .. P.Words loop
            Waited := 0;
            while Bit (3) loop
               Waited := Waited + 1;
               if Waited > Max_Polls then
                  Result := Command_FIFO_Full;
                  return;
               end if;
            end loop;
            Set (HOST_GEN_PLD_DATA, P.Payload (I));
         end loop;
      end if;
      Set (HOST_GEN_HDR, Header (P));
      Waited := 0;
      while not (Bit (0) and then Bit (2)) loop
         Waited := Waited + 1;
         if Waited > Max_Polls then
            Result := Command_Not_Sent;
            return;
         end if;
      end loop;
   end Send;

   procedure DCS_Read (Command : Unsigned_8;
                       Value   : out Unsigned_8;
                       Result  : out Status_T)
   is
      Size : Packet_T;
      Read : Packet_T;
   begin
      Value := 0;
      Size.DT := 16#37#;
      Size.Data_0 := 1;
      Send (Size, Result);
      if Result /= OK then
         return;
      end if;
      Read.DT := 16#06#;
      Read.Data_0 := Command;
      Send (Read, Result);
      if Result /= OK then
         return;
      end if;
      --  Register 44.81: GEN_PLD_R_EMPTY [4] (place from memory, the
      --  chip's 0x00050015 after the writes has it set)
      for Poll in 1 .. Max_Polls loop
         if (Reg (Host_CMD_Pkt_Status) and 16#10#) = 0 then
            Value := Unsigned_8 (Reg (HOST_GEN_PLD_DATA) and 16#FF#);
            return;
         end if;
      end loop;
      Result := No_Answer;
   end DCS_Read;

   procedure Show_Pattern is
   begin
      Set (HOST_VID_MODE_CFG, (Reg (HOST_VID_MODE_CFG) and not 16#0111_0000#)
                              or 16#0001_0000#);
   end Show_Pattern;

   procedure Start_Video is
   begin
      --  44.4.4: the clock lane in high speed, continuous as the text
      --  says (44.69: TXREQUESTCLKHS [0], AUTO_CLKLANE_CTRL [1])
      Set (HOST_LPCLK_CTRL, 3);
      --  44.49: burst mode (2), low power in every blanking period
      --  [13:8], the commands in low power during the video [15]
      Set (HOST_VID_MODE_CFG, 2 or 16#3F00# or 16#8000#);
      Set (HOST_MODE_CFG, 0);
      --  44.6.1: the DPI stream (44.15, latched by 44.16), the bridge
      --  (44.2)
      Set (BRG_DPI_MISC_CONFIG, 1);
      Set (BRG_DPI_CONFIG_UPDATE, 1);
      Set (BRG_EN, 1);
   end Start_Video;

end ESP32P4_DSI;
