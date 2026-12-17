#!/usr/bin/env python3
"""SUBSET-026 clause coverage matrix from the chapter 9 classification.

    python3 doc/SRS/tools/trace_subset026.py            # write the CSV
    python3 doc/SRS/tools/trace_subset026.py --check    # verify, exit 1 on error
    python3 doc/SRS/tools/trace_subset026.py --summary  # counts only
    venv/bin/python doc/SRS/tools/trace_subset026.py --compare  # md vs PDF

Chapter 9 of SUBSET-026 classifies every clause of chapters 1 to 8 as
ETCS on-board requirement, trackside requirement, definition, informative
or others (9.3.2.1). This tool writes doc/TRACE-SUBSET-026.csv with one row
per clause classified as an on-board requirement:

    clause, chapter, onboard, trackside, definition, informative, others,
    phase, status, note

- clause: the clause number and its qualifier as chapter 9 writes it
  ("3.5.3.4 a)", "3.6.6.10 1st bullet", "7.4.1.2 Table",
  "A.3.2 Table-footnote [1]"). The title that chapter 9 prints after the
  number of a packet, message or variable ("7.4.2.2 Packet Number 5:
  Linking", "7.5.1.42.2 L_CONSISTFRONTENGINEMIN") is dropped: the number
  identifies the element (9.3.2.2 b). Appendix clauses "A.3.x" belong to
  chapter 3 and sort after 3.x.
- onboard .. others: "x" as chapter 9 gives them. Only the first two are
  meant to combine (9.3.2.3); A.3.2 is on-board and informative in the
  document itself.
- phase: the EVC phase of doc/EVC-PLAN.md section 3, from PHASES below
  (longest prefix of the clause number wins, "-" when nothing matches).
- status: todo, partial, done, n/a or deferred (doc/EVC-PLAN.md section 4);
  partial, n/a and deferred need a note. New rows are "todo", or
  "deferred" with note "E7" in phase E7.

Status and note are kept by hand: a rerun keeps them for every clause that
is still there (keyed by clause) and reports the clauses that appeared or
disappeared. --check also ties the matrix to the sources both ways:

- every unit, subprogram, type or object a note names (EVC_X.Y, also
  ETCS_, DMI_, S076_ and Sim_ names, and "evc_test <scenario>") must
  exist under evc/, common/, sim/ or test/src/ (a scenario as the
  procedure Scenario_<name> or a golden or dump name), so that a rename
  or a deletion in the code breaks the check and not the trace;
- the sources carry requirement tags, comment lines "--  @req 3.5.3.4 a),
  3.5.3.4.1" directly above a declaration (or above the package itself
  for the unit as a whole; several such lines in a row continue the
  list). Every clause of a tag must be a row of the matrix (the number
  alone covers the rows with its qualifiers, "3.5.3.4" the rows
  "3.5.3.4 a)" and "3.5.3.4 b)"), that row must be done or partial, and
  its note must name the unit that carries the tag. The tags are the
  verified link from the code to the matrix; a clause number elsewhere
  in a comment explains a branch and is not checked. The rows are sorted by the numeric value of the clause
components, so the file diffs cleanly.

Sources. The normal run reads the markdown of chapter 9
(sections/09_classification_of_clauses.md) with the standard library only.
That markdown is a pymupdf4llm conversion and is handled as follows: <br>
and <sup> inside cells, the repeated table headers at every page break
(<!-- end of page N --> comments), clause cells split over two table rows
(a row with a clause number and no mark, continued by a row without a
number that carries the marks), titles after the number, the 6-column
header of chapters 1-5, 7, 8 and the 11-column header of chapter 6 (whose
left part has 5 columns: "Definition" and "Informative" are merged in one
cell, so the markdown cannot tell them apart there; the tool warns when
this matters for an on-board row), and a header row itself split over
two table rows. Converter damage is repaired: numbers that lost their dots
("74351" after 7.4.3.5 is 7.4.3.5.1, recovered from the previous row; -v
lists them), an ordinal glued to the number ("5.18.2.32<sup>nd</sup>
bullet" is 5.18.2.3 2nd bullet), "Figure2a". Typos of the document are
normalised ("7..4.2.20.1" is 7.4.2.20.1, "bulet" is bullet).

--pdf reads the PDF (SUBSET-026-9_v400.pdf) instead, from the word
positions on each page; it needs pymupdf (pip install pymupdf), which is
imported only then. --compare parses both sources and lists every clause
whose classification differs, over all categories, not only the on-board
rows. With pymupdf 1.28.2 and the v4.0.0 files the two sources agree on
every clause (see the report of --compare); the markdown is therefore the
default source.
"""
import argparse
import csv
import io
import re
import sys
from collections import Counter, OrderedDict
from pathlib import Path

HERE = Path(__file__).resolve().parent
SRS = HERE.parent / "SUBSET-026_v400"
MD = SRS / "sections" / "09_classification_of_clauses.md"
PDF = SRS / "SUBSET-026-9_v400.pdf"
CSV = HERE.parents[1] / "TRACE-SUBSET-026.csv"
ROOT = HERE.parents[2]
SOURCE_DIRS = ("evc", "evc/language", "common", "sim", "test/src")
TAG_DIRS = ("evc",)

