# Building

Everything builds on the host with one compiler and one build tool:
GNAT 15 and gprbuild. The other toolchains (WebAssembly, the cross
compilers, the emulators, the prover) are optional: a script that needs
one says so and skips. This chapter lists what to install, what each
project file builds, what the whole check runs, and what "green" means.

## The host's toolchain

The host build needs GNAT 15 (`gnat_native`) and gprbuild. The simplest
source is [Alire](https://alire.ada.dev/), Ada's package manager: install
it, then let it fetch the two toolchains from a directory **outside**
this repository (`alr toolchain --select`). Alire keeps them under
`~/.local/share/alire/toolchains/`. The repository has an
[alire.toml](../../alire.toml), but the project's scripts never run
`alr` in the repository: [test/check.sh](../../test/check.sh) puts every
`gnat_native_*/bin` and `gprbuild_*/bin` it finds there on the `PATH`
itself. To call gprbuild by hand, put the same two directories on your
`PATH`.

On macOS the link needs the SDK, and from macOS 27 on the compiler needs
a deployment target that the system's clang accepts. `test/check.sh` and
[evc/prove.sh](../../evc/prove.sh) set both themselves when they are
unset; by hand:

```sh
export SDKROOT=/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk
export LIBRARY_PATH="$SDKROOT/usr/lib"
export MACOSX_DEPLOYMENT_TARGET=15.0
```

Without the last line every compile fails with "invalid version number
in '-mmacosx-version-min=18.0'": GNAT 15 derives the target from the
kernel's version, a number the clang it calls refuses.

## The optional toolchains

Each is installed outside the repository by a script of the repository
(by default under `~/.local/share/etcs-dmi`, the variable `ETCS_TOOLS`).
None is needed by `test/check.sh`.

| Toolchain | Installed by | Used by | Without it |
|-----------|--------------|---------|------------|
| GNAT-LLVM with the AdaWebPack runtime (wasm32) | [test/wasm/setup-native-toolchain.sh](../../test/wasm/setup-native-toolchain.sh) (an Apple Silicon Mac), or the image of [test/wasm/Dockerfile](../../test/wasm/Dockerfile) | [test/wasm/build.sh](../../test/wasm/build.sh): `dmi.wasm`, `evc.wasm`, `onboard.wasm` | `build.sh` uses Docker; without either, no browser bench and no live demos |
| GNAT for `arm-eabi` with a big-endian light runtime for the TMS570 | [ports/tms570/setup-toolchain.sh](../../ports/tms570/setup-toolchain.sh) | [ports/tms570/build.sh](../../ports/tms570/build.sh), `qemu.sh`, `stack.sh` | no cross build of the on-board |
| QEMU (`qemu-system-arm`, and its RISC-V system for the DMI) | your package manager | [ports/tms570/qemu.sh](../../ports/tms570/qemu.sh), [ports/dmi/run.sh](../../ports/dmi/run.sh) | the run prints a line with `SKIPPED` and exits 77 |
| GNAT for `arm-elf` and `riscv64-elf` with light runtimes for a Cortex-M7 and RV32 | [ports/dmi/setup-toolchain.sh](../../ports/dmi/setup-toolchain.sh) | `ports/dmi/run.sh`, the ESP32-P4 programs | exit 77 |
| Espressif's ESP Emulator | [ports/esp32p4/setup-emulator.sh](../../ports/esp32p4/setup-emulator.sh) | [ports/esp32p4/run.sh](../../ports/esp32p4/run.sh) | exit 77 |
| gnatprove 15 | `alr get gnatprove` outside the repository, its `bin/` on the `PATH` (the header of `evc/prove.sh`) | `evc/prove.sh` | no proof |

Two sets of test data live in sibling checkouts, not in this repository,
for reasons of licence and size: the ERTMSFormalSpecs model
(`../ERTMSFormalSpecs` or `$EFS_CHECKOUT`) and the converted SUBSET-076
sequences (`../etcs-subset076` or `$S076_CHECKOUT`). Without them their
checks run what the repository holds and say so (the
[testing](testing.md) chapter has the details).

## The project files

| Project | Builds | Objects |
|---------|--------|---------|
| [etcsdmi.gpr](../../etcsdmi.gpr) | everything on the host: the hosted mains of [ports/hosted/](../../ports/hosted/), the test runners, the fuzzers and the host tests of [test/src/](../../test/src/) (its `Main` list) | `obj/` (`ETCS_BUILD=debug`: `obj/debug`, without optimisation) |
| [etcs_evc.gpr](../../etcs_evc.gpr) | the on-board alone (`evc/`, `evc/language/`), with its style checks and the restrictions of [evc/restrictions.adc](../../evc/restrictions.adc); no main | `obj/evc` |
| [etcs_link.gpr](../../etcs_link.gpr) | the link layer of [common/](../../common/) and the instances its proof needs | `obj/link` |
| [ports/net/net.gpr](../../ports/net/net.gpr), [ports/mem/mem.gpr](../../ports/mem/mem.gpr) | the network layers and the memory routines with the on-board's switches and restrictions | `obj/net`, `obj/mem` |
| [ports/bench/bench_pc.gpr](../../ports/bench/bench_pc.gpr), [bench_board.gpr](../../ports/bench/bench_board.gpr) | the two sides of the bench's tunnel | `obj/bench_pc`, `obj/bench_board` |
| [test/wasm/etcsdmi_wasm.gpr](../../test/wasm/etcsdmi_wasm.gpr) | the three WebAssembly modules (`Target` `llvm`) | `test/wasm/obj` |
| [ports/dmi/dmi_light.gpr](../../ports/dmi/dmi_light.gpr) | the DMI on a bare core, for `ports/dmi/run.sh` | `obj/dmi_light/` |
| `ports/tms570/qemu/evc_qemu.gpr`, `ports/esp32p4/*/*.gpr`, `ports/net/qemu/net_qemu.gpr` | the target programs, each built by its own script | under `obj/` |

The host build is optimised (`-O2`), warns about everything (`-gnatwa`)
and compiles on every core (`-j0`): the switches are in the packages
`Builder` and `Compiler` of `etcsdmi.gpr`. So:

```sh
gprbuild -P etcsdmi.gpr       # every host program into obj/
obj/dmi_test                  # the DMI's regression runner
obj/evc_test                  # the on-board's
```

## The whole check

[test/check.sh](../../test/check.sh) is the check a change has to pass.
It does two things.

1. **Seven builds, silent.** `etcsdmi.gpr`, `etcs_evc.gpr`, the two
   bench projects, `etcs_link.gpr`, `net.gpr` and `mem.gpr`, each by the
   function `silent_build`: any message of the compiler, a warning or a
   style message included, fails the check and shows its first lines.
2. **The checks, side by side**, each a program on one core, reported in
   a fixed order when all have ended (`CHECK_SERIAL=1` runs them one
   after the other):
   - the test programs: `dmi_test`, `evc_test`, the tunnel, the
     executive, the network, the memory routines, the ESP32-P4's host
     tests;
   - the two fuzzers, `dmi_fuzz` and `evc_fuzz` (`FUZZ_STEPS` sets the
     on-board's steps);
   - the test data: the ERTMSFormalSpecs frames and the SUBSET-076
     sequences (the codec and the runner against its baseline);
   - the checkers of the records: the generated language, the message
     catalogue, the coverage matrix, the backlog, the round statistics,
     the comment rule, the size of a subprogram, the golden review tool,
     and this documentation (`test/tools/site_docs.py --check`).

**Green** means three things: the builds printed nothing, every check
exited 0, and the last line is `check.sh: ok`. A failing check prints
its last twelve lines and a line `check.sh: FAILED:` with its command
and its exit status, and the script exits with that status.

Not in the check, because they take long or need an optional tool: the
proof (`evc/prove.sh`), the cross build and the stack
(`ports/tms570/build.sh`, `stack.sh`), the target runs under QEMU and the
emulator, and the wasm build with its node tests. Those scripts exit 77
when a tool is missing: **77 is a skip, never a pass**, and a script that
chains them must tell the two apart.

## How long

Measured on 2026-12-14 on an Apple Silicon laptop with every core free;
run the command to see yours.

| Command | Took |
|---------|------|
| `test/check.sh` from an empty `obj/` | about 3 min 40 s |
| `test/check.sh` after a change of one on-board unit | about 2 min 45 s (the on-board and everything that depends on it compiled again) |
| `test/check.sh` with nothing to compile | about 70 s (the checks alone, side by side: the longest of them sets the time) |
| `test/wasm/build.sh` (native toolchain, the host's build done) | about 20 s |
| `evc/prove.sh`, the full proof with an empty cache | about twelve minutes (the project's estimate, not measured here) |

## Try it

1. Run `test/check.sh`. The last line is `check.sh: ok`; above it, one
   summary line per check, in the order of the script.
2. Break the "no message" rule: in
   [evc/evc_bytes.ads](../../evc/evc_bytes.ads) make the comment of the
   second line longer than 79 columns and run `test/check.sh` again. It
   stops after the on-board's build with
   `check.sh: gprbuild -s -j0 -p -q -P etcs_evc.gpr printed messages (none allowed):`
   and `evc_bytes.ads:2:80: (style) this line is too long`: the style
   checks are switches of `etcs_evc.gpr` (`-gnaty...`), so the host
   build alone would not have said it. Undo the edit.
3. Run `ports/dmi/run.sh arm`. With the toolchains it builds the DMI for
   a Cortex-M7, renders one picture under QEMU and prints `frame: equal`;
   without them, a line `dmi-light: SKIPPED: ...` and the exit status 77.
4. Run `ETCS_BUILD=debug gprbuild -P etcsdmi.gpr` for a build without
   optimisation into `obj/debug`, the one to use under a debugger.
