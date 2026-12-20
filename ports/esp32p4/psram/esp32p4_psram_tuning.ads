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

--  The PSRAM's read timing above 30 MHz, the arithmetic and the choice,
--  pure (tested on the host by esp32p4_psram_tuning_test; the registers
--  are ESP32P4_PSRAM's). The scheme is ESP-IDF's tuning by the DQS, read
--  as documentation (master of 2026-12-18 and v5.5.1, Apache-2.0, no
--  code copied): mspi_timing_by_dqs.c (mspi_timing_get_psram_tuning_phases,
--  _delaylines, mspi_timing_psram_select_best_tuning_phase, _delayline),
--  mspi_timing_tuning.c (s_find_max_consecutive_success_points) and
--  mspi_timing_tuning_configs.h (MSPI_TIMING_DELAYLINE_TEST_NUMS 100, the
--  test's 128 B at the device's 0x80). Entry points: Clock_Word for a
--  divisor; the phase's and the delay's scan results to Best_Phase,
--  Best_Point and Has_Margin; DQS_Delay and Data_Delay for a point.

with Interfaces; use Interfaces;

package ESP32P4_PSRAM_Tuning is

   pragma Pure;

   --  The DQS phases: 0 .. 3 = 67.5, 78.75, 90, 101.25 degrees
   --  (mspi_ll.h MSPI_LL_DQS_PHASE_*)
   Phases : constant := 4;
   subtype Phase_T is Natural range 0 .. Phases - 1;

   --  The delay line's points: k < 16 delays the DQS by 15 - k, k >= 16
   --  the data (and CK, CS) by k - 15; point 15 delays nothing
   Points : constant := 31;
   subtype Point_T is Natural range 0 .. Points - 1;
   No_Delay : constant Point_T := 15;

   subtype Delay_T is Natural range 0 .. 15;
   function DQS_Delay (P : Point_T) return Delay_T is
     (if P < 16 then 15 - P else 0);
   function Data_Delay (P : Point_T) return Delay_T is
     (if P < 16 then 0 else P - 15);

   --  The reads of a point of the delay line (ESP-IDF's 100); a phase is
   --  read once
   Reads_Per_Point : constant := 100;

   --  Decision: the passing points on each side of the chosen point a
   --  rate needs to be taken (ours: ESP-IDF takes any window longer
   --  than one point); 2, the user's to confirm
   Margin : constant := 2;

   --  The passes of each phase or point (a pass: every read equal)
   type Counts_T is array (Natural range <>) of Natural;

   --  The longest run of indices whose count is Need, the first of the
   --  longest on a tie; Length 0 when none passed
   procedure Longest_Run (Counts : Counts_T;
                          Need   : Natural;
                          First  : out Natural;
                          Length : out Natural);

   --  ESP-IDF's phase: the first of the longest run of single passes,
   --  phase 0 when none passed
   function Best_Phase (Counts : Counts_T) return Natural;

   --  ESP-IDF's point: the longest run's end less half its length,
   --  point 0 when the run is one point or none
   function Best_Point (Counts : Counts_T; Need : Natural) return Natural;

   --  Whether Chosen lies in the longest run with Margin passing points
   --  on each side of it
   function Has_Margin (Counts : Counts_T;
                        Need   : Natural;
                        Chosen : Natural) return Boolean;

   --  The bus clock's register (SPI_MEM_S_SRAM_CLK, SPI1_MEM_S_CLOCK:
   --  CLKCNT_N [23:16] = D - 1, CLKCNT_H [15:8] = D / 2 - 1, CLKCNT_L
   --  [7:0] = D - 1; D = 1 the core clock itself, CLK_EQU_SYSCLK bit 31;
   --  ESP-IDF's psram_ctrlr_ll_set_bus_clock) for an even divisor D
   function Clock_Word (D : Positive) return Unsigned_32
     with Pre => D = 1 or else (D mod 2 = 0 and then D <= 256);

   --  A rate of the PSRAM's bus: the controller's core clock, its source
   --  (PERI_CLK_CTRL00 PSRAM_CLK_SRC_SEL: 0 the 40 MHz crystal, 2 the
   --  SPLL's 480 MHz) and divisor (CORE_CLK_DIV_NUM + 1), the bus divisor
   --  on both MSPIs, the DLL's calibration bit, and whether the read
   --  timing is scanned (else the pins' delays are left as the reset's),
   --  and the controller's extra dummy cycles before the data on both
   --  paths (EXTRA_DUMMY_CYCLELEN [4:2] of TIMING_CALI and
   --  SMEM_TIMING_CALI, spi_mem_s_reg.h)
   type Rate_T is record
      Source   : Unsigned_32 := 0;
      Core_Div : Positive := 1;
      Bus_Div  : Positive := 2;
      DLL      : Boolean := False;
      Tuned    : Boolean := False;
      Extra    : Natural range 0 .. 7 := 0;
      --  the device's latency codes of ESP-IDF's 200 MHz (read 4, write
      --  1, dummies 2 x (14 - 1) and 2 x (7 - 1)), else those of 80 MHz
      --  and below (read 2, write 2, 2 x (10 - 1) and 2 x (5 - 1))
      Fast     : Boolean := False;
   end record;

   --  The MPLL's rate when it is the source (PSRAM_CLK_SRC_SEL 1):
   --  ESP-IDF's 400 MHz for 200 MHz ([MT] MSPI_TIMING_MPLL_FREQ_MHZ)
   MPLL_MHz : constant := 400;

   --  The bus's rate in MHz with the MPLL at MPLL MHz (as set: 0 when
   --  it is not up)
   function MHz_At (R : Rate_T; MPLL : Natural) return Natural is
     ((case R.Source is when 0 => 40, when 1 => MPLL, when others => 480)
      / R.Core_Div / R.Bus_Div);

   --  The bus's rate in MHz with the MPLL at ESP-IDF's MPLL_MHz: the
   --  rate a Rate_T asks for
   function MHz (R : Rate_T) return Natural is (MHz_At (R, MPLL_MHz));

   --  The MPLL's divider field (I2C_MPLL_DIV_ADDR, bits 7:3 of the
   --  analog register 2, regi2c_mpll.h) for a rate in MHz: rate / 20 - 1
   --  (clk_tree_ll.h clk_ll_mpll_set_config_v3), the reference divider
   --  (bits 2:0) kept
   function MPLL_Div_Byte (Rate_MHz : Positive; Old : Unsigned_8) return Unsigned_8 is
     (Shift_Left (Unsigned_8 (Rate_MHz / 20 - 1), 3) or (Old and 7))
     with Pre => Rate_MHz in 20 .. 640;

   --  The MPLL's rate by its register 2: 40 x (div + 1) / (ref + 1)
   --  (clk_ll_mpll_get_freq_mhz)
   function MPLL_Rate (Reg_2 : Unsigned_8) return Natural is
     (40 * (Natural (Shift_Right (Reg_2, 3)) + 1) / (Natural (Reg_2 and 7) + 1));

   --  The device's start: the crystal at 20 MHz, untuned, without the DLL
   Crystal : constant Rate_T := (others => <>);

   --  The bus's rate at most this many times the memory clock (MEM_CLK,
   --  which feeds the cache's side of the controller). decision: 4, a
   --  bound of ours for the user to confirm: on the chip (2026-12-20,
   --  the psram program's variants rb20 .. rb107) the cache's write
   --  burst landed late on every line from a ratio of 7.5 (bus 150 MHz
   --  at a memory clock of 20, 200 at 26.7) and on none up to 7.0 (140
   --  at 20, 160 at 26.7, 200 at 32); 4 is a factor of 1.75 below the
   --  last clean ratio. Neither the manual nor ESP-IDF names a ratio
   Max_Bus_Per_Mem : constant := 4;

   --  Whether a memory clock of Mem_MHz carries a bus of Bus_MHz
   function Carried (Bus_MHz, Mem_MHz : Natural) return Boolean is
     (Bus_MHz <= Max_Bus_Per_Mem * Mem_MHz);

   --  The rate below 200 MHz: 100 MHz, the MPLL's 400 by 4, the DLL, the
   --  latency codes of 80 MHz
   Step_Down : constant Rate_T :=
     (Source => 1, Core_Div => 1, Bus_Div => 4, DLL => True, Tuned => True,
      Extra => 0, Fast => False);

   --  The guard of a rate asked: Asked when Mem_MHz carries it, else the
   --  first of Step_Down, Fallback and Crystal slower than Asked that it
   --  carries, else Crystal
   function Guarded (Asked, Fallback : Rate_T; Mem_MHz : Natural) return Rate_T;

   --  The reference's 32 words (128 B) written at the device's 0x80 and
   --  read back at every point: every bit toggled between neighbours
   function Reference (I : Natural) return Unsigned_32 is
     (if I mod 2 = 0
      then Rotate_Left (Unsigned_32'(16#55AA_33CC#), I mod 32)
      else not Rotate_Left (Unsigned_32'(16#55AA_33CC#), (I - 1) mod 32));

   --  The memory probe's pattern: the word at the device's byte offset O
   --  (a multiple of 4) is four bytes, each byte's two top bits its lane
   --  within the word (0 .. 3) and its six low bits a field of O mixed
   --  with the word's index W = O / 4 mod 64 in its 256 B block: lane 0
   --  W, lane 1 K1 + W, lane 2 K2 + 3 W, lane 3 K3 + 5 W + K1 (mod 64),
   --  where K1 = O / 256, K2 = O / 16 KB, K3 = O / 1 MB (each mod 64).
   --  So the 256 bytes of an aligned block (a cache line and its three
   --  neighbours) all differ, a byte read in the wrong lane shows by its
   --  top bits, and a 16-bit beat alone (the bus's unit, x16 DDR) names
   --  the beat it belongs to within its 16 KB, a whole word anywhere in
   --  64 MB (Beat_Origin, Word_Origin)
   function Field_Of (O : Unsigned_32; Shift : Natural) return Unsigned_32 is
     (Shift_Right (O, Shift) and 63);

   function Pattern_Word (O : Unsigned_32) return Unsigned_32 is
     (Field_Of (O, 2)
      or Shift_Left (16#40# or ((Field_Of (O, 8) + Field_Of (O, 2)) and 63), 8)
      or Shift_Left (16#80# or ((Field_Of (O, 14) + 3 * Field_Of (O, 2)) and 63), 16)
      or Shift_Left (16#C0# or ((Field_Of (O, 20) + 5 * Field_Of (O, 2)
                                 + Field_Of (O, 8)) and 63), 24));

   --  The device's offset a 16-bit beat read at offset At (even) belongs
   --  to by its value: a beat of lanes 0 and 1 (a word's lower half) or 2
   --  and 3 (its upper half) decoded within At's 16 KB (the upper half
   --  by At's K2 and K3); Known False for a beat of other lanes (a
   --  constant, a byte from another lane, a beat of no pattern)
   type Origin_T is record
      Known  : Boolean := False;
      Origin : Unsigned_32 := 0;
   end record;

   function Beat_Origin (At_Offset : Unsigned_32; Beat : Unsigned_16) return Origin_T;

   --  The device's offset a whole word read belongs to, anywhere in the
   --  64 MB its fields name; Known False unless its lanes are 0 .. 3 in
   --  order
   function Word_Origin (Word : Unsigned_32) return Origin_T;

end ESP32P4_PSRAM_Tuning;
