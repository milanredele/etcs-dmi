# etcs-dmi

## The ETCS Driver Machine Interface and the ETCS on-board, in Ada

This repository holds two programs of the European Train Control System
(ETCS) that talk to each other over one wire protocol:

- **the DMI** ([dmi/](dmi/)), the cab display that tells a train driver
  how fast the train may go, where it has to brake, which mode and level
  the on-board is in and what lies ahead, with its touch screen and
  data entry: ERA_ERTMS_015560 v4.0.0, the touch screen layout;
- **the ETCS on-board** ([evc/](evc/)), the computer that supervises the
  train: the modes and levels, the movement authority, the speed and
  distance monitoring, balise and radio messages, the juridical records:
  SUBSET-026 v4.0.0;
- between them one wire protocol: [common/](common/) holds it as the DMI
  and the hosts build it, with the link layer of the boxes; the on-board
  frames the same messages in a SPARK unit of its own.

Both are written in Ada 2012; every unit of the on-board is SPARK, and
gnatprove proves it free of run-time errors. Nothing is used but GNAT
and its run-time library: no external library, no operating system, no
dynamic allocation in the code that runs on a target. The targets are
small boards: the on-board is cross-built for TI's TMS570LC4357, a
Cortex-R5F safety microcontroller, and the DMI for a Cortex-M7 and a
32-bit RISC-V core (the DMI's board is Waveshare's ESP32-P4 kit). The
same Ada sources also build to WebAssembly and run in a browser.

