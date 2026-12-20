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

--  The arithmetic of the ESP32-P4's MIPI DSI (the technical reference
--  manual version 1.0, chapter 44) for a video-mode panel, apart from the
--  registers so that the host tests it: the D-PHY's PLL dividers and its
--  ranges (44.4.3.2, Tables 44.4-4 to 44.4-7), the escape clock's
--  divider (44.4.4: at most 20 MHz), a video timing in the units the
--  bridge and the host want (44.4.4: the bridge in DPI clocks and lines,
--  the host in lane byte clocks and lines), the frame's size, and the
--  generic interface's packets for the panel's DCS commands (44.4.2.2,
--  44.6.6; the data types 0x05, 0x15 and 0x39 of the MIPI DSI
--  specification, from memory). Pure: used by ESP32P4_DSI on the board
--  and by obj/esp32p4_dsi_test on the host.

with Interfaces; use Interfaces;

package ESP32P4_DSI_Timing is

   --  A panel's video timing: the active area and the porches in pixels
   --  (horizontal) and lines (vertical), its pixel clock in kHz
   type Video_Timing_T is record
      H_Active, HSA, HBP, HFP : Natural := 0;
      V_Active, VSA, VBP, VFP : Natural := 0;
      Pixel_KHz               : Positive := 1;
   end record;

   --  The kit's panel (720 x 1280, two lanes) by the maker's repository's
   --  ILI9881C_720_1280_PANEL_60HZ_DPI_CONFIG (esp_lcd_ili9881c.h,
   --  Apache-2.0, Espressif 2024): HSA 50, HBP 239, HFP 33, VSA 30,
   --  VBP 20, VFP 2, there at a pixel clock of 80 MHz (57.6 Hz), and here
   --  since 2026-12-20 (the user's decision). Before, 60 MHz, 43.2 Hz:
   --  on the chip (2026-12-18, the PSRAM's bus at
   --  100 MHz) the frame's supply from the PSRAM kept up with 60 MHz
   --  (every vertical sync a frame and no underrun in each of the ten
   --  one-second counts the display's program prints of a minute's
   --  run; 30, 40 and 48 MHz likewise) and not with 80 MHz (every second frame
   --  starved); the panel started and showed the host's colour bars
   --  steadily with these porches. With the bus at 200 MHz (2026-12-20)
   --  the display's and the picture's programs read a frame for every
   --  vertical sync at 80 MHz, the box with the core at 320 and the memory clock
   --  at 80 MHz does not (an underrun in a third of its frames), and
   --  with the clocks at 400 / 200 / 200 / 100 it does (70 s: no sample
   --  of the stream's figure stood, no underrun); the variant pix100 of
   --  the display's program keeps the starved case (the bus held at
   --  100 MHz). The rate is a number of ours
   Kit_Panel : constant Video_Timing_T :=
     (H_Active => 720, HSA => 50, HBP => 239, HFP => 33,
      V_Active => 1280, VSA => 30, VBP => 20, VFP => 2,
      Pixel_KHz => 80_000);

   --  The same repository's DSI bus: two lanes at 1000 Mbit/s
   Kit_Lanes     : constant := 2;
   Kit_Lane_Mbps : constant := 1000;

   function H_Total (T : Video_Timing_T) return Natural is
     (T.H_Active + T.HSA + T.HBP + T.HFP);
   function V_Total (T : Video_Timing_T) return Natural is
     (T.V_Active + T.VSA + T.VBP + T.VFP);

   --  A length in pixels as lane byte clocks (TX_BYTE_CLK = the lane
   --  rate / 8, 44.4.4), rounded to the nearest: the host's HSA, HBP and
   --  HLINE times
   function Byte_Clocks
     (Pixels : Natural; Lane_Mbps : Positive; Pixel_KHz : Positive)
      return Natural;

   --  The frame rate in millihertz
   function Frame_MilliHz (T : Video_Timing_T) return Natural;

   --  Whether the lanes carry a line of 24-bit pixels within a line's
   --  time with room for the packets' overhead (burst mode, 44.4.2.1)
   function Fits_Burst
     (T : Video_Timing_T; Lanes : Positive; Lane_Mbps : Positive)
      return Boolean;

   --  hsfreqrange[5:0] of a lane rate (Table 44.4-4; 80 to 1500 Mbit/s);
   --  16#FF# outside
   function HS_Freq_Range (Lane_Mbps : Natural) return Unsigned_8;

   --  The D-PHY's PLL (44.4.3.2): fVCO = M / N x fREFCLK, 5 MHz <=
   --  fREFCLK / N <= 40 MHz, M even; the VCO's range, charge pump and
   --  filter by Table 44.4-7. Valid False when no N and M reach the rate
   --  within 1 %. The VCO runs at the lane rate (TX_HS_CLK, the PLL's
   --  output; TX_BYTE_CLK its eighth, 44.4.4).
   type PLL_T is record
      Valid      : Boolean := False;
      N          : Natural := 0;
      M          : Natural := 0;
      VCO_KHz    : Natural := 0;
      VCO_Range  : Unsigned_8 := 0;
      ICP_Ctrl   : Unsigned_8 := 0;
      LPF_Ctrl   : Unsigned_8 := 0;
   end record;

   function PLL_For (Ref_KHz : Positive; Lane_Mbps : Positive) return PLL_T;

   --  The test codes' data (44.4.3.3): 0x44 hsfreqrange in bits 6:1;
   --  0x17 N - 1; 0x18 M - 1, set 0 (bits 4:0) then set 1 (bit 7, bits
   --  8:5 of M - 1 in 3:0); 0x19 bits 5 and 4 (the programmed dividers);
   --  0x10 bit 7 and the range in 5:3; 0x11 the charge pump; 0x12 bits 7
   --  and 6 and the filter
   function Code_44 (Lane_Mbps : Natural) return Unsigned_8 is
     (Shift_Left (HS_Freq_Range (Lane_Mbps) and 16#3F#, 1));
   function Code_17 (P : PLL_T) return Unsigned_8;
   function Code_18_Low (P : PLL_T) return Unsigned_8;
   function Code_18_High (P : PLL_T) return Unsigned_8;
   Code_19 : constant Unsigned_8 := 16#30#;
   function Code_10 (P : PLL_T) return Unsigned_8 is
     (16#80# or Shift_Left (P.VCO_Range and 7, 3));
   function Code_11 (P : PLL_T) return Unsigned_8 is (P.ICP_Ctrl and 16#0F#);
   function Code_12 (P : PLL_T) return Unsigned_8 is
     (16#C0# or (P.LPF_Ctrl and 16#3F#));

   --  TX_ESC_CLK's divider of TX_BYTE_CLK, the smallest for at most
   --  20 MHz (DSI_HOST_TO_CLK_DIVISION's neighbour TX_ESC_CLK_DIVISION)
   function Escape_Divider (Lane_Mbps : Positive) return Positive;

   --  The frame's size for the bridge's RAW_NUM_CFG in 64-bit words, at
   --  24 bits a pixel (ESP-IDF's mipi_dsi_brg_ll counts the frame so,
   --  from memory; the emulator states the size it expects)
   function Raw_Words (T : Video_Timing_T) return Natural is
     (T.H_Active * T.V_Active * 3 / 8);

   --  The test picture of the display's program, a DMI frame of 640 x 480
   --  colour indices (General_Parameters.Color'Pos, twelve colours) in
   --  bands of 64 x 48 pixels: the program and the host's test draw it
   --  through ESP32P4_Panel and compare the panel's frames
   function Pattern_Index (X, Y : Natural) return Unsigned_8 is
     (Unsigned_8 ((X / 64 + Y / 48) mod 12));

   --  A DCS command for the generic interface (44.6.6): the header's
   --  data type, its two data bytes (a short packet) or its word count
   --  (a long one), and the payload in the 32-bit words written to
   --  DSI_HOST_GEN_PLD_DATA_REG, little-endian, before the header
   Max_Params : constant := 16;
   type Bytes_T is array (Positive range <>) of Unsigned_8;
   type Words_T is array (1 .. (Max_Params + 4) / 4) of Unsigned_32;

   type Packet_T is record
      DT      : Unsigned_8  := 0;
      Long    : Boolean     := False;
      Data_0  : Unsigned_8  := 0;
      Data_1  : Unsigned_8  := 0;
      Count   : Natural     := 0;
      Payload : Words_T     := (others => 0);
      Words   : Natural     := 0;
   end record;

   --  0 parameters: DCS short write 0x05 (command, 0); 1: DCS short
   --  write 0x15 (command, parameter); more: DCS long write 0x39 of
   --  command and parameters; more than Max_Params: a packet of count 0
   function DCS_Write (Command : Unsigned_8; Params : Bytes_T)
      return Packet_T;

   --  DSI_HOST_GEN_HDR_REG's value (Register 44.61): DT in 5:0, the
   --  virtual channel in 7:6, the data bytes or the word count in 23:8
   function Header (P : Packet_T; Channel : Unsigned_8 := 0)
      return Unsigned_32;

end ESP32P4_DSI_Timing;
