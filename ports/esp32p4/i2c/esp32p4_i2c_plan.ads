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

--  The arithmetic of the ESP32-P4's I2C master, without a register
--  touched: the divider of the controller's clock I2C_SCLK and the SCL
--  timing fields from the source clock's rate and the bus rate, and the
--  command list with the bytes of the transmit FIFO for a write, a read
--  or a write then a read after a repeated start. Every field and
--  equation is the technical reference manual's, version 1.0, chapter
--  48: the divisor I2C_SCLK_DIV_NUM + 1 + A / B (48.4.1, A and B left 0
--  here), the timing equations and the six constraints of 48.4.7
--  (p. 2985-2986), the command registers of Figure 48.4-2 (p. 2987:
--  byte_num [7:0], ack_check_en [8], ack_exp [9], ack_value [10],
--  op_code [13:11], CMD_DONE [31]) and their op codes (48.4.9), the
--  32-byte TX and RX RAMs (48.4.10), the read of 48.6.5 (an ACK for each
--  byte but the last, a NACK for the last). Tested on the host by
--  obj/esp32p4_i2c_test; ESP32P4_I2C writes what it gives.

with Interfaces; use Interfaces;

package ESP32P4_I2C_Plan is

   type Byte_Array is array (Natural range <>) of Unsigned_8;

   subtype Address_T is Unsigned_8 range 0 .. 16#7F#;

   --  The depth of the TX RAM and of the RX RAM (48.4.10)
   Fifo_Depth : constant := 32;

   --  The op codes of 48.4.9
   Op_Write   : constant := 1;
   Op_Stop    : constant := 2;
   Op_Read    : constant := 3;
   Op_End     : constant := 4;
   Op_Restart : constant := 6;

   --  One command register's value (CMD_DONE clear); Bytes 0 .. 255
   function Command
     (Op        : Natural;
      Bytes     : Natural := 0;
      Ack_Check : Boolean := False;
      Ack_Exp   : Boolean := False;
      Ack_Value : Boolean := False) return Unsigned_32;

   Max_Commands : constant := 8;
   type Command_List is array (0 .. Max_Commands - 1) of Unsigned_32;

   type Kind_T is (Write, Read, Write_Read);

   --  What one transaction needs: the commands for COMD0 onwards, the
   --  bytes for the TX FIFO (the address bytes with their R/W bit among
   --  them), and the number of bytes the RX FIFO gets. Not Valid when the
   --  lengths do not fit the RAMs: a write of 0 .. 31 bytes (0: the
   --  address alone, the scan's probe), a read of 1 .. 32, a write then
   --  read of 1 .. 30 then 1 .. 32
   type Plan_T is record
      Valid    : Boolean := False;
      Commands : Command_List := (others => 0);
      Count    : Natural range 0 .. Max_Commands := 0;
      Tx       : Byte_Array (0 .. Fifo_Depth - 1) := (others => 0);
      Tx_Count : Natural range 0 .. Fifo_Depth := 0;
      Rx_Count : Natural range 0 .. Fifo_Depth := 0;
   end record;

   function Plan
     (Kind     : Kind_T;
      Address  : Address_T;
      Out_Data : Byte_Array;
      In_Count : Natural) return Plan_T;

   --  The clock and the SCL timing for one source rate and bus rate: the
   --  register values as the manual names them (a period field holds the
   --  cycles less one where its equation says + 1)
   type Timing_T is record
      Valid         : Boolean := False;
      Div_Num       : Natural range 0 .. 255 := 0;
      Sclk_Hz       : Natural := 0;
      Low_Period    : Natural range 0 .. 511 := 0;
      High_Period   : Natural range 0 .. 511 := 0;
      Wait_High     : Natural range 0 .. 127 := 0;
      Sda_Hold      : Natural range 0 .. 511 := 0;
      Sda_Sample    : Natural range 0 .. 511 := 0;
      Start_Hold    : Natural range 0 .. 511 := 0;
      Restart_Setup : Natural range 0 .. 511 := 0;
      Stop_Hold     : Natural range 0 .. 511 := 0;
      Stop_Setup    : Natural range 0 .. 511 := 0;
      Filter        : Natural range 0 .. 15 := 0;
      Time_Out      : Natural range 0 .. 31 := 0;
   end record;

   --  The SCL period is aimed at 100 I2C_SCLK cycles (the manual's floor
   --  is 20, 48.4.7 constraint 1): the divisor is the source's rate over
   --  100 bus periods, at least 1; Valid when the period is 40 .. 1000
   --  cycles
   function Timing (Source_Hz, Bus_Hz : Positive) return Timing_T;

   --  The bus rate a timing gives when SCL rises at once: 48.4.7's
   --  equation without the rise, I2C_SCLK / (LOW_PERIOD + HIGH_PERIOD +
   --  3 + SCL_FILTER_THRES), at most the rate asked; 0 when not Valid
   function Bus_Hz (T : Timing_T) return Natural;

   --  The rate when SCL takes the whole wait to rise: the equation with
   --  WAIT_HIGH_PERIOD in it
   function Slowest_Hz (T : Timing_T) return Natural;

   --  The constraints 1, 3, 4 and 5 of 48.4.7 and a positive tSU:DAT
   --  (LOW_PERIOD - SDA_HOLD_TIME); 2 needs the APB clock's rate
   --  (Holds_With_APB), 6 is the slave's stretching, not used
   function Holds (T : Timing_T) return Boolean;

   --  Constraint 2: 3 x I2C_SCLK <= (SDA_HOLD_TIME - 4) x APB_CLK
   function Holds_With_APB (T : Timing_T; APB_Hz : Positive) return Boolean;

end ESP32P4_I2C_Plan;
