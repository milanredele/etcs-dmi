#!/usr/bin/env python3
"""Check etcs_language.toml against SCHEMA.md and against the SRS markdown.

Usage: python3 evc/language/check_catalogue.py [catalogue.toml]

Standard library only; needs Python 3.11 or newer (tomllib).

1. Schema: every variable, packet and message entry has the keys SCHEMA.md
   defines and nothing else; bits in 1 .. 32 (NID_RADIO: 64); min/max and
   special values fit the width; spare values (single values and "a..b"
   ranges) fit, lie within min .. max, hold no special value and do not
   overlap; bcd variables are unsigned with a whole number of digits;
   every packet starts NID_PACKET [Q_DIR]
   L_PACKET (packet 255 and track-to-train packet 0 excepted, 7.3.3.5); every
   `var` is defined; every `if`, `loop` and `raw` variable was read before
   at this level or an enclosing one; condition values fit the variable;
   no name read twice at one record level (packet or loop body, `if`
   blocks flattened into it) without `as`.
2. Markdown (doc/SRS/SUBSET-026_v400/sections/07_ertms_etcs_language.md and
   08_messages.md): for every packet, the flattened list of variable names
   (loops and conditions flattened, (k)/(n) suffixes dropped, "10 + 14"
   read as NID_C, NID_BG) equals the markdown table, and each length equals
   `bits`; the packet lists 7.4.1.1 and 7.4.1.2; the variable headings of
   7.5 (name, clause, length); the message tables of 8.6 and 8.7 (the
   picture text of the markdown). A difference that is a defect of the
   markdown is listed in KNOWN_MD_DEFECTS with the PDF page that shows the
   correct content; anything else fails.
3. Chapter 6 (06_management_of_older_system_versions.md): every layout of
   older versions (an entry with `versions`) equals the table of its clause
   (or of its `table`, a chapter 7 table) as in 2; every packet table of
   6.5.1.5 and 6.5.2.3 is a layout of the catalogue or equals the packet
   of 4.0.0; the packet lists equal `packet_lists`; the width of every
   variable table is that of the variable, of one of its layouts or of
   the variable of older versions under that clause (KNOWN6 for a
   defect of the markdown); the codes a variable table lists (binary or
   decimal) are judged as the catalogue judges them in its versions: by
   the variable's `tables` entry, layout or variable of older versions
   under that clause, else by the variable of 4.0.0 (KNOWN_TABLES6 for a
   table left to the encoder or to the sender's kind).

Exit status 0 only when everything passes.
"""
import os
import re
import sys

if sys.version_info < (3, 11):
    sys.exit("check_catalogue.py needs Python 3.11 or newer (tomllib)")
import tomllib

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
SECTIONS = os.path.join(ROOT, "doc", "SRS", "SUBSET-026_v400", "sections")
MD7 = os.path.join(SECTIONS, "07_ertms_etcs_language.md")
MD8 = os.path.join(SECTIONS, "08_messages.md")

# Variables written "10 + 14" in chapter 7: NID_C then NID_BG, no entry.
COMBINED = {"NID_LRBG", "NID_PRVLRBG", "NID_LTRBG"}
# Variables wider than 32 bits (SCHEMA.md, "Variables").
WIDE = {"NID_RADIO": 64}
SENDERS = {"balise", "loop", "rbc", "riu"}
DIRECTIONS = {"track_to_train", "train_to_track"}

# Differences between the catalogue and the markdown that are defects of
# the markdown, each with the PDF page (SUBSET-026-7_v400.pdf unless said
# otherwise) that shows the right content. Key: (kind, identifier).
KNOWN_MD_DEFECTS = {
    ("variable-heading", "A_NVP23"):
        "7.5.0.5 A_NVP23, PDF p. 47: the markdown heading '### 7.5.0.5' lost "
        "the name (it went into the table of A_NVP12)",
    ("variable-length", "D_AXLELOAD"):
        "7.5.1.2 D_AXLELOAD, PDF p. 47: the markdown heading has no table, the "
        "table (15 bits) sits before it, merged into the table of D_ADHESION",
    ("variable-length", "D_PBD"):
        "7.5.1.19.1 D_PBD, PDF p. 50: the markdown heading has no table, the "
        "table (15 bits) sits before it, merged into the table of D_OL",
    ("variable-length", "D_POSOFF"):
        "7.5.1.20 D_POSOFF, PDF p. 50: the markdown heading has no table, the "
        "table (15 bits) sits before it, merged into the table of D_PBDSR",
    ("variable-length", "L_AXLELOAD"):
        "7.5.1.42 L_AXLELOAD, PDF p. 53: the markdown heading has no table, the "
        "table (15 bits) sits before it, merged into the table of L_ADHESION",
    ("variable-length", "Q_NVSBFBPERM"):
        "7.5.1.123.6 Q_NVSBFBPERM, PDF p. 81: the markdown heading has no table, "
        "the table (1 bit) sits before it, merged into the table of Q_NVLOCACC",
    ("packet-heading", "track_to_train:0"):
        "packet 0 (7.4.2.0), PDF p. 12: the markdown start line is plain text, "
        "not a heading",
    ("packet-heading", "track_to_train:66"):
        "packet 66 (7.4.2.18), PDF p. 27: the markdown start line is plain text, "
        "not a heading",
    ("packet-heading", "track_to_train:254"):
        "packet 254 (7.4.2.38), PDF p. 39: the markdown start line is plain "
        "text, not a heading",
    ("packet-heading", "train_to_track:1"):
        "packet 1 (7.4.3.2), PDF p. 40: the markdown start line is plain text, "
        "not a heading",
    ("packet-heading", "train_to_track:44"):
        "packet 44 (7.4.3.6), PDF p. 44: the markdown start line is plain text, "
        "not a heading",
    ("packet", "track_to_train:63"):
        "packet 63 (7.4.2.16), PDF p. 27: the last row NID_BG(k), 14 bits, is "
        "plain text after the page break in the markdown, not a table row",
}

# How to repair the markdown table of a packet before comparing, for the
# packet defects above: (index, row to insert).
MD_PACKET_PATCHES = {
    ("track_to_train", 63): (6, ("NID_BG", 14)),
}


class Report:
    def __init__(self):
        self.errors = []
        self.known = []
        self.tables = []
        self.info = []

    def err(self, where, msg):
        self.errors.append(f"ERROR {where}: {msg}")

    def note(self, msg):
        self.info.append(msg)


