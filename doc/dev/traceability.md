# Traceability

A rule of the on-board comes from a clause of SUBSET-026. This chapter
shows how to go from the clause's text to the code that implements it,
and back: the tool that prints a clause, the tag in the code, the
coverage matrix that ties the two, and the backlog for what is neither.
It ends with one clause followed through.

## Reading a clause

The specifications are under [doc/SRS/](../SRS/): the PDFs as ERA
publishes them and a Markdown conversion of each, a search aid that
loses the columns of tables and the legends of figures. A clause is
named by its number, "3.6.8.5", and
[doc/SRS/tools/clause.py](../SRS/tools/clause.py) prints it:

| Command | What it prints |
|---------|----------------|
| `clause.py 3.6.8.5` | the clause and its subclauses, with the section file and the PDF page of each |
| `clause.py 4.5.2 --page` | the same, then the PDF page in layout mode, where a table keeps its columns |
| `clause.py --grep "Report Train Position"` | the lines that match, with the clause each belongs to and its page |
| `clause.py --cites 3.6.8.5` | the clauses whose text names it ("see 3.6.8.5"); `--cites "Table 17"` for a table or a figure |
| `clause.py --term "active cab"` | the clauses using the words, after the glossary's row when SUBSET-023 (the ETCS glossary) defines the term |
| `clause.py --dmi 8.2.3.1.2.2` | a clause of the DMI specification, ERA_ERTMS_015560 |
| `clause.py --spec 036 4.2.9` | a clause of another document imported under `doc/SRS` (`--specs` lists them) |

The paths are under `doc/SRS/tools/`; run them with `python3` from the
root. When a table matters, read its page: the Markdown is not the
reference, the PDF is.

## The tag

In the code, a clause is tied to the declaration that implements it by
a comment line directly above it:

```ada
--  @req 3.6.8.5, 3.6.8.6.2, 3.6.8.7
procedure Set_Check (Active : Boolean)
```

The tag names clauses, several on one line or on several lines in a
row; above the package it covers the unit as a whole. Only units under
`evc/` carry tags. A clause number elsewhere in a comment explains a
branch and is not checked; the tag is the link a tool verifies.

Two other kinds of comment belong to traceability.

- **A decision.** Where the text leaves a choice, the comment says what
  was chosen, beginning with "decision:". In
  [evc/evc_modes.ads](../../evc/evc_modes.ads), above
  `Message_Reaction_Mode`, the clauses list the modes where an
  inconsistent balise message brings the service brake, and the
  comment adds "Decision: SB, TR and SN read balises too and are not
  excepted". A reader who disagrees finds the choice there, with its
  clauses.
- **Not a history.** A comment names no phase and no round of the work:
  [test/tools/comment_check.py](../../test/tools/comment_check.py)
  `--check` (in the whole check) fails on one. What is missing is said as
  missing, not as the work that will bring it.

## The coverage matrix

[doc/TRACE-SUBSET-026.csv](../TRACE-SUBSET-026.csv) has one row per
clause that chapter 9 of SUBSET-026 classifies as an on-board
requirement. Its columns:

| Column | What it holds |
|--------|---------------|
| `clause` | the number and its qualifier as chapter 9 writes it: `3.5.3.4 a)`, `7.4.1.2 Table` |
| `chapter` | the chapter of SUBSET-026 |
| `onboard` .. `others` | chapter 9's classification, an `x` per class |
| `phase` | the part of the plan the clause was given to |
| `status` | `todo`, `partial`, `done`, `n/a` or `deferred` |
| `note` | what implements it: the units and subprograms by name, the scenarios, the decisions, backlog ids in brackets |

The rows and their classification are written by
[doc/SRS/tools/trace_subset026.py](../SRS/tools/trace_subset026.py) from
chapter 9; the status and the note are kept by hand and survive a
rewrite. The tool's three modes:

- `--check` (in the whole check) verifies the matrix against the code,
  both ways. Every name a note gives (a unit, a subprogram, a type,
  `evc_test <scenario>`) must exist in the sources, so a rename breaks
  the check and not the trace. Every clause of an `@req` tag must be a
  row (a bare number covers its qualified rows), done or partial, whose
  note names the unit that carries the tag. A partial or todo row whose
  note cites a backlog item that is closed fails too: the row is due for
  a re-read.
- `--stale` lists the rows that cite a closed backlog item, and the
  deferred rows whose reason is a part of the plan that is over.