# Phase of doc/EVC-PLAN.md section 3 for a clause number prefix. The
# longest matching prefix wins; a clause no prefix matches gets "-".
PHASES = [
    ("1", "-"),
    ("2", "-"),
    ("3.3", "-"),
    # E1 Language
    ("7", "E1"),
    ("8", "E1"),
    # E2 Position
    ("3.4", "E2"),
    ("3.6", "E2"),
    ("3.15.8", "E2"),
    ("5.12", "E2"),
    # E3 Supervision (3.7 completeness of stored data and 3.8.4 use of
    # the MA on board go with the stored information the supervision
    # works on; 3.8.2, 3.8.5, 3.8.6 stay with the radio, E5)
    ("3.7", "E3"),
    ("3.8.4", "E3"),
    ("3.11", "E3"),
    ("3.12", "E3"),
    ("3.13", "E3"),
    ("3.14", "E3"),
    # E4 Modes and procedures, level 1
    ("4", "E4"),
    ("5", "E4"),
    ("3.12.3", "E4"),
    # E5 Radio, level 2
    ("3.5", "E5"),
    ("3.8", "E5"),
    ("3.10", "E5"),
    ("3.15.1", "E5"),
    ("3.16.3", "E5"),
    ("5.15", "E5"),
    # E6 Special functions and data
    ("3.15", "E6"),
    ("3.16", "E6"),
    ("3.17", "E6"),
    ("3.18", "E6"),
    ("3.20", "E6"),
    # E7 Compatibility
    ("6", "E7"),
    ("3.9", "E7"),
    # Appendix A.3 of chapter 3 (sorted as chapter 3, after 3.20)
    ("A.3.1", "E3"),   # fixed values
    ("A.3.2", "E6"),   # national and default values
    ("A.3.3", "E4"),   # handling of received and stored information
    ("A.3.4", "E4"),
    ("A.3.5", "E4"),
    ("A.3.6", "E4"),
    ("A.3.7", "E3"),   # brake models, build-up times, speed increase
    ("A.3.8", "E3"),
    ("A.3.9", "E3"),
    ("A.3.10", "E3"),
    ("A.3.11", "E1"),  # units and resolution
    ("A.3.12", "E3"),
    ("A.3.13", "E3"),
]
PHASE_ORDER = ["E1", "E2", "E3", "E4", "E5", "E6", "E7", "-"]

STATUSES = ("todo", "partial", "done", "n/a", "deferred")
NEEDS_NOTE = ("partial", "n/a", "deferred")
FLAGS = ("onboard", "trackside", "definition", "informative", "others")
COLUMNS = ("clause", "chapter") + FLAGS + ("phase", "status", "note")

# --------------------------------------------------------------------------
# Clause labels

NUMBER = re.compile(r"(A\.)?(\d+(?:\.\d+)+)")
# The qualifiers chapter 9 writes after a clause number. Whatever follows
# the last qualifier is a title and is dropped.
QUALIFIER = re.compile(
    r"(?:Table-footnote(?: [\[{]\d+[a-z]?[\]}](?: Note)?)?"
    r"|Table(?: \d+[a-z]?)?"
    r"|Figure \d+[a-z]?"
    r"|\d+(?:st|nd|rd|th) (?:bullet|sub-bullet|hyphen)"
    r"|[a-z]{1,2}\)"
    r"|\d+\)"
    r"|step \d+"
    r"|last sentence"
    r"|[ADES]\d+)(?= |$)")


def clean(text):
    """Cell text as plain words: markup removed, spacing normalised."""
    # "5.18.2.32<sup>nd</sup> bullet" is 5.18.2.3 2nd bullet
    text = re.sub(r"(\.\d*)(\d)<sup>(st|nd|rd|th)</sup>", r"\1 \2\3", text)
    text = re.sub(r"<br\s*/?>", " ", text)
    text = re.sub(r"</?sup>", "", text)
    text = re.sub(r"</?(?:b|i|u|strong|em)>|\*\*|__", "", text)
    text = re.sub(r"(\d)\.\.(\d)", r"\1.\2", text)          # 7..4.2.20.1
    text = re.sub(r"(\d(?:st|nd|rd|th))\s*(bullet|bulet|sub-bullet|hyphen)",
                  r"\1 \2", text)
    text = text.replace("bulet", "bullet")
    text = re.sub(r"Table\s*-\s*footnote", "Table-footnote", text)
    text = re.sub(r"Figure\s*(\d)", r"Figure \1", text)
    text = re.sub(r"^((?:A\.)?\d+(?:\.\d+)+)(?=[A-Za-z])", r"\1 ", text)
    return " ".join(text.split())


def split_label(text):
    """(number, qualifier, title) of a clause cell, or None without number."""
    text = clean(text)
    m = NUMBER.match(text)
    if not m:
        return None
    number = m.group(0)
    rest = text[m.end():].strip()
    quals = []
    while rest:
        q = QUALIFIER.match(rest)
        if not q:
            break
        quals.append(q.group(0))
        rest = rest[q.end():].strip()
    return number, " ".join(quals), rest