R = Report()

# --------------------------------------------------------------------------
# 1. Schema
# --------------------------------------------------------------------------
VAR_KEYS = {"bits", "clause", "min", "max", "special", "scale", "resolution",
            "spare", "bcd", "versions", "layouts", "tables"}
# the system versions before 3.0 that chapter 6 gives layouts (SCHEMA.md
# "Older system versions")
OLD_VERSIONS = ["1.0", "1.1", "2.0", "2.1", "2.2", "2.3"]
SPARE_RANGE_RE = re.compile(r"^\s*(-?\d+)\s*\.\.\s*(-?\d+)\s*$")


def spare_ranges(v):
    """The spare values of a variable as (a, b) ranges; None items for
    the malformed ones."""
    out = []
    for item in v.get("spare", []) if isinstance(v.get("spare", []), list) else []:
        if isinstance(item, int) and not isinstance(item, bool):
            out.append((item, item))
        elif isinstance(item, str) and SPARE_RANGE_RE.match(item):
            m = SPARE_RANGE_RE.match(item)
            out.append((int(m.group(1)), int(m.group(2))))
        else:
            out.append(None)
    return out


def is_spare(v, x):
    return any(r and r[0] <= x <= r[1] for r in spare_ranges(v))
PACKET_KEYS = {"nid", "name", "clause", "direction", "sent_by", "fields"}
PACKET_OPTIONAL_KEYS = {"versions", "table"}
MESSAGE_KEYS = {"nid", "name", "clause", "direction", "sent_by", "fields", "packets"}
# the keys a message may have besides
MESSAGE_OPTIONAL_KEYS = {"invariant", "versions"}
NAME_RE = re.compile(r"^[A-Z][A-Z0-9]*(_[A-Z0-9]+)+$")
COND_RE = re.compile(r"^([A-Z][A-Z0-9_]*)\s*(==|!=|<=|>=|<|>)\s*(-?\d+)$")
COND_IN_RE = re.compile(r"^([A-Z][A-Z0-9_]*)\s+in\s+\[\s*(-?\d+(?:\s*,\s*-?\d+)*)\s*\]$")


def var_range(v):
    bits = v["bits"]
    signed = v.get("min", 0) < 0
    lo = -(1 << (bits - 1)) if signed else 0
    hi = (1 << (bits - 1)) - 1 if signed else (1 << bits) - 1
    return lo, hi


def check_variables(variables):
    for name, v in variables.items():
        w = f"variable {name}"
        if not NAME_RE.match(name):
            R.err(w, "name is not an SRS variable name")
        if name in COMBINED:
            R.err(w, "10 + 14 variable must not have an entry (NID_C, NID_BG instead)")
        if not isinstance(v, dict):
            R.err(w, "not a table")
            continue
        for k in v:
            if k not in VAR_KEYS:
                R.err(w, f"unknown key {k!r}")
        bits = v.get("bits")
        if not isinstance(bits, int):
            R.err(w, "bits missing")
            continue
        if name in WIDE:
            if bits != WIDE[name]:
                R.err(w, f"bits {bits}, expected {WIDE[name]}")
        elif not 1 <= bits <= 32:
            R.err(w, f"bits {bits} not in 1 .. 32")
        c = v.get("clause")
        vs = check_versions(v, w)
        if vs:
            if not isinstance(c, str) or not re.match(r"^6\.5\.[12](\.\d+)+$", c):
                R.err(w, f"clause {c!r} of older versions is not a 6.5 clause")
        elif not isinstance(c, str) or not re.match(r"^7\.5\.[01](\.\d+)+$", c):
            R.err(w, f"clause {c!r} is not a 7.5 clause")
        lays = v.get("layouts", [])
        if not isinstance(lays, list) or (lays and vs):
            R.err(w, "layouts is not a list, or of a variable of older versions")
            lays = []
        taken = set()
        for lay in lays:
            lvs = check_versions(lay, w + " layout") if isinstance(lay, dict) else None
            if not lvs:
                R.err(w, "a layout without versions")
                continue
            if taken & set(lvs):
                R.err(w, "two layouts for one version")
            taken |= set(lvs)
            if "layouts" in lay:
                R.err(w, "a layout with layouts")
            check_variables({name + "_V" + lvs[0].replace(".", "_"): lay})
        tabs = v.get("tables", [])
        if not isinstance(tabs, list) or (tabs and vs):
            R.err(w, "tables is not a list, or of a variable of older versions")
            tabs = []
        taken = set()
        for tab in tabs:
            tvs = check_versions(tab, w + " table") if isinstance(tab, dict) else None
            if not tvs:
                R.err(w, "a table without versions")
                continue
            if taken & set(tvs):
                R.err(w, "two tables for one version")
            taken |= set(tvs)
            if "bits" in tab or "layouts" in tab or "tables" in tab:
                R.err(w, "a table with bits, layouts or tables")
                continue
            check_variables({name + "_V" + tvs[0].replace(".", "_"): dict(tab, bits=bits)})
        lo, hi = var_range(v)
        mn, mx = v.get("min", 0), v.get("max", hi)
        for k, x in (("min", mn), ("max", mx)):
            if not isinstance(x, int) or not lo <= x <= hi:
                R.err(w, f"{k} {x!r} outside {lo} .. {hi}")
        if isinstance(mn, int) and isinstance(mx, int) and mn > mx:
            R.err(w, f"min {mn} > max {mx}")
        sp = v.get("special", {})
        if not isinstance(sp, dict):
            R.err(w, "special is not a table")
            sp = {}
        for k, t in sp.items():
            if not re.fullmatch(r"-?\d+", k):
                R.err(w, f"special key {k!r} is not a number")
                continue
            if not lo <= int(k) <= hi:
                R.err(w, f"special value {k} outside {lo} .. {hi}")
            if not isinstance(t, str) or not t:
                R.err(w, f"special value {k} has no text")
        if "spare" in v:
            if not isinstance(v["spare"], list) or not v["spare"]:
                R.err(w, "spare is not a non-empty list")
            seen = []
            for item, r in zip(v["spare"] if isinstance(v["spare"], list) else [],
                               spare_ranges(v)):
                if r is None:
                    R.err(w, f"spare {item!r} is neither a value nor a range \"a..b\"")
                    continue
                a, b = r
                if not lo <= a <= b <= hi:
                    R.err(w, f"spare {item!r} outside {lo} .. {hi} or empty")
                if isinstance(mn, int) and isinstance(mx, int) and (b < mn or a > mx):
                    R.err(w, f"spare {item!r} outside min .. max, spare already")
                for k in sp:
                    if re.fullmatch(r"-?\d+", k) and a <= int(k) <= b:
                        R.err(w, f"spare {item!r} holds the special value {k}")
                for c, d in seen:
                    if a <= d and c <= b:
                        R.err(w, f"spare {item!r} overlaps another")
                seen.append((a, b))
        if "bcd" in v:
            if not isinstance(v["bcd"], bool):
                R.err(w, "bcd is not true or false")
            elif v["bcd"] and (bits % 4 != 0 or lo < 0):
                R.err(w, "bcd needs an unsigned variable of whole 4-bit digits")
        if "scale" in v and v["scale"] != "Q_SCALE":
            R.err(w, f"scale {v['scale']!r}")
        if "resolution" in v and not isinstance(v["resolution"], str):
            R.err(w, "resolution is not text")