- `--summary` counts the rows by chapter, phase and status: the
  numbers are not copied here because they move.

## What the matrix does not hold

The rest of the work is in two other files, so that each item has one
place.

- **A failure of a SUBSET-076 sequence** is grouped by its signature in
  [test/s076/triage.csv](../../test/s076/triage.csv), with its category
  ([testing](testing.md#the-subset-076-sequences)).
- **Everything else** (a gap of the runner, a protocol item, a decision
  pending, a tool, the test harness) is a line of the backlog,
  [doc/BACKLOG.csv](../BACKLOG.csv): `id,kind,state,since,text`, the
  kinds and states named in its header. An item is closed by its state
  (done or dropped) and a reason appended to its text, never deleted.
  [test/tools/backlog.py](../../test/tools/backlog.py) `--check` (in the
  whole check) verifies its form; `--open` lists what is open.

A matrix note may cite a backlog id in brackets, as above; that is the
link `--check` follows when the item closes.

## One clause followed through

SUBSET-026 3.6.8.5 asks the on-board to check, at fixed intervals of
distance, whether the odometer's accumulated under- or overestimate has
passed a threshold, and if so to consider the odometer impaired and to
tell the driver. The table of 4.5.2 says in which modes the check runs.

1. **The text.** `python3 doc/SRS/tools/clause.py 3.6.8.5` prints it
   with its note 3.6.8.5.1, on PDF page 70 of chapter 3.
   `--cites 3.6.8.5` finds six clauses that name it, among them the row
   "Check of odometer accuracy thresholds" of the table of 4.5.2.2.
2. **The tags.** Three declarations carry it.
   In [evc/evc_odometry.ads](../../evc/evc_odometry.ads), `Impaired`
   (whether the odometer is impaired) and `Set_Check` (the check on or
   off for the mode, with the frame condition of the
   [proof](proof.md#what-is-proved-here) chapter: switching the check
   changes nothing else of the odometry). In
   [evc/evc_modes.ads](../../evc/evc_modes.ads), `Odometer_Check_Mode`,
   the modes of the table: SM, FS, AD, LS, SR and OS.
3. **The call.** `EVC_Position.Update` calls
   `EVC_Odometry.Set_Check (Odometer_Check_Mode (Mode))` every cycle
   ([evc/evc_position.adb](../../evc/evc_position.adb)).
4. **The scenarios.** `Scenario_Odometer_Accuracy` and
   `Scenario_Odometer_Check_By_Mode` in
   [test/src/evc_test_position.adb](../../test/src/evc_test_position.adb).
   The second drives a train with an odometer that drifts: in Unfitted
   no check runs; entered into Full Supervision, the first check judges
   the drift accumulated and the odometer is impaired, recorded by the
   juridical recorder and shown to the driver; in Stand By the
   impairment is not considered and the text goes. Each check's message
   cites its clause.
5. **The row.** `grep '^3.6.8.5,' doc/TRACE-SUBSET-026.csv`: done, its
   note naming `EVC_Odometry.Impaired`, `EVC_Odometry.Set_Check`,
   `EVC_Modes.Odometer_Check_Mode` and the two scenarios.
   `trace_subset026.py --check` verifies every one of those names, and
   that the units carrying the tags are named.

The way back, from the code: an `@req` line above a declaration gives
the clause; the clause's row gives the scenarios that test it.

## Try it

1. `python3 doc/SRS/tools/clause.py 3.6.8.5`: the clause with its file
   and page, as `== SUBSET-026_v400/sections/03_06_... (PDF page 70 of
   SUBSET-026-3_v400.pdf)`, then its text.
2. `python3 doc/SRS/tools/clause.py --cites 3.6.8.5`: six lines, one per
   citing clause, and `-- 6 clauses of SUBSET-026_v400 name 3.6.8.5`.
3. `python3 doc/SRS/tools/trace_subset026.py --check`: counts of the
   tags and rows, then `ok`.
4. Break the trace on purpose: in
   [evc/evc_modes.ads](../../evc/evc_modes.ads) change the tag above
   `Odometer_Check_Mode` to `--  @req 3.6.8.99`; `--check` now ends
   with `error: evc/evc_modes.ads:<line>: @req 3.6.8.99: not an on-board
   clause of the matrix` and `1 errors`. Undo the edit
   (`git checkout evc/evc_modes.ads`).
5. `python3 test/tools/backlog.py --open`: a count of the items by state
   and of the open ones by kind, then each open item, its id, kind,
   since and text.
