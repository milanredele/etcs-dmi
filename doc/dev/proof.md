# Proof

The on-board's code is proved with gnatprove: no run-time error can
happen in it, and the contracts written on its subprograms hold. This
chapter says what SPARK is, what is proved here and what is not, how
`evc/prove.sh` runs the proof and what makes it fail, and how a proof
that is too hard is made easier. The DMI is not proved; the
[architecture](architecture.md#the-rules-of-a-small-target) chapter says
how it is kept from raising instead.

## SPARK in three paragraphs

SPARK is a subset of Ada with a tool, gnatprove, that reads the code
and proves things about it without running it. The subset leaves out
what a prover cannot follow: pointers that alias, exceptions that
propagate, side effects in functions. A unit opts in with
`SPARK_Mode => On`; every unit of [evc/](../../evc/) does.

gnatprove first runs a **flow analysis**: every variable is written
before it is read, and every subprogram reads and writes only the
global state its `Global` aspect names. Then it turns every place where
the code could fail into a **verification condition** (a VC), a
logical formula that is true if the code cannot fail there: an index
in range, an addition that does not overflow, a division by a value that
is not zero, a precondition of the subprogram called. It gives each VC to
automatic provers (here CVC5 and Z3). A check is proved when a prover
proves every VC of it.

A **contract** says more than "no run-time error": a precondition
(`Pre`) is what a caller must ensure, a postcondition (`Post`) is what
the subprogram ensures in return. gnatprove proves the body against its
contract once, and every caller against the contract alone. A **ghost**
entity (`with Ghost`) exists for the proof only: a function or a record
that a contract names and the compiled code never contains. Neither
project file asks the compiler to check the contracts at run time
([etcs_evc.gpr](../../etcs_evc.gpr) and
[etcsdmi.gpr](../../etcsdmi.gpr) have no `-gnata`): a contract costs
nothing on the target, and its guarantee is the proof.

## What is proved here

**Everywhere under `evc/`: no run-time error.** Every unit of
[etcs_evc.gpr](../../etcs_evc.gpr) (`evc/` and the generated codec of
`evc/language/`) is proved free of run-time errors, flow errors and
non-termination: no exception can be raised, which matters because the
target's runtime has no exception propagation (a failed check would
stop the board).

**Where a contract is written, the contract.** Three of different kinds:

- *A frame condition*, what a subprogram leaves as it was.
  `EVC_Odometry.Set_Check` in
  [evc/evc_odometry.ads](../../evc/evc_odometry.ads) switches the check
  of the odometer's accuracy on or off for the mode; its postcondition
  says that sixteen other values of the odometry are unchanged. It says
  so in one comparison, `Check_Frame = Check_Frame'Old`, where
  `Check_Frame_T` is a ghost record of those sixteen values and
  `Check_Frame` a ghost function that collects them.
- *A functional postcondition*, what a subprogram computes.
  `EVC_Outbox.Take` in [evc/evc_outbox.ads](../../evc/evc_outbox.ads)
  moves the queued output records into the host's buffer. Its
  postcondition says that the buffer holds whole records only, each
  starting where the one before it ends (the ghost function
  `Whole_Records`), and that a command for the train interface that left
  the queue is one of those records, byte for byte (`Command_Taken`):
  the brake command is never lost between the on-board and its host.
- *A ghost model*, a description of something the code acts on that
  the code itself cannot see. [ports/mem/mem_machine.ads](../../ports/mem/mem_machine.ads)
  models the memory of a bare board as an image of bytes, ghost and
  never executed; the copy, move and fill of
  [ports/mem/mem_routines.ads](../../ports/mem/mem_routines.ads)
  (`memcpy`, `memmove` and `memset` of both boxes) are proved against
  that model: every load and store aligned and inside its range, for any
  address, length and alignment, in either byte order.

