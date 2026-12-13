# The DMI's board: Waveshare ESP32-P4-WIFI6-DEV-KIT-B

The facts our programs for this board rest on, each with its source, read
on 2026-12-13; the board is ordered and not here, so nothing below was
seen on the board itself. "From memory" marks what no page read gave;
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
[Q] https://github.com/espressif/esp-toolchain-docs (qemu/README.md).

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
| On the I2C bus | the codec ES8311 (address 0x18 with CE low, from memory; its CE pin 20 on R66); the panel's touch GT9271 (0x14 or 0x5D by the INT level at its reset [L]; 0x14 on a Raspberry Pi [D]); the panel's backlight at 0x45, register 0x96, 0 to 255 ([D], said for the ESP32-P4-NANO); no other device on the sheet | [S], [D], [L] |
| DSI connector J3 | the Raspberry Pi's 15 pins: 1, 4, 7, 10, 13 GND; 2, 3 D1-/D1+; 5, 6 CLK-/CLK+; 8, 9 D0-/D0+; 11 SCL; 12 SDA; 14, 15 ESP_3V3. Two lanes. **No reset, backlight or interrupt line**: the panel's reset, backlight and touch reach the P4 only over I2C | [S] |
| DSI PHY supply | VDD_MIPI_DPHY (pin 41) on the net of VFB/VO3 (pin 73): the chip's LDO VO3 (0.5 to 2.7 V or 3.3 V, [DS] Table 2-13); the voltage it must be set to: 2.5 V from memory, to be read in the datasheet's recommended operating conditions | [S], [DS] |
| Touch interrupt and reset | not wired to the P4 (J3 has none): the touch is polled ([L] polls every 17 ms without an interrupt) | [S] |
| Codec, amplifier | ES8311 (U13): MCLK GPIO13, SCLK GPIO12, ASDOUT GPIO11, LRCK GPIO10, DSDIN GPIO9; NS4150B (U16) amplifier, enabled by AND_PA_CTRL = PA_CTRL (GPIO53 through R73) AND not EarPhone_Detect (U11 SN74LVC1G08): the speaker is muted while a plug is in the jack | [S] |
| USB to UART | CH343P (U1) on the Type-C "UART" port: its RXD (pin 5) on GPIO37 = UART0 TXD, its TXD (pin 4) on GPIO38 = UART0 RXD; DTR and RTS through Q3, Q4 to ESP_EN and GPIO35 (the automatic download) | [S]; [DS] IO MUX p. 22 |
| Other USB | the second Type-C on the chip's USB Serial/JTAG (USB_DP/DM pins 49, 50 through U15 FSUSB42UMX), a CH334F hub (U14) to the Type-A ports | [S], [W] |
| Strapping, BOOT | GPIO34 (JTAG source), GPIO35 (boot mode, weak pull-up), GPIO36 (ROM messages), GPIO37, GPIO38; GPIO35 = 1 SPI boot, GPIO35 = 0 and GPIO36 = 1 joint download boot (UART0, USB, SPI slave; "download binary files into L2MEM and execute them"); the BOOT key K2 pulls GPIO35 low; RESET K1 on ESP_EN. GPIO35 is also the PHY's TXD1 | [DS] 3.1 Table 3-3 p. 37; [S] |
| Supply | 5 V from either Type-C (USB0_5V, USB1_5V); the panel: 4.75 to 5.30 V, 0.5 A [D], on its own 2-pin cable to a 5 V pin of the 40-pin header on a Raspberry Pi [D] (for this kit: not found) | [S], [D] |
| Display | 7-DSI-TOUCH-A: 7 inches, IPS, 720 x 1280 portrait, up to 60 Hz, ILI9881(C), GT9271 ten-point touch; an initialisation sequence is needed (a video-mode panel IC); the maker's is in its MIT component `waveshare/esp_lcd_ili9881c` 2.0.0 (repository github.com/waveshareteam/Waveshare-ESP32-components, display/lcd/esp_lcd_ili9881c); the timings of 720 x 1280: not found ([D] logs 800 x 1280 at 70 MHz for another host); colour formats of the DSI host: RGB888, RGB666, RGB565 (from memory, [TRM] ch. 44 to read) | [D], [C] |

## The chip as our first programs need it

