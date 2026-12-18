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

--  The kit's one I2C bus (SDA GPIO7, SCL GPIO8: the codec, the panel's
--  microcontroller and its touch IC) on the ESP32-P4's controller I2C0,
--  master, polled, from the technical reference manual version 1.0
--  alone (chapter 48; the clocks of chapter 12, the pads of chapter 11;
--  the pages at each register in the body). The controller's clock
--  I2C_SCLK is divided from XTAL_CLK, the 40 MHz crystal, never from the
--  core's clock: a start of the core's PLL does not move the bus's rate.
--  Every wait is bounded: no acknowledge, a time-out of the controller,
--  a lost arbitration, a bus that stays busy and a controller that
--  reports nothing are results, never a hang. Entry points: Start once,
--  then any number of Write, Read and Write_Read, one at a time.

with Interfaces;       use Interfaces;
with ESP32P4_I2C_Plan; use ESP32P4_I2C_Plan;

package ESP32P4_I2C is

   Crystal_Hz : constant := 40_000_000;

   type Result_T is
     (OK,
      No_Acknowledge,    --  a byte or the address not acknowledged
      Time_Out,          --  SCL unchanged too long, or a state machine
      Arbitration_Lost,
      Bus_Busy,          --  busy before the start, also after a clear
      Hung,              --  no outcome within the polls
      Short_Read,        --  fewer bytes received than asked
      Not_Started,
      Bad_Length);

   --  The bus clock of I2C0 on (before any access of its registers), its
   --  I2C_SCLK from the crystal through the divider of ESP32P4_I2C_Plan,
   --  the pads open drain through the GPIO matrix, the controller a
   --  master with the timing for Bus_Hz; Bad_Length when the timing is
   --  not valid
   procedure Start (Bus_Hz : Positive := 100_000; Result : out Result_T);

   --  The timing Start set
   function Timing return Timing_T;

   --  Data to the device; Data empty: the address alone (a probe)
   procedure Write
     (Address : Address_T; Data : Byte_Array; Result : out Result_T);

   --  Data'Length bytes from the device
   procedure Read
     (Address : Address_T; Data : out Byte_Array; Result : out Result_T);

   --  Out_Data to the device, a repeated start, then In_Data'Length
   --  bytes from it
   procedure Write_Read
     (Address  : Address_T;
      Out_Data : Byte_Array;
      In_Data  : out Byte_Array;
      Result   : out Result_T);

   --  I2C_INT_RAW_REG and I2C_SR_REG as the last transaction left them
   function Last_Interrupts return Unsigned_32;
   function Last_Status return Unsigned_32;

end ESP32P4_I2C;
