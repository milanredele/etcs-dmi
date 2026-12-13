# TI Hercules TMS570LC43x cross build

The ETCS on-board (`etcs_evc.gpr`: `evc/` and `common/`) cross-compiled for
the **TMS570LC4357**, the MCU of the LaunchPad **LAUNCHXL2-570LC43**:
dual Cortex-R5F in lockstep, 300 MHz, 4 MB flash with ECC, 512 kB RAM with
ECC, VFPv3-D16 floating point unit, big-endian. This is the E0 build
check of [doc/EVC-PLAN.md](../../doc/EVC-PLAN.md): it proves the on-board
compiles, with the target's ABI, against a light runtime. Running it on the
board is phase E8.

## Setup

```sh
ports/tms570/setup-toolchain.sh
```

Everything goes outside the repository, under `$ETCS_TOOLS`
(default `~/.local/share/etcs-dmi`). The script is idempotent; delete a
directory to redo its step.

| What | Where | From |
|---|---|---|
| GNAT FSF 16.1.0 `arm-eabi` cross compiler, binutils, gdb | `$ETCS_TOOLS/gnat_arm_elf_16.1.0_<hash>/` | `alr get gnat_arm_elf=16.1.0` (Alire community index, GNAT-FSF-builds release gnat-16.1.0-1) |
| Big-endian `libgcc.a`, `crtbegin.o`, `crtend.o` for Cortex-R5F | `$ETCS_TOOLS/libgcc-be-cortex-r5f/` | built from the GCC 16.1 sources of that release (iains/gcc-16-branch tag `gcc-16.1-darwin-r0`), C only |
| Light runtime `light-tms570lc` with Ada.Streams | `$ETCS_TOOLS/runtimes/light-tms570lc/` | the toolchain's `light-tms570lc` (alire-project/bb-runtimes, tag v15.1.0-1 per the release's build spec; the archive records no revision) plus Ada.Streams, rebuilt |
| GCC build tree (can be deleted) | `$ETCS_TOOLS/build/` | |

alr's default toolchain selection is not changed: the host build keeps
`gnat_native`. The cross compiler is put on `PATH` by `build.sh` only.
`alr` must not be run inside the repository for this (it would rewrite
`config/`); the script runs it in `$ETCS_TOOLS`.

The setup needs `alr`, `gprbuild` (the Alire one is found under
`~/.local/share/alire/toolchains`), `python3`, `curl`, a host C/C++
compiler (Xcode command line tools on macOS) and about 3 GB of disk for the
GCC build, which takes about 4 minutes on a 10-core M-series Mac.

### Why the runtime and libgcc are not used as shipped

The toolchain ships `light-tms570lc`, AdaCore's bb-runtimes light runtime
for the TMS570LC43x. Two things are missing for this project:

1. **Ada.Streams.** The light runtime has no `Ada.Streams`, and
   `common/dmi_protocol.ads` and `common/dmi_link.ads` use
   `Stream_Element`, `Stream_Element_Offset` and `Stream_Element_Array`
   as their byte types. Without it the compilation stops at
   `"Ada.Streams" is not a predefined library unit`. The setup adds
   `a-stream.ads/.adb` and `a-ioexce.ads` of the same compiler (from its
   `embedded-tms570lc` runtime) to the runtime's `gnat_user` source
   directory and rebuilds it with the runtime's own `build.py`. Only the
   types are used; stream attributes (`'Read`, `'Write`) are still not
   available.
