# The on-board

This chapter follows one cycle of the on-board, from the inputs of its
ports to its outputs, names the unit of each step, and follows one
balise message until it is a braking curve on the DMI. It ends with how
a rule of the specification is changed: the scenario, the tag and the
row of the coverage matrix. The code is [evc/](../../evc/); the
specification is SUBSET-026 v4.0.0 (its clauses written as numbers,
"3.13.10"), printed by `python3 doc/SRS/tools/clause.py <clause>`.

## The ports

The on-board talks to the world through ports, the values of `Port_T`
in [evc/evc_ports.ads](../../evc/evc_ports.ads): the balise reader
(`BTM`), the radio (`RTM`), the `Odometer`, the train interface
(`TIU`), the `DMI`, automatic train operation (`ATO`), the juridical
recorder (`JRU`) and the Euroloop reader (`LTM`). `EVC_Ports` documents
the shape of each port's input and output.

A host hands an input to
[EVC_Core.Handle_Input](../../evc/evc_core.ads). The input is checked
against its port's shape and ignored when it does not match; otherwise
it is **latched until the next cycle**. Nothing changes the mode
between two cycles: everything happens in `Tick`.

## One cycle

`EVC_Core.Tick (Dt_Ms)` is one cycle. Its steps are private child
packages of `EVC_Core`, one file each, whose specifications carry the
contracts of the step (what it reads, what it writes, what holds after
it). In the order of the body of `Tick` in
[evc/evc_core.adb](../../evc/evc_core.adb):

| Step | Child | Procedure | What it does |
|------|-------|-----------|--------------|
| 1 | [EVC_Core.Inputs](../../evc/evc_core-inputs.ads) | `Read_Ports` | takes the latched inputs: telegrams, radio messages, the driver's requests, the train's inputs |
| 2 | [EVC_Core.Stored](../../evc/evc_core-stored.ads) | `Update_Position` | the position from the odometer and the balise groups passed |
| 3 | `EVC_Core.Stored` | `Evaluate_Stored_Information` | the messages taken into the stored information: authority, profiles, conditions |
| 4 | [EVC_Core.Monitoring](../../evc/evc_core-monitoring.ads) | `Monitor_Speed_And_Distance` | the speed and distance monitoring and the brake commands |
| 5 | [EVC_Core.Modes](../../evc/evc_core-modes.ads) | `Evaluate_Modes_And_Levels`, `Run_Mode_Machine` | the levels, the mission, the procedures, then the mode machine |
| 6 | [EVC_Core.Outputs](../../evc/evc_core-outputs.ads) | `Produce_Outputs` | the outputs of every port, in a fixed order; the juridical records of [EVC_Core.Records](../../evc/evc_core-records.ads) with them |
| 7 | `EVC_Core.Modes` | `Save_Retained` | what is kept over a loss of power |

