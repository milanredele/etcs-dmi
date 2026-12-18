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

--  The probe of what the ESP32-P4's ROM leaves to the program it starts
--  (ports/esp32p4/run.sh probe, under the emulator; on the board the same
--  image answers the same questions): the stack pointer the ROM jumped
--  with, mstatus, UART0's divisor and configuration, the three boot
--  watchdogs' configuration as the ROM leaves them, the cycle and
--  instruction counters over a known loop; then it does not stop the
--  watchdogs and prints a line every 100 million instructions, so that a
--  watchdog's reset shows as the ROM's banner again. Every register is
--  the manual's (ports/esp32p4/README.md), as in ESP32P4_Board.

with ESP32P4_Board;   use ESP32P4_Board;
with Mem_C;
pragma Unreferenced (Mem_C);  --  memcpy and memset, ahead of the runtime's
with Interfaces;      use Interfaces;
with System.Machine_Code;
with System.Storage_Elements;

procedure Probe_Main is

   function Reg (Address : Unsigned_32) return Unsigned_32 is
      R : Unsigned_32
        with Import, Volatile,
             Address => System.Storage_Elements.To_Address
                          (System.Storage_Elements.Integer_Address (Address));
   begin
      return R;
   end Reg;

   procedure Set (Address : Unsigned_32; Value : Unsigned_32) is
      R : Unsigned_32
        with Import, Volatile,
             Address => System.Storage_Elements.To_Address
                          (System.Storage_Elements.Integer_Address (Address));
   begin
      R := Value;
   end Set;

   function Mstatus return Unsigned_32 is
      V : Unsigned_32;
   begin
      System.Machine_Code.Asm
        ("csrr %0, mstatus", Outputs => Unsigned_32'Asm_Output ("=r", V),
         Volatile => True);
      return V;
   end Mstatus;

   function Cycles return Unsigned_32 is
      V : Unsigned_32;
   begin
      System.Machine_Code.Asm
        ("csrr %0, mcycle", Outputs => Unsigned_32'Asm_Output ("=r", V),
         Volatile => True);
      return V;
   end Cycles;

   function Instructions return Unsigned_32 is
      V : Unsigned_32;
   begin
      System.Machine_Code.Asm
        ("csrr %0, minstret", Outputs => Unsigned_32'Asm_Output ("=r", V),
         Volatile => True);
      return V;
   end Instructions;

   --  A loop of 2 * Count instructions (an add and a branch)
   procedure Spin (Count : Unsigned_32) is
   begin
      System.Machine_Code.Asm
        ("1: addi %0, %0, -1" & ASCII.LF & "bnez %0, 1b",
         Inputs => Unsigned_32'Asm_Input ("r", Count),
         Clobber => "memory", Volatile => True);
   end Spin;

   C0, C1, I0, I1 : Unsigned_32;
   Line : Unsigned_64 := 0;
begin
   Put_Line ("probe: rom sp " & Hex (ROM_Stack_Pointer)
             & ", mstatus " & Hex (Mstatus));
   Put_Line ("probe: uart0 clkdiv " & Hex (Reg (16#500C_A014#))
             & ", conf0 " & Hex (Reg (16#500C_A020#)));
   Put_Line ("probe: mwdt0 config0 " & Hex (Reg (16#500C_2048#))
             & ", rwdt config0 " & Hex (Reg (16#5011_6000#))
             & ", swd config " & Hex (Reg (16#5011_601C#)));
   --  The caches and the flash MMU (registers of ESP-IDF's sources, not
   --  of the manual: ports/esp32p4/README.md): the L2 cache's size and
   --  control, the L1 instruction cache's control, the MMU's first two
   --  entries; then flash page 1 mapped at 0x4001_0000 and read there
   --  (run.sh puts the word "DMI!" at flash offset 0x10000; the uncached
   --  alias 0x8001_0000 is a bus fault under the emulator)
   Put_Line ("probe: l2 cachesize " & Hex (Reg (16#3FF1_0278#))
             & ", l2 ctrl " & Hex (Reg (16#3FF1_0270#))
             & ", l1 icache ctrl " & Hex (Reg (16#3FF1_0000#)));
   for Entry_Index in Unsigned_32 range 0 .. 1 loop
      Set (16#5008_C380#, Entry_Index);
      Put_Line ("probe: flash mmu entry " & Image (Unsigned_64 (Entry_Index))
                & " " & Hex (Reg (16#5008_C37C#)));
   end loop;
   Set (16#5008_C380#, 1);
   Set (16#5008_C37C#, 16#1000# + 1);
   Put_Line ("probe: flash page 1 mapped: at 0x40010000 "
             & Hex (Reg (16#4001_0000#)));
   --  The EMAC (a Synopsys DesignWare GMAC at 0x5009_8000 by the
   --  emulator's documentation; TRM chapter 57): its version register
   --  (0x20) and the PHY's identifier (MII registers 2 and 3) at the PHY
   --  addresses 0 and 1 through GMII_ADDRESS (0x10: the PHY address in
   --  15:11, the register in 10:6, busy in bit 0) and GMII_DATA (0x14);
   --  the EMAC's bus clock is switched on first (EMAC_SYS_CLK_EN, bit 13
   --  of HP_SYS_CLKRST_SOC_CLK_CTRL1_REG): on the board a read of the
   --  EMAC as the ROM leaves it ends in a watchdog's reset (seen on
   --  2026-12-18; the emulator answers without the clock)
   Put_Line ("probe: soc clk ctrl1 " & Hex (Reg (16#500E_6018#)));
   Set (16#500E_6018#, Reg (16#500E_6018#) or 2**13);
   Put_Line ("probe: emac version " & Hex (Reg (16#5009_8020#)));
   for PHY in Unsigned_32 range 0 .. 1 loop
      for MII in Unsigned_32 range 2 .. 3 loop
         Set (16#5009_8010#, PHY * 2**11 + MII * 2**6 + 1);
         for Poll in 1 .. 1000 loop
            exit when Reg (16#5009_8010#) mod 2 = 0;
         end loop;
         Put_Line ("probe: phy " & Image (Unsigned_64 (PHY)) & " register "
                   & Image (Unsigned_64 (MII)) & " "
                   & Hex (Reg (16#5009_8014#)) & ", busy "
                   & Image (Unsigned_64 (Reg (16#5009_8010#) mod 2)));
      end loop;
   end loop;
   C0 := Cycles;
   I0 := Instructions;
   Spin (1_000_000);
   C1 := Cycles;
   I1 := Instructions;
   Put_Line ("probe: a loop of 2000000 instructions: mcycle "
             & Image (Unsigned_64 (C1 - C0)) & ", minstret "
             & Image (Unsigned_64 (I1 - I0)));
   loop
      Spin (50_000_000);
      Line := Line + 1;
      Put_Line ("probe: watchdogs not stopped, alive "
                & Image (Line * 100) & " million instructions");
   end loop;
end Probe_Main;