def parse_cond(cond, variables, readable, where):
    """Return the variable of a condition; report errors."""
    m = COND_RE.match(cond)
    if m:
        var, vals = m.group(1), [int(m.group(3))]
    else:
        m = COND_IN_RE.match(cond)
        if not m:
            R.err(where, f"condition {cond!r} not in the form of SCHEMA.md")
            return None
        var, vals = m.group(1), [int(x) for x in m.group(2).split(",")]
    if var not in readable:
        R.err(where, f"condition variable {var} not read before at this or an enclosing level")
        return var
    v = variables.get(readable[var])
    if v:
        lo, hi = var_range(v)
        valid = set(range(v.get("min", 0), v.get("max", hi) + 1)) | {int(k) for k in v.get("special", {})}
        for x in vals:
            if not lo <= x <= hi:
                R.err(where, f"condition value {x} outside the width of {var}")
            elif x not in valid:
                R.err(where, f"condition value {x} of {var} is neither in min .. max nor special")
            elif is_spare(v, x):
                R.err(where, f"condition value {x} of {var} is spare")
    return var


def check_fields(fields, variables, where, readable, names, used):
    """readable: name (var or as) -> variable read so far at this or an
    enclosing level; names: component names of this record level."""
    if not isinstance(fields, list) or not fields:
        R.err(where, "fields is not a non-empty list")
        return
    for i, f in enumerate(fields):
        w = f"{where} field {i + 1}"
        if not isinstance(f, dict):
            R.err(w, "not a table")
            continue
        kinds = [k for k in ("var", "if", "loop", "raw") if k in f]
        if len(kinds) != 1:
            R.err(w, f"exactly one of var, if, loop, raw expected, got {kinds}")
            continue
        kind = kinds[0]
        allowed = {"var": {"var", "as"}, "if": {"if", "fields"}, "loop": {"loop", "fields"}, "raw": {"raw"}}[kind]
        for k in f:
            if k not in allowed:
                R.err(w, f"unknown key {k!r} in a {kind} field")
        if kind == "var":
            name = f["var"]
            if name not in variables:
                R.err(w, f"variable {name} not defined")
            used.add(name)
            comp = f.get("as", name)
            if "as" in f and not NAME_RE.match(f["as"]):
                R.err(w, f"as {f['as']!r} is not an identifier")
            if comp in names:
                R.err(w, f"{comp} occurs twice at one record level (give it an `as`)")
            names.add(comp)
            readable[name] = name
            readable[comp] = name
        elif kind == "if":
            parse_cond(f["if"], variables, readable, w)
            # an if block adds components to the enclosing record (names),
            # but what it reads is visible only inside it (readable copy)
            check_fields(f.get("fields"), variables, w + " (if)", dict(readable), names, used)
        elif kind == "loop":
            var = f["loop"]
            if var not in readable:
                R.err(w, f"loop variable {var} not read before")
            check_fields(f.get("fields"), variables, w + " (loop)", dict(readable), set(), used)
        elif kind == "raw":
            if f["raw"] not in readable:
                R.err(w, f"raw length variable {f['raw']} not read before")


def check_versions(entry, where):
    """The versions of a layout of older versions, None for 4.0.0."""
    if "versions" not in entry:
        return None
    vs = entry["versions"]
    if not isinstance(vs, list) or not vs or len(set(vs)) != len(vs) \
            or not set(vs) <= set(OLD_VERSIONS):
        R.err(where, f"versions {vs!r} is not a list of distinct versions of {OLD_VERSIONS}")
        return None
    return [v for v in OLD_VERSIONS if v in vs]


def entry_variables(variables, versions):
    """The variables an entry of these versions may read: of 4.0.0 the
    variables without versions, of older versions also those of theirs."""
    return {n: v for n, v in variables.items()
            if "versions" not in v or (versions and set(versions) <= set(v["versions"]))}


def bits_in(variables, name, versions):
    """The width of a variable in an entry of these versions: of its
    layout for them, else its own."""
    v = variables.get(name, {})
    for lay in v.get("layouts", []):
        if versions and set(versions) <= set(lay.get("versions", [])):
            return lay.get("bits")
    return v.get("bits")


