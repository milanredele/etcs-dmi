#!/usr/bin/env python3
"""Generate the Ada codec of the ERTMS/ETCS language from its description.

Reads evc/language/etcs_language.toml (format: evc/language/SCHEMA.md)
and writes:

  evc/language/etcs_variables.ads        the variables of 7.5 (Pure, SPARK)
  evc/language/etcs_catalogue.ads/.adb   NID_PACKET -> kind, direction,
                                         clause, senders; decode check
                                         and skip by L_PACKET
  evc/language/etcs_track_packets.ads    parent of the track to train
                                         packets (7.4.2)
  evc/language/etcs_track_packets-p<N>.ads/.adb   one per packet:
                                         record, Decode, Encode (SPARK)
  evc/language/etcs_train_packets*.ad?   the same, train to track (7.4.3)
  test/src/etcs_language_random.ads/.adb random valid packets and round
                                         trips for evc_test (host only)

Usage:
  python3 evc/language/gen_language.py            regenerate
  python3 evc/language/gen_language.py --check    fail if the checked in
                                                  files differ
  python3 evc/language/gen_language.py --stats    sizes, for the memory

Python 3.11 or later (tomllib), standard library only. The output is
deterministic: the same TOML gives the same bytes.
"""

import argparse
import difflib
import os
import re
import sys
import tempfile
import tomllib

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))
TOML_PATH = os.path.join(HERE, "etcs_language.toml")
LANG_DIR = HERE
TEST_DIR = os.path.join(REPO, "test", "src")

GENERATOR = "evc/language/gen_language.py"
SOURCE = "evc/language/etcs_language.toml"

MAX_LINE = 79

DIRECTIONS = {
    "track_to_train": ("Track_To_Train", "ETCS_Track_Packets", "Track",
                       "track to train", "7.4.2"),
    "train_to_track": ("Train_To_Track", "ETCS_Train_Packets", "Train",
                       "train to track", "7.4.3"),
}
DIRECTION_ORDER = ["track_to_train", "train_to_track"]

# The system versions before 3.0 that chapter 6 gives a layout of their
# own (SCHEMA.md "Older system versions"), with their M_VERSION codes
# (7.5.1.79: X in the upper three bits, Y in the lower four)
OLD_VERSIONS = ["1.0", "1.1", "2.0", "2.1", "2.2", "2.3"]
# The senders of a table of chapter 6 ("senders" of a variable's table,
# the words of a packet's sent_by) and their ETCS_Variables.Sender_Kind_T
SENDER_KIND = {"balise": "From_Balise", "loop": "From_Euroloop",
               "rbc": "From_RBC", "riu": "From_RIU"}
VERSION_CODE = {"1.0": 16, "1.1": 17, "2.0": 32, "2.1": 33, "2.2": 34,
                "2.3": 35}


def version_set(value, where):
    """The `versions` of an entry: a non-empty list of OLD_VERSIONS,
    returned in their order."""
    if not isinstance(value, list) or not value:
        fail("%s: versions is not a non-empty list" % where)
    for v in value:
        if v not in OLD_VERSIONS:
            fail("%s: version %r is not one of %s"
                 % (where, v, ", ".join(OLD_VERSIONS)))
    if len(set(value)) != len(value):
        fail("%s: a version listed twice" % where)
    return [v for v in OLD_VERSIONS if v in value]


def version_suffix(versions):
    """The name of a layout of older versions: V and its lowest version
    (P80_V1_0 is packet 80 of 1.0 and 1.1)."""
    return "V" + versions[0].replace(".", "_")


def layout_variables(variables, versions, where):
    """The variables an entry of these versions reads, by their SRS
    name: of 4.0.0 (versions None) the variables without `versions`;
    of older versions a variable's layout whose versions hold all of
    the entry's (a layout holding only some of them is an error), else
    the variable itself, which exists in these versions."""
    view = {}
    for name, v in variables.items():
        if v.layout_of:
            continue
        if v.versions and (versions is None
                           or not set(versions) <= set(v.versions)):
            continue
        chosen = v
        for lv in v.layouts:
            common = set(lv.versions) & set(versions or [])
            if common and common != set(versions):
                # an error when the entry reads the variable (resolve)
                chosen = ("%s: versions %s, the layout %s of %s only %s"
                          % (where, ", ".join(versions), lv.name, name,
                             ", ".join(sorted(common))))
                break
            if common:
                chosen = lv
        view[name] = chosen
    return view

SENDERS = {"balise": "Balise", "loop": "Euroloop", "rbc": "RBC",
           "riu": "RIU"}
SENDER_ORDER = ["balise", "loop", "rbc", "riu"]

ADA_RESERVED = set("""abort abs abstract accept access aliased all and array
at begin body case constant declare delay delta digits do else elsif end
entry exception exit for function generic goto if in interface is limited
loop mod new not null of or others out overriding package pragma private
procedure protected raise range record rem renames requeue return reverse
select separate some subtype synchronized tagged task terminate then type
until use when while with xor""".split())


class GenError(Exception):
    pass


def fail(msg):
    raise GenError(msg)


# ---------------------------------------------------------------------
#  Header and line helpers
# ---------------------------------------------------------------------

def header(what):
    """The first lines of every generated Ada file."""
    lines = ["--  ETCS on-board (EVC)"] + wrap_comment(what, 0) + [
        "--",
        "--  GENERATED by " + GENERATOR + " from",
        "--  " + SOURCE + ". Do not edit: change the TOML and run",
        "--  python3 " + GENERATOR + " (--check verifies).",
    ]
    return lines


def wrap_comment(text, indent, first_prefix="--  "):
    """A comment of several lines, words kept whole."""
    pad = " " * indent
    width = MAX_LINE - indent - len(first_prefix)
    words = text.split()
    lines = []
    cur = ""
    for w in words:
        if cur and len(cur) + 1 + len(w) > width:
            lines.append(pad + first_prefix + cur)
            cur = w
        else:
            cur = (cur + " " + w) if cur else w
    if cur:
        lines.append(pad + first_prefix + cur)
    return lines


def ada_string(text):
    return '"' + text.replace('"', '""') + '"'


def identifier(text):
    """Words of text as an Ada identifier (Capitalised_Words)."""
    words = re.findall(r"[A-Za-z0-9]+", text)
    out = []
    for w in words:
        if w.isupper() and len(w) > 1:
            out.append(w)
        else:
            out.append(w[0].upper() + w[1:].lower())
    return "_".join(out)


def check_line_lengths(name, text):
    for n, line in enumerate(text.split("\n"), 1):
        if len(line) > MAX_LINE:
            fail("%s:%d: generated line longer than %d characters:\n%s"
                 % (name, n, MAX_LINE, line))


# ---------------------------------------------------------------------
#  Variables
# ---------------------------------------------------------------------

class Variable:
    def __init__(self, name, spec):
        if not re.fullmatch(r"[A-Z][A-Z0-9_]*", name) or "__" in name:
            fail("variable %s: not an SRS variable name" % name)
        self.name = name
        try:
            self.bits = int(spec["bits"])
            self.clause = str(spec["clause"])
        except KeyError as e:
            fail("variable %s: missing %s" % (name, e))
        if not 1 <= self.bits <= 64:
            fail("variable %s: bits %d not in 1 .. 64" % (name, self.bits))
        self.signed = bool(spec.get("signed", False)) \
            or int(spec.get("min", 0)) < 0
        if self.signed:
            lo, hi = -(1 << (self.bits - 1)), (1 << (self.bits - 1)) - 1
        else:
            lo, hi = 0, (1 << self.bits) - 1
        self.type_lo, self.type_hi = lo, hi
        self.min = int(spec.get("min", 0 if not self.signed else lo))
        self.max = int(spec.get("max", hi))
        if not lo <= self.min <= self.max <= hi:
            fail("variable %s: min %d / max %d outside the %d bits"
                 % (name, self.min, self.max, self.bits))
        self.special = []
        for key, text in spec.get("special", {}).items():
            try:
                value = int(key)
            except ValueError:
                fail("variable %s: special value %r is not a number"
                     % (name, key))
            if not lo <= value <= hi:
                fail("variable %s: special value %d outside the %d bits"
                     % (name, value, self.bits))
            self.special.append((value, str(text)))
        self.special.sort()
        specials = set(v for v, _ in self.special)
        # spare values between or among the meaningful ones (SCHEMA.md):
        # single values and inclusive ranges "a..b"
        self.spare = []
        spare = spec.get("spare", [])
        if not isinstance(spare, list) or not spare and "spare" in spec:
            fail("variable %s: spare is not a list of values" % name)
        for item in spare:
            if isinstance(item, int) and not isinstance(item, bool):
                a = b = item
            else:
                m = re.fullmatch(r"\s*(-?\d+)\s*\.\.\s*(-?\d+)\s*",
                                 str(item))
                if not m:
                    fail("variable %s: spare %r is neither a value nor a"
                         " range \"a..b\"" % (name, item))
                a, b = int(m.group(1)), int(m.group(2))
            if not lo <= a <= b <= hi:
                fail("variable %s: spare %r outside the %d bits or empty"
                     % (name, item, self.bits))
            if any(a <= x <= b for x in specials):
                fail("variable %s: spare %r holds a special value"
                     % (name, item))
            if b < self.min or a > self.max:
                fail("variable %s: spare %r outside min .. max is spare"
                     " already" % (name, item))
            for c, d in self.spare:
                if a <= d and c <= b:
                    fail("variable %s: spare %r overlaps another"
                         % (name, item))
            self.spare.append((a, b))
        self.spare.sort()
        # binary coded decimal (SCHEMA.md): a digit 0 .. 9 or F per
        # nibble, F only after the last digit
        self.bcd = spec.get("bcd", False)
        if not isinstance(self.bcd, bool):
            fail("variable %s: bcd is not a Boolean" % name)
        if self.bcd and (self.signed or self.bits % 4 != 0):
            fail("variable %s: bcd needs an unsigned whole number of"
                 " digits" % name)
        # a bcd table of an older version whose digits F may stand
        # anywhere (6.6.3.2.3 [10]): left_adjusted = false
        self.left_adjusted = spec.get("left_adjusted", True)
        if not isinstance(self.left_adjusted, bool):
            fail("variable %s: left_adjusted is not a Boolean" % name)
        if not self.left_adjusted and not self.bcd:
            fail("variable %s: left_adjusted needs bcd" % name)
        self.digits = self.bits // 4
        self.interesting = set()
        self.scale = spec.get("scale")
        self.resolution = spec.get("resolution")
        known = {"bits", "clause", "min", "max", "special", "scale",
                 "resolution", "signed", "spare", "bcd", "left_adjusted"}
        for key in spec:
            if key not in known:
                fail("variable %s: unknown key %s" % (name, key))
        if self.bcd and self.lowest_valid() is None:
            fail("variable %s: no valid value" % name)

    @property
    def type_name(self):
        return self.name + "_T"

    def bcd_valid(self, x):
        """x is a number of digits 0 .. 9, left adjusted, F after it
        (F anywhere when not left_adjusted)."""
        filler = False
        for i in range(self.digits - 1, -1, -1):
            d = (x >> (4 * i)) & 15
            if d == 15:
                filler = self.left_adjusted
            elif d > 9 or filler:
                return False
        return True

    def is_valid(self, x):
        """The code x is a value of 7.5, not a spare one."""
        if not self.type_lo <= x <= self.type_hi:
            return False
        if any(a <= x <= b for a, b in self.spare):
            return False
        if self.bcd and not self.bcd_valid(x):
            return False
        return self.min <= x <= self.max \
            or any(s == x for s, _ in self.special)

    def lowest_valid(self):
        """The smallest valid code within min .. max, None if none."""
        x = self.min
        while x <= self.max:
            for a, b in self.spare:
                if a <= x <= b:
                    x = b + 1
                    break
            else:
                if not self.bcd or self.bcd_valid(x):
                    return x
                x += 1
        return None

    def highest_valid(self):
        """The largest valid code within min .. max, None if none."""
        if self.bcd:
            # nines then F, the fewest nines first: F...F, 9F...F, ...
            for k in range(self.digits + 1):
                x = int("9" * k + "F" * (self.digits - k), 16)
                if x <= self.max and self.is_valid(x):
                    return x
            return None
        x = self.max
        while x >= self.min:
            for a, b in self.spare:
                if a <= x <= b:
                    x = a - 1
                    break
            else:
                return x
        return None

    def full_range_valid(self):
        """Every code of the type is valid."""
        if self.spare or self.bcd:
            return False
        if self.min == self.type_lo and self.max == self.type_hi:
            return True
        covered = set(v for v, _ in self.special)
        if self.max - self.min > 1 << 16:
            return False
        allv = set(range(self.min, self.max + 1)) | covered
        return len(allv) == self.type_hi - self.type_lo + 1

    def size_bytes(self):
        if self.bits <= 8:
            return 1
        if self.bits <= 16:
            return 2
        if self.bits <= 32 and not (self.bits == 32 and not self.signed):
            return 4
        return 8


# ---------------------------------------------------------------------
#  Packets: the field tree, with names resolved
# ---------------------------------------------------------------------

class Level:
    """A record level: the packet, or the item of a loop."""

    def __init__(self, parent, access, depth):
        self.parent = parent
        self.access = access      # Ada prefix of its components: P or En
        self.depth = depth        # 0 for the packet
        self.names = set()
        self.reads = []           # (variable name, component, node) read
        self.components = []      # (component, type, default, comment)

    def unique(self, name):
        base = name
        n = 2
        while name in self.names or name.lower() in ADA_RESERVED:
            name = "%s_%d" % (base, n)
            n += 1
        self.names.add(name)
        return name


class VarNode:
    kind = "var"

    def __init__(self, var, comp, level):
        self.var = var
        self.comp = comp
        self.level = level
        self.count_of = None      # the LoopNode it counts
        self.raw_length_of = None  # the RawNode whose length it is


class IfNode:
    kind = "if"

    def __init__(self, text, level):
        self.text = text
        self.level = level
        self.children = []
        self.flag = None
        self.cond = None          # Ada expression, given the accesses
        self.cond_id = None


class LoopNode:
    kind = "loop"

    def __init__(self, count, level):
        self.count = count        # the VarNode of the count
        self.level = level
        self.children = []
        self.item = None          # Level of the item (None: single)
        self.list = None          # component name of the array
        self.item_type = None
        self.array_type = None
        self.single = False
        self.max = 0
        self.loop_id = None

    @property
    def depth(self):
        return self.level.depth + 1


class RawNode:
    kind = "raw"

    def __init__(self, level):
        self.level = level
        self.rest = False         # the rest of the packet (L_PACKET)
        self.length = None        # VarNode giving the length otherwise
        self.bits_comp = None
        self.data_comp = None
        self.max_bits = 0
        self.bits_type = None


def access(level, comp):
    return "%s.%s" % (level.access, comp)


def render_cond(ast, acc):
    """The Ada expression of a condition, components through acc."""
    ors = []
    for ands in ast:
        parts = []
        for lvl, node, op, vals in ands:
            ref = acc(lvl, node.comp)
            if op == "in":
                parts.append("%s in %s" % (ref, " | ".join(vals)))
            else:
                parts.append("%s %s %s" % (ref, op, vals[0]))
        ors.append(parts[0] if len(parts) == 1 else
                   "(" + " and then ".join(parts) + ")")
    return ors[0] if len(ors) == 1 else " or else ".join(ors)


def cond_refs(ast):
    return [(lvl, node) for ands in ast for lvl, node, _, _ in ands]