Smaller calls sit between them (the radio's linking and sessions, the
transition buffer, the procedures' end); the body of `Tick` is short
and reads in order. A host then calls `Take_Outputs`, which gives the
records of the cycle, each tagged with its port, out of the bounded
queue [EVC_Outbox](../../evc/evc_outbox.ads). The stored information
keeps at most `Max_Events` juridical records a cycle
([EVC_Stored_Information](../../evc/evc_stored_information.ads)); the
records beyond are counted and the count goes to the JRU as a record of
its own after the kept records, at each of the cycle's puts that
follows a drop (a cycle that drops in two of its steps puts two
counts), SUBSET-027's message 255
([EVC_JRU_Messages](../../evc/evc_jru_messages.ads)).

A failed on-board (System Failure) runs none of this: `Tick` only takes
the driver's request for isolation: the transitions table of SUBSET-026
4.6.2 leaves System Failure only to Isolation and, when the power is
cut, to No Power.

## Where the state lives

There are two kinds of state.

- **The parent's.** `EVC_Core` declares an abstract state `State` in
  [evc/evc_core.ads](../../evc/evc_core.ads); its private part holds the
  variables the steps share, the mode (`Current_Mode`) and the snapshot
  that the monitoring reads among them. The children name these
  variables in their contracts (`Global => ...`), so a reader of a
  step's specification sees exactly what it reads and writes.
- **The units'.** Each functional unit keeps its own state behind its
  own abstract state: the position in
  [EVC_Position](../../evc/evc_position.ads), the levels in
  [EVC_Levels](../../evc/evc_levels.ads), the stored information in
  [EVC_Stored_Information](../../evc/evc_stored_information.ads), the
  radio sessions in [EVC_Sessions](../../evc/evc_sessions.ads), and so
  on. A step calls the units it needs; the units' contracts name their
  own state, so the proof sees what each call writes.

All of it is static. A store has a fixed capacity: each profile store is
an instance of `EVC_Profiles.Store_T (Capacity)` in
[evc/evc_profiles.ads](../../evc/evc_profiles.ads), with its own bound.

## From a balise to the DMI

A train passes a balise group. Here is the way of its telegrams through
one cycle (or two: the input of one cycle is read in the next).

1. **The input.** The balise reader's telegram arrives on the `BTM`
   port and is latched by `Handle_Input`.
2. **The decoding.** `Read_Ports` gives it to
   [EVC_Received](../../evc/evc_received.ads), which parses it with the
   codec of [evc/language/](../../evc/language/) (`ETCS_Telegram`) and
   keeps its bits with the index of its packets. The codec is generated
   from [evc/language/etcs_language.toml](../../evc/language/etcs_language.toml)
   by `gen_language.py`: never edit it by hand.
3. **The group.** [EVC_Balise_Groups](../../evc/evc_balise_groups.ads)
   collects the telegrams of one group as they arrive (SUBSET-026 3.4.1:
   one to eight balises share the group's identity) and decides when the
   group's message is complete; the position
   ([EVC_Position](../../evc/evc_position.ads)) takes the group as its
   last relevant balise group (LRBG), the reference of the locations
   that follow.
4. **The stored information.**
   [EVC_Stored_Information](../../evc/evc_stored_information.ads)
   evaluates the group's message in its order: a movement authority
   ([EVC_Movement_Authority](../../evc/evc_movement_authority.ads),
   SUBSET-026 3.8), a static speed profile, gradients and the other
   profiles ([EVC_Profiles](../../evc/evc_profiles.ads)), each stored as
   locations relative to the group. At the end it hands the monitoring a
   snapshot (3.13.2).
5. **The monitoring.** [EVC_SDM](../../evc/evc_sdm.ads) finds the
   supervised targets (3.13.8.2: the end of the authority, a lower speed
   ahead), computes the braking curves of each with
   [EVC_Braking](../../evc/evc_braking.ads) (the decelerations of the
   train's brakes, 3.13.6) and [EVC_Curves](../../evc/evc_curves.ads)
   (the emergency, service and indication curves of 3.13.8), and from the
   train's speed the supervision status and the permitted speed of
   3.13.10. [EVC_Brake_Commands](../../evc/evc_brake_commands.ads) turns
   the result into commands for the brakes. The step stores what the
   driver is to see as the cycle's speed state.
6. **The DMI.** `Produce_Outputs` sends that speed state every cycle as
   `MSG_SPEED_STATE`, framed by
   [EVC_DMI_Port](../../evc/evc_dmi_port.ads) (`Speed_State_Frame`), with
   the planning of the line ahead as another message. The DMI draws the
   permitted speed as the hook on its dial; when a target is close, the
   permitted speed comes down along the curve.

On the website the next demo runs the bench's mission; the strip under
the DMI plots the train's speed and the permitted speed and the target
speed that the on-board sends. After the start of mission the train
runs in Full Supervision, and before the end of the authority the
permitted speed comes down: the braking curve of step 5.

<!-- demo: mission preset=default -->

## Changing a rule

A rule of the specification lives in one unit, with four things that
travel together.

1. **The code**, in the unit the rule belongs to. A rule that is a table
   of the specification is often a table in Ada: the transitions table
   of SUBSET-026 4.6.2 is the constant `Transitions` of
   [evc/evc_modes.ads](../../evc/evc_modes.ads), the priority of each
   pair of modes, 0 where the table has none.
2. **The scenario.** A scenario of the on-board's runner `evc_test`, in
   the `EVC_Test_<Subject>` package of [test/src/](../../test/src/)
   that fits, called from [test/src/evc_test.adb](../../test/src/evc_test.adb).
   It drives `EVC_Core` through its ports and checks its outputs, and its
   messages cite the clause. It is red before the change and green after.
3. **The tag.** A comment line `--  @req 4.6.2 Table` directly above the
   declaration that implements the clause (above the package for the
   whole unit).
4. **The row.** The clause's row in the coverage matrix,
   [doc/TRACE-SUBSET-026.csv](../TRACE-SUBSET-026.csv): its state
   (done, partial, todo) and a note that names the unit and the
   scenario. `python3 doc/SRS/tools/trace_subset026.py --check`
   verifies that every name of a note exists and that every tag has its
   row; the [traceability](traceability.md) chapter has the rest.

Then the proof of the changed unit, `evc/prove.sh -u <unit>`
([proof](proof.md) chapter), and the whole check.

## Try it

1. `obj/evc_test`: the on-board's runner. Its last line is
   `checks: <n>  failures: 0`.
2. Break a rule on purpose: in [evc/evc_modes.ads](../../evc/evc_modes.ads)
   change the first row of `Transitions` from `M_SB => 2` to
   `M_SB => 0`, so that No Power can no longer go to Stand By. Rebuild
   (`gprbuild -P etcsdmi.gpr`) and run `obj/evc_test`: the first
   failure is `FAIL: power-up: SB after the first cycle`, hundreds
   follow, and the run stops before its summary (a later scenario looks
   for a window of the DMI that a train in No Power never opens). Undo
   the edit and rebuild.
3. `python3 doc/SRS/tools/clause.py 4.6.2`: the transitions table of the
   specification, the source of `Transitions`, with its PDF page.
4. `python3 doc/SRS/tools/trace_subset026.py --check`: the matrix
   against the code; it prints `ok`.
