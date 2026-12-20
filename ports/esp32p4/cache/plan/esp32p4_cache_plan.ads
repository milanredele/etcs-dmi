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

--  The arithmetic of a write-back of the ESP32-P4's caches over a range
--  of the PSRAM, without a register access, tested on the host
--  (esp32p4_cache_test): the registers' places and bits, the lines of
--  the caches that hold a range of bytes, the panel's rows as a range,
--  the uncached view of an address, a sync operation's end.
--
--  Sources. [TRM] 9.3.3.2 and 9.3.3.3 (p. 911-913): the L1 data cache
--  64 KB, lines of 64 B, write-through or write-back; the L2 cache 128,
--  256 or 512 KB, lines of 64 or 128 B; the operations write-back,
--  clean, invalidate, preload, lock; the manual gives no register of
--  them. [TRM] 9.3.3.1 p. 911: the PSRAM at 0x4800_0000 through the
--  cache and at 0x8800_0000 without it. The registers are ESP-IDF's
--  (v5.5.4, Apache-2.0, read as documentation, nothing linked):
--  components/soc/esp32p4/register/hw_ver3/soc/cache_reg.h,
--  CACHE_SYNC_CTRL_REG (DR_REG_CACHE_BASE + 0x98: CACHE_WRITEBACK_ENA
--  bit 2, CACHE_SYNC_DONE bit 4), CACHE_SYNC_MAP_REG (+ 0x9C: bit 4 the
--  L1 data cache, bit 5 the L2 cache), CACHE_SYNC_ADDR_REG (+ 0xA0, the
--  start's virtual address), CACHE_SYNC_SIZE_REG (+ 0xA4, 28 bits),
--  CACHE_L2_CACHE_CACHESIZE_CONF_REG (+ 0x278, one-hot: bit 9 128 KB,
--  bit 10 256 KB, bit 11 512 KB), CACHE_L2_CACHE_BLOCKSIZE_CONF_REG
--  (+ 0x27C, one-hot: bit 3 64 B, bit 4 128 B); the order, the L1 data
--  cache first and the L2 cache after it, is that of
--  components/hal/esp32p4/include/hal/cache_ll.h, cache_ll_writeback_addr
--  for the external memory's level 2 (each through the ROM's
--  Cache_WriteBack_Addr, CACHE_MAP_L1_DCACHE 0x10 and CACHE_MAP_L2_CACHE
--  0x20 of components/esp_rom/esp32p4/include/esp32p4/rom/cache.h, which
--  we do not call); components/esp_mm/esp_cache_msync.c asks the
--  address and the size aligned to the level's line.

with Interfaces; use Interfaces;

package ESP32P4_Cache_Plan
  with Pure
is

   Cache_Base     : constant := 16#3FF1_0000#;
   Sync_Ctrl      : constant := Cache_Base + 16#98#;
   Sync_Map       : constant := Cache_Base + 16#9C#;
   Sync_Addr      : constant := Cache_Base + 16#A0#;
   Sync_Size      : constant := Cache_Base + 16#A4#;
   L2_Size_Conf   : constant := Cache_Base + 16#278#;
   L2_Block_Conf  : constant := Cache_Base + 16#27C#;

   Writeback_Ena  : constant Unsigned_32 := 2#0_0100#;
   Sync_Done      : constant Unsigned_32 := 2#1_0000#;
   Map_L1_DCache  : constant Unsigned_32 := 16#10#;
   Map_L2_Cache   : constant Unsigned_32 := 16#20#;
   Max_Sync_Size  : constant := 16#0FFF_FFFF#;

   L1_Line_Bytes  : constant := 64;

   --  The PSRAM's window through the cache and its uncached twin
   PSRAM_Cached   : constant := 16#4800_0000#;
   PSRAM_Uncached : constant := 16#8800_0000#;
   PSRAM_Window   : constant := 16#0400_0000#;

   --  The L2 cache's line from its block size register (one-hot): 64 or
   --  128 B; 128 when the word names neither alone (a cover by 128 B
   --  lines covers the lines of 64 B too)
   function L2_Line_Bytes (Conf : Unsigned_32) return Positive;

   --  The L2 cache's size in bytes from its size register (one-hot), 0
   --  when it names none of 128, 256 and 512 KB alone
   function L2_Size_Bytes (Conf : Unsigned_32) return Natural;

   --  The line a write-back over both levels is aligned to: the larger
   --  of the L1 data cache's and the L2 cache's
   function Sync_Line (L2_Line : Positive) return Positive
   is (Positive'Max (L1_Line_Bytes, L2_Line));

   type Range_T is record
      First : Unsigned_32 := 0;
      Size  : Unsigned_32 := 0;
   end record;

   --  A range of bytes inside the PSRAM's cached window
   function In_PSRAM (R : Range_T) return Boolean
   is (R.First >= PSRAM_Cached
       and then R.First - PSRAM_Cached <= PSRAM_Window
       and then R.Size <= PSRAM_Window - (R.First - PSRAM_Cached));

   --  The whole lines of Line bytes that hold a byte of R (R's start
   --  rounded down, its end rounded up); an empty R stays empty
   function Cover (R : Range_T; Line : Positive) return Range_T
     with Pre => In_PSRAM (R) and then Line <= 4096;

   --  The bytes of rows First_Row .. Last_Row of Row_Bytes each from
   --  Base; empty when Last_Row < First_Row
   function Rows (Base      : Unsigned_32;
                  Row_Bytes : Positive;
                  First_Row : Natural;
                  Last_Row  : Integer) return Range_T
     with Pre => Row_Bytes <= 65_536 and then First_Row <= 65_536
                 and then Last_Row <= 65_536;

   --  The uncached view of an address of the cached window
   function Uncached (Address : Unsigned_32) return Unsigned_32
     with Pre => Address >= PSRAM_Cached
                 and then Address - PSRAM_Cached < PSRAM_Window;

   --  A sync operation started with CACHE_WRITEBACK_ENA has ended: the
   --  enable cleared by the hardware and the done bit set
   function Finished (Ctrl : Unsigned_32) return Boolean
   is ((Ctrl and Writeback_Ena) = 0 and then (Ctrl and Sync_Done) /= 0);

   --  The reads of the control register after which a sync operation that
   --  has not ended is given up (ours, kept by the user on 2026-12-20:
   --  thousands of times the 6655 polls the whole frame took on the chip)
   Max_Polls : constant := 50_000_000;

   --  What a write-back over a range came to: every line written back
   --  from both levels (or none to write), the range refused (outside the
   --  PSRAM's cached window, or larger than a sync operation takes), the
   --  L1 data cache's operation not ended within its polls (the L2's then
   --  not started), the L2 cache's not ended
   type Outcome_T is (Written, Refused, L1_Not_Ended, L2_Not_Ended);

   --  A write-back's steps over Range_Of in their order: the range judged
   --  (Refused, or nothing to do when its cover by lines of Line bytes is
   --  empty), Fence, the L1 data cache's operation (Map_L1_DCache), the L2
   --  cache's (Map_L2_Cache) only when the L1's ended, Fence; Sync's Done
   --  False when its operation did not end
   generic
      with procedure Sync (Map   : Unsigned_32;
                           Lines : Range_T;
                           Done  : out Boolean);
      with procedure Fence;
   procedure Write_Back_Steps (Range_Of : Range_T;
                               Line     : Positive;
                               Outcome  : out Outcome_T)
     with Pre => Line <= 4096;

end ESP32P4_Cache_Plan;