def number_parts(number):
    """(chapter, appendix, components) of "3.5.1" or "A.3.1"."""
    appendix = number.startswith("A.")
    parts = [int(p) for p in number[2 if appendix else 0:].split(".")]
    return parts[0], appendix, parts


def sort_key(clause):
    number, _, qual = clause.partition(" ")
    chapter, appendix, parts = number_parts(number)
    qkey = []
    for tok in re.findall(r"\d+|[A-Za-z-]+|[^\sA-Za-z\d]", qual):
        qkey.append((0, int(tok), "") if tok.isdigit() else (1, len(tok), tok))
    return (chapter, appendix, parts, qkey)


def phase_of(number):
    _, appendix, parts = number_parts(number)
    best, best_len = "-", 0
    for prefix, phase in PHASES:
        _, p_appendix, p = number_parts(prefix)
        if p_appendix == appendix and parts[:len(p)] == p \
           and len(p) > best_len:
            best, best_len = phase, len(p)
    return best

# --------------------------------------------------------------------------
# Sources. Both return a list of entries in document order:
#   {"label": raw clause text, "flags": [5 x bool], "where": str,
#    "ambiguous": bool (definition/informative merged)}


def parse_markdown(path):
    lines = path.read_text(encoding="utf-8").split("\n")
    start = next(i for i, l in enumerate(lines)
                 if re.match(r"#+ \**9\.4 Classification of clauses", l))
    entries, warnings = [], []
    cmap = None          # cell index -> tuple of flag indices
    pending = None       # cells of the column header row
    page = None
    cur = None
    for lineno in range(start, len(lines)):
        line = lines[lineno].strip()
        m = re.match(r"<!-- end of page (\d+) -->", line)
        if m:
            page = int(m.group(1)) + 1
            continue
        if not line.startswith("|"):
            continue
        cells = [c.strip() for c in line[1:-1].split("|")]
        words = clean(" ".join(cells))
        if re.fullmatch(r"[-| :]*", line):
            continue                                   # separator row
        first = clean(cells[0]).lower()
        if first.startswith("clause") and "number" in first:
            pending = cells                            # column header row
            cmap = header_map(pending)
            continue
        if pending is not None and cmap is None:
            # Header row split over two table rows: merge cell by cell.
            pending = [a + " " + b for a, b in zip(pending, cells)]
            cmap = header_map(pending)
            if cmap is None:
                raise SystemExit(f"md line {lineno + 1}: unrecognised "
                                 f"header {pending}")
            continue
        label = clean(cells[0])
        if (not NUMBER.match(label) and "x" not in map(clean, cells)
                and re.search(r"lassif|Claus|ETCS|Replac", words)):
            continue                                   # upper header rows
        if cmap is None:
            warnings.append(f"md line {lineno + 1}: row before any header")
            continue
        flags, ambiguous, odd = [False] * 5, False, []
        for idx, targets in cmap.items():
            v = clean(cells[idx]) if idx < len(cells) else ""
            if v == "x":
                for t in targets:
                    flags[t] = True
                ambiguous |= len(targets) > 1
            elif v:
                odd.append(v)
        if odd:
            warnings.append(f"md line {lineno + 1}: unexpected marks {odd}")
        where = f"md line {lineno + 1} (page {page})"
        dotless = re.match(r"(\d{3,}) ", label)
        if dotless and cur is not None:
            fixed = restore_dots(dotless.group(1), cur["label"])
            if fixed:
                warnings.append(f"note: {where}: clause number "
                                f"{dotless.group(1)} read as {fixed}")
                label = fixed + label[dotless.end() - 1:]
            else:
                warnings.append(f"{where}: clause number {dotless.group(1)} "
                                f"without dots, not recovered")
        if NUMBER.match(label) or label.startswith("APPENDIX"):
            cur = {"label": label, "flags": flags, "where": where,
                   "ambiguous": ambiguous}
            entries.append(cur)
        elif cur is not None and (label or any(flags)):
            cur["label"] += " " + label                # continuation row
            cur["flags"] = [a or b for a, b in zip(cur["flags"], flags)]
            cur["ambiguous"] |= ambiguous
        elif label:
            warnings.append(f"md line {lineno + 1}: orphan row {label!r}")
    return entries, warnings


def restore_dots(digits, previous):
    """The dots of a clause number the converter lost ("74351"), from the
    number of the previous row (7.4.3.5): the longest ancestor of it whose
    digits start the run, followed by the rest of the run as one component."""
    m = NUMBER.match(previous)
    if not m or m.group(1):
        return None
    parts = m.group(2).split(".")
    for n in range(len(parts), 0, -1):
        head = "".join(parts[:n])
        if digits.startswith(head) and len(digits) > len(head):
            return ".".join(parts[:n] + [digits[len(head):]])
    return None