class Packet:
    def __init__(self, spec, variables, index):
        self.index = index
        try:
            self.nid = int(spec["nid"])
            self.name = str(spec["name"])
            self.clause = str(spec["clause"])
            self.direction = str(spec["direction"])
            fields = spec["fields"]
        except KeyError as e:
            fail("packet #%d: missing %s" % (index, e))
        if self.direction not in DIRECTIONS:
            fail("packet %d: direction %s" % (self.nid, self.direction))
        if not 0 <= self.nid <= 255:
            fail("packet %d: NID_PACKET not in 0 .. 255" % self.nid)
        self.sent_by = [str(s).lower() for s in spec.get("sent_by", [])]
        for s in self.sent_by:
            if s not in SENDERS:
                fail("packet %d: sent_by %s" % (self.nid, s))
        for key in spec:
            if key not in ("nid", "name", "clause", "direction", "sent_by",
                           "fields", "versions", "table"):
                fail("packet %d: unknown key %s" % (self.nid, key))
        # a layout of older system versions (SCHEMA.md): its versions,
        # the clause of chapter 6 and the table its fields follow
        self.versions = None
        if "versions" in spec:
            self.versions = version_set(spec["versions"],
                                        "packet %d" % self.nid)
        elif "table" in spec:
            fail("packet %d: table without versions" % self.nid)
        self.table = str(spec.get("table", self.clause))
        self.variables = layout_variables(variables, self.versions,
                                          "packet %d" % self.nid)
        self.dir_ada, self.parent_pkg, self.kind_prefix, self.dir_text, \
            _ = DIRECTIONS[self.direction]
        name = "P%d" % self.nid
        if self.versions:
            name += "_" + version_suffix(self.versions)
        self.package = "%s.%s" % (self.parent_pkg, name)
        self.kind = "%s_%s" % (self.kind_prefix, name)
        self.file_base = "%s-%s" % (self.parent_pkg.lower(), name.lower())
        self.type_names = set(["Packet_T"])
        self.item_types = []      # (LoopNode) in declaration order
        self.raw_types = []
        self.conditions = []      # IfNodes
        self.loops = []           # LoopNodes
        self.top = Level(None, "P", 0)
        self.nodes = self.resolve(fields, self.top)
        self.check_header()

    # -- names -------------------------------------------------------

    def type_name(self, base):
        name = base
        n = 2
        while name in self.type_names:
            name = "%s_%d" % (base, n)
            n += 1
        self.type_names.add(name)
        return name

    def lookup(self, name, level):
        """The component read last under this name at this level or an
        enclosing one: (VarNode, Level)."""
        lvl = level
        while lvl is not None:
            for var, comp, node in reversed(lvl.reads):
                if comp == name or var == name:
                    return node, lvl
            lvl = lvl.parent
        fail("packet %d: %s is not read before it is used"
             % (self.nid, name))

    @staticmethod
    def first_name(fields):
        for f in fields:
            if "var" in f:
                return f.get("as", f["var"])
            if "if" in f:
                n = Packet.first_name(f.get("fields", []))
                if n:
                    return n
            if "loop" in f:
                n = Packet.first_name(f.get("fields", []))
                if n:
                    return n + "_List"
            if "raw" in f:
                return "Raw"
        return None

    # -- conditions --------------------------------------------------

    def condition(self, text, level):
        """COND of SCHEMA.md, and/or of them: a list (or) of lists (and)
        of atoms (Level, VarNode, Ada operator or "in", values)."""
        def atom(a):
            a = a.strip()
            m = re.fullmatch(r"([A-Z][A-Z0-9_]*)\s+in\s+\[([^\]]*)\]", a)
            if m:
                node, lvl = self.lookup(m.group(1), level)
                vals = [self.value(node, v, "==")
                        for v in m.group(2).split(",")]
                return (lvl, node, "in", vals)
            m = re.fullmatch(r"([A-Z][A-Z0-9_]*)\s*(==|!=|<=|>=|<|>)\s*"
                             r"(-?\d+)", a)
            if not m:
                fail("packet %d: condition %r not understood"
                     % (self.nid, text))
            node, lvl = self.lookup(m.group(1), level)
            op = {"==": "=", "!=": "/=", "<": "<", "<=": "<=", ">": ">",
                  ">=": ">="}[m.group(2)]
            return (lvl, node, op, [self.value(node, m.group(3),
                                               m.group(2))])
        return [[atom(a) for a in re.split(r"\s+and\s+", part)]
                for part in re.split(r"\s+or\s+", text.strip())]

    def value(self, node, text, op):
        v = int(text.strip())
        var = node.var
        if not var.type_lo <= v <= var.type_hi:
            fail("packet %d: %s compared with %d, outside its %d bits"
                 % (self.nid, var.name, v, var.bits))
        # values the random test prefers, so that both outcomes occur
        for x in ((v,) if op == "==" else (v - 1, v, v + 1)):
            if var.is_valid(x):
                var.interesting.add(x)
        return str(v)

    # -- the tree ----------------------------------------------------

    def resolve(self, fields, level):
        nodes = []
        for f in fields:
            keys = [k for k in ("var", "if", "loop", "raw") if k in f]
            if len(keys) != 1:
                fail("packet %d: field %r: exactly one of var, if, loop,"
                     " raw" % (self.nid, f))
            k = keys[0]
            if k == "var":
                name = f["var"]
                if name not in self.variables:
                    fail("packet %d: variable %s is not described"
                         % (self.nid, name))
                for key in f:
                    if key not in ("var", "as"):
                        fail("packet %d: %s: unknown key %s"
                             % (self.nid, name, key))
                var = self.variables[name]
                if isinstance(var, str):
                    fail(var)
                comp = level.unique(f.get("as", name))
                node = VarNode(var, comp, level)
                level.reads.append((name, comp, node))
                level.components.append(
                    (comp, var.type_name, "0" if name != "NID_PACKET" or
                     level.parent else "NID", None))
                nodes.append(node)
            elif k == "if":
                node = IfNode(f["if"], level)
                node.cond_ast = self.condition(f["if"], level)
                first = self.first_name(f.get("fields", []))
                if first is None:
                    fail("packet %d: empty if %s" % (self.nid, f["if"]))
                node.flag = level.unique("Has_" + first)
                level.components.append(
                    (node.flag, "Boolean", "False",
                     "present when " + f["if"]))
                # what an if block reads is visible only inside it
                mark = len(level.reads)
                node.children = self.resolve(f["fields"], level)
                del level.reads[mark:]
                node.cond_id = len(self.conditions)
                self.conditions.append(node)
                nodes.append(node)
            elif k == "loop":
                count, clvl = self.lookup(f["loop"], level)
                var = count.var
                if var.signed or var.max < 1:
                    fail("packet %d: loop over %s" % (self.nid, var.name))
                node = LoopNode(count, level)
                node.count_level = clvl
                count.count_of = node
                node.max = var.max
                sub = f.get("fields", [])
                if not sub:
                    fail("packet %d: empty loop" % self.nid)
                first = self.first_name(sub)
                node.list = level.unique(first + "_List")
                base = first
                if len(sub) == 1 and "var" in sub[0]:
                    node.single = True
                    v = sub[0]["var"]
                    if v not in self.variables:
                        fail("packet %d: variable %s is not described"
                             % (self.nid, v))
                    node.elem_var = self.variables[v]
                    node.array_type = self.type_name(base + "_Array")
                    item = Level(level, None, level.depth + 1)
                    item.single_node = node
                    vnode = VarNode(node.elem_var, None, item)
                    node.children = [vnode]
                    level.components.append(
                        (node.list, node.array_type, "(others => 0)",
                         "loop over " + f["loop"]))
                else:
                    item = Level(level, "E%d" % (level.depth + 1),
                                 level.depth + 1)
                    node.item = item
                    node.item_type = self.type_name(base + "_Item")
                    node.array_type = self.type_name(base + "_Array")
                    node.children = self.resolve(sub, item)
                    level.components.append(
                        (node.list, node.array_type, None,
                         "loop over " + f["loop"]))
                    self.item_types.append(node)
                node.loop_id = len(self.loops)
                self.loops.append(node)
                nodes.append(node)
            else:
                node = RawNode(level)
                name = f["raw"]
                if name == "L_PACKET":
                    node.rest = True
                    node.max_bits = self.variables["L_PACKET"].max
                else:
                    lnode, llvl = self.lookup(name, level)
                    node.length = lnode
                    node.length_level = llvl
                    lnode.raw_length_of = node
                    node.max_bits = lnode.var.max
                node.max_bits = min(node.max_bits, 8 * 1024)
                node.bits_comp = level.unique("Raw_Bits")
                node.data_comp = level.unique("Raw")
                node.bits_type = self.type_name("Raw_Bits_T")
                node.data_type = self.type_name("Raw_Data_T")
                node.max_bytes = (node.max_bits + 7) // 8
                self.raw_types.append(node)
                level.components.append(
                    (node.bits_comp, node.bits_type, "0",
                     "bits of " + ("the rest of the packet" if node.rest
                                   else name)))
                level.components.append(
                    (node.data_comp, node.data_type, "(others => 0)",
                     "the bits, from the first byte on"))
                nodes.append(node)
        return nodes

    def check_header(self):
        names = [n.var.name for n in self.nodes if n.kind == "var"]
        if not names or names[0] != "NID_PACKET":
            fail("packet %d: the first field must be NID_PACKET" % self.nid)
        expect = ["NID_PACKET"]
        if self.direction == "track_to_train":
            expect.append("Q_DIR")
        expect.append("L_PACKET")
        head = [n.var.name if n.kind == "var" else None
                for n in self.nodes[:len(expect)]]
        self.has_length = head == expect
        if not self.has_length:
            if any(n.kind == "var" and n.var.name == "L_PACKET"
                   for n in self.nodes):
                fail("packet %d: the header must be %s"
                     % (self.nid, ", ".join(expect)))
            if any(n.kind == "raw" and n.rest for n in self.all_nodes()):
                fail("packet %d: raw L_PACKET without L_PACKET" % self.nid)
        for n in self.all_nodes():
            if n.kind == "raw" and n.rest:
                if n.level is not self.top or self.nodes[-1] is not n:
                    fail("packet %d: raw = L_PACKET must be the last field"
                         % self.nid)

    def all_nodes(self, nodes=None):
        for n in (self.nodes if nodes is None else nodes):
            yield n
            if n.kind in ("if", "loop"):
                yield from self.all_nodes(n.children)

    # -- sizes -------------------------------------------------------

    def record_size(self):
        def level_size(nodes):
            size = 0
            for n in nodes:
                if n.kind == "var":
                    size += n.var.size_bytes()
                elif n.kind == "if":
                    size += 1 + level_size(n.children)
                elif n.kind == "loop":
                    if n.single:
                        size += n.max * n.elem_var.size_bytes()
                    else:
                        size += n.max * level_size(n.children)
                else:
                    size += 4 + n.max_bytes
            return size
        return level_size(self.nodes)



# ---------------------------------------------------------------------
#  Radio messages (8.6, 8.7)
# ---------------------------------------------------------------------

class Message:
    def __init__(self, spec, variables):
        try:
            self.nid = int(spec["nid"])
            self.name = str(spec["name"])
            self.clause = str(spec["clause"])
            self.direction = str(spec["direction"])
            fields = spec["fields"]
            rules = spec.get("packets", [])
        except KeyError as e:
            fail("message: missing %s" % e)
        if self.direction not in DIRECTIONS:
            fail("message %d: direction %s" % (self.nid, self.direction))
        if not 0 <= self.nid <= 255:
            fail("message %d: NID_MESSAGE not in 0 .. 255" % self.nid)
        for key in spec:
            if key not in ("nid", "name", "clause", "direction", "sent_by",
                           "invariant", "fields", "packets", "versions"):
                fail("message %d: unknown key %s" % (self.nid, key))
        # a layout of older system versions (SCHEMA.md)
        self.versions = None
        if "versions" in spec:
            self.versions = version_set(spec["versions"],
                                        "message %d" % self.nid)
        variables = layout_variables(variables, self.versions,
                                     "message %d" % self.nid)
        self.invariant = spec.get("invariant", False)
        if not isinstance(self.invariant, bool):
            fail("message %d: invariant %r" % (self.nid, self.invariant))
        self.sent_by = [str(x).lower() for x in spec.get("sent_by", [])]
        for x in self.sent_by:
            if x not in SENDERS:
                fail("message %d: sent_by %s" % (self.nid, x))
        self.dir_ada = DIRECTIONS[self.direction][0]
        self.kind = "%s_M%d" % (DIRECTIONS[self.direction][2], self.nid)
        if self.versions:
            self.kind += "_" + version_suffix(self.versions)
        self.fields = []
        names = set()
        for f in fields:
            if set(f) - {"var", "as"} or "var" not in f:
                fail("message %d: only var fields are supported, not %r"
                     % (self.nid, f))
            if f["var"] not in variables:
                fail("message %d: variable %s is not described"
                     % (self.nid, f["var"]))
            comp = f.get("as", f["var"])
            if comp in names:
                fail("message %d: %s twice, use as" % (self.nid, comp))
            names.add(comp)
            if isinstance(variables[f["var"]], str):
                fail(variables[f["var"]])
            self.fields.append((variables[f["var"]], comp))
        head = [v.name for v, _ in self.fields[:3]]
        if head != ["NID_MESSAGE", "L_MESSAGE", "T_TRAIN"]:
            fail("message %d: the header is NID_MESSAGE, L_MESSAGE, T_TRAIN"
                 % self.nid)
        self.rules = []
        optional_seen = False
        for r in rules:
            for key in r:
                if key not in ("nid", "one_of", "optional", "repeat", "from"):
                    fail("message %d: packet rule key %s" % (self.nid, key))
            if ("nid" in r) == ("one_of" in r):
                fail("message %d: a packet rule has nid or one_of"
                     % self.nid)
            nids = [int(r["nid"])] if "nid" in r else [int(x) for x in
                                                     r["one_of"]]
            if not 1 <= len(nids) <= 2:
                fail("message %d: one_of of %d packets" % (self.nid,
                                                           len(nids)))
            optional = bool(r.get("optional", False))
            if optional:
                optional_seen = True
            elif optional_seen:
                fail("message %d: a mandatory packet after optional ones"
                     % self.nid)
            senders = [str(x).lower() for x in r.get("from", SENDER_ORDER)]
            for x in senders:
                if x not in SENDERS:
                    fail("message %d: from %s" % (self.nid, x))
            for n in nids:
                if not 0 <= n <= 255:
                    fail("message %d: packet %d" % (self.nid, n))
            self.rules.append((nids, optional, bool(r.get("repeat", False)),
                               senders))


# ---------------------------------------------------------------------
#  Loading
# ---------------------------------------------------------------------

def load(path):
    with open(path, "rb") as f:
        try:
            data = tomllib.load(f)
        except tomllib.TOMLDecodeError as e:
            fail("%s: %s" % (path, e))
    for key in data:
        if key not in ("variables", "packets", "messages", "packet_lists",
                       "message_absent"):
            fail("%s: unknown table %s" % (path, key))
    variables = {}
    for name in sorted(data.get("variables", {})):
        spec = dict(data["variables"][name])
        only = spec.pop("versions", None)
        layouts = spec.pop("layouts", [])
        tables = spec.pop("tables", [])
        v = Variable(name, spec)
        v.versions = version_set(only, "variable " + name) if only else None
        v.layout_of = None
        v.layouts = []
        v.tables = []
        variables[name] = v
        if layouts and only:
            fail("variable %s: layouts of a variable of older versions"
                 % name)
        if tables and only:
            fail("variable %s: tables of a variable of older versions"
                 % name)
        for tab in tables:
            tab = dict(tab)
            if "versions" not in tab:
                fail("variable %s: a table without versions" % name)
            if "bits" in tab:
                fail("variable %s: a table has the width of its variable"
                     % name)
            vs = version_set(tab.pop("versions"), "variable " + name)
            senders = tab.pop("senders", None)
            if senders is not None and (
                    not senders or set(senders) - set(SENDER_KIND)):
                fail("variable %s: a table's senders are not of %s"
                     % (name, ", ".join(SENDER_KIND)))
            for other in v.tables:
                if set(vs) & set(other.versions):
                    fail("variable %s: two tables for one version" % name)
            tab["bits"] = v.bits
            tv = Variable("%s_%s" % (name, version_suffix(vs)), tab)
            if tv.signed != v.signed:
                fail("variable %s: a table of another sign" % name)
            tv.versions, tv.suffix = vs, version_suffix(vs)
            tv.senders = ([s for s in SENDER_KIND if s in senders]
                          if senders else None)
            v.tables.append(tv)
        for lay in layouts:
            lay = dict(lay)
            if "versions" not in lay:
                fail("variable %s: a layout without versions" % name)
            vs = version_set(lay.pop("versions"), "variable " + name)
            for other in v.layouts:
                if set(vs) & set(other.versions):
                    fail("variable %s: two layouts for one version" % name)
            lv = Variable("%s_%s" % (name, version_suffix(vs)), lay)
            lv.versions, lv.layout_of, lv.layouts = vs, name, []
            lv.tables = []
            v.layouts.append(lv)
            variables[lv.name] = lv
    for need in ("NID_PACKET", "L_PACKET", "Q_DIR"):
        if need not in variables:
            fail("variable %s is needed by every packet" % need)
    if variables["NID_PACKET"].bits != 8:
        fail("NID_PACKET must have 8 bits")
    packets = []
    old = []
    seen = set()
    for i, spec in enumerate(data.get("packets", [])):
        p = Packet(spec, variables, i)
        for v in p.versions or [None]:
            key = (p.direction, p.nid, v)
            if key in seen:
                fail("packet %d %s described twice%s" % (
                    p.nid, p.direction, " for %s" % v if v else ""))
            seen.add(key)
        (old if p.versions else packets).append(p)
    packets.sort(key=lambda p: (DIRECTION_ORDER.index(p.direction), p.nid))
    old.sort(key=lambda p: (DIRECTION_ORDER.index(p.direction), p.nid,
                            OLD_VERSIONS.index(p.versions[0])))
    lists = load_packet_lists(data.get("packet_lists", []), packets, old)
    for p in packets:
        p.versioned = by_version(p, packets, old, lists)
    for p in old:
        p.versioned = False
        for v in read_variables(p.nodes):
            table_of(p, v)
    for need in ("NID_MESSAGE", "L_MESSAGE", "T_TRAIN"):
        if need not in variables:
            fail("variable %s is needed by every message" % need)
    messages = []
    old_messages = []
    seen = set()
    for spec in data.get("messages", []):
        m = Message(spec, variables)
        for v in m.versions or [None]:
            key = (m.direction, m.nid, v)
            if key in seen:
                fail("message %d %s described twice%s" % (
                    m.nid, m.direction, " for %s" % v if v else ""))
            seen.add(key)
        (old_messages if m.versions else messages).append(m)
    messages.sort(key=lambda m: (DIRECTION_ORDER.index(m.direction), m.nid))
    old_messages.sort(key=lambda m: (DIRECTION_ORDER.index(m.direction),
                                     m.nid, OLD_VERSIONS.index(m.versions[0])))
    lang = Language(variables, packets, messages, old, lists)
    lang.old_messages = old_messages
    lang.max_fields = max(len(m.fields) for m in messages)
    lang.message_absent = []
    for i, a in enumerate(data.get("message_absent", [])):
        where = "message_absent #%d" % (i + 1)
        for key in a:
            if key not in ("versions", "direction", "clause", "nids"):
                fail("%s: unknown key %s" % (where, key))
        if a.get("direction") not in DIRECTIONS:
            fail("%s: direction %s" % (where, a.get("direction")))
        nids = a.get("nids")
        if not isinstance(nids, list) or not nids or not all(
                any(m.nid == n and m.direction == a["direction"]
                    for m in messages) for n in nids):
            fail("%s: nids is not a list of messages of 4.0.0" % where)
        lang.message_absent.append((nids, version_set(a.get("versions"),
                                                      where),
                                    a["direction"], str(a.get("clause"))))
    return lang


class Language:
    """What load reads: the entries of 4.0.0 (variables, packets,
    messages), the layouts of older versions (old: packets) and the
    packet lists of chapter 6 ({(direction, version): (nids, clause)})."""
    def __init__(self, variables, packets, messages, old, lists):
        self.variables, self.packets, self.messages = (variables, packets,
                                                       messages)
        self.old, self.lists = old, lists


def load_packet_lists(specs, packets, old):
    """The packet lists of chapter 6 (SCHEMA.md), checked against the
    layouts: every packet listed for a version has a layout in it."""
    lists = {}
    for i, s in enumerate(specs):
        where = "packet list #%d" % (i + 1)
        for key in s:
            if key not in ("versions", "direction", "clause", "nids"):
                fail("%s: unknown key %s" % (where, key))
        vs = version_set(s.get("versions"), where)
        d = s.get("direction")
        if d not in DIRECTIONS:
            fail("%s: direction %s" % (where, d))
        nids = s.get("nids")
        if not isinstance(nids, list) or not nids \
                or len(set(nids)) != len(nids) \
                or not all(isinstance(n, int) and 0 <= n <= 255
                           for n in nids):
            fail("%s: nids is not a list of distinct packet numbers" % where)
        for v in vs:
            if (d, v) in lists:
                fail("%s: a second list for %s %s" % (where, d, v))
            lists[(d, v)] = (sorted(nids), str(s.get("clause", "")))
    for d in DIRECTION_ORDER:
        for v in OLD_VERSIONS:
            version_layouts(d, v, packets, old, lists)
    return lists


def read_variables(nodes, out=None):
    """The variables read by these nodes and the nodes inside them."""
    out = [] if out is None else out
    for n in nodes:
        if n.kind == "var":
            if n.var not in out:
                out.append(n.var)
        else:
            read_variables(getattr(n, "children", []), out)
    return out


def table_of(p, v):
    """The table of an older version that judges the variable v in the
    layout p of older versions (None: the table of v itself); one
    table holds all the layout's versions or none of them."""
    if not p.versions:
        return None
    # a layout is judged whatever its sender: a table by sender is not
    # one of a layout
    hit = [t for t in getattr(v, "tables", [])
           if set(t.versions) & set(p.versions) and not t.senders]
    if not hit:
        return None
    if len(hit) > 1 or not set(p.versions) <= set(hit[0].versions):
        fail("packet %d %s of %s: the tables of %s split its versions"
             % (p.nid, p.direction, ", ".join(p.versions), v.name))
    return hit[0]


def by_version(p, packets, old, lists):
    """A packet of 4.0.0 that an older version reads in its layout
    while a variable it reads has another table in that version: its
    Valid takes the version."""
    for v in read_variables(p.nodes):
        for t in getattr(v, "tables", []):
            for ver in t.versions:
                if version_layouts(p.direction, ver, packets, old,
                                   lists).get(p.nid) is p:
                    return True
    return False