def check_packets(packets, variables, used):
    seen = set()
    for p in packets:
        nid, d = p.get("nid"), p.get("direction")
        w = f"packet {d}:{nid}"
        for k in PACKET_KEYS:
            if k not in p:
                R.err(w, f"missing key {k}")
        for k in p:
            if k not in PACKET_KEYS | PACKET_OPTIONAL_KEYS:
                R.err(w, f"unknown key {k!r}")
        if not isinstance(nid, int) or not 0 <= nid <= 255:
            R.err(w, "nid not in 0 .. 255")
        if d not in DIRECTIONS:
            R.err(w, f"direction {d!r}")
        vs = check_versions(p, w)
        for v in vs or [None]:
            if (d, nid, v) in seen:
                R.err(w, "defined twice" + (f" for {v}" if v else ""))
            seen.add((d, nid, v))
        c = p.get("clause", "")
        want = "7.4.2." if d == "track_to_train" else "7.4.3."
        if vs:
            t = p.get("table", c)
            if not isinstance(c, str) or not c.startswith("6.5."):
                R.err(w, f"clause {c!r} of a layout of older versions is not in 6.5")
            if not isinstance(t, str) or not (t.startswith("6.5.") or t.startswith(want)):
                R.err(w, f"table {t!r} is neither in 6.5 nor in {want[:-1]}")
        elif "table" in p:
            R.err(w, "table without versions")
        elif not isinstance(c, str) or not c.startswith(want):
            R.err(w, f"clause {c!r} is not in {want[:-1]}")
        sb = p.get("sent_by")
        if not isinstance(sb, list) or not sb or not set(sb) <= SENDERS:
            R.err(w, f"sent_by {sb!r}")
        fields = p.get("fields", [])
        heads = [f.get("var") for f in fields[:3] if isinstance(f, dict)]
        if nid == 255:
            if heads != ["NID_PACKET"] or len(fields) != 1:
                R.err(w, "packet 255 is NID_PACKET only")
        elif nid == 0 and d == "track_to_train":
            if heads != ["NID_PACKET", "NID_VBCMK"]:
                R.err(w, "packet 0 (7.3.3.5) is NID_PACKET, NID_VBCMK")
        elif d == "track_to_train":
            if heads != ["NID_PACKET", "Q_DIR", "L_PACKET"]:
                R.err(w, f"header {heads}, expected NID_PACKET Q_DIR L_PACKET")
        elif heads[:2] != ["NID_PACKET", "L_PACKET"]:
            R.err(w, f"header {heads[:2]}, expected NID_PACKET L_PACKET")
        check_fields(fields, entry_variables(variables, vs), w, {}, set(), used)
    return {(d, n, v) for d, n, v in seen}


def check_messages(messages, variables, packet_keys, used):
    seen = set()
    for m in messages:
        nid, d = m.get("nid"), m.get("direction")
        w = f"message {nid}"
        for k in MESSAGE_KEYS:
            if k not in m:
                R.err(w, f"missing key {k}")
        for k in m:
            if k not in MESSAGE_KEYS | MESSAGE_OPTIONAL_KEYS:
                R.err(w, f"unknown key {k!r}")
        if m.get("invariant", False) not in (True, False):
            R.err(w, f"invariant {m.get('invariant')!r}")
        if not isinstance(nid, int) or not 0 <= nid <= 255:
            R.err(w, "nid not in 0 .. 255")
        vs = check_versions(m, w)
        for v in vs or [None]:
            if (nid, v) in seen:
                R.err(w, "defined twice" + (f" for {v}" if v else ""))
            seen.add((nid, v))
        if d not in DIRECTIONS:
            R.err(w, f"direction {d!r}")
        c = m.get("clause", "")
        want = "6.5." if vs else "8.7." if d == "track_to_train" else "8.6."
        if not isinstance(c, str) or not c.startswith(want):
            R.err(w, f"clause {c!r} is not in {want[:-1]}")
        sb = m.get("sent_by")
        if not isinstance(sb, list) or not sb or not set(sb) <= {"rbc", "riu"}:
            R.err(w, f"sent_by {sb!r}")
        fields = m.get("fields", [])
        heads = [f.get("var") for f in fields[:5] if isinstance(f, dict)]
        if d == "track_to_train":
            want_h = ["NID_MESSAGE", "L_MESSAGE", "T_TRAIN", "M_ACK", "NID_C"]
            if nid == 38:  # 8.7.16: the table has no NID_LRBG
                want_h = want_h[:4]
            if heads[:len(want_h)] != want_h:
                R.err(w, f"header {heads}, expected {want_h} (8.4.4.6.1)")
        else:
            want_h = ["NID_MESSAGE", "L_MESSAGE", "T_TRAIN", "NID_ENGINE"]
            if heads[:4] != want_h:
                R.err(w, f"header {heads[:4]}, expected {want_h} (8.4.4.7.1)")
        check_fields(fields, entry_variables(variables, vs), w, {}, set(), used)
        pks = m.get("packets")
        if not isinstance(pks, list):
            R.err(w, "packets is not a list")
            continue
        pd = "track_to_train" if d == "track_to_train" else "train_to_track"
        listed = set()
        opt_seen = False
        for i, e in enumerate(pks):
            we = f"{w} packet entry {i + 1}"
            if not isinstance(e, dict):
                R.err(we, "not a table")
                continue
            for k in e:
                if k not in {"nid", "one_of", "optional", "repeat", "from"}:
                    R.err(we, f"unknown key {k!r}")
            if ("nid" in e) == ("one_of" in e):
                R.err(we, "exactly one of nid, one_of expected")
                continue
            nids = [e["nid"]] if "nid" in e else e["one_of"]
            for n in nids:
                if not all((pd, n, v) in packet_keys or (pd, n, None) in packet_keys
                           for v in vs or [None]):
                    R.err(we, f"packet {pd}:{n} not in the catalogue")
                key = (n, tuple(e.get("from", ())))
                if key in listed:
                    R.err(we, f"packet {n} listed twice")
                listed.add(key)
            if e.get("optional", False):
                opt_seen = True
            elif opt_seen:
                R.err(we, "mandatory packet after an optional one")
            if "from" in e and (not isinstance(e["from"], list) or not set(e["from"]) <= set(sb or [])):
                R.err(we, f"from {e.get('from')!r} not a subset of sent_by")
        if d == "train_to_track":
            has_pos = any(e.get("one_of") == [0, 1] for e in pks if isinstance(e, dict))
            no_pos = nid in (146, 154, 155, 156, 159)  # 8.4.4.7.2
            if has_pos == no_pos:
                R.err(w, "packet 0 or 1 presence contradicts 8.4.4.7.2")


# --------------------------------------------------------------------------
# 2. Markdown cross-checks
# --------------------------------------------------------------------------
def flatten(fields, variables):
    out = []
    for f in fields:
        if "var" in f:
            out.append((f["var"], variables.get(f["var"], {}).get("bits")))
        elif "raw" in f:
            out.append(("RAW", None))
        else:
            out += flatten(f.get("fields", []), variables)
    return out


def md_cells(line):
    s = line.strip()
    if not (s.startswith("|") and s.endswith("|")):
        return None
    return [c.strip() for c in s[1:-1].split("|")]