def header_map(cells):
    """Cell index -> flag indices from the 'Clause number' header row, or
    None when the row does not name the five columns."""
    cmap = {}
    for i, c in enumerate(cells[1:], 1):
        t = clean(c)
        if "clause" in t.lower() and "number" in t.lower():
            break                                      # chapter 6: replaced
        targets = []
        if "board" in t:
            targets.append(0)
        if "trackside" in t:
            targets.append(1)
        if "Definition" in t:
            targets.append(2)
        if "Informative" in t:
            targets.append(3)
        if "Others" in t:
            targets.append(4)
        if targets:
            cmap[i] = tuple(targets)
        if 4 in targets:
            break
    if sorted(t for ts in cmap.values() for t in ts) != [0, 1, 2, 3, 4]:
        return None
    return cmap


def parse_pdf(path):
    try:
        import pymupdf
    except ImportError:
        raise SystemExit("--pdf and --compare need pymupdf: pip install pymupdf")
    doc = pymupdf.open(path)
    entries, warnings = [], []
    cur = None
    heads = ("board", "trackside", "Definition", "Informative", "Others")
    for pno in range(doc.page_count):
        words = doc[pno].get_text("words")
        foot = [w[1] for w in words if w[4].startswith("SUBSET-026-9")]
        ybot = min(foot) if foot else doc[pno].rect.height
        # Table headers on the page (chapter 7 and 8 share page 144).
        tops = sorted(w[1] for w in words if w[4] == "classification"
                      and any(v[4] == "Clause" and abs(v[1] - w[1]) < 3
                              for v in words))
        if not tops:
            continue
        bands = []
        for k, top in enumerate(tops):
            nxt = tops[k + 1] if k + 1 < len(tops) else ybot
            hw = [w for w in words if top - 3 <= w[1] < min(top + 60, nxt)]
            cols = []
            for h in heads:
                c = [w for w in hw if w[4] == h]
                if not c:
                    break
                cols.append(min(c, key=lambda w: w[0])[0])
            if len(cols) < 5:
                continue                               # no table here
            rep = [w[0] for w in hw if w[4] == "Replaced"]
            xmax = min(rep) - 10 if rep else 1e9
            hbot = max(w[3] for w in hw if w[4] in (
                "requirement", "requireme", "nt", "number", "Others"))
            bands.append((hbot, nxt, cols, xmax))
        for hbot, ybot_band, cols, xmax in bands:
            body = [w for w in words if w[1] > hbot and w[3] < ybot_band
                    and w[0] < xmax]
            text_words = [w for w in body if w[2] < cols[0] - 5]
            marks = [w for w in body if w[0] >= cols[0] - 12]
            # Lines of the clause column, by vertical centre.
            rows = []
            for w in sorted(text_words, key=lambda w: ((w[1] + w[3]) / 2, w[0])):
                yc = (w[1] + w[3]) / 2
                if rows and abs(rows[-1]["y"] - yc) < 3:
                    rows[-1]["words"].append(w)
                else:
                    rows.append({"y": yc, "words": [w]})
            owner = []
            for r in rows:
                ws = sorted(r["words"], key=lambda w: w[0])
                text = " ".join(w[4] for w in ws)
                if re.match(r"9\.4\.\d", text):
                    owner.append(None)                 # chapter heading
                    continue
                if NUMBER.match(clean(text)) or text.startswith("APPENDIX"):
                    cur = {"label": text, "flags": [False] * 5,
                           "where": f"pdf page {pno + 1}", "ambiguous": False}
                    entries.append(cur)
                elif cur is not None:
                    cur["label"] += " " + text
                owner.append(cur)
            for m in marks:
                if m[4] != "x":
                    warnings.append(f"pdf page {pno + 1}: stray {m[4]!r}")
                    continue
                yc = (m[1] + m[3]) / 2
                cands = [(abs(r["y"] - yc), i) for i, r in enumerate(rows)
                         if owner[i] is not None]
                if not cands:
                    warnings.append(f"pdf page {pno + 1}: mark without row")
                    continue
                d, i = min(cands)
                if d > 8:
                    warnings.append(f"pdf page {pno + 1}: mark {d:.1f} pt "
                                    f"from its row")
                xc = (m[0] + m[2]) / 2
                k = max(i for i in range(5) if cols[i] - 12 <= xc)
                e = owner[i]
                if e["flags"][k]:
                    warnings.append(f"{e['where']}: {e['label']}: two marks "
                                    f"in column {FLAGS[k]}")
                e["flags"][k] = True
    return entries, warnings

# --------------------------------------------------------------------------


def classify(entries):
    """Clause -> (flags, ambiguous, where) for every numbered entry."""
    table, warnings = OrderedDict(), []
    for e in entries:
        parts = split_label(e["label"])
        if parts is None:
            if e["flags"][0]:
                warnings.append(f"{e['where']}: on-board row without "
                                f"clause number: {e['label']!r}")
            continue
        number, qual, _title = parts
        clause = f"{number} {qual}".strip()
        if not any(e["flags"]):
            warnings.append(f"{e['where']}: {clause}: no classification")
        if clause in table:
            warnings.append(f"{e['where']}: {clause}: listed twice, "
                            f"classifications merged")
            old = table[clause]
            e = dict(e, flags=[a or b for a, b in zip(old[0], e["flags"])],
                     ambiguous=old[1] or e["ambiguous"])
        table[clause] = (e["flags"], e["ambiguous"], e["where"])
    return table, warnings