def version_layouts(d, v, packets, old, lists):
    """{NID_PACKET: Packet}, the layout of every packet of direction d in
    version v: its layout of older versions, else that of 4.0.0; by the
    packet list of chapter 6 where there is one, else every packet of
    4.0.0 and of the layouts of v."""
    olds = dict((p.nid, p) for p in old
                if p.direction == d and v in p.versions)
    current = dict((p.nid, p) for p in packets if p.direction == d)
    if (d, v) not in lists:
        res = dict(current)
        res.update(olds)
        return res
    nids, clause = lists[(d, v)]
    for n in olds:
        if n not in nids:
            fail("packet %d %s: a layout for %s, not in the list of %s"
                 % (n, d, v, clause))
    res = {}
    for n in nids:
        if n in olds:
            res[n] = olds[n]
        elif n in current:
            res[n] = current[n]
        else:
            fail("packet %d %s: in the list of %s for %s, without a layout"
                 % (n, d, clause, v))
    return res


# ---------------------------------------------------------------------
#  etcs_variables.ads
# ---------------------------------------------------------------------

def fn_decl(indent, head_parts, expr_lines, aspects):
    """An expression function, on one line when it fits."""
    pad = " " * indent
    one = pad + " ".join(head_parts) + " is"
    out = []
    if len(one) <= MAX_LINE and len(pad + "  " + expr_lines) <= MAX_LINE:
        out.append(one)
        out.append(pad + "  " + expr_lines)
    else:
        out.append(pad + head_parts[0] + " " + head_parts[1])
        out.append(pad + "  " + " ".join(head_parts[2:]))
        out.append(pad + "is " + expr_lines)
    if aspects:
        out[-1] += ""
        out.append(pad + "  with " + aspects + ";")
    else:
        out[-1] += ";"
    return out


def gen_variables(variables, message_fields=()):
    """ETCS_Variables; message_fields: the names of the variables that
    are a field of some message (Valid_Code by version)."""
    L = header("The variables of the ERTMS/ETCS language, SUBSET-026 7.5.")
    L += [
        "--",
        "--  One integer type per variable over the codes of its bits (two's",
        "--  complement where 7.5 says so), the special values as named",
        "--  constants, To_<variable> from the bits read (ETCS_Bits) and",
        "--  Code back, Is_Valid: the code is a value of 7.5 (min .. max or a",
        "--  special value), not a spare one. Bits (V) and Max (V) give the",
        "--  length and the largest meaningful code of every variable.",
        "",
        "with Interfaces; use Interfaces;",
        "with ETCS_Bits;  use ETCS_Bits;",
        "",
        "package ETCS_Variables",
        "  with SPARK_Mode => On, Pure",
        "is",
        "",
        "   --  Is_Valid of a variable without spare codes is True",
        "   pragma Warnings (Off, \"formal parameter \"\"X\"\" is not referenced\");",
        "   pragma Warnings (GNATprove, Off, \"unused variable \"\"X\"\"\",",
        "                    Reason => \"Is_Valid without spare codes\");",
        "",
        "   --  The trackside device that sent a variable (7.3.3.10), for a",
        "   --  table of chapter 6 that holds for some kinds of sender only",
        "   --  (ETCS_Catalogue.Sender_Kind of its Sender_T)",
        "   type Sender_Kind_T is",
        "     (From_Balise, From_Euroloop, From_RBC, From_RIU);",
        "",
        "   type Variable_T is",
    ]
    names = list(variables)
    bcd = [n for n in names if variables[n].bcd]
    for i, n in enumerate(names):
        sep = "," if i < len(names) - 1 else ");"
        L.append("     %s%s%s" % ("(" if i == 0 else " ", n, sep))
    L += ["", "   --  The length of every variable, in bits",
          "   Bits : constant array (Variable_T) of Width :="]
    for i, n in enumerate(names):
        L.append("     %s%s => %d%s" % ("(" if i == 0 else " ", n,
                                        variables[n].bits,
                                        "," if i < len(names) - 1 else ");"))
    L += ["", "   --  The largest meaningful code (special values aside)",
          "   Max : constant array (Variable_T) of Unsigned_64 :="]
    for i, n in enumerate(names):
        L.append("     %s%s => %d%s" % ("(" if i == 0 else " ", n,
                                        variables[n].max,
                                        "," if i < len(names) - 1 else ");"))
    if bcd:
        clauses = ", ".join(variables[n].clause for n in bcd)
        L += [""] + wrap_comment(
            "A number in binary coded decimal of N_Digits digits (%s):"
            " every digit 0 .. 9, the number entered left adjusted and the"
            " special character F filling the digits after its last one"
            % clauses, 3) + [
            "   function BCD_Digit (V : Unsigned_64; N_Digits : Positive;",
            "                       I : Natural) return Unsigned_64",
            "   is (Shift_Right (V, 4 * (N_Digits - 1 - I)) and 15)",
            "     with Pre => N_Digits <= 16 and then I < N_Digits;",
            "   function Valid_BCD (V : Unsigned_64; N_Digits : Positive)",
            "     return Boolean",
            "   is (for all I in 0 .. N_Digits - 1 =>",
            "         BCD_Digit (V, N_Digits, I) <= 9",
            "         or else (BCD_Digit (V, N_Digits, I) = 15",
            "                  and then (I = N_Digits - 1",
            "                            or else BCD_Digit (V, N_Digits, I + 1)",
            "                                    = 15)))",
            "     with Pre => N_Digits <= 16;",
        ]
    anywhere = [t for n in names for t in getattr(variables[n], "tables", [])
                if t.bcd and not t.left_adjusted]
    if anywhere:
        clauses = ", ".join(t.clause for t in anywhere)
        L += [""] + wrap_comment(
            "A number in binary coded decimal of N_Digits digits whose"
            " special character F may stand at any digit (%s), every"
            " other digit from 0 to 9" % clauses, 3) + [
            "   function Valid_BCD_Any (V : Unsigned_64; N_Digits : Positive)",
            "     return Boolean",
            "   is (for all I in 0 .. N_Digits - 1 =>",
            "         BCD_Digit (V, N_Digits, I) <= 9",
            "         or else BCD_Digit (V, N_Digits, I) = 15)",
            "     with Pre => N_Digits <= 16;",
        ]
    for n in names:
        v = variables[n]
        L.append("")
        desc = "%s, %s: %d bits" % (n, v.clause, v.bits)
        if v.signed:
            desc += ", two's complement"
        desc += ", %d .. %d" % (v.min, v.max)
        if v.scale:
            desc += ", resolution by %s" % v.scale
        if v.resolution:
            desc += ", %s" % v.resolution
        if v.spare:
            desc += "; spare: %s" % spare_choices(v).replace(" | ", ", ")
        if v.bcd:
            desc += "; binary coded decimal of %d digits" % v.digits
        L += wrap_comment(desc, 3)
        if v.bits == 64 and not v.signed:
            L.append("   type %s is new Unsigned_64;" % v.type_name)
        else:
            L.append("   type %s is range %d .. %d;"
                     % (v.type_name, v.type_lo, v.type_hi))
        used = set()
        for value, text in v.special:
            words = identifier(text).split("_")
            cname = "_".join(words[:4]) if words and words[0] else ""
            cname = (n + "_" + cname) if cname else "%s_Special_%d" % (
                n, value)
            if cname in used or cname in variables \
                    or cname == v.type_name:
                cname = "%s_%d" % (cname, value)
            used.add(cname)
            line = "   %s : constant %s := %d;" % (cname, v.type_name, value)
            if len(line) > MAX_LINE:
                L.append("   %s :" % cname)
                L.append("     constant %s := %d;" % (v.type_name, value))
            else:
                L.append(line)
            L += wrap_comment("%d: %s" % (value, text), 3)
        # To_
        if v.signed:
            expr = ("(if V >= %d then %s (Integer_64 (V) - %d) else %s (V))"
                    % (1 << (v.bits - 1), v.type_name, 1 << v.bits,
                       v.type_name))
        else:
            expr = "(%s (V))" % v.type_name
        L += fn_expr(3, "function To_%s (V : Unsigned_64)" % n,
                     "return %s" % v.type_name, expr,
                     "Pre => Fits (V, %d)" % v.bits)
        # Code
        if v.signed:
            expr = ("(if X < 0 then Unsigned_64 (Integer_64 (X) + %d) "
                    "else Unsigned_64 (X))" % (1 << v.bits))
        else:
            expr = "(Unsigned_64 (X))"
        L += fn_expr(3, "function Code (X : %s)" % v.type_name,
                     "return Unsigned_64", expr,
                     "Post => Fits (Code'Result, %d)" % v.bits)
        # Is_Valid
        expr = "(" + " and then ".join(valid_terms(v)) + ")"
        L += fn_expr(3, "function Is_Valid (X : %s)" % v.type_name,
                     "return Boolean", expr, None)
        # the tables of older versions (SCHEMA.md "Older system versions")
        for t in v.tables:
            L += wrap_comment("Is_Valid by the table of %s (%s%s)" % (
                t.clause, ", ".join(t.versions),
                "; from a sender " + ", ".join(t.senders)
                if t.senders else ""), 3)
            expr = "(" + " and then ".join(valid_terms(t)) + ")"
            L += fn_expr(3, "function Is_Valid_%s (X : %s)"
                         % (t.suffix, v.type_name), "return Boolean",
                         expr, None)
        if v.tables and by_sender(v):
            L += wrap_comment("Is_Valid in the version of the M_VERSION"
                              " code Version (7.5.1.79) from a Sender (a"
                              " balise by default)", 3)
            L += ["   function Is_Valid (X       : %s;" % v.type_name,
                  "                      Version : Natural;",
                  "                      Sender  : Sender_Kind_T :="
                  " From_Balise)",
                  "     return Boolean"]
        elif v.tables:
            L += wrap_comment("Is_Valid in the version of the M_VERSION"
                              " code Version (7.5.1.79)", 3)
            L += ["   function Is_Valid (X : %s; Version : Natural)"
                  % v.type_name, "     return Boolean"]
        for i, t in enumerate(v.tables):
            codes = " | ".join("%d" % VERSION_CODE[x]
                               for x in t.versions)
            if t.senders:
                codes += " and then Sender in %s" % " | ".join(
                    SENDER_KIND[s] for s in t.senders)
            L.append("%s Version in %s then Is_Valid_%s (X)"
                     % ("   is (if" if i == 0 else "       elsif",
                        codes, t.suffix))
        if v.tables:
            L.append("       else Is_Valid (X));")
    # Valid_Code: Is_Valid of any variable from its code
    L += [
        "",
        "   --  The code V of the variable Var is a value of 7.5, not a spare",
        "   --  one (Is_Valid of its type)",
        "   function Valid_Code (Var : Variable_T; V : Unsigned_64)",
        "     return Boolean",
        "   is (Fits (V, Bits (Var))",
        "       and then",
        "         (case Var is",
    ]
    for n in names:
        v = variables[n]
        if not v.full_range_valid():
            stmt(L, 12, "when %s => Is_Valid (To_%s (V))," % (n, n))
    L += [
        "            --  every code is a value",
        "            when others => True));",
    ]
    # Valid_Code by version: the fields of a message whose variable has
    # a table of an older version (SCHEMA.md "Older system versions")
    by_version = [n for n in names
                  if n in message_fields and getattr(variables[n],
                                                     "tables", [])]
    # a table by sender among them gives the function a Sender (its
    # caller in ETCS_Message passes one then)
    senders = any(by_sender(variables[n]) for n in by_version)
    if by_version:
        L += [
            "",
            "   --  The code V of the field Var of a message read or written in the",
            "   --  version of the M_VERSION code Version (7.5.1.79)%s: Is_Valid"
            % (", from a Sender" if senders else ""),
            "   --  by that version for a variable with a table of an older",
            "   --  version, else as Valid_Code above",
            "   function Valid_Code (Var     : Variable_T;",
            "                        V       : Unsigned_64;",
            "                        Version : Natural%s" % (
                ";\n                        Sender  : Sender_Kind_T)"
                if senders else ")"),
            "     return Boolean",
            "   is (Fits (V, Bits (Var))",
            "       and then",
            "         (case Var is",
        ]
        for n in by_version:
            stmt(L, 12, "when %s => Is_Valid (To_%s (V), Version%s),"
                 % (n, n, ", Sender" if by_sender(variables[n]) else ""))
        L += [
            "            when others => Valid_Code (Var, V)));",
        ]
    if "NID_C" in variables and "NID_BG" in variables:
        c, b = variables["NID_C"], variables["NID_BG"]
        L += [
            "",
            "   --  NID_LRBG and the other identities of a balise group given as",
            "   --  NID_C + NID_BG (%d + %d bits, 7.5.1.90) as one number"
            % (c.bits, b.bits),
            "   function Balise_Group_Identity",
            "     (C : NID_C_T; BG : NID_BG_T) return Unsigned_64",
            "   is (Shift_Left (Code (C), %d) or Code (BG));" % b.bits,
        ]
    L += ["", "end ETCS_Variables;", ""]
    return "\n".join(L)


def spare_choices(v):
    return " | ".join("%d" % a if a == b else "%d .. %d" % (a, b)
                      for a, b in v.spare)


def valid_terms(v):
    """The conjuncts of Is_Valid (X) of the variable: its range and
    special values, not a spare value, a BCD number."""
    if v.full_range_valid():
        return ["True"]
    terms = []
    parts = []
    if v.min == v.type_lo and v.max == v.type_hi:
        pass
    elif v.min == v.type_lo:
        parts.append("X <= %d" % v.max)
    elif v.max == v.type_hi:
        parts.append("X >= %d" % v.min)
    else:
        parts.append("X in %d .. %d" % (v.min, v.max))
    if parts:
        for value, _ in v.special:
            if not v.min <= value <= v.max:
                parts.append("X = %d" % value)
    if len(parts) == 1:
        terms.append(parts[0])
    elif parts:
        terms.append("(" + " or else ".join(parts) + ")")
    if len(v.spare) == 1 and v.spare[0][0] == v.spare[0][1]:
        terms.append("X /= %d" % v.spare[0][0])
    elif v.spare:
        terms.append("X not in " + spare_choices(v))
    if v.bcd:
        terms.append("Valid_BCD%s (Code (X), %d)"
                     % ("" if v.left_adjusted else "_Any", v.digits))
    return terms


def fn_expr(indent, head, ret, expr, aspect):
    """An expression function laid out within the line length."""
    pad = " " * indent
    out = []
    if len(pad + head + " " + ret + " is") <= MAX_LINE:
        out.append(pad + head + " " + ret + " is")
        body = pad + "  " + expr
    else:
        out.append(pad + head)
        out.append(pad + "  " + ret)
        body = pad + "is " + expr
    if len(body) > MAX_LINE:
        # split an if expression after "then"
        m = re.match(r"(\s*(?:is )?\(if .*? then) (.*)$", body)
        if m:
            out.append(m.group(1))
            body = pad + "      " + m.group(2)
        elif " and then " in body:
            # a conjunction, one conjunct per line
            col = body.index("(") + 1
            parts = body.split(" and then ")
            out.append(parts[0])
            for part in parts[1:-1]:
                out.append(" " * col + "and then " + part)
            body = " " * col + "and then " + parts[-1]
    out.append(body + (";" if not aspect else ""))
    if aspect:
        out.append(pad + "  with " + aspect + ";")
    return out


# ---------------------------------------------------------------------
#  Packets: spec and body
# ---------------------------------------------------------------------

def stmt(lines, indent, text):
    """A statement, wrapped after ":=" when too long."""
    pad = " " * indent
    if len(pad + text) <= MAX_LINE:
        lines.append(pad + text)
        return
    m = re.match(r'(.*?)("(?:[^"]|"")*")(;?)$', text)
    if m and len(pad + m.group(1)) < MAX_LINE - 20:
        # a long string literal: pieces joined with &
        head, lit, end = m.group(1), m.group(2)[1:-1], m.group(3)
        width = MAX_LINE - len(pad) - 8
        pieces = []
        while lit:
            cut = min(len(lit), width)
            if cut < len(lit):
                sp = lit.rfind(" ", 0, cut)
                if sp > 10:
                    cut = sp
            piece = lit[:cut]
            if piece.endswith('"') and piece.count('"') % 2:
                piece = piece[:-1]
                cut -= 1
            pieces.append(piece)
            lit = lit[cut:]
        lines.append(pad + head.rstrip())
        for i, piece in enumerate(pieces):
            lines.append(pad + "  " + ("& " if i else "") + '"' + piece
                         + '"' + (end if i == len(pieces) - 1 else ""))
        return
    m = re.match(r"(.*?) renames (.*)$", text)
    if m:
        lines.append(pad + m.group(1))
        lines.append(pad + "  renames " + m.group(2))
        return
    m = re.match(r"(.*?) := (.*)$", text)
    if m:
        lines.append(pad + m.group(1) + " :=")
        lines.append(pad + "  " + m.group(2))
        return
    m = re.match(r"(\w+) \((.*)\);$", text)
    if m:
        args = m.group(2).split(", ")
        lines.append(pad + m.group(1))
        lines.append(pad + "  (" + args[0] + ",")
        for a in args[1:-1]:
            lines.append(pad + "   " + a + ",")
        lines.append(pad + "   " + args[-1] + ");")
        return
    lines.append(pad + text)


def cond_lines(lines, indent, keyword, cond, after):
    """if/elsif COND then, wrapped on "and then"/"or else"."""
    pad = " " * indent
    one = "%s%s %s %s" % (pad, keyword, cond, after)
    if len(one) <= MAX_LINE:
        lines.append(one)
        return
    parts = re.split(r" (and then|or else) ", cond)
    lines.append("%s%s %s" % (pad, keyword, parts[0]))
    i = 1
    while i < len(parts):
        lines.append("%s  %s %s" % (pad, parts[i], parts[i + 1]))
        i += 2
    lines.append(pad + after)


def spec_components(lines, comps, indent):
    width = max(len(c[0]) for c in comps)
    pad = " " * indent
    for comp, typ, default, comment in comps:
        if comment:
            lines += wrap_comment(comment, indent)
        text = "%s%s : %s" % (pad, comp.ljust(width), typ)
        if default is not None:
            text += " := %s" % default
        text += ";"
        if len(text) > MAX_LINE:
            lines.append("%s%s :" % (pad, comp))
            t2 = "%s  %s" % (pad, typ)
            if default is not None:
                t2 += " := %s" % default
            lines.append(t2 + ";")
        else:
            lines.append(text)


