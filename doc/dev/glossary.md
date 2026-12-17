# Glossary

The terms the other chapters use, each in a sentence or two, with the
clause that defines it or the unit where it lives. ETCS's own glossary
is SUBSET-023 (`python3 doc/SRS/tools/clause.py --term "<words>"` prints
its row before the clauses that use the words); the clauses below are
SUBSET-026 v4.0.0's unless another document is named.

## The specifications

| Name | What it is |
|------|------------|
| SUBSET-026 | the system requirements of ETCS: what the on-board does ([doc/SRS/SUBSET-026_v400/](../SRS/SUBSET-026_v400/README.md)); its chapter 9 classifies every clause |
| ERA_ERTMS_015560 | the DMI specification, "DMI" before a clause number in these pages (`clause.py --dmi`) |
| SUBSET-023 | the glossary of ETCS |
| SUBSET-027 | the juridical recording: what the on-board records and how |
| SUBSET-034 | the train interface: the on-board's inputs from the train and its outputs to the brakes |
| SUBSET-040 | the engineering rules, among them what the on-board must at least be able to store |
| SUBSET-041 | the performance requirements: delays and accuracies |
| SUBSET-076 | ERA's test sequences for the on-board, run by the SUBSET-076 runner ([testing](testing.md#the-subset-076-sequences)) |

## ETCS

| Term | Meaning | Where |
|------|---------|-------|
| ATO | automatic train operation: a system that drives the train under ETCS's supervision; the on-board's port `ATO` talks to it | `EVC_Ports.Port_T` in [evc/evc_ports.ads](../../evc/evc_ports.ads); `sim/` holds a simulated one |
| balise, balise group | a transponder on the track that the train's antenna reads as it passes, sending a telegram; one to eight balises with the same identity form a group, whose telegrams together are one message | 3.4.1; [EVC_Balise_Groups](../../evc/evc_balise_groups.ads) |
| braking curve | the speed the train must keep below to stop at a target, computed back from the target with the train's brakes; there are several (emergency, service, indication) | 3.13.8; [EVC_Curves](../../evc/evc_curves.ads) |
| cab, active cab | the driving desk at one end of the train; the active cab is the one the driver works from. A DMI of a cab that is not active shows a dark screen | SUBSET-023 "CAB, ACTIVE"; `MSG_DARK_SCREEN` in [common/dmi_protocol.ads](../../common/dmi_protocol.ads) |
| DMI | the driver machine interface: the touch screen in the cab | ERA_ERTMS_015560; [DMI_Core](../../dmi/dmi_core.ads) |
| emergency brake, service brake | the two brakes the on-board commands; the service brake is the normal one, the emergency brake the strongest and the last resort | 3.13.10; [EVC_Brake_Commands](../../evc/evc_brake_commands.ads) |
| end of authority (EOA) | the place up to which a movement authority lets the train go | 3.8.1 |
| Euroloop | a cable along the track that gives a train in level 1 new information before it reaches the next balise group; the port `LTM` | 3.4.5 |
| juridical recorder (JRU) | the train's recorder of the on-board's events, for an inquiry; the port `JRU` | SUBSET-027; [EVC_Core.Records](../../evc/evc_core-records.ads) |
| level | the way the track sends the train its authority: level 0 (no ETCS on the line), level 1 (by balises), level 2 (by radio) | 2.6; [EVC_Levels](../../evc/evc_levels.ads) |
| LRBG | the last relevant balise group: the group whose place is the reference of the train's position and of the distances the track sends | 3.6.1.3; [EVC_Position](../../evc/evc_position.ads) |
| mode | the on-board's state of supervision, one at a time (the table below); the transitions table says which mode follows which, and by which condition | 4.4, 4.6.2; [EVC_Modes](../../evc/evc_modes.ads) |
| movement authority (MA) | the permission to move up to a place, with its speed at that place and its time-outs | 3.8; [EVC_Movement_Authority](../../evc/evc_movement_authority.ads) |
| odometer | the train's measure of distance and speed; its accuracy is checked and, when impaired, told to the driver | 3.6.8; [EVC_Odometry](../../evc/evc_odometry.ads) |
| on-board, EVC | the ETCS computer on the train; EVC (European Vital Computer) is its name in the code | SUBSET-026; [evc/](../../evc/) |
| permitted speed, target speed | the speed the driver may run at now, and the lower speed a braking curve leads to ahead; both shown on the DMI | 3.13.10; [EVC_SDM](../../evc/evc_sdm.ads) |
| planning | the DMI's view of the line ahead: speed changes, gradients, track conditions | DMI 8.3; [Display.D_Area](../../dmi/display-d_area.ads) |
| radio, RBC | in level 2 the train's authority comes by radio from a Radio Block Centre (RBC), in a communication session; the port `RTM` | 3.5; [EVC_Sessions](../../evc/evc_sessions.ads) |
| start of mission | the procedure the driver goes through before moving: driver identity, level, train data, then the mode to start in | 5.4 |
| static speed profile | the fixed speed limits of the line, sent by the track | 3.11.3; [EVC_Profiles](../../evc/evc_profiles.ads) |
| supervision status | the on-board's judgement of the train's speed against the curves: normal, indication, overspeed, warning, intervention | 3.13.10; [EVC_SDM](../../evc/evc_sdm.ads) |
| telegram | the bits a balise sends: a header and packets, decoded by the generated codec | chapters 7, 8; [EVC_Received](../../evc/evc_received.ads), [evc/language/](../../evc/language/) |
| train interface (TIU) | the on-board's connection to the train: the brakes, the cab's state, traction; the port `TIU` | SUBSET-034; `EVC_Ports` |

