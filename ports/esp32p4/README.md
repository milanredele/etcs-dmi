# The DMI's board: Waveshare ESP32-P4-WIFI6-DEV-KIT-B

The facts our programs for this board rest on, each with its source, read
on 2026-12-13, before the board was here; it arrived on 2026-12-18, and
what it has shown since is said in each section as "on the board" or "on
the chip" with its date (the first program, the clock, the I2C bus, the
box with its link, the external RAM, the display): a fact without those
words was not seen on the board itself. "From memory" marks what no page read gave;
"not found" what was looked for and not found. The sources are the
maker's and Espressif's; this file holds the facts, not their documents.

Sources:
[S] the kit's schematic, `ESP32-P4-WIFI6-DEV-KIT-schematic.pdf` (the
maker's resources page; one drawn sheet, A4, with Altium's net names
embedded as hidden text, read with `pdftotext -raw` and the drawing read
by eye at 400 dpi); [W] https://docs.waveshare.com/ESP32-P4-WIFI6-DEV-KIT
and its FAQ; [D] https://www.waveshare.com/wiki/7-DSI-TOUCH-A;
[DS] Espressif, ESP32-P4 Series Datasheet, pre-release v0.7;
[TRM] Espressif, ESP32-P4 Technical Reference Manual, version 1.0
(3764 pages; "p." is the PDF page); [IF] ESP-IDF, App Image Format
(esp32p4); [ST] ESP-IDF, Application Startup Flow (esp32p4);
[EF] esptool, Firmware Image Format (esp32p4); [H] ESP-IDF's
`components/bootloader_support/include/esp_app_format.h` (Apache-2.0);
[L] Linux `drivers/input/touchscreen/goodix.c` (GPL-2.0, read for facts
only); [C] https://components.espressif.com/components/waveshare/esp_lcd_ili9881c;
[Q] https://github.com/espressif/esp-toolchain-docs (qemu/README.md);
[EE] Espressif's ESP Emulator, release v1.5.0 (https://github.com/espressif/esp-emulator,
Apache-2.0; its guides FEATURES.md, CLI.md, NETWORKING.md,
HOST-INTERFACES.md, PARTS.md of that tag, read 2026-12-13);
[IDF] ESP-IDF's sources (Apache-2.0) read as documentation, by file and
constant where used: `components/soc/esp32p4/include/soc/ext_mem_defs.h`,
`components/soc/esp32p4/register/soc/spi_mem_c_reg.h`,
`components/hal/esp32p4/include/hal/mmu_ll.h` and `cache_ll.h` (v5.5.1),
`components/soc/esp32p4/register/hw_ver3/soc/reg_base.h`,
`components/esp_system/ld/esp32p4/memory.ld.in`,
`components/bootloader/subproject/main/ld/esp32p4/bootloader.memory.ld.in`
(master of 2026-12-13); for the display (read 2026-12-14):
`components/soc/esp32p4/register/hw_ver3/soc/mipi_dsi_bridge_struct.h`
(the bridge's fields' places), `reg_base.h` (`DR_REG_DSI_BRG_BASE`,
`DR_REG_DMAC_BASE`);
[IDF-LCD] the maker's repository github.com/waveshareteam/Waveshare-ESP32-components,
`display/lcd/esp_lcd_ili9881c/esp_lcd_ili9881c.c` and
`include/esp_lcd_ili9881c.h` (master of 2026-12-14; SPDX
Apache-2.0, "2024 Espressif Systems"): the ILI9881C's initialisation
and the 720 x 1280 timings, carried over as data with the attribution in
`ports/esp32p4/dsi/ili9881c_init.ads`;
[COSIM] the emulator's `proto/esp_cosim.proto` of tag v1.5.0
(Apache-2.0): the co-simulation bus's messages (`Register`, `Claim.dsi`,
`DsiEvent`), from which `tools/dsi_panel.py` is written.

"Under the emulator" marks what a program of ours saw under [EE]
(`ports/esp32p4/run.sh`, `run.sh probe`): the chip's own mask ROM runs
there, but a few ROM functions are the emulator's, peripherals are
models, and what it accepts the chip may refuse; each such fact stays on
the first hour's list until the board shows it.

## The board

| Part | Fact | Source |
|---|---|---|
| SoC | ESP32-P4NRW32X (U8): 32 MB PSRAM in the package (OPI/HPI, VDD_PSRAM 1.8 V), chip revision v3.x | [S], [DS] Table 1-1 p. 11 |
| Cores | two HP cores RV32IMAFC + Zc (Zcb, Zcmp, Zcmt) + Zb + Xhwlp, Xai custom, up to 400 MHz, five stages; an LP core RV32IMAC at 40 MHz | [DS] 4.1.1 pp. 44-45 |
| Flash | U9 GD25Q128ESIG, 16 MB, quad SPI on the dedicated pins FLASH_CS 27, Q 28, WP 29, HOLD 31, CK 32, D 33; VDD_FLASH from ESP_3V3 by R41 0R (R40 to LDO VO1 not fitted): 3.3 V, the default of VDDO_FLASH | [S]; [DS] 3.2 |
| Ethernet PHY | U2, its part name not printed on the sheet; its pins (TXER/FXSD, 50M_CLKI/TXCLK, LEDMOD/CRS, INTR_32/RXER, ISET, REGOUT, TEST_ON) are IC Plus IP101GRI's (from memory; [W] names no PHY) | [S] |
| RMII | TXEN pin 5 GPIO49, TXD1 pin 8 GPIO35, TXD0 pin 9 GPIO34, RXD1 pin 17 GPIO30, RXD0 pin 18 GPIO29, CRS_DV pin 19 GPIO28; COL/RMII pulled up (R47 5.1K: RMII mode) | [S] |
| Reference clock | a 25 MHz oscillator (Y4) into the PHY; the PHY drives 50 MHz on 50M_CLKO (pin 14) into its own 50M_CLKI (pin 10) and GPIO50, the P4's GMAC_RMII_CLK (IO MUX, EMAC RMII "alternative 2") | [S]; [DS] IO MUX table p. 22 |
| MDC, MDIO, reset | MDC pin 22 GPIO31, MDIO pin 23 GPIO52 (R100 1.5K pull-up), RESET pin 32 GPIO51 (R92, R96 not fitted) | [S] |
| PHY address | PHY_AD0 pulled up (R89 5.1K), PHY_AD3 pulled down (R62 5.1K): address 1 (the strap's reading from memory) | [S] |
| I2C | one bus: SDA GPIO7, SCL GPIO8, to the DSI connector J3 (11 SCL, 12 SDA), the CSI connector J4, the header J10, the 40-pin header P6 (4, 6) and the codec U13 (1 CCLK, 19 CDATA) | [S] |
| On the I2C bus | the codec ES8311 (address 0x18 with CE low: it answered there on the board on 2026-12-18 with its identifiers 0x83 0x11, "The I2C bus" below; its CE pin 20 on R66); the panel's touch GT9271 (0x14 or 0x5D by the INT level at its reset [L]; 0x14 on a Raspberry Pi [D]); the panel's backlight at 0x45, register 0x96, 0 to 255 ([D], said for the ESP32-P4-NANO); no other device on the sheet | [S], [D], [L] |
| DSI connector J3 | the Raspberry Pi's 15 pins: 1, 4, 7, 10, 13 GND; 2, 3 D1-/D1+; 5, 6 CLK-/CLK+; 8, 9 D0-/D0+; 11 SCL; 12 SDA; 14, 15 ESP_3V3. Two lanes. **No reset, backlight or interrupt line**: the panel's reset, backlight and touch reach the P4 only over I2C | [S] |
| DSI PHY supply | VDD_MIPI_DPHY (pin 41) on the net of VFB/VO3 (pin 73): the chip's LDO VO3 (0.5 to 2.7 V or 3.3 V, [DS] Table 2-13); the voltage it must be set to: 2.5 V from memory, to be read in the datasheet's recommended operating conditions | [S], [DS] |
| Touch interrupt and reset | not wired to the P4 (J3 has none): the touch is polled ([L] polls every 17 ms without an interrupt) | [S] |
| Codec, amplifier | ES8311 (U13): MCLK GPIO13, SCLK GPIO12, ASDOUT GPIO11, LRCK GPIO10, DSDIN GPIO9; NS4150B (U16) amplifier, enabled by AND_PA_CTRL = PA_CTRL (GPIO53 through R73) AND not EarPhone_Detect (U11 SN74LVC1G08): the speaker is muted while a plug is in the jack | [S] |
| USB to UART | CH343P (U1) on the Type-C "UART" port: its RXD (pin 5) on GPIO37 = UART0 TXD, its TXD (pin 4) on GPIO38 = UART0 RXD; DTR and RTS through Q3, Q4 to ESP_EN and GPIO35 (the automatic download) | [S]; [DS] IO MUX p. 22 |
| Other USB | the second Type-C on the chip's USB Serial/JTAG (USB_DP/DM pins 49, 50 through U15 FSUSB42UMX), a CH334F hub (U14) to the Type-A ports | [S], [W] |
| Strapping, BOOT | GPIO34 (JTAG source), GPIO35 (boot mode, weak pull-up), GPIO36 (ROM messages), GPIO37, GPIO38; GPIO35 = 1 SPI boot, GPIO35 = 0 and GPIO36 = 1 joint download boot (UART0, USB, SPI slave; "download binary files into L2MEM and execute them"); the BOOT key K2 pulls GPIO35 low; RESET K1 on ESP_EN. GPIO35 is also the PHY's TXD1 | [DS] 3.1 Table 3-3 p. 37; [S] |
| Supply | 5 V from either Type-C (USB0_5V, USB1_5V); the panel: 4.75 to 5.30 V, 0.5 A [D], on its own 2-pin cable to a 5 V pin of the 40-pin header on a Raspberry Pi [D] (for this kit: not found) | [S], [D] |
| Display | 7-DSI-TOUCH-A: 7 inches, IPS, 720 x 1280 portrait, up to 60 Hz, ILI9881(C), GT9271 ten-point touch; an initialisation sequence is needed (a video-mode panel IC); the maker's is in its component `waveshare/esp_lcd_ili9881c` 2.0.0 (its source's SPDX line: Apache-2.0, Espressif's) (repository github.com/waveshareteam/Waveshare-ESP32-components, display/lcd/esp_lcd_ili9881c); the timings of 720 x 1280: not found ([D] logs 800 x 1280 at 70 MHz for another host); colour formats of the DSI host: RGB888, RGB666, RGB565 (from memory, [TRM] ch. 44 to read) | [D], [C] |

## The chip as our first programs need it

- **Memory map** ([TRM] 9.3, Table 9.3-1 p. 907): HP ROM 128 KB at
  0x4FC0_0000; L2MEM 768 KB at 0x4FF0_0000 .. 0x4FFB_FFFF (also
  0x8FF0_0000 without the cache), shared with the L2 cache in four
  configurations: 256 KB RAM + 512 KB cache, 512 + 256, 640 + 128, 768 + 0
  (p. 908; Figure 9.3-2 p. 909 gives no addresses; [IDF] `memory.ld.in`
  for revision 3: the cache takes the **low** end, the program's RAM
  starting at 0x4FF0_0000 + the cache's size, 128, 256 or 512 KB by
  ESP-IDF's configuration; the size the ROM leaves: not found, the
  emulator models no cache in L2MEM); the ROM's own share ([IDF]
  `bootloader.memory.ld.in`, revision 3): download-mode buffers from
  0x4FFA_96B8, its stack 0x4FFB_AFC0 .. 0x4FFB_CFC0 (under the emulator
  its pointer at the reset 0x4FFB_CFC0 and at the jump to our entry
  0x4FFB_CDF0), CPU1's stack to 0x4FFB_EFC0, its data from 0x4FFB_FBB0
  to the end; ESP-IDF's bootloader is loaded at 0x4FFA_96B8 ..
  0x4FFB_CFC0, our programs' loaded parts at 0x4FFA_A000 .. 0x4FFB_A000;
  external flash through the cache and the MMU at
  0x4000_0000 .. 0x43FF_FFFF (64 MB, 64 KB pages), external RAM (the
  PSRAM) at 0x4800_0000 .. 0x4BFF_FFFF, both also uncached at
  0x8000_0000 and 0x8800_0000 "slower ... commonly used for debugging"
  (9.3.3.1 p. 911); 8 KB SPM (TCM) at 400 MHz; LP SRAM 32 KB. Before the
  flash or the PSRAM can be read through 0x4000_0000 or 0x4800_0000 the
  MMU's entries and the cache must be set; the PSRAM's controller
  (SPI0/1, MSPI) must be brought up first (its clock and calibration
  exist in [TRM] ch. 12; its registers: not documented, below).
- **The flash MMU** ([IDF], not in [TRM]): an entry per 64 KB page,
  entry n for 0x4000_0000 + n x 64 KB, written as the index into
  SPI_MEM_C_MMU_ITEM_INDEX_REG (0x5008_C380) then the content into
  SPI_MEM_C_MMU_ITEM_CONTENT_REG (0x5008_C37C): the flash page number
  (mask 0x7FF) or SOC_MMU_FLASH_VALID (bit 12). Under the emulator every
  entry reads 0 after the ROM, one entry written maps the page at once
  (the word at flash 0x10000 read at 0x4001_0000), and the uncached alias
  0x8001_0000 is a bus fault. The caches' registers (DR_REG_CACHE_BASE
  0x3FF1_0000: CACHE_L2_CACHE_CACHESIZE_CONF_REG 0x278, CTRL 0x270,
  CACHE_L1_ICACHE_CTRL_REG 0x0) all read 0x0004447F under the emulator:
  not modelled. ESP-IDF enables and invalidates the caches through ROM
  functions (`Cache_Enable_L2_Cache` 0x4FC0_0504, `Cache_Invalidate_All`
  0x4FC0_0404, `esp32p4.rom.ld`), not by registers.
