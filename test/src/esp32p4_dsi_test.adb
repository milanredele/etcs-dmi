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

--  The host test of the display's arithmetic (ESP32P4_DSI_Timing) and of
--  the panel's sequence (ILI9881C_Init): the D-PHY's frequency ranges and
--  PLL against Tables 44.4-4 to 44.4-7 of the ESP32-P4's manual, the test
--  codes' data, the kit panel's porches in lane byte clocks, the escape
--  divider, the frame's size, the DCS packets and their headers, the
--  sequence's commands. With --commands it prints the sequence as the
--  emulator's co-simulated panel receives it (the data type, then the
--  short packet's two data bytes or the long packet's payload, in hex):
--  ports/esp32p4/run.sh dsi compares the two. With --frame FILE it writes
--  the panel's frame of the display program's test picture
--  (Pattern_Index through ESP32P4_Panel.Panel_Line, the default
--  placement) as a PPM, red first, as tools/dsi_panel.py writes the frame
--  the emulator's bridge read.

with Ada.Command_Line;
with Ada.Streams;        use Ada.Streams;
with Ada.Streams.Stream_IO;
with Ada.Text_IO;
with ESP32P4_Panel;
with Interfaces;         use Interfaces;
with ESP32P4_DSI_Timing; use ESP32P4_DSI_Timing;
with ESP32P4_VDMA_Plan;
with ILI9881C_Init;      use ILI9881C_Init;

