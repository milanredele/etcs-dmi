# Testing

Every test of the repository runs on the host, without a board, and
most run in `test/check.sh` ([building](building.md#the-whole-check)).
This chapter names them, says where a new test goes, and explains the
test data that is not in the repository.

## Goldens

A **golden** is a recorded output that a test compares with today's,
kept as its SHA-256 digest: one line in a `.sha256` file under
[test/golden/](../../test/golden/). A digest is small and exact; when it
differs, the test dumps the actual output so that a person can look at
it.

- A picture of the DMI: the digest of the screen's buffer of colour
  indices, `test/golden/<name>.sha256`; `DUMP=1 obj/dmi_test` writes the
  raw pictures, [test/tools/frame2png.py](../../test/tools/frame2png.py)
  turns one into a PNG ([the DMI](dmi.md#a-picture-and-its-golden)).
- An output of the on-board: the digest of the records of every port
  since a named checkpoint of a scenario,
  `test/golden/evc/<name>.sha256`; `EVC_DUMP=<dir> obj/evc_test` writes
  the records.

`UPDATE=1` on either runner records the goldens again. A golden that
moves with a change of the code is reviewed first with
[test/tools/golden_review.py](../../test/tools/golden_review.py), and
the commit says which goldens moved and why.

## The two regression runners

| Runner | Drives | Scenarios in | Shared helpers |
|--------|--------|--------------|----------------|
| [obj/dmi_test](../../test/src/dmi_test.adb) | `DMI_Core`, with messages and touches | `DMI_Test_<Subject>` packages: supervision, messages, planning, windows, data entry, settings, and more (the `with` list of `dmi_test.adb`) | [Test_Support](../../test/src/test_support.ads) |
| [obj/evc_test](../../test/src/evc_test.adb) | `EVC_Core` through its ports, and the whole chain with `DMI_Core` | `EVC_Test_<Subject>` packages: core, language, position, profiles, supervision, mission, modes, and more (the header of `evc_test.adb` lists each) | [EVC_Test_Support](../../test/src/evc_test_support.ads) |

A new scenario is a public procedure `Scenario_<Name>` in the package of
its subject, called from the runner's main in its place. Each prints a
`FAIL:` line per failed check, and the runner ends with
`checks: <n>  failures: <m>`; `VERBOSE=1` prints the passed checks too.
A scenario of the on-board checks more than digests: it decodes the
outputs (the mode byte the DMI gets, the brake commands, the counts of
rejected inputs) and its messages cite the clause it tests.

## The fuzzers

[obj/dmi_fuzz](../../test/src/dmi_fuzz.adb) and
[obj/evc_fuzz](../../test/src/evc_fuzz.adb) feed their core random
inputs of three kinds (the documented shape with random fields, the
documented length with random bytes, random length and bytes), then link
frames damaged on purpose. Every exception is caught (the native runtime
can) and counted by its place; the check wants `raised: 0`. `evc_fuzz`
also runs a train over balise groups with plausible random packets and
fails when that phase stops covering what it should (its summary line
says what). Arguments: the number of steps, then the seed.

## The ERTMSFormalSpecs frames

ERTMSFormalSpecs (EFS) is an executable model of SUBSET-026 3.4.0 with
test frames. [test/tools/efs_frames.py](../../test/tools/efs_frames.py)
converts its frames from a checkout next to this repository
(`../ERTMSFormalSpecs`, or `--efs`) into scenarios under
[test/efs/](../../test/efs/README.md), which
[obj/evc_efs_test](../../test/src/evc_efs_test.adb) runs against the
on-board's supervision units. A frame that tests a difference between
3.4.0 and 4.0.0 is listed with its reason in `EXPECTED_DIFFERENCES` of
the converter, not edited out.

**Licence.** `test/efs/` is data derived from EFS under the EUPL v1.1
([test/efs/LICENSE](../../test/efs/LICENSE)), not under the GPL of the
repository: nothing else goes there, nothing is edited by hand, and
nothing outside it depends on it (deleting the folder leaves the build
and the check green; the runner and `--check` then skip).

## The SUBSET-076 sequences

SUBSET-076 is ERA's set of test sequences for the on-board. The
sequences are not in this repository: a sibling repository converts
them into the same line-oriented `.scn` format as the EFS frames, at
`../etcs-subset076` (or `$S076_CHECKOUT`). Two programs use them:

- [obj/evc_s076_check](../../test/src/evc_s076_check.adb) decodes every
  telegram and message of the sequences with the on-board's codec. What
  the codec refuses is counted as rejected, not failed: the sequences
  carry data meant to be refused.
- [obj/evc_s076_run](../../test/src/s076_main.adb) replays every
  sequence against the whole on-board through its ports, with `DMI_Core`
  in the loop for the driver's touches and a train model. Each step is
  passed, failed or not judged (with a reason from a fixed list), and
  each sequence passed, failed at a step, or blocked at a step by a
  reason (the steps after it not run).

The runner compares its outcome with the baseline,
[test/s076/baseline.csv](../../test/s076/baseline.csv) (one line per
sequence: outcome, step, reason or failure signature). A sequence that
stops earlier than in the baseline, or fails where it was blocked, is a
regression and fails the check. A failure is grouped by its
**signature** (an id of the failing check's kind); every signature has a
line in [test/s076/triage.csv](../../test/s076/triage.csv) with its
category (a defect of ours, a gap of the runner's model, a defect of
SUBSET-076, a feature not built). An untriaged signature fails the
check. `UPDATE=1` records the baseline once a change is understood.

Without the sibling checkout both programs say so and succeed; the
runner then runs its own fixture,
[test/s076-sample/runner/](../../test/s076-sample/runner/): one sequence
passing, one passing with a correction, one failing on purpose, one
blocked.

## What lives outside the repository, and why

| What | Where | Why |
|------|-------|-----|
| the EFS model and its frames | `../ERTMSFormalSpecs` | another licence (EUPL); only the converted frames are kept, apart |
| the SUBSET-076 sequences | `../etcs-subset076` | ERA's test data, converted by its own repository; nothing of it is copied here |
| the toolchains and emulators | `~/.local/share/etcs-dmi`, Alire's directory | large, and each has its own licence ([building](building.md#the-optional-toolchains)) |
| the proof's cache | `~/.local/share/etcs-dmi/proof-cache` | shared by every worktree, so a fresh one re-proves only what changed |

## Try it

1. `obj/evc_s076_run` without the sibling checkout (unset
   `S076_CHECKOUT`, from a worktree with no `../etcs-subset076`): one
   line, `../etcs-subset076 absent, corpus skipped`, then the fixture's
   four sequences (two passed, one failed, one blocked).
2. With the checkout, `obj/evc_s076_run` replays the whole corpus in
   about a minute and ends its line with
   `baseline: 0 regressions, 0 improvements; 0 untriaged`; the full
   report is `obj/evc_s076_run.txt`.
3. `VERBOSE=1 obj/evc_s076_run <name>`, a sequence's name from the
   first column of `test/s076/baseline.csv` (for instance
   `Subset-076-6-3_3040200_01_v400_SV30`): its steps one by one with the
   on-board's state (`ours: SB L2 x=500m v=0km/h ...`) under each
   expectation, and as its last line where it stops; that one fails at
   step 99 on a radio connection the runner expected.
4. `obj/evc_efs_test`: the EFS frames, one line
   `evc_efs_test: <n> checks, 0 failures, <k> skipped`.
5. `EVC_DUMP=obj/evcdump obj/evc_test`: the on-board's goldens of
   `evc_test` written as raw records, one `.bin` file each under
   `obj/evcdump` (`bench_onboard.bin`, `isolation.bin`, ...).
