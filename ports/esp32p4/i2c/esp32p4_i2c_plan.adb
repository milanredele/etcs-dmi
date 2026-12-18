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

package body ESP32P4_I2C_Plan is

   function Bit (B : Boolean; Place : Natural) return Unsigned_32 is
     (if B then Shift_Left (1, Place) else 0);

   function Command
     (Op        : Natural;
      Bytes     : Natural := 0;
      Ack_Check : Boolean := False;
      Ack_Exp   : Boolean := False;
      Ack_Value : Boolean := False) return Unsigned_32 is
   begin
      return Unsigned_32 (Natural'Min (Bytes, 255))
        or Bit (Ack_Check, 8) or Bit (Ack_Exp, 9) or Bit (Ack_Value, 10)
        or Shift_Left (Unsigned_32 (Op mod 8), 11);
   end Command;

   function Plan
     (Kind     : Kind_T;
      Address  : Address_T;
      Out_Data : Byte_Array;
      In_Count : Natural) return Plan_T
   is
      P : Plan_T;
      M : constant Natural := Out_Data'Length;

      procedure Add (C : Unsigned_32) is
      begin
         P.Commands (P.Count) := C;
         P.Count := P.Count + 1;
      end Add;

      procedure Put (B : Unsigned_8) is
      begin
         P.Tx (P.Tx_Count) := B;
         P.Tx_Count := P.Tx_Count + 1;
      end Put;

      --  the address byte with R/W, the bytes after it, acknowledges
      --  checked (ack_exp 0: an ACK expected)
      procedure Send (Read_Bit : Unsigned_8; With_Data : Boolean) is
      begin
         Add (Command (Op_Write, 1 + (if With_Data then M else 0),
                       Ack_Check => True));
         Put (Shift_Left (Address, 1) or Read_Bit);
         if With_Data then
            for B of Out_Data loop
               Put (B);
            end loop;
         end if;
      end Send;

      --  In_Count bytes, ACK after each but the last, NACK after it
      procedure Receive is
      begin
         if In_Count > 1 then
            Add (Command (Op_Read, In_Count - 1, Ack_Value => False));
         end if;
         Add (Command (Op_Read, 1, Ack_Value => True));
         P.Rx_Count := In_Count;
      end Receive;
   begin
      case Kind is
         when Write =>
            if M > Fifo_Depth - 1 then
               return P;
            end if;
            Add (Command (Op_Restart));
            Send (0, True);
         when Read =>
            if In_Count not in 1 .. Fifo_Depth then
               return P;
            end if;
            Add (Command (Op_Restart));
            Send (1, False);
            Receive;
         when Write_Read =>
            if M not in 1 .. Fifo_Depth - 2
              or else In_Count not in 1 .. Fifo_Depth
            then
               return P;
            end if;
            Add (Command (Op_Restart));
            Send (0, True);
            Add (Command (Op_Restart));
            Send (1, False);
            Receive;
      end case;
      Add (Command (Op_Stop));
      P.Valid := True;
      return P;
   end Plan;

   function Timing (Source_Hz, Bus_Hz : Positive) return Timing_T is
      T      : Timing_T;
      Div    : constant Natural :=
        Natural'Max (1, Source_Hz / Bus_Hz / 100);
      Sclk   : Natural;
      Period : Natural;
      Half   : Natural;
      Limit  : Natural;
   begin
      if Div > 256 then
         return T;
      end if;
      Sclk := Source_Hz / Div;
      --  rounded up: the bus never above the rate asked
      Period := (Sclk + Bus_Hz - 1) / Bus_Hz;
      if Period not in 40 .. 1000 then
         return T;
      end if;
      Half := Period / 2;
      T.Div_Num := Div - 1;
      T.Sclk_Hz := Sclk;
      T.Filter := Natural'Min (7, Period / 12);
      --  tLOW = LOW_PERIOD + 1 = half the period; the rise allowed a
      --  tenth of it (WAIT_HIGH_PERIOD + 1: 1 us at 100 kHz, the
      --  standard mode's tr). Decision: HIGH_PERIOD is the rest of the
      --  period with no rise counted, for the controller ends the wait
      --  when SCL is seen high: on the chip (2026-12-18) the fields of
      --  48.4.7's equation for 100 kHz with the wait in it gave 105
      --  kbit/s over a transaction of 315 bit times, above the standard
      --  mode's 100 kHz; without it the bus runs between Bus_Hz and
      --  Slowest_Hz by the rise the pull-ups give
      T.Low_Period := Half - 1;
      T.Wait_High := Period / 10;
      T.High_Period := Period - 3 - T.Filter - T.Low_Period;
      T.Sda_Sample := (T.Wait_High + T.High_Period) / 2;
      T.Sda_Hold := Half / 4;
      T.Start_Hold := Half - 1;
      T.Restart_Setup := Half - 1;
      T.Stop_Hold := Half - 1;
      T.Stop_Setup := Half - 1;
      --  SCL unchanged for 2 ** (TIME_OUT_VALUE + 1) - 1 cycles ends the
      --  transaction (48.4.8): at least 200 bus periods (2 ms at
      --  100 kHz), a slave's stretching longer than that is a time-out
      Limit := 200 * Period;
      T.Time_Out := 0;
      while 2 ** (T.Time_Out + 1) - 1 < Limit and then T.Time_Out < 22 loop
         T.Time_Out := T.Time_Out + 1;
      end loop;
      T.Valid := True;
      return T;
   end Timing;

   function Bus_Hz (T : Timing_T) return Natural is
   begin
      if not T.Valid then
         return 0;
      end if;
      return T.Sclk_Hz / (T.Low_Period + T.High_Period + 3 + T.Filter);
   end Bus_Hz;

   function Slowest_Hz (T : Timing_T) return Natural is
   begin
      if not T.Valid then
         return 0;
      end if;
      return T.Sclk_Hz
        / (T.Low_Period + T.High_Period + T.Wait_High + 3 + T.Filter);
   end Slowest_Hz;

   function Holds (T : Timing_T) return Boolean is
   begin
      return T.Valid
        and then T.Sclk_Hz / Bus_Hz (T) > 20
        and then T.Sda_Hold + T.Start_Hold > T.Filter + 3
        and then T.Wait_High < T.Sda_Sample
        and then T.Sda_Sample < T.High_Period
        and then T.Sda_Sample
                 < T.Wait_High + T.Start_Hold + T.Restart_Setup
        and then T.Sda_Hold < T.Low_Period;
   end Holds;

   function Holds_With_APB (T : Timing_T; APB_Hz : Positive) return Boolean
   is
   begin
      return T.Valid and then T.Sda_Hold > 4
        and then Unsigned_64 (3) * Unsigned_64 (T.Sclk_Hz)
                 <= Unsigned_64 (T.Sda_Hold - 4) * Unsigned_64 (APB_Hz);
   end Holds_With_APB;

end ESP32P4_I2C_Plan;