def gen_packet_spec(p):
    L = header("Packet %d, %s: %s." % (p.nid, p.dir_text, p.name))
    L.append("--")
    if p.versions:
        L += wrap_comment(
            "The layout of system versions %s: SUBSET-026 %s%s. The values"
            " are read raw; their meaning in these versions is not"
            " translated here." % (
                ", ".join(p.versions), p.clause,
                ", the table of %s" % p.table if p.table != p.clause
                else ""), 0)
        L.append("--")
    L += wrap_comment("SUBSET-026 %s. Sent by: %s." % (
        p.table, ", ".join(SENDERS[s] for s in SENDER_ORDER
                           if s in p.sent_by) or "-"), 0)
    L += [
        "--",
        "--  Decode reads the packet at the position of the reader; it fails",
    ]
    if p.has_length:
        L += [
            "--  (OK False) on a truncated packet, on another NID_PACKET, or",
            "--  when the bits read are not L_PACKET, and consumes exactly",
            "--  L_PACKET bits when it succeeds. Encode writes the packet with",
            "--  the L_PACKET of what it wrote (the component is ignored).",
        ]
    else:
        L += [
            "--  (OK False) on a truncated packet or on another NID_PACKET.",
            "--  This packet has no L_PACKET (7.3.3.5).",
        ]
    L += [
        "--  Encode fails when a Has_ flag does not match its condition, a",
        "--  count is above its maximum or the writer is full.",
        "",
        "--  ETCS_Bits, ETCS_Variables and Interfaces are withed and used",
        "--  by the parent package, which makes them visible here.",
        "",
        "pragma Unevaluated_Use_Of_Old (Allow);",
        "",
        "package %s" % p.package,
        "  with SPARK_Mode => On",
        "is",
        "",
        "   NID : constant := %d;" % p.nid,
    ]
    stmt(L, 3, "Name : constant String := %s;" % ada_string(p.name))
    for raw in p.raw_types:
        L.append("")
        L.append("   subtype %s is Natural range 0 .. %d;"
                 % (raw.bits_type, raw.max_bits))
        L.append("   subtype %s is ETCS_Bits.Byte_Array (1 .. %d);"
                 % (raw.data_type, raw.max_bytes))
    for node in p.loops:
        if node.single:
            L.append("")
            L.append("   type %s is array (1 .. %d) of %s;"
                     % (node.array_type, node.max, node.elem_var.type_name))
    # item records, innermost first
    for node in sorted(p.item_types, key=lambda n: -n.depth):
        L.append("")
        L.append("   type %s is record" % node.item_type)
        spec_components(L, node.item.components, 6)
        L.append("   end record;")
        L.append("")
        L.append("   type %s is array (1 .. %d) of %s;"
                 % (node.array_type, node.max, node.item_type))
    L.append("")
    L.append("   type Packet_T is record")
    spec_components(L, p.top.components, 6)
    L.append("   end record;")
    L.append("")
    L += [
        "   --  Every variable read holds a value of 7.5, not a spare one",
        "   --  (Is_Valid of its type; SUBSET-026 3.16.1.1.1): those of the",
        "   --  packet, of the conditional blocks present and of the items of",
        "   --  its loops. Decode does not check it.",
        "   function Valid (P : Packet_T) return Boolean;",
        "",
    ]
    if p.versioned:
        L += [
            "   --  Valid in the version of the M_VERSION code Version",
            "   --  (7.5.1.79): a variable whose table chapter 6 replaces in",
            "   --  that version judged by that table (3.16.1.1.1)",
        ] + (([
            "   --  from a Sender (a balise by default) where the table holds",
            "   --  for some kinds of sender only",
        ] if p.direction == "track_to_train" else [
            "   --  for the receiver of the kind Sender (an RBC or an RIU)",
            "   --  where the table holds for some kinds of receiver only",
        ]) + [
            "   function Valid (P       : Packet_T;",
            "                   Version : Natural;",
            "                   Sender  : Sender_Kind_T := From_Balise)"
            " return Boolean;",
            "",
        ] if uses_senders(p.nodes) else [
            "   function Valid (P : Packet_T; Version : Natural)"
            " return Boolean;",
            "",
        ])
    elif any(table_of(p, v) for v in read_variables(p.nodes)):
        L[-6:-2] = [
            "   --  Every variable read holds a value of its version, not a",
            "   --  spare one (Is_Valid of its type, or of the table of",
            "   --  chapter 6 in the layout's versions; SUBSET-026 3.16.1.1.1):",
            "   --  those of the packet, of the conditional blocks present and",
            "   --  of the items of its loops. Decode does not check it.",
        ]
    L.append("   procedure Decode (R  : in out Reader;")
    L.append("                     P  : out Packet_T;")
    L.append("                     OK : out Boolean)")
    if p.has_length:
        L.append("     with Post => (if OK then not Failed (R)")
        L.append("                     and then Position (R) =")
        L.append("                       Position (R)'Old"
                 " + Natural (P.L_PACKET));")
    else:
        L.append("     with Post => (if OK then not Failed (R));")
    L.append("")
    L.append("   procedure Encode (P  : Packet_T;")
    L.append("                     W  : in out Writer;")
    L.append("                     OK : out Boolean)")
    L.append("     with Post => (if OK then not Failed (W));")
    L.append("")
    L.append("end %s;" % p.package)
    L.append("")
    return "\n".join(L)


def needs_guard(loop):
    return loop.max < loop.count.var.type_hi


def descends(lvl, top):
    """lvl is top or a level within it."""
    while lvl is not None:
        if lvl is top:
            return True
        lvl = lvl.parent
    return False


def subtree(nodes):
    for n in nodes:
        yield n
        if n.kind in ("if", "loop"):
            yield from subtree(n.children)


def outer_refs(loop):
    """The components of enclosing levels that the item of loop reads
    (conditions, counts, raw lengths): [(Level, VarNode)], in order."""
    item = loop.item
    refs = []
    for n in subtree(loop.children):
        cands = []
        if n.kind == "if":
            cands = cond_refs(n.cond_ast)
        elif n.kind == "loop":
            cands = [(n.count_level, n.count)]
        elif n.kind == "raw" and not n.rest:
            cands = [(n.length_level, n.length)]
        for lvl, node in cands:
            if not descends(lvl, item) and \
                    not any(l is lvl and v is node for l, v in refs):
                refs.append((lvl, node))
    refs.sort(key=lambda r: (r[0].depth, r[1].comp))
    return refs


def param_name(lvl, node):
    return "%s_%s" % (lvl.access, node.comp)


def needs_flag(nodes, mode):
    """Decode needs Bad, Encode needs Good, somewhere in nodes."""
    for n in subtree(nodes):
        if n.kind == "loop" and needs_guard(n):
            return True
        if n.kind == "raw" and (mode == "decode" or not n.rest):
            return True
        if n.kind == "if" and mode == "encode":
            return True
    return False


def reads_directly(nodes):
    """A variable is read at this level (not in the item of a loop)."""
    for n in nodes:
        if n.kind == "var":
            return True
        if n.kind == "if" and reads_directly(n.children):
            return True
        if n.kind == "loop" and n.single:
            return True
    return False


def always_assigned(nodes):
    """Every component of the record is assigned by the statements."""
    return all(n.kind == "var" for n in nodes)


class Emitter:
    """The statements of Decode, Encode or Fill over the field tree.

    Decode and Encode handle the item of a loop by a subprogram of its
    own (Decode_<item>, Encode_<item>): one small proof per item instead
    of one for the whole packet. The components of enclosing levels the
    item reads are its parameters (params: (Level, VarNode) -> name).
    Fill (the test helper) stays inline."""

    def __init__(self, p, mode, params=None, locals_=False):
        self.p = p
        self.mode = mode          # "decode", "encode", "fill"
        self.params = params or {}
        #  the components of the packet level are local variables
        self.locals = locals_
        #  but for these, the lists decoded in the packet in place
        self.inplace = set()

    def acc(self, lvl, comp):
        for (l, node), name in self.params.items():
            if l is lvl and node.comp == comp:
                return name
        if self.locals and lvl is self.p.top:
            return "P." + comp if comp in self.inplace else comp
        return access(lvl, comp)

    def target(self, node):
        if node.level.access is None:           # single loop element
            loop = node.level.single_node
            return "%s (I%d)" % (self.acc(loop.level, loop.list), loop.depth)
        return self.acc(node.level, node.comp)

    def emit(self, nodes, L, ind):
        for n in nodes:
            getattr(self, "emit_" + n.kind)(n, L, ind)

    # -- var ---------------------------------------------------------

    def emit_var(self, n, L, ind):
        v = n.var
        t = self.target(n)
        top = n.level.parent is None
        # the standard header is read and written by the parent package
        # (Decode_Header, Encode_Header): one call at NID_PACKET, nothing
        # at Q_DIR and L_PACKET
        in_header = (top and self.p.has_length
                     and v.name in ("NID_PACKET", "Q_DIR", "L_PACKET"))
        qdir = self.p.direction == "track_to_train"
        if self.mode == "decode":
            if in_header:
                if v.name == "NID_PACKET":
                    stmt(L, ind, "Decode_Header (R, %s, %s%s);" % (
                        t, (self.acc(self.p.top, "Q_DIR") + ", ") if qdir
                        else "", self.acc(self.p.top, "L_PACKET")))
                return
            stmt(L, ind, "Read (R, %d, V);" % v.bits)
            stmt(L, ind, "%s := To_%s (V);" % (t, v.name))
        elif self.mode == "encode":
            if in_header:
                if v.name == "NID_PACKET":
                    stmt(L, ind, "Encode_Header (W, NID, %sLength_At);" % (
                        ("Code (%s), " % self.acc(self.p.top, "Q_DIR"))
                        if qdir else ""))
                return
            if v.name == "NID_PACKET" and top:
                stmt(L, ind, "Write (W, %d, NID);" % v.bits)
            else:
                stmt(L, ind, "Write (W, %d, Code (%s));" % (v.bits, t))
        else:
            if v.name == "NID_PACKET" and top:
                stmt(L, ind, "%s := To_%s (%s_Pkg.NID);"
                     % (t, v.name, self.p.kind))
            elif v.name == "L_PACKET" and top:
                pass
            elif n.count_of is not None:
                loop = n.count_of
                stmt(L, ind, "%s := To_%s (Count (%d, %d, %d));"
                     % (t, v.name, loop.max, loop.depth, loop.fill_id))
            elif n.raw_length_of is not None:
                stmt(L, ind, "%s := To_%s (Raw_Count (%d));"
                     % (t, v.name, min(v.max, 64)))
            elif table_of(self.p, v) is not None:
                stmt(L, ind, "%s := To_%s (Pick_%s);"
                     % (t, v.name, table_of(self.p, v).name))
            else:
                stmt(L, ind, "%s := To_%s (Pick (%s));" % (t, v.name, v.name))

    # -- if ----------------------------------------------------------

    def emit_if(self, n, L, ind):
        pad = " " * ind
        flag = self.acc(n.level, n.flag)
        cond = render_cond(n.cond_ast, self.acc)
        if self.mode == "decode":
            stmt(L, ind, "%s := %s;" % (flag, cond))
            L.append(pad + "if %s then" % flag)
            self.emit(n.children, L, ind + 3)
            L.append(pad + "end if;")
        elif self.mode == "encode":
            cond_lines(L, ind, "if", "%s /= (%s)" % (flag, cond), "then")
            L.append(pad + "   Good := False;")
            L.append(pad + "end if;")
            cond_lines(L, ind, "if", cond, "then")
            self.emit(n.children, L, ind + 3)
            L.append(pad + "end if;")
        else:
            stmt(L, ind, "%s := %s;" % (flag, cond))
            stmt(L, ind, "Cover (%d, %s);" % (n.fill_id, flag))
            L.append(pad + "if %s then" % flag)
            self.emit(n.children, L, ind + 3)
            L.append(pad + "end if;")

    # -- loop --------------------------------------------------------

    def emit_loop(self, n, L, ind):
        pad = " " * ind
        count = self.acc(n.count_level, n.count.comp)
        guard = needs_guard(n)
        inner = ind
        if guard and self.mode != "fill":
            cond_lines(L, ind, "if", "Natural (%s) > %d" % (count, n.max),
                       "then")
            L.append(pad + ("   Bad := True;" if self.mode == "decode"
                            else "   Good := False;"))
            L.append(pad + "else")
            inner = ind + 3
        ipad = " " * inner
        idx = "I%d" % n.depth
        L.append(ipad + "for %s in 1 .. Natural (%s) loop" % (idx, count))
        element = "%s (%s)" % (self.acc(n.level, n.list), idx)
        if n.single:
            self.emit(n.children, L, inner + 3)
        elif self.mode == "fill":
            L.append(ipad + "   declare")
            decl = "%s : %s_Pkg.%s renames %s;" % (
                n.item.access, self.p.kind, n.item_type, element)
            stmt(L, inner + 6, decl)
            L.append(ipad + "   begin")
            self.emit(n.children, L, inner + 6)
            L.append(ipad + "   end;")
        else:
            args = []
            if self.mode == "decode":
                args = ["R", element]
                if needs_flag(n.children, "decode"):
                    args.append("Bad")
                proc = "Decode_" + n.item_type
            else:
                args = [element, "W"]
                if needs_flag(n.children, "encode"):
                    args.append("Good")
                proc = "Encode_" + n.item_type
            for lvl, node in outer_refs(n):
                args.append(self.acc(lvl, node.comp))
            stmt(L, inner + 3, "%s (%s);" % (proc, ", ".join(args)))
        L.append(ipad + "end loop;")
        if guard and self.mode != "fill":
            L.append(pad + "end if;")

    # -- raw ---------------------------------------------------------

    def emit_raw(self, n, L, ind):
        pad = " " * ind
        bits = self.acc(n.level, n.bits_comp)
        data = self.acc(n.level, n.data_comp)
        if self.mode == "decode":
            if n.rest:
                end = "Start + Natural (%s)" % self.acc(self.p.top,
                                                        "L_PACKET")
                cond_lines(L, ind, "if",
                           "Position (R) <= %s and then %s - Position (R)"
                           " <= %d" % (end, end, n.max_bits), "then")
                stmt(L, ind + 3, "%s := %s - Position (R);" % (bits, end))
            else:
                length = self.acc(n.length_level, n.length.comp)
                cond_lines(L, ind, "if", "Natural (%s) <= %d"
                           % (length, n.max_bits), "then")
                stmt(L, ind + 3, "%s := Natural (%s);" % (bits, length))
            stmt(L, ind + 3, "Read_Bytes (R, %s, %s);" % (bits, data))
            L.append(pad + "else")
            L.append(pad + "   Bad := True;")
            L.append(pad + "end if;")
        elif self.mode == "encode":
            if not n.rest:
                length = self.acc(n.length_level, n.length.comp)
                cond_lines(L, ind, "if", "%s /= Natural (%s)"
                           % (bits, length), "then")
                L.append(pad + "   Good := False;")
                L.append(pad + "end if;")
            stmt(L, ind, "Write_Bytes (W, %s, %s);" % (bits, data))
        else:
            if n.rest:
                stmt(L, ind, "%s := Natural (Raw_Count (%d));"
                     % (bits, min(n.max_bits, 64)))
            else:
                length = self.acc(n.length_level, n.length.comp)
                stmt(L, ind, "%s := Natural (%s);" % (bits, length))
            stmt(L, ind, "Random_Bits (%s, %s);" % (data, bits))


def gen_item_procedures(p, mode):
    """Decode_<item> or Encode_<item> for every loop item, innermost
    first."""
    L = []
    for n in sorted(p.item_types, key=lambda n: -n.depth):
        refs = outer_refs(n)
        params = {(lvl, node): param_name(lvl, node) for lvl, node in refs}
        em = Emitter(p, mode, params)
        body = []
        em.emit(n.children, body, 6)
        e = n.item.access
        name = ("Decode_" if mode == "decode" else "Encode_") + n.item_type
        if mode == "decode":
            formals = ["R : in out Reader", "%s : out %s" % (e, n.item_type)]
            if needs_flag(n.children, "decode"):
                formals.append("Bad : in out Boolean")
        else:
            formals = ["%s : %s" % (e, n.item_type), "W : in out Writer"]
            if needs_flag(n.children, "encode"):
                formals.append("Good : in out Boolean")
        for lvl, node in refs:
            formals.append("%s : %s" % (param_name(lvl, node),
                                        node.var.type_name))
        width = max(len(f.split(" : ")[0]) for f in formals)
        formals = ["%s : %s" % (f.split(" : ")[0].ljust(width),
                                f.split(" : ")[1]) for f in formals]
        L += ["   --  One item of %s" % n.list,
              "   procedure %s" % name]
        for i, f in enumerate(formals):
            L.append("     %s%s%s" % ("(" if i == 0 else " ", f,
                                      ";" if i < len(formals) - 1 else ")"))
        L += ["     --  a contract, so that it is proved once, not inlined",
              "     with Post => True",
              "   is"]
        if mode == "decode" and reads_directly(n.children):
            L.append("      V : Unsigned_64;")
        L.append("   begin")
        if mode == "decode" and not always_assigned(n.children):
            L.append("      %s := Empty_%s;" % (e, n.item_type))
        L += body
        L += ["   end %s;" % name, ""]
    return L


# ---------------------------------------------------------------------
#  Packets: Valid, Is_Valid of every variable read
# ---------------------------------------------------------------------

def is_valid_call(p, var, x, version):
    """Is_Valid of the variable var at x in the packet p: by the table
    of the layout's versions, by the formal Version (a packet of 4.0.0
    whose Valid takes the version) or by the table of 4.0.0."""
    t = table_of(p, var)
    if t is not None:
        return "Is_Valid_%s (%s)" % (t.suffix, x)
    if version and by_sender(var):
        return "Is_Valid (%s, Version, Sender)" % x
    if version and getattr(var, "tables", []):
        return "Is_Valid (%s, Version)" % x
    return "Is_Valid (%s)" % x


def by_sender(var):
    """The variable var has a table of an older version for some kinds of
    sender only: its Is_Valid by version takes the sender."""
    return any(t.senders for t in getattr(var, "tables", []))


def uses_tables(nodes):
    """A variable of these nodes has a table of an older version."""
    return any(getattr(v, "tables", []) for v in read_variables(nodes))


def uses_senders(nodes):
    """A variable of these nodes has a table by sender."""
    return any(by_sender(v) for v in read_variables(nodes))


def valid_tree(p, nodes, version=False):
    """The conjuncts of the validity of a record level, as terms:
    ("atom", text), ("if", flag, [terms]), ("all", index, count, term),
    ("guard", text, term); version: of the function that takes the
    version."""
    terms = []
    for n in nodes:
        if n.kind == "var":
            terms.append(("atom", is_valid_call(
                p, n.var, access(n.level, n.comp), version)))
        elif n.kind == "if":
            sub = valid_tree(p, n.children, version)
            if sub:
                terms.append(("if", access(n.level, n.flag), sub))
        elif n.kind == "loop":
            if n.count_level is not n.level:
                fail("packet %d: the count of %s is read at an enclosing"
                     " level: Valid does not support it" % (p.nid, n.list))
            idx = "I%d" % n.depth
            count = "Natural (%s)" % access(n.level, n.count.comp)
            element = "%s (%s)" % (access(n.level, n.list), idx)
            if n.single:
                body = ("atom", is_valid_call(p, n.elem_var, element,
                                              version))
            elif version and uses_tables(n.children):
                body = ("atom", "Valid_%s (%s, Version%s)"
                        % (n.item_type, element,
                           ", Sender" if uses_senders(n.children) else ""))
            else:
                body = ("atom", "Valid_%s (%s)" % (n.item_type, element))
            term = ("all", idx, count, body)
            if needs_guard(n):
                term = ("guard", "%s <= %d" % (count, n.max), term)
            terms.append(term)
    return terms


def one_line(t):
    if t[0] == "atom":
        return t[1]
    if t[0] == "if":
        return "(if %s then %s)" % (t[1], " and then ".join(
            one_line(x) for x in t[2]))
    if t[0] == "all":
        return "(for all %s in 1 .. %s => %s)" % (t[1], t[2], one_line(t[3]))
    return "(%s and then %s)" % (t[1], one_line(t[2]))