def build_rows(table):
    rows, warnings = [], []
    for clause, (flags, ambiguous, where) in table.items():
        if not flags[0]:
            continue
        if ambiguous and (flags[2] or flags[3]):
            warnings.append(f"{where}: {clause}: definition/informative "
                            f"merged in the markdown, check with --pdf")
        number = clause.split(" ")[0]
        chapter = number_parts(number)[0]
        row = {"clause": clause, "chapter": str(chapter)}
        for name, f in zip(FLAGS, flags):
            row[name] = "x" if f else ""
        row["phase"] = phase_of(number)
        row["status"], row["note"] = default_status(row["phase"])
        rows.append(row)
    rows.sort(key=lambda r: sort_key(r["clause"]))
    return rows, warnings


def default_status(phase):
    return ("deferred", "E7") if phase == "E7" else ("todo", "")


# The lines not as the writer writes them (a note written by hand with a
# comma or a quote outside quotes): (line, clause) each, filled by
# read_csv, an error of --check
UNQUOTED = []


def raw_note(line):
    """The note of a line of the matrix as written: the text after the
    separator of the ninth field (those are quoted by csv's rules), unquoted
    only when it is one field quoted as the writer quotes it."""
    i = 0
    for _ in range(len(COLUMNS) - 1):
        if line.startswith('"', i):
            i += 1
            while i < len(line):
                if line.startswith('""', i):
                    i += 2
                elif line[i] == '"':
                    i += 1
                    break
                else:
                    i += 1
        j = line.find(",", i)
        if j < 0:
            return None
        i = j + 1
    rest = line[i:]
    if len(rest) >= 2 and rest[0] == rest[-1] == '"' \
            and '"' not in rest[1:-1].replace('""', ''):
        return rest[1:-1].replace('""', '"')
    return rest


def read_csv(path):
    """The rows of the matrix. A note is the last column; a line that the
    writer would not write as it stands (a note written by hand with a
    comma outside quotes, or a quote csv would take as the start of a
    quoted field) takes its note as written (raw_note), so that the
    regeneration keeps it whole, quotes and all, and quotes it; such a line
    is recorded in UNQUOTED."""
    if not path.exists():
        return None
    UNQUOTED.clear()
    lines = path.read_text(encoding="utf-8").split("\n")
    rows = []
    with path.open(newline="", encoding="utf-8") as f:
        reader = csv.DictReader(f)
        last = 1
        for r in reader:
            raw = "\n".join(lines[last:reader.line_num])
            last = reader.line_num
            rest = r.pop(None, None)
            buf = io.StringIO()
            csv.writer(buf, lineterminator="").writerow(
                [r.get(c) or "" for c in COLUMNS[:-1]] + [r.get("note") or ""])
            if rest or buf.getvalue() != raw:
                note = raw_note(raw)
                if note is not None:
                    r["note"] = note
                UNQUOTED.append((len(rows) + 2, r.get("clause")))
            rows.append(r)
    return rows


def selftest():
    """The cases of a note written by hand with a comma outside quotes,
    also before a quote: read whole, written quoted, read back equal and
    no longer flagged; a note quoted as the writer quotes it is read as
    it is and not flagged."""
    import tempfile
    head = ",".join(COLUMNS)
    for note in ("EVC_X.Y (A, B: c); evc_test S", 'Take_LX (A,"B" c)',
                 'EVC_X.Y "A", B'):
        line = "3.1.1,3,x,,,,,E3,done," + note
        with tempfile.TemporaryDirectory() as d:
            p = Path(d) / "m.csv"
            p.write_text(head + "\n" + line + "\n", encoding="utf-8")
            rows = read_csv(p)
            assert rows[0]["note"] == note, rows
            assert UNQUOTED == [(2, "3.1.1")], UNQUOTED
            write_csv(p, rows)
            text = p.read_text(encoding="utf-8")
            quoted = '"' + note.replace('"', '""') + '"'
            assert text.endswith("," + quoted + "\n"), text
            again = read_csv(p)
            assert again == rows and UNQUOTED == [], (again, UNQUOTED)
            write_csv(p, again)
            assert p.read_text(encoding="utf-8") == text, "not the identity"
    return True


def write_csv(path, rows):
    buf = io.StringIO()
    w = csv.DictWriter(buf, fieldnames=COLUMNS, lineterminator="\n")
    w.writeheader()
    w.writerows(rows)
    path.write_text(buf.getvalue(), encoding="utf-8")


def summary(rows, out=sys.stdout):
    by_ch = Counter(r["chapter"] for r in rows)
    by_ph = Counter(r["phase"] for r in rows)
    by_st = Counter(r["status"] for r in rows)
    print(f"{len(rows)} on-board clauses", file=out)
    print("per chapter: " + ", ".join(
        f"{c}: {by_ch[c]}" for c in sorted(by_ch, key=int)), file=out)
    print("per phase:   " + ", ".join(
        f"{p}: {by_ph[p]}" for p in PHASE_ORDER if by_ph[p]), file=out)
    print("per status:  " + ", ".join(
        f"{s}: {by_st[s]}" for s in STATUSES + tuple(
            sorted(set(by_st) - set(STATUSES))) if by_st[s]), file=out)
    ph_st = Counter((r["phase"], r["status"]) for r in rows)
    for p in PHASE_ORDER:
        if by_ph[p]:
            print(f"  {p:2}  " + ", ".join(
                f"{s}: {ph_st[p, s]}" for s in STATUSES if ph_st[p, s]),
                file=out)


