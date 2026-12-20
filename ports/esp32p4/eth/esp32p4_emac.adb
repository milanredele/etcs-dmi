with System;
with System.Storage_Elements; use System.Storage_Elements;
with ESP32P4_EMAC_Ring;        use ESP32P4_EMAC_Ring;

package body ESP32P4_EMAC is

   --  Table 9.3-2: GMAC, Reset and Clock, HP System Register, LP
   --  Always-on Clock and Reset, IO MUX, GPIO Matrix
   EMAC_Base     : constant := 16#5009_8000#;
   Clkrst_Base   : constant := 16#500E_6000#;
   Sysreg_Base   : constant := 16#500E_5000#;
   LP_Clkrst     : constant := 16#5011_1000#;
   IO_MUX_Base   : constant := 16#500E_1000#;
   GPIO_Base     : constant := 16#500E_0000#;

   --  57.7, the EMAC's registers by their offsets
   EMACCONFIG        : constant := EMAC_Base + 16#0000#;
   EMACFF            : constant := EMAC_Base + 16#0004#;
   EMACMIIADDR       : constant := EMAC_Base + 16#0010#;
   EMACMIIDATA       : constant := EMAC_Base + 16#0014#;
   EMACADDR0HIGH     : constant := EMAC_Base + 16#0040#;
   EMACADDR0LOW      : constant := EMAC_Base + 16#0044#;
   DMABUSMODE        : constant := EMAC_Base + 16#1000#;
   DMATXPOLLDEMAND   : constant := EMAC_Base + 16#1004#;
   DMARXPOLLDEMAND   : constant := EMAC_Base + 16#1008#;
   DMARXBASEADDR     : constant := EMAC_Base + 16#100C#;
   DMATXBASEADDR     : constant := EMAC_Base + 16#1010#;
   DMASTATUS         : constant := EMAC_Base + 16#1014#;
   DMAOPERATION_MODE : constant := EMAC_Base + 16#1018#;
   DMAIN_EN          : constant := EMAC_Base + 16#101C#;
   DMAMISSEDFR       : constant := EMAC_Base + 16#1020#;

   --  A bound on every wait for the hardware, in polls
   Max_Polls : constant := 1_000_000;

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

   function Bus_Address (A : System.Address) return Unsigned_32 is
     (Unsigned_32'Mod (To_Integer (A)));

   --  The rings and their buffers, the DMA's memory
   Rx_Table : Rx_Table_T;
   Tx_Table : Tx_Table_T;
   Rx_Buf   : Rx_Buffers_T;
   Tx_Buf   : Tx_Buffers_T;
   Rx_Addr, Rx_Desc : Rx_Addresses_T := (others => 0);
   Tx_Addr, Tx_Desc : Tx_Addresses_T := (others => 0);
   State    : Ring_State_T;

   procedure Start_Clocks_And_Pins is

      --  IO_MUX_GPIOn_REG (11, Register 11.43, 0x0004 + 4 n): MCU_SEL
      --  [14:12], FUN_IE [9]
      procedure Pad (GPIO : Unsigned_32; Func : Unsigned_32; Input : Boolean)
      is
         A : constant Unsigned_32 := IO_MUX_Base + 16#0004# + 4 * GPIO;
      begin
         Set_Field (A, 12, 3, Func);
         Set_Field (A, 9, 1, (if Input then 1 else 0));
      end Pad;

   begin
      --  12, Register 12.7 HP_SYS_CLKRST_SOC_CLK_CTRL1_REG (0x0018):
      --  EMAC_SYS_CLK_EN [13]
      Set_Field (Clkrst_Base + 16#0018#, 13, 1, 1);
      --  22, Register 22.67 HP_SYSTEM_GMAC_CTRL0_REG (0x014C):
      --  SYS_PHY_INTF_SEL [4:2] = 4, RMII
      Set_Field (Sysreg_Base + 16#014C#, 2, 3, 4);
      --  12, Register 12.13 HP_SYS_CLKRST_PERI_CLK_CTRL00_REG (0x0030):
      --  PAD_EMAC_REF_CLK_EN [24] = 0 (the reference clock comes in),
      --  EMAC_RMII_CLK_SRC_SEL [26:25] = 0 (PAD_EMAC_TXRX_CLK),
      --  EMAC_RMII_CLK_EN [27], EMAC_RX_CLK_SRC_SEL [28] = 0,
      --  EMAC_RX_CLK_EN [29]
      Set_Field (Clkrst_Base + 16#0030#, 24, 1, 0);
      Set_Field (Clkrst_Base + 16#0030#, 25, 2, 0);
      Set_Field (Clkrst_Base + 16#0030#, 28, 1, 0);
      Set_Field (Clkrst_Base + 16#0030#, 27, 1, 1);
      Set_Field (Clkrst_Base + 16#0030#, 29, 1, 1);
      --  12, Register 12.14 HP_SYS_CLKRST_PERI_CLK_CTRL01_REG (0x0034):
      --  EMAC_RX_CLK_DIV_NUM [7:0], EMAC_TX_CLK_SRC_SEL [8] = 0,
      --  EMAC_TX_CLK_EN [9], EMAC_TX_CLK_DIV_NUM [17:10]; the divisors are
      --  set by Start for the line's speed
      Set_Field (Clkrst_Base + 16#0034#, 8, 1, 0);
      Set_Field (Clkrst_Base + 16#0034#, 9, 1, 1);
      --  12, Register 12.68 LP_CLKRST_HP_CLK_CTRL_REG (0x0040):
      --  HP_PAD_EMAC_TXRX_CLK_EN [15]
      Set_Field (LP_Clkrst + 16#0040#, 15, 1, 1);

      --  Table 11.14-1, function 3: GMAC_PHY_RXDV (GPIO28), RXD0 (29),
      --  RXD1 (30), TXD0 (34), TXD1 (35), TXEN (49), GMAC_RMII_CLK (50)
      Pad (28, 3, True);
      Pad (29, 3, True);
      Pad (30, 3, True);
      Pad (34, 3, False);
      Pad (35, 3, False);
      Pad (49, 3, False);
      Pad (50, 3, True);

      --  MDC on GPIO31, MDIO on GPIO52 through the matrix (function 1):
      --  GPIO_FUNCn_OUT_SEL_CFG_REG (Register 11.30, 0x0558 + 4 n):
      --  OUT_SEL [8:0], OE_SEL [10] (1: GPIO_ENABLE's bit, 0: the
      --  peripheral's); GPIO_FUNCn_IN_SEL_CFG_REG (Register 11.29, at
      --  0x0158 + 4 n by the register summary: FUNC1 at 0x015C, FUNC253 at
      --  0x054C): IN_SEL [5:0], SIG_IN_SEL [7]; GPIO_ENABLE_W1TS_REG
      --  (0x0024) for GPIO0 .. 31
      Pad (31, 1, False);
      Pad (52, 1, True);
      Set (GPIO_Base + 16#0558# + 4 * 31, 108 or 2**10);
      Set (GPIO_Base + 16#0024#, 2**31);
      Set (GPIO_Base + 16#0558# + 4 * 52, 109);
      Set (GPIO_Base + 16#0158# + 4 * 107, 52 or 2**7);
   end Start_Clocks_And_Pins;

   --  EMACMIIADDR_REG (Register 57.18): MIIDEV [15:11], MIIREG [10:6],
   --  MIICSRCLK [5:2] (0: "APB clock frequency is 80 MHz", MDC the APB
   --  clock / 42; 3 for 40 MHz, / 26; others reserved: the manual names
   --  no value for the box's 100 MHz APB clock, where 0 gives MDC 2.4
   --  MHz, within 2.5 MHz, 1.9 at 80, 1 at the crystal's 40),
   --  MIIWRITE [1], MIIBUSY [0]
   procedure MII_Wait (OK : out Boolean) is
   begin
      for N in 1 .. Max_Polls loop
         if (Reg (EMACMIIADDR) and 1) = 0 then
            OK := True;
            return;
         end if;
      end loop;
      OK := False;
   end MII_Wait;

   procedure MDIO_Read
     (PHY : PHY_Address; Reg : PHY_Register;
      Value : out Unsigned_16; OK : out Boolean) is
   begin
      Value := 0;
      MII_Wait (OK);
      if not OK then
         return;
      end if;
      Set (EMACMIIADDR, Shift_Left (PHY, 11) or Shift_Left (Reg, 6) or 1);
      MII_Wait (OK);
      if OK then
         Value := Unsigned_16 (ESP32P4_EMAC.Reg (EMACMIIDATA) and 16#FFFF#);
      end if;
   end MDIO_Read;

   procedure MDIO_Write
     (PHY : PHY_Address; Reg : PHY_Register;
      Value : Unsigned_16; OK : out Boolean) is
   begin
      MII_Wait (OK);
      if not OK then
         return;
      end if;
      Set (EMACMIIDATA, Unsigned_32 (Value));
      Set (EMACMIIADDR,
           Shift_Left (PHY, 11) or Shift_Left (Reg, 6) or 2 or 1);
      MII_Wait (OK);
   end MDIO_Write;

   procedure Find_PHY
     (PHY : out PHY_Address; Id_1, Id_2 : out Unsigned_16;
      Found : out Boolean)
   is
      type Order_T is array (1 .. 2) of PHY_Address;
      Order      : constant Order_T := (1, 0);
      OK_1, OK_2 : Boolean;
   begin
      for A of Order loop
         MDIO_Read (A, 2, Id_1, OK_1);
         MDIO_Read (A, 3, Id_2, OK_2);
         if OK_1 and then OK_2
           and then Id_1 /= 0 and then Id_1 /= 16#FFFF#
         then
            PHY := A;
            Found := True;
            return;
         end if;
      end loop;
      PHY := 1;
      Found := False;
   end Find_PHY;

   function Link (PHY : PHY_Address) return Link_T is
      Status, Partner : Unsigned_16;
      OK : Boolean;
      L  : Link_T;
   begin
      MDIO_Read (PHY, 1, Status, OK);
      MDIO_Read (PHY, 1, Status, OK);
      L.Up := OK and then (Status and 2#100#) /= 0;
      MDIO_Read (PHY, 5, Partner, OK);
      if OK and then (Partner and 16#01C0#) /= 0 then
         L.Fast := (Partner and 16#0180#) /= 0;
         L.Full := (Partner and 16#0100#) /= 0
           or else (not L.Fast and then (Partner and 16#0040#) /= 0);
      end if;
      return L;
   end Link;

   procedure Start (MAC : MAC_T; Mode : Link_T; OK : out Boolean) is
      Div : constant Unsigned_32 := (if Mode.Fast then 1 else 19);
   begin
      --  the MAC's clocks for the speed: 25 or 2.5 MHz from the 50 MHz
      --  reference (the divisor as DIV_NUM + 1: from memory)
      Set_Field (Clkrst_Base + 16#0034#, 0, 8, Div);
      Set_Field (Clkrst_Base + 16#0034#, 10, 8, Div);

      --  57.5.2: the DMA's reset, DMABUSMODE_REG SW_RST [0]
      Set (DMABUSMODE, 1);
      OK := False;
      for N in 1 .. Max_Polls loop
         if (Reg (DMABUSMODE) and 1) = 0 then
            OK := True;
            exit;
         end if;
      end loop;
      if not OK then
         return;
      end if;
      --  ALT_DESC_SIZE [7] (32-byte descriptors), PROG_BURST_LEN [13:8] 8
      Set (DMABUSMODE, 2**7 or Shift_Left (8, 8));

      for I in Rx_Index loop
         Rx_Addr (I) := Bus_Address (Rx_Buf (I)'Address);
         Rx_Desc (I) := Bus_Address (Rx_Table (I)'Address);
      end loop;
      for I in Tx_Index loop
         Tx_Addr (I) := Bus_Address (Tx_Buf (I)'Address);
         Tx_Desc (I) := Bus_Address (Tx_Table (I)'Address);
      end loop;
      Init_Rx (Rx_Table, State, Rx_Addr, Rx_Desc);
      Init_Tx (Tx_Table, State, Tx_Addr, Tx_Desc);
      Set (DMARXBASEADDR, Rx_Desc (0));
      Set (DMATXBASEADDR, Tx_Desc (0));
      --  no DMA interrupt (DMAIN_EN_REG): polled
      Set (DMAIN_EN, 0);

      --  the station address: byte 0 in ADDR0LOW's bits 7:0, byte 5 in
      --  ADDR0HIGH's bits 15:8 (the DesignWare order, from memory; the
      --  manual names the high register's bits [47:32])
      Set (EMACADDR0HIGH,
           Unsigned_32 (MAC (4)) or Shift_Left (Unsigned_32 (MAC (5)), 8));
      Set (EMACADDR0LOW,
           Unsigned_32 (MAC (0)) or Shift_Left (Unsigned_32 (MAC (1)), 8)
           or Shift_Left (Unsigned_32 (MAC (2)), 16)
           or Shift_Left (Unsigned_32 (MAC (3)), 24));
      --  EMACFF_REG 0: unicast to the station address, broadcast taken
      Set (EMACFF, 0);
      --  EMACCONFIG_REG (Register 57.16): EMACMII [15] (10/100),
      --  EMACFESPEED [14], EMACDUPLEX [11]; EMACCRC_STRIP [25] and
      --  EMACPADCRCSTRIP [7] clear: the FCS reaches the buffer and FL
      --  counts it (ESP32P4_EMAC_Ring.Rx_Verdict)
      Set (EMACCONFIG,
           2**15
           or (if Mode.Fast then 2**14 else 0)
           or (if Mode.Full then 2**11 else 0));

      --  57.5.3, 57.5.4: DMAOPERATION_MODE_REG START_STOP_TRANSMISSION
      --  _COMMAND [13], START_STOP_RX [1]; then EMACTX [3], EMACRX [2]
      Set (DMAOPERATION_MODE, 2**13 or 2**1);
      Set (EMACCONFIG, Reg (EMACCONFIG) or 2**3 or 2**2);
   end Start;

   procedure Send
     (Frame : Buffer_T; Length : Natural; Sent : out Boolean) is
   begin
      Put_Tx (Tx_Table, Tx_Buf, Tx_Addr, Tx_Desc, State, Frame, Length,
              Sent);
      if Sent then
         --  DMATXPOLLDEMAND_REG: any value resumes a suspended transmit
         Set (DMATXPOLLDEMAND, 0);
      end if;
   end Send;

   procedure Receive
     (Frame : out Buffer_T; Length : out Natural; Got : out Boolean)
   is
      Back : Natural;
   begin
      Take_Rx (Rx_Table, Rx_Buf, Rx_Addr, Rx_Desc, State, Frame, Length,
               Got, Back);
      if Back > 0 then
         --  DMARXPOLLDEMAND_REG: resumes a receive suspended for want of
         --  a descriptor
         Set (DMARXPOLLDEMAND, 0);
      end if;
   end Receive;

   function Counters return Counters_T is (State.Counters);

   function DMA_Status return Unsigned_32 is (Reg (DMASTATUS));

   function Missed_Frames return Unsigned_32 is (Reg (DMAMISSEDFR));

   function Snapshot return Snapshot_T is
     (Reg (DMABUSMODE), Reg (DMAOPERATION_MODE), Reg (DMASTATUS),
      Reg (EMACCONFIG), Reg (EMAC_Base + 16#1048#),
      Reg (EMAC_Base + 16#104C#), Tx_Table (0) (0), Rx_Table (0) (0));

end ESP32P4_EMAC;