def md_packets(text):
    """(direction, nid) -> list of (name, length) from the markdown tables."""
    lines = text.split("\n")
    start = re.compile(r"^(?:### )?(7\.4\.([23])\.[\d.]+) Packet [Nn]umber (\d+):")
    res = {}
    cur = None
    for ln in lines:
        m = start.match(ln)
        if m:
            d = "track_to_train" if m.group(2) == "2" else "train_to_track"
            cur = (d, int(m.group(3)))
            res[cur] = []
            if not ln.startswith("### "):
                key = ("packet-heading", f"{d}:{cur[1]}")
                if key in KNOWN_MD_DEFECTS:
                    R.known.append(KNOWN_MD_DEFECTS[key])
                else:
                    R.err(f"packet {d}:{cur[1]}", "markdown start line is not a heading")
            continue
        if ln.startswith("## **7.4.4") or ln.startswith("# **7.5"):
            cur = None
        if cur is None:
            continue
        cells = md_cells(ln)
        if not cells:
            continue
        cells = [c for c in cells if c != ""]
        if not cells:
            continue
        if cells[0].startswith("Other"):
            res[cur].append(("RAW", None))
            continue
        # "NID_PACKET<br>8": name and length merged in one cell (packet 181)
        parts = cells[0].split("<br>")
        if len(parts) == 2 and re.fullmatch(r"\d+", parts[1].strip()):
            cells = [parts[0], parts[1]] + cells[1:]
        first = cells[0].replace("<br>", " ").strip()
        nm = re.match(r"^([A-Z][A-Z0-9]*(?:_[A-Z0-9]+)+)\s*(?:\([^)]*\))?$", first)
        if not nm or len(cells) < 2:
            continue
        # "8<br>= 255 (1111 1111)": length and comment merged (packet 255);
        # "_2_": italics (packet 63)
        length = cells[1].split("<br>")[0].strip().strip("_*").strip()
        name = nm.group(1)
        if re.fullmatch(r"10\s*\+\s*14", length):
            res[cur] += [("NID_C", 10), ("NID_BG", 14)]
        elif re.fullmatch(r"\d+", length):
            res[cur].append((name, int(length)))
        else:
            res[cur].append((name, length))
    return res


def md_packet_lists(text):
    """The lists 7.4.1.1 and 7.4.1.2 of the markdown."""
    sec = text.split("### 7.4.1.1 Track to Train", 1)[1].split("### 7.4.1.3", 1)[0]
    res = set()
    d = "track_to_train"
    for ln in sec.split("\n"):
        cells = md_cells(ln)
        if not cells:
            continue
        if cells[0].startswith("7.4.1.2"):
            d = "train_to_track"
            continue
        if re.fullmatch(r"\d+", cells[0]):
            res.add((d, int(cells[0])))
    return res


def md_variables(text):
    """name -> (clause, length or None) from the 7.5 headings."""
    sec = text.split("# **7.5 Definitions of Variables**", 1)[1]
    lines = sec.split("\n")
    head = re.compile(r"^### (7\.5\.[\d.]+?)\s*([A-Z][A-Z0-9_]*)?\s*(?:\(Values to be assigned[^)]*\))?\s*$")
    res = {}
    empty = []
    cur = None
    for ln in lines:
        m = head.match(ln)
        if m:
            if m.group(2):
                cur = m.group(2)
                res[cur] = [m.group(1), None]
            else:
                empty.append(m.group(1))
                cur = None
            continue
        if cur and res[cur][1] is None:
            b = re.search(r"\|\s*(\d+(?:\s*\+\s*\d+)?)\s*bits?\b", ln)
            if b:
                res[cur][1] = b.group(1).replace(" ", "")
    return res, empty


def md_messages(text):
    """nid -> list of items: variable names, ('P', n), ('P', 0, 1), 'OPT'."""
    res = {}
    parts = re.split(r"^## \*\*(8\.[67]\.[\d.]+) Message (\d+): .*$", text, flags=re.M)
    for i in range(1, len(parts), 3):
        nid = int(parts[i + 1])
        body = parts[i + 2]
        m = re.search(r"<!-- Start of picture text -->(.*?)<!-- End of picture text -->", body, re.S)
        if not m:
            continue
        rows = [r.strip() for r in m.group(1).replace("\n", " ").split("<br>")]
        items = []
        for r in rows:
            mm = re.match(r"^(\d+)\s+(.*)$", r)
            if not mm:
                # continuation of a broken variable name (Q_MARQSTREAS / ON)
                if items and isinstance(items[-1], str) and re.fullmatch(r"[A-Z_]+", r.split()[0] if r else ""):
                    items[-1] += r.split()[0]
                continue
            rest = mm.group(2)
            pk = re.search(r"[Pp]acket (?:type )?(\d+)(?: or (\d+))?", rest)
            if rest.startswith("Optional packet"):
                items.append("OPT")
            elif pk:
                items.append(("P",) + tuple(int(x) for x in pk.groups() if x))
            else:
                items.append(rest.split()[0])
        res[nid] = items
    return res


