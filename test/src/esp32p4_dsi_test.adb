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
   end;

   --  The same words read field by field at the places the manual draws
   --  them (version 1.0, the drawings of Registers 7.3 p. 801, 7.11
   --  p. 806, 7.12 p. 809, 7.13 p. 811, 7.14 p. 812, 7.23 p. 819), each
   --  place written here from the page, not from the code
   declare
      use ESP32P4_VDMA_Plan;
      function Field (W : Unsigned_32; Low, Width : Natural)
        return Unsigned_32 is
        (Shift_Right (W, Low) and (Shift_Left (1, Width) - 1));
      C : constant ESP32P4_VDMA_Plan.Words_T := Words (Core_Settings);
      S : constant ESP32P4_VDMA_Plan.Words_T := Words (Self_Settings);
      I : constant ESP32P4_VDMA_Plan.Words_T := Words (IDF_Settings);
   begin
      --  7.3: DMAC_DMAC_EN [0], DMAC_INT_EN [1]
      Check (Field (C.DMAC_CFG, 0, 1) = 1 and then Field (C.DMAC_CFG, 1, 1) = 1
             and then Field (S.DMAC_CFG, 0, 1) = 1,
             "7.3: the controller enabled; its interrupt with By_Core");
      Check (Field (Words (Settings_T'(Repeat => No_Signal, others => <>))
                      .DMAC_CFG, 1, 1)
             = 0, "7.3: No_Signal: DMAC_INT_EN [1] 0");
      --  7.13: SRC_MULTBLK_TYPE [1:0], DST_MULTBLK_TYPE [3:2], 1 auto
      --  reloading; [31:4] reserved
      Check (Field (S.CFG0, 0, 2) = 1 and then Field (S.CFG0, 2, 2) = 1
             and then Field (S.CFG0, 4, 28) = 0,
             "7.13: auto reloading at both ends, nothing reserved set");
      --  7.14: TT_FC [2:0] 1 (memory to peripheral, the VDMA the flow
      --  controller), [6:3] reserved, SRC_PER [8:7], DST_PER [13:12] the
      --  bridge's handshake 0 (Table 7.4-1), CH_PRIOR [19:17],
      --  SRC_OSR_LMT [26:23] and DST_OSR_LMT [30:27] the limit less one
      Check (Field (S.CFG1, 0, 3) = 1 and then Field (S.CFG1, 12, 2) = 0
             and then Field (S.CFG1, 17, 3) = 0
             and then Field (S.CFG1, 23, 4) = 0
             and then Field (S.CFG1, 27, 4) = 0,
             "7.14: memory to the bridge, handshake 0, one outstanding");
      Check (Field (I.CFG1, 17, 3) = 1 and then Field (I.CFG1, 23, 4) = 4
             and then Field (I.CFG1, 27, 4) = 1,
             "7.14: ESP-IDF's priority 1, 5 and 2 outstanding");
      --  bit 3 is DesignWare's HS_SEL_SRC (software handshake on the
      --  memory side), reserved in the manual's drawing: written so far
      --  (B11750)
      Check (Field (S.CFG1, 3, 4) = 1,
             "7.14: of the reserved [6:3] only bit 3 written");
      --  7.11: SMS [0], DMS [2], SINC [4] 0 (incremented), DINC [6] 1
      --  (fixed), SRC_TR_WIDTH [10:8] and DST_TR_WIDTH [13:11] 3 (64
      --  bits), SRC_MSIZE [17:14], DST_MSIZE [21:18]
      Check (Field (S.CTL0, 0, 1) = 0 and then Field (S.CTL0, 2, 1) = 0
             and then Field (S.CTL0, 4, 1) = 0 and then Field (S.CTL0, 6, 1) = 1
             and then Field (S.CTL0, 8, 3) = 3 and then Field (S.CTL0, 11, 3) = 3
             and then Field (S.CTL0, 14, 4) = 3 and then Field (S.CTL0, 18, 4) = 3
             and then Field (S.CTL0, 22, 10) = 0,
             "7.11: master 1, the source incremented, 64 bits, bursts of 16");
      Check (Field (I.CTL0, 14, 4) = 8 and then Field (I.CTL0, 18, 4) = 7,
             "7.11: ESP-IDF's bursts 8 and 7");
      --  7.12: IOC_BLKTFR [26]; SRC_STAT_EN [24], DST_STAT_EN [25] 0
      Check (Field (C.CTL1, 26, 1) = 1 and then Field (S.CTL1, 26, 1) = 0
             and then Field (C.CTL1, 0, 26) = 0
             and then Field (C.CTL1, 27, 5) = 0,
             "7.12: IOC_BLKTFR with By_Core only, nothing else set");
      --  7.23: ENABLE_BLOCK_TFR_DONE [0], ENABLE_SRC_TRANSCOMP [3],
      --  ENABLE_DST_TRANSCOMP [4]; DMA_TFR_DONE [1] left as it is
      Check (Field (C.Status_On, 0, 1) = 1 and then Field (C.Status_On, 3, 2) = 3
             and then Field (C.Status_On, 1, 2) = 0
             and then Field (C.Status_On, 5, 27) = 0
             and then S.Status_Off = C.Status_On and then S.Status_On = 0,
             "7.23: the block's done and the completions, on or off");
   end;

   --  The stream's figure: the channel's source address sampled
   declare
      use ESP32P4_VDMA_Plan;
      Frame : constant := 2_764_800;
      Base  : constant := 16#4800_0000#;
      F     : Figure_T := Start_Figure (Base);
      Stalled : Figure_T := Start_Figure (Base);
   begin
      --  a running channel, as sampled on the chip (2026-12-20, selfrun):
      --  through the frame, back to its start, on
      Sample (F, 16#481C_5F00#);
      Sample (F, 16#4820_2A80#);
      Check (F.Moved and then F.Frames = 0 and then F.Stood = 0,
             "figure: moving through the first frame");
      Sample (F, 16#4800_4780#);
      Sample (F, 16#4810_BB00#);
      Check (F.Moved and then F.Frames = 1 and then F.Stood = 0,
             "figure: the fall to the next frame counted");
      --  the control: a channel standing at the frame's start (repeat's
      --  phases 2 and 4: 0x4800_0000, 0x4800_0200 in every sample)
      Sample (Stalled, Base);
      Sample (Stalled, Base);
      Sample (Stalled, Base + 16#200#);
      Sample (Stalled, Base + 16#200#);
      Check (not Stalled.Moved and then Stalled.Frames = 0
             and then Stalled.Stood = 3 and then Stalled.Still = 1,
             "figure: a standing channel stands");
      Sample (F, 16#4810_BB00#);
      Sample (F, 16#4810_BB00#);
      Check (not F.Moved and then F.Stood = 2 and then F.Frames = 1
             and then F.Still = 2,
             "figure: a running channel that stops");
      Sample (F, Base + Frame - 128);
      Check (F.Moved and then F.Frames = 1 and then F.Still = 0,
             "figure: on again to the end");
   end;

   Ada.Text_IO.Put_Line ("esp32p4_dsi_test:" & Checks'Image
                         & " checks," & Failures'Image & " failures");
   if Failures > 0 then
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
   end if;
end ESP32P4_DSI_Test;