2. **A big-endian libgcc.** GNAT-FSF-builds configure GCC with
   `--with-multilib-list=rmprofile`, whose multilibs are all little-endian.
   The link then fails on `crtbegin.o` ("compiled for a little endian
   system and target is big endian"), and on any libgcc helper the code
   needs, such as `__aeabi_ldivmod` for a 64-bit division. The setup
   builds a C-only GCC 16.1 configured `--with-mode=arm
   --with-cpu=cortex-r5 --with-fpu=vfpv3-d16 --with-float=hard` with
   `CFLAGS_FOR_TARGET="-g -O2 -mbig-endian"` (the arm port has no
   `--with-endian`), checks that the result is big-endian, keeps its
   `libgcc.a`, `crtbegin.o` and `crtend.o`, puts them in the runtime's
   `adalib` (searched before the compiler's multilib directory) and points
   the runtime's link spec at the big-endian startfiles.

## Build

```sh
ports/tms570/build.sh [gprbuild switches]
```

runs, from the repository root,

```sh
gprbuild -p -P etcs_evc.gpr --target=arm-eabi \
   --RTS=$ETCS_TOOLS/runtimes/light-tms570lc --subdirs=tms570 [switches] \
   -cargs -mbig-endian -mbe32 -marm -mcpu=cortex-r5 -mfpu=vfpv3-d16 \
          -mfloat-abi=hard -O2 -ffunction-sections -fdata-sections \
   -largs -mbig-endian -mbe32 -marm -mcpu=cortex-r5 -mfpu=vfpv3-d16 \
          -mfloat-abi=hard -Wl,--gc-sections
```

and prints `arm-eabi-size` of every object (and executable) under the
`tms570` object subdirectory (`obj/evc/tms570/`). `ETCS_PROJECT=<gpr>`
builds another project the same way. The target switches are those the
runtime imposes anyway (its `runtime.xml`); they are repeated so the
command documents the ABI. `-O2` is the target's optimisation level
(`level.sh`, `ETCS_TMS570_OPT=-Os` builds another into its own object
directories); the host build has none. `mem/tms570_mem.S` is the target's
memcpy and memset, linked ahead of the runtime's by the QEMU builds and
checked there by `qemu/Mem_Check`; `ETCS_MEM=ada` links the proved Ada
unit of `ports/mem` (`Mem_C`, the DMI's bare cores' routines) in its
place, the reference the assembly is measured against (doc/EVC-PLAN.md
§22, "The memory routines in Ada"): the assembly stays the target's
default while its worst cycle is more than a tenth cheaper, and the
board's own link must take the same directory as `qemu/evc_qemu.gpr`.

A project with a main links with the runtime's `loram.ld` by default;
`-XLOADER=FLASH` links for the flash, `-XLOADER=USER` with a linker script
of our own (phase E8).

### Verified (E0)

Before `etcs_evc.gpr` existed the build was verified with a throw-away
project: `common/dmi_protocol`, `common/dmi_link` instantiated with a
4 kB buffer, a SPARK unit (big-endian decoding, `Float` arithmetic,
contracts) and a main, linked with `loram.ld`:

```
   text    data     bss     dec     hex filename
    189       2       0     191      bf b__probe_main.o
      0       2       0       2       2 dmi_link.o
   1656       2       0    1658     67a dmi_protocol.o
    277       2       0     279     117 probe_kernel.o
   1560       0       0    1560     618 probe_main.o
   3682       8       0    3690     e6a (TOTALS)
   text    data     bss     dec     hex filename
   5812       8   22528   28348    6ebc probe_main
```

The executable is 5.8 kB of code, runtime and startup included. Its bss
is the stacks (20 kB main, 2 kB exception modes); the 4 kB reassembly
buffer of the generic instance is on the main stack. With `-XLOADER=FLASH`
code and constants go at `0x0000_0000` and data at `0x0800_0000`, loaded
from flash. A 64-bit division (`Stream_Element_Offset`) links
`__aeabi_ldivmod` from the big-endian libgcc. The ELF header says
`big endian`, flags `0x5000400` (EABI 5, hard float, no BE-8), and the
attributes say `v7-R`, `VFPv3-D16`, `VFP registers` for arguments.

Compiled with the host project's `-gnatwa`, every run-time check in
`common/` draws a `-gnatw.x` warning: the light runtime imposes
`No_Exception_Propagation`, so a failed check calls the last chance
handler (the board stops) instead of raising. The fuzz rule "never raise"
and the SPARK proof of absence of run-time errors are what make this safe.
`etcs_evc.gpr` can silence the warning with `-gnatw.X` once the proof
covers the kernel.

## The target's code under QEMU

```sh
ports/tms570/qemu.sh
```

builds the on-board as `build.sh` does (the same switches, the same
runtime, `etcs_evc.gpr`'s own switches and pragmas, `--subdirs=qemu`)
together with the bench's environment of `sim/` and `common/` and the
main `qemu/qemu_bench.adb`, runs it under `qemu-system-arm -M none -cpu
cortex-r5f` with a time limit, and compares the DMI frames of the bench's
scenario (the first 600 cycles of `EVC_Test_Bench.Scenario_Bench_Onboard`)
with the host's golden `test/golden/evc/bench_onboard.sha256`: one line,
equal or the first difference (the cycle, the port, the frame), and the
exit status (0 equal, 1 not). Without `qemu-system-arm` or the cross
toolchain it prints `qemu: SKIPPED: ...` and exits 77, so that a chain
tells a skip from a pass. Its first build is a cross build (about 40 s);
then a run takes about two seconds.

`ports/tms570/qemu_replay.sh <sequence> ...` replays SUBSET-076
sequences into the same target code: the runner records every call it
makes of `EVC_Core` and the outputs it takes (`S076_RECORD=<file>
obj/evc_s076_run <sequence>`: the tunnel's record format of
`ports/bench/bench_tunnel.ads`, written without its unit, and four kinds
of its own: Power_Up, the outputs taken, the configuration's test data,
its report taken), `qemu/qemu_replay.adb` makes the same calls under the
emulator and writes the outputs it took, `qemu/compare_replay.py`
compares them byte for byte. One line per sequence: equal or the first
difference, the cycles, the instructions of `EVC_Core.Tick` alone
(`PMCCNTR` under `-icount shift=0`: worst, its cycle, mean) and the main
stack's high-water mark from the first cycle on; the same exit statuses
(0 all equal, 1 not, 77 skipped). The emulator counts instructions, not
time: no cache, no flash wait state, no pipeline is modelled.
`qemu/setup.sh` holds the tools, the build and the run shared by both
scripts.

What differs from the board's build, and why:

- the link is BE-8 (`-Wl,--be8`): QEMU's v7 cores do not run BE-32 code.
  The objects are the board's: the compiler's `-mbe32` (or `-mbe8`)
  only selects the link's format (objects compiled either way are
  identical but for the command line in their debug information), and
  the 170 objects of `evc/` match those of `build.sh` byte for byte once
  the debug information is stripped;
- the start (`qemu/qemu_start.S`) and the memory map (`qemu/qemu.ld`,
  `-XLOADER=USER`) are this directory's: the runtime's `crt0` sets up the
  chip's registers, absent on the machine `none`. The start sets
  `CPSR.E` (`setend be`): QEMU's reset leaves the data little endian even
  with `cfgend=on`. It fills the main stack (64 KiB) with a pattern for
  its high-water mark;
- the binder tolerates (`-t`) the partition-wide check of
  `evc/restrictions.adc`, which the environment's units (floating point,
  an access to a subprogram) do not keep;
- output by semihosting (a file on the PC's side), the last chance
  handler included, in place of the chip's serial line.

Measured on the scenario: equal to the golden; the main stack's
high-water mark (with the environment's frames), the instructions per
cycle (`-icount shift=0`, the core's cycle counter `PMCCNTR`, which QEMU
gives though its `ID_DFR0` says no performance monitor): see the line
the program prints. Not shown: the board's BE-32 link, the startup, the
peripherals, the time of the board, the RAM's ECC, the lockstep.

## Target facts the code relies on

**Memory map** (TMS570LC4357, runtime `ld/tms570.ld`):

| Region | Address | Size | Use |
|---|---|---|---|
| Flash (ECC) | `0x0000_0000` | 4 MB | code and constants (`LOADER=FLASH`) |
| RAM (ECC) | `0x0800_0000` | 512 kB | data, bss, stacks |
| RAM at 0 | `0x0000_0000` | 512 kB | after swapping flash and RAM (BMMCR1), for `LOADER=LORAM` debugging |
| Peripherals | `0xFC00_0000`.. | | RTI, ESM, SCI, EMAC, … |

The runtime's `common.ld` reserves a 20 kB main stack and 2 kB of
exception-mode stacks; `__stack_size` overrides the main stack.

**Endianness.** The TMS570 is big-endian, BE-32 (word-invariant, not the
BE-8 of later ARM cores): `-mbig-endian -mbe32`, and the ELF header shows
no `EF_ARM_BE8` flag. Every multi-byte field on any wire (the DMI protocol,
the SUBSET-026 bit strings, the ports) is read and written byte by byte,
never through an overlay or `Unchecked_Conversion` of a record, so the host
(little-endian), wasm32 (little-endian) and the target agree.

**Floating point.** `Float` is IEEE single precision in the VFPv3-D16, hard
float ABI (`Tag_ABI_VFP_args: VFP registers`). `Long_Float` also runs in
hardware, but the plan excludes it from the on-board.

**`Stream_Element_Offset` is 64-bit** (`Long_Long_Integer`). Comparisons,
additions and subtractions are inline, but a division or `mod` on it calls
libgcc (`__aeabi_ldivmod`), which is why the big-endian libgcc is needed.
Index arithmetic of the kernel is better done in 32-bit types.

**Runtime services.** The light runtime has no tasking, no exception
propagation (a raised exception calls `__gnat_last_chance_handler`), no
heap beyond what the linker script leaves, `Ada.Text_IO` on SCI1/LIN1 at
115200 baud, and the elementary functions for `Float`. Clocks as set by
`system_tms570lc43.c`: PLL 300 MHz, HCLK 150 MHz, VCLK 75 MHz, RTICLK
37.5 MHz.

## What a bring-up on the board still needs (phase E8)

- **Startup.** The runtime's `crt0.S` and `system_tms570lc43.c` set up the
  clocks, stacks, `.data` and `.bss`. Still to do: the RAM ECC
  initialisation (automatic RAM initialisation via `MINITGCR`/`MSINENA`)
  before the first RAM access, the CPU self-test (STC) and PBIST at power
  on, and enabling the flash ECC checks, as TI's HALCoGen startup does.
- **Linker script.** Our own (`LOADER=USER`) for the flash: vectors at 0,
  code and constants in flash, `.data` loaded from flash, the kernel stacks
  sized from measured use, no heap.
- **RTI timer.** A periodic compare interrupt as the tick of the cyclic
  executive (`EVC_Core.Tick`), with an overrun check.
- **ESM.** Error signalling module: lockstep compare errors, RAM/flash ECC
  errors and clock faults reported and mapped to a safe reaction (trip,
  brakes) and to the nERROR pin.
- **Watchdog.** The digital windowed watchdog (DWD) fed from the tick.
- **The TIU command watchdog (the platform's part of 4.4.5.1.2).** The
  on-board puts one TIU command record (`EVC_Ports`, the TIU output:
  the command byte and the reasons) in every cycle while it runs, the
  zero command included: it is the heartbeat of the train interface.
  When the on-board fails, `EVC_Core.Enter_Failure` leaves one last
  record, the emergency brake with the reason "failure", and the port
  falls silent. The platform shall supervise these records with a
  watchdog distinct from the software: no TIU command record within the
  watchdog's period means "emergency brake commanded" (SUBSET-034
  2.3.3.3.1), held until the on-board is restarted; the EBC output is
  de-energised, not commanded by the failed software. The period is a
  quantity of the platform, set in its safety case from the cycle time
  of the executive (the RTI tick) and the reaction the vehicle's hazard
  analysis allows: no clause of SUBSET-026, SUBSET-034 or SUBSET-041
  fixes it (SUBSET-041 5.2 gives the delays of the functions that
  apply the emergency brake, not of a failed on-board), so the code
  takes no value for it. In Isolation the on-board is physically
  isolated from the brakes (4.4.3.1.1), the watchdog's output with it.
  - *Every mode, no gate.* The watchdog brakes a silent on-board in
    every mode, Sleeping, Non Leading and Passive Shunting included, and
    takes no input of its own: while the on-board runs, it alone decides
    what it commands. In these three modes a safety critical fault shall
    not stop the train if possible (4.4.6.1.6, 4.4.15.1.5,
    4.4.20.1.10): the on-board memorises it and keeps sending its
    command record every cycle until the mode is left, then enters the
    failure (`EVC_Core.Enter_Failure`, `EVC_Core.Tick`). Only an on-board
    that falls silent, by a fault it cannot handle, is braked by the
    watchdog there.
  - *Power-up.* From power-up until the first TIU command record the
    emergency brake is applied: the EBC output is de-energised until
    the on-board commands it. This is the platform's own (SUBSET-034
    2.3.3.1 defines the two values of the output only).
  - *A late take.* The records reach the watchdog through the host's
    take (`EVC_Core.Take_Outputs`). A host that takes the outputs later
    than the watchdog's period trips the watchdog, and that is the safe
    reaction: the emergency brake (the period being the platform's
    quantity).
  - *The host's buffer.* A take moves whole records in their order; a
    record that does not fit stays queued with those behind it. A host
    buffer smaller than a record queued takes nothing from that record
    on, so the command record behind it is replaced every cycle and
    never taken, and the watchdog brakes. The minimum host buffer is
    `EVC_Outbox.Take_Room` = 2048 + 528 + 6 = 2582 bytes (the queue's
    `Capacity`, the `Failure_Room` of a failure's own records, the
    `TIU_Command_Room`): it takes everything queued in one take. The hosts of
    the repository meet it: `Sim_Onboard_Env` (the bench environment) with
    that size, the test buffers `EVC_Test_Support` and
    `EVC_Test_Procedures` with that size, `S076_Bench` with
    `Capacity + 16` taken until empty; the fuzzer takes buffers of
    `Capacity` and of random sizes on purpose.
- **DMI link.** Ethernet (EMAC and PHY of the LaunchPad) with a small
  UDP/IP or a raw frame format, with CRC and sequence numbers; the SCI
  (115200 baud through the XDS110 USB bridge) as the first, slower link.
  The byte stream feeds `DMI_Link` as on the host.
- **The other ports** (BTM, RTM, odometer, TIU, JRU) over SCI, CAN
  (DCAN) or the same Ethernet link, from the bench simulator.
- **Flashing and debugging.** The XDS110 on the LaunchPad with OpenOCD
  (TMS570 support) or TI UniFlash, and `arm-eabi-gdb` from the toolchain.
- **Measurements.** Worst-case execution time of one tick, stack use
  (`-fstack-usage`), flash and RAM use against the budget.
- **The installation configuration in flash** (see below).

### The installation configuration in flash (E8, not built yet)

The configuration of the vehicle installation (brake interfaces of
SUBSET-026 3.13.2.2.6 to 3.13.2.2.8, traction cut-off, the service brake
failure detection, the antenna from each cab: `evc/evc_config.ads`) is
data, not code: the same on-board binary runs on every vehicle, and the
configuration is flashed with it as a separate block.

- **The block.** A section of its own, `.evc_config`, at a fixed address
  in our linker script (`LOADER=USER`), in a flash sector that holds
  nothing else, so that the configuration is erased and written without
  touching the code (the sector is chosen from the sector map of the
  TMS570LC4357 data sheet when the script is written; the image needs
  36 bytes, a whole sector is reserved). The script only reserves it and
  names its bounds for the startup:

  ```
  MEMORY
  {
    FLASH  (rx) : ORIGIN = 0x00000000, LENGTH = <code>
    CONFIG (r)  : ORIGIN = <config sector>, LENGTH = <sector size>
    RAM    (rw) : ORIGIN = 0x08000000, LENGTH = 512K
  }
  SECTIONS
  {
    .evc_config (NOLOAD) :
    {
      __evc_config_start = .;
      . = . + LENGTH(CONFIG);
      __evc_config_end = .;
    } > CONFIG
    ...
  }
  ```

  `NOLOAD`: the binary of the on-board carries no configuration.
- **The image.** The byte image of `test/tools/evc_config.py` (the text
  form of the vehicle, e.g. from `ports/hosted/evc.cfg`, to the image:
  magic, version, length, the fields little endian, CRC-32), written
  unchanged at the start of the sector by the flashing tool, e.g.
  OpenOCD `flash write_image erase evc.img <config sector> bin`, or
  UniFlash with the binary at that address. The fields are read byte by
  byte, so the big-endian target reads the same image as the host.
  The CRC covers what the flash ECC does not (a wrong or half-written
  image); the version keeps an old image from being read by a newer
  on-board.
- **The startup.** Before `EVC_Core.Initialise`, while the on-board is
  in No Power, the target main passes the block to `EVC_Core.Configure`:
  an array of bytes at `__evc_config_start` of the length
  `__evc_config_end - __evc_config_start` (declared with `Import` and
  `Address` in the main, which is not SPARK; `EVC_Config` reads the
  image at the start of the block and ignores the rest of the sector,
  erased to `16#FF#`). When `EVC_Config.Last_Status` is not `Accepted`
  (an erased sector gives a bad magic) the main does not start the
  cyclic executive: the on-board stays silent and the fail-safe train
  interface keeps the emergency brake, as the hosted main refuses to
  start. `EVC_Config.Default` is for the tests and the bench, not for a
  vehicle.
