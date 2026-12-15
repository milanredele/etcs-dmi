# Architecture

This chapter is the map: the two programs and the wire between them, the
directories, the one shape both cores share and who calls them, and how
the code keeps the rules of a small target (no heap, no exceptions, no
tasks).

## Two products and a wire

**The DMI** (Driver Machine Interface) is the cab display: it shows the
driver the speed, the permitted speed, the mode, the planning of the
line ahead, and takes the driver's touches. Its specification is
ERA_ERTMS_015560 v4.0.0, under
[doc/SRS/ERA_ERTMS_015560_v400/](../SRS/ERA_ERTMS_015560_v400/). Its code
is [dmi/](../../dmi/).

**The on-board**, also called the EVC (European Vital Computer), is the
ETCS computer of the train: it reads the balises (transponders between
the rails that send telegrams), the radio, the odometer and the train's
inputs, supervises the speed and the authority to move, commands the
brakes, and tells the DMI what to show. Its specification is
SUBSET-026 v4.0.0, under [doc/SRS/SUBSET-026_v400/](../SRS/SUBSET-026_v400/README.md).
Its code is [evc/](../../evc/).

Between the two runs **one wire protocol**, declared in
[common/dmi_protocol.ads](../../common/dmi_protocol.ads): a message is a
type byte, a length of four bytes and the payload. The DMI, the
simulators and the hosts build that package. The on-board does not: it
works on Ada.Streams and is not SPARK, so the on-board frames its few
messages itself in [EVC_DMI_Port](../../evc/evc_dmi_port.ads), whose
constants `evc_test` checks against those of `DMI_Protocol`. Between
two separate boxes every message is carried in a frame of the link
([common/dmi_link_frame.ads](../../common/dmi_link_frame.ads)) with a
sequence number, the on-board's time and a CRC; the
[protocol](protocol.md) chapter has the details. The two cores
never see the link: they take and give the plain messages.

## The tree

| Directory | What it holds |
|-----------|---------------|
| [dmi/](../../dmi/) | the DMI: `DMI_Core`, the areas of the screen (`Display.*`), windows, data entry, texts, sounds; fonts and symbols as Ada constants |
| [evc/](../../evc/) | the on-board, every unit in SPARK; [evc/language/](../../evc/language/) the telegram and message codec, generated |
| [common/](../../common/) | the protocol as the DMI and the hosts build it (`DMI_Protocol`) and the link between the boxes; the on-board's own project builds neither: it frames the same messages itself (`EVC_DMI_Port`, below) |
| [sim/](../../sim/) | the environment of the bench and the runners: track, train, odometer, an automatic driver, a radio block centre, and `EVC_Mock`, a simplified on-board the DMI's tests were recorded against |
| [ports/](../../ports/) | the hosts: [hosted/](../../ports/hosted/) mains over TCP, [board/](../../ports/board/) the board's cycle, [bench/](../../ports/bench/) the tunnel to a PC, [net/](../../ports/net/) Ethernet to UDP, [mem/](../../ports/mem/) memcpy and its kin, [tms570/](../../ports/tms570/README.md), [dmi/](../../ports/dmi/) and [esp32p4/](../../ports/esp32p4/README.md) the targets |
| [test/src/](../../test/src/) | the regression runners, the fuzzers, the host tests |
| [test/golden/](../../test/golden/) | the golden frames and records, as SHA-256 digests |
| [test/wasm/](../../test/wasm/) | the WebAssembly glue and the browser bench |
| [test/tools/](../../test/tools/) | the checkers and helpers in Python and node |
| [site/](../../site/README.md) | the website around these chapters |
| [doc/](../) | the specifications ([doc/SRS/](../SRS/README.md)), the coverage matrix, the plans, the backlog |
| [utils/](../../utils/) | the C programs that turn a font or a bitmap into Ada source |

## One shape for both cores

Both cores are packages without tasks and without I/O. A host gives
them bytes and time, and takes bytes back. Their entry points:

| | [DMI_Core](../../dmi/dmi_core.ads) | [EVC_Core](../../evc/evc_core.ads) |
|---|---|---|
| start | `Initialise` | `Initialise`, or `Power_Up` with what was kept without power |
| a message in | `Handle_Message (The_Type, Payload)` | `Handle_Input (Port, Payload)`: latched until the next cycle |
| time passes | `Tick (Dt_Ms)` | `Tick (Dt_Ms)`: one whole cycle |
| out | `Render` into the frame buffer; `Take_Outbox` for the messages to the on-board | `Take_Outputs`: the records of every port |