The modes the chapters name:

| Mode | Name | Clause |
|------|------|--------|
| NP | No Power | 4.4.4 |
| SB | Stand By | 4.4.7 |
| SH | Shunting | 4.4.8 |
| FS | Full Supervision | 4.4.9 |
| UN | Unfitted | 4.4.10 |
| SR | Staff Responsible | 4.4.11 |
| OS | On Sight | 4.4.12 |
| TR | Trip | 4.4.13 |
| AD | Automatic Driving | 4.4.16 |
| SN | National System | 4.4.17 |
| LS | Limited Supervision | 4.4.19 |
| SM | Supervised Manoeuvre | 4.4.21 |
| SF | System Failure | 4.4.5 |
| IS | Isolation | 4.4.3 |

## The project

| Term | Meaning | Where |
|------|---------|-------|
| abstract state | a SPARK name for a unit's hidden variables, which contracts can name without seeing them | `Abstract_State` in [evc/evc_core.ads](../../evc/evc_core.ads) |
| area | one of the parts A to G of the DMI's screen, each cut into sub-areas (A1, B3, ...) | DMI chapter 5; `Main_Layout` in [dmi/display.ads](../../dmi/display.ads) |
| baseline | the outcome of every SUBSET-076 sequence as last recorded; the runner fails on a sequence that does worse | [test/s076/baseline.csv](../../test/s076/baseline.csv) |
| bench | the simulated world the on-board runs in on a PC or in the browser: a line, a train, an automatic driver | [sim/sim_onboard_env.ads](../../sim/sim_onboard_env.ads), [test/wasm/](../../test/wasm/) |
| COBS | Consistent Overhead Byte Stuffing: an encoding without the byte 0, so that a 0 ends each link frame on a byte stream | [common/dmi_link_frame.ads](../../common/dmi_link_frame.ads) |
| contract | a precondition (`Pre`) and a postcondition (`Post`) on a subprogram, proved by gnatprove | [proof](proof.md#spark-in-three-paragraphs) |
| coverage matrix | one row per on-board clause of SUBSET-026, with its state and the code that implements it | [doc/TRACE-SUBSET-026.csv](../TRACE-SUBSET-026.csv) |
| CRC-32 | the check at the end of every link frame | [common/dmi_link_crc.ads](../../common/dmi_link_crc.ads) |
| cycle, `Tick` | one run of the on-board's steps, from the inputs to the outputs | `EVC_Core.Tick` in [evc/evc_core.ads](../../evc/evc_core.ads) |
| decision | a comment beginning "decision:" where the text of a clause leaves a choice | [traceability](traceability.md#the-tag) |
| demo | a live part of a page of the website, the DMI or the on-board running as WebAssembly | [site/README.md](../../site/README.md) |
| EFS frames | the test frames of ERTMSFormalSpecs, a model of SUBSET-026 3.4.0, converted to scenarios | [test/efs/README.md](../../test/efs/README.md) |
| epoch | the on-board's run, newer at each of its starts; a link frame carries it | [common/dmi_link_frame.ads](../../common/dmi_link_frame.ads) |
| ESP Emulator | Espressif's emulator of the ESP32-P4, under which the DMI's board programs run | [ports/esp32p4/run.sh](../../ports/esp32p4/run.sh) |
| exit 77 | the status of a script that skipped for want of a tool: a skip, never a pass | [building](building.md) |
| failure picture | what a DMI shows when the on-board has been silent for `EVC_Link_Timeout_Ms`, or when the DMI itself failed | [dmi/general_parameters.ads](../../dmi/general_parameters.ads), [the DMI](dmi.md#when-the-on-board-is-silent) |
| flow analysis | gnatprove's first pass: every variable written before read, every global named | [proof](proof.md#spark-in-three-paragraphs) |
| frame | three things: a message of the protocol (type, length, payload); a frame of the link around it; and the DMI's frame buffer, its picture | [common/dmi_protocol.ads](../../common/dmi_protocol.ads), [common/dmi_link_frame.ads](../../common/dmi_link_frame.ads), [dmi/display-screen.ads](../../dmi/display-screen.ads) |
| frame condition | a postcondition saying what a subprogram leaves unchanged | [proof](proof.md#what-is-proved-here) |
| fuzzer | a test that feeds random and damaged inputs and counts what raised | [test/src/evc_fuzz.adb](../../test/src/evc_fuzz.adb), [test/src/dmi_fuzz.adb](../../test/src/dmi_fuzz.adb) |
| ghost | code that exists for the proof only and is not compiled into the program | [proof](proof.md#spark-in-three-paragraphs) |
| gnatprove | the SPARK prover, run by `evc/prove.sh` | [evc/prove.sh](../../evc/prove.sh) |
| golden | a recorded output, kept as its SHA-256 digest, that a test compares with today's | [test/golden/](../../test/golden/) |
| kept data | what the on-board keeps over a loss of power: an image that `EVC_Core.Take_Retained` gives its host to store, read back at the power-up | [evc/evc_retained.ads](../../evc/evc_retained.ads); 4.10, 4.11 |
| lemma | a ghost procedure whose postcondition, proved once, helps another proof | [proof](proof.md#making-a-proof-easier) |
| light runtime | GNAT's smallest runtime for a bare core: no tasks, no exception propagation, no files | [targets](targets.md) |
| link | what carries the protocol's messages between two boxes: frames with an epoch, a sequence, the on-board's time and a CRC | [common/dmi_link_end.ads](../../common/dmi_link_end.ads) |
| loop invariant | a property stated inside a loop that the prover proves for every iteration; without one, a short loop is unrolled | [proof](proof.md#evcprovesh) |
| outbox | the queue of the on-board's output records of a cycle, which a host takes | [evc/evc_outbox.ads](../../evc/evc_outbox.ads) |
| port | one of the on-board's eight connections to the world: BTM (balises), RTM (radio), Odometer, TIU, DMI, ATO, JRU, LTM (Euroloop) | `Port_T` in [evc/evc_ports.ads](../../evc/evc_ports.ads) |
| QEMU | the emulator that runs the cross-compiled code of both boxes on the host | [ports/tms570/qemu.sh](../../ports/tms570/qemu.sh), [ports/dmi/run.sh](../../ports/dmi/run.sh) |
| `@req` tag | a comment line above a declaration naming the clauses it implements, checked against the matrix | [traceability](traceability.md#the-tag) |
| runner | a test program that replays a set of cases: `dmi_test`, `evc_test`, the SUBSET-076 runner | [testing](testing.md) |
| scenario | one case of a runner, a procedure `Scenario_<Name>` that drives a core and checks its outputs | [test/src/evc_test.adb](../../test/src/evc_test.adb) |
| semihosting | a way for a program under an emulator to write files on the host; the target programs give their results so | [ports/tms570/README.md](../../ports/tms570/README.md) |
| signature | the id of a kind of failure of a SUBSET-076 sequence, under which the failures are triaged | [test/s076/triage.csv](../../test/s076/triage.csv) |
| SPARK | the subset of Ada that gnatprove proves; every unit of `evc/` is in it | [proof](proof.md) |
| speed state | the message the on-board sends the DMI every cycle: speeds, supervision status, target | `MSG_SPEED_STATE` in [common/dmi_protocol.ads](../../common/dmi_protocol.ads) |
| step child | one of the private child packages of `EVC_Core`, one per step of the cycle | [the on-board](onboard.md#one-cycle) |
| stored information | what the on-board keeps of the messages it received: the authority, the profiles, the conditions | [evc/evc_stored_information.ads](../../evc/evc_stored_information.ads) |
| triage | the line of a failure signature that says whose it is: a defect of ours, of the runner's model, of SUBSET-076, or a feature not built | [test/s076/triage.csv](../../test/s076/triage.csv) |
| tunnel | the bench's pipe that carries every port of the on-board between a PC and a board | [ports/bench/bench_tunnel.ads](../../ports/bench/bench_tunnel.ads) |
| VC | verification condition: a formula a prover proves to show one check of the code | [proof](proof.md#spark-in-three-paragraphs) |
| watchdog | the chip's timer that resets the board unless the program serves it; the board's executive stops serving it on a fault | [ports/board/board_executive.ads](../../ports/board/board_executive.ads) |
| whole check | `test/check.sh`: every build, test and checker that runs in minutes | [test/check.sh](../../test/check.sh) |
| wide check | a check of 16 VCs or more; `evc/prove.sh` allows a few | [proof](proof.md#evcprovesh) |

## Try it

1. `python3 doc/SRS/tools/clause.py --term "active cab"`: SUBSET-023's
   row for "CAB, ACTIVE", then the clauses that use the words.
2. `python3 doc/SRS/tools/clause.py 4.4.9`: the clauses of Full
   Supervision, with their pages.
3. `grep -n "type Port_T" evc/evc_ports.ads`: the eight ports.
4. `python3 doc/SRS/tools/clause.py --specs`: every document under
   `doc/SRS`, with the number of its clause lines and its PDFs.