def cross_check(cat, variables):
    t7 = open(MD7, encoding="utf-8").read()
    t8 = open(MD8, encoding="utf-8").read()
    stats = {"packets": 0, "vars": 0, "messages": 0}

    # packets
    mdp = md_packets(t7)
    current = [p for p in cat.get("packets", []) if "versions" not in p]
    for p in current:
        key = (p["direction"], p["nid"])
        w = f"packet {key[0]}:{key[1]}"
        mine = flatten(p["fields"], variables)
        theirs = mdp.get(key)
        if theirs is None:
            R.err(w, "no table in the markdown")
            continue
        if key in MD_PACKET_PATCHES:
            at, row = MD_PACKET_PATCHES[key]
            theirs = theirs[:at] + [row] + theirs[at:]
            R.known.append(KNOWN_MD_DEFECTS[("packet", f"{key[0]}:{key[1]}")])
        names_m = [n for n, _ in mine]
        names_t = [n for n, _ in theirs]
        if names_m != names_t:
            R.err(w, f"variables differ from the markdown:\n    catalogue {names_m}\n    markdown  {names_t}")
            continue
        for (n, b), (_, l) in zip(mine, theirs):
            if n != "RAW" and b != l:
                R.err(w, f"{n}: bits {b} in the catalogue, {l} in the markdown")
        stats["packets"] += 1
    for key in mdp:
        if key not in {(p["direction"], p["nid"]) for p in current}:
            R.err(f"packet {key[0]}:{key[1]}", "in the markdown, not in the catalogue")
    lists = md_packet_lists(t7)
    have = {(p["direction"], p["nid"]) for p in current}
    for key in sorted(lists - have):
        R.err(f"packet {key[0]}:{key[1]}", "listed in 7.4.1, not in the catalogue")
    for key in sorted(have - lists):
        R.err(f"packet {key[0]}:{key[1]}", "not listed in 7.4.1")

    # variables
    mdv, empty = md_variables(t7)
    for name, (clause, length) in mdv.items():
        w = f"variable {name}"
        if name in COMBINED:
            if name in variables:
                R.err(w, "10 + 14 variable has an entry")
            if length != "10+14":
                R.err(w, f"markdown length {length}, expected 10 + 14")
            stats["vars"] += 1
            continue
        v = variables.get(name)
        if v is None:
            R.err(w, f"heading {clause} in the markdown, not in the catalogue")
            continue
        if v["clause"] != clause:
            R.err(w, f"clause {v['clause']} in the catalogue, {clause} in the markdown")
        if length is None or str(v["bits"]) != length:
            key = ("variable-length", name)
            if key in KNOWN_MD_DEFECTS:
                R.known.append(KNOWN_MD_DEFECTS[key])
            else:
                R.err(w, f"bits {v['bits']} in the catalogue, {length} in the markdown")
        stats["vars"] += 1
    for name in variables:
        if name not in mdv and "versions" not in variables[name]:
            key = ("variable-heading", name)
            if key in KNOWN_MD_DEFECTS:
                R.known.append(KNOWN_MD_DEFECTS[key])
            else:
                R.err(f"variable {name}", "no heading in the markdown")
    if empty and not any(k[0] == "variable-heading" for k in KNOWN_MD_DEFECTS):
        R.err("markdown", f"headings without a name: {empty}")

    # messages
    mdm = md_messages(t8)
    for m in [m for m in cat.get("messages", []) if "versions" not in m]:
        w = f"message {m['nid']}"
        theirs = mdm.get(m["nid"])
        if theirs is None:
            R.err(w, "no table in the markdown")
            continue
        if compare_message(m, theirs, w):
            stats["messages"] += 1
    ids = set(mdm)
    for nid in sorted(ids - {m["nid"] for m in cat.get("messages", [])}):
        R.err(f"message {nid}", "in the markdown, not in the catalogue")
    return stats


def compare_message(m, theirs, w):
    """The fields and packets of a catalogue message against the items of
    its table (md_messages); True when they agree."""
    if True:
        mine = []
        vars_ = [f["var"] for f in m["fields"]]
        # the markdown writes NID_LRBG where the catalogue has NID_C, NID_BG
        i = 0
        while i < len(vars_):
            if m["direction"] == "track_to_train" and vars_[i:i + 2] == ["NID_C", "NID_BG"] and i == 4:
                mine.append("NID_LRBG")
                i += 2
            else:
                mine.append(vars_[i])
                i += 1
        for e in m["packets"]:
            if e.get("optional"):
                if "OPT" not in mine:
                    mine.append("OPT")
            elif "one_of" in e:
                mine.append(("P",) + tuple(e["one_of"]))
            else:
                mine.append(("P", e["nid"]))
        # optional packets of 8.4.4.4 are not all announced in the tables
        theirs_c = list(theirs)
        if "OPT" in mine and "OPT" not in theirs_c:
            R.err(w, "optional packets not announced in the message table")
        if "OPT" in theirs_c and "OPT" not in mine:
            R.err(w, "message table announces optional packets, the catalogue has none")
        mine = [x for x in mine if x != "OPT"]
        theirs_c = [x for x in theirs_c if x != "OPT"]
        if mine != theirs_c:
            R.err(w, f"fields differ from the markdown:\n    catalogue {mine}\n    markdown  {theirs_c}")
            return False
        return True


# --------------------------------------------------------------------------
# 3. Chapter 6: the layouts of the versions before 3.0
# --------------------------------------------------------------------------
MD6 = os.path.join(SECTIONS, "06_management_of_older_system_versions.md")
CLAUSE6_RE = re.compile(r"^(?:#+ )?(6\.5\.[12]\.[\d.]*\d)\.? +(.*)$")

# The tables of chapter 6 the comparison does not take, with the reason
# (a defect of the markdown or of the table, with the PDF page)
KNOWN6 = {}

# The variable tables of chapter 6 whose codes the catalogue judges by
# 4.0.0 on purpose, by clause, with the reason.
KNOWN_TABLES6 = {
    "6.5.1.5.27.1": "train to track (packet 4), the encoder's rule (B4604 (2))",
    "6.5.1.5.27.2": "train to track (packet 11), the encoder's rule (B4604 (2))",
    "6.5.1.5.27.3": "train to track (packets 0, 1), the encoder's rule (B4604 (2))",
    "6.5.1.5.34.4": "train to track (message 147), the encoder's rule (B4604 (2))",
    "6.5.1.5.35.2": "train to track (packets 0, 1), the encoder's rule (B4604 (2))",
    "6.5.2.3.5.1": "train to track, and for an on-board of 2.0 or 2.1 only, not this one",
    "6.5.2.3.6.1": "train to track (packets 0, 1), the encoder's rule (B4604 (2))",
    "6.5.2.3.6.2": "an RBC of 2.2 only (6.5.2.3.6), a telegram of 2.2 keeps 7.5.1.73:"
                   " the sender's kind is not in the version (B5083)",
}


def md6_sections(text):
    """clause -> (heading text, the lines up to the next clause) of 6.5."""
    res = {}
    cur = None
    for ln in text.split("\n"):
        m = CLAUSE6_RE.match(ln)
        if m:
            cur = m.group(1)
            res[cur] = (m.group(2), [])
            continue
        if cur:
            res[cur][1].append(ln)
    return res


CODE_RE = re.compile(r"([01]+|\d+)\s*(?:[-\u2013]\s*([01]+|\d+))?")