- **Memory map** ([TRM] 9.3, Table 9.3-1 p. 907): HP ROM 128 KB at
  0x4FC0_0000; L2MEM 768 KB at 0x4FF0_0000 .. 0x4FFB_FFFF (also
  0x8FF0_0000 without the cache), shared with the L2 cache in four
  configurations: 256 KB RAM + 512 KB cache, 512 + 256, 640 + 128, 768 + 0
  (p. 908; Figure 9.3-2 p. 909 gives no addresses: which end the cache
  takes is not found); external flash through the cache and the MMU at
  0x4000_0000 .. 0x43FF_FFFF (64 MB, 64 KB pages), external RAM (the
  PSRAM) at 0x4800_0000 .. 0x4BFF_FFFF, both also uncached at
  0x8000_0000 and 0x8800_0000 "slower ... commonly used for debugging"
  (9.3.3.1 p. 911); 8 KB SPM (TCM) at 400 MHz; LP SRAM 32 KB. Before the
  flash or the PSRAM can be read through 0x4000_0000 or 0x4800_0000 the
  MMU's entries and the cache must be set; the PSRAM's controller
  (SPI0/1, MSPI) must be brought up first (its clock and calibration
  exist in [TRM] ch. 12; its registers: not documented, below).
- **The clocks after the ROM**: not found ([TRM] ch. 12 documents the
  clock tree; what the ROM leaves set is not said). The ROM runs from the
  40 MHz crystal (from memory); UART0 at 115200 bit/s after the ROM
  (from memory; [W] FAQ uses 115200 for the ROM's chip information).
- **The watchdogs at a SPI boot** ([TRM] 19.2.2.4 p. 1557): MWDT0 (TIMG0
  at 0x500C_2000) and RWDT (LP WDT at 0x5011_6000) are enabled by the
  hardware; TIMG_WDT_FLASHBOOT_MOD_EN (bit 14 of TIMG_WDTCONFIG0_REG,
  0x48, p. 1543) and RTC_WDT_FLASHBOOT_MOD_EN (bit 12 of
  RTC_WDT_CONFIG0_REG, 0x00, p. 1560) must be cleared, after writing
  0x50D83AA1 to the write-protect registers (TIMG 0x64, RWDT 0x18; the
  enables bit 31, TIMG's CONF_UPDATE_EN bit 22). The super watchdog
  (19.3, p. 1557) resets the chip after slightly less than a second
  unless fed: RTC_WDT_SWD_AUTO_FEED_EN bit 18 of RTC_WDT_SWD_CONFIG_REG
  (0x1C, p. 1564), its key in 0x20.
- **UART0** at 0x500C_A000 ([TRM] Table 9.3-2 p. 915): UART_FIFO_REG
  0x00 (a byte written is sent), UART_STATUS_REG 0x1C with
  UART_TXFIFO_CNT in bits 23:16 (p. 2770); the FIFO's depth: 128 bytes
  from memory.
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
  on flashing and then recomputes its digest [EF].
- **The ROM's serial download**: joint download boot (GPIO35 low at the
  reset: the BOOT key, or the CH343P's DTR/RTS) speaks Espressif's serial
  protocol on UART0 (and on the USB Serial/JTAG port); the tool that
  speaks it is Espressif's `esptool` (Python, GPL-2.0, from memory); it
  writes the flash (`write_flash 0x2000 image.bin`) or loads an image
  into L2MEM and runs it (`load_ram image.bin`, [DS] 3.1 says the mode
  allows it).
- **QEMU**: Espressif's QEMU fork lists ESP32, ESP32-S3 and ESP32-C3, not
  the ESP32-P4 [Q]: nothing of the board runs on this host.

## What the manual documents for the DMI's box

| Peripheral | Register-level in [TRM] 1.0 | Espressif's / the maker's driver |
|---|---|---|
| MIPI DSI host, bridge, D-PHY | yes: ch. 44 pp. 2633-2722, 66 DSI_HOST and 38 DSI_BRG registers, the D-PHY's test codes 44.4.3.3 p. 2648; the PLL's reference clock in ch. 12 | ESP-IDF `esp_lcd` (Apache-2.0); the panel's initialisation in `waveshare/esp_lcd_ili9881c` (MIT) [C] |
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
`test/check.sh`). Stage 1, "a line from Ada": 1890 B of code, 252 B of
constants, 32 B of variables, 704 B of `.bss` and a 16 KB stack, all in
the low 128 KB of L2MEM; an image of 2256 B, two segments, entry
0x4FF0_0000. It stops the boot's watchdogs, prints
`etcs-dmi esp32p4: a line from Ada` and, from a line computed by an
elaboration, `... elaboration ran, the frame is 640 x 480`.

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
1. the chip's revision (`esptool.py chip_id`: v3.x by [DS] Table 1-1);
   the image's revision range 0 .. 65535 is accepted by the ROM (what the
   ROM checks: not found);
