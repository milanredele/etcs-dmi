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

package body ESP32P4_I2C is

   --  Table 9.3-2: I2C0 0x500C_4000, the GPIO matrix 0x500E_0000, the
   --  IO MUX 0x500E_1000, the HP reset and clock registers 0x500E_6000
   I2C_Base    : constant := 16#500C_4000#;
   GPIO_Base   : constant := 16#500E_0000#;
   IO_MUX_Base : constant := 16#500E_1000#;
   Clkrst_Base : constant := 16#500E_6000#;

   --  48.8.1, the controller's registers
   SCL_LOW_PERIOD   : constant := I2C_Base + 16#0000#;
   CTR              : constant := I2C_Base + 16#0004#;
   SR               : constant := I2C_Base + 16#0008#;
   TO               : constant := I2C_Base + 16#000C#;
   FIFO_CONF        : constant := I2C_Base + 16#0018#;
   DATA             : constant := I2C_Base + 16#001C#;
   INT_RAW          : constant := I2C_Base + 16#0020#;
   INT_CLR          : constant := I2C_Base + 16#0024#;
   INT_ENA          : constant := I2C_Base + 16#0028#;
   SDA_HOLD         : constant := I2C_Base + 16#0030#;
   SDA_SAMPLE       : constant := I2C_Base + 16#0034#;
   SCL_HIGH_PERIOD  : constant := I2C_Base + 16#0038#;
   SCL_START_HOLD   : constant := I2C_Base + 16#0040#;
   SCL_RSTART_SETUP : constant := I2C_Base + 16#0044#;
   SCL_STOP_HOLD    : constant := I2C_Base + 16#0048#;
   SCL_STOP_SETUP   : constant := I2C_Base + 16#004C#;
   FILTER_CFG       : constant := I2C_Base + 16#0050#;
   COMD0            : constant := I2C_Base + 16#0058#;
   SCL_SP_CONF      : constant := I2C_Base + 16#0080#;

   --  Register 48.11 I2C_CTR_REG (p. 3020): SDA_FORCE_OUT [0],
   --  SCL_FORCE_OUT [1] (1: direct output, the pads made open drain,
   --  48.4.6's first way), RX_FULL_ACK_LEVEL [3] (its reset value),
   --  MS_MODE [4], TRANS_START [5], CLK_EN [8], ARBITRATION_EN [9],
   --  FSM_RST [10], CONF_UPGATE [11]
   Ctr_Value   : constant Unsigned_32 := 16#0001# or 16#0002# or 16#0008#
                   or 16#0010# or 16#0100# or 16#0200#;
   Trans_Start : constant Unsigned_32 := 2**5;
   FSM_Reset   : constant Unsigned_32 := 2**10;
   Conf_Upgate : constant Unsigned_32 := 2**11;

   --  Register 48.14 I2C_FIFO_CONF_REG (p. 3023): RXFIFO_WM_THRHD [4:0]
   --  0xB, TXFIFO_WM_THRHD [9:5] 0x4, NONFIFO_EN [10] 0 (the FIFO
   --  through I2C_DATA_REG), RX_FIFO_RST [12], TX_FIFO_RST [13],
   --  FIFO_PRT_EN [14] 1: its reset value
   Fifo_Value : constant Unsigned_32 := 16#000B# or 16#0080# or 2**14;
   Fifo_Reset : constant Unsigned_32 := 2**12 or 2**13;

   --  Register 48.21 I2C_INT_RAW_REG (p. 3029): ARBITRATION_LOST [5],
   --  TRANS_COMPLETE [7], TIME_OUT [8], NACK [10], SCL_ST_TO [13],
   --  SCL_MAIN_ST_TO [14]; I2C_INT_CLR_REG clears by the same bits
   Int_Arbitration : constant Unsigned_32 := 2**5;
   Int_Complete    : constant Unsigned_32 := 2**7;
   Int_Time_Out    : constant Unsigned_32 := 2**8;
   Int_Nack        : constant Unsigned_32 := 2**10;
   Int_FSM_Time    : constant Unsigned_32 := 2**13 or 2**14;
   Int_All         : constant Unsigned_32 := 2**19 - 1;

   --  Register 48.18 I2C_SR_REG (p. 3027): BUS_BUSY [4], RXFIFO_CNT
   --  [13:8]
   Bus_Busy_Bit : constant Unsigned_32 := 2**4;

   --  The most polls of a transaction: far above the longest
   --  transaction's time at any core rate (62 bytes at 100 kHz, about
   --  6 ms); the controller's time-outs end a stuck bus before it
   Max_Polls : constant := 2_000_000;

   Started   : Boolean := False;
   The_Time  : Timing_T;
   Last_Int  : Unsigned_32 := 0;
   Last_SR   : Unsigned_32 := 0;

   function Reg (A : Unsigned_32) return Unsigned_32 is
      R : Unsigned_32
        with Import, Volatile,
             Address => To_Address (Integer_Address (A));
   begin
      return R;
   end Reg;

   procedure Set (A : Unsigned_32; V : Unsigned_32) is
      R : Unsigned_32
        with Import, Volatile,
             Address => To_Address (Integer_Address (A));
   begin
      R := V;
   end Set;

   procedure Set_Field (A : Unsigned_32; Low, Width : Natural;
                        V : Unsigned_32) is
      Mask : constant Unsigned_32 := Shift_Left (2**Width - 1, Low);
   begin
      Set (A, (Reg (A) and not Mask) or (Shift_Left (V, Low) and Mask));
   end Set_Field;

   procedure Start_Clocks_And_Pads (T : Timing_T) is

      --  IO_MUX_GPIOn_REG (Register 11.43, 0x0004 + 4 n): FUN_WPU [8]
      --  (the chip's pull-up beside the kit's R49, R50 of 2.2 kOhm),
      --  FUN_IE [9], MCU_SEL [14:12] = 1, the GPIO matrix's function;
      --  GPIO_PINn_REG (Register 11.28, 0x0074 + 4 n): PAD_DRIVER [2] =
      --  1, open drain; GPIO_FUNCn_OUT_SEL_CFG_REG (0x0558 + 4 n):
      --  OUT_SEL [8:0] the signal, OE_SEL [10] = 0 the peripheral's
      --  enable; GPIO_FUNCm_IN_SEL_CFG_REG (0x0158 + 4 m): IN_SEL [5:0]
      --  the pad, SIG_IN_SEL [7]; the signals of Table 11.12-1 (p. 992): 68
      --  i2c0_scl, 69 i2c0_sda; GPIO_ENABLE_W1TS_REG (0x0024)
      procedure Pad (GPIO, Signal : Unsigned_32) is
         Mux : constant Unsigned_32 := IO_MUX_Base + 16#0004# + 4 * GPIO;
      begin
         Set (GPIO_Base + 16#0074# + 4 * GPIO,
              Reg (GPIO_Base + 16#0074# + 4 * GPIO) or 2**2);
         Set_Field (Mux, 8, 1, 1);
         Set_Field (Mux, 9, 1, 1);
         Set_Field (Mux, 12, 3, 1);
         Set (GPIO_Base + 16#0558# + 4 * GPIO, Signal);
         Set (GPIO_Base + 16#0158# + 4 * Signal, GPIO or 2**7);
         Set (GPIO_Base + 16#0024#, Shift_Left (1, Natural (GPIO)));
      end Pad;

   begin
      --  Register 12.8 HP_SYS_CLKRST_SOC_CLK_CTRL2_REG (0x001C, p. 1106):
      --  I2C0_APB_CLK_EN [12], reset value 0: the registers' bus clock,
      --  on before the first access (a read without it ends in a
      --  watchdog's reset on this chip: README, On the board)
      Set_Field (Clkrst_Base + 16#001C#, 12, 1, 1);
      --  Register 12.17 HP_SYS_CLKRST_PERI_CLK_CTRL10_REG (0x0040,
      --  p. 1123): I2C0_CLK_SRC_SEL [0] = 0 XTAL_CLK, I2C0_CLK_EN [1],
      --  I2C0_CLK_DIV_NUM [9:2], NUMERATOR [17:10] = 0, DENOMINATOR
      --  [25:18] = 0
      Set_Field (Clkrst_Base + 16#0040#, 0, 1, 0);
      Set_Field (Clkrst_Base + 16#0040#, 2, 8, Unsigned_32 (T.Div_Num));
      Set_Field (Clkrst_Base + 16#0040#, 10, 16, 0);
      Set_Field (Clkrst_Base + 16#0040#, 1, 1, 1);
      --  SDA on GPIO7, SCL on GPIO8 (README, The board: the I2C row)
      Pad (7, 69);
      Pad (8, 68);
   end Start_Clocks_And_Pads;

   procedure Start (Bus_Hz : Positive := 100_000; Result : out Result_T) is
      T : constant Timing_T := ESP32P4_I2C_Plan.Timing (Crystal_Hz, Bus_Hz);
   begin
      if not T.Valid then
         Result := Bad_Length;
         return;
      end if;
      Start_Clocks_And_Pads (T);
      Set (CTR, Ctr_Value);
      Set (FIFO_CONF, Fifo_Value or Fifo_Reset);
      Set (FIFO_CONF, Fifo_Value);
      Set (INT_ENA, 0);
      --  48.4.7's fields (Registers 48.1 to 48.8, p. 3015-3018)
      Set (SCL_LOW_PERIOD, Unsigned_32 (T.Low_Period));
      Set (SCL_HIGH_PERIOD,
           Unsigned_32 (T.High_Period)
           or Shift_Left (Unsigned_32 (T.Wait_High), 9));
      Set (SDA_HOLD, Unsigned_32 (T.Sda_Hold));
      Set (SDA_SAMPLE, Unsigned_32 (T.Sda_Sample));
      Set (SCL_START_HOLD, Unsigned_32 (T.Start_Hold));
      Set (SCL_RSTART_SETUP, Unsigned_32 (T.Restart_Setup));
      Set (SCL_STOP_HOLD, Unsigned_32 (T.Stop_Hold));
      Set (SCL_STOP_SETUP, Unsigned_32 (T.Stop_Setup));
      --  Register 48.15 I2C_FILTER_CFG_REG (p. 3024): SCL_FILTER_THRES
      --  [3:0], SDA_FILTER_THRES [7:4], SCL_FILTER_EN [8], SDA_FILTER_EN
      --  [9]
      Set (FILTER_CFG,
           Unsigned_32 (T.Filter) or Shift_Left (Unsigned_32 (T.Filter), 4)
           or 2**8 or 2**9);
      --  Register 48.12 I2C_TO_REG (p. 3022): TIME_OUT_VALUE [4:0],
      --  TIME_OUT_EN [5]
      Set (TO, Unsigned_32 (T.Time_Out) or 2**5);
      --  48.4.5: the fields above reach the controller's clock domain
      Set (CTR, Ctr_Value or Conf_Upgate);
      The_Time := T;
      Started := True;
      Result := OK;
   end Start;

   function Timing return Timing_T is (The_Time);

   --  Nine SCL pulses (48.4.4, Register 48.16 I2C_SCL_SP_CONF_REG,
   --  p. 3025: SCL_RST_SLV_EN [0], SCL_RST_SLV_NUM [5:1]) after a reset
   --  of the state machine: a slave left in the middle of a byte lets
   --  SDA go
   procedure Clear_Bus is
   begin
      Set (CTR, Ctr_Value or FSM_Reset);
      Set (SCL_SP_CONF, Shift_Left (9, 1) or 1);
      Set (CTR, Ctr_Value or Conf_Upgate);
      for N in 1 .. Max_Polls loop
         exit when (Reg (SCL_SP_CONF) and 1) = 0;
      end loop;
      Set (SCL_SP_CONF, 0);
      Set (CTR, Ctr_Value or Conf_Upgate);
   end Clear_Bus;

   procedure Run (P : Plan_T; In_Data : out Byte_Array; Result : out Result_T)
   is
      Raw : Unsigned_32 := 0;
      Got : Natural;
   begin
      In_Data := (others => 0);
      if not Started then
         Result := Not_Started;
         return;
      elsif not P.Valid or else P.Rx_Count /= In_Data'Length then
         Result := Bad_Length;
         return;
      end if;
      if (Reg (SR) and Bus_Busy_Bit) /= 0 then
         Clear_Bus;
         if (Reg (SR) and Bus_Busy_Bit) /= 0 then
            Last_SR := Reg (SR);
            Result := Bus_Busy;
            return;
         end if;
      end if;
      Set (INT_CLR, Int_All);
      Set (FIFO_CONF, Fifo_Value or Fifo_Reset);
      Set (FIFO_CONF, Fifo_Value);
      for I in 0 .. P.Tx_Count - 1 loop
         Set (DATA, Unsigned_32 (P.Tx (I)));
      end loop;
      for I in Command_List'Range loop
         Set (COMD0 + 4 * Unsigned_32 (I),
              (if I < P.Count then P.Commands (I) else 0));
      end loop;
      Set (CTR, Ctr_Value or Trans_Start);
      Result := Hung;
      for N in 1 .. Max_Polls loop
         Raw := Reg (INT_RAW);
         if (Raw and Int_Nack) /= 0 then
            Result := No_Acknowledge;
         elsif (Raw and (Int_Time_Out or Int_FSM_Time)) /= 0 then
            Result := Time_Out;
         elsif (Raw and Int_Arbitration) /= 0 then
            Result := Arbitration_Lost;
         elsif (Raw and Int_Complete) /= 0 then
            Result := OK;
         end if;
         exit when Result /= Hung;
      end loop;
      --  after a NACK the controller sends the STOP itself (48.4.9):
      --  the bus's end waited for, bounded
      for N in 1 .. Max_Polls loop
         exit when (Reg (SR) and Bus_Busy_Bit) = 0;
      end loop;
      Last_Int := Raw;
      Last_SR := Reg (SR);
      Set (INT_CLR, Int_All);
      if Result /= OK then
         Set (CTR, Ctr_Value or FSM_Reset);
         return;
      end if;
      Got := Natural (Shift_Right (Last_SR, 8) and 16#3F#);
      if Got < In_Data'Length then
         Result := Short_Read;
      end if;
      for I in In_Data'Range loop
         In_Data (I) := Unsigned_8 (Reg (DATA) and 16#FF#);
      end loop;
   end Run;

   procedure Write
     (Address : Address_T; Data : Byte_Array; Result : out Result_T)
   is
      None : Byte_Array (1 .. 0);
   begin
      Run (Plan (Write, Address, Data, 0), None, Result);
   end Write;

   procedure Read
     (Address : Address_T; Data : out Byte_Array; Result : out Result_T)
   is
      None : constant Byte_Array (1 .. 0) := (others => 0);
   begin
      Run (Plan (Read, Address, None, Data'Length), Data, Result);
   end Read;

   procedure Write_Read
     (Address  : Address_T;
      Out_Data : Byte_Array;
      In_Data  : out Byte_Array;
      Result   : out Result_T) is
   begin
      Run (Plan (Write_Read, Address, Out_Data, In_Data'Length),
           In_Data, Result);
   end Write_Read;

   function Last_Interrupts return Unsigned_32 is (Last_Int);
   function Last_Status return Unsigned_32 is (Last_SR);

end ESP32P4_I2C;