def md6_codes(lines, bits):
    """The codes a variable table of chapter 6 lists under its
    Special/Reserved Values, in binary where every code has the width,
    else in decimal: [(lo, hi, spare)]; BCD digits and the like are not
    read."""
    rows, on = [], False
    for ln in lines:
        if "Special/Reserved" in ln:
            on = True
        cells = [c for c in (md_cells(ln) or [])
                 if c and "Special/Reserved" not in c]
        if not on or not cells:
            continue
        m = CODE_RE.fullmatch(cells[0])
        if m:
            spare = len(cells) > 1 and cells[1].strip().lower() == "spare"
            rows.append((m.group(1), m.group(2) or m.group(1), spare))
    binary = bits > 1 and rows and all(
        len(x) == bits and set(x) <= {"0", "1"}
        for lo, hi, _ in rows for x in (lo, hi))
    base = 2 if binary else 10
    return [(int(lo, base), int(hi, base), sp) for lo, hi, sp in rows]


def valid_value(v, x, bits):
    """x is a value of the variable entry v (min .. max or special, not
    spare), of this width."""
    mn, mx = v.get("min", 0), v.get("max", (1 << bits) - 1)
    special = {int(k) for k in v.get("special", {})}
    return (mn <= x <= mx or x in special) and not is_spare(v, x)


def md6_tables(sections):
    """The replacement tables of chapter 6 by clause: packets
    (direction, nid, rows), packet lists (direction, nids) and variables
    (name, bits)."""
    packets, lists, variables = {}, {}, {}
    codes = md6_tables.codes = {}
    for clause, (head, lines) in sections.items():
        text = head + "\n" + "\n".join(lines)
        m = re.search(r"[Tt]able 7\.4\.1\.([12]) shall be replaced", head)
        if m:
            d = "track_to_train" if m.group(1) == "1" else "train_to_track"
            nids = []
            for ln in lines:
                cells = [c for c in (md_cells(ln) or []) if c]
                if cells and re.fullmatch(r"\d+", cells[0]):
                    nids.append(int(cells[0]))
            lists[clause] = (d, nids)
            continue
        m = re.search(r"7\.5\.1\.[\d.]+ \(([A-Z][A-Z0-9_]+)\)", head)
        if m:
            b = re.search(r"\|\s*(?:\*\*_Length of variable_\*\*<br>)?(\d+) bits?\b", text)
            variables[clause] = (m.group(1), int(b.group(1)) if b else None)
            if b:
                codes[clause] = md6_codes(lines, int(b.group(1)))
            continue
        if not re.search(r"Packet Number \d+", head) or "shall not apply" in head:
            continue
        if not any(md_cells(ln) for ln in lines):
            continue
        before = text.split("\n|", 1)[0]
        nid = int(re.findall(r"Packet Number (\d+)", before)[-1])
        d = "train_to_track" if re.search(r"7\.4\.3", head) else "track_to_train"
        rows = md_packets("### 7.4.%s.0 Packet Number %d: x\n" % (
            "2" if d == "track_to_train" else "3", nid) + "\n".join(lines))
        packets[clause] = (d, nid, list(rows.values())[0])
    return packets, lists, variables


def flatten_in(fields, variables, versions):
    out = []
    for f in fields:
        if "var" in f:
            out.append((f["var"], bits_in(variables, f["var"], versions)))
        elif "raw" in f:
            out.append(("RAW", None))
        else:
            out += flatten_in(f.get("fields", []), variables, versions)
    return out


def same_rows(mine, theirs):
    return [n for n, _ in mine] == [n for n, _ in theirs] and all(
        n == "RAW" or b == l for (n, b), (_, l) in zip(mine, theirs))


