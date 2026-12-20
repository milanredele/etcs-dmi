# Targets

The on-board and the DMI are two boxes. The on-board is meant for TI's
TMS570LC4357, a Cortex-R5F, on the LaunchPad LAUNCHXL2-570LC43; the
DMI for Waveshare's ESP32-P4 kit, a RISC-V chip with a 7-inch panel,
and was tried on a Cortex-M7 first. **No board was ever at hand.**
Everything in this chapter is built on the host with cross compilers
and run under emulators: QEMU for the cores, Espressif's ESP Emulator
for the ESP32-P4. An emulator is not the chip; each section says what
its run shows and what only a board would.

Every script of this chapter needs tools that live outside the
repository (the [building](building.md#the-optional-toolchains) chapter
lists them with their setup scripts). Without them a script prints a
line with `SKIPPED` and exits 77: a skip, never a pass.

## The on-board on the TMS570

The details are in [ports/tms570/README.md](../../ports/tms570/README.md);
here is the shape.

- **The cross build.** [ports/tms570/build.sh](../../ports/tms570/build.sh)
  builds [etcs_evc.gpr](../../etcs_evc.gpr) for `arm-eabi` with a light
  runtime for the chip (`light-tms570lc`), big-endian, hard float, `-O2`,
  and prints the size of every object. The runtime as shipped lacks two
  things the code needs, `Ada.Streams` and a big-endian `libgcc`:
  [ports/tms570/setup-toolchain.sh](../../ports/tms570/setup-toolchain.sh)
  adds the first and builds the second.
- **The run under QEMU.** [ports/tms570/qemu.sh](../../ports/tms570/qemu.sh)
  builds the same objects with the bench's environment of `sim/` and a
  main of its own, runs them under `qemu-system-arm` on a Cortex-R5F,
  and compares the DMI frames of the bench's mission with the host's
  golden `test/golden/evc/bench_onboard.sha256`. Equal means that the
  target's code computes, cycle for cycle, what the host's does.
- **The replays.** [ports/tms570/qemu_replay.sh](../../ports/tms570/qemu_replay.sh)
  `<sequence>` replays a SUBSET-076 sequence into the target's code: the
  runner of the [testing](testing.md#the-subset-076-sequences) chapter
  records every call it makes of `EVC_Core` and the outputs it takes,
  the emulated core makes the same calls, and the outputs are compared
  byte for byte. It also prints the instructions of `EVC_Core.Tick`, the
  worst and the mean, and the main stack's high-water mark.

What the QEMU runs differ in from the board (the link's byte order, the
start, the output by semihosting) and what they do not show (the
board's startup, its peripherals, its time, the RAM's ECC, the
lockstep) are listed in the README's section "The target's code under
QEMU".

### The stack

The on-board's main stack has a budget of 32 KiB, a decision: the
measured worst case and a margin for the executive, a compiler update
and the code's growth, a power of two so that one region of the
Cortex-R5's memory protection unit can guard it (`BUDGET` in
[ports/tms570/stack.sh](../../ports/tms570/stack.sh)). The script builds
the on-board for the target with GCC's stack usage and call graph, and
its tool [ports/tms570/stack.py](../../ports/tms570/stack.py) computes
the worst-case depth from each entry point of `EVC_Core` (`Initialise`,
`Handle_Input`, `Tick`, `Take_Outputs`) with the path that gives it. It
fails above the budget, and also on what would make the bound
unsound: a cycle in the call graph (a recursion), an indirect call, a
frame of dynamic size it has no bound for. This is why the on-board
keeps no large object by value: a function returning a big record puts
it on the stack.

### The cycle's time

Nothing in the repository measures the time of a cycle on the chip.
QEMU counts instructions, not time: it models no cache, no wait state of
the flash, no pipeline.
[ports/tms570/estimate/estimate.sh](../../ports/tms570/estimate/estimate.sh)
`<sequence>` goes one step further: it traces the instructions of every
call of `Tick` under QEMU and turns the worst and the median cycle into
a time with the cycle tables of ARM's manual for the Cortex-R5 (ARM DDI
0460D) and the chip's data sheet;
[estimate.py](../../ports/tms570/estimate/estimate.py) says which number
is the manual's, the data sheet's or assumed. **It is an estimate, not
a bound**: a worst case on the board needs the board. Its `--selftest`
checks the method on a known loop.