# --------------------------------------------------------------------------
# The sources: the names a note may use, and the @req tags

ADA_NAME = r"[A-Za-z][A-Za-z0-9_]*"
UNIT_REF = re.compile(r"\b((?:EVC|ETCS|DMI|S076|Sim)_" + ADA_NAME
                      + r"(?:\." + ADA_NAME + r")*)")
TEST_REF = re.compile(r"\bevc_test\s+(" + ADA_NAME + r")")
REQ_TAG = re.compile(r"^\s*--\s*@req\s+(.*?)\s*$")
PACKAGE = re.compile(r"^\s*(?:private\s+)?package(?:\s+body)?\s+(" + ADA_NAME
                     + r"(?:\." + ADA_NAME + r")*)", re.M)
DECL = re.compile(r"^\s*(?:overriding\s+)?(?:procedure|function|type|"
                  r"subtype|package(?:\s+body)?)\s+(" + ADA_NAME + r")|"
                  r"^\s*(" + ADA_NAME + r")\s*(?:,\s*" + ADA_NAME
                  + r"\s*)*:(?!=)")


def strip_comments(text):
    return re.sub(r"--[^\n]*", "", text)


def read_sources():
    """units: lower-case package name -> the lower-case names declared
    in it (subprograms, types, objects, enumeration literals, children);
    tests: the lower-case subprogram names of test/src, and its string
    literals as they are."""
    units, tests, strings = {}, set(), set()
    for d in SOURCE_DIRS:
        for f in sorted((ROOT / d).glob("*.ad[sb]")):
            raw = f.read_text(errors="replace")
            text = strip_comments(raw)
            m = PACKAGE.search(text)
            if not m:
                continue
            names = units.setdefault(m.group(1).lower(), set())
            for a, b in re.findall(DECL.pattern, text, re.M):
                names.add((a or b).lower())
            for e in re.finditer(r"\btype\s+" + ADA_NAME + r"\s+is\s*\(",
                                 text):
                depth, k = 1, e.end()
                while k < len(text) and depth:
                    depth += {"(": 1, ")": -1}.get(text[k], 0)
                    k += 1
                names.update(x.lower() for x in
                             re.findall(ADA_NAME, text[e.end():k]))
            if d == "test/src":
                tests.update(x.lower() for x in re.findall(
                    r"\b(?:procedure|function)\s+(" + ADA_NAME + ")", text))
                strings.update(re.findall(r'"([^"\n]*)"', raw))
    for name in list(units):
        parent, _, child = name.rpartition(".")
        if parent:
            units.setdefault(parent, set()).add(child)
    return units, tests, strings


def check_notes(existing, units, tests, strings):
    """Every name a note uses exists in the sources."""
    errors = []
    for n, r in enumerate(existing, 2):
        note = r.get("note") or ""
        for m in UNIT_REF.finditer(note):
            parts = m.group(1).lower().split(".")
            unit = None
            for k in range(len(parts), 0, -1):
                if ".".join(parts[:k]) in units:
                    unit, rest = ".".join(parts[:k]), parts[k:]
                    break
            if unit is None:
                errors.append(f"line {n}: {r['clause']}: note names "
                              f"{m.group(1)}, no such unit")
            elif rest and rest[0] not in units[unit]:
                errors.append(f"line {n}: {r['clause']}: note names "
                              f"{m.group(1)}, not declared in the unit")
        for m in TEST_REF.finditer(note):
            name = m.group(1)
            if (name.lower() not in tests
                    and "scenario_" + name.lower() not in tests
                    and name not in strings):
                errors.append(f"line {n}: {r['clause']}: note names evc_test "
                              f"{name}, no such scenario, golden or dump")
    return errors


def read_req_tags():
    """(file, line, unit, clauses) per @req line of the tagged sources."""
    tags = []
    for d in TAG_DIRS:
        for f in sorted((ROOT / d).glob("*.ad[sb]")):
            lines = f.read_text(errors="replace").split("\n")
            text = strip_comments("\n".join(lines))
            m = PACKAGE.search(text)
            unit = m.group(1) if m else f.stem
            for k, line in enumerate(lines, 1):
                t = REQ_TAG.match(line)
                if t:
                    clauses = [c.strip() for c in t.group(1).split(",")
                               if c.strip()]
                    tags.append((f.relative_to(ROOT), k, unit, clauses))
    return tags