procedure ESP32P4_DSI_Test is

   Checks, Failures : Natural := 0;

   procedure Check (Condition : Boolean; What : String) is
   begin
      Checks := Checks + 1;
      if not Condition then
         Failures := Failures + 1;
         Ada.Text_IO.Put_Line ("FAILED: " & What);
      end if;
   end Check;

   Hex_Digits : constant String := "0123456789abcdef";

   function Hex (B : Unsigned_8) return String is
     ((1 => Hex_Digits (Natural (B / 16) + 1),
       2 => Hex_Digits (Natural (B mod 16) + 1)));

   --  The packet as the co-simulated panel writes it
   function Image (P : Packet_T) return String is
      function Payload (I : Natural) return String is
        (if I >= P.Count then ""
         else Hex (Unsigned_8 (Shift_Right (P.Payload (I / 4 + 1),
                                            8 * (I mod 4)) and 16#FF#))
              & Payload (I + 1));
   begin
      if P.Long then
         return Hex (P.DT) & " " & Payload (0);
      end if;
      return Hex (P.DT) & " " & Hex (P.Data_0) & Hex (P.Data_1);
   end Image;

   --  Every command of the sequence to Process, with its delay
   generic
      with procedure Process (P : Packet_T; Delay_Ms : Natural);
   procedure Walk (Complete : out Boolean);

   procedure Walk (Complete : out Boolean) is
      I : Positive := Sequence'First;
   begin
      Complete := True;
      while I <= Sequence'Last loop
         if I + 1 > Sequence'Last
           or else I + 2 + Natural (Sequence (I + 1)) > Sequence'Last
         then
            Complete := False;
            return;
         end if;
         declare
            Last : constant Natural := I + 1 + Natural (Sequence (I + 1));
         begin
            Process (DCS_Write (Sequence (I), Bytes_T (Sequence (I + 2 .. Last))),
                     Natural (Sequence (Last + 1)));
            I := Last + 2;
         end;
      end loop;
   end Walk;

   procedure Print (P : Packet_T; Delay_Ms : Natural) is
      pragma Unreferenced (Delay_Ms);
   begin
      Ada.Text_IO.Put_Line (Image (P));
   end Print;
   procedure Print_All is new Walk (Print);

   Count, Long_Count, Total_Delay : Natural := 0;
   Last_Packet : Packet_T;
   procedure Tally (P : Packet_T; Delay_Ms : Natural) is
   begin
      Count := Count + 1;
      if P.Long then
         Long_Count := Long_Count + 1;
      end if;
      Total_Delay := Total_Delay + Delay_Ms;
      Last_Packet := P;
   end Tally;
   procedure Tally_All is new Walk (Tally);

   procedure Write_Frame (Name : String) is
      use ESP32P4_Panel;
      use Ada.Streams.Stream_IO;
      Frame : Frame_T;
      Line  : Line_T;
      Out_Line : Stream_Element_Array (1 .. Line_T'Length);
      F : File_Type;
      Head : constant String :=
        "P6" & ASCII.LF & "720 1280" & ASCII.LF & "255" & ASCII.LF;
   begin
      for Y in DMI_Y loop
         for X in DMI_X loop
            Frame (Y * DMI_Width + X) := Pattern_Index (X, Y);
         end loop;
      end loop;
      Create (F, Out_File, Name);
      String'Write (Stream (F), Head);
      for Y in Panel_Y loop
         Panel_Line (Default_Placement, Frame, Y, Line);
         for I in Line'Range loop
            Out_Line (Stream_Element_Offset (I) + 1) :=
              Stream_Element (Line (I - I mod 3 + 2 - I mod 3));
         end loop;
         Write (F, Out_Line);
      end loop;
      Close (F);
   end Write_Frame;

   Complete : Boolean;
   P        : PLL_T;
   K        : Packet_T;
begin
   if Ada.Command_Line.Argument_Count = 2
     and then Ada.Command_Line.Argument (1) = "--frame"
   then
      Write_Frame (Ada.Command_Line.Argument (2));
      return;
   end if;
   if Ada.Command_Line.Argument_Count = 1
     and then Ada.Command_Line.Argument (1) = "--commands"
   then
      Print_All (Complete);
      return;
   end if;

   --  Table 44.4-4: the codes at the bounds of the ranges
   Check (HS_Freq_Range (80) = 16#00# and then HS_Freq_Range (89) = 16#00#,
          "80-89 Mbit/s: 000000");
   Check (HS_Freq_Range (90) = 16#10#, "90-99 Mbit/s: 010000");
   Check (HS_Freq_Range (1000) = 16#2A# and then HS_Freq_Range (1049) = 16#2A#,
          "1000-1049 Mbit/s: 101010");
   Check (HS_Freq_Range (1500) = 16#3C#, "1450-1500 Mbit/s: 111100");
   Check (HS_Freq_Range (79) = 16#FF# and then HS_Freq_Range (1501) = 16#FF#,
          "outside 80 to 1500 Mbit/s: none");

   --  44.4.3.2: the kit's 1000 Mbit/s from the 40 MHz crystal
   P := PLL_For (40_000, Kit_Lane_Mbps);
   Check (P.Valid and then P.N = 2 and then P.M = 50
          and then P.VCO_KHz = 1_000_000, "N 2, M 50, 1000 MHz exactly");
   Check (P.VCO_Range = 5 and then P.ICP_Ctrl = 7 and then P.LPF_Ctrl = 16#10#,
          "Table 44.4-7, 900-1100 MHz: 101, 0111, 010000");
   Check (Code_44 (1000) = 16#54#, "0x44: hsfreqrange in bits 6:1");
   Check (Code_17 (P) = 1, "0x17: N - 1");
   Check (Code_18_Low (P) = 16#11# and then Code_18_High (P) = 16#81#,
          "0x18: M - 1 = 49, set 0 bits 4:0 = 17, set 1 bit 7 and 8:5 = 1");
   Check (Code_10 (P) = 16#A8# and then Code_11 (P) = 7
          and then Code_12 (P) = 16#D0#, "0x10, 0x11, 0x12");

   --  every rate of the D-PHY in steps of 10 Mbit/s: N and M within the
   --  limits, M even, the rate within 1 %
   declare
      All_Good : Boolean := True;
   begin
      for Rate in 8 .. 150 loop
         P := PLL_For (40_000, Rate * 10);
         if not P.Valid or else P.M mod 2 /= 0
           or else P.N = 0 or else 40_000 < 5_000 * P.N
           or else abs (P.VCO_KHz - Rate * 10_000) * 100 > Rate * 10_000
         then
            All_Good := False;
         end if;
      end loop;
      Check (All_Good, "80 to 1500 Mbit/s: a valid PLL for every rate");
   end;
   Check (not PLL_For (40_000, 70).Valid
          and then not PLL_For (40_000, 1510).Valid,
          "no PLL outside the VCO's 80 to 1500 MHz");

   --  44.4.4: TX_ESC_CLK at most 20 MHz; the porches in lane byte clocks
   Check (Escape_Divider (1000) = 7, "125 MHz / 7 = 17.9 MHz (6: 20.8)");
   Check (Byte_Clocks (Kit_Panel.HSA, 1000, Kit_Panel.Pixel_KHz) = 104,
          "HSA 50 pixels = 104.2 byte clocks");
   Check (Byte_Clocks (Kit_Panel.HBP, 1000, Kit_Panel.Pixel_KHz) = 498,
          "HBP 239 pixels = 497.9 byte clocks");
   Check (Byte_Clocks (H_Total (Kit_Panel), 1000, Kit_Panel.Pixel_KHz) = 2171,
          "HTOTAL 1042 pixels = 2170.8 byte clocks");
   Check (V_Total (Kit_Panel) = 1332, "VTOTAL 1332 lines");
   Check (Frame_MilliHz (Kit_Panel) = 43_229, "43.2 Hz");
   Check (Fits_Burst (Kit_Panel, Kit_Lanes, Kit_Lane_Mbps),
          "a line of 720 pixels fits two lanes at 1000 Mbit/s");
   Check (not Fits_Burst (Kit_Panel, Kit_Lanes, 500),
          "not at 500 Mbit/s");
   Check (Raw_Words (Kit_Panel) = 345_600, "720 x 1280 x 24 bits / 64");

   --  the DCS writes and Register 44.61's header
   K := DCS_Write (16#11#, (1 .. 0 => 0));
   Check (K.DT = 16#05# and then not K.Long
          and then Header (K) = 16#0000_1105#, "0x11: short write 0x05");
   K := DCS_Write (16#36#, (1 => 16#00#));
   Check (K.DT = 16#15# and then Header (K) = 16#0000_3615#,
          "0x36 0x00: short write 0x15");
   K := DCS_Write (16#3A#, (1 => 16#77#));
   Check (Header (K, 1) = 16#0077_3A55#, "virtual channel 1 in bits 7:6");
   K := DCS_Write (16#FF#, (16#98#, 16#81#, 16#01#));
   Check (K.DT = 16#39# and then K.Long and then K.Count = 4
          and then K.Words = 1 and then K.Payload (1) = 16#0181_98FF#
          and then Header (K) = 16#0000_0439#,
          "0xFF 98 81 01: long write 0x39 of 4 bytes, little-endian");
   K := DCS_Write (16#2C#, (1 .. 6 => 16#AB#));
   Check (K.Count = 7 and then K.Words = 2
          and then K.Payload (2) = 16#00AB_ABAB#, "a long write's second word");
   K := DCS_Write (16#2C#, (1 .. Max_Params + 1 => 0));
   Check (K.Count = 0 and then K.DT = 0, "too many parameters: no packet");

   --  the sequence: whole, 203 commands, the long ones the page selects
   Tally_All (Complete);
   Check (Complete, "the sequence parses to its end");
   Check (Count = 203, "203 commands");
   Check (Long_Count = 6, "six page selects as long writes");
   Check (Total_Delay = 120 + 150 + 20, "the delays: 120, 150, 20 ms");
   Check (Last_Packet.DT = 16#05# and then Last_Packet.Data_0 = 16#29#,
          "the last command: display on");

   --  the VDMA's words: the channel as it was, by itself, ESP-IDF's numbers
   declare
      use ESP32P4_VDMA_Plan;
      --  (ESP32P4_DSI_Timing, used above, has a Words_T of its own)
      C : constant ESP32P4_VDMA_Plan.Words_T := Words (Core_Settings);
   begin
      Check (C.DMAC_CFG = 3, "as it was: the controller and its interrupt");
      Check (C.CFG0 = 5, "as it was: auto reload at both ends");
      Check (C.CFG1 = 9, "as it was: memory to the DSI, one outstanding");
      Check (C.CTL0 = 16#000C_DB40#, "as it was: bursts of 16 items");
      Check (C.CTL1 = 16#0400_0000#, "as it was: IOC_BLKTFR");
      Check (Words (Core_Settings).Status_On = 16#19#,
             "as it was: the completions' status on");
      Check (Words (Self_Settings).CTL1 = 0, "by itself: no IOC_BLKTFR");
      Check (Words (Self_Settings).Status_Off = 16#19#,
             "by itself: the completions' status off");
      Check (Words (Self_Settings).CTL0 = 16#000C_DB40#,
             "by itself: the bursts unchanged");
      Check (Words (Settings_T'(Repeat => No_Signal, others => <>)).DMAC_CFG = 1,
             "No_Signal: the controller's interrupt off");
      --  CFG1: 9, CH_PRIOR 1 << 17, (5 - 1) << 23, (2 - 1) << 27; CTL0:
      --  0x1B40, SRC_MSIZE 8 << 14, DST_MSIZE 7 << 18
      Check (Words (IDF_Settings).CFG1 = 16#0A02_0009#,
             "ESP-IDF's: 5 and 2 outstanding, priority 1");
      Check (Words (IDF_Settings).CTL0 = 16#001E_1B40#,
             "ESP-IDF's: bursts of 512 and 256");
      Check (Wrapped (16#545FF#, 16#10#) and then not Wrapped (16#10#, 16#545FF#)
             and then not Wrapped (16#0040_0001#, 16#10#),
             "the completed size's fall, its 22 bits only");
   end;

   Ada.Text_IO.Put_Line ("esp32p4_dsi_test:" & Checks'Image
                         & " checks," & Failures'Image & " failures");
   if Failures > 0 then
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
   end if;
end ESP32P4_DSI_Test;
