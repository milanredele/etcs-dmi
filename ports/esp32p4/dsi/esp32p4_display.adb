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

with Interfaces;              use Interfaces;
with System.Storage_Elements; use System.Storage_Elements;
with ESP32P4_Board;           use ESP32P4_Board;
with ESP32P4_Cache;
with ESP32P4_Clock;
with ESP32P4_DSI;             use ESP32P4_DSI;
with ESP32P4_I2C;
with ESP32P4_I2C_Plan;
with ESP32P4_LDO;             use type ESP32P4_LDO.Channel_T;
                              use type ESP32P4_LDO.Words_T;
with ESP32P4_LDO_Chip;
with ESP32P4_Panel_Power;
with ESP32P4_PSRAM;
with ESP32P4_PSRAM_Target;
with ESP32P4_DSI_Timing;      use ESP32P4_DSI_Timing;
with ESP32P4_VDMA;
with ILI9881C_Init;           use ILI9881C_Init;

package body ESP32P4_Display is

   --  The kit's panel at the pixel clock Use_Pixel_KHz set (Kit_Panel's
   --  unless a test's variant of the display's program sets another)
   Panel_Timing : Video_Timing_T := Kit_Panel;

   procedure Use_Pixel_KHz (KHz : Natural) is
   begin
      if KHz /= 0 then
         Panel_Timing.Pixel_KHz := KHz;
      end if;
   end Use_Pixel_KHz;

   --  The default placement unless a test's variant set another filter
   Placement : ESP32P4_Panel.Placement_T := ESP32P4_Panel.Default_Placement;

   procedure Use_Filter (Filter : ESP32P4_Panel.Filter_T) is
   begin
      Placement.Filter := Filter;
   end Use_Filter;

   --  PLL_F240M_CLK divided for the panel's DPI clock
   --  (Kit_Panel's pixel clock: 80 MHz, a divider of 3)
   function DPI_Divider return Positive is
     (240_000 / Panel_Timing.Pixel_KHz);
   XTAL_KHz    : constant := 40_000;

   Mapped  : Boolean := False;
   Running : Boolean := False;
   --  What Serve has seen since the stream's start
   Served  : Measure_T;

   procedure Wait_Ms (Ms : Natural) is
      Until_Ms : constant Unsigned_64 :=
        ESP32P4_Clock.Milliseconds + Unsigned_64 (Ms);
   begin
      while ESP32P4_Clock.Milliseconds < Until_Ms loop
         null;
      end loop;
   end Wait_Ms;

   Found_Panel : Boolean := False;

   function Panel_Found return Boolean is (Found_Panel);

   --  The words of the supplies approved for this chip by the
   --  coordinator on 2026-12-18 from the words it read after a reset
   --  (0x4020_0000, 0xA000_0000) and its eFuse (sys2 0x55054a32, sys3
   --  0x10a20136): VO2 the eFuse's own code for 1800 mV (dref 5, mul 6);
   --  VO3 dref 9, mul 6, 2460 mV by the eFuse's trims (K 979, Vos +5,
   --  C 1000) for the D-PHY's 2.25 .. 2.75 V (the datasheet v0.7, Table
   --  5-2). ESP32P4_LDO_Chip.Set writes nothing unless its plan from the
   --  words read now is exactly these
   VO2_Approved : constant ESP32P4_LDO.Words_T :=
     (Ldo => 16#4020_0180#, Ana => 16#5700_0000#);
   VO3_Approved : constant ESP32P4_LDO.Words_T :=
     (Ldo => 16#4020_0180#, Ana => 16#9700_0000#);

   procedure Supply (Channel  : ESP32P4_LDO.Channel_T;
                     Mv       : Integer;
                     Approved : ESP32P4_LDO.Words_T;
                     Done     : out Boolean)
   is
      Before : constant ESP32P4_LDO.Words_T := ESP32P4_LDO_Chip.Read (Channel);
      After_Write, After_Wait : ESP32P4_LDO.Words_T;
      Name : constant String := (if Channel = 2 then "VO2" else "VO3");
   begin
      if ESP32P4_LDO.Switched_On (Before.Ldo) and then Before = Approved then
         Put_Line ("display: " & Name & " already on, ldo " & Hex (Before.Ldo)
                   & " ana " & Hex (Before.Ana));
         Done := True;
         return;
      end if;
      ESP32P4_LDO_Chip.Set (Channel, Mv, Approved, Done, After_Write, After_Wait);
      Put_Line ("display: " & Name & " was ldo " & Hex (Before.Ldo) & " ana "
                & Hex (Before.Ana)
                & (if Done then ", written: read back ldo " & Hex (After_Write.Ldo)
                     & " ana " & Hex (After_Write.Ana) & "; after 2 ms ldo "
                     & Hex (After_Wait.Ldo) & " ana " & Hex (After_Wait.Ana)
                   else ", not written: the plan is not the approved words"));
   end Supply;

   --  The panel's microcontroller's lines (REG_TP, then REG_LCD)
   procedure Panel_Lines (Lines : Unsigned_16; R : out ESP32P4_I2C.Result_T) is
      use ESP32P4_I2C;
      use ESP32P4_Panel_Power;
   begin
      Write (Address, (Unsigned_8 (Reg_TP), TP_Byte (Lines)), R);
      if R = OK then
         Write (Address, (Unsigned_8 (Reg_LCD), LCD_Byte (Lines)), R);
      end if;
   end Panel_Lines;

   procedure Panel_Power is
      use ESP32P4_I2C;
      use ESP32P4_Panel_Power;
      R    : Result_T;
      None : constant ESP32P4_I2C_Plan.Byte_Array (1 .. 0) := (others => 0);
   begin
      ESP32P4_I2C.Start (100_000, R);
      if R /= OK then
         Put_Line ("display: the I2C bus did not start: no panel's power");
         return;
      end if;
      Write (Address, None, R);
      Found_Panel := R = OK;
      if not Found_Panel then
         Put_Line ("display: no panel microcontroller at 0x45: the panel is "
                   & "not attached; the DSI started without a panel");
         return;
      end if;
      for S of Start_Sequence loop
         Panel_Lines (S.Lines, R);
         Wait_Ms (S.Wait_Ms);
         if R /= OK then
            Put_Line ("display: the panel's line write failed at "
                      & Hex (Unsigned_32 (S.Lines)));
            return;
         end if;
      end loop;
      Put_Line ("display: panel at 0x45, its start sequence written "
                & "(0x0300 20 ms 0x0310 20 ms 0x0311 20 ms 0x0311 60 ms "
                & "0x0313 60 ms)");
   end Panel_Power;

   procedure Backlight (Percent : Natural) is
      use ESP32P4_I2C;
      use ESP32P4_Panel_Power;
      R : Result_T;
   begin
      if not Found_Panel then
         return;
      end if;
      Write (Address, (Unsigned_8 (Reg_PWM), PWM_Byte (Percent)), R);
      Panel_Lines ((if Percent > 0 then Lit
                    else Start_Sequence (Start_Sequence'Last).Lines), R);
   end Backlight;

   procedure Prepare (Ready : out Boolean) is
      use ESP32P4_PSRAM;
      Modes : Mode_Registers_T;
      Echo  : Unsigned_32;
      Done  : Boolean;
   begin
      Ready := False;
      Put_Line ("display: clocks: lp hp clk ctrl "
                & Hex (ESP32P4_DSI.Peek (LP_HP_Clk_Ctrl))
                & ", ref clk ctrl0 " & Hex (ESP32P4_DSI.Peek (Ref_Clk_Ctrl0))
                & " ctrl1 " & Hex (ESP32P4_DSI.Peek (Ref_Clk_Ctrl1)) & " ctrl2 "
                & Hex (ESP32P4_DSI.Peek (Ref_Clk_Ctrl2)) & ", core "
                & Image (ESP32P4_Clock.Cycles_Per_Ms / 1000) & " MHz");
      if ESP32P4_PSRAM_Target.On_Chip then
         Supply (2, 1_800, VO2_Approved, Done);
         if not Done then
            Put_Line ("display: no PSRAM's supply: no display");
            return;
         end if;
      end if;
      Start (ESP32P4_PSRAM_Target.On_Chip, Modes, Echo);
      if ESP32P4_PSRAM_Target.On_Chip
        and then (Echo /= Echo_Word or else Size (Modes) < 4 * Frame_Bytes)
      then
         Put_Line ("display: no PSRAM: echo " & Hex (Echo) & ", "
                   & Image (Unsigned_64 (Size (Modes))) & " B, "
                   & Image (Unsigned_64 (Timeouts)) & " commands not ended:"
                   & " no display");
         return;
      end if;
      if ESP32P4_PSRAM_Target.On_Chip then
         --  the rate asked, the rate taken (from the MPLL as set) and the
         --  scan's window and point of the rate the guard let through
         declare
            First, Length : Natural;
         begin
            Window (First, Length);
            Put_Line ("display: PSRAM up, " & Image (Unsigned_64 (Size (Modes)))
                      & " B, echo " & Hex (Echo) & ", bus asked "
                      & Image (Unsigned_64 (Rate_Asked)) & " MHz, taken "
                      & Image (Unsigned_64 (Rate_Taken)) & " MHz, window "
                      & Image (Unsigned_64 (First)) & " .. "
                      & Image (Unsigned_64 (First + Natural'Max (Length, 1) - 1))
                      & ", point "
                      & Image (Unsigned_64 (Rate_Scan.Point))
                      & (if Rate_Scan.Margin then ", margin" else ", no margin"));
         end;
         if Fell_Back then
            Put_Line ("display: PSRAM fallback: bus "
                      & Image (Unsigned_64 (Rate_Taken)) & " MHz, the scan of "
                      & (if Guard_Refused then "the rate the guard let through"
                         else "the rate asked")
                      & " has no margin");
         end if;
      else
         Put_Line ("display: PSRAM up, the emulator's memory");
      end if;
      Panel_Power;
      if ESP32P4_PSRAM_Target.On_Chip then
         Supply (3, 2_500, VO3_Approved, Done);
         if not Done then
            Put_Line ("display: no D-PHY's supply: the DSI is not started");
            return;
         end if;
      end if;
      Ready := True;
   end Prepare;

   function On_Chip return Boolean is (ESP32P4_PSRAM_Target.On_Chip);

   procedure Read_Identity (Id     : out Identity_T;
                            Result : out ESP32P4_DSI.Status_T) is
   begin
      Id := (others => 0);
      Send (DCS_Write (16#FF#, (16#98#, 16#81#, 16#01#)), Result);
      for R in Identity_T'Range loop
         exit when Result /= OK;
         DCS_Read (Unsigned_8 (R), Id (R), Result);
      end loop;
      declare
         Back : ESP32P4_DSI.Status_T;
      begin
         Send (DCS_Write (16#FF#, (16#98#, 16#81#, 16#00#)), Back);
         if Result = OK then
            Result := Back;
         end if;
      end;
   end Read_Identity;

   procedure Start_Panel (Result : out ESP32P4_DSI.Status_T) is
   begin
      Start_Clocks (DPI_Divider);
      Setup_Bridge (Panel_Timing);
      Start_Host (Panel_Timing, Kit_Lanes, Kit_Lane_Mbps, XTAL_KHz, Result);
   end Start_Panel;

   procedure Send_Sequence (Result   : out ESP32P4_DSI.Status_T;
                            Commands : out Natural;
                            Bytes    : out Natural) is
      I : Positive := Sequence'First;
   begin
      Commands := 0;
      Bytes := 0;
      Result := OK;
      while Result = OK and then I + 1 <= Sequence'Last loop
         declare
            Command : constant Unsigned_8 := Sequence (I);
            Count   : constant Natural := Natural (Sequence (I + 1));
            Last    : constant Natural := I + 1 + Count;
            P       : Packet_T;
         begin
            exit when Last + 1 > Sequence'Last;
            P := DCS_Write (Command, Bytes_T (Sequence (I + 2 .. Last)));
            Send (P, Result);
            if Result = OK then
               Commands := Commands + 1;
               Bytes := Bytes + 1 + Count;
               Wait_Ms (Natural (Sequence (Last + 1)));
            end if;
            I := Last + 2;
         end;
      end loop;
   end Send_Sequence;

   --  The DMI frame the panel's frame shows, after the panel's frame in
   --  the PSRAM (307 200 B of its 32 MB), and the panel's frame itself
   Kept_Address : constant := ESP32P4_VDMA.PSRAM_Base + Frame_Bytes;

   Kept : ESP32P4_Panel.Frame_T
     with Import, Address => To_Address (Kept_Address);

   Panel : ESP32P4_Panel.Panel_Frame_T
     with Import, Address => To_Address (ESP32P4_VDMA.PSRAM_Base);

   procedure Draw (Frame   : ESP32P4_Panel.Frame_T;
                   Outcome : out ESP32P4_Cache_Plan.Outcome_T) is
      use ESP32P4_Panel;
      Whole_Frame : constant ESP32P4_Cache_Plan.Range_T :=
        (First => ESP32P4_VDMA.PSRAM_Base, Size => Frame_Bytes);
   begin
      if not Mapped then
         ESP32P4_VDMA.Map_PSRAM (Frame_Bytes + Frame_T'Length);
         Mapped := True;
      end if;
      ESP32P4_Cache.Frame_Start (Whole_Frame);
      Kept := Frame;
      --  written in place through the core's caches, then written back
      --  from them: the VDMA reads the PSRAM itself
      for Y in Panel_Y loop
         declare
            Line : Line_T
              with Import,
                   Address => To_Address (Integer_Address
                     (ESP32P4_VDMA.PSRAM_Base + Y * Line_T'Length));
         begin
            Panel_Line (Placement, Frame, Y, Line);
         end;
      end loop;
      ESP32P4_Cache.Frame_Written (Whole_Frame, Outcome);
   end Draw;

   --  The rows Refresh wrote, written back from the core's caches: the
   --  range from the first row's start to the last row's end, which
   --  ESP32P4_Cache widens to the caches' whole lines (a row of 2160 B
   --  is not a multiple of a line; the bytes of a neighbouring row that
   --  share a line are written back with it, unchanged)
   procedure Update (Frame   : ESP32P4_Panel.Frame_T;
                     Changed : out Natural;
                     Outcome : out ESP32P4_Cache_Plan.Outcome_T) is
      First_Row : Natural;
      Last_Row  : Integer;
   begin
      Outcome := ESP32P4_Cache_Plan.Written;
      ESP32P4_Panel.Refresh
        (Placement, Frame, Kept, Panel, Changed, First_Row, Last_Row);
      if Last_Row >= First_Row then
         ESP32P4_Cache.Frame_Written
           (ESP32P4_Cache_Plan.Rows
              (ESP32P4_VDMA.PSRAM_Base, ESP32P4_Panel.Line_T'Length,
               First_Row, Last_Row),
            Outcome);
      end if;
   end Update;

   --  The stream's figure (ESP32P4_VDMA_Plan.Sample: the channel's source
   --  address), sampled every Look_Ms of the box's clock at most: less
   --  than a frame's time at 80 MHz (17.4 ms), so that a caller that polls
   --  often sees every frame, and long enough for a starved channel to
   --  read (on the chip a running channel moved by 0x3D000 to 0x112000 B
   --  between samples about 10 ms apart, 2026-12-20)
   Look_Ms   : constant := 5;
   Figure    : ESP32P4_VDMA_Plan.Figure_T;
   Next_Look : Unsigned_64 := 0;

   procedure Look is
      Now : constant Unsigned_64 := ESP32P4_Clock.Milliseconds;
   begin
      if Now >= Next_Look then
         Next_Look := Now + Look_Ms;
         ESP32P4_VDMA_Plan.Sample (Figure, ESP32P4_VDMA.Source_Address);
      end if;
   end Look;

   --  The figure and the counts from the channel's start
   procedure Start_Figure is
   begin
      Figure := ESP32P4_VDMA_Plan.Start_Figure (ESP32P4_VDMA.Source_Address);
      Next_Look := ESP32P4_Clock.Milliseconds + Look_Ms;
      Served := (others => <>);
   end Start_Figure;

   procedure Start_Stream (Started : out Boolean) is
   begin
      ESP32P4_VDMA.Start_Frame
        (ESP32P4_VDMA.PSRAM_Base, Frame_Bytes, Started);
      if Started then
         Start_Video;
      end if;
      Start_Figure;
      Running := Started;
   end Start_Stream;

   procedure Restart_Stream (S       : ESP32P4_VDMA_Plan.Settings_T;
                             Started : out Boolean) is
      Stopped : Boolean;
   begin
      ESP32P4_VDMA.Stop (Stopped);
      ESP32P4_VDMA.Use_Settings (S);
      Started := False;
      if Stopped then
         ESP32P4_VDMA.Start_Frame
           (ESP32P4_VDMA.PSRAM_Base, Frame_Bytes, Started);
      end if;
      Start_Figure;
      Running := Started;
   end Restart_Stream;

   --  One poll of the VDMA: its done status cleared when it is found and
   --  Serve_VDMA (the settings' Repeat By_Core and No_Signal raise it),
   --  the channel's enable read otherwise, and the figure sampled when
   --  its time came (Look)
   procedure Poll_VDMA (Serve_VDMA : Boolean) is
      use type ESP32P4_VDMA_Plan.Repeat_T;
   begin
      if Serve_VDMA
        and then ESP32P4_VDMA.Settings.Repeat /= ESP32P4_VDMA_Plan.No_Status
      then
         if ESP32P4_VDMA.Block_Done then
            ESP32P4_VDMA.Next_Frame (Running);
         end if;
      else
         Running := ESP32P4_VDMA.Enabled;
      end if;
      Look;
   end Poll_VDMA;

   procedure Serve is
      Raw : Unsigned_32;
   begin
      if Running then
         Poll_VDMA (True);
         Served.Longest := Natural'Max (Served.Longest, Figure.Still);
      end if;
      if Running then
         Raw := Peek (Bridge_Int_Raw);
         if Raw /= 0 then
            Clear_Bridge_Interrupts;
            if (Raw and 1) /= 0 then
               Served.Underruns := Served.Underruns + 1;
            end if;
            if (Raw and 2) /= 0 then
               Served.Vsyncs := Served.Vsyncs + 1;
            end if;
         end if;
      end if;
   end Serve;

   function Served_Counts return Measure_T is
      M : Measure_T := Served;
   begin
      M.Frames := Figure.Frames;
      M.Stood := Figure.Stood;
      if Running then
         M.FIFO_Status := Peek (Bridge_FIFO_Status);
      end if;
      return M;
   end Served_Counts;

   --  A stream stands when its figure stood for Stand_Ms, Still_Looks
   --  samples in a row (almost six frames at 57.6 Hz; the user's bound,
   --  2026-12-20): a starved channel stood a few samples in a row on the
   --  chip. A stand is a halt of the box (ESP32P4_DMI_Link). The emulator
   --  (1.5.0) leaves the source address where the channel's start put it
   --  (0x4800_0000 throughout, 2026-12-20): there the channel enabled is
   --  the stream
   Stand_Ms    : constant := 100;
   Still_Looks : constant := Stand_Ms / Look_Ms;

   function Streaming return Boolean is
     (Running and then (Figure.Still < Still_Looks or else not On_Chip));

   function Source_Address return Unsigned_32 is (Figure.Last);

   procedure Measure (Ms : Natural; M : out Measure_T;
                      Serve_VDMA : Boolean := True) is
      Until_Ms : constant Unsigned_64 :=
        ESP32P4_Clock.Milliseconds + Unsigned_64 (Ms);
      Before : constant ESP32P4_VDMA_Plan.Figure_T := Figure;
      Raw : Unsigned_32;
   begin
      M := (others => <>);
      Clear_Bridge_Interrupts;
      while ESP32P4_Clock.Milliseconds < Until_Ms loop
         if Running then
            Poll_VDMA (Serve_VDMA);
            M.Longest := Natural'Max (M.Longest, Figure.Still);
         end if;
         Raw := Peek (Bridge_Int_Raw);
         if Raw /= 0 then
            Clear_Bridge_Interrupts;
            if (Raw and 1) /= 0 then
               M.Underruns := M.Underruns + 1;
            end if;
            if (Raw and 2) /= 0 then
               M.Vsyncs := M.Vsyncs + 1;
            end if;
         end if;
      end loop;
      M.Frames := Figure.Frames - Before.Frames;
      M.Stood := Figure.Stood - Before.Stood;
      M.FIFO_Status := Peek (Bridge_FIFO_Status);
   end Measure;

end ESP32P4_Display;