2. the ROM loads segments into 0x4FF0_0000 .. 0x4FF1_FFFF and jumps in
   machine mode with the interrupts off (the ROM's own L2MEM and the L2
   cache's place while it runs: not found; ESP-IDF's bootloader sits
   higher in L2MEM: from memory);
3. the checksum over the segments' data only, the SHA-256 checked or
   ignored (an image refused prints the ROM's reason on UART0);
4. UART0 left by the ROM at 115200 bit/s on GPIO37 (from memory, [W]);
   a write to UART_FIFO_REG sends the byte (the manual names the field
   read-only; ESP-IDF's driver writes it: from memory); the TX FIFO 128 B
   deep (from memory);
5. the three watchdogs stopped by the bits above (MWDT0, RWDT, the super
   watchdog's automatic feed): the program then idles without a reset
   (a reset every second or so means one is not);
6. the FPU on by mstatus.FS (the code uses no floating point yet).

**Stage 2** (planned, not built): `DMI_Core` renders the reference
picture of `ports/dmi/dmi_light_main.adb` and the program prints the
frame's SHA-256 for a comparison with `test/golden/planning_fs.sha256`.
On RV32 the DMI needs 428 326 B of code and constants and 358 264 B of RAM
(the frame 307 200 B; `ports/dmi/run.sh riscv`): 786 590 B, more than the
768 KB of L2MEM even with the L2 cache at 0 KB (configuration 3), before
the ROM's share. Three ways: (a) the code in flash through the cache and
the MMU (registers not documented: ESP-IDF's `mmu_ll.h`, `cache_ll.h`);
(b) the frame in PSRAM (the MSPI controller not documented: ESP-IDF's
`esp_psram`); (c) neither: the frame packed to 4 bits a pixel by a body of
`Display.Screen` for this target (B10255's first half; 153 600 B less:
about 633 kB, inside configuration 2's 640 KB and configuration 3's
768 KB) with the SHA-256 computed over the unpacked bytes. (c) needs only
the documented parts (the L2 split in [TRM] ch. 22); the panel itself
needs the PSRAM anyway (its 720 x 1280 frame is 2.76 MB in RGB888).

## The panel's picture and touch (ports/esp32p4/panel)

`ESP32P4_Panel` draws the DMI's frame (640 x 480, a byte a pixel, the
index of `General_Parameters.Color`) on the 720 x 1280 panel a line at a
time (`Panel_Line`: one line of 2160 B, no second frame beside the
panel's own), turned a quarter either way, 1:1 in a black border
(480 x 640 at column 120, line 320) or enlarged by 3:2 (720 x 960 from
line 160). The colour format is RGB888, red first: DMI 5.2.1.3.1 asks
the 24-bit values of Table 4 and RGB565 would change them; the DSI host
takes RGB888 (from memory: [TRM] ch. 44, its byte order in memory, to
read). The enlarging samples at the panel pixels' centres: a DMI pixel
becomes 1 or 2 panel pixels across by its parity, so a one-pixel line is
1 or 2 pixels thick and the fonts' strokes are uneven alike; 5.2.1.2.2
("this 640 x 480 ratio shall form the basis for all object proportions
independently of the resolution and of the size") holds for both scales;
5.2.1.1.1's 180 x 135 mm is not reached by either (the panel's pixel is
0.121 mm: 1:1 is 58 x 78 mm, 3:2 87 x 116 mm). `To_DMI` is the same
mapping backwards: a point of the touch IC, taken in the panel's pixels,
to a DMI pixel or "outside". `GT9271_Report.Parse` reads the touch IC's
report (the layout of the Linux driver; the data sheet not read).
`obj/esp32p4_panel_test` (in `test/check.sh`) checks every panel pixel and
every DMI pixel's centre for both turns and scales; with
`--pictures FRAME DIR` it writes the frame as the panel shows it.
