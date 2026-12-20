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

--  The ESP32-P4's PSRAM in its package (an AP Memory HEX PSRAM, 16 data
--  lines, DDR) brought up by a program of ours at 20 MHz from the 40 MHz
--  crystal, with none of the core's clocks, then mapped at 0x4800_0000
--  through the PSRAM's MMU and the cache. The manual (version 1.0) has
--  no chapter for this controller (B10682); every step is ESP-IDF's
--  esp_psram_impl_enable at its 20 MHz rate (master of 2026-12-18,
--  Apache-2.0, read as documentation; the files in
--  ports/esp32p4/README.md, "The external RAM"), the registers' names
--  and bits beside each step in the body. The device's own registers are
--  read and written by the ROM's three functions of its SPI commands
--  (esp_rom_spi_set_op_mode, _cmd_config, _cmd_start: the ROM's, at the
--  addresses of ESP-IDF's esp32p4.rom.ld, linked by the project), which
--  wait for a command's end without a limit. After the device's start
--  the bus is taken to the scenario's rate (ESP32P4_PSRAM_Target.Rate)
--  with the read timing scanned as ESP-IDF's mspi_timing_psram_tuning
--  (ESP32P4_PSRAM_Tuning), each command of the scan bounded; a rate
--  whose scan has no margin gives way to the scenario's fallback.
--  Entry points, in order: Start (once), any number of Try_Rate and
--  Use_Rate (the psram program's scan), then Map.

with Interfaces;           use Interfaces;
with ESP32P4_PSRAM_Tuning; use ESP32P4_PSRAM_Tuning;
with ESP32P4_PSRAM_Target;

package ESP32P4_PSRAM is

   --  The PSRAM through the cache, and without it ([TRM] 9.3.3.1)
   Base          : constant := 16#4800_0000#;
   Uncached_Base : constant := 16#8800_0000#;

   --  The MMU's page
   Page : constant := 65_536;

   --  The device's mode registers MR0 .. MR4 and MR8 as read
   type Mode_Registers_T is record
      MR0, MR1, MR2, MR3, MR4, MR8 : Unsigned_8 := 0;
   end record;

   --  What MR1 and MR2 say: the vendor (MR1 4:0: 16#0D# AP Memory,
   --  16#1A# UnilC), the generation (MR2 4:3, plus one), the density's
   --  code (MR2 2:0: 1 4 MB, 3 8 MB, 5 16 MB, 7 32 MB, 6 64 MB) and the
   --  good die mark (MR2 7:5, 6 a pass)
   function Vendor (M : Mode_Registers_T) return Unsigned_8 is
     (M.MR1 and 16#1F#);
   function Generation (M : Mode_Registers_T) return Unsigned_8 is
     (Shift_Right (M.MR2, 3) and 3);
   function Density (M : Mode_Registers_T) return Unsigned_8 is
     (M.MR2 and 7);
   function Good_Die (M : Mode_Registers_T) return Unsigned_8 is
     (Shift_Right (M.MR2, 5));

   --  The size in bytes by the density's code, 0 for another
   function Size (M : Mode_Registers_T) return Unsigned_32 is
     (case Density (M) is
         when 1 => 4 * 2**20, when 3 => 8 * 2**20, when 5 => 16 * 2**20,
         when 7 => 32 * 2**20, when 6 => 64 * 2**20, when others => 0);

   --  The word written to the device's address 0 and read back before
   --  the identity ([PS] AP_HEX_PSRAM_REF_DATA)
   Echo_Word : constant := 16#5A6B_7C8D#;

   --  Whether the steps of Start are told, one line each on UART0 (a
   --  hang shows after the last line): the psram program's trace; a
   --  flag, not a procedure of the caller's, so that the stack tool
   --  follows every call (an indirect call is no bound)
   Talk_Steps : Boolean := False;

   --  The device's commands that did not end within the limit
   Timeouts : Natural := 0;

   --  A register of the controller's blocks as it reads now
   function Peek (Address : Unsigned_32) return Unsigned_32;

   --  The controller brought up and, with Talk, the device: its mode
   --  registers set (fixed latency, read and write latency 2, burst 2048
   --  B, x16), Echo_Word written and read back as Echo, the mode
   --  registers read again as Modes; then the controller set for the
   --  cache. Without Talk (the emulator, which models no controller)
   --  every register is written and no command sent to the device
   procedure Start (Talk  : Boolean;
                    Modes : out Mode_Registers_T;
                    Echo  : out Unsigned_32);

   --  A rate's scan: the passes of each DQS phase (one read of the
   --  reference each, the delays none), the phase taken, the passes of
   --  each delay point at it (Reads_Per_Point reads each), the point
   --  taken and its margin; an untuned rate reads the reference
   --  Reads_Per_Point times at the reset's delays (Point_Passes
   --  (No_Delay)); Lost the commands that did not end (the controller
   --  reset and the rate set again after each: the point's reads stop)
   type Scan_T is record
      Phase_Passes : Counts_T (Phase_T) := (others => 0);
      Point_Passes : Counts_T (Point_T) := (others => 0);
      Phase        : Phase_T := 0;
      Point        : Point_T := No_Delay;
      Margin       : Boolean := False;
      Lost         : Natural := 0;
      --  of Reads_Per_Point reads of the reference written at the rate,
      --  the ones equal (a tuned rate is taken only with all)
      Written      : Natural := 0;
      --  the first two words of the last read that differed
      Sample       : Unsigned_64 := 0;
   end record;

   --  The last Try_Rate's scan, and that of the rate Start or Use_Rate
   --  asked for (before a fallback)
   Last_Scan : Scan_T;
   Rate_Scan : Scan_T;

   --  The cache side's variable dummy (SMEM_VAR_DUMMY) and dummy level
   --  control (SDUMMY_WOUT), which ESP-IDF sets ([PS]
   --  psram_ctrlr_ll_enable_variable_dummy after the tuning,
   --  psram_ctrlr_ll_enable_wr_dummy_level_control): for the psram
   --  program's probes, read by Use_Rate
   Cache_Var_Dummy : Boolean := True;
   Cache_Dummy_Out : Boolean := True;

   --  The cache side's write dummy in edges (SRAM_WDUMMY_CYCLELEN + 1),
   --  0 for that of the latency codes in force (the command side's): for
   --  the psram program's probes
   Cache_Write_Dummy : Natural range 0 .. 64 := 0;

   --  MSPI0 set for the cache's accesses with the latency codes and the
   --  probes' settings in force ([PS] s_config_mspi_for_psram; Use_Rate
   --  ends with it)
   procedure For_The_Cache;

   --  The bus's rate in force, in MHz, from the MPLL as set
   Rate_Taken : Natural := 20;

   --  The last Use_Rate's guard: the rate asked in MHz, the memory clock
   --  read from the chip's dividers (ESP32P4_CPU_Clock.Mem_MHz), whether
   --  the guard refused the rate asked (ESP32P4_PSRAM_Tuning.Guarded:
   --  then a line on UART0 names the three), and whether the scan of
   --  the rate the guard let through had no margin (a fallback)
   Rate_Asked    : Natural := 0;
   Guard_Mem_MHz : Natural := 0;
   Guard_Refused : Boolean := False;
   Fell_Back     : Boolean := False;

   --  The guard left out: for the psram program's probes only (the
   --  variants rb*, which measure the rates it refuses)
   Unguarded : Boolean := False;

   --  Rate_Scan's window: the longest run of points where every read
   --  was equal, its first point and its length (0: none)
   procedure Window (First, Length : out Natural);

   --  The rate Start asks of Use_Rate: the scenario's, or a probe's
   --  (the psram program's variants box200 and soak200)
   Start_Rate : Rate_T := ESP32P4_PSRAM_Target.Rate;

   --  Rate set and, when tuned, scanned (Last_Scan; the chosen phase and
   --  point left set); an untuned rate's pins as the reset left them. The
   --  cache's side is not set: Use_Rate, before the cache's first access
   procedure Try_Rate (Rate : Rate_T);

   --  Rate guarded by the memory clock in force (a slower rate when the
   --  clock cannot carry it, with its line), then Try_Rate of it; without
   --  a margin (an untuned rate: without all its reads equal) the same
   --  for Fallback, and without it the crystal's 20 MHz; then the
   --  controller set for the cache (Rate_Taken)
   procedure Use_Rate (Rate : Rate_T; Fallback : Rate_T);

   --  The MMU's entries 0 .. Bytes / Page - 1: 0x4800_0000 + n x Page to
   --  the PSRAM's page n (SPI_MEM_S_MMU_ITEM_INDEX / CONTENT, the page
   --  with SOC_MMU_PSRAM_VALID bit 11 and SOC_MMU_ACCESS_PSRAM bit 10)
   procedure Map (Bytes : Unsigned_32);

   --  The MMU's entry N as read back
   function Entry_Of (N : Unsigned_32) return Unsigned_32;

   --  The memory probe's tools (the psram program's variant map, never
   --  the box's): a line of 64 B read or written by the command side
   --  (MSPI1, one command of the 64 B FIFO, Sync_Read or Sync_Write
   --  with the dummies of the latency codes in force) at the device's
   --  offset Offset; Line_Lost when the command did not end (the
   --  controller recovered as in a scan)
   type Line_T is array (Unsigned_32 range 0 .. 15) of Unsigned_32;

   --  The device's mode registers read now, at the rate and latency
   --  codes in force
   procedure Modes_Now (Modes : out Mode_Registers_T);
   procedure Read_Line (Offset : Unsigned_32; Line : out Line_T; Line_Lost : out Boolean);
   procedure Write_Line (Offset : Unsigned_32; Line : Line_T; Line_Lost : out Boolean);

   --  The MPLL's rate in force (0 before its start), and the MPLL taken
   --  to Rate_MHz (a multiple of 20) by the analog writes of its start
   --  (register 2's divider, the analog reset, the calibration: the same
   --  writes with another divider), the PSRAM's clocks on the crystal at
   --  20 MHz meanwhile: a Try_Rate or Use_Rate follows. MPLL_Now is the
   --  rate read back, 0 when the calibration did not end
   MPLL_Now : Natural := 0;
   procedure Set_MPLL (Rate_MHz : Positive)
     with Pre => Rate_MHz mod 20 = 0 and then Rate_MHz in 200 .. 500;

end ESP32P4_PSRAM;