def cross_check6(cat, variables):
    """The layouts of older versions against the tables of chapter 6;
    every packet table of chapter 6 is a layout of the catalogue or
    equals the layout of 4.0.0; the packet lists; the widths."""
    sections = md6_sections(open(MD6, encoding="utf-8").read())
    packets6, lists6, vars6 = md6_tables(sections)
    stats = {"layouts": 0, "same": 0, "lists": 0, "vars": 0, "values": 0}
    entries = cat.get("packets", [])
    current = {(p["direction"], p["nid"]): p for p in entries if "versions" not in p}
    by_clause7 = {p["clause"]: p for p in current.values()}
    taken = set()
    for p in entries:
        vs = check_versions(p, "")
        if not vs:
            continue
        key = (p["direction"], p["nid"])
        w = f"packet {key[0]}:{key[1]} of {', '.join(vs)}"
        table = p.get("table", p["clause"])
        if p["clause"] not in sections:
            R.err(w, f"clause {p['clause']} not in chapter 6")
        mine = flatten_in(p["fields"], variables, vs)
        if table.startswith("7."):
            ref = by_clause7.get(table)
            if ref is None:
                R.err(w, f"table {table}: no packet of 4.0.0 with that clause")
                continue
            theirs = flatten_in(ref["fields"], variables, None)
            src = f"the table of {table}"
        else:
            if table not in packets6:
                R.err(w, f"no packet table under {table} in chapter 6")
                continue
            d, nid, theirs = packets6[table]
            taken.add(table)
            if (d, nid) != key:
                R.err(w, f"the table of {table} is packet {d}:{nid}")
            src = f"chapter 6 {table}"
        if [n for n, _ in mine] != [n for n, _ in theirs]:
            R.err(w, f"variables differ from {src}:\n    catalogue {[n for n, _ in mine]}\n"
                  f"    markdown  {[n for n, _ in theirs]}")
            continue
        for (n, b), (_, l) in zip(mine, theirs):
            if n != "RAW" and b != l:
                R.err(w, f"{n}: bits {b} in the catalogue, {l} in {src}")
        stats["layouts"] += 1
    for clause, (d, nid, rows) in sorted(packets6.items()):
        if clause in taken:
            continue
        if clause in KNOWN6:
            R.known.append(KNOWN6[clause])
            continue
        ref = current.get((d, nid))
        w = f"chapter 6 {clause} packet {d}:{nid}"
        if ref is None:
            R.err(w, "a table of chapter 6 without a layout in the catalogue")
            continue
        if not same_rows(flatten_in(ref["fields"], variables, None), rows):
            R.err(w, "differs from the packet of 4.0.0 and is no layout of the catalogue:\n"
                  f"    4.0.0     {flatten_in(ref['fields'], variables, None)}\n"
                  f"    markdown  {rows}")
            continue
        stats["same"] += 1
    mine_lists = {}
    for pl in cat.get("packet_lists", []):
        mine_lists[pl.get("clause")] = pl
    for clause, (d, nids) in sorted(lists6.items()):
        pl = mine_lists.pop(clause, None)
        w = f"chapter 6 {clause} packet list"
        if pl is None:
            R.err(w, "not in the catalogue's packet_lists")
            continue
        if pl.get("direction") != d or sorted(pl.get("nids", [])) != sorted(nids):
            R.err(w, f"differs: catalogue {pl.get('direction')} {sorted(pl.get('nids', []))},"
                  f" markdown {d} {sorted(nids)}")
            continue
        stats["lists"] += 1
    for clause in mine_lists:
        R.err(f"packet list {clause}", "no packet list table under this clause in chapter 6")
    stats["messages"] = 0
    for m in cat.get("messages", []):
        vs = check_versions(m, "")
        if not vs:
            continue
        w = f"message {m['nid']} of {', '.join(vs)}"
        if m["clause"] not in sections:
            R.err(w, f"clause {m['clause']} not in chapter 6")
            continue
        head, lines = sections[m["clause"]]
        body = "\n".join(lines)
        items = md_messages("## **8.6.0 Message %d: x**\n%s" % (m["nid"], body)).get(m["nid"])
        if items is None:
            # a numbered list instead of the picture text (6.5.1.6.8)
            items = [n for _, n in re.findall(r"(\d+) ([A-Z][A-Z0-9_]+)", body)]
        if compare_message(m, items, w):
            stats["messages"] += 1
    for a in cat.get("message_absent", []):
        c = a.get("clause")
        if c not in sections or "shall not apply" not in sections[c][0] and "shall apply" not in sections[c][0]:
            R.err(f"message_absent {c}", "not a clause of chapter 6 that deletes or applies a deletion")
    layouts = {}
    for n, v in variables.items():
        if "versions" in v:
            layouts[v.get("clause")] = (n, v.get("bits"))
        for lay in v.get("layouts", []):
            layouts[lay.get("clause")] = (n, lay.get("bits"))
        for tab in v.get("tables", []):
            layouts[tab.get("clause")] = (n, v.get("bits"))
    tables_known = set()
    for clause, (name, b) in sorted(vars6.items()):
        v = variables.get(name)
        codes = md6_tables.codes.get(clause)
        if v is None or not codes:
            continue
        judge, width = v, v.get("bits")
        for e in [v] + v.get("layouts", []) + v.get("tables", []):
            if e.get("clause") == clause:
                judge, width = e, e.get("bits", v.get("bits"))
        if width != b:
            continue
        differ = sorted(set(x for lo, hi, sp in codes for x in range(lo, hi + 1)
                            if valid_value(judge, x, b) == sp))
        if differ and clause in KNOWN_TABLES6:
            tables_known.add(clause)
            R.tables.append(f"{clause} {name}: {KNOWN_TABLES6[clause]}")
        elif differ:
            R.err(f"chapter 6 {clause} {name}", "the codes " + ", ".join(map(str, differ))
                  + " are judged otherwise by the catalogue (a table of the version missing?)")
        else:
            stats["values"] += 1
    for clause in sorted(set(KNOWN_TABLES6) - tables_known):
        R.err(f"KNOWN_TABLES6 {clause}", "listed but the catalogue agrees (stale entry)")
    for clause, (name, b) in sorted(vars6.items()):
        w = f"chapter 6 {clause} {name}"
        mine = layouts.get(clause)
        if mine is None:
            v = variables.get(name)
            if v is None or "versions" in v:
                R.err(w, "a variable of older versions without an entry under this clause")
            elif b != v.get("bits") and not any(
                    lay.get("bits") == b for lay in v.get("layouts", [])):
                R.err(w, f"{b} bits, {v.get('bits')} in 4.0.0 and no layout of that width")
            else:
                stats["vars"] += 1
            continue
        if mine != (name, b):
            R.err(w, f"the catalogue's entry of this clause is {mine}, the markdown {(name, b)}")
            continue
        stats["vars"] += 1
    return stats


def main():
    path = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "etcs_language.toml")
    with open(path, "rb") as f:
        cat = tomllib.load(f)
    for k in cat:
        if k not in ("variables", "packets", "messages", "packet_lists", "message_absent"):
            R.err("catalogue", f"unknown top-level key {k!r}")
    variables = cat.get("variables", {})
    check_variables(variables)
    used = set()
    keys = check_packets(cat.get("packets", []), variables, used)
    check_messages(cat.get("messages", []), variables, keys, used)
    stats = cross_check(cat, variables)
    stats6 = cross_check6(cat, variables)
    unused = sorted(set(variables) - used)

    t2t = sum(1 for p in cat.get("packets", []) if p.get("direction") == "track_to_train")
    t2g = sum(1 for p in cat.get("packets", []) if p.get("direction") == "train_to_track")
    print(f"catalogue: {len(variables)} variables, {t2t} track-to-train and {t2g} "
          f"train-to-track packets, {len(cat.get('messages', []))} messages")
    print(f"markdown: {stats['packets']} packets, {stats['vars']} variables and "
          f"{stats['messages']} messages match")
    print(f"chapter 6: {stats6['layouts']} layouts of older versions match, {stats6['same']} "
          f"tables equal the packet of 4.0.0, {stats6['lists']} packet lists and "
          f"{stats6['vars']} variable tables match ({stats6['values']} by their codes), "
          f"{stats6['messages']} message layouts match")
    if unused:
        print(f"variables used by no packet or message ({len(unused)}; the balise and "
              f"loop telegram headers of 8.4.2 and 8.4.3 use them): {', '.join(unused)}")
    used_known = set(R.known)
    for k, text in KNOWN_MD_DEFECTS.items():
        if text not in used_known:
            R.err("KNOWN_MD_DEFECTS", f"{k} listed but not found in the markdown (stale entry)")
    if R.tables:
        print(f"variable tables of chapter 6 judged by 4.0.0 ({len(R.tables)}):")
        for k in R.tables:
            print(f"  - {k}")
    if R.known:
        print(f"known markdown defects ({len(R.known)}):")
        for k in sorted(set(R.known)):
            print(f"  - {k}")
    for e in R.errors:
        print(e)
    print("PASS" if not R.errors else f"FAIL: {len(R.errors)} error(s)")
    return 0 if not R.errors else 1


if __name__ == "__main__":
    sys.exit(main())