def check_req_tags(existing, tags):
    """Every tagged clause is an on-board row, done or partial, whose
    note names the tagged unit."""
    errors = []
    by_clause = {r["clause"]: r for r in existing}
    by_number = {}
    for r in existing:
        by_number.setdefault(NUMBER.match(r["clause"]).group(0), []).append(r)
    for f, k, unit, clauses in tags:
        where = f"{f}:{k}"
        for c in clauses:
            rows = [by_clause[c]] if c in by_clause else by_number.get(c, [])
            if not rows:
                errors.append(f"{where}: @req {c}: not an on-board clause of "
                              f"the matrix")
                continue
            for r in rows:
                if r["status"] not in ("done", "partial"):
                    errors.append(f"{where}: @req {c}: the matrix says "
                                  f"{r['status']} for {r['clause']}")
                elif unit.lower() not in (r["note"] or "").lower():
                    errors.append(f"{where}: @req {c}: the note of "
                                  f"{r['clause']} does not name {unit}")
    return errors


def check(rows, existing):
    errors = []
    if existing is None:
        return ["the CSV does not exist; run the tool to create it"]
    if existing and list(existing[0].keys()) != list(COLUMNS):
        errors.append(f"columns are {list(existing[0].keys())}, "
                      f"expected {list(COLUMNS)}")
    for n, c in UNQUOTED:
        errors.append(f"line {n}: {c}: the line is not as the tool writes "
                      f"it (a comma or a quote of the note outside quotes); "
                      f"run the tool without an option to quote it")
    for n, r in enumerate(existing, 2):
        st, note = r.get("status", ""), (r.get("note") or "").strip()
        if st not in STATUSES:
            errors.append(f"line {n}: {r.get('clause')}: status {st!r} "
                          f"not in {', '.join(STATUSES)}")
        elif st in NEEDS_NOTE and not note:
            errors.append(f"line {n}: {r.get('clause')}: status {st} "
                          f"needs a note")
    key = [c for c in COLUMNS if c not in ("status", "note")]
    want = [tuple(r[c] for c in key) for r in rows]
    have = [tuple(r.get(c, "") for c in key) for r in existing]
    if want != have:
        ws, hs = set(want), set(have)
        for t in sorted(ws - hs, key=lambda t: sort_key(t[0]))[:20]:
            errors.append(f"missing or different: {','.join(t)}")
        for t in sorted(hs - ws, key=lambda t: sort_key(t[0]))[:20]:
            errors.append(f"not expected: {','.join(t)}")
        if ws == hs:
            errors.append("rows are not in clause order")
    return errors


BACKLOG = ROOT / "doc" / "BACKLOG.csv"
BACKLOG_ID = re.compile(r"\bB\d+\b")
OPEN_STATUSES = ("partial", "todo", "deferred")


def read_backlog():
    """The state of every item of doc/BACKLOG.csv by its id ({} when
    the file is absent)."""
    if not BACKLOG.exists():
        return {}
    with open(BACKLOG, newline="", encoding="utf-8") as f:
        lines = [line for line in f if not line.startswith("#")]
    return {row[0]: row[2] for row in csv.reader(lines) if len(row) >= 3}


def stale_rows(existing, states):
    """The rows of status partial, todo or deferred whose note names a
    backlog id that is done or dropped: done work hidden behind a stale
    note, to be re-read. (line, clause, status, [(id, state)]) each."""
    out = []
    for n, r in enumerate(existing, 2):
        if r.get("status") not in OPEN_STATUSES:
            continue
        ids = OrderedDict.fromkeys(BACKLOG_ID.findall(r.get("note") or ""))
        closed = [(i, states[i]) for i in ids
                  if states.get(i) in ("done", "dropped")]
        if closed:
            out.append((n, r["clause"], r["status"], closed))
    return out


PLAN = ROOT / "doc" / "EVC-PLAN.md"
OUTCOME = re.compile(r"^## \d+\. (E\d)\b.*outcome", re.M)
NOTE_PHASE = re.compile(r"^\s*(E\d)\b")


def closed_phases():
    """The phases with an outcome section in doc/EVC-PLAN.md ("## 14.
    E5 — Radio, level 2: outcome"): closed, no row waits for them."""
    if not PLAN.exists():
        return set()
    return set(OUTCOME.findall(PLAN.read_text(encoding="utf-8")))


def closed_phase_rows(existing, closed):
    """The deferred rows whose note gives a closed phase as the reason,
    its name at the head of the note ("E4 (Supervised Manoeuvre)", "E3:
    ..."): (line, clause, phase) each. A phase named later in the note
    ("with the ATO on-board after E4") is not the reason."""
    out = []
    for n, r in enumerate(existing, 2):
        if r.get("status") != "deferred":
            continue
        m = NOTE_PHASE.match(r.get("note") or "")
        if m and m.group(1) in closed:
            out.append((n, r["clause"], m.group(1)))
    return out


def check_stale(existing):
    """--check: an error per partial or todo row citing a closed backlog
    item and per deferred row whose reason is a closed phase; the
    deferred rows citing a closed item are counted, not failed (a
    deferred row may cite the item that deferred it)."""
    stale = stale_rows(existing, read_backlog())
    deferred = [s for s in stale if s[2] == "deferred"]
    print(f"{len(deferred)} deferred rows cite a closed backlog item "
          f"(--stale lists them)")
    return ([f"line {n}: {c}: status {st} but its note cites "
             + ", ".join(f"{i} ({s})" for i, s in ids)
             + ": re-read the row"
             for n, c, st, ids in stale if st != "deferred"]
            + [f"line {n}: {c}: deferred to {p}, a closed phase (its "
               f"outcome is in doc/EVC-PLAN.md): re-read the row"
               for n, c, p in closed_phase_rows(existing, closed_phases())])


