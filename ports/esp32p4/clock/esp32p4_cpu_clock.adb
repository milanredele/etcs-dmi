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

--  The registers, by the manual (TRM 1.0) where it has them:
--  HP_SYS_CLKRST at 0x500E_6000 (Table 9.3-2): ROOT_CLK_CTRL0..2 at 0x04,
--  0x08, 0x0C (Registers 12.2 to 12.4; SOC_CLK_DIV_UPDATE bit 4 of
--  CTRL0, "updates ... take effect only after" it, 12.2.4.1), ANA_PLL_
--  CTRL0 at 0xBC (Register 12.47: CPU_PLL_CAL_END bit 2, CPU_PLL_CAL_STOP
--  bit 3, by the fields' order); LP_CLKRST at 0x5011_1000, HP_CLK_CTRL
--  0x40 (Register 12.68: HP_ROOT_CLK_SRC_SEL 1:0, Table 12.2-1: 0 the
--  crystal, 1 the CPLL; HP_CPLL_400M_CLK_EN bit 21 by the fields' order);
--  the PMU at 0x5011_5000, PMU_IMM_HP_CK_POWER 0xCC (Register 16.28,
--  write-triggered: TIE_HIGH_GLOBAL_PLL_ICG 20:17, TIE_HIGH_XPD_PLL_I2C
--  26:23, TIE_HIGH_XPD_PLL 30:27, bit 0 of each bitmap the CPLL, 16.4);
--  LPPERI_CLK_EN at 0x5012_0000 (Register 12.73, CK_EN_LP_I2CMST bit 26
--  by the fields' order); the analog I2C master at 0x5012_4000 (chapter
--  49: I2C0_CTRL 0x00 with the slave in 7:0, the register in 15:8, the
--  data in 23:16, write bit 24, BUSY bit 25; ANA_CONF2 0x20, bit 11 the
--  CPU_PLL on I2C0). What the manual does not give, from ESP-IDF's
--  sources (Apache-2.0, read as documentation, the numbers only): the
--  CPLL's analog slave 0x67 and its registers (soc/regi2c_cpll.h, through
--  ESP32P4_Clock_Plan), OR_LOCK bit 7 of its register 8 (the same file),
--  the order of the steps (esp_hw_support/port/esp32p4/rtc_clk.c,
--  rtc_clk_cpu_freq_set_config, rtc_clk_cpll_configure: the CPLL powered
--  by clk_ll_cpll_enable, the calibration started, the three registers
--  written, its end awaited, 10 us, stopped; then rtc_clk_cpu_freq_to_
--  cpll_mhz: going up, the APB, system, memory, then the core's divider,
--  each applied by the update bit, then the root's source) and the
--  master's selection (esp_rom/patches/esp_rom_regi2c_esp32p4.c,
--  regi2c_enable_block, which also clears an ANA_CONF1 the manual does
--  not list: not written here).

with System.Storage_Elements; use System.Storage_Elements;
with ESP32P4_Clock_Plan;      use ESP32P4_Clock_Plan;

package body ESP32P4_CPU_Clock is

   function Reg (Address : Integer_Address) return Unsigned_32 is
      R : Unsigned_32 with Import, Volatile, Address => To_Address (Address);
   begin
      return R;
   end Reg;

   procedure Set (Address : Integer_Address; Value : Unsigned_32) is
      R : Unsigned_32 with Import, Volatile, Address => To_Address (Address);
   begin
      R := Value;
   end Set;

   Root_Ctrl0   : constant := 16#500E_6004#;
   Root_Ctrl1   : constant := 16#500E_6008#;
   Root_Ctrl2   : constant := 16#500E_600C#;
   Ana_PLL_Ctrl : constant := 16#500E_60BC#;
   HP_Clk_Ctrl  : constant := 16#5011_1040#;
   PMU_Power    : constant := 16#5011_50CC#;
   LP_Clk_En    : constant := 16#5012_0000#;
   Ana_I2C0     : constant := 16#5012_4000#;
   Ana_Conf2    : constant := 16#5012_4020#;

   Div_Update     : constant Unsigned_32 := 2**4;
   CPLL_Cal_End   : constant Unsigned_32 := 2**2;
   CPLL_Cal_Stop  : constant Unsigned_32 := 2**3;
   CPLL_Clk_En    : constant Unsigned_32 := 2**21;
   XPD_CPLL       : constant Unsigned_32 := 2**27;
   XPD_CPLL_I2C   : constant Unsigned_32 := 2**23;
   CPLL_ICG       : constant Unsigned_32 := 2**17;
   I2C_Mst_Clk    : constant Unsigned_32 := 2**26;
   Sel_CPU_PLL    : constant Unsigned_32 := 2**11;
   Busy           : constant Unsigned_32 := 2**25;
   Write_Bit      : constant Unsigned_32 := 2**24;

   CPLL_Slave : constant := 16#67#;
   Lock_Reg   : constant := 8;
   Lock_Bit   : constant Unsigned_8 := 2**7;

   --  The bounds of the waits, in polls: an analog transfer and a
   --  divider's update take a few bus cycles, the calibration some tens
   --  of microseconds (none of it documented: generous counts, about
   --  50 ms and 500 ms of polls on the crystal)
   Bus_Polls : constant := 100_000;
   Cal_Polls : constant := 1_000_000;

   Result    : Outcome_T := Not_Started;
   --  The root clock's rate in MHz: the crystal's, or the CPLL's
   Root      : Natural := Crystal_MHz;
   Lock_Seen : Unsigned_8 := 0;

   function Bus_Idle return Boolean is
   begin
      for I in 1 .. Bus_Polls loop
         if (Reg (Ana_I2C0) and Busy) = 0 then
            return True;
         end if;
      end loop;
      return False;
   end Bus_Idle;

   procedure Analog_Read
     (Reg_No : Unsigned_8; Value : out Unsigned_8; OK : out Boolean) is
   begin
      Value := 0;
      Set (Ana_Conf2, Sel_CPU_PLL);
      OK := Bus_Idle;
      if OK then
         Set (Ana_I2C0, CPLL_Slave + Unsigned_32 (Reg_No) * 2**8);
         OK := Bus_Idle;
         if OK then
            Value := Unsigned_8 (Shift_Right (Reg (Ana_I2C0), 16) and 16#FF#);
         end if;
      end if;
   end Analog_Read;

   procedure Analog_Write (Reg_No, Value : Unsigned_8; OK : out Boolean) is
   begin
      Set (Ana_Conf2, Sel_CPU_PLL);
      OK := Bus_Idle;
      if OK then
         Set (Ana_I2C0, CPLL_Slave + Unsigned_32 (Reg_No) * 2**8
                          + Unsigned_32 (Value) * 2**16 + Write_Bit);
         OK := Bus_Idle;
      end if;
   end Analog_Write;

   --  A divider's update applied and awaited
   function Update_Ends return Boolean is
   begin
      Set (Root_Ctrl0, Reg (Root_Ctrl0) or Div_Update);
      for I in 1 .. Bus_Polls loop
         if (Reg (Root_Ctrl0) and Div_Update) = 0 then
            return True;
         end if;
      end loop;
      return False;
   end Update_Ends;

   --  The CPLL powered, calibrated at P and locked
   procedure Bring_Up (P : PLL_T; Outcome : out Outcome_T) is
      OK    : Boolean;
      Ended : Boolean := False;
   begin
      Set (LP_Clk_En, Reg (LP_Clk_En) or I2C_Mst_Clk);
      Set (PMU_Power, XPD_CPLL or XPD_CPLL_I2C);
      Set (PMU_Power, CPLL_ICG);
      Set (HP_Clk_Ctrl, Reg (HP_Clk_Ctrl) or CPLL_Clk_En);
      Set (Ana_PLL_Ctrl, Reg (Ana_PLL_Ctrl) and not CPLL_Cal_Stop);
      Analog_Write (2, Ref_Div_Byte (P), OK);
      if OK then
         Analog_Write (3, Div_Byte (P), OK);
      end if;
      if OK then
         Analog_Write (6, Dcur_Byte, OK);
      end if;
      if OK then
         for I in 1 .. Cal_Polls loop
            Ended := (Reg (Ana_PLL_Ctrl) and CPLL_Cal_End) /= 0;
            exit when Ended;
         end loop;
         --  10 us after the end: 400 polls on the crystal at least
         for I in 1 .. 400 loop
            Ended := Ended and then (Reg (Ana_PLL_Ctrl) and CPLL_Cal_End) /= 0;
         end loop;
      end if;
      Set (Ana_PLL_Ctrl, Reg (Ana_PLL_Ctrl) or CPLL_Cal_Stop);
      if not OK then
         Outcome := No_Analog_Bus;
      elsif not Ended then
         Outcome := No_Calibration;
      else
         Analog_Read (Lock_Reg, Lock_Seen, OK);
         Outcome := (if not OK then No_Analog_Bus
                     elsif (Lock_Seen and Lock_Bit) = 0 then No_Lock
                     else On_PLL);
      end if;
   end Bring_Up;

   --  The tree's dividers for the target, the larger ones first, each
   --  applied by its update; the root switched to the CPLL last
   procedure Switch (T : Tree_T; Outcome : out Outcome_T) is
   begin
      Set (Root_Ctrl2, Ctrl2 (T));
      if Update_Ends then
         Set (Root_Ctrl1, Ctrl1 (T));
         if Update_Ends then
            Set (Root_Ctrl0, Ctrl0 (Reg (Root_Ctrl0), T));
            if Update_Ends then
               Set (HP_Clk_Ctrl, (Reg (HP_Clk_Ctrl) and not 3) or 1);
               Outcome := On_PLL;
               return;
            end if;
         end if;
      end if;
      Outcome := No_Divider;
   end Switch;

   procedure Start
     (Rate_MHz : Natural := Unswitched_Max_CPU_MHz;
      Mem_MHz  : Natural := Unswitched_Max_Mem_MHz) is
      P    : PLL_T;
      T    : Tree_T;
      OK_P : Boolean;
      OK_T : Boolean;
      Old  : constant Tree_T :=
        Tree_Of (Reg (Root_Ctrl0), Reg (Root_Ctrl1), Reg (Root_Ctrl2));
   begin
      Root := Crystal_MHz;
      if (Reg (HP_Clk_Ctrl) and 3) = 1 then
         Result := Already_On_PLL;
         Analog_Read (3, P.Div_7_0, OK_P);
         Root := PLL_MHz (P, Crystal_MHz);
         --  the lock as the reset left it, for the line
         Analog_Read (Lock_Reg, Lock_Seen, OK_T);
         return;
      end if;
      PLL_For (Rate_MHz, Crystal_MHz, P, OK_P);
      Tree_For (PLL_MHz (P, Crystal_MHz), Rate_MHz, T, OK_T, Mem_MHz);
      if not (OK_P and OK_T) then
         Result := No_Plan;
         return;
      end if;
      Bring_Up (P, Result);
      if Result = On_PLL then
         Switch (T, Result);
         if Result = On_PLL then
            Root := PLL_MHz (P, Crystal_MHz);
         else
            --  a divider stuck: the old ones back, still on the crystal
            Set (Root_Ctrl2, Ctrl2 (Old));
            Set (Root_Ctrl1, Ctrl1 (Old));
            Set (Root_Ctrl0, Ctrl0 (Reg (Root_Ctrl0), Old) or Div_Update);
         end if;
      end if;
   end Start;

   function Outcome return Outcome_T is (Result);

   function Tree_Now return Tree_T is
     (Tree_Of (Reg (Root_Ctrl0), Reg (Root_Ctrl1), Reg (Root_Ctrl2)));

   function CPU_MHz return Natural is (Rates (Root, Tree_Now).CPU);

   --  The decimal digits of N (up to four: the rates in MHz)
   function Img (N : Natural) return String is
      D : constant String := "0123456789";
      function Digit (V : Natural) return Character is (D (V mod 10 + 1));
   begin
      if N < 10 then
         return (1 => Digit (N));
      elsif N < 100 then
         return (Digit (N / 10), Digit (N));
      elsif N < 1000 then
         return (Digit (N / 100), Digit (N / 10), Digit (N));
      else
         return (Digit (N / 1000), Digit (N / 100), Digit (N / 10),
                 Digit (N));
      end if;
   end Img;

   function Hex2 (B : Unsigned_8) return String is
      D : constant String := "0123456789abcdef";
   begin
      return "0x" & D (Natural (B / 16) + 1) & D (Natural (B mod 16) + 1);
   end Hex2;

   function Report return String is
      R : constant Rates_T := Rates (Root, Tree_Now);
   begin
      return "clock: " & Outcome_T'Image (Result)
        & (if Result in On_PLL | Already_On_PLL then ", cpll "
           else ", crystal kept, ")
        & "cpu " & Img (R.CPU) & " mem " & Img (R.Mem) & " sys "
        & Img (R.Sys) & " apb " & Img (R.APB) & " MHz, cpll reg8 "
        & Hex2 (Lock_Seen);
   end Report;

   function Mem_MHz return Natural is
      Source  : constant Unsigned_32 := Reg (HP_Clk_Ctrl) and 3;
      P       : PLL_T;
      OK_Ref  : Boolean := True;
      OK_Div  : Boolean := True;
      Root_Is : Natural := Crystal_MHz;
   begin
      if Source = 1 then
         Analog_Read (2, P.Ref_Div, OK_Ref);
         Analog_Read (3, P.Div_7_0, OK_Div);
         Root_Is := (if OK_Ref and OK_Div then PLL_MHz (P, Crystal_MHz) else 0);
      elsif Source /= 0 then
         Root_Is := 0;
      end if;
      return Rates (Root_Is, Tree_Now).Mem;
   end Mem_MHz;

end ESP32P4_CPU_Clock;