The on-board has ports, one value of `Port_T` in
[evc/evc_ports.ads](../../evc/evc_ports.ads) each: `BTM` (the balise
reader), `RTM` (the radio), `Odometer`, `TIU` (the train interface),
`DMI`, `ATO` (automatic train operation), `JRU` (the juridical recorder)
and `LTM` (the Euroloop reader). Its outputs are records tagged with
their port, so one buffer carries all of them.

The cores do not know who calls them. The callers:

| Host | DMI | On-board |
|------|-----|----------|
| a native program on the desk, over TCP to the hub of [test/tools/server.js](../../test/tools/server.js) | [ports/hosted/dmi.adb](../../ports/hosted/dmi.adb) | [ports/hosted/evc.adb](../../ports/hosted/evc.adb), in the bench's environment |
| the browser | [test/wasm/dmi_wasm.adb](../../test/wasm/dmi_wasm.adb) | [test/wasm/onboard_wasm.adb](../../test/wasm/onboard_wasm.adb) |
| the bench's environment | | [sim/sim_onboard_env.ads](../../sim/sim_onboard_env.ads): one `Step` is one cycle |
| a board | [ports/dmi/dmi_light_main.adb](../../ports/dmi/dmi_light_main.adb), [ports/esp32p4/link/](../../ports/esp32p4/link/) | [ports/board/board_executive.ads](../../ports/board/board_executive.ads): `Start`, then `Step` |
| the tests | [test/src/dmi_test.adb](../../test/src/dmi_test.adb) and its scenarios | [test/src/evc_test.adb](../../test/src/evc_test.adb), the SUBSET-076 runner, the fuzzers |

The bench's environment, [Sim_Onboard_Env](../../sim/sim_onboard_env.ads),
is what the browser, the native main and `evc_test` share: the line of
balise groups, the train's dynamics, the odometer, the driver. On the
website the next demo runs it: the driver's start of mission, then the
train on the line; pause it and step one cycle to see what one `Tick`
changes.

<!-- demo: mission preset=default -->

## The rules of a small target

The on-board is meant for TI's TMS570LC4357 (a Cortex-R5F) and the DMI
for a Cortex-M7 or a 32-bit RISC-V core, both with GNAT's light runtime:
no tasks, no heap, no exception that propagates, no files. The same
sources build to WebAssembly with the same limits. The code keeps them
in three ways.

- **The compiler enforces them for the on-board.**
  [evc/restrictions.adc](../../evc/restrictions.adc) is a file of
  `pragma Restrictions` that [etcs_evc.gpr](../../etcs_evc.gpr) applies
  to every unit of `evc/`: no allocators, no exception handlers, no
  recursion, no tasking, no dispatching, no access to subprograms, no
  floating point, among others. The network layers and the memory
  routines are compiled with the same file.
- **Everything is static.** A table has a fixed size, chosen as a
  constant; a profile store, for one, has its own capacity
  (`EVC_Profiles.Store_T (Capacity)` in
  [evc/evc_profiles.ads](../../evc/evc_profiles.ads)). Code that runs on
  a target keeps file I/O and GNAT-only packages out: those live in
  `test/src/` (for instance `Display.Screen.Files`, the frame dumps of the
  tests, [test/src/display-screen-files.ads](../../test/src/display-screen-files.ads)).
- **Nothing raises.** No message, input, touch or tick may raise in
  `dmi/`, `evc/` or `common/`: a runtime without exception propagation
  stops the program on the first one. A message of the wrong shape is
  ignored, a value is clamped, or nothing is drawn. For the on-board the
  proof shows it ([proof](index.md#chapters) chapter); for both it is
  tested by execution: [test/src/dmi_fuzz.adb](../../test/src/dmi_fuzz.adb)
  and [test/src/evc_fuzz.adb](../../test/src/evc_fuzz.adb) feed random,
  damaged and well-shaped messages and count what raised; the check
  wants `raised: 0`.

Every unit of `evc/` is SPARK (`SPARK_Mode => On`), the subset of Ada
that gnatprove can prove. The DMI is plain Ada 2012.

## Try it

1. Build and run the native pair: `gprbuild -P etcsdmi.gpr`, then
   `obj/evc_fuzz 20000`. It prints one line per phase (the ports, the
   stored information, the link, the kept image), each ending with
   `raised: 0`.
2. Run `obj/dmi_fuzz 20000 7`: the DMI's fuzzer with the seed 7; its
   last line is `steps: 20000  raised: 0  distinct sites: 0`.
3. Find the hosts that run a cycle of the on-board:
   `grep -rln "EVC_Core.Tick" ports sim test/wasm` lists the board's
   executive, the bench's environment and the replay under QEMU of
   `ports/tms570/` with its scripts (the browser's and the native mains
   reach `Tick` through the environment; `test/src/` adds the tests).
4. Read the restrictions the compiler enforces: `cat evc/restrictions.adc`.