def lay_conj(terms, col):
    """Lines of a conjunction starting at column col: the first without
    its indentation, the others whole."""
    lines = lay(terms[0], col)
    for t in terms[1:]:
        sub = lay(t, col + 9)
        lines.append(" " * col + "and then " + sub[0])
        lines += sub[1:]
    return lines


def lay(t, col):
    text = one_line(t)
    if col + len(text) + 3 <= MAX_LINE:
        return [text]
    if t[0] == "atom":
        # a call: its arguments on the next line
        m = re.match(r"(\w+) (\(.*\))$", text)
        if m:
            return [m.group(1), " " * (col + 2) + m.group(2)]
        return [text]
    if t[0] == "if":
        body = lay_conj(t[2], col + 6)
        lines = ["(if " + t[1], " " * (col + 1) + "then " + body[0]]
        lines += body[1:]
    elif t[0] == "all":
        body = lay(t[3], col + 3)
        lines = ["(for all %s in 1 .. %s =>" % (t[1], t[2]),
                 " " * (col + 3) + body[0]]
        lines += body[1:]
    else:
        body = lay_conj([("atom", t[1]), t[2]], col + 1)
        lines = ["(" + body[0]] + body[1:]
    lines[-1] += ")"
    return lines


def valid_function(name, formal, terms):
    head = "   function %s (%s) return Boolean is" % (name, formal)
    if len(head) <= MAX_LINE:
        lines, pad = [head], "     ("
    elif len("     (%s) return Boolean" % formal) > MAX_LINE:
        parts = formal.split("; ")
        lines = ["   function %s" % name] + [
            "%s%s%s" % ("     (" if i == 0 else "      ", f,
                        ";" if i < len(parts) - 1 else ")")
            for i, f in enumerate(parts)] + ["     return Boolean"]
        pad = "   is ("
    else:
        lines = ["   function %s" % name,
                 "     (%s) return Boolean" % formal]
        pad = "   is ("
    body = lay_conj(terms, len(pad)) if terms else ["True"]
    body[-1] += ");"
    return lines + [pad + body[0]] + body[1:]


def gen_valid(p):
    L = []
    for n in sorted(p.item_types, key=lambda n: -n.depth):
        L.append("   --  Valid of one item of %s" % n.list)
        L += valid_function("Valid_" + n.item_type, "%s : %s"
                            % (n.item.access, n.item_type),
                            valid_tree(p, n.children))
        L.append("")
    if p.versioned:
        for n in sorted(p.item_types, key=lambda n: -n.depth):
            if uses_tables(n.children):
                L.append("   --  Valid of one item of %s in a version" % n.list)
                L += valid_function("Valid_" + n.item_type,
                                    "%s : %s; Version : Natural%s"
                                    % (n.item.access, n.item_type,
                                       "; Sender : Sender_Kind_T"
                                       if uses_senders(n.children)
                                       else ""),
                                    valid_tree(p, n.children, True))
                L.append("")
    L += ["   -----------", "   -- Valid --", "   -----------", ""]
    L += valid_function("Valid", "P : Packet_T", valid_tree(p, p.nodes))
    L.append("")
    if p.versioned:
        L += valid_function("Valid", "P : Packet_T; Version : Natural%s"
                            % ("; Sender : Sender_Kind_T := From_Balise"
                               if uses_senders(p.nodes) else ""),
                            valid_tree(p, p.nodes, True))
        L.append("")
    return L


def gen_packet_body(p):
    L = header("Packet %d, %s: %s, implementation." % (
        p.nid, p.dir_text, p.name))
    L += ["",
          "package body %s" % p.package, "  with SPARK_Mode => On",
          "is", ""]
    empties = [n for n in sorted(p.item_types, key=lambda n: -n.depth)
               if not always_assigned(n.children)]
    if empties:
        L.append("   --  The items with every component at its default")
        for n in empties:
            stmt(L, 3, "Empty_%s : constant %s := (others => <>);"
                 % (n.item_type, n.item_type))
        L.append("")
    L += gen_item_procedures(p, "decode")
    L += gen_item_procedures(p, "encode")
    L += gen_valid(p)
    # Decode: into local variables, the record assigned once at the end
    # (one aggregate instead of a chain of updates of a large record:
    # small proof tasks); a list of items of the packet level is
    # decoded in the packet in place, its items cleared first one by one
    # (a local list, or an aggregate of the whole list, is a copy of up
    # to 6 KB on the stack), the other components assigned one by one
    dec = Emitter(p, "decode", locals_=True)
    items = {n.list: n for n in p.all_nodes()
             if n.kind == "loop" and n.level is p.top and not n.single}
    dec.inplace = set(items)
    body = []
    dec.emit(p.nodes, body, 6)
    direct = set(n.comp if n.kind == "var" else n.flag
                 for n in p.nodes if n.kind in ("var", "if"))
    uses_bad = needs_flag(p.nodes, "decode")
    L += [
        "   ------------",
        "   -- Decode --",
        "   ------------",
        "",
        "   procedure Decode (R  : in out Reader;",
        "                     P  : out Packet_T;",
        "                     OK : out Boolean)",
        "   is",
    ]
    if p.has_length:
        L.append("      Start : constant Bit_Count := Position (R);")
    if any("(R, " in b and ", V);" in b for b in body):
        L.append("      V     : Unsigned_64;")
    if uses_bad:
        L.append("      Bad   : Boolean := False;")
    comps = p.top.components
    width = max(len(c[0]) for c in comps)
    for comp, typ, default, _ in comps:
        if comp in dec.inplace:
            continue
        text = "      %s : %s" % (comp.ljust(width), typ)
        if comp not in direct and default is not None:
            text += " := %s" % default
        stmt(L, 0, text + ";")
    L.append("   begin")
    for comp, _, _, _ in comps:
        if comp in dec.inplace:
            n = items[comp]
            empty = ("Empty_" + n.item_type
                     if not always_assigned(n.children) else "(others => <>)")
            L.append("      for I in P.%s'Range loop" % comp)
            stmt(L, 9, "P.%s (I) := %s;" % (comp, empty))
            L.append("      end loop;")
    L += body
    if dec.inplace:
        for comp, _, _, _ in comps:
            if comp not in dec.inplace:
                stmt(L, 6, "P.%s := %s;" % (comp, comp))
    else:
        L.append("      P :=")
        for i, (comp, _, _, _) in enumerate(comps):
            L.append("        %s%s => %s%s" % (
                "(" if i == 0 else " ", comp, comp,
                "," if i < len(comps) - 1 else ");"))
    if p.has_length:
        ok = ["Header_OK (R, NID_PACKET, NID, L_PACKET, Start)"]
    else:
        ok = ["not Failed (R)", "NID_PACKET = NID"]
    if uses_bad:
        ok.insert(1, "not Bad")
    L.append("      OK := " + ok[0])
    for o in ok[1:]:
        L.append("        and then " + o)
    L[-1] += ";"
    L += ["   end Decode;", ""]
    # Encode
    enc = Emitter(p, "encode")
    body = []
    enc.emit(p.nodes, body, 6)
    uses_good = needs_flag(p.nodes, "encode") or p.has_length
    L += [
        "   ------------",
        "   -- Encode --",
        "   ------------",
        "",
        "   procedure Encode (P  : Packet_T;",
        "                     W  : in out Writer;",
        "                     OK : out Boolean)",
        "   is",
    ]
    if p.has_length:
        L.append("      Start     : constant Bit_Count := Position (W);")
        L.append("      Length_At : Natural;")
    if uses_good:
        L.append("      Good      : Boolean := True;")
    if not any("P." in b for b in body):
        L.append("      pragma Unreferenced (P);")
    L.append("   begin")
    L += body
    if p.has_length:
        L.append("      Finish_Length (W, Start, Length_At, Good);")
    if uses_good:
        L.append("      OK := Good and then not Failed (W);")
    else:
        L.append("      OK := not Failed (W);")
    L += ["   end Encode;", "", "end %s;" % p.package, ""]
    return "\n".join(L)


# ---------------------------------------------------------------------
#  Parents and catalogue
# ---------------------------------------------------------------------

def gen_parent(direction, packets, variables):
    dir_ada, pkg, prefix, text, clause = DIRECTIONS[direction]
    qdir = direction == "track_to_train"
    lbits = variables["L_PACKET"].bits
    lmax = variables["L_PACKET"].max
    L = header("The %s packets of the ERTMS/ETCS language." % text)
    L += ["--",
          "--  SUBSET-026 %s. One child package per packet, P<NID_PACKET>:"
          % clause]
    for p in packets:
        L += wrap_comment("P%d %s (%s)" % (p.nid, p.name, p.clause), 0,
                          "--     ")
    L += [
        "--",
        "--  The standard header of 7.3.3.2 (NID_PACKET, %sL_PACKET) is"
        % ("Q_DIR, " if qdir else ""),
        "--  read, written and checked here once for every child that has",
        "--  it; a child keeps the header fields in its own record.",
        "",
        "with ETCS_Bits;      use ETCS_Bits;",
        "with ETCS_Variables; use ETCS_Variables;",
        "with Interfaces;     use Interfaces;",
        "",
        "package %s" % pkg,
        "  with SPARK_Mode => On, Pure",
        "is",
        "",
        "   --  The header fields at the position of the reader",
        "   procedure Decode_Header (R          : in out Reader;",
        "                            NID_PACKET : out NID_PACKET_T;",
    ]
    if qdir:
        L.append("                            Q_DIR      : out Q_DIR_T;")
    L += [
        "                            L_PACKET   : out L_PACKET_T)",
        "     with Global => null,",
        "          Post => Limit (R) = Limit (R)'Old;",
        "",
        "   --  What Decode checks after the fields: the reader did not fail,",
        "   --  the packet is the one expected (NID) and exactly L_PACKET",
        "   --  bits were read from Start, the position before the header",
        "   function Header_OK (R          : Reader;",
        "                       NID_PACKET : NID_PACKET_T;",
        "                       NID        : Natural;",
        "                       L_PACKET   : L_PACKET_T;",
        "                       Start      : Bit_Count) return Boolean is",
        "     (not Failed (R)",
        "      and then Natural (NID_PACKET) = NID",
        "      and then Position (R) = Start + Natural (L_PACKET));",
        "",
        "   --  NID_PACKET%s and a place holder for L_PACKET, patched by"
        % (", Q_DIR" if qdir else ""),
        "   --  Finish_Length once the packet is written; Length_At is the",
        "   --  bit position of the place holder",
        "   procedure Encode_Header (W         : in out Writer;",
        "                            NID       : Unsigned_64;",
    ]
    if qdir:
        L.append("                            Q_DIR     : Unsigned_64;")
    L += [
        "                            Length_At : out Natural)",
        "     with Global => null,",
        "          Pre => Fits (NID, 8)%s;" % (" and then Fits (Q_DIR, 2)"
                                                 if qdir else ""),
        "",
        "   --  L_PACKET := the bits written since Start (the position",
        "   --  before the header); Good becomes False when they do not fit",
        "   procedure Finish_Length (W         : in out Writer;",
        "                            Start     : Bit_Count;",
        "                            Length_At : Natural;",
        "                            Good      : in out Boolean)",
        "     with Global => null;",
        "",
        "end %s;" % pkg,
        "",
    ]
    spec = "\n".join(L)
    B = header("The %s packets: the standard header." % text)
    B += [
        "",
        "package body %s" % pkg,
        "  with SPARK_Mode => On",
        "is",
        "",
        "   procedure Decode_Header (R          : in out Reader;",
        "                            NID_PACKET : out NID_PACKET_T;",
    ]
    if qdir:
        B.append("                            Q_DIR      : out Q_DIR_T;")
    B += [
        "                            L_PACKET   : out L_PACKET_T)",
        "   is",
        "      V : Unsigned_64;",
        "   begin",
        "      Read (R, 8, V);",
        "      NID_PACKET := To_NID_PACKET (V);",
    ]
    if qdir:
        B += ["      Read (R, %d, V);" % variables["Q_DIR"].bits,
              "      Q_DIR := To_Q_DIR (V);"]
    B += [
        "      Read (R, %d, V);" % lbits,
        "      L_PACKET := To_L_PACKET (V);",
        "   end Decode_Header;",
        "",
        "   procedure Encode_Header (W         : in out Writer;",
        "                            NID       : Unsigned_64;",
    ]
    if qdir:
        B.append("                            Q_DIR     : Unsigned_64;")
    B += [
        "                            Length_At : out Natural)",
        "   is",
        "   begin",
        "      Write (W, 8, NID);",
    ]
    if qdir:
        B.append("      Write (W, %d, Q_DIR);" % variables["Q_DIR"].bits)
    B += [
        "      Length_At := Position (W);",
        "      Write (W, %d, 0);" % lbits,
        "   end Encode_Header;",
        "",
        "   procedure Finish_Length (W         : in out Writer;",
        "                            Start     : Bit_Count;",
        "                            Length_At : Natural;",
        "                            Good      : in out Boolean)",
        "   is",
        "   begin",
        "      if Position (W) >= Start",
        "        and then Position (W) - Start <= %d" % lmax,
        "      then",
        "         Patch (W, Length_At, %d, Unsigned_64 (Position (W) - Start));"
        % lbits,
        "      else",
        "         Good := False;",
        "      end if;",
        "   end Finish_Length;",
        "",
        "end %s;" % pkg,
        "",
    ]
    return spec, "\n".join(B)


def gen_catalogue_spec(variables, packets):
    L = header("The catalogue of the packets, SUBSET-026 7.4.1.")
    L += [
        "--",
        "--  NID_PACKET of each direction to its kind; the name, clause and",
        "--  senders of every kind (7.4.1.1, 7.4.1.2, 7.3.3.10); a check",
        "--  that decodes a packet of any kind and validates its values",
        "--  (on the stack, the record is dropped); and Skip, which passes",
        "--  over any packet with the standard header of 7.3.3.2 by its",
        "--  L_PACKET, known or not.",
        "",
        "with ETCS_Bits; use ETCS_Bits;",
        "",
        "package ETCS_Catalogue",
        "  with SPARK_Mode => On",
        "is",
        "",
        "   type Direction_T is (Track_To_Train, Train_To_Track);",
        "",
        "   type Packet_Kind_T is",
    ]
    kinds = ["Unknown"] + [p.kind for p in packets]
    for i, k in enumerate(kinds):
        L.append("     %s%s%s" % ("(" if i == 0 else " ", k,
                                  "," if i < len(kinds) - 1 else ");"))
    L += [
        "",
        "   subtype Known_Kind_T is Packet_Kind_T",
        "     range %s .. %s;" % (packets[0].kind, packets[-1].kind),
        "",
        "   --  The kind of packet NID_PACKET = NID in this direction",
        "   function Kind (Direction : Direction_T; NID : Natural)",
        "     return Packet_Kind_T;",
        "",
    ]
    L.append("   NID_Of : constant array (Known_Kind_T) of Natural :=")
    for i, p in enumerate(packets):
        L.append("     %s%s => %d%s" % ("(" if i == 0 else " ", p.kind, p.nid,
                                        "," if i < len(packets) - 1 else ");"))
    L.append("")
    L.append("   Direction_Of : constant array (Known_Kind_T) of Direction_T"
             " :=")
    for i, p in enumerate(packets):
        L.append("     %s%s => %s%s" % ("(" if i == 0 else " ", p.kind,
                                        p.dir_ada,
                                        "," if i < len(packets) - 1 else ");"))
    L += ["",
          "   --  The packet starts with NID_PACKET, (Q_DIR,) L_PACKET",
          "   Has_Length : constant array (Known_Kind_T) of Boolean :="]
    for i, p in enumerate(packets):
        L.append("     %s%s => %s%s" % ("(" if i == 0 else " ", p.kind,
                                        "True" if p.has_length else "False",
                                        "," if i < len(packets) - 1 else ");"))
    L += [
        "",
        "   --  Bits of the standard header: NID_PACKET, Q_DIR (track to",
        "   --  train only), L_PACKET",
        "   Header_Bits : constant array (Direction_T) of Natural :=",
        "     (Track_To_Train => %d, Train_To_Track => %d);" % (
            8 + variables["Q_DIR"].bits + variables["L_PACKET"].bits,
            8 + variables["L_PACKET"].bits),
        "",
        "   --  The ERTMS/ETCS trackside devices of 7.3.3.10",
        "   type Sender_T is (Balise, Euroloop, RBC, RIU);",
        "   type Senders_T is array (Sender_T) of Boolean;",
        "",
        "   function Sent_By (Kind : Known_Kind_T) return Senders_T;",
        "",
        "   function Name (Kind : Known_Kind_T) return String;",
        "",
        "   --  The clause of SUBSET-026 that defines the packet",
        "   function Clause (Kind : Known_Kind_T) return String;",
        "",
        "   --  Decode the packet of this kind at the position of R into a",
        "   --  record on the stack, and drop it: OK when it decodes (see the",
        "   --  Decode of its package), Valid when it decodes and every",
        "   --  variable holds a value of 7.5, not a spare one (the Valid of",
        "   --  its package, SUBSET-026 3.16.1.1.1), in the version of the",
        "   --  M_VERSION code Version (7.5.1.79): of the table chapter 6",
        "   --  gives a variable in that version where it replaces 7.5, of",
        "   --  the table of the Sender's kind where it holds for some kinds",
        "   --  only (a balise by default)",
        "   procedure Check (Kind    : Known_Kind_T;",
        "                    Version : Natural;",
        "                    R       : in out Reader;",
        "                    OK      : out Boolean;",
        "                    Valid   : out Boolean;",
        "                    Sender  : Sender_T := Balise)",
        "     with Post => (if OK then not Failed (R))",
        "                  and then (if Valid then OK);",
        "",
        "   --  Pass over the packet at the position of R by its L_PACKET:",
        "   --  OK when its header is complete, L_PACKET is at least the",
        "   --  header and the packet is within the limit of R",
        "   procedure Skip (Direction : Direction_T;",
        "                   R         : in out Reader;",
        "                   OK        : out Boolean)",
        "     with Post => (if OK then not Failed (R));",
        "",
        "end ETCS_Catalogue;",
        "",
    ]
    return "\n".join(L)


def layout_groups(lang):
    """The versions with the same layouts in both directions, grouped:
    [(versions, {direction: ({nid: Packet}, listed)})]."""
    groups = []
    for v in OLD_VERSIONS:
        maps = {}
        for d in DIRECTION_ORDER:
            m = version_layouts(d, v, lang.packets, lang.old, lang.lists)
            maps[d] = (m, (d, v) in lang.lists)
        key = dict((d, (sorted((n, p.kind) for n, p in m.items()), listed))
                   for d, (m, listed) in maps.items())
        for g in groups:
            if g[2] == key:
                g[0].append(v)
                break
        else:
            groups.append(([v], maps, key))
    return [(vs, maps) for vs, maps, _ in groups]