def compare(md_table, pdf_table):
    diffs = []
    for clause in sorted(set(md_table) | set(pdf_table), key=sort_key):
        a, b = md_table.get(clause), pdf_table.get(clause)
        if a is None or b is None:
            diffs.append(f"{clause}: only in {'pdf' if a is None else 'md'} "
                         f"({(a or b)[2]})")
            continue
        fa, fb = list(a[0]), list(b[0])
        if a[1]:                   # markdown merged definition/informative
            if (fa[2] or fa[3]) and (fb[2] or fb[3]):
                fa[2], fa[3] = fb[2], fb[3]
        if fa != fb:
            show = lambda f: "".join("x" if v else "." for v in f)
            diffs.append(f"{clause}: md {show(a[0])} ({a[2]}) "
                         f"pdf {show(b[0])} ({b[2]})")
    return diffs


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    g = ap.add_mutually_exclusive_group()
    g.add_argument("--check", action="store_true",
                   help="verify the CSV, exit 1 on error")
    g.add_argument("--summary", action="store_true", help="counts only")
    g.add_argument("--stale", action="store_true",
                   help="list the partial, todo and deferred rows whose "
                        "note cites a backlog item done or dropped")
    g.add_argument("--compare", action="store_true",
                   help="compare the markdown and the PDF (needs pymupdf)")
    ap.add_argument("--pdf", action="store_true",
                    help="read the PDF instead of the markdown (needs pymupdf)")
    ap.add_argument("--csv", type=Path, default=CSV, help=f"default {CSV}")
    ap.add_argument("-v", "--verbose", action="store_true",
                    help="also list the repairs made to the markdown")
    args = ap.parse_args()
    if args.check:
        # the reading of a note written by hand, before the file's
        selftest()

    if args.summary:
        existing = read_csv(args.csv)
        if existing is None:
            raise SystemExit(f"{args.csv} does not exist")
        summary(existing)
        return 0

    if args.stale:
        existing = read_csv(args.csv)
        if existing is None:
            raise SystemExit(f"{args.csv} does not exist")
        stale = stale_rows(existing, read_backlog())
        for n, c, st, ids in stale:
            print(f"line {n}: {c}: {st}: "
                  + ", ".join(f"{i} {s}" for i, s in ids))
        print(f"{len(stale)} rows cite a closed backlog item")
        phased = closed_phase_rows(existing, closed_phases())
        for n, c, p in phased:
            print(f"line {n}: {c}: deferred to {p}, a closed phase")
        print(f"{len(phased)} deferred rows give a closed phase as the "
              f"reason")
        return 0

    if args.compare:
        md_t, w1 = classify(parse_markdown(MD)[0])
        pdf_t, w2 = classify(parse_pdf(PDF)[0])
        diffs = compare(md_t, pdf_t)
        onb = lambda t: sum(1 for v in t.values() if v[0][0])
        print(f"markdown: {len(md_t)} clauses, {onb(md_t)} on-board; "
              f"pdf: {len(pdf_t)} clauses, {onb(pdf_t)} on-board")
        for d in diffs:
            print("  " + d)
        print(f"{len(diffs)} differences")
        return 1 if diffs else 0

    entries, warnings = (parse_pdf(PDF) if args.pdf else parse_markdown(MD))
    table, w = classify(entries)
    rows, w2 = build_rows(table)
    warnings += w + w2
    for msg in warnings:
        if not msg.startswith("note: "):
            print("warning: " + msg, file=sys.stderr)
        elif args.verbose:
            print(msg, file=sys.stderr)
    existing = read_csv(args.csv)

    if args.check:
        errors = check(rows, existing)
        if existing:
            units, tests, strings = read_sources()
            errors += check_notes(existing, units, tests, strings)
            tags = read_req_tags()
            errors += check_req_tags(existing, tags)
            errors += check_stale(existing)
            print(f"{sum(len(t[3]) for t in tags)} @req clauses on "
                  f"{len(tags)} lines of {len({t[0] for t in tags})} files")
        summary(existing or [])
        for e in errors:
            print("error: " + e)
        if errors:
            print(f"{len(errors)} errors")
            return 1
        print("ok")
        return 0

    old = OrderedDict((r["clause"], r) for r in existing or [])
    for r in rows:
        if r["clause"] in old:
            r["status"] = old[r["clause"]]["status"]
            r["note"] = old[r["clause"]]["note"]
    new = [r["clause"] for r in rows if r["clause"] not in old]
    gone = [c for c in old if c not in {r["clause"] for r in rows}]
    write_csv(args.csv, rows)
    if existing is not None:
        for c in new:
            print(f"appeared: {c}")
        for c in gone:
            print(f"disappeared: {c} (status {old[c]['status']}, "
                  f"note {old[c]['note']!r})")
    print(f"wrote {args.csv}")
    summary(rows)
    return 0


if __name__ == "__main__":
    sys.exit(main())