The step children of `EVC_Core` carry the contracts of the cycle's
steps (the [on-board](onboard.md#where-the-state-lives) chapter): their
`Global` aspects name exactly what each step reads and writes, and flow
analysis proves it.

## evc/prove.sh

[evc/prove.sh](../../evc/prove.sh) runs gnatprove on the on-board's
project with the switches of its package `Prove` in
[etcs_evc.gpr](../../etcs_evc.gpr): flow analysis and proof
(`--mode=all`), the provers CVC5 and Z3, `--checks-as-errors=on`. Run
alone it proves the whole on-board, then the other three projects (see
[Beside the on-board](#beside-the-on-board)); `-u <unit>` proves one
unit, by its file (`evc_core-modes.adb`) or its name (`EVC_Core.Modes`).
It fails the run on any of these:

- **An unproved check.** gnatprove's own failure, and also an unproved
  count in its summary table when no message line was printed.
- **A check too close to the limit.** A prover's attempt is limited in
  steps (`--steps=100000`), not in seconds, so that a result does not
  depend on the load of the machine; 60 s is a backstop. A check proved
  with more than 60000 steps or 20 s fails the run although it is
  proved (`ETCS_PROOF_MAX_STEPS`, `ETCS_PROOF_MAX_SECONDS` in the
  script): the next change around it would push it over. Every run
  prints its margin, the largest steps and seconds of any check.
- **Too many wide checks.** A check of 16 VCs or more is wide. Most come
  from a loop: gnatprove unrolls a loop that has no loop invariant and
  at most 20 iterations (by its bounds, or by the range of their types,
  `1 .. X.Count`), and every check of its body becomes one VC per
  iteration and path. More than six wide checks fail the run
  (`ETCS_PROOF_MAX_WIDE`); the remedy is a `pragma Loop_Invariant`,
  the one the code after the loop needs, or `True` when it needs none.
  `evc/prove.sh --wide` lists the wide checks of the last run;
  `--info` runs the proof with gnatprove's information messages, and the
  run counts the loops it unrolled.
- **A warning.** A `warning:` line of gnatprove or of the compiler (a
  statement without effect, an unused variable or initial value, also in
  a copy inlined for the proof) fails the run like an unproved check.

Two things make it bearable on one machine.

- **The shared cache.** gnatprove keeps each proved VC in a file cache
  keyed by the VC's hash (`--memcached-server=file:` in
  [etcs_evc.gpr](../../etcs_evc.gpr)), outside the repository in
  `~/.local/share/etcs-dmi/proof-cache` and shared by every worktree and
  branch. A new worktree re-proves only what changed. This is also why a
  merge is verified by a full run and not by gnatprove's `--replay`
  (the script's header says why).
- **One slot.** A proof takes every core. The script takes a lock (a
  directory in the cache) and a second run waits for the first,
  printing `prove.sh: waiting for the proof of process <pid>`. Each run
  appends a line to `prove-times.log` in the cache: when, how long it
  waited, how long it ran, and what.

The script prints only what is not a proved check; the full output is
`obj/evc/prove.log`, gnatprove's summary `obj/evc/gnatprove/gnatprove.out`.

## Making a proof easier

When a check is too close to the limit, or not proved, the prover needs
help, never a larger limit. Four ways, each with an example in the code.

- **An assertion.** A `pragma Assert` in the body is a step the prover
  proves on its own and then uses as a fact. The loop of `Take` in
  [evc/evc_outbox.adb](../../evc/evc_outbox.adb) asserts, record by
  record, what its postcondition will need about the records already
  written, kept linear and local for the provers.
- **A lemma.** A ghost procedure with a contract and an empty or tiny
  body: its postcondition is proved once and its call puts it in front of
  the prover where it is needed. `Lemma_Mul_17_44` in
  [evc/evc_build_up.adb](../../evc/evc_build_up.adb) proves that a
  product of bounded factors stays below the product of the bounds,
  something provers find hard in non-linear arithmetic; the computation
  of the brakes' build-up times (`T_Be_Reduced`) calls it ahead of the
  products it bounds.
  `Lemma_Merge` in [ports/mem/mem_routines.adb](../../ports/mem/mem_routines.adb)
  proves a property of a shifted word once per offset, where the shifts
  are by constants.
- **A smaller subprogram.** Each subprogram is proved apart, so a
  subprogram that is split into two gives two smaller proofs, and its
  parts' contracts say what each one needs. The `memmove` of
  [ports/mem/mem_routines.adb](../../ports/mem/mem_routines.adb) is
  `Move`, which calls `Copy` when the two ranges do not overlap and
  otherwise `Move_Up` or `Move_Down`, whose preconditions say which of
  the two is below the other (`Dest < Src`, `Src < Dest`). A body under `evc/` has at most
  100 lines of code of its own:
  [test/tools/subprogram_size.py](../../test/tools/subprogram_size.py)
  `--check` (in the whole check) enforces it, with a short list of
  older bodies that may only shrink.
- **A ghost record for a frame.** A postcondition that says sixteen
  values are unchanged is sixteen comparisons on every path; a ghost
  record of them makes it one. `Check_Frame` above is the example.

## Beside the on-board

`evc/prove.sh` proves three more projects after the on-board's, with
the same switches and limits, and counts each apart. A `-u` of one of
their units proves that project alone.

| Project | What it is |
|---------|------------|
| [etcs_link.gpr](../../etcs_link.gpr) | the link between the boxes: `DMI_Link_CRC`, `DMI_Link_Frame`, `DMI_Link_End` of [common/](../../common/), with the instances of [common/link_proof/](../../common/link_proof/dmi_link_proof.ads) |
| [ports/net/net.gpr](../../ports/net/net.gpr) | Ethernet II, ARP, IPv4 and UDP for a box ([ports/net/](../../ports/net/net_box.ads)) |
| [ports/mem/mem.gpr](../../ports/mem/mem.gpr) | the memory routines of the bare targets, against the model of `Mem_Machine` |

## What a proof here does not say

A proof is about the code against its contracts. It says nothing about:

- **The specification.** That a contract is the rule of SUBSET-026 is
  not proved. A postcondition can be proved and wrong. What checks the
  rules is execution: the scenarios of `evc_test`, the EFS frames and the
  SUBSET-076 sequences ([testing](testing.md)), and the clause's row in
  the matrix ([traceability](traceability.md)).
- **Time.** Nothing proves how long a cycle takes. The
  [targets](targets.md#the-cycles-time) chapter has the estimate, and
  that it is one.
- **The compiler.** The proof is of the Ada source. That GNAT
  translates it faithfully is assumed; the runs of the target's code
  under QEMU, compared byte for byte with the host's goldens, test it
  ([targets](targets.md)).
- **The hardware.** The memory routines are proved against a model
  whose body is not SPARK: that the machine's load and store are the
  model's is the proof's assumption, tested on the host and on the
  emulated core (the header of
  [ports/mem/mem_machine.ads](../../ports/mem/mem_machine.ads)). The
  board's RAM, its ECC and its lockstep are outside any proof here.
- **The DMI.** Plain Ada, not SPARK: its fuzzer and its regression
  runner keep it from raising.

## Try it

No proof is run as part of reading this chapter: a full run takes about
twelve minutes from an empty cache and every core. With gnatprove
installed (the [building](building.md#the-optional-toolchains)
chapter), these are what you see.

1. `evc/prove.sh -u evc_distances`: gnatprove's three phases, then the
   summary table, whose columns are the checks by kind (data
   dependencies, initialisation, run-time checks, assertions, functional
   contracts, termination) and who proved them (flow analysis or the
   provers, with each prover's share). The table counts the whole
   on-board from the results gnatprove holds, not the unit alone. Two
   lines follow: `prove.sh: proof margin: at most <s> of 100000 steps
   (<place>), ...` and `prove.sh: checks of 16 VCs or more: <n> of at
   most 6, ...`.
2. `evc/prove.sh --wide` after it: the wide checks of that run, one per
   line, largest first; after the run of one small unit, often nothing.
3. `evc/prove.sh --info`: a whole proof with gnatprove's information
   messages, which the script shows but for their first lines; their
   continuation lines (`for R before the call at etcs_bits.ads:63`)
   are what you see. The full messages, the unrolled loops among them,
   are in `obj/evc/prove.log`.
4. `tail -3 ~/.local/share/etcs-dmi/proof-cache/prove-times.log`: the
   last proofs on the machine, as
   `2026-12-17T21:49:33 waited=0 ran=1 -u evc_distances (<checkout>)`.
5. `python3 test/tools/subprogram_size.py | head -3`: the largest
   subprogram bodies of the on-board, the size first; those over 100
   are the older ones its `KNOWN` table allows.