- **The clocks after the ROM**: not said by [TRM] (ch. 12 documents the
  clock tree); seen on the board on 2026-12-18 (the section "The clock":
  the core on the 40 MHz crystal, the CPLL locked at 320 MHz and unused,
  our programs switch to it). Under the emulator:
  UART0's UART_CLKDIV_SYNC_REG (0x14) reads 0x0030_015B, a divisor of
  347 + 3/16, which is 115 211 bit/s from the 40 MHz crystal (115 200
  within 0.01 %); CONF0 0x0004_001C (8 data bits, no parity, one stop
  bit by the manual's fields, from memory); mcycle and minstret count
  alike (2 000 004 for a loop of 2 000 000 instructions): the emulator
  gives no cycle time, so a count is instructions, not time.
- **The watchdogs at a SPI boot** ([TRM] 19.2.2.4 p. 1557): MWDT0 (TIMG0
  at 0x500C_2000) and RWDT (LP WDT at 0x5011_6000) are enabled by the
  hardware; TIMG_WDT_FLASHBOOT_MOD_EN (bit 14 of TIMG_WDTCONFIG0_REG,
  0x48, p. 1543) and RTC_WDT_FLASHBOOT_MOD_EN (bit 12 of
  RTC_WDT_CONFIG0_REG, 0x00, p. 1560) must be cleared, after writing
  0x50D83AA1 to the write-protect registers (TIMG 0x64, RWDT 0x18; the
  enables bit 31, TIMG's CONF_UPDATE_EN bit 22). The super watchdog
  (19.3, p. 1557) resets the chip after slightly less than a second
  unless fed: RTC_WDT_SWD_AUTO_FEED_EN bit 18 of RTC_WDT_SWD_CONFIG_REG
  (0x1C, p. 1564), its key in 0x20. Under the emulator the ROM leaves
  TIMG_WDTCONFIG0 and RTC_WDT_CONFIG0 at 0 (no flash boot protection)
  and RTC_WDT_SWD_CONFIG at 0x0008_0000, and a program that stops none
  of them ran 40 s (over 100 million instructions) without a reset: the
  emulator does not model the protection the manual describes, so the
  stop stays unproven until the board.
- **The interrupts at the entry**: the ROM jumps in machine mode with
  mstatus.MIE set (under the emulator, mstatus 0x8000_6009 after our
  FS was set): the start clears it first.
- **UART0** at 0x500C_A000 ([TRM] Table 9.3-2 p. 915): UART_FIFO_REG
  0x00 (a byte written is sent), UART_STATUS_REG 0x1C with
  UART_TXFIFO_CNT in bits 23:16 (p. 2770); the FIFO's depth: 128 bytes
  from memory. A byte written to UART_FIFO_REG (the field the manual
  calls read-only) is sent: under the emulator, every line of ours.
- **The ROM's boot from flash** ([ST], [IF], [EF], [H]): CPU0 runs the
  ROM, CPU1 is held in reset; in SPI boot the ROM reads an image at flash
  offset **0x2000** (the second stage bootloader's place) and loads its
  segments "to RAM (IRAM & DRAM)". The image: a header of 24 bytes
  (magic 0xE9; the segment count, at most 16; the SPI mode; the flash
  size in the high nibble and the frequency in the low nibble of byte 3;
  the entry address u32; then the WP pin 0xEE, three drive bytes, the chip
  id u16 = 0x0012 for the ESP32-P4, the minimum revision u8, the minimum
  and maximum full revisions u16 as major x 100 + minor, four reserved
  bytes, hash_appended u8; `sizeof == 24` asserted in [H]); per segment a
  load address u32 and a length u32, then the data; zeros up to one byte
  less than a multiple of 16, then the checksum "the xor-sum of all bytes
  and the byte 0xEF" [EF] (over the segments' data only: from memory);
  then, with hash_appended 1, the SHA-256 of everything before it. What
  the ROM checks of it (the magic, the chip id, the revision range, the
  checksum, the hash; the load addresses' ranges): not found on the pages
  read. esptool writes the SPI mode and size bytes of an image at 0x2000
  on flashing and then recomputes its digest [EF]. **Under the emulator**
  (`run.sh probe`, the packer's `--bad` images): the ROM prints "SPI
  mode:DIO, clock div:2" from bytes 0x2002 and 0x2003, a "load:" line
  per segment and "entry 0x..."; a wrong checksum is refused ("Checksum
  failure. Calculated 0xb1 stored 0xeb", "ets_main.c 372", no start:
  the computed value is ours, so the checksum is over the segments' data
  only); a wrong SHA-256 is reported ("SHA-256 comparison failed ...
  Attempting to boot anyway...") and the image started all the same
  (no secure boot); a segment's address is not checked (one loaded to
  0x4800_0000, the PSRAM's window before the PSRAM is up: loaded, the
  digest then computed over what reads back there differs, started,
  "Guru Meditation Error ... Illegal instruction"); a wrong chip id is
  refused by the emulator itself before the ROM runs ("Firmware chip_id
  mismatch"), so the ROM's answer is not seen.
- **The ROM's serial download**: joint download boot (GPIO35 low at the
  reset: the BOOT key, or the CH343P's DTR/RTS) speaks Espressif's serial
  protocol on UART0 (and on the USB Serial/JTAG port); the tool that
  speaks it is Espressif's `esptool` (Python, GPL-2.0, from memory); it
  writes the flash (`write_flash 0x2000 image.bin`) or loads an image
  into L2MEM and runs it (`load_ram image.bin`, [DS] 3.1 says the mode
  allows it).
- **Emulators**: Espressif's QEMU fork lists ESP32, ESP32-S3 and
  ESP32-C3, not the ESP32-P4 [Q]; Espressif's **ESP Emulator** [EE] has
  `--chip esp32p4` (revision 3, the mask ROM "esp32p4-eco5-20250430"
  built in): `ports/esp32p4/setup-emulator.sh` installs the pinned
  release outside the repository, `ports/esp32p4/run.sh` runs our
  programs on it (exit 77 without it).

## What the manual documents for the DMI's box

| Peripheral | Register-level in [TRM] 1.0 | Espressif's / the maker's driver |
|---|---|---|
| MIPI DSI host, bridge, D-PHY | yes: ch. 44 pp. 2633-2722, 66 DSI_HOST and 38 DSI_BRG registers, the D-PHY's test codes 44.4.3.3 p. 2648; the PLL's reference clock in ch. 12 | ESP-IDF `esp_lcd` (Apache-2.0); the panel's initialisation in `waveshare/esp_lcd_ili9881c` (Apache-2.0 by its source's SPDX line) [C], [IDF-LCD] |
| I2C (touch, backlight, codec) | yes: ch. 48 pp. 2978-3060, 74 registers | ESP-IDF `esp_driver_i2c` (Apache-2.0); GT9271 by Espressif's `esp_lcd_touch_gt911` (Apache-2.0, from memory) |
| EMAC with the PHY | yes: ch. 57 pp. 3283-3363, 75 registers (a Synopsys-style MAC and DMA); the PHY's own registers in its data sheet (not read) | ESP-IDF `esp_eth` (Apache-2.0) |
| PSRAM (SPI0/1 MSPI controller, its calibration) | **not documented**: no chapter; only its clocks (ch. 12) and address ranges (ch. 9) | ESP-IDF `esp_psram`, `hal/psram_ctrlr_ll.h` (Apache-2.0) |
| Cache and MMU (code in flash, data in PSRAM) | **not documented at register level**: 9.3.3 describes them; ch. 22 holds only the caches' clock, reset and power registers | ESP-IDF `hal/mmu_ll.h`, `hal/cache_ll.h` (Apache-2.0) |
| I2S with the codec | yes: ch. 51 pp. 3130-3175, 28 registers; the ES8311's registers in its data sheet (not read) | ESP-IDF `esp_driver_i2s`, `esp_codec_dev` (Apache-2.0) |
| UART, GPIO matrix, IO MUX, clocks, watchdogs, system registers | yes: ch. 46, 11, 12, 19, 22 | |

## The first program (ports/esp32p4/first)

`ports/esp32p4/build.sh` builds it with the RISC-V GNAT 16.1.0 and the
light runtime `light-rv32imafc` of `ports/dmi/setup-toolchain.sh` (the
multilib rv32imafc/ilp32f is a subset of the HP cores' RV32IMAFC + Zc +
Zb: it fits; the Zc, Zb and custom extensions stay unused) and packs it
with `ports/esp32p4/tools/esp_image.py` (`--selftest` in
`test/check.sh`). Stage 1, "a line from Ada": about 3 kB of code and
constants, 32 B of variables, 704 B of `.bss` and a 16 KB stack, all in
the 64 KB of L2MEM at 0x4FFA_A000 (where the ROM loads ESP-IDF's
bootloader: above the L2 cache, below the ROM's stack; the emulator
runs it at 0x4FF0_0000 too, having no cache there); an image of 2896 B,
two segments, entry 0x4FFA_A000. It stops the boot's watchdogs, prints
`etcs-dmi esp32p4: a line from Ada`, from a line computed by an
elaboration `... elaboration ran, the frame is 640 x 480`, and the
panel's mapping's line. `probe` (the same project's second main) prints
what the ROM leaves (the answers above "under the emulator").

**Under the ESP Emulator** (`ports/esp32p4/run.sh`, after
`ports/esp32p4/setup-emulator.sh`; exit 0, 1, or 77 with
"esp32p4: SKIPPED: ..." without the emulator, gprbuild or the RISC-V
toolchain): the flash given to the emulator is a whole flash image as
esptool's merge-bin makes it (`esp_image.py --flash`), erased but for
the image at 0x2000 (and the DMI's code at 0x10000); the emulator reads
the image's header itself (it refuses another chip id) and the ROM reads
0x2002 and 0x2003 (mode, size and clock); 0x0 .. 0x1FFF is erased on a
real flash too. `run.sh` (the first program, about a second),
`run.sh dmi` (stage 2, a second or two), `run.sh probe` (the ROM's
answers and four bad images, about 30 s).

The flashing (the user's, on the bench's PC; the kit's "UART" USB-C port):
`pip install esptool` (Espressif's, GPL-2.0), then
`esptool.py --chip esp32p4 -p <port> write_flash 0x2000 obj/esp32p4/first/first.bin`
(the CH343P's DTR and RTS enter the download mode by themselves, else
hold BOOT while pressing RESET), then a terminal at 115200 bit/s.
Without esptool: a serial loader of ours speaking the ROM's protocol
(SLIP frames, the commands SYNC, FLASH_BEGIN, FLASH_DATA, FLASH_END, by
esptool's "Serial Protocol" page: not read here), or `load_ram` replaced
likewise; a tool of the bench, never in the program.

**The first hour with the board**, every assumption of the program with
its source, in the order to check:
1. the chip's revision (`esptool.py chip_id`: v3.x by [DS] Table 1-1;
   the emulator's ROM is eco5's; **on the board, 2026-12-18: revision
   v3.2, crystal 40 MHz, esptool 5.7.0 with its stub flasher over the
   UART port**); the image's revision range 0 .. 65535
   accepted by the ROM (under the emulator: yes);
2. the ROM loads segments into 0x4FFA_A000 .. 0x4FFB_9FFF and jumps in
   machine mode (under the emulator: yes, with mstatus.MIE set, which
   the start clears); the L2 cache's size the ROM leaves (CACHE_L2_CACHE_
   CACHESIZE_CONF_REG, 0x3FF1_0278: `probe` prints it; not modelled);
3. a wrong checksum refused, a wrong SHA-256 reported and started anyway
   (under the emulator; the checksum's 0xb1 for the first program);
4. UART0 left at 115200 bit/s from the crystal on GPIO37 (under the
   emulator: the divisor 347 + 3/16); a write to UART_FIFO_REG sends the
   byte (under the emulator: yes); the TX FIFO 128 B deep (from memory);
5. the three watchdogs stopped by the bits above: the program then idles
   without a reset; `probe` stops none and must be reset within seconds
   if the manual's flash boot protection is on (under the emulator: the
   watchdogs read 0 and no reset in 40 s: the ROM's protection is not
   modelled, the board decides; the RTC watchdog armed by a program is,
   "LP_WDT (RTC watchdog) expired: reset, reason 0x10" in its log,
   2026-12-18, "The watchdog" below);
6. the FPU on by mstatus.FS (the DMI's code uses single precision);
7. the flash MMU entries as written by the DMI's start and the code run
   from flash with the caches as the ROM leaves them (under the emulator:
   yes; the emulator models no cache, so "the caches are on after the
   ROM" is the board's to show: else `Cache_Enable_L2_Cache` of the ROM).

**On the board, 2026-12-18** (esptool 5.7.0 for the flashing at
460 800 bit/s: a read of the whole flash at 921 600 failed twice on
serial corruption; `tools/uart_capture.py` resets the chip by the
bridge's lines and reads UART0, the lines kept by the coordinator):
the ROM is `esp32p4-eco7-20260109` (the emulator's is eco5's); the flash
is the GD25Q128 (manufacturer 0xC8, device 0x4018, 16 MB).
1. revision v3.2, crystal 40 MHz; the image with the range 0 .. 65535
   taken;
2. `load:0x4ffaa000`, `entry 0x4ffaa000`, the three lines of the first
   program; the ROM's stack pointer 0x4FFB_CDF0, mstatus 0x8000_6001
   (**MIE clear**, where the emulator leaves it set; FS on); L2 cache size
   register 0x200, its control 0x10, the L1 instruction cache's control 0;
3. not tried (no bad image written to the board);
4. UART0's divisor 0x0030_015B, 347 + 3/16 as under the emulator; the
   lines arrive whole;
5. the watchdogs stopped by the bits: the echo program idled 25 s without
   a reset; **not stopped (`probe`), a reset every 650 ms** (`rst:0x7
   HP_SYS_HP_WDT_RESET`, every fifth or sixth `rst:0x10
   CHIP_LP_WDT_RESET`), 570 ms after the entry; MWDT0's config0 reads
   0x0004_C000, the RTC watchdog's 0x0001_3214, the super watchdog's
   0x12C0_0000;
6. the DMI's Render with single precision gives the golden's frame;
7. the flash MMU's entries read 0 as the ROM leaves them; the DMI's code
   runs from flash through the entries the start writes, with the caches
   as the ROM leaves them: `planning_fs` rendered, **the frame's SHA-256
   equal to the golden**, the stack's guard intact; Render 2 235 026
   instructions (the emulator: 2 235 025) in 3 511 190 cycles.
What the board showed beyond the list: **the ROM leaves the core on the
40 MHz crystal** (the probe's loop of 2 000 004 instructions took
2 000 032 cycles and about 46 ms of the host's time; the echo program's
wait of 50 ms by mcycle / 400 000 took 537 ms), so the Render is 88 ms
today and every time taken from mcycle / 400 000 runs ten times slow:
the core's PLL is ours to start (B11350; started since 2026-12-18, at
320 MHz, at 400 MHz since 2026-12-20, the section "The clock"). **A read of the EMAC as the
ROM leaves it ends in a watchdog's reset** (its bus clock, bit 13 of
HP_SYS_CLKRST_SOC_CLK_CTRL1_REG, is off: the register reads 0x7C7F_001F
and keeps the bit over a watchdog's reset; the emulator answers without
it): the probe switches it on first now; the EMAC's version reads
0x1137 (the emulator: 0x1037). The Ethernet's driver without a cable:
**the PHY found at address 1 with the identifier 0x0243 0x0C54** (the
IP101's, through our MDIO), the link down, the DMA's reset ended (the
PHY's 50 MHz reach the MAC), ready. Not tried yet: a datagram over a
cable, the display, the touch, the sound. Tried later that day: the core
on its PLL ("The clock"), the PSRAM (32 MB written and read, 0
differences, "The external RAM"), the I2C bus (the codec alone answered:
the panel, its touch with it, is not attached, "The I2C bus"), the
restart and the echo's board build ("The DMI's box with its link").

**Stage 2, the DMI on the chip (built, `ports/esp32p4/dmi`; B10688):**
`DMI_Core` renders the reference pictures of `ports/dmi/pictures`
(`dmi_light_pictures.*` and the pictures reused as a source directory,
memcpy, memmove and memset from `ports/mem`) and the program prints the frame's SHA-256 (ours,
`ESP32P4_SHA256`) on UART0; `run.sh dmi` compares it with
`test/golden/planning_fs.sha256` (`DMI_PICTURE=driver_id` with
`startup_driver_id`; `messages_full` has no golden). The arrangement is
the box's: **the code and the constants executed in place from flash**
(171 380 B of code and 261 304 B of constants at 0x4001_0000, flash
offset 0x10000, mapped one to one by `esp32p4_dmi_start.S`: seven MMU
entries, two registers of [IDF], above), the start and the variables'
initial values (1 216 B) loaded by the ROM at 0x4FFA_A000, the variables
and the frame (324 464 B) and a 32 KB stack at 0x4FF4_0000 .. 0x4FF9_7370
(above a 256 KB L2 cache; 128 KB more if the cache is set to 128 KB). Why:
the flash path is what a product needs anyway (the code grows, the L2MEM
does not; the PSRAM is for the panel's 2.76 MB frame), it needs two
registers of the SDK and no PSRAM controller (whose bring-up is the
largest undocumented part, B10682), and it keeps `Display.Screen`
unchanged (the 4-bit frame of B10255 needs a body of `dmi/`). Under the
emulator, all three pictures equal: `planning_fs`, `driver_id` against
`startup_driver_id`, `messages_full` 4718fa37...fd94c; Render 2 484 187,
1 597 941 and 2 652 971 instructions (minstret, the same code as QEMU's
RV32 run in `ports/dmi` within the 9 or 10 instructions of the counter
reads): instructions, not time, as mcycle counts the same; the time of a
Render on the chip (the flash through the cache, 400 MHz) is the board's
to measure.

## The clock (ports/esp32p4/clock)

`ESP32P4_CPU_Clock` moves the HP cores from the crystal onto the CPU PLL
(CPLL); `ESP32P4_Clock_Plan` is its arithmetic (the CPLL's dividers and
bytes, the tree's divisors and bounds, the registers' values) and
`ESP32P4_Clock_Check` the cross-check of the system timer against the
core's cycle counter (B11055), both pure and tested on the host by
`obj/esp32p4_clock_test` (in `test/check.sh`). Every program's main calls
`ESP32P4_Start.Start` first (the watchdogs, the supply's switch, then
`ESP32P4_CPU_Clock.Start`: "The supply" below) and prints its line;
`ESP32P4_Clock` (ports/esp32p4/link) measures the core's rate against the
system timer at its start and checks the timer at every read.

**What follows the tree's rates** (read from the sources, 2026-12-20,
before 400 / 200 / 200 / 100 MHz was tried): UART0, the flash and the
system timer keep the crystal (`ESP32P4_CPU_Clock`'s heading; the lines
at 400 MHz came unchanged); the system timer's 16 MHz is
`ESP32P4_Clock_Check.Ticks_Per_Ms`, whose constants (the window, the 5 %)
do not depend on the core: the rate is measured at the start
(`link/esp32p4_clock.adb` from `ESP32P4_CPU_Clock.CPU_MHz`) and the
check followed it (`checked on the chip within 5 %` at 400 MHz); the RTC
watchdog counts the slow clock (`ESP32P4_Watchdog_Plan.Slow_Hz`);
`ESP32P4_Supply_Chip`'s wait counts `mcycle` at 400 cycles a
microsecond and runs on the crystal, before the clock; `ESP32P4_Delay`
waits on the system timer, its `Core_Hz` the measured rate; the echo
program's time divides by `CPU_MHz`; the I2C master's source is the
crystal (`i2c/esp32p4_i2c.adb`, I2C0_CLK_SRC_SEL 0), its constraint 2
(`Holds_With_APB`) only easier with a faster APB clock (the scan at 400:
`0x18 0x45 0x5d`); the EMAC's MDC is the APB clock / 42 (MIICSRCLK 0,
which the manual names for 80 MHz only: 2.4 MHz at 100, within the 2.5
MHz; the PHY found at 400); the DSI's PLL reference is the crystal, its
configuration clock PLL_F20M and the DPI clock PLL_F240M divided
(`dsi/esp32p4_dsi.adb`), the bridge's and the VDMA's bus clocks the
system clock; the PSRAM's bus comes from the MPLL (400 MHz,
`ESP32P4_PSRAM_Tuning.MPLL_MHz`), not the CPLL; the polls bounded by a
count (`Max_Polls` of the I2C, the DSI and the EMAC, the clock's own)
end 1.25 times sooner at 400 MHz. **Tried on the chip, 2026-12-20, with
the switch** (three cold starts each): `start: supply SWITCHED; clock:
ON_PLL, cpll cpu 400 mem 200 sys 200 apb 100 MHz, cpll reg8 0xc5`;
`dmi` the golden's digest, `render 2234987 instructions, 6922062
cycles` (6262453 at 320); `dsi` `commands sent 203`, the panel's
identity `98 81 5c`; `picture` the digest twice, the dial's cycle `27
ms of the clock` (31 at 320); `i2c` the scan; `first` its lines. **The
box (`link`) at 400 MHz is reset once by the RTC watchdog at every cold
start**: `1026 ms ... link: watchdog 1000 ms, config 0x88012214 stage 1
119000 of the slow clock`, `1066 ms rst:0x10 (CHIP_LP_WDT_RESET)`, then
the program again, switched again (`READY`, the reset restores the
ROM's supply) and on (B11770). The cause was the watchdog's re-arm, whose
feed the chip dropped, not the rate ("The watchdog" below, fixed on
2026-12-20: the box at 400 MHz three cold starts without a reset).
**The default is 400 / 200 / 200 / 100 MHz since 2026-12-20**
(`Target_CPU_MHz` 400, `Box_Max_Mem_MHz` 200; the user's decision; it
waited for the dsi program's code in flash, whose board build overflowed
its loader region by 560 B at these rates, and that program then started
three times of three: `start: supply SWITCHED; brown-out ARMED ...;
clock: ON_PLL, cpll cpu 400 mem 200 sys 200 apb 100 MHz`, `dsi: commands
sent 203, bytes 415, OK`, the identity `98 81 5c`, `in 1000 ms 43 frames
read, 0 stood ( 0 in a row), 43 vsyncs, 0 underruns`; B11680). A start
whose supply is not switched keeps 320 / 80. The rates themselves, built
as that default, on the chip with the switch, each program three cold
starts with its own image flashed, the lines of 320 MHz: `first`; `dmi` `render 2234987 instructions, 6987031 cycles`,
the golden's digest, `the stack's guard intact`; `picture` the digest
twice, `bus asked 200 MHz, taken 200 MHz`, every uncached row `0 B in 0
rows differ`, `26 ms of the clock`; `link` `checked on the chip within
5 %`, the lost-link digest 46ca668b..., `frames read 400 stood 0 longest
0 vsyncs 401 underruns 0`; `i2c` the scan `0x18 0x45 0x5d` and the
panel's start; the psram `box` `369098752 B read, 0 B differ` at a bus
of 200 MHz. **The box's ten minutes** (`board.sh -t 590 --times`): one
`rst:` line, 58 stream lines, the last `580385 ms ... stream at 580025
ms, frames read 25041 stood 0 longest 0 vsyncs 25042 underruns 0`, the
vertical syncs at most one ahead of the frames read, no clock fault;
the host's stamp minus the chip's milliseconds 364 ms at the first
stream line and 359 to 364 over the 570 s after it (60 000 ms of the
chip from 10 025 to 70 025 are 60 000 ms of the host): the system
timer keeps the host's second. The control: the supply probe's
`core400` (400 / 200 without the switch) still does not start (below,
"The supply").
`ports/esp32p4/build.sh clock` builds the probe `first/clock_main.adb`.

| Fact | Source |
|---|---|
| ROOT_CLK from the crystal (0), the CPLL (1) or RC_FAST (2) by LP_CLKRST_HP_ROOT_CLK_SRC_SEL; CPU_CLK, MEM_CLK, SYS_CLK, APB_CLK divided in turn, at most 400, 200, 200, 100 MHz; a divisor's update by SOC_CLK_DIV_UPDATE | [TRM] 12.2.4.1 pp. 1079-1080, Table 12.2-1, Registers 12.2-12.4, 12.68 |
| The system timer: the crystal over 2.5, 16 MHz | [TRM] 17.4 |
| The analog I2C master (0x5012_4000): slave 7:0, register 15:8, data 23:16, write 24, busy 25; ANA_CONF2 bit 11 the CPU PLL on I2C0 | [TRM] ch. 49 |
| The CPLL: analog slave 0x67, registers 2 (ref. divider, DCHGP), 3 (OC_DIV_7_0), 6 (DCUR, DHREF, DLREF), 8 (bit 7 lock); from revision 1 on 40 MHz x OC_DIV_7_0 / (ref + 1); the steps: power (PMU_IMM_HP_CK_POWER), calibration started, three registers, its end (ANA_PLL_CTRL0 bit 2), stop (bit 3), dividers upward, then the root | [IDF] `soc/regi2c_cpll.h`, `hal/clk_tree_ll.h`, `hal/regi2c_ctrl_ll.h`, `port/esp32p4/rtc_clk.c`, `esp_rom_regi2c_esp32p4.c` (release/v5.4) |
| Before its switch ESP-IDF moves the HP system from the HP system regulator to the external DCDC (`rtc_clk_init.c`); our programs do not unless built with the supply probe's variants (see "The supply", B11380) | [IDF], [TRM] 16 |

**On the board, 2026-12-18** (`board.sh --times`, the host's milliseconds
first): the ROM leaves ROOT_CLK on the crystal (`lp hp clk ctrl
0x1ffffffc`), the divisors 1 2 1 2 (`root clk ctrl0 0x00000000`, `ctrl1
0x00000001`, `ctrl2 0x00010000`), the flash's clock on the crystal (`peri
clk ctrl00 0x0000c00c`), UART0's divisor 0x0030015B, and **the CPLL
configured and locked at 320 MHz** (`cpll reg 3 0x00000008`, `cpll reg 8
0x000000c8`, `reg 2 0x50`, `reg 6 0x63`). Item by item:
- on the crystal, the system timer taken as known (the crystal's 40 MHz
  is what the UART's divisor 347 + 3/16 at 115 200 bit/s needs, and the PC
  reads it): `1100 ms clock: before second 1: systimer 16000064 ticks,
  mcycle 40000160 cycles, 40000 cycles per ms` ... `5100 ms ... second 5:
  systimer 80000029 ticks, mcycle 200000072 cycles`: 40 MHz, and the
  host's lines a second apart (1100, 2101, 3102, 4100, 5100 ms);
- the switch at 360 and at 400 MHz hangs the chip (UART0 marks before
  every register write: the last mark before the root's switch); at 320
  MHz with MEM_CLK 160 MHz a program in L2MEM hung in three runs of four,
  with MEM_CLK 80 MHz it ran every time: **320 MHz, memory, system and
  APB at 80 MHz** (`ESP32P4_Clock_Plan.Target_CPU_MHz`,
  `Box_Max_Mem_MHz`), `clock: ON_PLL, cpll cpu 320 mem 80 sys 80 apb 80
  MHz, cpll reg8 0xc8`; after it `6185 ms clock: after second 1: systimer
  16000005 ticks, mcycle 320000088 cycles`; over a minute, every ten
  seconds, 320 000 000 cycles a second within 12 (0.04 ppm): both counters
  come from the one crystal;
- the box's clock (`ESP32P4_Clock`, 320 001 cycles a ms measured over its
  first 20 ms): `11206 ms clock: the box's 1000 ms`, `12206 ms ... 2000
  ms`, `13205 ms ... 3000 ms`, `14206 ms ... 4000 ms`, `15206 ms ... 5000
  ms`, fault none: 1000 ms of the box are 1000 ms of the host;
- the DMI's `planning_fs` from flash: `frame sha256 1e2b7b3d...221d3d`
  (the golden), Render 2 234 987 instructions in **6 198 153 cycles, 19.4
  ms at 320 MHz** (3 511 190 cycles, 88 ms on the crystal): the host saw
  the clock's line at 47 ms and the Render's at 71 ms. The flash's clock
  stays the crystal's, so the code from flash costs more cycles than
  before (6.2 M against 3.5 M) and less time; UART0 and the system timer
  keep their source and their rates.

**Under the emulator**: the CPLL's analog registers read 0 and the switch
stops at the lock (`clock: NO_LOCK, crystal kept, cpu 40 mem 40 sys 40 apb
40 MHz`): the crystal kept, as on a chip whose PLL fails. Its system timer
advances with the instructions (2.5 cycles a tick, 40 000 a ms), so the
cross-check there judges only a standing timer
(`clock/emulator/esp32p4_clock_host.ads`, the default of `build.sh` and
`run.sh`); the board's twin (`clock/board`, `ESP32P4_HOST=board
ports/esp32p4/build.sh link`) also judges slow and fast beyond 5 % over
each second (`ESP32P4_Clock_Check.Board_Tolerance_Percent`, the user's
to confirm). A fault latches, the box's count goes on by the cycles, and
the box calls `DMI_Core.Enter_Failure` with a line on UART0;
`ESP32P4_HOST=fault ports/esp32p4/run.sh link` (the rate taken at half)
shows it: `box: clock fault: slow, systimer 14488724 ticks, mcycle
36221810 cycles at 20000 a ms`, then every digest the golden
`dmi_failure` (d8ad9708...) and the run red, as it must be.

**The check's gaps closed** (B11504, 2026-12-18): (a) the rate measured
at `Start` is judged against the rate set (`ESP32P4_CPU_Clock.CPU_MHz`:
320 000 cycles a ms on the PLL, 40 000 on the crystal) within the 5 %
(`ESP32P4_Clock_Check.Judge_Rate`), so a timer wrong from the power-up
is a fault; on the chip with `ESP32P4_HOST=fault` (the rate taken at
half): `644 ms box: clock fault: fast, systimer 320001 ticks, mcycle
6395540 cycles at 320000 a ms, the host emulator, the test of a fault,
judged as the chip within 5 %`; (b) `Start`'s wait is bounded by a count
of turns and both counters standing restart the chip, and a stop of
both later is the watchdog's (the box's loop no longer cycles); (c)
**where the program runs is read, not only built**: CACHE_L2_CACHE_
CACHESIZE_CONF_REG (0x3FF1_0278) reads 0x0004_447F under the emulator
(no cache register modelled) and 0x200 on the chip, so the board's check
(the start's rate and every window at 5 %) is taken wherever the chip is
found, whatever `ESP32P4_HOST`: the emulator's build of `link` flashed
on the chip prints `ready, ..., the network emulator, the clock systimer
checked on the chip within 5 %`, under the emulator `checked on the
emulator within 0 %` as before. The build switch stays for what differs
otherwise (the network's deviations, the PSRAM's commands, the
watchdog's time). The fault's build has its objects apart now
(`obj/esp32p4/link-fault`): sharing `obj/esp32p4/link` with the
emulator's, an emulator's build after it kept the fault's objects (the
hosts' twins share a time stamp).

**After a restart, on the board, 2026-12-18** (B11460; the psram
program's variant `rom`, `ESP32P4_TEST=rom ESP32P4_HOST=board
ports/esp32p4/build.sh psram`, which restarts by `ESP32P4_Board.Restart`
after its measurement, again and again: `board.sh -t 8 --times`): the
root clock stays on the CPLL over the software reset (`rst:0x3
(SW_SYS_RESET)`), so `ESP32P4_CPU_Clock.Start` takes the path
`ALREADY_ON_PLL` and reads, since this date, the CPLL's register 8 there
too (before, that path read register 3 only and the line printed the
initial 0 of the lock's copy: the 0x00 after a restart was never read
from the PLL). Every boot of fifteen, the power-on's and fourteen
restarts (twelve at 319 999 cycles a ms, three at 320 000):
`529 ms rom: clock: ON_PLL, cpll cpu 320 mem 80 sys 80 apb 80 MHz, cpll
reg8 0xc8`, `529 ms rom: rate 319999 cycles a ms of the system timer`,
then `1031 ms rom: clock: ALREADY_ON_PLL, cpll cpu 320 mem 80 sys 80 apb
80 MHz, cpll reg8 0xc8` and `rate 320000`, `1533 ms ... 0xc8 ... rate
319999`, and so on to `5049 ms`: **the PLL locked (bit 7 of register 8,
OR_LOCK in [IDF] `soc/regi2c_cpll.h`) and the core at 320 MHz after
every restart**, the analog I2C master readable on that path, which
switches no clock on (whether LPPERI_CLK_EN's bit 26 is kept over the
HP core's reset or on by default after it was not separated). Under the
emulator the line is unchanged
(`NO_LOCK`: the CPLL is not modelled).

## The supply (ports/esp32p4/supply)

`ESP32P4_Supply_Read` prints the supply's registers, `ESP32P4_Supply`
(`supply/plan`, tested on the host by `obj/esp32p4_supply_test`) is the
plan of the switch to the DCDC, `ESP32P4_Supply_Chip` writes it, and
**`ESP32P4_Start` is the start of every board program** (the user's
decision of 2026-12-20, B11643): the boot's watchdogs stopped, the box's
RTC watchdog armed where the program asks, `ESP32P4_Supply_Chip.Switch`,
its outcome kept, the cores on the CPLL; `ESP32P4_Start.Put_Report` is
the line `start: supply SWITCHED; clock: ON_PLL, ...`. A switch that
reports neither `SWITCHED` nor `ALREADY_SWITCHED` writes nothing more
and the clocks are then at most `ESP32P4_Clock_Plan.Unswitched_Max_CPU_MHz`
and `Unswitched_Max_Mem_MHz` (320 / 80 MHz: `Start_CPU_MHz`,
`Start_Mem_MHz`, tested by `obj/esp32p4_clock_test`), never the higher
rates on the ROM's supply. `Start_Unswitched` is a test's control only
(the dsi and link variants with rates of their own and no switch:
`mem107`). The supply probe itself (`ports/esp32p4/build.sh supply`)
keeps its own order (the registers read before the switch) and its
variants: `mem107`, `mem160`, `switch160`, `core400`, `switch400`, each
restarting itself by the RTC watchdog for many starts in one read of the
board; it also prints LP_ANA's `FIB_ENABLE` (0x5011_301C), read only.

**The brown-out's reset armed** (B11641; the user's approval of
2026-12-20 of these two writes of LP_ANA and no others):
`ESP32P4_Brownout` (`supply/plan`, tested by `obj/esp32p4_supply_test`)
judges the two words read, `ESP32P4_Brownout_Chip` writes its steps,
each register read back before and after, called by `ESP32P4_Start.Start`
after the switch: bit 1 of `fib_enable` (0x5011_301C) cleared,
0xFFFFFFFF to 0xFFFFFFFD, then bit 31 of `bod_mode1_cntl` (0x5011_3004),
`bod_mode1_reset_ena`, 0x00000000 to 0x80000000 ([IDF] v5.5.4
`hal/brownout_ll.h`, `brownout_ll_ana_reset_enable`;
`soc/lp_analog_peri_struct.h`); the threshold is not written. Words that
are neither the ROM's nor the armed ones (or the second armed without
the first) are refused, nothing written; armed already is left. On the
chip (2026-12-20, the box): a cold start (`rst:0x1`) `start: supply
SWITCHED; brown-out ARMED (read fib 0xffffffff mode1 0x00000000)`; after
the RTC watchdog's reset (`rst:0x10`, twice) the same: that reset
restores both words; after our software restart (`rst:0x3`, the variant
`illegal`) `brown-out ALREADY_ARMED (read fib 0xfffffffd mode1
0x80000000)`: it keeps them. No `rst:0xf` (the brown-out's) in these
runs. **What this bench cannot show: the reset itself** (nobody lowers
the supply): the arming is read back, not exercised. Under the emulator
the words read 0: `brown-out REFUSED, nothing written`.

**Under the emulator** the same code: the emulator reads the PMU's and
the eFuse's words as 0, `ESP32P4_Supply.Judge` finds them `UNEXPECTED`,
nothing is written and the line is `start: supply REFUSED, the ROM's
kept (at most its rates); clock: NO_LOCK, crystal kept, cpu 40 ...`
(2026-12-20, `run.sh`, its nine modes green): no constant of the
emulator's is needed. **On the chip, 2026-12-20** (`board.sh --times`,
three cold starts of each of `first`, `dmi`, `dsi`, `picture`, `link`
and the psram program's `box`): every start `READY`, the nine steps,
`320 ms ... start: supply SWITCHED; clock: ON_PLL, cpll cpu 320 mem 80
sys 80 apb 80 MHz` (the switch takes about 224 ms of the start, its 20
ms wait counted at 400 MHz on the 40 MHz crystal); the link's software
restart (variant `illegal`): `3216 ms rst:0x3 (SW_SYS_RESET)`, `supply:
switch: read reg0 0xb6637180 bias 0x02ec0000 dcdc switch 0x00000000 dcm
0x00100000 ...: ALREADY_SWITCHED`, `start: supply ALREADY_SWITCHED;
clock: ALREADY_ON_PLL`. LP_ANA (the probe, 2026-12-20, read only):
`FIB_ENABLE @0x5011301c = 0xffffffff`, `BOD_MODE1_CNTL @0x50113004 =
0x00000000`, `BOD_MODE0_CNTL @0x50113000 = 0x0ffc0100`.

| Fact | Source |
|---|---|
| "The HP (high-performance) system regulator ... is only suitable for power-up and sleep modes"; "By default, the chip is powered by the HP system regulator when powered up. After power-up is complete, it is recommended to switch to the DCDC power supply for better efficiency and load capacity." | [TRM] 16.4.1.1 pp. 1423-1424 |
| PMU_HP_ACTIVE_BIAS_REG (0x5011_5018): DCM_VSET [22:18] "regulates the DCDC voltage", DCM_MODE [24:23] (1 enable); PMU_HP_ACTIVE_HP_REGULATOR0_REG (0x5011_5028): DBIAS [31:27] "the higher the value, the higher the voltage", XPD [18], DBIAS_SEL [14], HP_DBIAS_VOL [13:9] (RO); no voltage per code | [TRM] Registers 16.5, 16.9 pp. 1448, 1452 |
| The PMU is in the LP always-on domain; a core reset ("except for LP AON") keeps it, a chip reset resets it | [TRM] 16.4.1.2, 12.1.3 p. 1075 |
| The brown-out detector watches VDD_ANA and VDD_BAT (2.4 V by default), not VDD_HP; the power supply detector (glitches of the HP regulator) is off unless EFUSE_PVT_GLITCH_EN is burnt | [TRM] 26.1, 27.3 |
| VDD_HP 0.99 / 1.1 / 1.3 V recommended, 1.3 V absolute maximum | [DS] Tables 5-1, 5-2 |
| The kit's VDD_HP: U7 MP1605GTF-Z buck from ESP_3V3, L2 1 uH, feedback R32 / R35 499K each with the chip's FB_DCDC on the node, enable EN_DCDC from the chip, the net ESP_VDD_HP labelled 1.2V (without the chip's feedback) | [S] (the sheet's text, 2026-12-18) |
| ESP-IDF's sequence for a chip above revision 3.01 (`rtc_clk_init.c`, master and v5.5.4, the factory bootloader's): HP regulator DBIAS from the eFuse (`get_act_hp_dbias`: ACTIVE_HP_DBIAS + 16, at most 31), DCDC_FB_RES_FORCE_PD set, `pmu_ll_set_dcdc_en` (DONE_FORCE 0, DCDC_ON_REQ 1), the DCDC switch's forces cleared, DCM_VSET 27 (`HP_CALI_ACTIVE_DCM_VSET_DEFAULT`, "about 1.25v"), 1000 us, LP_FIB_SEL 0xEF, FB_RES_FORCE_PD cleared, 10 us, the regulator's XPD 0; then `pmu_init`: xpd_bias 1, dcm_mode 1 (v5.5.1: DBIAS_SEL set, no FB_RES nor LP_FIB_SEL) | [IDF] `rtc_clk_init.c`, `pmu_param.c`, `pmu_param.h`, `pmu_init.c`, `pmu_ll.h` |

**On the chip, 2026-12-19** (the supply probe, `board.sh --times`): the
eFuse (read data registers only) `RD_MAC_SYS_2 0x55054a32` (wafer 3.2,
block 1.2), `RD_MAC_SYS_4 0xf0460d14` (`active_hp_dbias 6
active_lp_dbias 4`); as the ROM leaves it and after our switch to the
CPLL alike: `bias: dcm_vset 20 dcm_mode 0 xpd_bias 0`, `hp regulator0:
dbias 24 xpd 1 dbias_sel 1 hp_dbias_vol 24`, `dcdc: ... force_pu 1
force_pd 0`, `DCM_CTRL 0x00010000`, `LP_ANA_BOD_MODE1_CNTL 0x00000000`:
the HP system on the HP system regulator, the DCDC never requested, the
brown-out's mode-1 reset (which ESP-IDF's bootloader arms) not armed.
The switch, approved by the user (2026-12-19, "go ahead with the
proposed settings"), as a test variant: `step 1 @0x50115028 read
0xc6677180 wrote 0xb6677180`, `step 3 @0x50115204 ... now 0x00200800`,
`step 6 @0x50110008 read 0x1ffbc7f8 wrote 0x1dfbc7f8`, `step 7 ... read
0x00100800 wrote 0x00100000`, `step 8 @0x50115028 read 0xb6677180
wrote 0xb6637180`, `step 9 ... wrote 0x02ec0000`, `SWITCHED`, the chip
running on. DCM_CTRL's read-only DCM_CUR_ST [23:16] read 0x01, then 0x20
after the request, 0x10 after the wait: the manual names no state, so
nothing is judged on it. DCM_CTRL is written from the value just read,
only the plan's bits changed. An RTC watchdog's reset (`rst:0x10`)
restores the ROM's supply (every such start read READY again); a
software restart (`rst:0x3`) keeps it.

**The symptoms, side by side** (each start a fresh switch of the root):
the memory clock at 160 MHz (core 320) without the switch 0 of 17 starts
(each a trap, `esp32p4: restart`), with it 14 of 14 (`clock: ON_PLL,
cpll cpu 320 mem 160 sys 160 apb 80 MHz`); the core at 400 MHz with
ESP-IDF's 200 / 200 / 100 MHz without the switch 0 of 18 (restarts,
`rst:0x7`, `rst:0x10`), with it 11 of 11 (`clock: ON_PLL, cpll cpu 400
mem 200 sys 200 apb 100 MHz, cpll reg8 0xc5`); the memory clock at
320 / 3 (106.7 MHz) without the switch 19 of 19. **The supply as the ROM
leaves it is the cause of the two clock symptoms of B11380.** Not
written and named: the analog I2C writes of `rtc_clk_init` (I2C_DIG_REG,
I2C_BIAS) and `pmu_init`'s DREG_1P1, the brown-out's arming.

## The panel's picture and touch (ports/esp32p4/panel)

`ESP32P4_Panel` draws the DMI's frame (640 x 480, a byte a pixel, the
index of `General_Parameters.Color`) on the 720 x 1280 panel a line at a
time (`Panel_Line`: one line of 2160 B, no second frame beside the
panel's own), turned a quarter either way, 1:1 in a black border
(480 x 640 at column 120, line 320) or enlarged by 3:2 (720 x 960 from
line 160). **The default is 3:2** (`Default_Placement`, and a
`Placement_T` left to its defaults), by the user's word of 2026-12-13
(B10687); 1:1 is kept, selected by `Scale => One_To_One`. The colour
format is RGB888, blue first in memory (the bridge's order, [TRM] Table 44.4-1, and the emulator's): DMI 5.2.1.3.1 asks
the 24-bit values of Table 4 and RGB565 would change them; the DSI host
takes RGB888 (`ports/esp32p4/dsi`). The enlarging samples at the panel pixels' centres: a DMI pixel
becomes 1 or 2 panel pixels across by its parity, so a one-pixel line is
1 or 2 pixels thick and the fonts' strokes are uneven alike.
**By area instead** (`Filter => By_Area`, B11913; the default stays
`Nearest`, the choice the user's): each panel pixel is the mean of the
DMI pixels it covers, blue, green and red apart after the palette, (S + 2) / 4
truncated with S the sum of its four quarters (a half goes up; four equal
values stay exact, so within one colour Table 4's values hold), and a
one-pixel line weighs one and a half panel pixels wherever it lies.
The mean is of the 24-bit code values, not of light. `Refresh` then
redraws the 3 x 3 panel pixels of the 2 x 2 DMI pixels a change lies in
and tells those rows. Under the emulator (2026-12-23, `run.sh picture`
and `ESP32P4_TEST=area run.sh picture`, whose frame at the co-simulated
panel equals the host's by area), nearest and by area: the dial's refresh
of 1186 DMI pixels 800 154 and 681 437 instructions (by area a block
is drawn once), the whole frame's draw 23 838 264 and 39 511 224; on
the chip not measured (more bytes are written to the PSRAM).
`test/tools/panel_stills.py` writes both as still pictures of nine
goldens, or of those named, into `obj/panel-stills/` (`index.html`).
On the scale: 5.2.1.2.2
("this 640 x 480 ratio shall form the basis for all object proportions
independently of the resolution and of the size") holds for both scales;
5.2.1.1.1's 180 x 135 mm is not reached by either (the panel's pixel is
0.121 mm: 1:1 is 58 x 78 mm, 3:2 87 x 116 mm). `To_DMI` is the same
mapping backwards: a point of the touch IC, taken in the panel's pixels,
to a DMI pixel or "outside". `GT9271_Report.Parse` reads the touch IC's
report (the layout of the Linux driver; the data sheet not read).
`obj/esp32p4_panel_test` (in `test/check.sh`) checks every panel pixel and
every DMI pixel's centre for both turns and scales, and by area the flat
colours, a line's weight and the refresh of random changes; with
`--pictures FRAME DIR` it writes the frame as the panel shows it.

## The I2C bus, the panel's power and the touch (ports/esp32p4/i2c)

**With the panel attached, on the board, 2026-12-18** (the display takes
its 5 V through its own power cable, [D]: with the ribbon alone nothing
of it answers on the bus): the scan `0x18 0x45 0x5d`; the panel's
controller at 0x45 reads id 0x01, size 0x46, version 0x01; the start
sequence written and read back; the touch IC at 0x5D, product id
"9271", firmware 0x1070, its configuration 720 x 1280 with 10 points;
the backlight's register written and read back; a finger's report
through `GT9271_Report.Parse` and `ESP32P4_Panel.To_DMI` (panel 403,
391 to DMI 154, 210). The display's program then read the controller's
identity back over the DSI link, `98 81 5c` (the ILI9881C): the link
works in both directions.
On the glass (the user's eyes, the same evening): with our test picture
the panel is blue but for a strip a few lines wide at one short edge
that flickers; with the DSI host's own pattern generator in place of
our frame (VID_MODE_CFG bit 16, a temporary build) **clean, steady
colour bars**: the panel's start, its 203 commands and the 80 MHz
timings hold for this panel, and what is missing for a picture is the
frame's supply from the PSRAM at the panel's rate (B11481).

A master of our own on the controller I2C0, from [TRM] chapter 48 alone,
polled (`ESP32P4_I2C`), its arithmetic apart and tested on the host
(`ESP32P4_I2C_Plan`, `obj/esp32p4_i2c_test` in `test/check.sh`: the
command registers, the command lists and their limits, the timing over
a sweep of rates, the panel's sequence, the touch's configuration), the
panel's power and backlight (`ESP32P4_Panel_Power`), and the program
`i2c` (`build.sh i2c`, `run.sh i2c`, on the chip by `board.sh`).

- **The controller** ([TRM] 48, Table 9.3-2): I2C0 at 0x500C_4000. Its
  registers' bus clock is I2C0_APB_CLK_EN, bit 12 of
  HP_SYS_CLKRST_SOC_CLK_CTRL2_REG (0x500E_601C, p. 1106, reset value 0):
  switched on before the first access. Its function clock I2C_SCLK
  (HP_SYS_CLKRST_PERI_CLK_CTRL10_REG, 0x40, p. 1123: I2C0_CLK_SRC_SEL [0],
  0 XTAL_CLK; I2C0_CLK_EN [1]; DIV_NUM [9:2], NUMERATOR [17:10],
  DENOMINATOR [25:18]; the divisor DIV_NUM + 1 + A / B, 48.4.1) is **the
  40 MHz crystal divided by 4: 10 MHz, never the core's clock**, so the
  core's PLL (B11350) does not move the bus's rate. The command registers
  of Figure 48.4-2 (p. 2987: byte_num [7:0], ack_check_en [8], ack_exp
  [9], ack_value [10], op_code [13:11], CMD_DONE [31]), the op codes of
  48.4.9 (WRITE 1, STOP 2, READ 3, END 4, RSTART 6), the 32-byte TX and
  RX RAMs through I2C_DATA_REG (48.4.10), the read of 48.6.5 (ACK each
  byte but the last). One transaction a call: a write of 0 to 31 bytes
  (0: the address alone, the scan's probe), a read of 1 to 32, a write
  of 1 to 30 then a read of 1 to 32 after a repeated start. The results:
  no acknowledge (NACK_INT), a time-out (TIME_OUT_INT, SCL unchanged for
  2^15 - 1 cycles of I2C_SCLK, 3.3 ms; the state machines' SCL_ST_TO and
  SCL_MAIN_ST_TO), arbitration lost, a bus busy before the start and
  after nine SCL pulses (48.4.4), no outcome within 2 000 000 polls, a
  short read: each a result, never a hang.
- **The pads** ([TRM] 11): SDA GPIO7 and SCL GPIO8 through the GPIO
  matrix (signals 68 i2c0_scl and 69 i2c0_sda, Table 11.12-1 p. 992),
  open drain (GPIO_PINn_REG PAD_DRIVER), the controller's outputs direct
  (SDA_FORCE_OUT, SCL_FORCE_OUT: 48.4.6's first way), the chip's pull-up
  on; the kit's pull-ups R49 and R50, 2.2 kOhm to ESP_3V3 ([S]: the
  sheet's text places them next to ESP_I2C_SCL and ESP_I2C_SDA; the
  drawing not read by eye).
- **The timing** (48.4.7, p. 2985): 100 I2C_SCLK cycles a bus period,
  tLOW 50, a rise allowed of 11 (WAIT_HIGH_PERIOD 10), the filters at 7,
  the start, restart and stop times 50 (5 us), the data's hold 13 and its
  sample 26 cycles after the rise; the six constraints of p. 2986 hold
  (the second for an APB clock of 10 MHz or more). **Decision, from the
  chip:** the high period is the rest of the period with no rise counted
  (HIGH_PERIOD 41). With the manual's equation taken whole (the rise
  counted, HIGH_PERIOD 31) a write of one byte and a read of 32 (315 bit
  times) took 2989 us on the chip: 105 kbit/s, above the standard mode's
  100 kHz, for the controller ends its wait when it sees SCL high; with
  41 it took 3304 us, 95 kbit/s with the starts, the stop and the
  program's own time in it. The rate is between 100 kHz (an instant
  rise) and 90.9 kHz (the whole wait).
- **The waits** of the program (`ESP32P4_Delay`) are on the box's
  clock (`ESP32P4_Clock`, the system timer), and `Core_Hz` is the core's
  rate that clock measured; the program starts the core's PLL first
  (B11421, e8/esp32p4-display). On the board, 2026-12-18, at 320 MHz:
  `162 ms i2c: a wait of 100 ms took 31992930 cycles`, `262 ms ...
  31994429`, `363 ms ... 31994968`, `463 ms ... 31994772` (the PC's
  milliseconds first), and the bus's measure `1047528 cycles = 3273 us
  at the core's 320 MHz: about 96 kbit/s`.

**Under the emulator** (`run.sh i2c`, 3 s): its register files on I2C0
(`--i2c-dev`, [EE]: they acknowledge, keep what is written and read it
back, stepping the register's number) at 0x18 (the codec's identifier),
0x45 (every register 0) and 0x5D (16-bit register numbers: "9271", a
configuration of 720 x 1280 and ten points, one report ready), and its
own EEPROM at 0x50. The lines compared: the start, the scan `0x18 0x45
0x50 0x5d (4 answered)`, the codec's identity and its register 0x17
written and read back, the panel's start sequence read back `tp 0x03
lcd 0x13`, the touch's product and configuration, the backlight at 10 %
and off read back, the report `id 0 x 360 y 640 size 32 -> DMI (320,
239)`. The run ends at that report: the ten seconds of polling are
400 million instructions there.

**On the board, 2026-12-18** (`board.sh -t 25 -u "i2c: done" --times
obj/esp32p4/i2c/i2c.bin`): the bus started and the scan answered by
**the codec alone, 0x18: the panel is not attached** (no 0x45, no touch
at 0x5D or 0x14), 112 addresses in about 40 ms; the ES8311's chip
identifiers 0x83 0x11 and version 0x01 (registers 0xFD, 0xFE, 0xFF:
esp-adf's `components/esp_codec_dev/device/es8311/es8311_reg.h`
ES8311_CHD1_REGFD, CHD2_REGFE, CHVER_REGFF, Apache-2.0), **one register a
transaction** (a read of three from 0xFD gave 0x83 0xff 0xff: the codec
does not step its register's number); its ADC volume register 0x17
(ES8311_ADC_REG17) 0xBF, written 0x5A, read 0x5A, restored 0xBF.

**The panel's microcontroller** at 0x45 (the panel's reset, power and
backlight: J3 has no line for them), read from the maker's drivers as
documentation (the files named in `esp32p4_panel_power.ads`): REG_TP 0x94
and REG_LCD 0x95, the high and the low byte of sixteen output lines
written in that order at every change (line 0 the panel's AVDD, 1 its
reset, 2 the backlight's enable, 4 its IOVCC, 8 VCC, 9 VCC and the
touch's reset), REG_PWM 0x96 the backlight 0 to 255, REG_SIZE 0x97,
REG_ID 0x98, REG_VERSION 0x99 (the Raspberry Pi kernel's
`waveshare-panel-regulator.c`, `vc4-kms-dsi-waveshare-panel-v2-overlay.dts`,
rpi-6.12.y, GPL-2.0); a register is read as a write of its number, 5 to
10 ms, then a read of one byte, two transactions; the maker's ESP32 BSP
for the ESP32-P4-NANO with this panel writes 0x96 alone (255 x percent /
100). **The start sequence before the DSI's commands**
(`Start_Sequence`): lines 0x0300 (VCC and the touch out of reset), 20 ms;
0x0310 (IOVCC), 20 ms; 0x0311 (AVDD), 20 ms; 0x0311 (the reset low),
60 ms; 0x0313 (the reset released), 60 ms (the regulator's probe, then
`panel-waveshare-dsi-v2.c`'s prepare); the backlight on is 0x0317 and
0x96 at its level, off 0x96 at 0 and 0x0313. Not seen on the board (the
panel not attached): the microcontroller's answers, the light, the touch.

**The touch IC** GT9271 (the registers of [L]): its product identifier
at 0x8140 (four characters, "9271", then the firmware's version), its
configuration at 0x8047 (`GT9271_Report.Parse_Config`: the version, the x
and y resolution, the most points, the module switch), its report at
0x814E (`GT9271_Report.Parse`), read in parts of four points at most a
transaction (the RX RAM's 32 bytes) and cleared by writing 0; the
address 0x5D by the Raspberry Pi's overlay (0x14 by the INT level at
its reset, [L]), the program trying 0x5D first. Polled every 17 ms for
ten seconds, each report printed with `ESP32P4_Panel.To_DMI` (the
default 3:2 placement, the touch's coordinates taken as the panel's
pixels: whether the IC's axes are the panel's is the board's to show).

## The Ethernet (ports/esp32p4/eth)

A driver of our own, from [TRM] alone (no file of ESP-IDF read for it,
nothing carried over): `ESP32P4_EMAC_Ring` is the logic (the descriptors'
words of 57.4.3, chained and of 32 bytes, eight receive and four transmit
descriptors of 1536 B, a frame's length checked before any index, DES0
written last), pure and tested on the host by `obj/esp32p4_emac_ring_test`
(in `test/check.sh`); `ESP32P4_EMAC` the registers, each named with its
section; `esp32p4_echo_main.adb` (`build.sh echo`, `run.sh echo`) brings
them up with `Net_Box` of `ports/net` and echoes UDP. Polled, no interrupt.
The rings and buffers (18.8 kB) are variables in L2MEM at 0x4FF4_0000
(`eth/memory.ld`), the code (19.6 kB) loaded by the ROM at 0x4FFA_A000.

| Step | What the driver does | Source | Under the emulator | Only the board |
|---|---|---|---|---|
| EMAC bus clock | HP_SYS_CLKRST_SOC_CLK_CTRL1_REG (0x500E_6018) EMAC_SYS_CLK_EN [13] | [TRM] Register 12.7 p. 1101 | written, not checked (no model needs it) | that the MAC answers after it |
| RMII | HP_SYSTEM_GMAC_CTRL0_REG (0x500E_514C) SYS_PHY_INTF_SEL [4:2] = 4 | Register 22.67, 57.5.1 | written | the interface |
| RMII clocks | PERI_CLK_CTRL00 (0x500E_6030): PAD_EMAC_REF_CLK_EN [24] = 0 (the clock comes in), RMII_CLK_SRC_SEL [26:25] = 0, RMII_CLK_EN [27], RX_CLK_SRC_SEL [28] = 0, RX_CLK_EN [29]; PERI_CLK_CTRL01 (0x500E_6034): RX_CLK_DIV_NUM [7:0], TX_CLK_SRC_SEL [8] = 0, TX_CLK_EN [9], TX_CLK_DIV_NUM [17:10] (1 for 100 Mbit/s, 19 for 10: the divisor as DIV_NUM + 1, from memory); LP_CLKRST_HP_CLK_CTRL_REG (0x5011_1040) HP_PAD_EMAC_TXRX_CLK_EN [15] | Registers 12.13, 12.14 p. 1115-1117, 12.68 p. 1195 (bit positions read from the drawings) | written | **the reference clock's source**: the PHY's 50 MHz into GPIO50 by the schematic, the PLL_F50M left as the ROM leaves it (its enable not written); the divisors' formula |
| Pins | IO MUX function 3 (GMAC) on GPIO28 RXDV, 29 RXD0, 30 RXD1, 34 TXD0, 35 TXD1, 49 TXEN, 50 RMII_CLK (IO_MUX_GPIOn_REG, 0x500E_1004 + 4 n: MCU_SEL [14:12], FUN_IE [9]); MDC GPIO31 by the matrix's output signal 108, MDIO GPIO52 by output 109 (its enable the peripheral's) and input 107 | Table 11.14-1, Registers 11.29, 11.30, 11.43, the signal table of 11 | written | the pads; **GPIO35 is TXD1 and the BOOT strap**: the PHY must not hold it low at a reset; **the PHY's reset**: GPIO51 by the schematic, R92 and R96 not fitted (no line: the PHY leaves its reset by its own power-on) |
| MDIO | EMACMIIADDR_REG: MIIDEV [15:11], MIIREG [10:6], MIICSRCLK 0 (an 80 MHz APB / 42; at 40 MHz slower still), MIIBUSY polled with a bound | 57.4.4.3, Register 57.18 | the IP101's identifier 0x0243 0x0C54 at address 1, the link up at 100 full | the address 1 by the straps, the line |
| Start | DMABUSMODE SW_RST, then ALT_DESC_SIZE and a burst of 8; the rings' bases; EMACADDR0 (byte 0 in the low register's bits 7:0, from memory); EMACFF 0 (unicast and broadcast); EMACCONFIG 10/100, speed and duplex from the partner's abilities, **the FCS not stripped**; DMAOPERATION_MODE ST, SR; EMACTX, EMACRX | 57.5.2 to 57.5.4, Registers 57.1, 57.7, 57.16, 57.17, 57.29, 57.30 | the frames to our MAC received, the answer to our ARP request among them; whether the model filters by EMACADDR0 is not shown, so the byte order is not either | the station address's byte order (a frame to another MAC must not come); store and forward is not a field of DMAOPERATION_MODE in [TRM] (bits 21, 25 not described): the threshold modes are used |
| Frames | transmit: TDES0 OWN, FS, LS, TCH, the poll demand; receive: RDES0 polled, FL less the FCS, the descriptor given back, the poll demand | 57.4.3 | **FL includes the FCS whatever EMACCRC_STRIP says, and frames under 60 B come unpadded**: so the FCS is never stripped (the chip's FL then counts it too) and a short frame is padded to 60 and counted | the FCS and the runts on a real line |
| DMA memory | the descriptors and buffers by their linked (cached) address | [TRM] 9.3: L2MEM cached at 0x4FF0_0000, not at 0x8FF0_0000 | no cache modelled | **the cache**: written back and invalidated around the DMA, or the uncached alias for the CPU's side; a fence before DES0 |

`run.sh echo` (3 to 5 s after the build) starts the emulator with
`--net user,net=10.0.2.0/24,restrict=yes,hostfwd=udp:127.0.0.1:15000-:5000`:
**it opens one UDP port on the host, 127.0.0.1:15000 (the loopback only;
`ESP_ECHO_PORT` to change it), for as long as that emulator runs (stopped
when the datagrams are done, `EMU_TIME_ECHO`, 120 s, at most)**; the host's
side, `tools/udp_echo.py`, sends from 127.0.0.1:5001 and nothing else
(with two addresses more, `udp_echo.py 5000 5001 10.0.2.2 10.0.2.1`, it
asks the board over a cable from a host interface its user set to
10.0.2.1, the part of 1473 bytes left out: not yet tried). The
program sends a first datagram (its ARP request teaches the emulator's
network the chip's MAC), then echoes. **Under the emulator:** one datagram,
a hundred in a row (0.05 s), 1046 B (two link frames of `DMI_Link` at
their largest) and 1472 B (the largest of `ports/net`) echoed equal; 1473 B
(a frame of 1515 B) dropped by the driver and counted. Two deviations of
the emulator's network, handled only in the emulator's builds of the echo
program and the box (`ESP32P4_Net_Host`, "The network's constants" below):
its UDP checksum is 0 (allowed by RFC 768, refused by `Net_Box`: the
program writes it in), and its NAT gives the host's datagrams a source port
of its own (40000: the program takes it from the first datagram refused
for its port). Both are in `ESP32P4_Emu_Net` (used by the echo and the
DMI's box, checked against `Net_Box` by `obj/esp32p4_emac_ring_test`);
`Net_Box` stays strict (the user's decision of 2026-12-14). All the
board's programs link memcpy, memmove and memset of `ports/mem`
(`Mem_C`).

## The DMI's box with its link to the on-board (ports/esp32p4/link)

**On the board, 2026-12-18** (`ESP32P4_HOST=board ports/esp32p4/build.sh
link`, then `board.sh` with `obj/esp32p4/link-board/link.bin` and
`link.xip`; no panel attached, no cable): the box prepares the display
first (`ESP32P4_Display.Prepare`: both supplies, the PSRAM), then
`the panel streams`, the PHY found at address 1 with the link down,
`ready` at 582 ms of the box's clock; with no on-board to hear, at
1594 ms `the link lost` and the frame's SHA-256
46ca668b...9e73e, equal to `test/golden/evc_link_lost.sha256`: the
1000 ms of the DMI's silence are kept on the chip to a cycle's grain.
A datagram over a cable is still untried.

`ESP32P4_DMI_Link` is the DMI's box: `DMI_Core` with its code in flash
(the start and the memory map of `ports/esp32p4/dmi`), the follower's
end of `DMI_Link` (`DMI_Link_End`, the cab A's DMI) and one `Net_Box` on
the EMAC's driver; the rules of the joined bench's DMI box
(`test/src/evc_join_dmi.adb`, a host main: its glue is written again
here, the units under it are the same). The picture program of
`ports/esp32p4/dmi` stays as it is: the render path from flash with no
network, `run.sh dmi`.

| Part | What the box does | Source | Under the emulator | Only the board |
|---|---|---|---|---|
| Datagram in | `ESP32P4_EMAC.Receive`, `Net_Box.Receive`, `Link.Receive_Datagram`; every protocol frame taken to `DMI_Core.Handle_Message`; Missed and Restarted to `Request_Picture` | `common/dmi_link_end.ads`, `dmi/dmi_core.ads` | the picture `planning_fs` from the host's link frames, equal to the golden | the line, the PHY |
| Time | `ESP32P4_Clock`: the system timer's unit 0 (0x500E_2000: CONF bits 31 and 30, OP bit 30 to latch and 29 valid, VALUE_HI 0x40 (20 bits), LO 0x44), 16 MHz from the crystal; since 2026-12-18 the core's rate measured against it over 20 ms at the start, a timer that does not move a fault from the start, and at every read the cross-check of B11055 (the section "The clock"): a fault gives the DMI's failure picture | [IDF] `reg_base.h`, `systimer_reg.h`, `esp_hw_support/port/esp32p4/systimer.c` (master of 2026-12-14); [TRM]'s chapter not read | modelled, and it follows the host's time, not the instructions (1 853 ms of it against 75 M instructions; mcycle counts instructions); the box prints its source | the counter at 16 MHz with the bits written |
| Cycle | `DMI_Core.Tick` before every datagram and at the end of a 50 ms cycle (a message is of age 0 when taken); `Take_Outbox` (sounds apart) framed by the link end, as many frames to a datagram as fit; `Render`, then the panel's pixels of what changed (`ESP32P4_Display.Update`; the panel brought up and the first picture drawn at the start, the VDMA served in the loop); the frame's SHA-256 printed after a cycle that lost or regained the link, or took messages a second after the last print, with `draw_max` (instructions), `draw_max_ms` and `changed_max` | `ports/esp32p4/dsi`, `ports/esp32p4/panel` | a digest about 700 ms, a Render about 50 ms of the host's time; the co-simulated panel (`--cosim-tcp` beside `--net`, `tools/dsi_panel.py --last`) showed 4 distinct pictures and its last equal to the host's picture of planning_fs | the cycle's time |
| Silence | none of the box's own: `DMI_Core` counts it (1000 ms, `General_Parameters.EVC_Link_Timeout_Ms`) | | the failure picture equal to `evc_link_lost` after 1 045 ms (two runs) | the bound on the panel |
| Memory | the EMAC's rings and the link's buffers in `.bss` beside the frame: 361 608 B from 0x4FF4_0000, then 64 B of guard (`__stack_guard`) and the 32 KB stack to 0x4FFA_04D0 | `ports/esp32p4/dmi/memory.ld` | ran | |
| Stack | the worst case 26 736 B of 32 768 by `ports/dmi/stack.sh` on 2026-12-17 (`DMI_STACK_ARCH=esp32p4-link`, the panel's refresh included; dmi 26 448, picture 26 592; the command prints today's: no outbox and no line of dynamic size on the mains' stack; 30 608 / 27 024 / 31 680 before); `ESP32P4_Stack_Guard`: sixteen words of a pattern below the stack, armed at the start, compared every cycle (and by dmi and picture at their end); overwritten, a line on UART0 and the chip's restart (the user's decision of 2026-12-18, B11310: below) | `ports/esp32p4/dmi/esp32p4_stack_guard.ads` | intact in every mode; a guard left unarmed reported and the run red (tried); a stack of 768 B instead of 32 KB overran into the secondary stack at the top of `.bss` and ended in the runtime's last chance handler before any check: **the guard reports an overflow the program survives, not one that damages the `.bss` first** | |

`run.sh link` (2 to 12 s after the builds; the host's program
`obj/esp32p4_link_host` from `etcsdmi.gpr`) starts the emulator with
`hostfwd=udp:127.0.0.1:15001-:5000` (`ESP_LINK_PORT`): **it opens one
UDP port on the host, 127.0.0.1:15001, the loopback only, for as long as
that emulator runs (`EMU_TIME_LINK`, 120 s at most; stopped when the
silence's picture came, 30 s after the host's program at most)**; the
host's program binds 127.0.0.1:5001 for each of its two runs (about
10 s and 2.5 s) and sends nothing elsewhere. It sends the four messages
of `planning_fs` in three cycles 100 ms apart as link frames
(`DMI_Link_End`, the source's end), falls silent for 3 s, comes back
(cycles 200 ms apart: the speed state ends the box's loss and the box
asks for the picture, `MSG_DMI_HELLO`), drops one datagram (its frames
made, not sent: the box's link end counts a gap, `Missed`, and the box
asks again), and in a second run starts again in a newer epoch (the
box's `Restarted`: asked again); each request is checked in its window,
and the box's frames throughout (taken by the source's rule, none
corrupted, malformed, foreign or stale, no gap, every echo a time it
sent: the DMI sends no version or status of its own). `run.sh` compares
the box's last digest with the link up before the silence against
`planning_fs`, the first with the link lost against `evc_link_lost`, the
last with the link up after it against `planning_fs` (the picture
back), and the silence the box measured with 1000 to 2000 ms (the upper
end a tolerance of the test for the emulator's long cycles, measured
1044 to 1155 ms). With the requests of `Missed` and `Restarted` removed
the run is red at the gap's and the restart's checks (tried). A DMI
outbox larger than a datagram (the split in `Service`) is not reached:
`DMI_Core.Outbox_Size` is 1024 B and the DMI queues a few small frames a
cycle; the split is `ESP32P4_Pack` (`ports/esp32p4/eth`), tested on the
host by `obj/esp32p4_pack_test` (in `test/check.sh`: an exact fill, one
byte more, a frame across the border, a frame larger than a datagram
counted as dropped and never cut, 1 to 200 frames against 1472 B). A
digest (700 ms of the emulator) is printed when the link is lost or back
and at most once a second while messages come. Exit 0, 1, or 77.

**Before the on-board's first frame** (the user's decision of
2026-12-18, B11171): of what `DMI_Core` queued before the link end took
the on-board's first frame, the box sends the picture request only; the
driver's touches and keys of that time are dropped, never sent at that
frame without their age. `ESP32P4_Early_Outbox` (ports/esp32p4/eth) is
the rule of both boxes, this one and the joined bench's
(`test/src/evc_join_dmi.adb`, which packs its outbox with `ESP32P4_Pack`
too since then, B11312): the outbox taken each cycle and right before a
datagram goes to the link end while no frame was taken, the request
`DMI_Core.Initialise` queues kept, the rest dropped and counted
(`early_dropped`); the first outbox after the first frame gets one
request in front, the requests of that outbox taken out. A restart of
the on-board later (the link end's `Restarted`) needs no rule of its
own: the box sends every cycle once a frame was taken, so what goes out
then is what was queued within the cycle, with the request of
`Restarted` (held by `DMI_Core`'s one-a-second rule when one went out
less than a second before). `run.sh link` builds the box with a driver's
action queued at its start (`ESP32P4_TEST=touch`, a test's variant):
`test: a driver's action queued before the on-board's first frame`,
then `early_dropped 1`, and the host's program `ok: no driver's action
from before the first frame sent (MSG_DRIVER_ACTION 0)`, `ok: the box's
first datagram: one picture request ( 1 of 1 frames)`;
`obj/evc_tunnel_test` checks the same of the joined bench (a touch on the
DMI of A before the board's first frame, red with the old box: "sent 1,
handed at 1").

**The restart** (the user's decision of 2026-12-18, B11310): a guard
found overwritten (`ESP32P4_Stack_Guard.Check`) and the runtime's last
chance handler put their line on UART0, then `ESP32P4_Board.Restart`:
UART0's FIFO drained, then LP_SYSTEM_SYS_SW_RST (bit 1 of
LP_SYSTEM_SYS_CTRL_REG, 0x5011_0008, [TRM] Register 22.102 p. 1765), the
HP core software reset of Table 12.1-1 (p. 1075, code 0x03: the HP CPUs,
the HP peripherals and the HP GPIO; the LP system is kept): a load and a
store, no call and no stack, the least a damaged program can still do
(a watchdog armed short needs its key and four registers, the ROM's
reset function a call on the overrun stack). No count and no limit of
restarts. The DSI host and bridge are HP peripherals: the reset ends the
panel's stream; the panel's own power and backlight are on its
microcontroller over I2C, which the reset does not touch (what the panel
shows without a stream is the board's to show). **On the board,
2026-12-18** (`ESP32P4_TEST=guard` and `raise` of the `dmi` program,
`board.sh -t 2 --times`): `164 ms etcs-dmi esp32p4: the stack's guard
overwritten, word 1 of 16 holds 0x00000000`, `164 ms etcs-dmi esp32p4:
restart`, `165 ms ESP-ROM:esp32p4-eco7-20260109`, `199 ms rst:0x3
(SW_SYS_RESET),boot:0x30f (SPI_FAST_FLASH_BOOT)`, `199 ms clock:
ALREADY_ON_PLL, cpu 320 ...` (the clock's root is the LP system's: it
stays on the PLL), the program and its picture again, every 151 ms; the
raise: `160 ms esp32p4: last chance handler: esp32p4_dmi_main.adb:114`,
`160 ms esp32p4: restart`, `196 ms rst:0x3 (SW_SYS_RESET)`. **Under the
emulator** (`run.sh restart`) the same: the software reset is modelled,
`rst:0x3 (SW_SYS_RESET)` and the program again, 27 times in 20 s.

**Every halt a restart** (the user's decision of 2026-12-18, B11462 and
B11505; on the board, 2026-12-18, `board.sh --times`, the link's test
variants `ESP32P4_TEST=illegal`, `ethernet`, `hang`, never shipped):
- **a core exception**: the start's vector (`esp32p4_dmi_start.S`,
  `first/start.S`) takes the global pointer and a fresh stack at the
  stack's top and calls `esp32p4_trap` (`ESP32P4_Board`): the line with
  mcause, mepc and mtval in pieces, then `Restart`. **The vector is
  aligned to 64 bytes**: the HP core has the CLIC mode only, mtvec's
  MODE hardwired to 3 and its BASE bits 31:6 ([TRM] Register 2.9,
  2.9.2.2); with the old alignment of 4 the illegal instruction gave no
  line at all and the program again without a ROM banner, the panel
  then not up (`2945 ms ... test: an illegal instruction`, `2952 ms
  clock: ALREADY_ON_PLL`, `3748 ms ... the panel is not up`): the old
  "a trap parks the core" was never what the chip did. Now: `2953 ms
  etcs-dmi esp32p4 link: test: an illegal instruction`, `2953 ms
  esp32p4: core exception, mcause 0x30000002 mepc 0x40043a2c mtval
  0x00000000` (code 2, the illegal instruction, under the CLIC's bits
  of mcause), `2953 ms esp32p4: restart`, `2954 ms
  ESP-ROM:esp32p4-eco7-20260109`, `2984 ms rst:0x3 (SW_SYS_RESET)`,
  the panel streaming again at 3768 ms;
- **a start that cannot end**: the Ethernet's DMA reset not ending
  (the link and the echo program): its line, then `Restart`, for ever
  (no count, no limit): `832 ms ... the panel streams`, `832 ms ...
  test: the Ethernet's start taken as failed`, `832 ms ... restart`,
  `864 ms rst:0x3 (SW_SYS_RESET)`, again at 1629, 2428, 3225 ms: **a
  restart every 797 ms**, the panel's power sequence and its stream
  started each time, nothing sent on the network (nothing is sent
  before `ready`), fifteen lines on UART0 a restart: readable, no pause
  needed; `ESP32P4_Board.Restart`'s wait for UART0's FIFO bounded
  (1 000 000 polls);
- **neither of the clock's counters moving** at `ESP32P4_Clock.Start`
  (its wait bounded by 4 000 000 turns): a line, then `Restart`;
- **the display's start failing** (2026-12-20, the user's decision of
  that evening, B11580, B11831): on the board's build a halt, its line
  naming the step (`the PSRAM or the D-PHY's supply not ready`, `the
  DSI's start ...`, `the panel's sequence ...`, `the stream not
  started`, and since the review of round 118 `no panel answered on
  the I2C bus`: `ESP32P4_Display.Prepare` goes on without a panel for
  the test programs, the box does not), then `Restart`, for ever: a box
  without its panel restarts about every 600 ms. **Not run on the chip:
  a board with the panel's cable off (nobody pulls it during a round);
  not a halt yet: an I2C bus that did not start with the panel found
  before, and a write to the panel's lines that failed (B11891).** The
  box lights the backlight (`ESP32P4_Display.Backlight (100)`) once its
  stream runs: until 2026-12-20 it never did (only the picture and the
  dsi programs), found by the review of round 118; the user's look at
  the box's own picture is owed (B11910). On the chip (link `haltpanel`, the start taken as
  failed after the panel's sequence in every run, 12 s): `885 ms
  etcs-dmi esp32p4 link: halt: the panel did not start, test: the
  panel's sequence taken as failed, OK`, `885 ms ... restart`, `936 ms
  rst:0x3 (SW_SYS_RESET)`, `ALREADY_SWITCHED`, `ALREADY_ARMED`, the halt
  again at 1484, 2084, 2684 ... 11681 ms: 19 software resets and no
  other reset in 12 s (the start's RWDT of 3000 ms never ends: each
  start re-arms it); nothing is written to the flash (the code is only
  read from it), nothing sent on the network (nothing before `ready`).
  **Under the emulator** (`ESP32P4_Link_Host.Panel_Required`, False in
  `link/host/emulator`, True in `link/host/board`, chosen by
  ESP32P4_HOST) the box keeps its line `the panel is not up, ...` and
  runs on without a picture: **a bench without a panel runs the
  emulator's build** (or the board's build restarts for ever);
- **the stream standing** (2026-12-20, B11601, B11752): the stream that
  ran and is found standing (`ESP32P4_Display.Streaming` False: the
  channel disabled, or its source address still for `Stand_Ms`, 100 ms,
  the user's bound) prints its counts, then `halt: the stream stands,
  source ...` and `Restart`; a stream that never started is the
  display's start's. On the chip (link `haltstream`, the VDMA's channel
  stopped twelve seconds into each run, 35 s): `13084 ms etcs-dmi
  esp32p4 link: test: the VDMA's channel stopped`, `13149 ms ... stream
  at 12776 ms, frames read 689 stood 0 longest 0 vsyncs 691`, `13149 ms
  ... halt: the stream stands, source 0x480d0880`, `13201 ms rst:0x3
  (SW_SYS_RESET)`, `13876 ms ... the panel streams at 627 ms`, `23246
  ms ... stream at 10011 ms, frames read 532 stood 0 longest 0 vsyncs
  535 underruns 0`: **our software restart brings a stopped stream
  back** (the HP peripherals are reset with the core: the display's
  start needs no reset of its own); 727 ms from the halt's line to the
  stream again. The stand with the channel still enabled (the address
  still, `repeat` of the dsi program) is not made by this variant;
- **a write-back of the panel's frame that does not end** (2026-12-20,
  B11732, B11833; `ESP32P4_Cache.Write_Back`'s outcome passed up by
  `ESP32P4_Display.Draw` and `Update`): `halt: the frame's write-back
  did not end, L1_NOT_ENDED` (or `L2_NOT_ENDED`, `REFUSED`), then
  `Restart`. On the chip (link `haltcache`, the whole frame drawn again
  with one poll allowed, twelve seconds into each run): `13088 ms ...
  test: the frame drawn again, its write-back given up after one poll`,
  `13193 ms ... halt: the frame's write-back did not end,
  L1_NOT_ENDED`, `13245 ms rst:0x3 (SW_SYS_RESET)`, `13921 ms ... the
  panel streams at 627 ms`, `23292 ms ... stream at 10012 ms, frames
  read 533 stood 0 longest 0 vsyncs 535`. **The control**, the shipped
  link 72 s: one `rst:0x1 (POWERON)` and no other, no halt, `70389 ms
  ... stream at 70026 ms, frames read 3991 stood 0 longest 0 vsyncs
  3994 underruns 0`;
- the ends of the test programs (`dmi`, `picture`, `first`: `done`,
  then `Idle`) stay: they are no box.

**The watchdog** (B11505; `ESP32P4_Watchdog`, its arithmetic
`ESP32P4_Watchdog_Plan` in ports/esp32p4/clock, tested by
`obj/esp32p4_watchdog_test`): the RTC watchdog (RWDT, [TRM] 19.2 pp.
1553-1557, registers 19.1 to 19.7): it counts LP_DYN_SLOW_CLK, the
internal RC_SLOW_CLK in the active mode (Table 12.2-2, 12.2.4.2), so it
counts on when the crystal (the system timer's and the PLL's source) or
the core's clock fails, which a timer group's MWDT (PLL_F80M, RC_FAST
or the crystal) would not; and it alone has the system reset (the whole
digital system with the LP system: the display stops, the root clock
back on the crystal). Stage 0 a no-action of one count (its time is
scaled by the eFuse's WDT_DELAY_SEL, 19.2.2.2), stage 1 the system
reset after the time. The link program arms it right after
`Stop_Boot_Watchdogs` with the start's 3000 ms
(`ESP32P4_Watchdog_Plan.Start_Ms`: the start is 745 ms on the chip with
the panel's 600), again with the loop's time when the loop begins
(`ESP32P4_Clock_Host.Watchdog_Ms`: on the chip `Box_Ms`, **1000 ms, the
user's to confirm**; under the emulator 10 000 ms: its model counts and
a cycle with a digest takes it beyond a second, run.sh link was reset
there, `rst:0x10 (CHIP_LP_WDT_RESET)`), and feeds it once a cycle.
On the chip: `853 ms ... watchdog 1000 ms, config 0x88012214 stage 1
119000 of the slow clock`; the variant `hang`: `2947 ms ... test: the
loop stops feeding the watchdog, the core parked`, `4225 ms rst:0x10
(CHIP_LP_WDT_RESET)`, `4246 ms clock: ON_PLL` (a power-on's path: the
LP system was reset too), `5048 ms ... ready`, again at 7144 and 8420
ms: **the RC runs at 119 kHz on this chip** (150 000 counts, armed as
1000 ms at the manual's 150 kHz, ended 1262 and 1260 ms after the last
feed; [TRM] 12.2.2 says 150 kHz; `Slow_Hz` is the measured rate, not
calibrated by the program: a time is the chip's within tens of per
cent, B11581); with it, `2949 ms ... the core parked`, `3946 ms
ESP-ROM:esp32p4-eco7-20260109`, `3965 ms rst:0x10 (CHIP_LP_WDT_RESET)`,
and `6884 ms` to `7882 ms`: the 1000 ms end 997 and 998 ms after the
last feed. The shipped link ran 62 s with one `rst:` line, the power-on's.

**The re-arm's feed** (2026-12-20, B11770): `Arm` wrote the feed between
the stop and the enable, and the chip drops a feed written there in most
re-arms of a running RWDT: the count runs on from the arm before, and the
stage ends at the new time counted from that arm. The watchdog probe
(`ports/esp32p4/build.sh watchdog`, `supply/wdt_main.adb`, stage 1 an
interrupt seen by `RTC_WDT_RWDT_INT_RAW`, bit 31, and timed by the system
timer; the rates of the supply probe's variant: `switch400`, `switch`),
the box's sequence at 400 MHz: `wdt: box, fed stopped: armed again 948 ms
after, stage 1 ended 991 ms after the first arm` (43 ms after the re-arm:
the reset seen on master, `1026 ms ... watchdog`, `1066 ms rst:0x10`),
`wdt: box, fed enabled: armed again 948 ms after, stage 1 ended 1940 ms
after the first arm`; twenty re-arms 150 ms after an arm of 300 ms, at 400
MHz in two runs: `fed stopped, polling: lost 18, taken 2` and `lost 16,
taken 4`, `fed stopped, timer only: lost 15, taken 5` and `lost 16, taken
4`, `fed enabled: lost 0, taken 20` in all four. A stage's count beyond a
new, shorter hold does not end it (`1200 then 1000, fed stopped: stage 1
did not end within 4000 ms of the last arm`, at 320 and 400 MHz): so at
320 MHz the box, which re-arms 1004 ms after the start's arm (`watchdog
1000 ms, ... 1004 ms after the start's arm`, the line since this change),
4 ms after the stage's new end, was never reset, and between its re-arm
and its loop's first feed no reset could come at all when the feed was
lost (the box's sequence at 320: `armed again 1004 ms after, stage 1 did
not end within 4000 ms of it`); at 400 MHz it re-arms 948 ms after, 45 ms
before. The box's own re-arm took its feed in the seven runs of the test
variants `wdtnofeed` and `wdt400nofeed` (the loop never feeds: `rst:0x10`
981 to 1001 ms after the re-arm) and in the one cold start of `wdt400`:
a race, which master lost twice in two. Now `Arm` enables, then feeds:
the box at 400 MHz (`wdt400`), three cold starts, `watchdog 1000 ms, ...
948 ms after the start's arm`, `cycle 20 at 1668 ms`, one `rst:` line;
the box at 320 with `wdtnofeed`, `rst:0x10` 1001 ms after the re-arm.

**The network's constants** (B10971): the addresses have one place,
`ESP32P4_Box_Net` (ports/esp32p4/eth): the box 02:00:00:00:00:02,
10.0.2.2 port 5000, its partner (the on-board, the echo's peer)
10.0.2.1 port 5001, kept for the bench. The emulator's adaptations
(`ESP32P4_Emu_Net`: the checksum written in, the partner's port learnt,
a first datagram to teach the network the box's MAC) are taken by the
echo program and the box only when `ESP32P4_Net_Host.Emulated_Network`
(ports/esp32p4/eth/emulator and fault: True; eth/board: False), chosen by
`ESP32P4_HOST`; `run.sh echo` and `run.sh link` build the board's twin
too (obj/esp32p4/eth-board, link-board). **On the board, 2026-12-18**,
no cable: `54 ms etcs-dmi esp32p4 eth: phy found at 1, id 0x00000243
0x00000c54`, `54 ms etcs-dmi esp32p4 eth: link down 100 full`, `140 ms
etcs-dmi esp32p4 eth: ready, 10.0.2.2 port 5000, the network board`.
Over a cable (the user's; untried): the PC's interface set to 10.0.2.1,
the board's echo flashed (`ESP32P4_HOST=board ports/esp32p4/build.sh
echo`, then `ports/esp32p4/board.sh -t 5 -u "eth: ready"
obj/esp32p4/eth-board/echo.bin`), then the one command
`python3 ports/esp32p4/tools/udp_echo.py 5000 5001 10.0.2.2 10.0.2.1`.

## The external RAM (ports/esp32p4/psram)

The 32 MB of PSRAM in the ESP32-P4NRW32X's package, readable and
writable at 0x4800_0000 by a program of ours. [TRM] 1.0 has no chapter
for its controller, the cache or the MMU at register level (B10682); the
sources are [IDF] of master of 2026-12-18 (revision 3 of the chip:
`components/soc/esp32p4/register/hw_ver3/soc/`), Apache-2.0, read as
documentation, each file named where its numbers are used:
[PS] `esp_psram/device/esp_psram_impl_ap_hex.c` (the AP HEX PSRAM's
start), [PL] `esp_hal_mspi/esp32p4/include/hal/psram_ctrlr_ll.h`,
[ML] `esp_hal_mspi/esp32p4/include/hal/mspi_ll.h`,
[LL] `esp_hal_pmu/esp32p4/include/hal/ldo_ll.h`,
[KL] `esp_hw_support/port/esp32p4/Kconfig.ldo`,
[KS] `esp_psram/esp32p4/Kconfig.spiram`,
[MT] `esp_mspi/mspi_timing_tuning/port/esp32p4/mspi_timing_tuning_configs.h`,
[RL] `esp_rom/esp32p4/ld/esp32p4.rom.ld`, [RO] `esp_rom/esp32p4/include/esp32p4/rom/opi_flash.h`
and `esp_rom/include/esp_rom_spiflash.h`, and the register headers
`pmu_reg.h`, `efuse_reg.h`, `hp_sys_clkrst_reg.h`,
`iomux_mspi_pin_reg.h`, `spi_mem_s_reg.h` (MSPI0 of the PSRAM, the
AXI side), `spi1_mem_s_reg.h` (MSPI1, the command side), `reg_base.h`,
`ext_mem_defs.h`.

**The plan, written before the build (2026-12-18).**

1. **The supply.** VDD_PSRAM_0 (pin 59) and VDD_PSRAM_1 (pin 67) are on
   the net ESP_LDO_VO2 ([S], the drawing read at 400 dpi: both pins to
   C49 0.1 uF, C50 1 uF and the label ESP_LDO_VO2), the chip's LDO
   channel 2; VDD_MIPI_DPHY (pin 41) is on ESP_LDO_VO3 (C61, C62, C63),
   channel 3; VDDO_FLASH (71) is VO1 but the flash takes ESP_3V3 through
   R41. ESP-IDF names channel 2 "PSRAM and MPLL" at 1800 mV ([KL]: range
   2 2, default `ESP_LDO_VOLTAGE_PSRAM_1800_MV`, a stable delay of 200 us;
   v5.5.1 said 1900 mV) and **acquires it nowhere in master**: the
   channel is reserved, not switched on, so the hardware has it on after
   the reset ("force_tieh_sel 0: efuse, i.e. by hardware" in [LL]). The
   PMU's registers ([LL] `ldo_ll_*`, `pmu_reg.h`; PMU at 0x5011_5000):
   channel n's pair is `ext_ldo[{0, 3, 1, 4}(n - 1)]`, so VO2 is
   PMU_EXT_LDO_P1_0P1A_REG 0x5011_51D0 (bit 7 force_tieh_sel, 8 xpd,
   11:9 tieh_sel, 14 tieh) and its _ANA_REG 0x5011_51D4 (25:23 mul, 26
   en_vdet, 27 en_cur_lim, 31:28 dref); VO3 is P0_0P2A at 0x5011_51C0 /
   51C4. The voltage ([LL] `ldo_ll_voltage_to_dref_mul`): Vref = 0.5 V +
   dref x 50 mV for dref 0 .. 8, 1.0 V + (dref - 9) x 100 mV for 9 .. 15,
   Vout = Vref x (4 + mul) / 4 (so up to 4.4 V: a wrong code can damage),
   trimmed by the eFuse's K, Vos, C for VO3 and VO4, and for VO2 at
   1800 mV the eFuse's own dref and mul (EFUSE_RD_MAC_SYS_2_REG
   0x5012_D04C bits 31:28, _3_REG 0x5012_D050 bits 5:3) when the block
   version is 1 or more. **Plan: read, do not write.** The program prints
   both channels' registers and the eFuse's values, and the words it would
   write for VO2 at 1800 mV; it writes no regulator unless the PSRAM does
   not answer, and then only after "main"'s answer to those values.
2. **The controller's clock and pins.** The PSRAM's MSPI0 (0x5008_E000,
   the AXI side the cache reads) and MSPI1 (0x5008_F000, the command side
   for the device's registers) have their bus clocks on after the reset
   (HP_SYS_CLKRST_SOC_CLK_CTRL0 bit 31 PSRAM_SYS_CLK_EN, PERI_CLK_CTRL00
   0x500E_6030 bits 14 PLL_CLK_EN and 15 CORE_CLK_EN, all default 1) and
   their source the crystal (PERI_CLK_CTRL00 13:12 PSRAM_CLK_SRC_SEL,
   default 0 = XTAL; 1 MPLL, 2 SPLL, 3 CPLL; core divider 23:16 default
   0 = 1). ESP-IDF starts the MPLL at 400 MHz (an analog PLL behind the
   ROM's I2C to the analog blocks, undocumented) and divides by 2 for
   200 MHz. **Ours: the crystal, divided by 2, 20 MHz**, ESP-IDF's
   slowest rate ([KS] `SPIRAM_SPEED_20M`), which needs **no timing
   tuning** ([MT]: tuning only at 80, 200 and 250 MHz) and none of the
   core's clocks: the bring-up depends on the 40 MHz crystal alone, so
   the core's PLL (e8/esp32p4-clock) changes nothing of it. The pins are
   dedicated (no GPIO matrix): drive 2 on the 20 PSRAM pins
   (IOMUX_MSPI_PIN at 0x500E_1200, D 0x1C .. DQS_1 0x68, DRV bits 13:12,
   DQS's 16:15) and the DQS pads' XPD (bit 0 of 0x3C and 0x68) ([ML]
   `mspi_timing_ll_pin_drv_set (2)`, `mspi_timing_ll_enable_dqs`). Reset
   pulse of HP_RST_EN0 (0x500E_60C0) bits 23, 25 (DUAL_MSPI AXI, APB).
3. **The PSRAM's own start** ([PS] `esp_psram_impl_enable`, the 20 MHz
   branch): chip select timing (setup 4, hold 4, hold delay 3:
   SPI_MEM_S_SMEM_AC 0x1A0), split transfers at 2048 B pages
   (SMEM_ECC_CTRL 0x174), both MSPIs' dividers (SPI_MEM_S_SRAM_CLK 0x50,
   SPI1_MEM_S_CLOCK 0x14: N 1, H 0, L 1), the DLL's calibration bit; then
   **the device's mode registers** by commands of 16 bits in 8-line DDR
   (register read 0x4040 with 8 dummy bits, register write 0xC0C0, 32-bit
   addresses): MR0/MR1 and MR4 read, latency fixed with read latency 2,
   drive 0, write latency 2 written, MR8 burst 2048 B, row boundary
   crossing, x16; a word 0x5A6B_7C8D written by 0x8080 and read back by
   0x0000 (18 dummy bits); then MR0 .. MR8 read again: **the identity**,
   vendor MR1[4:0] (0x0D AP Memory, 0x1A UnilC), generation MR2[4:3],
   density MR2[2:0] (7: 256 Mbit = 32 MB), good die MR2[7:5] = 6. These
   commands go through **the ROM's** `esp_rom_spi_set_op_mode`
   (0x4FC0_0110, mode 7 = OPI DTR), `esp_rom_spi_cmd_config` (0x4FC0_0108)
   and `esp_rom_spi_cmd_start` (0x4FC0_010C) on MSPI 3 with chip select
   mask 2, as [PL] `psram_ctrlr_ll_common_transaction` calls them ([RL],
   [RO]: the alternative is MSPI1's user-command registers, undocumented);
   the ROM's start waits for the command's end without a limit, so a
   controller that does not answer hangs the program (the next run's reset
   ends it). Then MSPI0 for the cache's accesses: write command 0x8080
   and read 0x0000 of 16 bits, 32-bit addresses, write dummy 8, read
   dummy 18, variable dummy, DDR, 8 lines for command and address, 16 for
   data, the AXI port on, splicing on (SPI_MEM_S_CACHE_SCTRL 0x40,
   SRAM_CMD 0x44, SRAM_DRD_CMD 0x48, SRAM_DWR_CMD 0x4C, SMEM_DDR 0xD8,
   CACHE_FCTRL 0x3C, CTRL1 0x0C).
4. **The MMU and the cache.** The PSRAM's MMU (SPI_MEM_S_MMU_ITEM_INDEX
   0x5008_E380, CONTENT 0x5008_E37C; [IDF] `mmu_ll_write_entry`): entry n
   maps 0x4800_0000 + n x 64 KB to the PSRAM's page n with bit 11 valid
   and bit 10 PSRAM; `ESP32P4_VDMA.Map_PSRAM` writes exactly these, for
   the frame's 43 pages; the test maps all 512 (32 MB). The L2 cache that
   already serves the code in flash serves the PSRAM too ([IDF]
   `cache_ll_l1_enable_bus` is empty on the P4: no bus to open); the
   uncached view 0x8800_0000 ([TRM] 9.3.3.1 p. 911) is tried once.
5. **The size**: from MR2's density, checked against 32 MB.
6. **Under the emulator** nothing of the controller is modelled and the
   memory is there at once: the program's commands to the device are not
   sent (the scenario constant of `ESP32P4_PSRAM_Target`, the board's by
   default in `board.sh`'s build); the register writes are made and the
   memory test runs on the emulator's memory, which holds 16 MB as
   `run.sh` starts it (above 0x4900_0000 a word written reads 0), so the
   emulator's build tests 16 MB.

**What was built.** `ESP32P4_LDO` (the arithmetic, pure: the
registers' addresses, ESP-IDF's search for the code, the eFuse's trims
and own codes, the windows VO2 1700 .. 1950 mV and VO3 2400 .. 2600 mV,
VO1 and VO4 refused; `obj/esp32p4_ldo_test`, 33 checks, in
`test/check.sh`), `ESP32P4_LDO_Chip` (the words read, the eFuse read, a
plan's words written only when they equal the words approved, read back
after the write and after the wait), `ESP32P4_PSRAM` (the steps above),
the program `psram` (`build.sh psram`; `ESP32P4_HOST=board` for the chip, the
one switch of the board's programs, or the default `emulator`: `ESP32P4_PSRAM_Target` is the one difference,
the commands to the device, the bytes tested, the uncached view) and
`run.sh psram`. Two departures from the plan, both from the chip:
**the ROM's `esp_rom_spi_cmd_start` is not called** (it waits without a
limit: the program sets SPI1_MEM_S_USR, bit 18 of 0x5008_F000, itself,
CS1 alone by SPI1_MEM_S_MISC bits 1:0 = 1, the data in W0 0x5008_F058,
and gives up after 100 000 reads of CMD); the ROM's
`esp_rom_spi_set_op_mode` and `esp_rom_spi_cmd_config` are used as
planned (their addresses hold on eco7). **The DLL's calibration bit
stays off** (`Use_DLL`; ESP-IDF sets it at every rate).

**On the board, 2026-12-18** (`board.sh`, revision v3.2, ROM
esp32p4-eco7-20260109, the core on the 40 MHz crystal):
1. The supply as the ROM leaves it: VO2 `ldo 0x40200000 ana 0xa0000000`
   and VO3 the same (the reset defaults: xpd 0, force_tieh_sel 0, dref
   10, mul 0); the eFuse `sys2 0x55054a32 sys3 0x10a20136 sys4
   0xf0460d14`: block version 1.2, VO2's own code dref 5, mul 6 (1875 mV
   by the untrimmed arithmetic; ESP-IDF master takes it for 1800 mV,
   v5.5.1 for 1900 mV).
2. Without a regulator written, the DLL bit on: the controller runs (a
   write 0x8080 ends) and a register read 0x4040 never ends
   (SPI1_MEM_S_CMD stays `0x00040052`).
3. **VO2 written**, approved by the coordinator the same day for this
   code on this channel only: PMU_EXT_LDO_P1_0P1A_ANA_REG 0x5011_51D4
   `0xa0000000 -> 0x57000000` (dref 5, mul 6, en_vdet), then
   PMU_EXT_LDO_P1_0P1A_REG 0x5011_51D0 `0x40200000 -> 0x40200180`
   (force_tieh_sel, xpd); read back equal right after and after 2 ms
   (sources: [LL] lines 131, 154, 185, 205; `pmu_reg.h` 4404, 4479;
   `reg_base.h` 136; [KL] 45, 55; `efuse_reg.h` 908, 927). The program
   leaves it on; **the next reset by `board.sh` (rst:0x1 POWERON) gives
   the defaults back** (the next run read `0x40200000 0xa0000000`).
   VO3 and VO4 are not written.
4. VO2 on and the DLL bit on: the read still does not end. VO2 on and
   **the DLL bit off: the identity** `MR0 28 MR1 8d MR2 df MR3 a0 MR4 40
   MR8 4b, echo 0x5a6b7c8d`: vendor 0x0D (AP Memory), generation 4,
   density 7 = 32 MB, good die 6. Whether VO2's write is needed at all
   was not separated (a run with the DLL off and VO2 as the ROM leaves
   it is the next one, B11400).
5. The test over the 32 MB through 0x4800_0000 (512 MMU entries, entry
   0 `0x00000c00`, last `0x00000dff`): the address pattern written in
   3460 ms and read in 4194 ms, the walking bit and the pages' ends, the
   complement written and read in 7654 ms, read again after a pause of a
   second (5194 ms with the pause), **0 differences**; through the
   uncached view 0x8800_0000 the complement read in 24 747 ms, 0
   differences. 40 000 cycles a millisecond: the core on the crystal; the
   PSRAM's bus at 20 MHz is the bound (about 8 MB/s read through the
   cache, 1.4 MB/s uncached).

**For the display.** `ESP32P4_VDMA.Map_PSRAM` writes the same entries
(page n to n, bits 11 and 10) as `ESP32P4_PSRAM.Map`: no conflict, but
the display needs `ESP32P4_PSRAM.Start` (with VO2 on) before the VDMA
reads. The D-PHY's supply is VO3 at 2500 mV (the net ESP_LDO_VO3; ESP-IDF's
mipi_dsi example, channel 3, 2500 mV), off after the reset;
`ESP32P4_LDO.Plan (3, 2500, ...)` gives its words from this chip's VO3
trims; it is written only after an approval like VO2's. The frame's 2.8
MB at about 8 MB/s is some 0.35 s a full refill at 20 MHz: a faster
PSRAM clock (the MPLL, ESP-IDF's timing tuning) is the display's to ask
for (B11400).

**The bus's rate, on the board, 2026-12-18** (e8/esp32p4-display): the
device's start runs from the crystal, then `Start` takes the scenario's
core clock (`ESP32P4_PSRAM_Target.Core_Source`, `Core_Div_Num`: the
SPLL's 480 MHz, PSRAM_CLK_SRC_SEL 2, divided by DIV_NUM + 1; the bus is
half the core clock); the emulator's twin keeps the crystal. With the
SPLL from the start the mode registers read `MR0 00 ... echo
0x00000000`. The memory test over the 32 MB (`psram`, core on the
crystal): SPLL / 12 (bus 20 MHz) 0 differences, the times of the
crystal's run; **SPLL / 8 (bus 30 MHz) `psram: 33554432 B through
0x48000000, 0 differences`** (address pattern written in 2649 ms, read
in 3828 ms; uncached 19 713 ms), so 30 MHz is the board's rate now; SPLL
/ 6 (bus 40 MHz): the identity comes, then the cache's first access
never ends (no line after `psram: mapped 512 pages`): above 30 MHz the
read timing needs ESP-IDF's tuning (B11481).

**The ROM's two functions and their frames** (B11483, 2026-12-18). The
stack tool (`ports/dmi/stack.sh`) has no library holding
`esp_rom_spi_set_op_mode` and `esp_rom_spi_cmd_config`, which
`ESP32P4_PSRAM.Command` calls in the programs that start the display
(link, picture); it counts them at a stated frame (`stack.py
--external`), the larger of the measured and the read plus a margin of
ours (`ROM_MARGIN` in `stack.sh`, 48 B, the user's to confirm): 64 and
48 B. The psram program's variant `rom` (`ESP32P4_TEST=rom`, never a
shipped program: `variant/rom/psram_probe.adb`) calls both through a
wrapper that paints 4 KB below its stack pointer and finds the deepest
word overwritten, and prints the ROM's jump table and code (the ROM at
0x4FC0_0000, read by aligned words: the chip faults on a load that is
not). **On the chip** (ROM esp32p4-eco7-20260109), every command of
`Start`, in every boot of three runs (19 boots: three power-ons and
sixteen restarts, the same line each time): `rom: table
0x03d1006f 0x2b31006f 0x6861006f, set_op_mode at 0x4fc10796, cmd_config
at 0x4fc10944`, `rom: measured below the caller: set_op_mode 16 B over
13 calls, cmd_config 0 B over 13 calls`. **Under the emulator** (its
ROM is eco5: `set_op_mode at 0x4fc1063a, cmd_config at 0x4fc107e8`, the
start's four shapes called directly, the program sending no command
there): `set_op_mode 16 B over 4 calls, cmd_config 0 B over 4 calls`.
**Read** (objdump of the words printed, both revisions alike at other
addresses): set_op_mode's first instruction `jal t0` calls the
millicode save (eco7 0x4FC1_93C2: `c.addi sp,-16`, s2, s1, s0 and ra
stored, `c.jr t0`), then calls through `c.jalr` the second entry of the
table whose address the ROM keeps at 0x4FFB_FF38 (eco7 0x4FC1_FB90 ->
0x4FC1_075E, eco5 0x4FC1_FBDC -> 0x4FC1_0602: register writes, no
frame, no call), switches by a table of thirteen addresses inside
itself and ends by the restore (`jal zero`, 0x4FC1_93E6): 16 B;
cmd_config (eco7 0x4FC1_0944 .. 0x4FC1_0ABC) writes registers with
neither a frame nor a call: 0 B. Measured and read agree. The program's
own trace of the start's steps (`ESP32P4_PSRAM.Talk_Steps`, a flag)
replaced an access to a procedure, an indirect call the tool cannot
follow, which also kept the bound a lower one.

**The rate above 30 MHz: the plan, written before the build
(e8/esp32p4-ram-speed, 2026-12-18).** What ESP-IDF does between the
device's start and its use at 200 MHz, read as documentation (Apache-2.0,
numbers and orders only, nothing copied, the SDK not linked) in master of
2026-12-18 and checked against the release v5.5.1 (the same tables, at
`esp_hw_support/mspi_timing_tuning/` there): [PS]
`esp_psram_impl_enable` (the order), [TT]
`esp_mspi/mspi_timing_tuning/mspi_timing_tuning.c`
(`mspi_timing_psram_tuning`, `s_sweep_for_success_sample_points`,
`s_find_max_consecutive_success_points`), [TD]
`.../tuning_scheme_impl/mspi_timing_by_dqs.c` (the P4's PSRAM is tuned
by its DQS: `mspi_timing_get_psram_tuning_phases`, `_delaylines`,
`mspi_timing_psram_select_best_tuning_phase`, `_delayline`), [MT] (the
test's 128 B at the device's address 0x80, 100 reads a delay point:
`MSPI_TIMING_DELAYLINE_TEST_NUMS`; `MSPI_TIMING_CORE_CLOCK_DIV` 1; the
MPLL 320 MHz for 80M, 400 for 200M, 500 for 250M), [TC]
`.../port/esp32p4/mspi_timing_config.c`
(`mspi_timing_config_set_psram_clock`: divisor = MPLL / rate on both
MSPIs, the core clock set on MSPI0 only, shared), [ML]
(`mspi_timing_ll_set_dqs_phase`, `mspi_timing_ll_set_delayline`), [PL]
(`psram_ctrlr_ll_enable_dll`, `_set_bus_clock`, `_select_clk_source`),
`iomux_mspi_pin_reg.h`, [CL] `esp_hal_clock/esp32p4/include/hal/clk_tree_ll.h`
(`clk_ll_mpll_enable`, `clk_ll_mpll_set_config_v3`) behind
`esp_hw_support/port/esp32p4/rtc_clk.c` (`rtc_clk_mpll_configure`). The
steps, each with what fails without it:

1. **The core clock, before the device's first command.** ESP-IDF: the
   MPLL undivided (PERI_CLK_CTRL00 PSRAM_CLK_SRC_SEL [13:12] 1,
   CORE_CLK_DIV_NUM [23:16] 0) at 320 to 500 MHz, never the crystal.
   Ours: the SPLL's 480 MHz undivided (SEL 2, DIV_NUM 0), on from the ROM:
   no analog write. The MPLL only if a rate needs it (100, 200 MHz); its
   start is `clk_ll_mpll_enable` (PMU_RF_PWC_REG's MSPI_PHY_XPD,
   LP_CLKRST_HP_CLK_CTRL's HP_MPLL_500M_CLK_EN) and, on the analog bus
   (the regi2c of the MPLL, not a regulator), IR_CAL_EXT_CAP 3, DHREF 3,
   IR_CAL_ENX_CAP 0, the divider rate / 20 - 1, IR_CAL_RSTB 0 then 1,
   then HP_SYS_CLKRST_ANA_PLL_CTRL0's mspi_cal_stop 0 and mspi_cal_end
   awaited 200 us: not built unless the SPLL's rates fall short.
   Without the step: the rate is the core's, and the DLL below has no
   clock to lock on.
2. **The bus divisor** on both MSPIs (SRAM_CLK 0x50 and SPI1 CLOCK 0x14:
   N [23:16] = d - 1, H [15:8] = d / 2 - 1, L [7:0] = d - 1): 480 / d,
   even d for DDR: 8 = 60 MHz, 6 = 80, 4 = 120. Without: the bus is the
   core clock.
3. **The DLL** (bit 5 of SMEM_TIMING_CALI 0x190 and TIMING_CALI 0x180),
   which ESP-IDF sets at every rate before the first command. Claim to
   test (item 2): the DLL needs the high core clock (with the crystal as
   the core a register read never ended with it on), and without it the
   cache's first access at 40 MHz hung.
4. **The device's mode registers for the rate**, written at the rate:
   MR0 fixed latency, the read latency code, drive 0; MR4 the write
   latency code; MR8 2048 B, row boundary crossing, x16. ESP-IDF's codes:
   80 MHz and below read 2, write 2, read dummy 2 x (10 - 1), register
   read dummy 2 x (5 - 1), write dummy 2 x (5 - 1); 200 MHz read 4, write
   1, dummies 2 x (14 - 1), 2 x (7 - 1), 2 x (7 - 1); 250 MHz 6, 3, 2 x
   (18 - 1), 2 x (9 - 1), 2 x (9 - 1). The rates of ours up to 120 MHz
   keep the codes of 80 (a choice the scan tests: a wrong latency moves
   the data by cycles and no point of the scan passes).
5. **The cache's side** (MSPI0: CACHE_SCTRL's dummies, SRAM_CMD's
   SDUMMY_WOUT, as at 30 MHz); variable dummy off on the command side
   during the scan and on again after it ([TT] `mspi_timing_psram_init`).
6. **The tuning** ([TT], [TD]): the 128 B reference written once at the
   device's 0x80 at the low rate (ESP-IDF: 20 MHz, the tuning registers
   cleared), through the command side (MSPI1, Sync_Write 0x8080); then
   at the rate (a) **the DQS phase** (IOMUX_MSPI_PIN 0x3C and 0x68 bits
   2:1: 0 .. 3 = 67.5, 78.75, 90, 101.25 degrees), the delay lines 0,
   one read each (Sync_Read 0x0000 of 128 B in pieces of the 64 B FIFO),
   compared with the reference; the best the first of the longest run of
   passes (none: phase 0 and a warning); (b) **the delay line** at that
   phase, 31 points: point k < 16 delays the DQS by 15 - k (DQS pins'
   DELAY_90 [10:7] and DELAY_270 [20:17]), point k >= 16 the data, CK and
   CS pins by k - 15 (their DLC [7:4]); 100 reads a point, a pass only if
   all 100 equal the reference; the best the longest run's end - length /
   2 (ties: the first run; a run of 1 or none: point 0 and a warning).
   The order of the table's two fields in ESP-IDF's type was not read
   (`mspi_timing_impl_types.h` not found at the path): the 31 points are
   the same either way. **Ours adds a margin**: a rate is taken only when
   the chosen point has two passing points on each side (a number of
   ours, proposed in the report). Without the tuning: the sampling point
   is the reset's, which held at 30 MHz and not at 40.
7. **The first cached access** only after the chosen point reads the
   reference through the command side; every command bounded (100 000
   reads of SPI1_MEM_S_CMD): a setting that does not answer ends in a
   line and the crystal's rate, not in a silent chip.

**As built** (`ESP32P4_PSRAM_Tuning`, pure: the delay table, the bus
clock's word, the longest run, ESP-IDF's phase and point, our margin of
2, the MPLL's divider; `obj/esp32p4_psram_tuning_test`, 87 checks, in
`test/check.sh`; `ESP32P4_PSRAM.Try_Rate` and `Use_Rate` the registers,
`ESP32P4_PSRAM_Target.Rate` and `Fallback` the scenario's: the
emulator's the crystal, untuned, no command). Departures from the plan,
from the chip: **the device's mode registers are written from the
crystal** (20 MHz, as before) and the rate taken after; the reference
is also **written at the rate** and read back 100 times (ours: a rate
whose writes fail is not taken); **the MSPI's PHY is powered first**
(PMU_RF_PWC_REG 0x5011_515C bit 24 PMU_MSPI_PHY_XPD, `pmu_reg.h`; set by
ESP-IDF's `clk_ll_mpll_enable`; a power-down bit, not a regulator: read
`0x08000000`, written `0x09000000`); **the MPLL is started** (each write
of the analog bus, slave 0x63, as read on the chip: register 1 `0x31 ->
0x33` (IR_CAL_EXT_CAP 3), register 3 `0x50 -> 0x70` (DHREF 3), register 1
ENX_CAP 0 (unchanged), register 2 `0x99 -> 0xc1` (500 MHz), IR_CAL_RSTB
`0x33 -> 0x13 -> 0x33`, calibrated, register 2 `0xc1 -> 0x99` (400 MHz),
the reset again, calibrated: `mpll: up, register 2 0099, ana pll ctrl0
00000344`; LP_CLKRST_HP_CLK_CTRL read `0x1ffffffc`, bit 23 already set;
MSPI_CAL_STOP bit 9 and MSPI_CAL_END bit 8 of ANA_PLL_CTRL0 by the
fields' order of Register 12.47; ANA_CONF2 bit 9 the MSPI on I2C0,
Register 49.3).

**On the board, 2026-12-18** (e8/esp32p4-ram-speed; `ESP32P4_HOST=board
ports/esp32p4/build.sh psram`, `ports/esp32p4/board.sh -t 60 -u "psram:
done" --times obj/esp32p4/psram-board/psram.bin`). The scan of each rate
(a mark per point: `#` 100 reads of 100 equal, `-` none, a digit the
tens; points 0 .. 15 the DQS delayed 15 .. 0, 16 .. 30 the data 1 .. 15):

    scan 40 MHz (source 2 / 6 / 2, no dll, untuned): ... lost 1
    scan 40 MHz (source 2 / 1 / 12, no dll, tuned): points ############################### -> 15, margin
    scan 40 MHz (source 2 / 1 / 12, dll, tuned): points ############################7-- -> 13, margin
    scan 60 MHz (source 2 / 1 / 8, dll, tuned): points ############################--- -> 13, margin
    scan 80 MHz (source 2 / 1 / 6, no dll, tuned): points #########################4----- -> 12, margin
    scan 80 MHz (source 2 / 1 / 6, dll, tuned): points ############################--- -> 13, margin
    scan 100 MHz (source 1 / 1 / 4, dll, tuned): points ############################--- -> 13, margin, written 100
    scan 200 MHz (source 1 / 1 / 2, dll, tuned): points ----#######################---- -> 15, margin, written 100

What fell: **the 40 MHz hang was the SPLL / 6 as the core with the bus
divided by 2**, not the missing tuning: the same 40 MHz from the SPLL
undivided and the bus by 12 passes every point without the DLL, and the
master's setting, probed by the command side, ends in a command not
ended (`lost 1`), bounded. **The DLL needs the MSPI's PHY powered, not a
faster core**: without PMU_MSPI_PHY_XPD every read with the DLL on hung
at every rate (`lost 35`); with it, the DLL works from 40 MHz. **The bus
divided by 2 from the SPLL** (cores of 160 and 240 MHz) gives wrong data
at 80 and 120 MHz with or without the DLL, and **120 MHz from the SPLL
by 4 reads the device's address 0** (`read 0x5a6b7c8d`, the echo word):
the MPLL's 400 MHz gives 100 by 4 and 200 by 2. **At 200 MHz** (the
latency codes of 200: MR0 read 4, MR4 write 1, dummies 26 and 12) the
scan, the writes of the command side and 4 KB through the uncached view
pass, and the cached view's 32 MB do not (`difference at 0x48000030
wrote 0x48000030 read 0x48004800`: from the 13th word of a line, each
16-bit beat the upper half): the cache's bursts at 200 MHz are left
(B11561). **The rate built in: 100 MHz** (the MPLL / 4, the DLL, the
codes of 80 MHz), the memory test from three cold starts
(`rst:0x1 (POWERON)` each):

    psram: bus 100 MHz taken for the test: phases #### -> 0, points ############################--- -> 13, margin, lost 0, written 100
    psram: 33554432 B through 0x48000000, 0 differences
    psram: done, 0 differences

(three times; the address pattern written in 2044 ms and read in 3250
ms, the core on the crystal; uncached 11 744 ms). Its window is points
0 .. 27 at 100 MHz, the chosen 13 with thirteen on one side and
fourteen on the other.

**200 MHz: the fault found at its cause, on the chip, 2026-12-19**
(e8/esp32p4-ram-200). The probe (`PSRAM_Map`, the psram program's
variants `map`, `mapfast`, `box`, `soak`, `box200`, `soak200`; `supply`
and `supplybox` only with the package e8/esp32p4-supply's
`ports/esp32p4/supply`): the word at the device's offset O is
`ESP32P4_PSRAM_Tuning.Pattern_Word (O)`, every byte of an aligned 256 B
block distinct, each 16-bit beat naming the beat it belongs to; a check
prints a map of each first wrong line (per beat its distance in bytes
from where its value belongs) and the counts by byte in the line, by
line in a 2 KB page and by distance. What the chip showed:

1. **The read is right, the cache's write is wrong.** Written through
   the cache at 100 MHz and read at 200 MHz through the cache, the
   uncached view and the command side (64 B a command): 0 of 16 384
   lines differ in each. Written through the cache at 200 MHz: every
   line differs, read by all three paths and also at 100 MHz alike:
   `map ... 0x00100000: 0:+12106 1:+7666 ... 6:+12106 7:-14 8:-14 ...
   31:-14`, beats 7 .. 31 hold the beat 14 bytes (7 beats) before
   them, beats 0 .. 6 bytes from no neighbour: the write burst lands
   seven edges late. Written by the command side at 200 MHz (the same
   12 dummy edges): 0 differ.
2. **By the rate, the core on the ROM's crystal** (codes of 200 MHz at
   every rate, the MPLL's other dividers): 100 (MPLL 200 / 2 and 400 /
   4), 120, 140 MHz 0 lines; 150 MHz every line by -6, 160 by -8, 200 by
   -14; 180 MHz the cache's write never ended (`rst:0x10
   (CHIP_LP_WDT_RESET)`, the RTC watchdog of 20 s). A cliff in each
   rate (every line, the same bytes, the same counts in every boot),
   a shift that grows with the rate.
3. **The cache's write dummy** (`Cache_Write_Dummy`) at 200 MHz: 12 ->
   -14, 10 -> -12, 8 -> -8, 6 -> -4, below 6 a restart: never 0.
4. **The cause: the memory clock.** The same program with
   `ESP32P4_CPU_Clock.Start` first (the core at 320 MHz, the memory
   clock at 80 MHz, variant `mapfast`): 0 lines at every rate from 100
   to 200 MHz including 180, the write dummy 12 exact (10 -> +4, 8 ->
   +8, 6 -> +12: one cycle per two edges). With the core on the 40 MHz
   crystal the cache's side cannot feed the write burst; the round's
   earlier "fails through the cache" came from the psram program, which
   tested with the core on the crystal. The supply switched to the
   DC/DC (e8/esp32p4-supply's `ESP32P4_Supply_Chip.Switch`, variant
   `supply`, core on the crystal) changes nothing: the same -6, -8, -14.
5. **As the box starts at 200 MHz** (variant `box200`: CPU_Clock, the
   clock, one `Start` with one `Use_Rate` asked 200 MHz, the fallback as
   built): `box: bus 200 MHz, phase 0, points ----#######################----
   -> 15, margin`, ten passes of the 32 MB through the cache and one
   uncached, `probe: done, 369098752 B read, 0 B differ`, three cold
   starts (`rst:0x1 (POWERON)`).
6. **A scan right after another at the same rate failed at every
   point** when the controller was not reset between them (the second
   `Use_Rate` fell to the crystal's 20 MHz silently): `Try_Rate` now
   resets the controller and writes the latency codes at every rate.
7. **The soak at 200 MHz** (variant `soak200`, nine minutes): `soak:
   540 s, passes 207, 6945767424 B read, 0 B differ`; the scan at its
   end found no point because the soak had overwritten the scan's
   reference at the device's 0x80 (an omission of the probe, not of
   the memory: `written 100`).
8. **100 MHz, the rate built in, as the box starts** (variant `box`):
   `box: bus 100 MHz, phase 0, points ###########################----
   -> 13, margin`, `probe: done, 369098752 B read, 0 B differ`; after
   the supply's switch (variant `supplybox`) `points
   #############################-- -> 14`, 369 098 752 B, 0 differ.
   The fault of 200 MHz is a cliff that needs a slow memory clock: at
   100 MHz it is absent at either memory clock (0 lines with the core on
   the crystal too), not rarer.

**The memory clock's bound, on the chip, 2026-12-20**
(e8/esp32p4-ram-built; the psram program's variants `rb20`, `rb27`,
`rb32`, `rb40`, `rb80`, `rb107`, `PSRAM_Map.Slip_Table`: each run first
on the ROM's tree, the control, then after `ESP32P4_CPU_Clock.Start
(320, M)`, the memory clock read back from the dividers by
`ESP32P4_CPU_Clock.Mem_MHz`). **The ROM leaves the memory clock at 20
MHz, not 40**: the crystal's 40 MHz by the reset's divisor 2 (read back
`core 40 MHz, memory clock 20 MHz`; ESP-IDF's `rtc_clk.c`,
`rtc_clk_cpu_freq_to_xtal`: "power-on reset configuration (40 - 20 - 20
- 10)"). **The slip follows the bus over the memory clock, not the core
nor the memory clock alone**: with the core at 320 MHz and the memory
clock at 20 MHz the cache's writes slip as on the crystal (200, 160, 150
MHz every line of the 32 MB, 140 and 100 none); at 26.7 MHz 200 slips
(every line, 3 beats held) and 160 does not; at 32, 40, 80 and 106.7 MHz
none of 200, 160, 150, 140, 100 slips. Clean up to a ratio of 7.0
(140 / 20), slipping from 7.5 (150 / 20, 200 / 26.7). Neither the manual
nor ESP-IDF names a ratio; ESP-IDF never runs the PSRAM below a memory
clock of 100 MHz (its bootloader of v5.5.4 puts the core at 100 MHz from
the CPLL, `bootloader_clock_configure`, memory divisor 1, before the
application's `esp_psram_init`). **Built**: `ESP32P4_PSRAM_Target.Rate`
200 MHz (the MPLL's 400 by 2, the DLL, the codes of 200 MHz, the scan's
margin 2, the fallback as before); `ESP32P4_PSRAM.Use_Rate` guards every
rate by `ESP32P4_PSRAM_Tuning.Guarded`: the bus at most
`Max_Bus_Per_Mem` (4, ours, the user's to confirm) times the memory
clock read from the chip, else the next rate down that it carries
(100 MHz, the fallback's 30, the crystal's 20) with a line
(`psram: rate asked 200 MHz refused, 30 MHz tried: the memory clock 20
MHz carries a bus of at most 80 MHz`, the psram program as it ships,
the core on the crystal); `Rate_Taken` from the MPLL as set
(`MHz_At`); the box's line `display: PSRAM up, 33554432 B, echo
0x5a6b7c8d, bus asked 200 MHz, taken 200 MHz, window 4 .. 26, point
15, margin`, and a fallback of the scan a line of its own. As the box
starts (variant `rbbox`, three cold starts): `psram: 33554432 B through
0x48000000, 0 differences`, `psram: done, 0 differences`; its control
(variant `rbfault`: the core on the crystal, the guard overridden by
`ESP32P4_PSRAM.Unguarded`): `25166851 differences`.

## The display (ports/esp32p4/dsi)

The plan of the driver, from [TRM] chapter 44 (pp. 2633-2722), its
clocks in chapter 12 and the VDMA of chapter 7; the panel's side from
[IDF-LCD]; what the emulator models from [EE] and the messages of its
binary (`strings`: `src/periph/video/mipi_dsi.rs`).

**The blocks between a frame in memory and the glass** (Figure 44.3-1):
the frame in memory; the **VDMA** (chapter 7, the DesignWare AXI DMA at
0x5008_1000, `DR_REG_DMAC_BASE` of [IDF] `reg_base.h`; its hardware
handshake with the bridge) reads it as blocks; the **DSI bridge**
(0x500A_0800, `DR_REG_DSI_BRG_BASE`: not in [TRM] Table 9.3-2, which
gives the host's 4 KB window only) turns the bytes into a DPI stream
of `DSI_DPI_CLK` with its own timing; the **DSI host** (0x500A_0000,
a Synopsys DesignWare host by its registers) packs the stream and the
generic commands into DSI packets; the **D-PHY** (two data lanes and a
clock lane; its PLL makes `TX_HS_CLK` from `DSI_DPHY_PLL_REFCLK`,
configured by test codes through `DSI_HOST_PHY_TST_CTRL0/1`, the
interface of 43.5.3.1); its supply VDD_MIPI_DPHY from the chip's LDO
VO3 (2.5 V from memory; ESP-IDF sets it through its LDO driver: the
PMU's registers not read).

| Step | Registers | Source |
|---|---|---|
| clocks | HP_SYS_CLKRST_PERI_CLK_CTRL02 [31:30] DPHY_CLK_SRC_SEL (the configuration clock: PLL_F20M); PERI_CLK_CTRL03: [0] DSI_DPHY_CFG_CLK_EN, [1] PLL_REFCLK_EN, [6:5] DPICLK_SRC_SEL, [7] DPICLK_EN, [15:8] DPICLK_DIV_NUM, [18:16] PLL_REFCLK_SRC_SEL, [26:19] PLL_REFCLK_DIV_NUM; SOC_CLK_CTRL1 DSI_SYS_CLK_EN, GDMA_CPU_CLK_EN (the VDMA's bus clock) | Registers 12.7, 12.15, 12.16 (drawings read, p. 1119, 1121); Figure 44.4-11 |
| bridge | CLK_EN, the colour (PIXEL_TYPE: RGB888 in, RGB888 out), the DPI timing (DPI_H/V_CFG0/1 in DPI clocks and lines, DPI_CONFIG_UPDATE), RAW_NUM_CFG (the frame's size), DMA_REQ_CFG (burst), DMA_FLOW_CTRL 0 (the VDMA the flow controller), RAW_BUF_ALMOST_EMPTY_THRD = 1024 - burst, DPI_MISC_CONFIG.dpi_en, EN.dsi_en | 44.6.1, 44.4.4, Registers 44.1-44.26 (the fields' places: [IDF] `mipi_dsi_bridge_struct.h`, the drawings not read) |
| D-PHY | PHY_RSTZ 0, TESTCLR pulse; test code 0x44 hsfreqrange (Table 44.4-4), 0x17 N - 1, 0x18 M - 1 in two sets, 0x19 bits 5 and 4, 0x10 / 0x11 / 0x12 VCO range, charge pump and filter (Table 44.4-7); CLKMGR_CFG TO_CLK_DIVISION (TX_ESC_CLK at most 20 MHz); PHY_RSTZ shutdownz, rstz, enableclk; PHY_STATUS lock, stop states of lanes 0 and 1 | 44.6.2, 44.4.3.2, 44.4.3.3 |
| host | PWR_UP 0; PHY_IF_CFG two lanes; the video timing in lane byte clocks (VID_HSA/HBP/HLINE_TIME) and lines; DPI_COLOR_CODING 24 bits; VID_MODE_CFG (burst), VID_PKT_SIZE; CMD_MODE_CFG low power; LPCLK_CTRL; PWR_UP 1 | 44.6.3, 44.4.2.1 |
| panel's commands | GEN_PLD_DATA then GEN_HDR (DCS short write 0x05 / 0x15, long write 0x39), CMD_PKT_STATUS polled | 44.6.6, 44.4.2.2 |
| video | MODE_CFG video; the VDMA's channel on the frame; the bridge enabled | 44.6.4, chapter 7 |

**The panel's side.** The initialisation of the ILI9881C and the timings
of a 720 x 1280 panel: [IDF-LCD] (`esp_lcd_ili9881c.c` and `.h` of the
maker's repository, whose SPDX line says Apache-2.0, Espressif's 2024: not
MIT as this file said before): the default vendor table (pages 3, 4, 1
and 0 of the controller, 0x11 then 150 ms, 0x29 then 20 ms), the driver's
own commands before it (page 1, register 0xB7 = 0x03 for two lanes, page
0, 0x11 and 120 ms, 0x36 = 0, 0x3A = 0x77 for 24 bits) and
`ILI9881C_720_1280_PANEL_60HZ_DPI_CONFIG`: an 80 MHz pixel clock, HSA 50,
HBP 239, HFP 33, VSA 30, VBP 20, VFP 2 (57.6 Hz by its own sum), two
lanes at 1000 Mbit/s. **Whether these are the 7-DSI-TOUCH-A's**: not
found (the table is the component's default; the maker's demo for this
panel was not read): the board shows it (B10680).

**Where the panel's frame lives.** 720 x 1280 at 24 bits is 2 764 800 B,
more than the L2MEM (768 KB): the PSRAM, at 0x4800_0000 through its MMU
(entry n for 0x4800_0000 + n x 64 KB: 43 entries; the registers
SPI_MEM_S_MMU_ITEM_INDEX / CONTENT of the PSRAM's MSPI at 0x5008_E000,
valid bit 11, by [IDF]; [TRM] 9.3.3 has no registers, B10682). The
VDMA reaches the PSRAM (9.3, "external RAM" among the VDMA masters'
ranges). The PSRAM's controller (its bring-up and calibration) is a
driver of its own and undocumented: **the emulator gives the memory at
once** (zero-initialised, its MMU modelled: "MMU entry[n] maps PSRAM
page" among its messages), the board needs it (B10764). The bridge cannot
take the DMI's own frame (640 x 480, a byte a pixel): it has no palette
(its input types are RGB888, RGB666, RGB565, YUV and grey, Table 44.4-1)
and neither turns nor enlarges, and the panel is in video mode, which
asks a line every 13.5 us; a ring of lines refilled by the core would
hold the core for the whole scan, and the emulator refuses a frame over
more than one descriptor. So the frame is whole in the PSRAM, refilled
by `ESP32P4_Panel.Panel_Line` after a Render (the border once).
**The byte order of a row** (Table 44.4-1, RGB888): blue at Addr + 0,
green at + 1, red at + 2: the emulator's order; `Panel_Line` writes red
first and is the one to change.

**What the emulator models** (its guide and its messages): the host and
the bridge for the SDK's path, the commands of the generic interface
handed to a co-simulated panel as they were sent (a read answered with
zeros), the PLL's lock after a time ("PHY_STATUS read before the PLL can
lock"), the DPI stream only with `PERI_CLK_CTRL03.mipi_dsi_dpiclk_en`,
`DSI_BRG_EN.dsi_en`, `DPI_MISC_CONFIG.dpi_en` latched by
`DPI_CONFIG_UPDATE`, a non-empty timing, the VDMA clocked and enabled
and one of its channels with a block loaded for the bridge, at 60 Hz
whatever the DPI clock; no panel (nothing interpreted). So a test there
shows the order of our registers, the commands as the host sent them and
the frame's bytes as the bridge reads them; the D-PHY's timing, the
panel's answers, the backlight and the colours on the glass are the
board's.

**As built** (`ports/esp32p4/dsi`, `build.sh dsi`, `run.sh dsi`):
`ESP32P4_DSI_Timing` is the arithmetic, tested on the host by
`obj/esp32p4_dsi_test` (in `test/check.sh`): from the 40 MHz crystal
N 2 and M 50 for 1000 Mbit/s (a valid PLL for every rate from 80 to
1500 Mbit/s), hsfreqrange 0x2A, the VCO's band 101 / 0111 / 010000, the
escape divider 7, HSA 78, HBP 373 and HLINE 1628 lane byte clocks, the
frame 345 600 words of 64 bits, the DCS packets. `ESP32P4_DSI` the
registers, `ESP32P4_VDMA` the PSRAM's MMU entries and one VDMA channel
(single contiguous blocks, given again after each frame), `ILI9881C_Init`
the sequence (203 commands, 415 bytes, delays of 120, 150 and 20 ms),
`ESP32P4_DSI_Picture` the frame (`Panel_Line` into the PSRAM).
`ESP32P4_Panel.Panel_Line` now writes blue first (Table 44.4-1).
**Under the emulator** (`run.sh dsi`, 2 to 3 s after the builds; it
opens the co-simulation bus on 127.0.0.1:15002, `ESP_DSI_PORT`, for as
long as that emulator runs, `EMU_TIME_DSI` 60 s at most): the D-PHY's
PLL locked and the clock and data lanes in stop state (PHY_STATUS
0x1FD), the host's version 0x3134312A; the 203 commands received by our
co-simulated panel (`tools/dsi_panel.py`) equal to the sequence, the
short writes as their two data bytes, the long ones as their payload; a
720 x 1280 BGR888 stream announced, and its first frame equal, byte for
byte, to the test picture (`Pattern_Index`, twelve colours in bands)
drawn on the host through `Panel_Line` (`esp32p4_dsi_test --frame`):
the byte order of a row, the PSRAM's MMU entries, the VDMA's block and
the bridge's timing are as the model reads them. The DMI's own picture
on that frame is the program of `ports/esp32p4/picture` (below); the
bring-up, the drawing and the stream are `ESP32P4_Display`, shared by
both programs. **The board's**
(B10680): the LDO VO3, the D-PHY's timing and lanes, the PLL's lock on
the chip, the clocks' divisors (DIV_NUM + 1 from memory), the panel's
answers and whether the default sequence and timings are the
7-DSI-TOUCH-A's, the PSRAM's controller (B10764), the VDMA's permissions
(PMS_DMA, 7.7.1, as the ROM leaves them), the cache over the frame
(settled on 2026-12-20: written back after every draw and update, "The
core's caches over the panel's frame" below), the
backlight over I2C, the colours on the glass; and every register field
whose place was put from memory on the DesignWare layout (the manual
lists the fields without widths; each marked where it is written): of
the DSI host, N_LANES [1:0] and PHY_STOP_WAIT_TIME [15:8] of
PHY_IF_CFG, the colour code 5 of DPI_COLOR_CODING, the low-power bits
[19:8] and the maximum read size [24] of CMD_MODE_CFG, the halves [9:0]
and [25:16] of PHY_TMR_LPCLK_CFG and PHY_TMR_CFG, [14:0] of
PHY_TMR_RD_CFG, TX_ESC_CLK_DIVISION [7:0] and TO_CLK_DIVISION [15:8] of
CLKMGR_CFG, SHUTDOWNZ, RSTZ and ENABLECLK [2:0] of PHY_RSTZ, the lock
[0] and the stop states [2], [4], [7] of PHY_STATUS, TESTCLR [0],
TESTCLK [1], TESTDIN [7:0] and TESTEN [16] of the test interface, the
command FIFO's bits [3:0] of CMD_PKT_STATUS, every other value a field
from bit 0; of the VDMA (`ESP32P4_VDMA.Start_Frame`), every field:
DMAC_EN and INT_EN of DMAC_CFG, TT_FC [2:0], HS_SEL_SRC [3], HS_SEL_DST
[4] and DST_PER [15:12] of CH1_CFG, DINC [6], SRC_TR_WIDTH [10:8],
DST_TR_WIDTH [13:11], SRC_MSIZE [17:14] and DST_MSIZE [21:18] of CH1_CTL,
IOC_BLKTFR [58], CH1_EN [0] with its write enable [8], the block's done
bit [0] of CH1_INTSTATUS.

**On the board, 2026-12-18** (e8/esp32p4-display; `ESP32P4_HOST=board
ports/esp32p4/build.sh dsi`, then `ports/esp32p4/board.sh -t 9 --times
obj/esp32p4/dsi-board/dsi.bin`; **no panel attached**: the i2c scan
answered by 0x18 alone). The start is one for every program that shows a
picture, `ESP32P4_Display.Prepare` then `Start_Panel` (under the
emulator: "under the emulator" above, unchanged but for the order):
the core's clock (`ESP32P4_CPU_Clock`, 320 MHz) and the box's clock;
the PSRAM's supply VO2 and its controller (`ESP32P4_PSRAM.Start`, the
identity checked: a failure is a line and no display); the panel's
power over I2C when its microcontroller answers at 0x45
(`Start_Sequence` with its waits on the box's clock); **the D-PHY's
supply VO3**, then the DSI. VO3: **2460 mV**, dref 9, mul 6 from this
chip's eFuse trims (EFUSE_RD_MAC_SYS_3_REG 0x10a20136: LDO_VO3_K [13:6]
4, LDO_VO3_VOS [19:14] 8, LDO_VO3_C [25:20] 10, ESP-IDF master
`efuse_reg.h` lines about 928 to 948: K 979, Vos +5, C 1000 by
`ldo_ll_voltage_to_dref_mul`), PMU_EXT_LDO_P0_0P2A_ANA_REG 0x5011_51C4
`0xa0000000 -> 0x97000000` then PMU_EXT_LDO_P0_0P2A_REG 0x5011_51C0
`0x40200000 -> 0x40200180` (`pmu_reg.h`: DR_REG_PMU_BASE + 0x1c0,
0x1c4), approved by the coordinator for this code on this channel only;
the D-PHY's allowed supply is 2.25 .. 2.5 .. 2.75 V (ESP32-P4 Series
Datasheet pre-release v0.7, Table 5-2 "Recommended Operating
Conditions", printed page 89; absolute maximum 2.75 V, Table 5-1, page
88). The lines:

    display: clocks: lp hp clk ctrl 0x1ffffffd, ref clk ctrl0 0x02011309 ctrl1 0x58170503 ctrl2 0x00000115, core 320 MHz
    display: VO2 was ldo 0x40200000 ana 0xa0000000, written: read back ldo 0x40200180 ana 0x57000000; after 2 ms ldo 0x40200180 ana 0x57000000
    display: PSRAM up, 33554432 B, echo 0x5a6b7c8d
    display: no panel microcontroller at 0x45: the panel is not attached; the DSI started without a panel
    display: VO3 was ldo 0x40200000 ana 0xa0000000, written: read back ldo 0x40200180 ana 0x97000000; after 2 ms ldo 0x40200180 ana 0x97000000
    dsi: host OK, phy status 0x000015bd, host version 0x3134312a
    dsi: clocks peri ctrl02 0x00000000 ctrl03 0x000002a3, bridge version 0x20250109
    dsi: commands sent 203, bytes 415, OK
    dsi: after the commands cmd pkt status 0x00050015, int st0 0x00000000 st1 0x00000000
    dsi: video started, vdma status 0x00000000
    dsi: in 1000 ms 14 frames read, 57 vsyncs, 15 underruns; bridge fifo 0x00000000, vdma status 0x000545ff, vid pkt status 0x00000001

What they settle. **The DSI's clocks owe nothing to the core's PLL**:
DSI_DPHY_CFG_CLK is PLL_F20M (PERI_CLK_CTRL02 [31:30] 0, Register
12.15 p. 1120), DSI_DPHY_PLL_REFCLK the crystal undivided (CTRL03 [18:16]
0, [26:19] 0), DSI_DPI_CLK PLL_F240M / 3 (CTRL03 0x2A3: [6:5] 1, [15:8]
2, Register 12.16 p. 1122); PLL_F240M and PLL_F20M are divided from the
SPLL's 480 MHz (Figure 12.2-1), which the ROM leaves on (LP_CLKRST_HP_
CLK_CTRL 0x1ffffffd), by REF_CLK_CTRL0 [23:16] 1 and CTRL1 [23:16] 0x17:
**a divisor is DIV_NUM + 1** (480 / 2 = 240, 480 / 24 = 20), and the
DPI clock is 80 MHz: **57 to 58 vsyncs a second** (57.6 Hz by the
timing's sum). So no divider changed with the core at 320 MHz and the
APB at 80 MHz; `obj/esp32p4_dsi_test`'s arithmetic stands. The host's
version is the emulator's (0x3134312A, DesignWare 1.41). **PHY_STATUS
0x15BD**: the lock [0], the stop states of the clock lane [2] and of the
data lanes [4] and [7], with the ULPS-not-active bits [3], [5], [8],
[10], [12] high: the places put from memory hold. **CMD_PKT_STATUS
0x00050015** after the 203 commands: the command FIFO empty [0], the
write payload empty [2], the read payload empty [4], and [16], [18]
(the buffered command and payload FIFOs empty): the places hold. **The
VDMA**: a single block at both ends ends with its done status [0] while
CH1_EN stays set (the channel's status 0x545FF, 345 599 transfers of
345 600), so a second block was refused and the stream stopped after
one frame; **auto reloading at both ends** (CFG0 5: SRC_MULTBLK_TYPE
[1:0] and DST_MULTBLK_TYPE [3:2] 1, 7.5.4.2, as ESP-IDF's DPI panel
does; `ESP32P4_VDMA.Reload`), the done status cleared after each frame,
streams for as long as the program runs (under the emulator too). **The
frame's rate from the PSRAM**: the bridge's DPI runs at 57 to 58 Hz
whatever it is fed; the VDMA read 11 to 12 frames a second with the
PSRAM's bus at 20 MHz (about 32 MB/s) and 14 to 15 at 30 MHz (about 40
MB/s), with as many underruns as frames (Register 44.36 bit 0): the
picture is not steady (B11481). A DCS read without a panel is never
answered: the host stays busy (CMD_PKT_STATUS 0x55, GEN_RD_CMD_BUSY [6])
and no video follows, so the identity is read only when the panel's
microcontroller answered (B11480).

**The stream at the PSRAM's 100 MHz, on the board, 2026-12-18**
(e8/esp32p4-ram-speed; `board.sh -t 66 --times
obj/esp32p4/dsi-board/dsi.bin`, a minute): every line from 1810 ms to
65 810 ms `in 1000 ms 28` or `29 frames read, 57` or `58 vsyncs, 29
underruns` (80 MHz from the SPLL: the same 28 to 29; 30 MHz: 14 to 15):
**not steady**. The frames read doubled from 30 to 80 MHz and did not
move from 80 to 100: about 80 MB/s, half of the 160 the stream needs,
and above 80 MHz the bound is no longer the PSRAM's bus. The VDMA's
source bursts of 512 B (SRC_MSIZE 5) in place of 128 B read the same 29
(at 80 MHz; `ESP32P4_VDMA.Src_MSize` stays 3). What is left (B11562):
the clock of the path between the VDMA and the PSRAM's AXI port (the
box's MEM_CLK is 80 MHz with the core at 320: a candidate, not
measured), and the cache's bursts at 200 MHz (B11561). The picture
program at 100 MHz: the panel's frame drawn in about 134 ms (`739 ms
dsi: commands sent`, `873 ms picture: panel frame drawn`; 244 ms at 30
MHz), the dial's largest cycle `30 ms of the clock` (45 ms at 30 MHz);
the DMI's box: `PSRAM up` at 154 ms and its lost-link picture (`cycle
20 at 1719 ms ... the link lost`).

**The frame repeated without the core, and the cause of the lost
frames, on the chip, 2026-12-19** (e8/esp32p4-stream). [TRM] 7.5.4.2
(pp. 783-788) has four multi-block types (contiguous, auto reloading,
shadow registers, linked list); for auto reloading "VDMA does not
proceed to the next block transfer until software clears the
corresponding channel's block transfer complete interrupt", and the
suspension between blocks follows the done interrupt's three enables
(DMAC_INT_EN, the channel's status enable, IOC_BLKTFR). A linked list
item is written back with its valid bit 0 ("DMAC_CHn_SHADOWREG_OR_LLI_VALID
will be 0 after the LLI write-back operation"), so a list that points to
itself stands after one round. **ESP-IDF's DPI panel does not auto
reload** (the sentence above that it does was wrong): `esp_lcd_panel_dpi.c`
(master and v5.5.4) gives one linked-list item, valid and last, and
enables the channel again from `mipi_dsi_dma_trans_done_cb`, the
full-transfer-done interrupt of every frame, with 5 outstanding source
reads, 2 destination ones, bursts of 512 and 256 items, priority 1.
Ours (`ESP32P4_VDMA_Plan`): auto reloading at both ends with
**IOC_BLKTFR 0 and the completions' status enables 0** (`No_Status`,
`Self_Settings`, the default of both hosts): the channel repeats the
frame by itself. On the chip, 60 MHz, the dsi variants `repeat` and
`selfrun`, the AXI monitor's windows of the VDMA's reads one second
after each step's start: the core clearing each frame (`By_Core`) 432
frames for 432 vsyncs and windows `0x600 0x550`, left alone `windows
0x0 0x0 0x0 0x0`, status 0x545FF, intstatus 0x11 (stalled at the
frame's end); `No_Signal` (DMAC_INT_EN 0) stalls the same; `No_Status`
left alone from the start `windows 0x600 0x150 0x600 0x630` and ten
seconds later `0x600 0x600 0x610 0x648`, `432 vsyncs, 0 underruns`. The
emulator takes it (`run.sh` green in its nine modes). A frame is not
counted by the VDMA then (no status; CH1_STATUS0 holds the last block's
size): the stream is judged by its figure (below). **The bridge
counts no underrun while the VDMA stands** (10 s stalled: `0
underruns`): an underrun marks a frame begun and starved. **The cause of
the lost frames is the memory clock**, not the core's restart of the
block and not the supply: at a pixel clock of 80 MHz with the channel
repeating by itself, 30 s: memory clock 80 MHz `1729 vsyncs, 865
underruns` (variant `osr80`), memory clock 106 MHz with the supply as
the ROM leaves it `1729 vsyncs, 0 underruns` (`mem107`), the supply
switched and 160 MHz `1729 vsyncs, 0 underruns` (`switch80`). The box
at 60 MHz, 70 s, memory clock 80: `stream at 70005 ms, frames 0 vsyncs
2990 underruns 1383`; memory clock 106 (`ESP32P4_TEST=mem107 build.sh
link`): `stream at 70041 ms, frames 0 vsyncs 2993 underruns 1` (the one
in the first 10 s): the core's own traffic to the PSRAM and the
VDMA's reads, one outstanding read of 35 cycles each, share the
memory clock's path. A channel disabled while it runs ends only when
the bridge took its data (7.5.7.2): restarting a running channel with
other settings left it standing (CH1_EN held, nothing read), so each
setting is tried from the stream's start.

**The stream's figure, on the chip, 2026-12-20** (e8/esp32p4-figure).
[TRM] Register 7.8 (p. 804): DMAC_CHn_SAR0 "is updated after each source
transfer". Read by the core while the channel repeats by itself it
moves through the frame (`selfrun`, samples about 10 ms apart: `sar
0x481c5f00`, `0x48202a80`, `0x48004780`, `0x4810bb00`, `0x4821d000`;
CH1_STATUS0 `0x000545ff` and STATUS1 `0x00000000` in every one), and
when the channel waits for the core it stands at the frame's start
(`repeat`, phases 2 and 4 unserved: `sar 0x48000000` and `0x48000200`
in every sample; the bridge's RAW_BUF_DEPTH, Register 44.31, 0 there and
0x2FE to 0x310 running). `ESP32P4_VDMA_Plan.Sample` counts it:
**a frame read** when the address fell (auto reloading put it back),
a sample that **stood** when it did not move; `ESP32P4_Display` samples
it every 5 ms at most from `Serve` and `Measure`, and `Streaming` is
the channel enabled and the address moved in one of the last 20 samples
(100 ms: a proposal). The pair: `selfrun` `phase 1 in 10 s 433 frames
read, 0 stood, 432 vsyncs, 0 underruns`; `repeat` `phase 2 in 10 s 0
frames read, 2000 stood, 432 vsyncs, 0 underruns` (served, phase 1:
`432 frames read, 2 stood, 432 vsyncs`). The AXI monitor read nothing at
80 MHz again (`mem107`: counters `0xffff0000`, windows 0) and is not
the figure. **The emulator does not move the address** (`0x48000000`
throughout): there `Streaming` is the channel enabled
(`ESP32P4_PSRAM_Target.On_Chip`), and `run.sh dsi` shows the repeat by
the picture instead: the stream starts on the black frame, the test
picture is drawn a second later, and the co-simulated panel, sent only
the rows that change, must show it (`--last`: two frames or more; with
the channel stopped before the picture it fails). The rates by the
figure, 30 s at a pixel clock of 80 MHz unless said (the variants as
round 116 built them):

| variant | core / memory clock, supply, PSRAM bus | frames read | vsyncs | underruns | stood |
|---|---|---|---|---|---|
| `selfrun` (60 MHz, 10 s) | 320 / 80, the ROM's, 100 | 433 | 432 | 0 | 0 |
| `osr80` | 320 / 80, the ROM's, 100 | 864 | 1729 | 865 | 2025 |
| `mem107` | 320 / 106, the ROM's, 100 | 1729 | 1729 | 0 | 0 |
| `switch80` | 320 / 160, switched, 100 | 1729 | 1729 | 0 | 0 |
| `switch400` | 400 / 200, switched, 100 | 1729 | 1729 | 0 | 0 |
| `ram200` | 320 / 80, the ROM's, 200 asked | 1730 | 1729 | 0 | 0 |
| `ram200s` | 320 / 160, switched, 200 asked | 1730 | 1729 | 0 | 0 |

So at 80 MHz every vertical sync has its frame read with a memory clock
of 106 MHz or more, and with the PSRAM's bus at 200 MHz even at a memory
clock of 80 (the rate taken is not printed: B11701); at 80 / 80 with the
bus at 100 the stream runs starved, a frame read for every second sync,
the channel standing a third of the samples a few in a row, never 100 ms.

**The box's stream** (`link` as shipped: the core 320, the memory clock
80, the pixel clock 60 MHz; 70 s): `stream at 70005 ms, frames read
2801 stood 741 longest 4 vsyncs 2991 underruns 1383`: it runs, starved
(an underrun in 46 % of the frames, the channel standing at most four
samples in a row; the frames read are fewer than were, the loop drawing
between samples), and no `stream stands` line came. The box prints
`frames_read` and `stood` in its statistics line, and `stream stands,
source ...` (or `moves again`) once when `Streaming` changes; nothing
else is done about it (B11601).

**The host's colour bars** (B11560): `ESP32P4_TEST=bars
ESP32P4_HOST=board ports/esp32p4/build.sh dsi`, a test variant, never
the shipped program (`variant/bars`: `ESP32P4_DSI.Show_Pattern` after
the stream's start, held for the run): VID_MODE_CFG (Register 44.49)
VPG_EN [16] 1, VPG_MODE [20] 0 the colour bars, VPG_ORIENTATION [24] 0
(vertical in the panel's own portrait frame); the bars of 44.4.2.3.1:
white, yellow, cyan, green, magenta, red, blue, black. On the chip:
`vid mode cfg 0x0001bf02`. On the glass (the user's eyes, 2026-12-18,
the coordinator's temporary build): horizontal bars with white at the
bottom, the panel held landscape.

**The panel's table and mode** (e8/esp32p4-display, read as documentation):
the Raspberry Pi kernel's `panel-waveshare-dsi-v2.c` (rpi-6.12.y,
GPL-2.0) maps "waveshare,7.0-dsi-touch-a" to `ws_panel_7_inch_a_desc`:
two lanes, RGB888, video with HSE, LPM and a **non-continuous** clock,
the mode 83 333 kHz, HFP 120, HSA 100, HBP 100 (htotal 1040), VFP 10,
VSA 10, VBP 10 (vtotal 1310), 61.2 Hz, and its own table
`ws_panel_7_a_init` (198 entries: pages 3, 4, 1 of the ILI9881C, page 0
with 0x3A 0x77, 0x36 0x00, 0x35 0x00, then 0x11, 120 ms, 0x29, 60 ms;
no 0xB7). `esp_lcd_ili9881c` (Apache-2.0) has its default table (203
commands, 0xB7 for two lanes) and 80 MHz, 57.6 Hz, for no panel by name.
**Taken: the Raspberry Pi's, being the maker's for this product by its
name**; not yet carried over (the 198 entries as data with their
attribution, the lane rate above 1000 Mbit/s that 83.33 MHz x 24 bits
over two lanes needs, the clock lane's mode): B11482. Until then the
programs send `esp_lcd_ili9881c`'s table.

**The dsi program's code in flash** (2026-12-20): the program and its
test variants outgrew the 64 KB of L2MEM the ROM loads (the default
64 096 B, `osr80` over by 3 600 B: `region LOADER overflowed`), so it
takes the start and the memory map of `ports/esp32p4/dmi` as the picture
and the box do: the code and the constants executed in place from flash
at 0x4001_0000 (`dsi.xip` for flash offset 0x10000, 67 424 B for the
default, 74 512 B for `osr80`), only the start and the variables'
initial values in the loaded image (`dsi.bin`, 1 232 B). A run on the
chip names both files: `ESP32P4_HOST=board ports/esp32p4/build.sh dsi`,
then `ports/esp32p4/board.sh -t 20 -u "dsi: done"
obj/esp32p4/dsi-board/dsi.bin obj/esp32p4/dsi-board/dsi.xip` (the
commands above with `dsi.bin` alone are those of their day). On the
chip from flash: `1045 ms dsi: video started`, `2055 ms dsi: in 1000
ms 42 frames read, 4 stood ( 4 in a row), 43 vsyncs, 0 underruns`.
**Every variant of every board program builds** by
`ports/esp32p4/build_all.sh` (124 builds, both hosts, 158 s on this
machine: not in `test/check.sh`; a program's name limits it,
`build_all.sh dsi`); `build.sh` compiles everything again when the
variant or the host differs from the last build in that directory.

**The pixel clock at 80 MHz, on the chip, 2026-12-20** (the PSRAM's bus
at 200 MHz, the core 320 and the memory clock 80 unless said; the
figure of `ESP32P4_Display.Measure`, frames read by the VDMA's source
address against the bridge's vertical syncs). The dsi program at 80
MHz (`pix80`; the same as `Kit_Panel` at 80, three cold starts): `dsi:
in the minute to second 60 3464 frames read, 3 stood ( 3 in a row),
3457 vsyncs, 0 underruns`, the three stood in the first second after
the stream's start (`56 frames read, 3 stood ( 3 in a row), 57 vsyncs`,
the same at 60 MHz), every later second `58 frames read, 0 stood`. The
control `pix100` (the bus held at 100 MHz) reads starved: `28 frames
read, 71 stood ( 3 in a row), 57 vsyncs, 29 underruns` in every second
of 32. `pix400` (switched, 400 / 200 / 200 / 100): 31 seconds of `57`
or `58 frames read, 0 stood ( 0 in a row)`, 0 underruns. The picture
program at 80 MHz (`pix80`; three cold starts, the digest `1e2b7b3d...`
and the dial's 20 cycles as at 60): `picture: in 10 s 577 frames read, 0
stood ( 0 in a row), 577 vsyncs, 0 underruns`. **The box does not keep
up at 80 MHz** (`link` at 80 MHz, 70 s): `stream at 70049 ms, frames
read 2352 stood 745 longest 3 vsyncs 3983 underruns 1312`, an underrun
in a third of the frames; with the memory clock at 106 MHz (`link`
variant `mem107`, 30 s) `frames read 1101 stood 0 longest 0 vsyncs 1685
underruns 0` (the box's loop samples the figure between its draws, so
its frames read count fewer than were read: the stood samples and the
underruns are its figure). So `Kit_Panel` stayed at 60 MHz (43.2 Hz)
until the box kept up (B11850). **With the box's clocks at 400 / 200 /
200 / 100 MHz it does** (2026-12-20, `link` with `Kit_Panel` at 80 MHz,
70 s, one `rst:` line): `stream at 70024 ms, frames read 3988 stood 0
longest 0 vsyncs 3994 underruns 0`. **`Kit_Panel` is at 80 MHz, 57.6 Hz,
since then** (the user's decision of 2026-12-20: back to 80 MHz once the
clocks are nominal and a figure sees a standing stream); the variants
`pix80` now equal the default, `pix100` keeps the starved control (`28
frames read, 72 stood ( 3 in a row), 57 vsyncs, 29 underruns` a second).
Nobody has looked at the panel at this rate with the box's or the
picture's program yet.

## The DMI's picture on the panel (ports/esp32p4/picture)

**The panel's rate, on the board, 2026-12-18** (the PSRAM's bus at
100 MHz): at the maker's pixel clock of 80 MHz (57.6 Hz) the frame's
supply from the PSRAM does not keep up: every second frame starves (29
frames read of 58 vertical syncs, 29 underruns; on the glass blue with a
flickering strip). ESP-IDF's DMA burst sizes for its DPI panel
(`esp_lcd_panel_dpi.c`, master: 512 items at the source, 256 at the
destination) changed nothing. With the pixel clock lowered the stream is
clean: 30, 40, 48 and **60 MHz** each gave a frame for every vertical
sync and no underrun (60 MHz, a minute's run: 431 frames, 432 syncs, 0
underruns in its ten one-second lines). `ESP32P4_DSI_Timing.Kit_Panel`
was set to 60 MHz then, **43.2 Hz** (80 MHz, 57.6 Hz, since 2026-12-20:
below), with the maker's porches; the DMI's cycle
is 50 ms, so every picture of the DMI is shown at least twice. **On the
glass (the user, the same evening): the DMI's `planning_fs` steady, the
colours right, the right way up, not mirrored**: the byte order of a
row, the quarter turn and the 3:2 placement hold on the panel.
After `picture: done` the program serves the stream and prints its
figure every 10 s (2026-12-20, 60 MHz: `picture: in 10 s 432 frames
read, 0 stood ( 0 in a row), 432 vsyncs, 0 underruns`); its variant
`pix80` runs the panel at 80 MHz (`ESP32P4_Picture_Pixel`).

`ESP32P4_Picture_Main` joins the two programs: the DMI renders
`planning_fs` as `ports/esp32p4/dmi`'s program does (its start, its
SHA-256 and its memory map: the code and the constants from flash at
0x4001_0000, the variables and the DMI's frame, 332 144 B of `.bss`, and
the 32 KB stack in L2MEM from 0x4FF4_0000), prints the DMI frame's
digest, brings the panel up and sends its sequence (`ESP32P4_Display`),
draws the DMI's frame into the panel's frame in the PSRAM
(`ESP32P4_Display.Draw`: every panel line by `ESP32P4_Panel.Panel_Line`,
3:2, turned clockwise) and streams it through the VDMA. Its project is a
list of the other programs' directories with their mains excluded, and
the memory map is `ports/esp32p4/dmi`'s: no file of its own but the main.

`run.sh picture` (3 s after the builds; the co-simulation bus on
127.0.0.1:15002, `ESP_DSI_PORT`, as the dsi mode's): the DMI's digest
equal to `test/golden/planning_fs.sha256`; the 203 commands as in the
dsi mode; **the 720 x 1280 frame the co-simulated panel received equal,
byte for byte, to the host's picture of the golden frame**: the host's
DMI frame is `test/golden/planning_fs.actual` (`DUMP=1 obj/dmi_test`,
checked against the golden digest), its panel picture
`obj/esp32p4_panel_test --pictures` (`panel_3to2.ppm`), and that test
first checks the picture against a second derivation that owes nothing
to `ESP32P4_Panel` (`Naive_Differences`: the frame turned, scaled by a
real factor and sampled at the panel pixels' centres in floating point,
coloured by Table 4 of DMI 5.2.1.3.1 written out; equal at every pixel
for both turns and both scales, and for the golden frame). The sampling
is done in the turned picture: a centre on the border of two DMI pixels
(every third panel pixel across) takes the one after it in the turned
picture's order, which for the clockwise turn is the DMI's line above.

**The numbers under the emulator** (minstret, instructions, not time):
the Render 2 235 025 (QEMU's RV32 run: 2 235 017, the counter reads
apart); the refill of the panel's frame (921 600 pixels, `Draw`)
23 665 543, ten Renders, about 26 instructions a pixel (62 319 633
when `Panel_Line` asked `Source` for every pixel and wrote the PSRAM
through a volatile copy of the line: now the panel line's DMI column is
computed once, the pixels across it by `Shrink`, the line written in
place). At 400 MHz and one instruction a cycle that is 59 ms, more than
the 50 ms cycle, before the PSRAM's and the cache's own time (the
board's, B10680): a refill after every Render does not fit the cycle.
**So after the first picture only what changed is drawn**
(`ESP32P4_Display.Update`, `ESP32P4_Panel.Refresh`): the DMI frame the
panel shows is kept in the PSRAM after the panel's frame (307 200 B of
the 32 MB; the L2MEM has no room for it beside the programs' `.bss`),
the new frame is compared with it four bytes at a time, and each DMI
pixel that differs is written to its 1, 2 or 4 panel pixels (the
inverse of `Shrink`, `First_Of`) and kept (Render redraws the whole
DMI frame every time and tells no changed region: `Display.Frame_Buffer`
has none). `obj/esp32p4_panel_test` checks the refreshed picture equal
to the whole picture of `Panel_Line` after a change and back, for both
turns and scales, by words and by bytes (20 checks; red with `First_Of`
off by a half). **Under the emulator** (`run.sh picture`, minstret):
after the first picture the program moves the speed dial 20 cycles
(2 km/h a cycle, then planning_fs's speed again): the largest cycle
2 977 203 instructions (the message and Render 2 239 521, the refresh
765 399 for 1 186 DMI pixels: the comparison alone about 460 000), 75 ms
of the emulator's clock (the host's time, not the chip's); the panel
showed 21 distinct pictures and its last equal to the host's picture of
the golden frame; the first whole picture 23 833 611 (the copy kept
included). In the box (`run.sh link`): the largest Render and refresh
10 896 756 instructions and 272 ms of the emulator for 43 305 DMI
pixels changed (the whole picture changing: the first planning_fs, the
failure picture); at 400 MHz and one instruction a cycle, an estimate
and not the chip's, 7.4 ms for the dial's cycle and 27 ms for that one.

**On the board, 2026-12-18** (`ESP32P4_HOST=board ports/esp32p4/build.sh
picture`, `ports/esp32p4/board.sh -t 12 --times
obj/esp32p4/picture-board/picture.bin obj/esp32p4/picture-board/picture.xip`;
no panel attached): the start of "The display" above, then

    88 ms  picture: render 2234986 instructions
    88 ms  picture: frame sha256 1e2b7b3dc73e842b574b3a89380a0b52c92d60d937d63d2ced5a7226ec221d3d
   504 ms  dsi: commands sent 203, bytes 415, OK
   748 ms  picture: panel frame drawn, 23833611 instructions
   748 ms  dsi: video started, vdma status 0x00000000
  1606 ms  picture: the dial moved 20 cycles, the largest: render and message 2239521, refresh 765399 instructions for 1186 DMI pixels, the cycle 2977203 instructions, 45 ms of the clock
  1688 ms  picture: done

the whole panel frame drawn into the PSRAM in about 244 ms (its bus at
30 MHz; the 59 ms estimated under the emulator was the instructions
alone), the dial's largest cycle 45 ms of the box's clock against the
50 ms cycle (under the emulator 75 ms of its clock).

What each program is still for: `dmi` renders the three reference
pictures from flash without the display (`DMI_PICTURE`) and counts the
Render apart; `dsi` streams the test picture of every colour in bands;
`picture` is the two joined for `planning_fs`. The `dmi` program's
picture `planning_fs` is in `picture`'s; its directory holds the start,
the SHA-256 and the memory map that `link` and `picture` use, so the
directory stays whatever becomes of its main.

## The core's caches over the panel's frame (ports/esp32p4/cache)

The core writes the panel's frame in the PSRAM through its caches; the
VDMA reads the PSRAM itself. [TRM] 9.3.3.2 and 9.3.3.3 (p. 911-913): an
L1 data cache of 64 KB in lines of 64 B, write-through or write-back,
and an L2 cache of 128, 256 or 512 KB in lines of 64 or 128 B; the
operations write-back, clean, invalidate, preload and lock; **no
register of them in the manual**. The registers are ESP-IDF's (v5.5.4,
`components/soc/esp32p4/register/hw_ver3/soc/cache_reg.h`, as
documentation): CACHE_SYNC_CTRL_REG 0x3FF1_0098 (CACHE_WRITEBACK_ENA bit
2, CACHE_SYNC_DONE bit 4), CACHE_SYNC_MAP_REG 0x3FF1_009C (bit 4 the L1
data cache, bit 5 the L2 cache), CACHE_SYNC_ADDR_REG 0x3FF1_00A0,
CACHE_SYNC_SIZE_REG 0x3FF1_00A4 (28 bits), the L2 cache's size 0x3FF1_0278
and line 0x3FF1_027C (one-hot). ESP-IDF writes a range back through the
ROM's `Cache_WriteBack_Addr` (0x4FC0_03F4), the L1 data cache first and
the L2 cache after it for the external memory (`hal/cache_ll.h`,
`cache_ll_writeback_addr`), the range aligned to the level's line
(`esp_mm/esp_cache_msync.c`); **we write the registers and call no ROM
function** (no new frame for `ports/dmi/stack.sh`).
`ESP32P4_Cache.Write_Back` makes the two operations in that order over
the range's whole lines (`ESP32P4_Cache_Plan.Cover`, the larger of the
two levels' lines), a fence before and after, each operation polled
until the enable has cleared and the done bit is set (at most
`ESP32P4_Cache_Plan.Max_Polls`, 50 000 000 reads, kept by the user on
2026-12-20). Since 2026-12-20 (B11732, B11833) it gives an outcome
(`ESP32P4_Cache_Plan.Outcome_T`: `Written`, `Refused`, `L1_Not_Ended`,
`L2_Not_Ended`), **the L2 cache's operation is not started when the
L1's did not end** (`Write_Back_Steps`, a generic over the operation,
tested on the host against a model of the two operations:
`obj/esp32p4_cache_test`, 40 checks), `Draw` and `Update` pass it up,
the box makes anything but `Written` a halt and the picture and dsi
programs print it (`Figures.Failed` still counts it); the test
variants bound the next write-back's polls by `ESP32P4_Cache.Cut_Next`
(the box's `haltcache`: one poll, the box's section above). The emulator models
no cache (its registers read 0x0004447F): its `ESP32P4_Cache_Host`
touches nothing; `cache/board` and `cache/emulator` are chosen by
`ESP32P4_HOST` as the PSRAM's target is, and both are built.
`ESP32P4_Display.Draw` writes the whole frame back after drawing it;
`Update` writes back the rows `ESP32P4_Panel.Refresh` names (its first
and last row written: the range from the first row's start to the last
row's end, widened to whole lines; a row of 2160 B is not a multiple of
a line, the neighbour's bytes in a shared line are written back
unchanged). `obj/esp32p4_cache_test` (33 checks) tests the arithmetic,
the chip's words and the rows Refresh names. The test variants' probe
is `ESP32P4_Cache_Probe`, a directory of `cache/probe` chosen by the
variant (none in a shipped build).

**On the board, 2026-12-20** (the core at 320 MHz, the PSRAM's bus at
100 MHz). The dsi program's variant `wbred` (`ESP32P4_HOST=board
ESP32P4_TEST=wbred ports/esp32p4/build.sh dsi`, `board.sh -t 25 -u
"dsi: done" obj/esp32p4/dsi-board/dsi.bin`) writes a pattern over the
frame through the cache before the first draw, writes it back, reads it
through the uncached view 0x8800_0000; then its complement, read before
and after a write-back; then a third pattern written back by the L2
cache's operation alone, then by both:

    wbred: host board, L2 cache 131072 B in lines of 64 B, the write-back's line 64 B, salt 0x0bd87977
    wbred: write-back of 2764800 B from 0x48000000: done in 223679 cycles, last sync polled 6655 times, ctrl 0x00000010
    wbred: first pattern after its write-back: 0 B of 2764800 differ through 0x88000000, in 0 lines of 64 B, read in 121663385 cycles
    wbred: its complement before a write-back: 131072 B of 2764800 differ through 0x88000000, in 2048 lines of 64 B, offsets 0x00283000 .. 0x002a2fff 32768 words still the first pattern's, read in 124670917 cycles
    wbred: its complement after the write-back: 0 B of 2764800 differ through 0x88000000, in 0 lines of 64 B 0 words still the first pattern's, read in 122110027 cycles
    wbred: the L2 cache's write-back alone: done
    wbred: a third pattern after the L2 alone: 65344 B of 2764800 differ through 0x88000000, in 1021 lines of 64 B, offsets 0x00293000 .. 0x002a2fff, read in 122820654 cycles
    wbred: the third after both levels: 0 B of 2764800 differ through 0x88000000, in 0 lines of 64 B, read in 121662140 cycles

So the ROM leaves an L2 cache of 128 KB (0x200) in lines of 64 B (0x8);
without a write-back exactly the frame's last 128 KB never reach the
PSRAM (the band of B11720: 60.7 of 1280 rows); the uncached view does
not pass the cache (it reads the old pattern there); **the L1 data cache
is write-back over the PSRAM and the L2 cache's operation does not take
its lines** (1021 of its 1024 lines left), so both operations are
needed; the whole frame's write-back takes 0.70 ms (223 679 cycles at
320 MHz); the uncached view reads 2.7 MB in 380 ms.

The picture program (`ESP32P4_HOST=board ports/esp32p4/build.sh
picture`, `board.sh -t 30 -u "picture: done"
obj/esp32p4/picture-board/picture.bin obj/esp32p4/picture-board/picture.xip`)
renders, after the dial, one more change and nothing after it, and
reads its rows back through the uncached view against the panel lines
of the DMI frame, at once and after a second with the loop standing;
its variant `wboff` (`ESP32P4_TEST=wboff`) leaves the frames'
write-backs out, the control (the prefix names the build):

    wboff: picture: one more frame, speed 37, 1319 DMI pixels changed, no refresh after it
    wboff: picture: at once: rows 304 .. 484 read uncached, 0 B in 0 rows differ from the DMI frame's lines
    wboff: picture: one more frame, the last 8 DMI rows, 5120 DMI pixels changed, no refresh after it
    wboff: picture: at once: rows 160 .. 1119 read uncached, 34466 B in 960 rows differ from the DMI frame's lines
    wboff: picture: after 1000 ms: rows 160 .. 1119 read uncached, 34438 B in 960 rows differ from the DMI frame's lines
    none:  picture: the dial's write-backs (probe none): 21, the largest 20287 cycles (63 us) for up to 403968 B, the mean 20280 cycles; the frame's at the draw 252230 cycles (788 us) for 2764800 B, the largest update with it 2294826 cycles (7176 us)
    none:  picture: at once: rows 160 .. 1119 read uncached, 0 B in 0 rows differ from the DMI frame's lines
    none:  picture: after 1000 ms: rows 160 .. 1119 read uncached, 0 B in 0 rows differ from the DMI frame's lines

Without the write-back a change in the DMI frame's upper half reached
the PSRAM in the same Refresh, evicted by the rest of its scan of the
kept copy; a change at the scan's end (the DMI frame's last rows)
stayed in the caches, a second later too: before this unit the box
showed such a change only when a later cycle's scan evicted it, and
never if nothing changed after it. With it, 0 bytes differ. The
write-back of the dial's rows costs 63 us of a 7.2 ms update at 320 MHz
(under 1 %), the whole frame's 0.79 ms once at the draw.

**Who else reads or writes the PSRAM beside the cache** (from the code,
2026-12-20): the VDMA (reads the panel's frame: the write-back above);
the kept DMI frame after the panel's frame (the core alone, through the
cache: nothing owed); the PSRAM's command side, `ESP32P4_PSRAM.Read_Line`
and `Write_Line` (MSPI1, the psram program's tests and `psram_map`): a
line written by commands under a cached copy needs an invalidate before
the next cached read, a line the core wrote through the cache a
write-back before a command reads it (not built: those tests compare
the paths on purpose); the uncached view 0x8800_0000 (the probes above
and the psram program's uncached pass): a write-back before it, as the
probes make. Outside the PSRAM, the Ethernet's DMA over the L2MEM
through the L1 data cache (`ESP32P4_EMAC`, the table of "The Ethernet":
a write-back and an invalidate around each DMA, not built, B11730).

## What the ESP Emulator gives of the rest of the box

From [EE]'s guides and, where marked, a probe of ours; a driver of ours
written from [TRM] can be tested against these models, the board alone
shows the panel, the PHY's line and the sound.

| Part | Under the emulator | A driver of ours tested there | Only the board |
|---|---|---|---|
| MIPI DSI | the DSI host, bridge and DPI video stream are modelled for `esp_lcd`'s path; the frames go to a consumer on `--cosim-tcp` (`tools/cosim-tcp.py PORT dsi-view --out dsi.png` of the emulator's source repository, Python, not in the release archive): the panel's commands as sent (reads answered with zeros) and the frame buffer's rows that changed, in RGB565 little-endian or **three bytes blue-green-red** for 24 bits; no panel part (no ILI9881C: the commands are not interpreted, sleep and display-off not applied); no flag writes a frame | the DSI host and bridge set up from [TRM] ch. 44, the frame buffer's format and byte order (our `Panel_Line` writes red first: one of the two is to change, by ch. 44), the PNG compared with `esp32p4_panel_test --pictures` | the D-PHY's PLL and lanes, the ILI9881C's initialisation and timings, the backlight over I2C |
| Touch | no GT9271 or GT911 part; `--i2c-dev 0:0x5d,width=2,reg=0x814e=0x81,...` puts a register file at an address (16-bit registers, preloaded values, writes stored); an EEPROM at 0x50 is always there | the I2C master on GPIO7/8 ([TRM] ch. 48), the polling and `GT9271_Report.Parse` against a preloaded report (one still touch: a register file does not change by itself; a `.wasm` part or a `--cosim-tcp` program would; `run.sh i2c` since 2026-12-18) | the address (0x14 or 0x5D), the configured resolution, real touches (on the board on 2026-12-18 neither address answered: the panel is not attached, "The I2C bus") |
| Ethernet | the EMAC is a Synopsys DesignWare GMAC at 0x5009_8000 ([EE] NETWORKING.md); **probed: version 0x1037, and the MII registers 2 and 3 read 0x0243, 0x0C54 at PHY addresses 0 and 1 (IP101's identifier)**; `--net user` (NAT, the host at 10.0.2.1 of `net=10.0.2.0/24`, `hostfwd=udp::HOST-:GUEST` toward the chip; TAP on Linux, vmnet on macOS for a real segment); PTP and jumbo frames not modelled | the EMAC and its DMA, the MDIO, ARP and UDP of `ports/net` below `Net_Box`: a datagram of the host's bench to the emulated DMI and back, the link to the on-board on the host | the RMII clock from the PHY into GPIO50, the line, the PHY's straps |
| I2S, codec | I2S standard, TDM and PDM at the firmware's rate; `--i2s-wav FILE` records what a unit sends; the ES8311 only as a `--i2c-dev` register file | the I2S unit ([TRM] ch. 51) and the sound's samples (B10217's player) checked in the WAV | the ES8311's registers, the amplifier's enable (GPIO53), the sound |
| PSRAM | "backed as zero-init RAM" ([EE]); `--psram-size 32M` | the PSRAM's MMU entries (SPI_MEM_S_MMU_*, [IDF]) for the panel's frame | the MSPI controller's bring-up and calibration (B10682): not shown by a model that needs none |