def gen_layout_spec(lang):
    """The layouts by version in ETCS_Catalogue (spec lines)."""
    old = lang.old
    L = [""] + wrap_comment(
        "The layout of a packet in a system version (SUBSET-026 6.5.1.5,"
        " 6.5.2.3, which replace the packet lists 7.4.1.1, 7.4.1.2 and some"
        " packet tables for the versions before 3.0): the packet number is"
        " absent from the version, read in the layout of 4.0.0 (Current:"
        " the package of its Kind), or read in a layout of older versions"
        " (the package of the same name, a child of ETCS_Track_Packets or"
        " ETCS_Train_Packets). A layout decodes the raw values; their"
        " meaning in an older version is not translated here.", 3)
    L.append("   type Layout_T is")
    names = ["Not_In_Version", "Current"] + [p.kind for p in old]
    for i, k in enumerate(names):
        L.append("     %s%s%s" % ("(" if i == 0 else " ", k,
                                  "," if i < len(names) - 1 else ");"))
    L += ["",
          "   subtype Old_Layout_T is Layout_T",
          "     range %s .. %s;" % (old[0].kind, old[-1].kind),
          ""]
    L += wrap_comment(
        "The layout of packet NID in this direction in the system version"
        " of the M_VERSION code Version (7.5.1.79): %s by chapter 6;"
        " 3.0 and the codes 49 .. 63 by chapter 7, Current where Kind"
        " knows the packet; any other code Not_In_Version"
        % ", ".join("%s (%d)" % (v, VERSION_CODE[v]) for v in OLD_VERSIONS),
        3)
    L += ["   function Layout (Direction : Direction_T;",
          "                    NID       : Natural;",
          "                    Version   : Natural) return Layout_T;",
          "",
          "   NID_Of_Layout : constant array (Old_Layout_T) of Natural :="]
    for i, p in enumerate(old):
        L.append("     %s%s => %d%s" % ("(" if i == 0 else " ", p.kind, p.nid,
                                        "," if i < len(old) - 1 else ");"))
    L += ["",
          "   Direction_Of_Layout : constant array (Old_Layout_T)",
          "     of Direction_T :="]
    for i, p in enumerate(old):
        L.append("     %s%s => %s%s" % ("(" if i == 0 else " ", p.kind,
                                        p.dir_ada,
                                        "," if i < len(old) - 1 else ");"))
    L += ["",
          "   function Layout_Name (Layout : Old_Layout_T) return String;",
          "",
          "   --  The clause of chapter 6 that gives the layout",
          "   function Layout_Clause (Layout : Old_Layout_T) return String;",
          "",
          "   --  Check for a layout of older versions",
          "   procedure Check_Layout (Layout : Old_Layout_T;",
          "                           R      : in out Reader;",
          "                           OK     : out Boolean;",
          "                           Valid  : out Boolean)",
          "     with Post => (if OK then not Failed (R))",
          "                  and then (if Valid then OK);",
          ""]
    return L


def gen_layout_body(lang):
    """The layouts by version in ETCS_Catalogue (body lines)."""
    old = lang.old
    L = ["   ------------", "   -- Layout --", "   ------------", "",
         "   function Layout (Direction : Direction_T;",
         "                    NID       : Natural;",
         "                    Version   : Natural) return Layout_T",
         "   is",
         "   begin",
         "      case Version is"]
    for vs, maps in layout_groups(lang):
        L.append("         when %s =>" % " | ".join(
            "%d" % VERSION_CODE[v] for v in vs))
        L.append("            --  %s" % ", ".join(vs))
        L.append("            case Direction is")
        for d in DIRECTION_ORDER:
            m, listed = maps[d]
            L.append("               when %s =>" % DIRECTIONS[d][0])
            L.append("                  case NID is")
            olds = sorted((n, p) for n, p in m.items() if p.versions)
            for n, p in olds:
                L.append("                     when %d => return %s;"
                         % (n, p.kind))
            if listed:
                cur = sorted(n for n, p in m.items() if not p.versions)
                if cur:
                    line = "                     when"
                    for i, n in enumerate(cur):
                        piece = (" | %d" if i else " %d") % n
                        if len(line + piece) > MAX_LINE - 3:
                            L.append(line)
                            line = "                       " + piece
                        else:
                            line += piece
                    L.append(line + " =>")
                    L.append("                        return Current;")
                L.append("                     when others =>"
                         " return Not_In_Version;")
            else:
                L += ["                     when others =>",
                      "                        return (if Kind (Direction,"
                      " NID) = Unknown",
                      "                                then Not_In_Version"
                      " else Current);"]
            L.append("                  end case;")
        L.append("            end case;")
    L += ["         when 48 .. 63 =>",
          "            return (if Kind (Direction, NID) = Unknown",
          "                    then Not_In_Version else Current);",
          "         when others =>",
          "            return Not_In_Version;",
          "      end case;",
          "   end Layout;", ""]
    for fn, attr in (("Layout_Name", "name"), ("Layout_Clause", "clause")):
        L += ["   " + "-" * (len(fn) + 6), "   -- %s --" % fn,
              "   " + "-" * (len(fn) + 6), "",
              "   function %s (Layout : Old_Layout_T) return String is" % fn,
              "   begin", "      case Layout is"]
        for p in old:
            L.append("         when %s =>" % p.kind)
            stmt(L, 12, "return %s;" % ada_string(getattr(p, attr)))
        L += ["      end case;", "   end %s;" % fn, ""]
    for p in old:
        L += [
            "   procedure Check_%s" % p.kind,
            "     (R : in out Reader; OK : out Boolean; Valid : out Boolean)",
            "     with Post => (if OK then not Failed (R))",
            "                  and then (if Valid then OK)",
            "   is",
            "      P : %s.Packet_T;" % p.package,
            "   begin",
            "      %s.Decode (R, P, OK);" % p.package,
            "      Valid := OK and then %s.Valid (P);" % p.package,
            "   end Check_%s;" % p.kind,
            "",
        ]
    L += ["   ------------------", "   -- Check_Layout --",
          "   ------------------", "",
          "   procedure Check_Layout (Layout : Old_Layout_T;",
          "                           R      : in out Reader;",
          "                           OK     : out Boolean;",
          "                           Valid  : out Boolean)",
          "   is",
          "   begin",
          "      case Layout is"]
    for p in old:
        L.append("         when %s => Check_%s (R, OK, Valid);"
                 % (p.kind, p.kind))
    L += ["      end case;", "   end Check_Layout;", ""]
    return L


def gen_catalogue_body(variables, packets):
    L = header("The catalogue of the packets, implementation.")
    L.append("")
    L.append("with Interfaces;")
    L.append("with ETCS_Variables;")
    for p in packets:
        L.append("with %s;" % p.package)
    L += ["", "package body ETCS_Catalogue", "  with SPARK_Mode => On", "is",
          "", "   ----------", "   -- Kind --", "   ----------", "",
          "   function Kind (Direction : Direction_T; NID : Natural)",
          "     return Packet_Kind_T",
          "   is",
          "   begin",
          "      case Direction is"]
    for d in DIRECTION_ORDER:
        dir_ada = DIRECTIONS[d][0]
        L.append("         when %s =>" % dir_ada)
        L.append("            case NID is")
        for p in packets:
            if p.direction == d:
                L.append("               when %d => return %s;"
                         % (p.nid, p.kind))
        L.append("               when others => return Unknown;")
        L.append("            end case;")
    L += ["      end case;", "   end Kind;", ""]
    # Sent_By
    L += ["   -------------", "   -- Sent_By --", "   -------------", "",
          "   function Sent_By (Kind : Known_Kind_T) return Senders_T is",
          "   begin", "      case Kind is"]
    for p in packets:
        vals = ", ".join("%s" % ("True" if s in p.sent_by else "False")
                         for s in SENDER_ORDER)
        L.append("         when %s =>" % p.kind)
        L.append("            return (%s);" % vals)
    L += ["      end case;", "   end Sent_By;", ""]
    for fn, attr in (("Name", "name"), ("Clause", "clause")):
        L += ["   " + "-" * (len(fn) + 6), "   -- %s --" % fn,
              "   " + "-" * (len(fn) + 6), "",
              "   function %s (Kind : Known_Kind_T) return String is" % fn,
              "   begin", "      case Kind is"]
        for p in packets:
            L.append("         when %s =>" % p.kind)
            stmt(L, 12, "return %s;" % ada_string(getattr(p, attr)))
        L += ["      end case;", "   end %s;" % fn, ""]
    # Check
    for p in packets:
        if p.versioned and uses_senders(p.nodes):
            L += [
                "   procedure Check_%s" % p.kind,
                "     (Version : Natural;",
                "      Sender  : ETCS_Variables.Sender_Kind_T;",
                "      R       : in out Reader;",
                "      OK      : out Boolean;",
                "      Valid   : out Boolean)",
            ]
        elif p.versioned:
            L += [
                "   procedure Check_%s" % p.kind,
                "     (Version : Natural;",
                "      R       : in out Reader;",
                "      OK      : out Boolean;",
                "      Valid   : out Boolean)",
            ]
        else:
            L += [
                "   procedure Check_%s" % p.kind,
                "     (R : in out Reader; OK : out Boolean;"
                " Valid : out Boolean)",
            ]
        L += [
            "     with Post => (if OK then not Failed (R))",
            "                  and then (if Valid then OK)",
            "   is",
            "      P : %s.Packet_T;" % p.package,
            "   begin",
            "      %s.Decode (R, P, OK);" % p.package,
            "      Valid := OK and then %s.Valid (P%s);"
            % (p.package, (", Version, Sender" if uses_senders(p.nodes)
                           else ", Version") if p.versioned else ""),
            "   end Check_%s;" % p.kind,
            "",
        ]
    L += ["   --  The sender as the tables of chapter 6 by sender name it",
          "   function Sender_Kind (S : Sender_T)",
          "     return ETCS_Variables.Sender_Kind_T is",
          "     (case S is",
          "         when Balise   => ETCS_Variables.From_Balise,",
          "         when Euroloop => ETCS_Variables.From_Euroloop,",
          "         when RBC      => ETCS_Variables.From_RBC,",
          "         when RIU      => ETCS_Variables.From_RIU);",
          ""]
    L += ["   -----------", "   -- Check --", "   -----------", "",
          "   procedure Check (Kind    : Known_Kind_T;",
          "                    Version : Natural;",
          "                    R       : in out Reader;",
          "                    OK      : out Boolean;",
          "                    Valid   : out Boolean;",
          "                    Sender  : Sender_T := Balise)",
          "   is",
          "   begin",
          "      case Kind is"]
    for p in packets:
        if p.versioned and uses_senders(p.nodes):
            L += ["         when %s =>" % p.kind,
                  "            Check_%s" % p.kind,
                  "              (Version, Sender_Kind (Sender), R, OK, Valid);"]
            continue
        stmt(L, 9, "when %s => Check_%s (%sR, OK, Valid);"
             % (p.kind, p.kind, "Version, " if p.versioned else ""))
    L += ["      end case;", "   end Check;", ""]
    lb = variables["L_PACKET"].bits
    qb = variables["Q_DIR"].bits
    L += [
        "   ----------",
        "   -- Skip --",
        "   ----------",
        "",
        "   procedure Skip (Direction : Direction_T;",
        "                   R         : in out Reader;",
        "                   OK        : out Boolean)",
        "   is",
        "      Start  : constant Natural := Position (R);",
        "      V      : Interfaces.Unsigned_64;",
        "      Length : Natural;",
        "   begin",
        "      Skip (R, 8);                   --  NID_PACKET",
        "      if Direction = Track_To_Train then",
        "         Skip (R, %d);                --  Q_DIR" % qb,
        "      end if;",
        "      Read (R, %d, V);               --  L_PACKET" % lb,
        "      Length := Natural (V);",
        "      OK := not Failed (R)",
        "        and then Length >= Header_Bits (Direction)",
        "        and then Length <= Limit (R) - Start;",
        "      if OK then",
        "         Seek (R, Start + Length);",
        "         OK := not Failed (R);",
        "      end if;",
        "   end Skip;",
        "",
        "end ETCS_Catalogue;",
        "",
    ]
    return "\n".join(L)



# ---------------------------------------------------------------------
#  Message catalogue
# ---------------------------------------------------------------------

def wrap_list(text, indent):
    """A comma separated text over lines of the maximum length."""
    pad = " " * indent
    out = []
    cur = ""
    for piece in text.split(", "):
        add = (cur + ", " + piece) if cur else piece
        if cur and len(pad + add) + 1 > MAX_LINE:
            out.append(pad + cur + ",")
            cur = piece
        else:
            cur = add
    out.append(pad + cur)
    return out


def gen_messages_spec(variables, messages):
    if not messages:
        fail("no messages described")
    L = header("The catalogue of the radio messages, SUBSET-026 8.5 to 8.7.")
    L += [
        "--",
        "--  NID_MESSAGE of each direction to its kind (8.5.2, 8.5.3); for",
        "--  every message its variables in the order of 8.4.4.6.1 /",
        "--  8.4.4.7.1 and of its table (the header included), and the rules",
        "--  for its packets: the mandatory ones in their order (8.4.1.2),",
        "--  then the optional ones of 8.4.4.4, which may come in any order",
        "--  (8.4.1.3); a rule may allow several instances (8.4.1.4.1 to",
        "--  8.4.1.4.5, 8.4.1.5.1) or only some senders (message 24).",
        "--  ETCS_Message parses a message against these rules.",
        "",
        "with ETCS_Catalogue; use ETCS_Catalogue;",
        "with ETCS_Variables; use ETCS_Variables;",
        "",
        "package ETCS_Message_Catalogue",
        "  with SPARK_Mode => On",
        "is",
        "",
        "   type Message_Kind_T is",
    ]
    kinds = ["Unknown"] + [m.kind for m in messages]
    for i, k in enumerate(kinds):
        L.append("     %s%s%s" % ("(" if i == 0 else " ", k,
                                  "," if i < len(kinds) - 1 else ");"))
    L += [
        "",
        "   subtype Known_Message_T is Message_Kind_T",
        "     range %s .. %s;" % (messages[0].kind, messages[-1].kind),
        "",
        "   --  The kind of message NID_MESSAGE = NID in this direction",
        "   function Kind (Direction : Direction_T; NID : Natural)",
        "     return Message_Kind_T;",
        "",
        "   function Name (Kind : Known_Message_T) return String;",
        "   function Clause (Kind : Known_Message_T) return String;",
        "",
        "   --  8.5.2 \"Transmitted to\", 8.5.3 \"Transmitted by\"",
        "   function Sent_By (Kind : Known_Message_T) return Senders_T;",
        "",
    ]
    last = len(messages) - 1
    L.append("   NID_Of : constant array (Known_Message_T) of Natural :=")
    for i, m in enumerate(messages):
        L.append("     %s%s => %d%s" % ("(" if i == 0 else " ", m.kind, m.nid,
                                        "," if i < last else ");"))
    L.append("")
    L.append("   Direction_Of : constant array (Known_Message_T)"
             " of Direction_T :=")
    for i, m in enumerate(messages):
        L.append("     %s%s => %s%s" % ("(" if i == 0 else " ", m.kind,
                                        m.dir_ada,
                                        "," if i < last else ");"))
    L += [
        "",
        "   --  8.5.2, 8.5.3 \"Invariant\": the message keeps its format in",
        "   --  every system version (the version-invariant messages of",
        "   --  8.5.1). Nothing reads it yet: what reads it comes with the",
        "   --  translation of the messages of an RBC of another system",
        "   --  version (chapter 6)",
        "   Invariant : constant array (Known_Message_T) of Boolean :=",
    ]
    for i, m in enumerate(messages):
        L.append("     %s%s => %s%s" % ("(" if i == 0 else " ", m.kind,
                                        "True" if m.invariant else "False",
                                        "," if i < last else ");"))
    max_fields = max(len(m.fields) for m in messages)
    max_rules = max(max(len(m.rules) for m in messages), 1)
    L += [
        "",
        "   --  The variables of a message, header included",
        "   Max_Fields : constant := %d;" % max_fields,
        "   subtype Field_Count_T is Natural range 0 .. Max_Fields;",
        "   subtype Field_Index_T is Positive range 1 .. Max_Fields;",
        "   type Field_Array is array (Field_Index_T) of Variable_T;",
        "",
        "   Field_Count : constant array (Known_Message_T) of Field_Count_T"
        " :=",
    ]
    for i, m in enumerate(messages):
        L.append("     %s%s => %d%s" % ("(" if i == 0 else " ", m.kind,
                                        len(m.fields),
                                        "," if i < last else ");"))
    L += ["", "   Fields : constant array (Known_Message_T) of Field_Array :="]
    for i, m in enumerate(messages):
        names = [v.name for v, _ in m.fields]
        items = ["%d => %s" % (j + 1, n) for j, n in enumerate(names)]
        if len(names) < max_fields:
            items.append("others => NID_MESSAGE")
        L.append("     %s%s =>" % ("(" if i == 0 else " ", m.kind))
        text = "(" + ", ".join(items) + ")" + ("," if i < last else ");")
        L += wrap_list(text, 8)
    total = sum(len(m.rules) for m in messages)
    L += [
        "",
        "   --  A packet of a message: NID_PACKET First, or Second (the",
        "   --  \"one_of\" of the position report, packet 0 or 1; Second =",
        "   --  First otherwise)",
        "   type Packet_NID_T is range 0 .. 255;",
        "   type Rule_T is record",
        "      First, Second : Packet_NID_T;",
        "      Optional      : Boolean;",
        "      Repeat        : Boolean;    -- several instances allowed",
        "      From          : Senders_T;  -- the senders it may come from",
        "   end record;",
        "",
        "   --  The rules of all messages, one after the other: those of",
        "   --  message K are Rules (First_Rule (K) .. First_Rule (K) +",
        "   --  Rule_Count (K) - 1)",
        "   Total_Rules : constant := %d;" % max(total, 1),
        "   subtype Rule_Index_T is Positive range 1 .. Total_Rules;",
        "   subtype Rule_Count_T is Natural range 0 .. Total_Rules;",
        "",
        "   First_Rule : constant array (Known_Message_T) of Rule_Index_T :=",
    ]
    first = 1
    firsts = []
    for m in messages:
        firsts.append(min(first, max(total, 1)))
        first += len(m.rules)
    for i, m in enumerate(messages):
        L.append("     %s%s => %d%s" % ("(" if i == 0 else " ", m.kind,
                                        firsts[i],
                                        "," if i < last else ");"))
    L += ["", "   Rule_Count : constant array (Known_Message_T) of Rule_Count_T"
          " :="]
    for i, m in enumerate(messages):
        L.append("     %s%s => %d%s" % ("(" if i == 0 else " ", m.kind,
                                        len(m.rules),
                                        "," if i < last else ");"))
    L += ["", "   Rules : constant array (Rule_Index_T) of Rule_T :="]
    n = 0
    if total == 0:
        L.append("     (1 => (0, 0, True, False, (others => False)));")
    for m in messages:
        for j, (nids, optional, repeat, senders) in enumerate(m.rules):
            n += 1
            frm = ", ".join("True" if x in senders else "False"
                            for x in SENDER_ORDER)
            if j == 0:
                L += wrap_comment("%s, message %d" % (m.kind, m.nid), 6)
            L.append("     %s%d => (%d, %d, %s, %s, (%s))%s" % (
                "(" if n == 1 else " ", n, nids[0], nids[-1],
                "True" if optional else "False",
                "True" if repeat else "False", frm,
                "," if n < total else ");"))
    L += ["", "end ETCS_Message_Catalogue;", ""]
    return "\n".join(L)


