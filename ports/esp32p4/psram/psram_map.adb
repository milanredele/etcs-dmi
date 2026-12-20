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
with ESP32P4_Clock;
with ESP32P4_CPU_Clock;
with ESP32P4_PSRAM;           use ESP32P4_PSRAM;
with ESP32P4_PSRAM_Target;
with ESP32P4_PSRAM_Tuning;    use ESP32P4_PSRAM_Tuning;
with ESP32P4_Watchdog;

package body PSRAM_Map is

   --  The region the questions write and read (the device's 1 MB from
   --  1 MB: clear of the scan's references at 0x80 and 0x1000), the 2 MB
   --  read to empty the cache of it (the L2 cache is at most 512 KB), the
   --  whole PSRAM
   Region       : constant Unsigned_32 := 16#10_0000#;
   Region_Bytes : constant Unsigned_32 := 16#10_0000#;
   Evict_At     : constant Unsigned_32 := 16#100_0000#;
   Evict_Bytes  : constant Unsigned_32 := 16#20_0000#;
   Total        : constant Unsigned_32 := ESP32P4_PSRAM_Target.Test_Bytes;

   --  The RTC watchdog's time: a step that hangs ends in a reset
   Watchdog_Ms : constant := 20_000;

   --  The maps printed per check
   Maps_Per_Check : constant := 4;

   type Kind_T is (Cached, Uncached, Command);

   type Vol_Line is array (Unsigned_32 range 0 .. 15) of Unsigned_32
     with Volatile_Components;

   --  The pattern as written: Pattern_Word, or its complement
   Mask : Unsigned_32 := 0;

   --  A check's counts
   type Counts_64 is array (Unsigned_32 range 0 .. 63) of Natural;
   type Counts_32 is array (Unsigned_32 range 0 .. 31) of Natural;
   By_Byte      : Counts_64 := (others => 0);
   By_Page_Line : Counts_32 := (others => 0);
   type Dist_T is record
      D : Integer := 0;
      N : Natural := 0;
   end record;
   Dists : array (1 .. 8) of Dist_T := (others => <>);
   Other_D, Held, Unknown, Bad_Lines, Bad_Bytes, Lost : Natural := 0;
   Maps_Left : Natural := 0;

   --  All the bytes read and the bytes found differing since the start
   Bytes_Read  : Unsigned_64 := 0;
   Bytes_Wrong : Unsigned_64 := 0;

   Sink : Unsigned_32 := 0 with Volatile;

   function Signed (D : Integer) return String is
     (if D < 0 then "-" & Image (Unsigned_64 (-D)) else "+" & Image (Unsigned_64 (D)));

   function Img (N : Natural) return String is (Image (Unsigned_64 (N)));

   function Hex4 (V : Unsigned_32) return String is (Hex (V and 16#FFFF#) (7 .. 10));

   function Address_Of (K : Kind_T; Offset : Unsigned_32) return System.Address is
     (To_Address (Integer_Address
        ((if K = Cached then ESP32P4_PSRAM.Base else ESP32P4_PSRAM.Uncached_Base)
         + Offset)));

   procedure Note_Distance (D : Integer) is
   begin
      for E of Dists loop
         if E.N > 0 and then E.D = D then
            E.N := E.N + 1;
            return;
         end if;
      end loop;
      for E of Dists loop
         if E.N = 0 then
            E := (D, 1);
            return;
         end if;
      end loop;
      Other_D := Other_D + 1;
   end Note_Distance;

   procedure Read (K : Kind_T; Offset : Unsigned_32; L : out Line_T) is
      Line_Lost : Boolean;
   begin
      if K = Command then
         Read_Line (Offset, L, Line_Lost);
         if Line_Lost then
            Lost := Lost + 1;
         end if;
         return;
      end if;
      declare
         Mem : Vol_Line with Import, Address => Address_Of (K, Offset);
      begin
         for I in L'Range loop
            L (I) := Mem (I);
         end loop;
      end;
   end Read;

   procedure Fill (K : Kind_T; From, Bytes : Unsigned_32) is
      L : Line_T;
      Line_Lost : Boolean;
      O : Unsigned_32 := From;
   begin
      while O < From + Bytes loop
         if K = Command then
            for I in L'Range loop
               L (I) := Pattern_Word (O + 4 * I) xor Mask;
            end loop;
            Write_Line (O, L, Line_Lost);
         else
            declare
               Mem : Vol_Line with Import, Address => Address_Of (K, O);
            begin
               for I in Mem'Range loop
                  Mem (I) := Pattern_Word (O + 4 * I) xor Mask;
               end loop;
            end;
         end if;
         if O mod 16#10_0000# = 0 then
            ESP32P4_Watchdog.Feed;
         end if;
         O := O + 64;
      end loop;
   end Fill;

   --  The cache emptied of everything else: 2 MB read far from the region
   procedure Evict is
      O : Unsigned_32 := Evict_At;
   begin
      while O < Evict_At + Evict_Bytes loop
         declare
            Mem : Vol_Line with Import, Address => Address_Of (Cached, O);
         begin
            Sink := Sink xor Mem (0);
         end;
         O := O + 64;
      end loop;
   end Evict;

   --  The beat J (0 .. 31) of a line
   function Beat (L : Line_T; J : Unsigned_32) return Unsigned_32 is
     (Shift_Right (L (J / 2), Natural (16 * (J mod 2))) and 16#FFFF#);

   --  One line compared; a map printed while maps are left
   procedure Compare_Line (O : Unsigned_32; L : Line_T; Label : String) is
      Expected : Line_T;
      Line_Bad : Boolean := False;
      R        : Unsigned_32;
      Origin   : Origin_T;
   begin
      for I in L'Range loop
         Expected (I) := Pattern_Word (O + 4 * I) xor Mask;
         if L (I) /= Expected (I) then
            Line_Bad := True;
            for B in Unsigned_32 range 0 .. 3 loop
               if (Shift_Right (L (I) xor Expected (I), Natural (8 * B)) and 16#FF#) /= 0 then
                  By_Byte (4 * I + B) := By_Byte (4 * I + B) + 1;
                  Bad_Bytes := Bad_Bytes + 1;
               end if;
            end loop;
         end if;
      end loop;
      if not Line_Bad then
         return;
      end if;
      Bad_Lines := Bad_Lines + 1;
      By_Page_Line ((O / 64) mod 32) := By_Page_Line ((O / 64) mod 32) + 1;
      if Maps_Left > 0 then
         Put ("map " & Label & " " & Hex (O) & ":");
      end if;
      for J in Unsigned_32 range 0 .. 31 loop
         R := Beat (L, J);
         if R /= Beat (Expected, J) then
            if J > 0 and then R = Beat (L, J - 1) then
               Held := Held + 1;
               if Maps_Left > 0 then
                  Put (" " & Img (Natural (J)) & ":=");
               end if;
            else
               Origin := Beat_Origin (O + 2 * J, Unsigned_16 (R xor (Mask and 16#FFFF#)));
               if Origin.Known then
                  Note_Distance (Integer (Origin.Origin) - Integer (O + 2 * J));
               else
                  Unknown := Unknown + 1;
               end if;
               if Maps_Left > 0 then
                  Put (" " & Img (Natural (J)) & ":"
                       & (if Origin.Known
                          then Signed (Integer (Origin.Origin) - Integer (O + 2 * J))
                          else "?" & Hex4 (R)));
               end if;
            end if;
         end if;
      end loop;
      if Maps_Left > 0 then
         Put_Line ("");
         Maps_Left := Maps_Left - 1;
      end if;
   end Compare_Line;

   procedure Print_Counts (Label : String; Lines : Unsigned_32; Brief : Boolean) is
   begin
      Put_Line ("counts " & Label & ": " & Img (Bad_Lines) & " lines of "
                & Image (Unsigned_64 (Lines)) & " differ, " & Img (Bad_Bytes)
                & " bytes, held " & Img (Held) & ", unknown " & Img (Unknown)
                & ", lost " & Img (Lost));
      if Bad_Lines = 0 then
         return;
      end if;
      if Brief then
         goto Distances;
      end if;
      Put ("counts " & Label & " by byte:");
      for C of By_Byte loop
         Put (" " & Img (C));
      end loop;
      Put_Line ("");
      Put ("counts " & Label & " by line in 2 KB:");
      for C of By_Page_Line loop
         Put (" " & Img (C));
      end loop;
      Put_Line ("");
      <<Distances>>
      Put ("counts " & Label & " distances:");
      for E of Dists loop
         if E.N > 0 then
            Put (" " & Signed (E.D) & " x" & Img (E.N));
         end if;
      end loop;
      Put_Line (", others " & Img (Other_D));
   end Print_Counts;

   procedure Check (K     : Kind_T;
                    From  : Unsigned_32;
                    Bytes : Unsigned_32;
                    Label : String;
                    Maps  : Natural := Maps_Per_Check;
                    Brief : Boolean := False)
   is
      L : Line_T;
      O : Unsigned_32 := From;
   begin
      By_Byte := (others => 0);
      By_Page_Line := (others => 0);
      Dists := (others => <>);
      Other_D := 0;
      Held := 0;
      Unknown := 0;
      Bad_Lines := 0;
      Bad_Bytes := 0;
      Lost := 0;
      Maps_Left := Maps;
      while O < From + Bytes loop
         Read (K, O, L);
         Compare_Line (O, L, Label);
         if O mod 16#10_0000# = 0 then
            ESP32P4_Watchdog.Feed;
         end if;
         O := O + 64;
      end loop;
      Bytes_Read := Bytes_Read + Unsigned_64 (Bytes);
      Bytes_Wrong := Bytes_Wrong + Unsigned_64 (Bad_Bytes);
      Print_Counts (Label, Bytes / 64, Brief);
   end Check;

   function Bus_MHz (R : Rate_T) return Natural is
     ((case R.Source is when 0 => 40, when 1 => MPLL_Now, when others => 480)
      / R.Core_Div / R.Bus_Div);

   --  A scan's points as marks: '#' every read equal, '-' none, else tens
   function Points (S : Scan_T) return String is
      P : String (1 .. ESP32P4_PSRAM_Tuning.Points);
   begin
      for K in P'Range loop
         P (K) := (if S.Point_Passes (K - 1) >= Reads_Per_Point then '#'
                   elsif S.Point_Passes (K - 1) = 0 then '-'
                   else Character'Val (Character'Pos ('0') + S.Point_Passes (K - 1) / 10));
      end loop;
      return P;
   end Points;

   function Scan_Text (S : Scan_T) return String is
     ("phase " & Img (S.Phase) & ", points " & Points (S) & " -> " & Img (S.Point)
      & (if S.Margin then ", margin" else ", no margin") & ", written "
      & Img (S.Written) & ", lost " & Img (S.Lost));

   --  The controllers' registers of the PSRAM (spi_mem_s_reg.h at
   --  0x5008_E000, spi1_mem_s_reg.h at 0x5008_F000, PERI_CLK_CTRL00 of
   --  hp_sys_clkrst_reg.h, the DQS pin of iomux_mspi_pin_reg.h) and the
   --  device's mode registers, as they read now
   procedure Registers (Label : String) is
      M0 : constant := 16#5008_E000#;
      M1 : constant := 16#5008_F000#;
      M  : Mode_Registers_T;
      function H8 (B : Unsigned_8) return String is (Hex (Unsigned_32 (B)) (9 .. 10));
   begin
      Put_Line ("regs " & Label & ": ctrl1 " & Hex (Peek (M0 + 16#0C#))
                & " fctrl " & Hex (Peek (M0 + 16#3C#)) & " sctrl " & Hex (Peek (M0 + 16#40#))
                & " scmd " & Hex (Peek (M0 + 16#44#)) & " sclk " & Hex (Peek (M0 + 16#50#))
                & " sddr " & Hex (Peek (M0 + 16#D8#))
                & " cali " & Hex (Peek (M0 + 16#180#)) & " scali " & Hex (Peek (M0 + 16#190#))
                & " sac " & Hex (Peek (M0 + 16#1A0#)) & " s1clk " & Hex (Peek (M1 + 16#14#))
                & " s1ddr " & Hex (Peek (M1 + 16#D4#)) & " peri00 " & Hex (Peek (16#500E_6030#))
                & " dqs0 " & Hex (Peek (16#500E_123C#)));
      Modes_Now (M);
      Put_Line ("modes " & Label & ": MR0 " & H8 (M.MR0) & " MR1 " & H8 (M.MR1) & " MR2 "
                & H8 (M.MR2) & " MR4 " & H8 (M.MR4) & " MR8 " & H8 (M.MR8));
   end Registers;

   --  The cache emptied, then Rate taken (its own scan, no fallback) and
   --  the MMU mapped again (the controller's reset in a change of the
   --  latency codes)
   procedure Take (R : Rate_T; Label : String) is
   begin
      Evict;
      ESP32P4_Watchdog.Feed;
      Use_Rate (R, R);
      Map (Total);
      Put_Line ("take " & Label & ": bus " & Img (Rate_Taken) & " MHz asked "
                & Img (Bus_MHz (R)) & " (mpll " & Img (MPLL_Now) & ", "
                & (if R.Fast then "codes of 200" else "codes of 80") & "): "
                & Scan_Text (Rate_Scan));
      Registers (Label);
   end Take;

   R100 : constant Rate_T := (1, 1, 4, True, True, 0, False);
   R200 : constant Rate_T := (1, 1, 2, True, True, 0, True);

   --  The region written at one rate through Write_Kind, read at another
   --  through the cache, the uncached view and the command side
   procedure Question (Label : String; Write_Rate, Read_Rate : Rate_T; Write_Kind : Kind_T) is
   begin
      Put_Line ("question " & Label);
      Take (Write_Rate, Label & " write");
      Fill (Write_Kind, Region, Region_Bytes);
      Take (Read_Rate, Label & " read");
      Check (Cached, Region, Region_Bytes, Label & " cache");
      Check (Uncached, Region, Region_Bytes, Label & " uncached");
      Check (Command, Region, Region_Bytes, Label & " command");
   end Question;

   --  At Rate, the cache side's write dummy D edges for D in From .. To
   --  (the rest as Use_Rate leaves it but Var and Dummy_Out): 64 KB
   --  written through the cache and read back by the command side, one
   --  line each
   procedure Write_Dummy_Sweep (Label    : String;
                                Rate     : Rate_T;
                                From, To : Positive;
                                Var, Dummy_Out : Boolean)
   is
   begin
      Take (Rate, Label);
      Cache_Var_Dummy := Var;
      Cache_Dummy_Out := Dummy_Out;
      for Step in 0 .. abs (To - From) loop
         --  from the codes' own dummy (12 at 200 MHz) outwards
         Cache_Write_Dummy := (if From <= To then From + Step else From - Step);
         Put_Line ("sweep " & Img (Cache_Write_Dummy) & " next");
         For_The_Cache;
         Fill (Cached, Region, 16#1_0000#);
         Evict;
         Check (Command, Region, 16#1_0000#,
                Label & (if Var then " var" else " fixed")
                & (if Dummy_Out then " out" else " noout") & " dummy "
                & Img (Cache_Write_Dummy),
                Maps => 1, Brief => True);
      end loop;
      Cache_Write_Dummy := 0;
      Cache_Var_Dummy := True;
      Cache_Dummy_Out := True;
      For_The_Cache;
   end Write_Dummy_Sweep;

   --  The bus at the MPLL's Mpll_MHz / Bus_Div with the latency codes of
   --  200 MHz throughout (valid at every lower rate): 64 KB written
   --  through the cache and read back by the command side
   procedure Rate_Point (Mpll_MHz : Positive; Bus_Div : Positive) is
      R : constant Rate_T := (1, 1, Bus_Div, True, True, 0, True);
   begin
      Evict;
      Set_MPLL (Mpll_MHz);
      Take (R, "rate");
      Fill (Cached, Region, 16#1_0000#);
      Evict;
      Check (Command, Region, 16#1_0000#,
             "rate " & Img (Bus_MHz (R)) & " (mpll " & Img (MPLL_Now) & " / "
             & Img (Bus_Div) & ")", Maps => 1, Brief => True);
   end Rate_Point;

   procedure Experiments is
   begin
      ESP32P4_Watchdog.Arm (Watchdog_Ms);
      Map (Total);
      Unguarded := True;
      Rate_Point (200, 2);
      Rate_Point (400, 4);
      Rate_Point (240, 2);
      Rate_Point (280, 2);
      Rate_Point (300, 2);
      Rate_Point (320, 2);
      Rate_Point (400, 2);
      --  (a write dummy below 6 at 200 MHz ended in a restart, 2026-12-19)
      Write_Dummy_Sweep ("sweep 200", R200, 12, 6, True, True);
      Question ("Z w100 r100", R100, R100, Cached);
      --  last: with the core on the crystal the cache's writes at 180 MHz
      --  hung until the watchdog's reset (2026-12-19)
      Rate_Point (360, 2);
      Stop_Boot_Watchdogs;
      Put_Line ("probe: done, " & Image (Bytes_Read) & " B read, "
                & Image (Bytes_Wrong) & " B differ");
      Idle;
   end Experiments;

   --  One pass over the 32 MB through the cache, the pattern or its
   --  complement
   procedure Pass (N : Positive) is
   begin
      Mask := (if N mod 2 = 1 then 0 else 16#FFFF_FFFF#);
      Fill (Cached, 0, Total);
      Check (Cached, 0, Total, "pass " & Img (N));
   end Pass;

   procedure As_Started (Passes : Positive) is
   begin
      ESP32P4_Watchdog.Arm (Watchdog_Ms);
      Put_Line ("box: bus " & Img (Rate_Taken) & " MHz, " & Scan_Text (Rate_Scan));
      Map (Total);
      for N in 1 .. Passes loop
         Pass (N);
      end loop;
      Check (Uncached, 0, Total, "uncached");
      Stop_Boot_Watchdogs;
      Put_Line ("probe: done, " & Image (Bytes_Read) & " B read, "
                & Image (Bytes_Wrong) & " B differ");
      Idle;
   end As_Started;

   --  The passes overwrite the scan's reference, the 128 B at the device's
   --  0x80 ([MT] MSPI_TIMING_PSRAM_TEST_DATA_ADDR, ESP32P4_PSRAM's
   --  Reference_Addr): read by the command side before the first pass
   --  and written back before the closing scan, which reads it
   procedure Soak (Minutes : Positive) is
      Ref_Offset : constant Unsigned_32 := 16#80#;
      Start_Ms   : constant Unsigned_64 := ESP32P4_Clock.Milliseconds;
      Next_Ms    : Unsigned_64 := Start_Ms + 30_000;
      N          : Positive := 1;
      Ref        : array (Unsigned_32 range 0 .. 1) of Line_T := (others => (others => 0));
      Lost       : Boolean;
      Lost_Any   : Boolean := False;
   begin
      ESP32P4_Watchdog.Arm (Watchdog_Ms);
      Put_Line ("soak: bus " & Img (Rate_Taken) & " MHz, " & Scan_Text (Rate_Scan));
      for H in Ref'Range loop
         Read_Line (Ref_Offset + 64 * H, Ref (H), Lost);
         Lost_Any := Lost_Any or Lost;
      end loop;
      Put_Line ("soak: the scan's reference read, first word " & Hex4 (Ref (0) (0))
                & (if Lost_Any then ", a line lost" else ""));
      Map (Total);
      while ESP32P4_Clock.Milliseconds < Start_Ms + Unsigned_64 (Minutes) * 60_000 loop
         Pass (N);
         N := N + 1;
         if ESP32P4_Clock.Milliseconds >= Next_Ms then
            Put_Line ("soak: " & Image ((ESP32P4_Clock.Milliseconds - Start_Ms) / 1000)
                      & " s, passes " & Img (N - 1) & ", " & Image (Bytes_Read)
                      & " B read, " & Image (Bytes_Wrong) & " B differ");
            Next_Ms := Next_Ms + 30_000;
         end if;
      end loop;
      Lost_Any := False;
      for H in Ref'Range loop
         Write_Line (Ref_Offset + 64 * H, Ref (H), Lost);
         Lost_Any := Lost_Any or Lost;
      end loop;
      Put_Line ("soak: the scan's reference written back"
                & (if Lost_Any then ", a line lost" else ""));
      Try_Rate (ESP32P4_PSRAM_Target.Rate);
      Put_Line ("soak: the scan again: " & Scan_Text (Last_Scan));
      Stop_Boot_Watchdogs;
      Put_Line ("probe: done, " & Image (Bytes_Read) & " B read, "
                & Image (Bytes_Wrong) & " B differ");
      Idle;
   end Soak;

   --  The first byte Slip_Table writes: the scan's references below it
   Slip_From : constant Unsigned_32 := 16#1_0000#;

   --  One rate of a slip row: the MPLL at Mpll_MHz, the bus by Bus_Div,
   --  Bytes from Slip_From written through the cache and read back
   --  through it, the first 64 KB also by the command side
   procedure Slip_Point (Label : String; Mpll_MHz, Bus_Div : Positive;
                         Bytes : Unsigned_32) is
      R : constant Rate_T := (1, 1, Bus_Div, True, True, 0, True);
   begin
      Evict;
      ESP32P4_Watchdog.Feed;
      Set_MPLL (Mpll_MHz);
      Use_Rate (R, R);
      Map (Total);
      Put_Line ("slip " & Label & ": bus " & Img (Rate_Taken) & " MHz asked "
                & Img (Bus_MHz (R)) & " (mpll " & Img (MPLL_Now) & " / "
                & Img (Bus_Div) & "), memory clock "
                & Img (ESP32P4_CPU_Clock.Mem_MHz) & ", " & Scan_Text (Rate_Scan));
      Fill (Cached, Slip_From, Bytes);
      Evict;
      Check (Cached, Slip_From, Bytes,
             Label & " bus " & Img (Rate_Taken) & " cache", Maps => 1, Brief => True);
      Check (Command, Slip_From, 16#1_0000#,
             Label & " bus " & Img (Rate_Taken) & " command", Maps => 0, Brief => True);
   end Slip_Point;

   procedure Slip_Row (Label : String; Bytes : Unsigned_32) is
   begin
      Put_Line ("slip " & Label & ": core " & Img (ESP32P4_CPU_Clock.CPU_MHz)
                & " MHz, memory clock " & Img (ESP32P4_CPU_Clock.Mem_MHz) & " MHz");
      Slip_Point (Label, 400, 2, Bytes);
      Slip_Point (Label, 320, 2, Bytes);
      Slip_Point (Label, 300, 2, Bytes);
      Slip_Point (Label, 280, 2, Bytes);
      Slip_Point (Label, 400, 4, Bytes);
   end Slip_Row;

   procedure Slip_Table is
   begin
      ESP32P4_Watchdog.Arm (Watchdog_Ms);
      Map (Total);
      Unguarded := True;
      Slip_Row ("control", 16#10_0000#);
      Evict;
      ESP32P4_CPU_Clock.Start (Core_MHz, Mem_MHz);
      Put_Line ("slip: " & ESP32P4_CPU_Clock.Report);
      Slip_Row ("point", Total - Slip_From);
      Stop_Boot_Watchdogs;
      Put_Line ("probe: done, " & Image (Bytes_Read) & " B read, "
                & Image (Bytes_Wrong) & " B differ");
      Idle;
   end Slip_Table;

end PSRAM_Map;
