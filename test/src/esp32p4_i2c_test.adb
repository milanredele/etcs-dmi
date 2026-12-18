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

--  The host's checks of the DMI board's I2C arithmetic: the command
--  registers' encoding (TRM 1.0 Figure 48.4-2), the command lists of a
--  probe, a write, a read and a write then read with their FIFO bytes
--  and their limits, the divider and the SCL timing against 48.4.7's
--  equation and constraints over a sweep of bus rates, the panel's start
--  sequence over I2C (ESP32P4_Panel_Power) and the touch IC's
--  configuration (GT9271_Report.Parse_Config).

with Ada.Command_Line;
with Ada.Text_IO;         use Ada.Text_IO;
with Interfaces;          use Interfaces;
with ESP32P4_I2C_Plan;    use ESP32P4_I2C_Plan;
with ESP32P4_Panel_Power; use ESP32P4_Panel_Power;
with GT9271_Report;

procedure ESP32P4_I2C_Test is

   Checks, Failures : Natural := 0;

   procedure Check (OK : Boolean; What : String) is
   begin
      Checks := Checks + 1;
      if not OK then
         Failures := Failures + 1;
         Put_Line ("FAILED: " & What);
      end if;
   end Check;

   function Same (P : Plan_T; Cmds : Command_List; Count : Natural;
                  Tx : Byte_Array; Rx : Natural) return Boolean is
   begin
      if not P.Valid or else P.Count /= Count or else P.Rx_Count /= Rx
        or else P.Tx_Count /= Tx'Length
      then
         return False;
      end if;
      for I in 0 .. Count - 1 loop
         if P.Commands (I) /= Cmds (I) then
            return False;
         end if;
      end loop;
      for I in 0 .. Tx'Length - 1 loop
         if P.Tx (I) /= Tx (Tx'First + I) then
            return False;
         end if;
      end loop;
      return True;
   end Same;

   None : constant Byte_Array (1 .. 0) := (others => 0);
   Restart : constant := 16#3000#;
   Stop    : constant := 16#1000#;

   procedure Commands is
   begin
      Check (Command (Op_Write, 1, Ack_Check => True) = 16#0901#,
             "a WRITE of one byte with its ACK checked");
      Check (Command (Op_Restart) = Restart, "RSTART");
      Check (Command (Op_Stop) = Stop, "STOP");
      Check (Command (Op_End) = 16#2000#, "END");
      Check (Command (Op_Read, 1, Ack_Value => True) = 16#1C01#,
             "a READ of one byte answered by a NACK");
      Check (Command (Op_Read, 31) = 16#181F#, "a READ of 31 ACKed");
      Check (Command (Op_Write, 1, Ack_Exp => True) = 16#0A01#,
             "ack_exp at bit 9");
      Check (Command (Op_Write, 300) = 16#08FF#, "byte_num at 255 most");
   end Commands;

   procedure Plans is
      Big : constant Byte_Array (0 .. 31) := (others => 16#AA#);
   begin
      Check (Same (Plan (Write, 16#18#, None, 0),
                   (Restart, 16#0901#, Stop, others => 0), 3,
                   (0 => 16#30#), 0),
             "the probe: the address alone, acknowledged, then STOP");
      Check (Same (Plan (Write, 16#45#, (16#96#, 16#19#), 0),
                   (Restart, 16#0903#, Stop, others => 0), 3,
                   (16#8A#, 16#96#, 16#19#), 0),
             "a write of two bytes to 0x45");
      Check (Same (Plan (Read, 16#45#, None, 1),
                   (Restart, 16#0901#, 16#1C01#, Stop, others => 0), 4,
                   (0 => 16#8B#), 1),
             "a read of one byte: NACKed");
      Check (Same (Plan (Read, 16#45#, None, 32),
                   (Restart, 16#0901#, 16#181F#, 16#1C01#, Stop,
                    others => 0), 5, (0 => 16#8B#), 32),
             "a read of 32: 31 ACKed, the last NACKed");
      Check (Same (Plan (Write_Read, 16#5D#, (16#81#, 16#40#), 6),
                   (Restart, 16#0903#, Restart, 16#0901#, 16#1805#,
                    16#1C01#, Stop, others => 0), 7,
                   (16#BA#, 16#81#, 16#40#, 16#BB#), 6),
             "a write of two then a read of six after a repeated start");
      Check (Plan (Write, 16#18#, Big (0 .. 30), 0).Valid
             and then Plan (Write, 16#18#, Big (0 .. 30), 0).Tx_Count = 32,
             "a write of 31 fills the TX RAM");
      Check (not Plan (Write, 16#18#, Big, 0).Valid, "a write of 32 refused");
      Check (not Plan (Read, 16#18#, None, 0).Valid, "a read of 0 refused");
      Check (not Plan (Read, 16#18#, None, 33).Valid, "a read of 33 refused");
      Check (Plan (Write_Read, 16#18#, Big (0 .. 29), 32).Valid
             and then Plan (Write_Read, 16#18#, Big (0 .. 29), 32).Tx_Count
                      = 32,
             "a write of 30 then a read of 32");
      Check (not Plan (Write_Read, 16#18#, Big (0 .. 30), 1).Valid,
             "a write of 31 before a read refused");
      Check (not Plan (Write_Read, 16#18#, None, 1).Valid,
             "a write of nothing before a read refused");
   end Plans;

   procedure Timings is
      T : Timing_T := Timing (40_000_000, 100_000);
      Rates : Natural := 0;
   begin
      Check (T.Valid and then T.Div_Num = 3 and then T.Sclk_Hz = 10_000_000,
             "100 kHz from the 40 MHz crystal: I2C_SCLK 10 MHz");
      Check (T.Low_Period = 49 and then T.High_Period = 41
             and then T.Wait_High = 10 and then T.Filter = 7
             and then T.Sda_Hold = 12 and then T.Sda_Sample = 25
             and then T.Start_Hold = 49 and then T.Time_Out = 14,
             "100 kHz: the fields");
      Check (Bus_Hz (T) = 100_000 and then Slowest_Hz (T) = 90_909,
             "100 kHz with an instant rise, 90.9 kHz with the whole wait");
      Check (Holds (T), "100 kHz: the constraints");
      Check (Holds_With_APB (T, 40_000_000)
             and then Holds_With_APB (T, 10_000_000)
             and then not Holds_With_APB (T, 3_000_000),
             "100 kHz: constraint 2 with an APB clock of 10 MHz or more");
      Check (2 ** (T.Time_Out + 1) - 1 >= 200 * 100
             and then 2 ** T.Time_Out - 1 < 200 * 100,
             "the time-out: the least above 200 bus periods");
      T := Timing (40_000_000, 400_000);
      Check (T.Valid and then T.Div_Num = 0 and then Bus_Hz (T) = 400_000
             and then Holds (T), "400 kHz from the crystal");
      T := Timing (17_500_000, 100_000);
      Check (T.Valid and then T.Div_Num = 0
             and then Bus_Hz (T) in 99_000 .. 101_000 and then Holds (T),
             "100 kHz from RC_FAST_CLK's 17.5 MHz");
      Check (not Timing (40_000_000, 2_000_000).Valid,
             "2 MHz: fewer than 40 cycles a period, refused");
      Check (not Timing (40_000_000, 1_000).Valid,
             "1 kHz: a divisor above 256, refused");
      for K in 1 .. 100 loop
         T := Timing (40_000_000, K * 10_000);
         if T.Valid then
            Rates := Rates + 1;
            --  the period is the rate's period in I2C_SCLK cycles rounded
            --  up: the rate itself or below it by the rounding, within
            --  2 % up to the fast mode's 400 kHz
            Check (Holds (T)
                   and then Bus_Hz (T)
                            = T.Sclk_Hz
                              / ((T.Sclk_Hz + K * 10_000 - 1) / (K * 10_000))
                   and then Bus_Hz (T) <= K * 10_000
                   and then Slowest_Hz (T) < Bus_Hz (T)
                   and then (K > 40
                             or else (K * 10_000 - Bus_Hz (T)) * 50
                                     <= K * 10_000),
                   "a bus rate of" & Natural'Image (K * 10_000)
                   & " Hz: its period rounded, the constraints");
         end if;
      end loop;
      Check (Rates = 100, "every rate from 10 kHz to 1 MHz valid");
   end Timings;

   procedure Panel is
      Waits : constant array (1 .. 5) of Natural := (20, 20, 20, 60, 60);
      Lines : constant array (1 .. 5) of Unsigned_16 :=
        (16#0300#, 16#0310#, 16#0311#, 16#0311#, 16#0313#);
   begin
      Check (Start_Sequence'Length = 5, "the start sequence: five steps");
      for K in Start_Sequence'Range loop
         Check (Start_Sequence (K).Lines = Lines (K)
                and then Start_Sequence (K).Wait_Ms = Waits (K),
                "the start sequence's step" & Natural'Image (K));
      end loop;
      Check (Lit = 16#0317#, "lit: the enable's line 2 added");
      Check (TP_Byte (16#0313#) = 16#03# and then LCD_Byte (16#0313#) = 16#13#,
             "the lines' two bytes");
      Check (PWM_Byte (10) = 16#19# and then PWM_Byte (0) = 0
             and then PWM_Byte (100) = 255 and then PWM_Byte (150) = 255,
             "the backlight's byte: 255 x percent / 100");
   end Panel;

   procedure Touch is
      use GT9271_Report;
      C : Config_T := Parse_Config
        ((16#41#, 16#D0#, 16#02#, 16#00#, 16#05#, 16#0A#, 16#0D#));
      R : Report_T;
   begin
      Check (C.Valid and then C.Version = 16#41# and then C.X_Max = 720
             and then C.Y_Max = 1280 and then C.Max_Points = 10
             and then C.Switch_1 = 16#0D#,
             "the configuration: 720 x 1280, ten points");
      C := Parse_Config ((16#41#, 16#D0#, 16#02#));
      Check (not C.Valid, "a configuration too short is not valid");
      R := Parse ((0 => 16#00#));
      Check (not R.Ready and then R.Count = 0, "no touch: not ready");
      R := Parse ((0 => 16#80#));
      Check (R.Ready and then R.Count = 0, "ready with no point: lifted");
   end Touch;

begin
   Commands;
   Plans;
   Timings;
   Panel;
   Touch;
   Put_Line ("esp32p4_i2c_test:" & Natural'Image (Checks) & " checks,"
             & Natural'Image (Failures) & " failures");
   if Failures /= 0 then
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
   end if;
end ESP32P4_I2C_Test;