def message_absent(lang, d, v):
    """The messages of direction d that chapter 6 deletes in version v."""
    out = set()
    for nids, vs, dd, _ in lang.message_absent:
        if dd == d and v in vs:
            out |= set(nids)
    return out


def gen_message_layouts_spec(lang):
    """The message layouts by version in ETCS_Message_Catalogue (spec)."""
    old = lang.old_messages
    L = [""] + wrap_comment(
        "The layout of a message in a system version (SUBSET-026 6.5.1.6,"
        " 6.5.2.3, which replace some message tables of chapter 8 and"
        " delete some messages for the versions before 3.0): the message"
        " is absent from the version, read in the layout of 4.0.0 (Current:"
        " its Kind), or read in a layout of older versions, described by"
        " the arrays below as the messages of 4.0.0 are above.", 3)
    L.append("   type Message_Layout_T is")
    names = ["Not_In_Version", "Current"] + [m.kind for m in old]
    for i, k in enumerate(names):
        L.append("     %s%s%s" % ("(" if i == 0 else " ", k,
                                  "," if i < len(names) - 1 else ");"))
    L += ["",
          "   subtype Old_Message_T is Message_Layout_T",
          "     range %s .. %s;" % (old[0].kind, old[-1].kind),
          ""]
    L += wrap_comment(
        "The layout of message NID in this direction in the system version"
        " of the M_VERSION code Version (7.5.1.79): %s by chapter 6; 3.0"
        " and the codes 49 .. 63 by chapter 8, Current where Kind knows"
        " the message; any other code Not_In_Version"
        % ", ".join("%s (%d)" % (v, VERSION_CODE[v]) for v in OLD_VERSIONS),
        3)
    L += ["   function Message_Layout (Direction : Direction_T;",
          "                            NID       : Natural;",
          "                            Version   : Natural)",
          "     return Message_Layout_T;",
          "",
          "   function Layout_Name (Layout : Old_Message_T) return String;",
          "   function Layout_Clause (Layout : Old_Message_T) return String;",
          ""]
    last = len(old) - 1

    def table(name, typ, value):
        rows = ["   %s : constant array (Old_Message_T) of %s :=" % (name, typ)]
        for i, m in enumerate(old):
            rows.append("     %s%s => %s%s" % ("(" if i == 0 else " ", m.kind,
                                             value(m),
                                             "," if i < last else ");"))
        return rows
    L += table("Layout_NID", "Natural", lambda m: "%d" % m.nid) + [""]
    L += table("Layout_Direction", "Direction_T", lambda m: m.dir_ada) + [""]
    L += table("Layout_Sent_By", "Senders_T", lambda m: "(%s)" % ", ".join(
        "True" if x in m.sent_by else "False" for x in SENDER_ORDER)) + [""]
    if max(len(m.fields) for m in old) > lang.max_fields:
        fail("an old message has more fields than Max_Fields")
    L += table("Layout_Field_Count", "Field_Count_T",
               lambda m: "%d" % len(m.fields)) + [""]
    L.append("   Layout_Fields : constant array (Old_Message_T) of Field_Array"
             " :=")
    for i, m in enumerate(old):
        names = [v.name for v, _ in m.fields]
        items = ["%d => %s" % (j + 1, n) for j, n in enumerate(names)]
        if len(names) < lang.max_fields:
            items.append("others => NID_MESSAGE")
        L.append("     %s%s =>" % ("(" if i == 0 else " ", m.kind))
        text = "(" + ", ".join(items) + ")" + ("," if i < last else ");")
        L += wrap_list(text, 8)
    total = sum(len(m.rules) for m in old)
    L += ["",
          "   --  The rules of the packets of the layouts, as Rules above:",
          "   --  those of layout K are Layout_Rules (Layout_First_Rule (K)",
          "   --  .. Layout_First_Rule (K) + Layout_Rule_Count (K) - 1)",
          "   Total_Layout_Rules : constant := %d;" % max(total, 1),
          "   subtype Layout_Rule_Index_T is Positive",
          "     range 1 .. Total_Layout_Rules;",
          "   subtype Layout_Rule_Count_T is Natural",
          "     range 0 .. Total_Layout_Rules;",
          ""]
    firsts, first = {}, 1
    for m in old:
        firsts[m.kind] = min(first, max(total, 1))
        first += len(m.rules)
    L += table("Layout_First_Rule", "Layout_Rule_Index_T",
               lambda m: "%d" % firsts[m.kind]) + [""]
    L += table("Layout_Rule_Count", "Layout_Rule_Count_T",
               lambda m: "%d" % len(m.rules)) + [""]
    L.append("   Layout_Rules : constant array (Layout_Rule_Index_T) of Rule_T"
             " :=")
    n = 0
    if total == 0:
        L.append("     (1 => (0, 0, True, False, (others => False)));")
    for m in old:
        for j, (nids, optional, repeat, senders) in enumerate(m.rules):
            n += 1
            frm = ", ".join("True" if x in senders else "False"
                            for x in SENDER_ORDER)
            if j == 0:
                L += wrap_comment("%s, message %d" % (m.kind, m.nid), 6)
            L.append("     %s%d => (%d, %d, %s, %s, (%s))%s" % (
                "(" if n == 1 else " ", n, nids[0], nids[-1],
                "True" if optional else "False",
                "True" if repeat else "False", frm,
                "," if n < total else ");"))
    L.append("")
    return L


def gen_message_layouts_body(lang):
    """The message layouts by version in ETCS_Message_Catalogue (body)."""
    old = lang.old_messages
    L = ["   --------------------", "   -- Message_Layout --",
         "   --------------------", "",
         "   function Message_Layout (Direction : Direction_T;",
         "                            NID       : Natural;",
         "                            Version   : Natural)",
         "     return Message_Layout_T",
         "   is",
         "   begin",
         "      case Version is"]
    groups = []
    for v in OLD_VERSIONS:
        key = tuple((d, tuple(sorted((m.nid, m.kind) for m in old
                                     if m.direction == d and v in m.versions)),
                     tuple(sorted(message_absent(lang, d, v))))
                    for d in DIRECTION_ORDER)
        for g in groups:
            if g[1] == key:
                g[0].append(v)
                break
        else:
            groups.append(([v], key))
    for vs, key in groups:
        L.append("         when %s =>" % " | ".join(
            "%d" % VERSION_CODE[v] for v in vs))
        L.append("            --  %s" % ", ".join(vs))
        L.append("            case Direction is")
        for d, olds, absent in key:
            L.append("               when %s =>" % DIRECTIONS[d][0])
            L.append("                  case NID is")
            for nid, kind in olds:
                L.append("                     when %d => return %s;"
                         % (nid, kind))
            if absent:
                L.append("                     when %s =>" % " | ".join(
                    "%d" % n for n in absent))
                L.append("                        return Not_In_Version;")
            L += ["                     when others =>",
                  "                        return (if Kind (Direction, NID)",
                  "                                  = Message_Kind_T'(Unknown)",
                  "                                then Not_In_Version"
                  " else Current);",
                  "                  end case;"]
        L.append("            end case;")
    L += ["         when 48 .. 63 =>",
          "            return (if Kind (Direction, NID) = Message_Kind_T'(Unknown)",
          "                    then Not_In_Version else Current);",
          "         when others =>",
          "            return Not_In_Version;",
          "      end case;",
          "   end Message_Layout;", ""]
    for fn, attr in (("Layout_Name", "name"), ("Layout_Clause", "clause")):
        L += ["   " + "-" * (len(fn) + 6), "   -- %s --" % fn,
              "   " + "-" * (len(fn) + 6), "",
              "   function %s (Layout : Old_Message_T) return String is" % fn,
              "   begin", "      case Layout is"]
        for m in old:
            L.append("         when %s =>" % m.kind)
            stmt(L, 12, "return %s;" % ada_string(getattr(m, attr)))
        L += ["      end case;", "   end %s;" % fn, ""]
    return L


def gen_messages_body(messages):
    L = header("The catalogue of the radio messages, implementation.")
    L += ["", "package body ETCS_Message_Catalogue", "  with SPARK_Mode => On",
          "is", "",
          "   ----------", "   -- Kind --", "   ----------", "",
          "   function Kind (Direction : Direction_T; NID : Natural)",
          "     return Message_Kind_T",
          "   is",
          "   begin",
          "      case Direction is"]
    for d in DIRECTION_ORDER:
        L.append("         when %s =>" % DIRECTIONS[d][0])
        L.append("            case NID is")
        for m in messages:
            if m.direction == d:
                L.append("               when %d => return %s;"
                         % (m.nid, m.kind))
        L.append("               when others => return Unknown;")
        L.append("            end case;")
    L += ["      end case;", "   end Kind;", ""]
    for fn, attr in (("Name", "name"), ("Clause", "clause")):
        L += ["   " + "-" * (len(fn) + 6), "   -- %s --" % fn,
              "   " + "-" * (len(fn) + 6), "",
              "   function %s (Kind : Known_Message_T) return String is" % fn,
              "   begin", "      case Kind is"]
        for m in messages:
            L.append("         when %s =>" % m.kind)
            stmt(L, 12, "return %s;" % ada_string(getattr(m, attr)))
        L += ["      end case;", "   end %s;" % fn, ""]
    L += ["   -------------", "   -- Sent_By --", "   -------------", "",
          "   function Sent_By (Kind : Known_Message_T) return Senders_T is",
          "   begin", "      case Kind is"]
    for m in messages:
        vals = ", ".join("True" if x in m.sent_by else "False"
                         for x in SENDER_ORDER)
        L.append("         when %s =>" % m.kind)
        L.append("            return (%s);" % vals)
    L += ["      end case;", "   end Sent_By;", "",
          "end ETCS_Message_Catalogue;", ""]
    return "\n".join(L)


# ---------------------------------------------------------------------
#  Test helper (host only): random packets and round trips
# ---------------------------------------------------------------------

def gen_random_spec(packets, conds, loops, old=()):
    L = header("Random valid packets and round trips, for evc_test.")
    L += [
        "--",
        "--  Host only (test/src): not SPARK, not in the on-board. For every",
        "--  packet of the catalogue: fill a record with valid values chosen",
        "--  by mode (the smallest, the largest, random ones: min .. max and",
        "--  the special values of each variable), loops by count mode,",
        "--  every Has_ flag by its condition; encode, decode, compare. The",
        "--  conditions and loops met are recorded for the coverage checks.",
        "",
        "with Interfaces;",
        "with ETCS_Bits;",
        "with ETCS_Catalogue;",
        "",
        "package ETCS_Language_Random is",
        "",
        "   type Value_Mode_T is (Min_Values, Max_Values, Random_Values);",
        "   --  Loops: no item, one item, the maximum for the outermost",
        "   --  loops (one item for the nested ones), a random count",
        "   type Count_Mode_T is (No_Items, One_Item, Max_Items, Random_Items);",
        "",
        "   type Result_T is",
        "     (Passed,          -- decoded equals encoded",
        "      Too_Long,        -- more than L_PACKET or the writer can hold",
        "      Encode_Failed,",
        "      Decode_Failed,",
        "      Length_Differs,  -- decoded length is not the encoded length",
        "      Record_Differs,",
        "      Not_Valid);      -- the decoded packet holds a spare value",
        "",
        "   procedure Reset (Seed : Interfaces.Unsigned_32);",
        "",
        "   --  Fill, encode, decode and compare one packet of Kind",
        "   procedure Round_Trip (Kind   : ETCS_Catalogue.Known_Kind_T;",
        "                         Values : Value_Mode_T;",
        "                         Counts : Count_Mode_T;",
        "                         Result : out Result_T;",
        "                         Bits   : out Natural);",
        "",
        "   --  Append a filled packet of Kind to W",
        "   procedure Write_Random (Kind   : ETCS_Catalogue.Known_Kind_T;",
        "                           Values : Value_Mode_T;",
        "                           Counts : Count_Mode_T;",
        "                           W      : in out ETCS_Bits.Writer;",
        "                           OK     : out Boolean);",
        "",
    ] + ([
        "   --  The same for a layout of older system versions",
        "   procedure Round_Trip_Layout",
        "     (Layout : ETCS_Catalogue.Old_Layout_T;",
        "      Values : Value_Mode_T;",
        "      Counts : Count_Mode_T;",
        "      Result : out Result_T;",
        "      Bits   : out Natural);",
        "",
    ] if old else []) + [
        "   Condition_Count : constant := %d;" % max(len(conds), 1),
        "   function Condition_Name (C : Positive) return String;",
        "   --  The condition was met holding (Value True) or not",
        "   function Condition_Seen (C : Positive; Value : Boolean)"
        " return Boolean;",
        "",
        "   type Items_T is (None, One, Maximum);",
        "   Loop_Count : constant := %d;" % max(len(loops), 1),
        "   function Loop_Name (L : Positive) return String;",
        "   --  1 for a loop of the packet, 2 for a loop in a loop, ...",
        "   function Loop_Depth (L : Positive) return Positive;",
        "   function Loop_Seen (L : Positive; Items : Items_T)"
        " return Boolean;",
        "",
        "   procedure Clear_Coverage;",
        "",
        "end ETCS_Language_Random;",
        "",
    ]
    return "\n".join(L)


