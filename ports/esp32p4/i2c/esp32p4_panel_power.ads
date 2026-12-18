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

--  The power, the resets and the backlight of the panel 7-DSI-TOUCH-A,
--  which reach the kit only over I2C (J3 has no other line): a
--  microcontroller on the panel's board at address 0x45 with six
--  registers, read here as documentation from the maker's drivers
--  (facts only, nothing copied but numbers):
--  [RPI-REG] the Raspberry Pi kernel's
--  drivers/regulator/waveshare-panel-regulator.c (rpi-6.12.y, GPL-2.0,
--  "2024 Waveshare International Limited"): REG_TP 0x94, REG_LCD 0x95,
--  REG_PWM 0x96, REG_SIZE 0x97, REG_ID 0x98, REG_VERSION 0x99; sixteen
--  output lines, the high byte written to REG_TP then the low byte to
--  REG_LCD at every change; at its probe the lines 9 and 8 set ("Enable
--  VCC") and 20 ms; a register read as a write of its number, 5 to 10 ms,
--  then a read of one byte (two transactions, no repeated start); the
--  backlight the byte written to REG_PWM;
--  [RPI-DT] arch/arm/boot/dts/overlays/vc4-kms-dsi-waveshare-panel-v2-overlay.dts
--  (rpi-6.12.y): the microcontroller at 0x45, the lines 0 the panel's
--  AVDD, 1 its reset, 2 the enable, 4 its IOVCC, 9 the touch's reset;
--  the touch goodix,gt9271 at 0x5D; "waveshare,7.0-dsi-touch-a";
--  [RPI-PANEL] drivers/gpu/drm/panel/panel-waveshare-dsi-v2.c
--  (rpi-6.12.y, GPL-2.0): before the DSI's commands IOVCC on, 20 ms,
--  AVDD on, 20 ms, reset 0, 60 ms, reset 1, 60 ms;
--  [NANO] the maker's ESP32 BSP bsp/esp32_p4_nano/esp32_p4_nano.c
--  (github.com/waveshareteam/Waveshare-ESP32-components, master of
--  2026-12-18): for the 720 x 1280 7-inch A the brightness alone,
--  register 0x96, 255 x percent / 100, at 0x45, with no other write.
--  Start_Sequence is RPI-REG's probe followed by RPI-PANEL's prepare;
--  the DSI's commands (ports/esp32p4/dsi) come after its last step.

with Interfaces; use Interfaces;

package ESP32P4_Panel_Power is

   Address : constant := 16#45#;

   Reg_TP      : constant := 16#94#;
   Reg_LCD     : constant := 16#95#;
   Reg_PWM     : constant := 16#96#;
   Reg_Size    : constant := 16#97#;
   Reg_ID      : constant := 16#98#;
   Reg_Version : constant := 16#99#;

   --  The microcontroller's output lines by RPI-DT and RPI-REG
   Line_AVDD        : constant := 0;
   Line_LCD_Reset   : constant := 1;
   Line_Enable      : constant := 2;
   Line_IOVCC       : constant := 4;
   Line_VCC         : constant := 8;
   Line_Touch_Reset : constant := 9;

   --  A read waits this long between the register's number and the
   --  byte (RPI-REG: usleep_range (5000, 10000))
   Read_Wait_Ms : constant := 10;

   type Step_T is record
      Lines   : Unsigned_16 := 0;
      Wait_Ms : Natural := 0;
   end record;

   type Steps_T is array (Positive range <>) of Step_T;

   function Bit (Line : Natural) return Unsigned_16 is (2 ** Line);

   Powered : constant Unsigned_16 := Bit (Line_VCC) or Bit (Line_Touch_Reset);

   --  The lines written in order (REG_TP the high byte, then REG_LCD the
   --  low byte), each followed by its wait
   Start_Sequence : constant Steps_T :=
     ((Powered, 20),
      (Powered or Bit (Line_IOVCC), 20),
      (Powered or Bit (Line_IOVCC) or Bit (Line_AVDD), 20),
      (Powered or Bit (Line_IOVCC) or Bit (Line_AVDD), 60),
      (Powered or Bit (Line_IOVCC) or Bit (Line_AVDD)
         or Bit (Line_LCD_Reset), 60));

   --  The lines after the sequence with the backlight's enable
   Lit : constant Unsigned_16 :=
     Start_Sequence (Start_Sequence'Last).Lines or Bit (Line_Enable);

   --  The two bytes of the lines: REG_TP's, REG_LCD's
   function TP_Byte (Lines : Unsigned_16) return Unsigned_8 is
     (Unsigned_8 (Shift_Right (Lines, 8)));
   function LCD_Byte (Lines : Unsigned_16) return Unsigned_8 is
     (Unsigned_8 (Lines and 16#FF#));

   --  REG_PWM's byte for a percentage (NANO's 255 x percent / 100), a
   --  percentage above 100 taken as 100
   function PWM_Byte (Percent : Natural) return Unsigned_8 is
     (Unsigned_8 (255 * Natural'Min (Percent, 100) / 100));

end ESP32P4_Panel_Power;