## The DMI on a bare core

[ports/dmi/run.sh](../../ports/dmi/run.sh) compiles the DMI
([dmi/](../../dmi/) and [common/](../../common/)) for two bare cores
with GNAT's light runtimes and runs it under QEMU:

| Argument | Core | QEMU machine | Runtime |
|----------|------|--------------|---------|
| `arm` | Cortex-M7 (the Arduino GIGA R1's STM32H747) | `mps2-an500` | `light-cortex-m7df` |
| `riscv` | 32-bit RISC-V, rv32imafc (the ESP32-P4's high-performance cores) | `virt` | `light-rv32imafc` |

The program, [ports/dmi/dmi_light_main.adb](../../ports/dmi/dmi_light_main.adb),
gives the DMI the messages of the regression scenario whose picture is
the golden `test/golden/planning_fs.sha256`, one `Tick` and one
`Render`, and sends the frame to the host by semihosting; the script
compares it with the golden. It prints the sizes, the instructions of
`Tick` and `Render` and the stack's high-water mark too.
[ports/dmi/setup-toolchain.sh](../../ports/dmi/setup-toolchain.sh)
installs the two compilers and adds `Ada.Streams` to each runtime, as
for the TMS570; the start and the memory map of each core are
[ports/dmi/arm/](../../ports/dmi/arm/start.S) and
[ports/dmi/riscv/](../../ports/dmi/riscv/start.S).
[ports/dmi/stack.sh](../../ports/dmi/stack.sh) bounds the DMI's stack
with the on-board's tool, against a budget of 32 KiB too.

## The DMI's board, the ESP32-P4

[ports/esp32p4/README.md](../../ports/esp32p4/README.md) holds the
facts about the board, each with its source (the maker's schematic,
Espressif's data sheet and reference manual), and what was seen only
under the emulator. The board arrived on 2026-12-18: the first program,
the DMI's render from flash (the frame equal to the golden) and the
Ethernet driver's start ran on it that day (the README's "On the
board"); the results below are the emulator's unless a row names the
chip's.
[ports/esp32p4/run.sh](../../ports/esp32p4/run.sh) builds a program with
[ports/esp32p4/build.sh](../../ports/esp32p4/build.sh), packs it into
the image the chip's ROM starts from (our own packer,
[ports/esp32p4/tools/esp_image.py](../../ports/esp32p4/tools/esp_image.py)),
and runs it under Espressif's ESP Emulator with the chip's own mask ROM.
[ports/esp32p4/build_all.sh](../../ports/esp32p4/build_all.sh) builds
every test variant of every program for the emulator and for the chip,
the first failure ending it (two and a half minutes: outside the whole
check).
The drivers are our own, written from Espressif's reference manual (the
panel's start sequence is carried over as data from the maker's driver,
with its attribution in the unit); the vendor's SDK is not linked.

| `run.sh` mode | What exists |
|---------------|-------------|
| none | the first program: three lines on the serial port from Ada |
| `dmi` | the DMI renders `planning_fs` from flash on the emulated chip; the frame's SHA-256 against the golden |
| `echo` | the Ethernet driver ([ports/esp32p4/eth/](../../ports/esp32p4/eth/)) and `ports/net`: UDP datagrams from the host echoed back |
| `link` | the DMI's box ([ports/esp32p4/link/](../../ports/esp32p4/link/)): `DMI_Core`, its end of the link and `Net_Box`, against an on-board on the host; after every Render the box draws what changed on the panel's frame, received by the co-simulated panel |
| `dsi` | the display's driver ([ports/esp32p4/dsi/](../../ports/esp32p4/dsi/)): the panel's commands received by a co-simulated panel, a script of ours, then a black frame and the test picture drawn a second later, which reaches that panel only if the VDMA reads the frame again; on the chip the supplies, the PSRAM, the host and the D-PHY's PLL and lanes, the commands sent and the frame streamed from the PSRAM, counted by the stream's figure, the VDMA's source address (`ESP32P4_VDMA_Plan.Figure_T`): a frame read for every vertical sync at the panel's 43.2 Hz; `ESP32P4_TEST=bars` the host's colour bars in place of the frame |
| `picture` | the DMI's picture on the panel's frame, against the host's picture; on the chip the same start and the picture streamed |
| `i2c` | the I2C bus ([ports/esp32p4/i2c/](../../ports/esp32p4/i2c/)): a scan, the codec's identity, the panel's power and backlight, the touch IC's identity and one report to a DMI point, against the emulator's register files; on the chip the scan and the codec ran (the panel was not attached) |
| `restart` | the box's restart on a fault: the `dmi` program's test variants overwrite the guard below the stack or raise, and the chip must restart by its software reset (`rst:0x3`) and run the program again |
| `probe` | what the ROM leaves and checks: printed, compared with nothing |

On the chip itself, through `ports/esp32p4/board.sh` since 2026-12-18:
the first program, the DMI's picture from flash with the golden's
digest, the core on its PLL, the PSRAM, the I2C scan, the echo
program up to its ready line (no cable), the restart, the display's
start, the DMI's picture on the attached panel (steady by the user's
eyes on 2026-12-18, at a pixel clock of 60 MHz, 43.2 Hz (80 MHz, 57.6 Hz, since 2026-12-20, with the clocks at 400 / 200 / 200 / 100 MHz), with the
PSRAM's bus then at 100 MHz; the bus runs at 200 MHz since 2026-12-20,
refused by a guard below a memory clock of 50 MHz:
[ESP32P4_PSRAM_Tuning.Guarded](../../ports/esp32p4/psram/esp32p4_psram_tuning.ads)), and the DMI's box up
to its failure picture after 1000 ms without an on-board (no cable).
What does not exist: the box's link with an on-board over a cable, the
touch inside the DMI's box (the `i2c` program polls it alone), the
Ethernet line through the PHY, the sound. The README's last section, "What the ESP Emulator gives
of the rest of the box", says part by part what the emulator models
and what only the board will show. The parts that need no emulator
have host tests in the whole check: the panel's drawing and touch
(`obj/esp32p4_panel_test`), the Ethernet driver's rings
(`obj/esp32p4_emac_ring_test`), the split of the box's outbox into
datagrams (`obj/esp32p4_pack_test`), the display driver's arithmetic
(`obj/esp32p4_dsi_test`), the I2C master's arithmetic and the panel's
sequence (`obj/esp32p4_i2c_test`), the clock's arithmetic and the
cross-check of its two counters (`obj/esp32p4_clock_test`,
[ports/esp32p4/clock/](../../ports/esp32p4/clock/esp32p4_clock_plan.ads)),
the watchdog's times and words (`obj/esp32p4_watchdog_test`,
[ESP32P4_Watchdog_Plan](../../ports/esp32p4/clock/esp32p4_watchdog_plan.ads)),
the packer's `--selftest`. The box restarts on every halt it knows (a
core exception, a start that cannot end, the guard below the stack, the
runtime's last chance handler, the panel's stream standing, a
write-back of the panel's frame that does not end, and on the board's
build a panel that did not start: a line on UART0, then the software
reset), and the RTC watchdog, fed once a cycle of the box's loop,
resets the whole chip on a halt it does not know (1000 ms on the chip,
the user's to confirm).

## The memory routines

On a bare core the compiler calls `memcpy`, `memmove` and `memset` for
copies, slice assignments and the default initialisation of large
objects. Both boxes take them from
[ports/mem/](../../ports/mem/mem_routines.ads), one unit in Ada:
[Mem_Routines](../../ports/mem/mem_routines.ads) holds the copy, the
move and the fill, by bytes up to a word boundary, then blocks of eight
words, words, and the bytes left; [Mem_C](../../ports/mem/mem_c.ads)
gives them their C names, linked ahead of the runtime's. They are
proved against a model of the memory (the [proof](proof.md#what-is-proved-here)
chapter), and what the proof leaves (that the destination ends with the
source's bytes and nothing else changes) is tested over every alignment
and every length to 100: on the host by `obj/mem_test`
([test/src/mem_test.adb](../../test/src/mem_test.adb)) and on the
emulated Cortex-R5F in every run of `ports/tms570/qemu.sh`.

## The bench in pieces

Before the boards, the pieces that will run on them are built and
tested on the host, each under `ports/` and each without I/O or
allocation, so that it builds for a bare runtime.

- **The board's cycle.** [Board_Executive](../../ports/board/board_executive.ads)
  is the one owner of `EVC_Core`'s entry points on a board: `Start`
  (the configuration image, the kept data, the power-up) and `Step`
  (one cycle), generic over what the hardware gives (the timer, the
  clock, the watchdog, the storage, the ports' transport). A fault of
  the board stops it without a word and lets the watchdog reset it;
  its header says which fault leads where. Tested by
  `obj/evc_executive_test`.
- **The tunnel.** [ports/bench/](../../ports/bench/bench_tunnel.ads)
  carries every port of `EVC_Core` and every call of its host over one
  byte pipe between the bench's environment on a PC and the on-board on
  its board, in lock-step: the PC's side replaces `EVC_Core` by a proxy
  ([bench_proxy.ads](../../ports/bench/pc/bench_proxy.ads)), the board's
  side runs the real one under the executive
  ([bench_board.ads](../../ports/bench/board/bench_board.ads)), and
  [Bench_Pieces](../../ports/bench/bench_pieces.ads) cuts the stream
  into numbered, checked UDP datagrams. `obj/evc_tunnel_test` runs the
  two sides as processes on an Ethernet in memory, with one or two DMI
  boxes, against the goldens `bench_onboard.sha256` and
  `bench_joined.sha256` of `test/golden/evc/`.
- **The network.** [ports/net/](../../ports/net/net_box.ads): Ethernet
  II, ARP, IPv4 and UDP, and [Net_Box](../../ports/net/net_box.ads), a
  box's end of a closed segment with two or three fixed partners. Proved
  beside the on-board ([proof](proof.md#beside-the-on-board)), tested by
  `obj/net_test`.

## Try it

Each takes seconds to a minute once its toolchain is installed; the
first build of a target takes longer.

1. `ports/tms570/qemu.sh`: the on-board's target code under QEMU. After
   the build, two lines of the program (the train's place, the main
   stack's high-water mark, the instructions per cycle, worst and mean),
   then `qemu: equal to the golden bench_onboard: 600 cycles, <n> bytes
   of DMI frames, sha256 ...`.
2. `ports/tms570/estimate/estimate.sh --selftest`: the estimate's method
   on its known loop; the cycles the script counts by kind (`tables`,
   `interlocks`, `mispredictions`) beside those worked out by hand,
   then `agree`.
3. `ports/dmi/run.sh arm`: the DMI on the Cortex-M7 under QEMU; the
   sizes of the sections and of flash and RAM, the largest objects, the
   instructions of `Tick` and `Render`, the stack used, and
   `frame: equal to the golden planning_fs (...)`.
4. `ports/esp32p4/run.sh dmi`: the DMI on the emulated ESP32-P4,
   rendering from flash; the program's lines on the serial port (the
   instructions of `Tick` and `Render`, the frame's SHA-256), then
   `esp32p4: dmi: planning_fs rendered from flash, frame equal to the
   golden planning_fs (esp-emu ...)`.
5. `obj/net_test`, after `gprbuild -P etcsdmi.gpr`: the network layers'
   host test, one line `net_test: <n> checks, 0 failed`.