def gen_random_body(variables, packets, conds, loops, old=()):
    current = packets
    packets = list(packets) + list(old)
    L = header("Random valid packets and round trips, implementation.")
    L += ["", "with ETCS_Variables; use ETCS_Variables;"]
    for p in packets:
        L.append("with %s;" % p.package)
    L += [
        "",
        "package body ETCS_Language_Random is",
        "",
        "   pragma Warnings (Off, \"formal parameter \"\"P\"\" is not referenced\");",
        "",
        "   use Interfaces;",
        "   use ETCS_Bits;",
        "",
    ]
    for p in packets:
        L.append("   package %s_Pkg renames %s;" % (p.kind, p.package))
    L += [
        "",
        "   State      : Unsigned_32 := 1;",
        "   Value_Mode : Value_Mode_T := Random_Values;",
        "   Count_Mode : Count_Mode_T := Random_Items;",
        "",
        "   type Seen_T is array (Boolean) of Boolean;",
        "   Conditions : array (1 .. Condition_Count) of Seen_T :=",
        "     (others => (others => False));",
        "   type Loop_Seen_T is array (Items_T) of Boolean;",
        "   Loops : array (1 .. Loop_Count) of Loop_Seen_T :=",
        "     (others => (others => False));",
        "",
        "   function Next return Unsigned_32 is",
        "   begin",
        "      State := State xor Shift_Left (State, 13);",
        "      State := State xor Shift_Right (State, 17);",
        "      State := State xor Shift_Left (State, 5);",
        "      return State;",
        "   end Next;",
        "",
        "   --  Uniform in Low .. High",
        "   function Uniform (Low, High : Unsigned_64) return Unsigned_64 is",
        "      R : constant Unsigned_64 :=",
        "        Shift_Left (Unsigned_64 (Next), 32) or Unsigned_64 (Next);",
        "   begin",
        "      if High - Low = Unsigned_64'Last then",
        "         return R;",
        "      end if;",
        "      return Low + R mod (High - Low + 1);",
        "   end Uniform;",
        "",
        "   procedure Reset (Seed : Unsigned_32) is",
        "   begin",
        "      State := (if Seed = 0 then 1 else Seed);",
        "   end Reset;",
        "",
        "   procedure Clear_Coverage is",
        "   begin",
        "      Conditions := (others => (others => False));",
        "      Loops := (others => (others => False));",
        "   end Clear_Coverage;",
        "",
        "   procedure Cover (C : Natural; Value : Boolean) is",
        "   begin",
        "      Conditions (C + 1) (Value) := True;",
        "   end Cover;",
        "",
        "   function Condition_Seen (C : Positive; Value : Boolean)"
        " return Boolean",
        "   is (Conditions (C) (Value));",
        "",
        "   function Loop_Seen (L : Positive; Items : Items_T) return Boolean",
        "   is (Loops (L) (Items));",
        "",
        "   --  The count of the loop Id (0 based) of maximum Max at Depth",
        "   function Count (Max : Natural; Depth : Positive; Id : Natural)",
        "     return Unsigned_64",
        "   is",
        "      N : Natural;",
        "   begin",
        "      case Count_Mode is",
        "         when No_Items => N := 0;",
        "         when One_Item => N := 1;",
        "         when Max_Items => N := (if Depth = 1 then Max else 1);",
        "         when Random_Items =>",
        "            case Uniform (1, 10) is",
        "               when 1 .. 3 => N := 0;",
        "               when 4 .. 6 => N := 1;",
        "               when 7 => N := (if Depth = 1 then Max else 2);",
        "               when others =>",
        "                  N := Natural (Uniform (0, Unsigned_64",
        "                    (Natural'Min (Max, (if Depth = 1 then 8 else 3)))));",
        "            end case;",
        "      end case;",
        "      N := Natural'Min (N, Max);",
        "      Loops (Id + 1) ((if N = 0 then None elsif N = Max then Maximum",
        "                       elsif N = 1 then One else One)) := True;",
        "      return Unsigned_64 (N);",
        "   end Count;",
        "",
        "   --  A length in bits for raw data",
        "   function Raw_Count (Max : Natural) return Unsigned_64 is",
        "     (case Count_Mode is",
        "         when No_Items => 0,",
        "         when One_Item => 1,",
        "         when Max_Items => Unsigned_64 (Max),",
        "         when Random_Items => Uniform (0, Unsigned_64 (Max)));",
        "",
        "   procedure Random_Bits (Data : out Byte_Array; Bits : Natural) is",
        "   begin",
        "      Data := (others => 0);",
        "      for I in 0 .. Bits - 1 loop",
        "         if Uniform (0, 1) = 1 then",
        "            Data (Data'First + I / 8) := Data (Data'First + I / 8)",
        "              or Shift_Left (1, 7 - I mod 8);",
        "         end if;",
        "      end loop;",
        "   end Random_Bits;",
        "",
        "   type U64_Array is array (Positive range <>) of Unsigned_64;",
        "",
        "   --  A code of Low .. High or of Specials, by the value mode",
        "   function Choose (Low, High : Unsigned_64; Specials : U64_Array)",
        "     return Unsigned_64",
        "   is",
        "   begin",
        "      if Specials'Length > 0 and then Value_Mode = Random_Values",
        "        and then Uniform (1, 5) = 1",
        "      then",
        "         return Specials (Specials'First + Natural (Uniform",
        "           (0, Unsigned_64 (Specials'Length - 1))));",
        "      end if;",
        "      case Value_Mode is",
        "         when Min_Values => return Low;",
        "         when Max_Values => return High;",
        "         when Random_Values =>",
        "            case Uniform (1, 10) is",
        "               when 1 => return Low;",
        "               when 2 => return High;",
        "               when others => return Uniform (Low, High);",
        "            end case;",
        "      end case;",
        "   end Choose;",
        "",
        "   --  A code of a signed variable of Bits bits in Low .. High",
        "   function Choose_Signed (Low, High : Long_Long_Integer;",
        "                           Bits      : Positive) return Unsigned_64",
        "   is",
        "      X : constant Long_Long_Integer :=",
        "        (case Value_Mode is",
        "            when Min_Values => Low,",
        "            when Max_Values => High,",
        "            when Random_Values =>",
        "              Low + Long_Long_Integer",
        "                      (Uniform (0, Unsigned_64 (High - Low))));",
        "   begin",
        "      return (if X < 0 then Unsigned_64 (X + 2 ** Bits)",
        "              else Unsigned_64 (X));",
        "   end Choose_Signed;",
        "",
        "   --  A code of Low .. High or of Specials that is not a spare value",
        "   --  of Var (Low and High are valid): Choose until valid",
        "   function Choose_Valid (Var       : Variable_T;",
        "                          Low, High : Unsigned_64;",
        "                          Specials  : U64_Array) return Unsigned_64",
        "   is",
        "      X : Unsigned_64;",
        "   begin",
        "      for Try in 1 .. 100 loop",
        "         X := Choose (Low, High, Specials);",
        "         if Valid_Code (Var, X) then",
        "            return X;",
        "         end if;",
        "      end loop;",
        "      return Low;",
        "   end Choose_Valid;",
        "",
        "   --  A binary coded decimal number of N_Digits digits, left adjusted",
        "   --  and filled with F: 0 (the smallest), Highest (the largest",
        "   --  valid) or a random count of random digits (none when",
        "   --  All_F, FF...F, is valid)",
        "   function Choose_BCD (N_Digits : Positive;",
        "                        Highest  : Unsigned_64;",
        "                        All_F    : Boolean) return Unsigned_64",
        "   is",
        "      X     : Unsigned_64 := 0;",
        "      Count : Natural;",
        "   begin",
        "      case Value_Mode is",
        "         when Min_Values => return 0;",
        "         when Max_Values => return Highest;",
        "         when Random_Values =>",
        "            Count := Natural (Uniform",
        "              ((if All_F then 0 else 1), Unsigned_64 (N_Digits)));",
        "            for I in 1 .. N_Digits loop",
        "               X := Shift_Left (X, 4)",
        "                 or (if I <= Count then Uniform (0, 9) else 15);",
        "            end loop;",
        "            return X;",
        "      end case;",
        "   end Choose_BCD;",
        "",
        "   --  A valid code of the variable, by the value mode",
        "   function Pick (Var : Variable_T) return Unsigned_64 is",
        "   begin",
        "      case Var is",
    ]
    for n, v in variables.items():
        specials = sorted(set(x for x, _ in v.special
                              if not v.min <= x <= v.max)
                          | v.interesting)
        L.append("         when %s =>" % n)
        if v.bcd:
            stmt(L, 12, "return Choose_BCD (%d, %d, %s);"
                 % (v.digits, v.highest_valid(),
                    "True" if v.is_valid((1 << v.bits) - 1) else "False"))
        elif v.spare:
            if specials:
                sp = "(%s)" % ", ".join("%d => %d" % (i + 1, x)
                                         for i, x in enumerate(specials))
            else:
                sp = "(1 .. 0 => 0)"
            stmt(L, 12, "return Choose_Valid (%s, %d, %d, %s);"
                 % (n, v.lowest_valid(), v.highest_valid(), sp))
        elif v.signed:
            stmt(L, 12, "return Choose_Signed (%d, %d, %d);"
                 % (v.min, v.max, v.bits))
        else:
            if specials:
                sp = "(%s)" % ", ".join("%d => %d" % (i + 1, x)
                                         for i, x in enumerate(specials))
            else:
                sp = "(1 .. 0 => 0)"
            stmt(L, 12, "return Choose (%d, %d, %s);" % (v.min, v.max, sp))
    L += [
        "      end case;",
        "   end Pick;",
        "",
    ]
    # a valid code by the table of an older version, for the layouts
    # whose versions it holds
    picked = set(table_of(p, x).name for p in packets
                 for x in read_variables(p.nodes)
                 if table_of(p, x) is not None)
    for n, v in variables.items():
        for t in getattr(v, "tables", []):
            if t.name not in picked:
                continue
            L.append("   --  A valid code of %s by the table of %s"
                     % (n, t.clause))
            L += ["   function Pick_%s return Unsigned_64 is" % t.name]
            if t.bcd:
                L += ["   begin"]
                stmt(L, 6, "return Choose_BCD (%d, %d, %s);"
                     % (t.digits, t.highest_valid(),
                        "True" if t.is_valid((1 << t.bits) - 1)
                        else "False"))
            else:
                specials = sorted(set(x for x, _ in t.special
                                      if not t.min <= x <= t.max)
                                  | t.interesting)
                sp = ("(%s)" % ", ".join("%d => %d" % (i + 1, x)
                                         for i, x in enumerate(specials))
                      if specials else "(1 .. 0 => 0)")
                L += ["      X : Unsigned_64;", "   begin",
                      "      for Try in 1 .. 100 loop"]
                stmt(L, 9, "X := Choose (%d, %d, %s);"
                     % (t.lowest_valid(), t.highest_valid(), sp))
                L += ["         if Is_Valid_%s (To_%s (X)) then" % (t.suffix, n),
                      "            return X;", "         end if;",
                      "      end loop;"]
                stmt(L, 6, "return %d;" % t.lowest_valid())
            L += ["   end Pick_%s;" % t.name, ""]
    # Fill procedures
    for p in packets:
        f = Emitter(p, "fill")
        body = []
        f.emit(p.nodes, body, 6)
        L += [
            "   procedure Fill_%s (P : out %s_Pkg.Packet_T) is"
            % (p.kind, p.kind),
            "   begin",
            "      P := (others => <>);",
        ]
        L += body
        L += ["   end Fill_%s;" % p.kind, ""]
    # generic round trip
    L += [
        "   generic",
        "      type Packet_T is private;",
        "      Has_Length : Boolean;",
        "      with procedure Fill (P : out Packet_T);",
        "      with procedure Encode (P  : Packet_T;",
        "                             W  : in out Writer;",
        "                             OK : out Boolean);",
        "      with procedure Decode (R  : in out Reader;",
        "                             P  : out Packet_T;",
        "                             OK : out Boolean);",
        "      with function Length (P : Packet_T) return Natural;",
        "      with procedure Set_Length (P : in out Packet_T; L : Natural);",
        "      with function Valid (P : Packet_T) return Boolean;",
        "   procedure Generic_Round_Trip (Result : out Result_T;",
        "                                 Bits   : out Natural);",
        "",
        "   procedure Generic_Round_Trip (Result : out Result_T;",
        "                                 Bits   : out Natural)",
        "   is",
        "      P, Q : Packet_T;",
        "      W    : Writer (Max_Bytes);",
        "      R    : Reader (Max_Bytes);",
        "      OK   : Boolean;",
        "   begin",
        "      Fill (P);",
        "      Encode (P, W, OK);",
        "      Bits := Position (W);",
        "      if not OK then",
        "         Result := (if Failed (W) or else Position (W) > %d"
        % variables["L_PACKET"].max,
        "                    then Too_Long else Encode_Failed);",
        "         return;",
        "      end if;",
        "      Load (R, Data (W), Position (W));",
        "      Decode (R, Q, OK);",
        "      if not OK then",
        "         Result := Decode_Failed;",
        "      elsif Position (R) /= Position (W)",
        "        or else (Has_Length and then Length (Q) /= Position (W))",
        "      then",
        "         Result := Length_Differs;",
        "      else",
        "         Set_Length (P, Length (Q));",
        "         Result := (if P /= Q then Record_Differs",
        "                    elsif not Valid (Q) then Not_Valid",
        "                    else Passed);",
        "      end if;",
        "   end Generic_Round_Trip;",
        "",
    ]
    for p in packets:
        k = p.kind
        pk = p.kind + "_Pkg"
        if p.has_length:
            L += [
                "   function Length_%s (P : %s.Packet_T)" % (k, pk),
                "     return Natural is (Natural (P.L_PACKET));",
                "   procedure Set_Length_%s" % k,
                "     (P : in out %s.Packet_T; L : Natural);" % pk,
                "   procedure Set_Length_%s" % k,
                "     (P : in out %s.Packet_T; L : Natural) is" % pk,
                "   begin",
                "      P.L_PACKET := L_PACKET_T (L);",
                "   end Set_Length_%s;" % k,
            ]
        else:
            L += [
                "   function Length_%s (P : %s.Packet_T)" % (k, pk),
                "     return Natural is (0);",
                "   procedure Set_Length_%s" % k,
                "     (P : in out %s.Packet_T; L : Natural) is null;" % pk,
            ]
        L += [
            "   procedure Round_Trip_%s is new Generic_Round_Trip" % k,
            "     (%s.Packet_T, %s, Fill_%s," % (
                pk, "True" if p.has_length else "False", k),
            "      %s.Encode, %s.Decode," % (pk, pk),
        ] + ([
            "      Length_%s, Set_Length_%s, %s.Valid);" % (k, k, pk),
        ] if len("      Length_%s, Set_Length_%s, %s.Valid);" % (k, k, pk))
            <= MAX_LINE else [
            "      Length_%s, Set_Length_%s," % (k, k),
            "      %s.Valid);" % pk,
        ]) + [
            "",
        ]
    L += [
        "   procedure Round_Trip (Kind   : ETCS_Catalogue.Known_Kind_T;",
        "                         Values : Value_Mode_T;",
        "                         Counts : Count_Mode_T;",
        "                         Result : out Result_T;",
        "                         Bits   : out Natural)",
        "   is",
        "      use ETCS_Catalogue;",
        "   begin",
        "      Value_Mode := Values;",
        "      Count_Mode := Counts;",
        "      case Kind is",
    ]
    for p in current:
        L.append("         when %s => Round_Trip_%s (Result, Bits);"
                 % (p.kind, p.kind))
    L += ["      end case;", "   end Round_Trip;", ""]
    L += [
        "   procedure Write_Random (Kind   : ETCS_Catalogue.Known_Kind_T;",
        "                           Values : Value_Mode_T;",
        "                           Counts : Count_Mode_T;",
        "                           W      : in out ETCS_Bits.Writer;",
        "                           OK     : out Boolean)",
        "   is",
        "      use ETCS_Catalogue;",
        "   begin",
        "      Value_Mode := Values;",
        "      Count_Mode := Counts;",
        "      case Kind is",
    ]
    for p in current:
        L += [
            "         when %s =>" % p.kind,
            "            declare",
            "               P : %s_Pkg.Packet_T;" % p.kind,
            "            begin",
            "               Fill_%s (P);" % p.kind,
            "               %s_Pkg.Encode (P, W, OK);" % p.kind,
            "            end;",
        ]
    L += ["      end case;", "   end Write_Random;", ""]
    if old:
        L += [
            "   procedure Round_Trip_Layout",
            "     (Layout : ETCS_Catalogue.Old_Layout_T;",
            "      Values : Value_Mode_T;",
            "      Counts : Count_Mode_T;",
            "      Result : out Result_T;",
            "      Bits   : out Natural)",
            "   is",
            "      use ETCS_Catalogue;",
            "   begin",
            "      Value_Mode := Values;",
            "      Count_Mode := Counts;",
            "      case Layout is",
        ]
        for p in old:
            L.append("         when %s => Round_Trip_%s (Result, Bits);"
                     % (p.kind, p.kind))
        L += ["      end case;", "   end Round_Trip_Layout;", ""]
    # names
    L += ["   function Condition_Name (C : Positive) return String is",
          "   begin",
          "      case C is"]
    for i, (p, n) in enumerate(conds):
        L.append("         when %d =>" % (i + 1))
        stmt(L, 12, "return %s;" % ada_string(
            "%s %s: if %s" % (p.kind, p.name, n.text)))
    L += ["         when others => return \"\";",
          "      end case;",
          "   end Condition_Name;", ""]
    L += ["   function Loop_Name (L : Positive) return String is",
          "   begin",
          "      case L is"]
    for i, (p, n) in enumerate(loops):
        L.append("         when %d =>" % (i + 1))
        stmt(L, 12, "return %s;" % ada_string(
            "%s %s: loop %s" % (p.kind, p.name, n.list)))
    L += ["         when others => return \"\";",
          "      end case;",
          "   end Loop_Name;", ""]
    L += ["   function Loop_Depth (L : Positive) return Positive is",
          "   begin",
          "      case L is"]
    for i, (p, n) in enumerate(loops):
        L.append("         when %d => return %d;" % (i + 1, n.depth))
    L += ["         when others => return 1;",
          "      end case;",
          "   end Loop_Depth;", ""]
    L += ["end ETCS_Language_Random;", ""]
    return "\n".join(L)


# ---------------------------------------------------------------------
#  Driver
# ---------------------------------------------------------------------

def generate(lang):
    """{path relative to the repository: text}"""
    variables, packets, messages = lang.variables, lang.packets, \
        lang.messages
    out = {}
    conds, loops = [], []
    for p in packets + lang.old:
        for n in p.conditions:
            n.fill_id = len(conds)
            conds.append((p, n))
        for n in p.loops:
            n.fill_id = len(loops)
            loops.append((p, n))
    out["evc/language/etcs_variables.ads"] = gen_variables(
        variables, {v.name for m in messages + lang.old_messages
                    for v, _ in m.fields})
    spec = gen_catalogue_spec(variables, packets)
    body = gen_catalogue_body(variables, packets)
    if lang.old:
        end = "end ETCS_Catalogue;\n"
        spec = spec[:-len(end)].rstrip("\n") + "\n" \
            + "\n".join(gen_layout_spec(lang)) + "\n" + end
        body = body[:-len(end)] + "\n".join(gen_layout_body(lang)) + "\n" \
            + end
        last = "with %s;\n" % packets[-1].package
        body = body.replace(last, last + "".join(
            "with %s;\n" % p.package for p in lang.old), 1)
    out["evc/language/etcs_catalogue.ads"] = spec
    out["evc/language/etcs_catalogue.adb"] = body
    for d in DIRECTION_ORDER:
        pkg = DIRECTIONS[d][1]
        spec, body = gen_parent(
            d, [p for p in packets if p.direction == d], variables)
        out["evc/language/%s.ads" % pkg.lower()] = spec
        out["evc/language/%s.adb" % pkg.lower()] = body
    for p in packets + lang.old:
        out["evc/language/%s.ads" % p.file_base] = gen_packet_spec(p)
        out["evc/language/%s.adb" % p.file_base] = gen_packet_body(p)
    spec = gen_messages_spec(variables, messages)
    body = gen_messages_body(messages)
    if lang.old_messages:
        end = "end ETCS_Message_Catalogue;\n"
        spec = spec[:-len(end)].rstrip("\n") + "\n" \
            + "\n".join(gen_message_layouts_spec(lang)) + "\n" + end
        body = body[:-len(end)] + "\n".join(
            gen_message_layouts_body(lang)) + "\n" + end
    out["evc/language/etcs_message_catalogue.ads"] = spec
    out["evc/language/etcs_message_catalogue.adb"] = body
    out["test/src/etcs_language_random.ads"] = gen_random_spec(
        packets, conds, loops, lang.old)
    out["test/src/etcs_language_random.adb"] = gen_random_body(
        variables, packets, conds, loops, lang.old)
    for name, text in out.items():
        check_line_lengths(name, text)
    return out


def generated_pattern(rel):
    """Paths the generator owns (stale ones are removed)."""
    base = os.path.basename(rel)
    return (rel.startswith("evc/language/")
            and (base == "etcs_variables.ads"
                 or base.startswith("etcs_catalogue.")
                 or base.startswith("etcs_message_catalogue.")
                 or base.startswith("etcs_track_packets")
                 or base.startswith("etcs_train_packets"))) \
        or rel in ("test/src/etcs_language_random.ads",
                   "test/src/etcs_language_random.adb")


def existing_generated():
    found = set()
    for d, prefix in ((LANG_DIR, "evc/language/"),
                      (TEST_DIR, "test/src/")):
        for f in os.listdir(d):
            rel = prefix + f
            if generated_pattern(rel):
                found.add(rel)
    return found


def stats(variables, packets, messages):
    print("variables: %d" % len(variables))
    for d in DIRECTION_ORDER:
        ms = [m for m in messages if m.direction == d]
        print("messages %s: %d" % (DIRECTIONS[d][3], len(ms)))
    for d in DIRECTION_ORDER:
        ps = [p for p in packets if p.direction == d]
        print("packets %s: %d" % (DIRECTIONS[d][3], len(ps)))
    print()
    print("%-10s %-50s %8s" % ("kind", "name", "bytes"))
    total = 0
    biggest = None
    for p in packets:
        size = p.record_size()
        total += size
        if biggest is None or size > biggest[0]:
            biggest = (size, p)
        print("%-10s %-50s %8d" % (p.kind, p.name[:50], size))
    print()
    print("record sizes (estimate, no padding): total %d bytes, largest %d"
          " (%s)" % (total, biggest[0], biggest[1].kind))
    print("decoding one packet on demand needs the largest record on the"
          " stack")


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--check", action="store_true",
                    help="fail if the checked in files differ")
    ap.add_argument("--stats", action="store_true",
                    help="print the sizes of the packet records")
    ap.add_argument("--toml", default=TOML_PATH)
    args = ap.parse_args()
    try:
        lang = load(args.toml)
        variables, packets, messages = lang.variables, lang.packets, \
            lang.messages
        out = generate(lang)
    except GenError as e:
        print("gen_language.py: " + str(e), file=sys.stderr)
        return 1
    if args.stats:
        stats(variables, packets, messages)
        return 0
    if args.check:
        # regenerate into a temporary directory and compare
        bad = 0
        with tempfile.TemporaryDirectory() as tmp:
            for rel, text in sorted(out.items()):
                path = os.path.join(tmp, rel)
                os.makedirs(os.path.dirname(path), exist_ok=True)
                with open(path, "w", encoding="utf-8", newline="\n") as f:
                    f.write(text)
            for rel in sorted(out):
                mine = os.path.join(REPO, rel)
                with open(os.path.join(tmp, rel), encoding="utf-8") as f:
                    fresh = f.read()
                if not os.path.exists(mine):
                    print("missing: " + rel)
                    bad += 1
                    continue
                with open(mine, encoding="utf-8") as f:
                    old = f.read()
                if old != fresh:
                    print("differs: " + rel)
                    for line in list(difflib.unified_diff(
                            old.split("\n"), fresh.split("\n"),
                            rel, "generated", lineterm=""))[:20]:
                        print("  " + line)
                    bad += 1
            for rel in sorted(existing_generated() - set(out)):
                print("stale: " + rel)
                bad += 1
        if bad:
            print("gen_language.py --check: %d file(s) differ; run"
                  " python3 %s" % (bad, GENERATOR))
            return 1
        print("gen_language.py --check: %d files up to date" % len(out))
        return 0
    for rel in sorted(existing_generated() - set(out)):
        os.remove(os.path.join(REPO, rel))
        print("removed " + rel)
    changed = 0
    for rel, text in sorted(out.items()):
        path = os.path.join(REPO, rel)
        old = None
        if os.path.exists(path):
            with open(path, encoding="utf-8") as f:
                old = f.read()
        if old != text:
            with open(path, "w", encoding="utf-8", newline="\n") as f:
                f.write(text)
            changed += 1
    print("gen_language.py: %d files, %d written" % (len(out), changed))
    return 0


if __name__ == "__main__":
    sys.exit(main())