[![The browser test bench: the DMI driven by the ETCS on-board of evc/ in Full Supervision, level 1, ceiling speed monitoring, after a start of mission by touch](doc/images/bench.png)](https://milanredele.github.io/etcs-dmi/)

*The browser bench with the simplified on-board `EVC_Mock`, which the
screenshot script selects; the page's default is the ETCS on-board of
[evc/](evc/).*

## State

Each number below was printed by the command next to it on 2026-12-14
(master `0d300aee`); run the command to see today's.

| What | 2026-12-14 | Command |
|---|---|---|
| DMI regression checks (rendered screens compared with golden frames, sounds, a simulated mission) | 2557, 0 failures | `obj/dmi_test` |
| On-board regression checks | 19030, 0 failures | `obj/evc_test` |
| On-board clauses of SUBSET-026 in the coverage matrix ([doc/TRACE-SUBSET-026.csv](doc/TRACE-SUBSET-026.csv)) | 2398: 2361 done, 29 not applicable, 8 deferred | `python3 doc/SRS/tools/trace_subset026.py --summary` |
| SPARK proof of the on-board | 19643 checks, none unproved (and 262 of the link layer, 335 of the network layers, 206 of the memory routines) | `evc/prove.sh` (run on 2026-12-14 for the merge of the last round of work; about twelve minutes without a cache) |
| ERA's SUBSET-076 test sequences replayed against the whole on-board | 3212: 1591 passed (29 with a correction), 889 failed, 732 blocked | `obj/evc_s076_run` (needs the sequences, which are not in this repository) |

A matrix row is "done" when its note names the unit and the test that
implement it: that is our classification, not a conformity verdict. The
runner's line is the outside measure, and about half of ERA's sequences
do not pass yet; "blocked" means a step needs something the runner or the
on-board does not model (a radio feature, another system version, a
national system), and the steps after it are not run.

The DMI is complete for its scope (the September 2026 audit's backlog is
closed, [PLAN.md](PLAN.md) §7). The on-board was built in phases E0 to E7
(foundation, language, position, supervision, modes and procedures of
level 1, the radio of level 2, special functions, compatibility); E8,
the boards, is under way ([doc/EVC-PLAN.md](doc/EVC-PLAN.md) §22). Nothing
has run on real hardware yet: the target builds run under QEMU (the
on-board on a Cortex-R5F, the DMI on a Cortex-M7 and on RISC-V) and the
DMI's board under Espressif's ESP emulator.

## What this is not

- **Not certified and not for use on a train.** No safety case, no
  assessment; nothing here claims conformance with EN 50128 / EN 50716.
- **Not affiliated** with the European Union Agency for Railways (ERA) or
  with any supplier of ETCS equipment.
- **The specifications** are ERA's public documents; those the code is
  written against are included under [doc/SRS](doc/SRS/README.md) as PDF
  and as searchable markdown. **ERA's SUBSET-076 test sequences are not
  in this repository**: only part 7 of SUBSET-076 (its scope) is under
  doc/SRS; the sequences are converted by a separate repository, and
  without them the check runs the runner's own small fixture
  ([test/s076-sample/](test/s076-sample/)).
- **Out of scope by decision**: the national systems (NTC, chapters 9
  and 12 of the DMI specification) and the soft-key variant of the DMI.

## See it run

The repository's GitHub Pages site,
<https://milanredele.github.io/etcs-dmi/>, has the browser bench under
`test/wasm/`: the DMI and the on-board compiled to WebAssembly, the
driver's desk, the track and the train, and a configurable wire between
the two boxes (latency, loss, corruption, a cut). The site shows what was
last published, not necessarily this commit.

To run the bench from a checkout: `test/wasm/build.sh` builds the
modules (natively with the toolchain of
[test/wasm/setup-native-toolchain.sh](test/wasm/setup-native-toolchain.sh),
else in the Docker image of [test/wasm/Dockerfile](test/wasm/Dockerfile)),
then serve the repository and open the page:

```bash
test/wasm/build.sh
python3 -m http.server 8000    # then open http://localhost:8000/test/wasm/
```

| | |
|---|---|
| ![Target speed monitoring with the planning area](doc/images/dmi_tsm.png) | ![Train data entry during start-up](doc/images/dmi_data_entry.png) |
| Target speed monitoring: braking towards a 100 km/h restriction, the planning area on the right (`mission_tsm`) | Train data entry in the start-up dialogue (`startup_train_data_filled`) |

The two screens are golden frames of `obj/dmi_test`, rendered with
[test/tools/frame2png.py](test/tools/frame2png.py).

## Build and check

GNAT 15 and gprbuild, from [Alire](https://alire.ada.dev/) (`alr build`)
or on the `PATH`. On macOS 27 and later name a deployment target first
(GNAT 15 derives one the system's clang refuses); if the link fails with
`library not found for -lSystem`, point GNAT at the SDK as well:

```bash
export MACOSX_DEPLOYMENT_TARGET=15.0
export SDKROOT=$(xcrun --show-sdk-path) LIBRARY_PATH=$(xcrun --show-sdk-path)/usr/lib
```

Then, in five commands:

```bash
gprbuild -P etcsdmi.gpr       # or: alr build; every program into obj/
obj/dmi_test                  # the DMI's regression runner
obj/evc_test                  # the on-board's
test/check.sh                 # everything: builds, tests, fuzzers, checkers
evc/prove.sh                  # the SPARK proof (gnatprove 15 on the PATH)
```

`test/check.sh` is the check a change has to pass; the proof and the
cross build (`ports/tms570/build.sh`) are apart because they take long.
The SUBSET-076 runner finds the sequences in `../etcs-subset076` or
`$S076_CHECKOUT` and skips them when they are absent.

## Where everything is

- [AGENTS.md](AGENTS.md): the map of the tree (every directory, test
  program and tool) and the rules every change follows; it is kept
  current with each change.
- [doc/guide/](doc/guide/index.md): ETCS from the driver's seat, in
  stories that run on the website.
- [doc/dev/](doc/dev/index.md): the developer documentation.
- [PLAN.md](PLAN.md): the DMI's plan and its audit,
  [doc/AUDIT-2026-09.md](doc/AUDIT-2026-09.md).
- [doc/EVC-PLAN.md](doc/EVC-PLAN.md): the on-board's plan, its phases
  and the record of every round of work.
- [doc/BACKLOG.csv](doc/BACKLOG.csv): the open items that are neither a
  clause of the matrix nor a failing test sequence
  (`python3 test/tools/backlog.py --open`).
- [doc/SRS/](doc/SRS/README.md): the specifications, with
  `doc/SRS/tools/clause.py` to print a clause (`clause.py 3.6.5.1.4`,
  `--dmi` for the DMI's).
- [LICENSE](LICENSE): the GNU General Public License version 3;
  [test/efs/](test/efs/) is data derived from ERTMSFormalSpecs under the
  EUPL v1.1 ([test/efs/LICENSE](test/efs/LICENSE)).

## Working with an AI agent

The project is also a test of agentic AI in the development of reliable
software. Since August 2026 (commit `e0c7394`) the code has been written
by AI coding agents ([Claude Code](https://claude.com/claude-code)) that
plan, write, build, test and prove on their own over many steps, under
the owner's direction and decisions; those commits carry a
`Co-Authored-By` trailer. The question is what it takes to trust the
result. How the work runs today:

- **The specification is the only authority.** It is in the repository
  as searchable text with tools to print a clause, a table's page and the
  clauses that cite one. The code names the clauses it implements in
  `@req` tags, which the matrix check holds against the rows of
  [doc/TRACE-SUBSET-026.csv](doc/TRACE-SUBSET-026.csv).
- **Behaviour is pinned by executable checks**: golden frames and
  records, the proof, ERA's test sequences with a baseline that fails on
  any sequence that stops earlier than before. A changed golden frame is
  described by a reviewer that does not know the intent, then judged
  against it, before it is re-recorded.
- **A choice the specification leaves open is the owner's.** An agent
  that meets one stops, writes the options with a recommendation, and
  goes on with other work; the decisions are recorded in
  [doc/EVC-PLAN.md](doc/EVC-PLAN.md) and are premises for later work.
- **Rounds of packages.** A coordinating session cuts the work into
  packages; each package is an agent in its own git worktree with a
  written brief (its units, its backlog ids, a budget of tool calls, what
  "done" means). The coordinator merges the branches, runs the whole
  check and the proof, and records the round in the plan. After every
  merge a separate agent reviews the round blind: it re-derives the
  verdicts from the code and the specification without reading the
  packages' own. The process is measured per agent in
  [doc/ROUNDS.csv](doc/ROUNDS.csv) (`test/tools/rounds.py`).
- **The rules learnt on the way** are in [AGENTS.md](AGENTS.md), which
  every agent reads first.

This is an experiment, not a certified development process.

## Fonts and symbols

The fonts are bitmaps in Ada source: GNU FreeSans and FreeSansBold
(chosen for their licence and their likeness to Helvetica, which the DMI
specification recommends), rendered at the heights the specification
asks for by [utils/gen_fonts.sh](utils/gen_fonts.sh) with
[utils/ttf2ada.c](utils/ttf2ada.c), the font release pinned by digest.
The symbols are ERA's bitmaps in Ada source; where ERA's files carry
colours other than the specified ones (scaling or compression
artefacts), the specified colour replaced them.
