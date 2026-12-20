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

--  The arming of the brown-out detector's mode-1 reset, without a
--  register: from the two words of LP_ANA as read, the words to write in
--  order or a refusal. ESP32P4_Brownout_Chip (ports/esp32p4/supply)
--  reads, writes and reads back; obj/esp32p4_supply_test checks this unit
--  on the host. The words are the user's approval of 2026-12-20 and no
--  others: bit 1 of LP_ANA_FIB_ENABLE (0x5011_301C) cleared, 0xFFFFFFFF
--  to 0xFFFFFFFD, then bit 31 of LP_ANA_BOD_MODE1_CNTL (0x5011_3004),
--  bod_mode1_reset_ena, set, 0x00000000 to 0x80000000, in that order
--  (ESP-IDF v5.5.4, components/hal/esp32p4/include/hal/brownout_ll.h,
--  brownout_ll_ana_reset_enable (true);
--  soc/esp32p4/register/hw_ver3/soc/lp_analog_peri_struct.h: fib_enable
--  at +0x1C, bod_mode1_cntl at +0x04; read as documentation, nothing
--  carried over but the numbers). The threshold (on the analog I2C bus)
--  is not written. A word read that is neither the ROM's nor the armed
--  one is refused: nothing written.

with Interfaces; use Interfaces;

package ESP32P4_Brownout is

   pragma Pure;

   FIB_Enable_Address : constant := 16#5011_301C#;
   Mode_1_Address     : constant := 16#5011_3004#;

   --  The words as the ROM leaves them (the chip, 2026-12-19) and armed
   ROM_FIB     : constant Unsigned_32 := 16#FFFF_FFFF#;
   Armed_FIB   : constant Unsigned_32 := 16#FFFF_FFFD#;
   ROM_Mode_1  : constant Unsigned_32 := 16#0000_0000#;
   Armed_Mode_1 : constant Unsigned_32 := 16#8000_0000#;

   --  Ready: steps to write (both, or the second only when the first is
   --  written already); Already_Armed: nothing to write; Refused: a word
   --  that is neither, or the second written without the first
   type Verdict_T is (Ready, Already_Armed, Refused);

   function Judge (FIB, Mode_1 : Unsigned_32) return Verdict_T;

   --  One write: the register, the word it must hold before, the word
   --  written
   type Step_T is record
      Address : Unsigned_32 := 0;
      Before  : Unsigned_32 := 0;
      Value   : Unsigned_32 := 0;
   end record;

   type Step_List_T is array (1 .. 2) of Step_T;

   type Steps_T is record
      Count : Natural range 0 .. 2 := 0;
      List  : Step_List_T := (others => (others => <>));
   end record;

   --  The steps in their order
   function Plan (FIB, Mode_1 : Unsigned_32) return Steps_T
     with Pre => Judge (FIB, Mode_1) = Ready;

end ESP32P4_Brownout;
