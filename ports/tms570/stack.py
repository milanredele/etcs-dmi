#!/usr/bin/env python3
"""Worst-case stack depth of the ETCS on-board on the TMS570 (stack.sh).

Reads what GCC writes next to each object of the cross build with
-fstack-usage -fcallgraph-info=su,da: the call graph of the unit (*.ci,
VCG text) with the frame of every subprogram it defines.  The frame GCC
reports is the whole frame of the subprogram on the target: the saved
registers, the locals, the temporaries of aggregates and copies and the
outgoing arguments; what the subprogram calls comes on top of it.

The depth of a subprogram is its frame plus the deepest of its callees;
the walk goes through every call GCC emitted, so an inlined call costs
nothing (it is in the caller's frame) and a call GCC adds (memcpy for a
block copy, a 64-bit division, the last chance handler of a failed
check) is counted.  Calls that leave the on-board go into the runtime;
those are measured from the disassembly of the runtime libraries
(libgnat.a, libgcc.a of the runtime given): every allocation of sp a
function makes (push, vpush, stmdb sp!, a store with a write-back to sp,
sub sp; addi sp on RISC-V) is summed into its frame, whatever the path;
its calls are its relocations, its jumps to another function of its
object (into the middle of one too, which counts as a call of it) and
its fall through into the next function of its section, and the same
walk applies.  Every instruction that writes sp or pc in a form the tool
does not read is kept with its function, and a reached function with
one fails the tool by name (read_disassembly; --selftest runs the
reading on lines of the real disassembly).

The analysis is sound only for a call graph without indirect calls,
without recursion and with every frame static.  The on-board has no
dispatching, no access to subprogram and no recursion: the tool fails
when it finds an indirect call (GCC's __indirect_call node; in the
runtime a blx or bx to a register other than lr, a load of pc, a jr or
jalr by a register other than ra or the auipc's of a call), a cycle, a
call to a symbol defined nowhere, an instruction of the runtime it does
not read, or a frame that is dynamic and not listed in DYNAMIC below
with a bound argued from the source.

Usage: stack.py --selftest
       stack.py --objdir DIR --rts DIR --objdump PATH [--budget BYTES]
                [--top N] [--path NAME ...]
                [--entry NAME ...] [--dynamic NAME=BYTES ...] [--indirect-ok]

--entry replaces the entry points (another program on the same tool, the
DMI's ports/dmi/stack.sh), --dynamic adds a bound to DYNAMIC, and
--indirect-ok lists an indirect call of the program's own code instead
of failing: what it calls is not counted (the report says so);
--object PATH names an object linked ahead of the runtime (the target's
memcpy and memset, Mem_C of ports/mem): its functions replace the
runtime's of the same name; --self-once NAME admits a subprogram that calls itself once more; --libgcc
names the libgcc.a the program links when the runtime has none
of its own; --dynamic-lower counts a dynamic frame not in DYNAMIC at its static part
and lists it: the worst case is then a lower bound, and says so;
--external NAME=BYTES names a function outside the program and the
libraries (a chip's ROM) with its depth below its caller stated by the
caller of the tool, its source beside it: counted into the bound like
any other function, listed apart.
"""

import argparse
import glob
import os
import re
import subprocess
import sys

# Entry points: the four subprograms of EVC_Core the executive calls,
# by assembler name.  Elaboration (every ___elabs/___elabb, run one after
# the other by adainit before the executive starts) is reported too.
ENTRIES = ["evc_core__initialise", "evc_core__handle_input",
           "evc_core__tick", "evc_core__take_outputs"]

# Frames GCC reports as dynamic, with a bound from the source.  A new
# dynamic frame fails the tool until it is understood and listed here.
DYNAMIC = {
    # ETCS_Packet_Index.Scan: two "Probe : Reader := R" copies of the
    # reader (ETCS_Bits.Reader (Size), Size <= Max_Bytes = 1024): the
    # discriminant, 1024 bytes, Position, Limit and Failed are at most
    # 1040 bytes each, on top of the 32 static bytes GCC reports.
    "etcs_packet_index__scan": 2 * 1040,
}

NODE = re.compile(r'^node: \{ title: "([^"]*)" label: "([^"]*)"(.*)\}$')
EDGE = re.compile(r'^edge: \{ sourcename: "([^"]*)" targetname: "([^"]*)"')
FRAME = re.compile(r'\\n(\d+) bytes \(([a-z,]+)\)')


def fail(msg):
    sys.stdout.flush()
    print("stack: FAIL: " + msg, file=sys.stderr)
    sys.exit(1)


def asm_name(title):
    """The assembler name of a node title ("path:name" or "name")."""
    return title.rsplit(":", 1)[1] if "/" in title else title


class Function:
    def __init__(self, key, name, frame, where):
        self.key = key          # unique key
        self.name = name        # assembler name
        self.frame = frame      # bytes
        self.where = where      # source location or object
        self.calls = []         # raw call targets
        self.callees = []       # resolved Function objects
        self.depth = None
        self.next = None        # deepest callee


SYMTAB = re.compile(r'^([0-9a-f]+) [lgw ][ w]....F (\S+)\s+([0-9a-f]+)\s+(?:\.hidden )?(\S+)$')


def symbol_places(objdump, obj):
    """Section, offset and size of every function symbol of an object."""
    out = subprocess.run([objdump, "-t", obj], capture_output=True,
                         text=True, check=True).stdout
    places = {}
    for line in out.splitlines():
        m = SYMTAB.match(line)
        if m:
            places[m.group(4)] = (m.group(2), int(m.group(1), 16),
                                  int(m.group(3), 16))
    return places


def place_aliases(ci, objdump, local, frameless, edges, funcs, by_name):
    """The frameless nodes of a unit with calls of their own, placed.

    GCC's identical code folding (-Os, -fipa-icf) keeps one body for
    nested subprograms that compile to the same code and makes the others
    aliases of it: the call graph shows an alias as a node without a
    frame ("<built-in>") and one edge to the body it names.  An alias is
    placed, with no frame of its own and the body as its only callee,
    when the object's symbol table shows it at the body's section, offset
    and size: it is the same code.  The nodes that are not such an alias
    are returned (the caller fails with them)."""
    sources = {}
    for src, dst in edges:
        if src not in local:
            sources.setdefault(src, []).append(dst)
    unplaced = []
    places = None
    for src, dsts in sorted(sources.items()):
        name = asm_name(src)
        target = local.get(dsts[0]) if len(set(dsts)) == 1 else None
        if src in frameless and target is not None and objdump:
            if places is None:
                places = symbol_places(objdump, ci[:-3] + ".o")
            here, body = places.get(name), places.get(target.name)
            if here is not None and here == body:
                key = os.path.basename(ci) + ":" + name
                fn = Function(key, name, 0, "alias of " + target.name)
                fn.calls.append(target)
                funcs[key] = fn
                local[src] = fn
                by_name.setdefault(name, []).append(fn)
                continue
        unplaced.append(name)
    return unplaced


def read_call_graphs(objdir, objdump=None):
    """The on-board's subprograms from the *.ci files."""
    funcs = {}
    by_name = {}
    unplaced = []
    cis = sorted(glob.glob(os.path.join(objdir, "*.ci")))
    if not cis:
        fail("no *.ci in %s: build with -fcallgraph-info=su,da" % objdir)
    for obj in glob.glob(os.path.join(objdir, "*.o")):
        ci = obj[:-2] + ".ci"
        if not os.path.exists(ci) or os.path.getmtime(ci) + 1 < os.path.getmtime(obj):
            fail("%s has no call graph of the same build" % obj)
    for ci in cis:
        local = {}
        frameless = set()
        edges = []
        with open(ci, encoding="utf-8", errors="replace") as f:
            for line in f:
                m = NODE.match(line)
                if m:
                    title, label = m.group(1), m.group(2)
                    fm = FRAME.search(label)
                    if not fm:
                        frameless.add(title)    # defined elsewhere, or an alias
                        continue
                    size, kind = int(fm.group(1)), fm.group(2)
                    name = asm_name(title)
                    where = label.split("\\n")[1] if "\\n" in label else ci
                    if kind != "static":
                        if name not in DYNAMIC and UNBOUNDED is not None:
                            UNBOUNDED.append("%s (%d + ?) %s" % (name, size, where))
                        elif name not in DYNAMIC:
                            fail("dynamic frame (%s) of %s at %s: bound it in "
                                 "DYNAMIC" % (kind, name, where))
                        else:
                            size += DYNAMIC[name]
                    key = os.path.basename(ci) + ":" + name
                    fn = Function(key, name, size, where)
                    funcs[key] = fn
                    local[title] = fn
                    by_name.setdefault(name, []).append(fn)
                    continue
                m = EDGE.match(line)
                if m:
                    edges.append((m.group(1), m.group(2)))
        unplaced += ["%s in %s" % (n, os.path.basename(ci)) for n in
                     place_aliases(ci, objdump, local, frameless, edges,
                                   funcs, by_name)]
        for src, dst in edges:
            if src in local and not local[src].where.startswith("alias of "):
                local[src].calls.append(local.get(dst, dst))
    if unplaced:
        fail("edges from nodes without a frame that are not an alias of a "
             "body of their unit (the frames not placed): " + ", ".join(unplaced))
    return funcs, by_name


# ARM: an instruction of the ARM state (8 digits) or of the Thumb state
# (4 digits, or two groups of 4 for a 32-bit one: the Cortex-M7's code)
INSN = re.compile(r'^\s+[0-9a-f]+:\s+(?:[0-9a-f]{8}|[0-9a-f]{4}(?: [0-9a-f]{4})?)'
                  r'\s+(\S+)\s*(.*)$')
# RISC-V (an objdump named riscv*): the compressed instructions too
INSN_RV = re.compile(r'^\s+[0-9a-f]+:\s+(?:[0-9a-f]{8}|[0-9a-f]{4})\s+(\S+)\s*(.*)$')
FUNC = re.compile(r'^[0-9a-f]+ <([^>]+)>:$')
OBJ = re.compile(r'^(\S+\.o):\s+file format')
SYM = re.compile(r'^([0-9a-f]{8}) [lgw ][ w]....F (\S+)\s+[0-9a-f]{8}\s+(?:\.hidden )?(\S+)$')


def reg_bytes(lst):
    """The bytes a register list "{r4, r5, lr}", "{d8-d9}" or "{s16}" takes
    on the stack."""
    n = 0
    for part in lst.strip("{} ").split(","):
        part = part.strip()
        size = 8 if part.startswith("d") else 4
        m = re.match(r'^[rds](\d+)-[rds](\d+)$', part)
        n += size * (int(m.group(2)) - int(m.group(1)) + 1 if m else 1)
    return n


CONDS = ("", "eq", "ne", "cs", "cc", "hs", "lo", "mi", "pl", "vs", "vc",
         "hi", "ls", "ge", "lt", "gt", "le", "al")
# the ARM mnemonics read by their base, a condition after it ("bleq" is
# bl on eq, "bls" b on ls: no base followed by a condition is ambiguous)
ARM_BASES = sorted(("push", "pop", "vpush", "vpop", "stmdb", "stmfd",
                    "stmia", "stmib", "stmea", "stm", "ldmia", "ldmfd",
                    "ldmdb", "ldmib", "ldm", "vstmdb", "vldmia", "str",
                    "strd", "ldr", "ldrd", "sub", "subw", "add", "addw",
                    "mov", "blx", "bl", "bx", "b", "cbz", "cbnz", "tbb",
                    "tbh", "cmp", "cmn", "tst", "teq"), key=len, reverse=True)
TARGET = re.compile(r'([0-9a-f]+) <[^>]*>$')


def arm_base(op):
    """An ARM or Thumb mnemonic as (base, condition)."""
    if op.endswith((".w", ".n")):
        op = op[:-2]
    for b in ARM_BASES:
        if op.startswith(b) and op[len(b):] in CONDS:
            return b, op[len(b):]
    return op, ""


def target_of(args):
    t = TARGET.search(args)
    return int(t.group(1), 16) if t else None


def arm_effect(op, args, _auipc=None):
    """What an ARM or Thumb instruction does to sp and to the flow, as
    (kind, value, ends): kind "alloc" (value the bytes), "dynamic",
    "indirect", "call" or "branch" (value the target's address), "return",
    "none" or "unread" (it writes sp or pc in a form not read here); ends
    when the next instruction is not reached by falling through."""
    args = args.split(";")[0].split("@")[0].strip()
    base, cond = arm_base(op)
    always = cond in ("", "al")
    ops = [a.strip() for a in re.sub(r'\{[^}]*\}', '{}', args).split(",")]
    first = ops[0]
    regs = re.search(r'\{([^}]*)\}', args)
    loads_pc = regs is not None and re.search(r'\bpc\b', regs.group(1))
    store = base.startswith(("str", "stm", "vstm", "vstr", "push", "vpush"))
    if base in ("push", "vpush") or (base in ("stmdb", "stmfd", "vstmdb")
                                     and first == "sp!"):
        return "alloc", reg_bytes(regs.group(0)), False
    if base in ("pop", "vpop") or (base in ("ldmia", "ldmfd", "ldm", "vldmia")
                                   and first == "sp!"):
        return ("return", None, always) if loads_pc else ("none", None, False)
    if base.startswith(("stm", "ldm", "vstm", "vldm")):
        if first == "sp!" or (loads_pc and not store):
            return "unread", None, False
        return "none", None, False
    if base.startswith(("ldr", "str", "vldr", "vstr")):
        # a single load or store: sp as its base with a write-back
        mem = re.search(r'\[\s*sp\s*(?:,\s*#(-?\d+))?\](!?)(?:,\s*#(-?\d+))?', args)
        dests = args.split("[")[0]
        if mem and mem.group(2) == "!":
            # pre-indexed, "str lr, [sp, #-8]!"
            if store and mem.group(1) and int(mem.group(1)) < 0:
                return "alloc", -int(mem.group(1)), False
            return "unread", None, False
        if mem and mem.group(3) is not None:
            # post-indexed, "ldr pc, [sp], #8"
            if not store and int(mem.group(3)) > 0:
                if re.search(r'\bpc\b', dests):
                    return "return", None, always
                return "none", None, False
            return "unread", None, False
        if not store and re.search(r'\bpc\b', dests):
            return "indirect", None, always
        if not store and re.search(r'\bsp\b', dests):
            return "unread", None, False
        return "none", None, False
    if base in ("cmp", "cmn", "tst", "teq"):
        return "none", None, False
    if first == "sp" and base in ("sub", "subw", "add", "addw"):
        if len(ops) == 2:
            # Thumb's two-operand form, "sub sp, #56"
            ops = ["sp", "sp", ops[1]]
        imm = re.match(r'#(\d+)$', ops[2]) if ops[1] == "sp" and len(ops) == 3 else None
        if base in ("sub", "subw") and imm:
            return "alloc", int(imm.group(1)), False
        if base in ("sub", "subw") and ops[1] == "sp" and len(ops) == 3:
            return "dynamic", None, False
        if base in ("add", "addw") and imm:
            return "none", None, False
        return "unread", None, False
    if first == "pc" and base == "mov" and ops[1:] == ["lr"]:
        return "return", None, always
    if first == "pc" and base == "add" and ops[1] == "pc" and len(ops) >= 3 \
            and re.match(r'r\d+$', ops[2]):
        # an ARM switch, "add pc, pc, r1, lsl #2": a table of branches
        # follows, each read as a branch of the function
        return "none", None, always
    if base in ("tbb", "tbh"):
        # Thumb's table branch, "tbb [pc, r1]": a table of offsets inside
        # the function follows
        return ("none", None, always) if args.startswith("[pc") else ("unread", None, False)
    if base in ("b", "cbz", "cbnz"):
        return "branch", target_of(args), always and base == "b"
    if base == "bl" or (base == "blx" and not re.match(r'(r\d+|ip|lr|sp|fp|sl)$', first)):
        return "call", target_of(args), False
    if base == "blx":
        return "indirect", None, False
    if base == "bx":
        if first == "lr":
            return "return", None, always
        if first == "pc":
            # a change of state to the instruction after the next
            return "none", None, False
        return "indirect", None, always
    if first in ("sp", "pc") and not store:
        return "unread", None, False
    return "none", None, False


RV_STORES = ("sb", "sh", "sw", "sd", "fsw", "fsd")


def rv_effect(op, args, auipc):
    """What a RISC-V instruction does to sp and to the flow, as arm_effect
    says; auipc is the register of the last auipc of the function: a jr or
    jalr by it is the second half of a call or jump whose relocation names
    the target ("via_auipc", value the address objdump computed)."""
    main, _, comment = args.partition("#")
    ops = [a.strip() for a in main.split(",")] if main.strip() else []
    first = ops[0] if ops else ""
    if op == "ret":
        return "return", None, True
    if op in ("jr", "jalr"):
        r = re.search(r'\((\w+)\)', main)
        reg = r.group(1) if r else ops[-1] if ops else ""
        if op == "jr" and reg == "ra":
            return "return", None, True
        if reg == auipc:
            return "via_auipc", target_of(comment.strip()), op == "jr"
        return "indirect", None, op == "jr"
    if op == "jal":
        return "call", target_of(main.strip()), False
    if op == "j":
        return "branch", target_of(main.strip()), True
    if op.startswith("b") and TARGET.search(main.strip()):
        return "branch", target_of(main.strip()), False
    if op == "auipc":
        return "auipc", first, False
    if first == "sp" and op not in RV_STORES:
        if op == "addi" and ops[1:2] == ["sp"] and re.match(r'-?\d+$', ops[2]):
            n = int(ops[2])
            return ("alloc", -n, False) if n < 0 else ("none", None, False)
        if op == "sub" and ops[1:2] == ["sp"]:
            return "dynamic", None, False
        return "unread", None, False
    return "none", None, False


ADDR = re.compile(r'^\s+([0-9a-f]+):\s')
RELOC_ANY = re.compile(r'^\s+([0-9a-f]+): (R_\S+)\s+(\S+)')
RELOC_FLOW = re.compile(r'^R_ARM_(?:CALL|JUMP24|THM_CALL|THM_JUMP24|PC24|THM_JUMP19'
                        r'|THM_JUMP11|THM_JUMP8|THM_JUMP6)$'
                        r'|^R_RISCV_(?:CALL_PLT|CALL|JAL|BRANCH|RVC_BRANCH|RVC_JUMP)$')
DATA = re.compile(r'^\s+[0-9a-f]+:\s+[0-9a-f ]+\s\.\w+')
SECTION = re.compile(r'^Disassembly of section (\S+):$')


def read_disassembly(text, lib, rv, funcs, by_name):
    """The functions of one library's disassembly (objdump -dr) into funcs
    and by_name.  A function's frame is every allocation of sp it makes,
    summed whatever the path; its calls are every call or jump to another
    function, named by a relocation or, inside the object, by the address
    (a jump into the middle of another function is a call of it), and the
    fall through into the next function of its section; what is not read
    (an instruction that writes sp or pc in a form arm_effect or rv_effect
    does not know, a jump whose target is nowhere, a line of an address
    that is neither an instruction nor data) is kept in fn.unread, and a
    reached function with such a line fails the analysis by name."""
    insn = INSN_RV if rv else INSN
    effect = rv_effect if rv else arm_effect
    obj = os.path.basename(lib)
    sections = []
    cur = None
    for line in text.splitlines():
        m = OBJ.match(line)
        if m:
            obj = os.path.basename(lib) + (
                "(" + m.group(1) + ")" if m.group(1) != lib else "")
            cur = None
            continue
        if SECTION.match(line):
            sections.append([])
            cur = None
            continue
        m = FUNC.match(line)
        if m and m.group(1).startswith(".L"):
            # a local label inside the function (RISC-V objects keep
            # them as symbols, ARM's interworking code has a few)
            continue
        if m:
            name = m.group(1)
            cur = Function(obj + ":" + name, name, 0, obj)
            cur.indirect = cur.dynamic = False
            cur.unread = []
            cur.insns = []
            if not sections:
                sections.append([])
            sections[-1].append((int(line.split()[0], 16), cur))
            funcs[cur.key] = cur
            by_name.setdefault(name, []).append(cur)
            continue
        if cur is None:
            continue
        m = RELOC_ANY.match(line)
        if m:
            if cur.insns and cur.insns[-1][0] == int(m.group(1), 16):
                cur.insns[-1][3].append((m.group(2), m.group(3)))
            continue
        a = ADDR.match(line)
        m = insn.match(line)
        if m and not m.group(1).startswith("."):
            cur.insns.append((int(a.group(1), 16), m.group(1), m.group(2), []))
        elif a and not DATA.match(line) and not (m and m.group(1).startswith(".")):
            cur.unread.append(line.strip())
    for sec in sections:
        sec.sort(key=lambda p: p[0])
        for i, (start, fn) in enumerate(sec):
            end = sec[i + 1][0] if i + 1 < len(sec) else None
            judge(fn, sec, start, end, effect)
            if not fn.ends and i + 1 < len(sec):
                # it falls through into the next function of the section
                fn.calls.append(sec[i + 1][1])
            del fn.insns


def judge(fn, sec, start, end, effect):
    """The frame, the flags and the calls of one function of a section."""
    auipc, auipc_named = None, False
    fn.ends = False
    for addr, op, args, relocs in fn.insns:
        sym = next((s for t, s in relocs if RELOC_FLOW.match(t)), None)
        named = sym is not None and not sym.startswith(".L")
        kind, value, ends = effect(op, args, auipc)
        if op.startswith("nop"):
            continue
        fn.ends = ends
        line = "%x: %s %s" % (addr, op, args.strip())
        if kind == "alloc":
            fn.frame += value
        elif kind == "dynamic":
            fn.dynamic = True
        elif kind == "indirect":
            fn.indirect = True
        elif kind == "unread":
            fn.unread.append(line)
        elif kind == "auipc":
            auipc, auipc_named = value, named
            if named:
                fn.calls.append(sym)
        elif kind in ("call", "branch", "via_auipc"):
            if named:
                fn.calls.append(sym)
            elif kind == "via_auipc" and auipc_named:
                pass        # the auipc's relocation named the target
            elif value is None:
                fn.unread.append(line)
            elif start <= value and (end is None or value < end):
                if kind == "call":
                    fn.unread.append(line)      # a call into its own body
            else:
                other = [f for s, f in sec if s <= value]
                if other:
                    fn.calls.append(other[-1])
                else:
                    fn.unread.append(line)


def read_runtime(objdump, libs):
    """Functions of the runtime libraries from their disassembly."""
    funcs = {}
    by_name = {}
    rv = "riscv" in os.path.basename(objdump)
    for lib in libs:
        out = subprocess.run([objdump, "-dr", lib], capture_output=True,
                             text=True, check=True).stdout
        read_disassembly(out, lib, rv, funcs, by_name)
        # aliases: the disassembly labels an address with one of its
        # names (__aeabi_ldiv0 is __aeabi_idiv0), the symbol table has all
        out = subprocess.run([objdump, "-t", lib], capture_output=True,
                             text=True, check=True).stdout
        obj = os.path.basename(lib)
        groups = {}
        for line in out.splitlines():
            m = OBJ.match(line)
            if m:
                obj = os.path.basename(lib) + (
                    "(" + m.group(1) + ")" if m.group(1) != lib else "")
                continue
            m = SYM.match(line)
            if m and m.group(2) != "*UND*":
                groups.setdefault((obj, m.group(2), m.group(1)), []).append(m.group(3))
        for (obj, _, _), names in groups.items():
            known = [f for n in names for f in by_name.get(n, []) if f.where == obj]
            for n in names:
                if known and not any(f.where == obj for f in by_name.get(n, [])):
                    by_name.setdefault(n, []).append(known[0])
    return funcs, by_name


# --indirect-ok: the subprograms of the program whose indirect calls were
# not followed (None: an indirect call fails the tool)
INDIRECT = None
# --dynamic-lower: the dynamic frames counted at their static part (None:
# a dynamic frame not in DYNAMIC fails the tool)
UNBOUNDED = None
# --self-once NAME: a runtime subprogram that calls itself at most once
# more (Float'Decompose normalises a denormal by one call of itself): its
# frame counted twice, the self call not followed
SELF_ONCE = []
# --outside NAME: a function the analysed libraries do not hold (putchar
# of the C library under the runtime's own last-chance handler, which the
# programs replace by theirs): a call to it is listed, not followed, and
# the worst case is a lower bound
OUTSIDE = []
OUTSIDE_CALLS = []
# --external NAME=BYTES: a function outside the program and the libraries
# read whose depth below its caller is stated (the ESP32-P4 ROM's SPI
# functions, ports/dmi/stack.sh, the figure's source there): counted into
# the bound as a function of that frame that calls nothing
EXTERNAL = {}
EXTERNAL_FUNCS = {}


def external(name):
    """The function of a stated frame, one object per name."""
    if name not in EXTERNAL_FUNCS:
        EXTERNAL_FUNCS[name] = Function("external:" + name, name,
                                        EXTERNAL[name], "stated (--external)")
    return EXTERNAL_FUNCS[name]


def resolve(fn, by_name, rt_by_name, rt_obj_of):
    for c in fn.calls:
        if isinstance(c, Function):
            fn.callees.append(c)
            continue
        if c == "__indirect_call":
            if rt_obj_of is None and INDIRECT is not None:
                INDIRECT.append(fn)
                continue
            fail("indirect call in %s (%s)" % (fn.name, fn.where))
        cands = by_name.get(c)
        if cands is None:
            cands = rt_by_name.get(c)
            if cands and len(cands) > 1 and rt_obj_of:
                same = [x for x in cands if x.where == rt_obj_of(fn)]
                cands = same or cands
        if not cands and c in EXTERNAL:
            fn.callees.append(external(c))
            continue
        if not cands and c in OUTSIDE:
            # --outside: not followed, the worst case a lower bound
            OUTSIDE_CALLS.append("%s -> %s" % (fn.name, c))
            continue
        if not cands:
            fail("call from %s (%s) to %s, defined nowhere" % (fn.name, fn.where, c))
        if len(cands) > 1:
            if len({x.frame for x in cands}) > 1:
                fail("call from %s to %s: %d definitions" % (fn.name, c, len(cands)))
        fn.callees.append(cands[0])


def depth(fn, stack):
    if fn.depth is not None:
        return fn.depth
    twice = fn.name in SELF_ONCE and fn in fn.callees
    if twice:
        fn.callees = [c for c in fn.callees if c is not fn]
    if fn in stack:
        cyc = stack[stack.index(fn):] + [fn]
        fail("recursion: " + " -> ".join(x.name for x in cyc))
    stack.append(fn)
    best, nxt = 0, None
    for c in fn.callees:
        d = depth(c, stack)
        if d > best:
            best, nxt = d, c
    stack.pop()
    fn.depth = fn.frame * (2 if twice else 1) + best
    fn.next = nxt
    return fn.depth


def path_of(fn):
    out = []
    while fn is not None:
        out.append(fn)
        fn = fn.next
    return out


# --selftest: lines of the real disassembly of the runtimes' libgcc.a
# (light-tms570lc's ARM state, the Cortex-M7's Thumb, RV32's)
SELFTEST = {
    "arm": [
        "_arm_cmpdf2.o:     file format elf32-bigarm",
        "Disassembly of section .text:",
        "0000000c <__adddf3>:",
        "   c:\te92d4030 \tpush\t{r4, r5, lr}",
        " 2b4:\te8bd8030 \tpop\t{r4, r5, pc}",
        "",
        "000002b8 <__aeabi_ui2d>:",
        " 2b8:\te3300000 \tteq\tr0, #0",
        " 2c0:\t012fff1e \tbxeq\tlr",
        " 2c4:\te92d4030 \tpush\t{r4, r5, lr}",
        " 2dc:\teaffff9c \tb\t154 <__adddf3+0x148>",
        "Disassembly of section .text:",
        "000000c8 <__aeabi_dcmpeq>:",
        "  c8:\te52de008 \tstr\tlr, [sp, #-8]!",
        "  cc:\tebfffffe \tbl\tb4 <__aeabi_cdcmpeq>",
        "\t\t\tcc: R_ARM_CALL\t__aeabi_cdcmple",
        "  d0:\t03a00001 \tmoveq\tr0, #1",
        "  d8:\te49df008 \tldr\tpc, [sp], #8",
    ],
    "thumb": [
        "_aeabi_ldivmod.o:     file format elf32-littlearm",
        "Disassembly of section .text:",
        "00000000 <__aeabi_ldivmod>:",
        "   0:\tb97b      \tcbnz\tr3, 22 <__aeabi_ldivmod+0x22>",
        "  1e:\tf7ff bffe \tb.w\t0 <__aeabi_ldiv0>",
        "\t\t\t1e: R_ARM_THM_JUMP24\t__aeabi_ldiv0",
        "  22:\tf1ad 0c08 \tsub.w\tip, sp, #8",
        "  26:\te96d ce04 \tstrd\tip, lr, [sp, #-16]!",
        "  32:\tf7ff fffe \tbl\t0 <__udivmoddi4>",
        "\t\t\t32: R_ARM_THM_CALL\t__udivmoddi4",
        "  3e:\tb004      \tadd\tsp, #16",
        "  40:\t4770      \tbx\tlr",
        "Disassembly of section .text:",
        "0000000c <_call_via_r3>:",
        "   c:\t4718      \tbx\tr3",
        "   e:\tbf00      \tnop",
        "Disassembly of section .text:",
        "00000000 <super_head_like>:",
        "   0:\tb580      \tpush\t{r7, lr}",
        "  1a:\t03          \t.byte\t0x03",
        "  5e:\t46bd      \tmov\tsp, r7",
        "  60:\tbd80      \tpop\t{r7, pc}",
    ],
    "rv": [
        "div.o:     file format elf32-littleriscv",
        "Disassembly of section .text:",
        "00000004 <__divsi3>:",
        "   4:\t04054063          \tbltz\ta0,44 <.L10>",
        "\t\t\t4: R_RISCV_BRANCH\t.L10",
        "   8:\t0405c563          \tbltz\ta1,52 <.L11>",
        "\t\t\t8: R_RISCV_BRANCH\t.L11",
        "   c:\t0001                \tnop",
        "0000000e <__hidden___udivsi3>:",
        "   e:\t862e                \tmv\ta2,a1",
        "  14:\tc215                \tbeqz\ta2,38 <.L5>",
        "\t\t\t14: R_RISCV_RVC_BRANCH\t.L5",
        "00000038 <.L5>:",
        "  38:\t8082                \tret",
        "  3a:\t0001                \tnop",
        "0000003c <__umodsi3>:",
        "  3c:\t8286                \tmv\tt0,ra",
        "  3e:\t3fc1                \tjal\te <__hidden___udivsi3>",
        "\t\t\t3e: R_RISCV_RVC_JUMP\t__hidden___udivsi3",
        "  42:\t8282                \tjr\tt0",
        "00000044 <.L10>:",
        "  44:\t40a00533          \tneg\ta0,a0",
        "  50:\tbf7d                \tj\te <__hidden___udivsi3>",
        "\t\t\t50: R_RISCV_RVC_JUMP\t__hidden___udivsi3",
        "Disassembly of section .text.f:",
        "00000000 <f>:",
        "   0:\t1141                \taddi\tsp,sp,-16",
        "   2:\t8782                \tjr\ta5",
        "   4:\tfd040113          \taddi\tsp,s0,-48",
        "   8:\t0141                \taddi\tsp,sp,16",
        "   a:\t8082                \tret",
    ],
}


def selftest():
    """The reading of the runtimes' disassembly on lines of it."""
    checks = failed = 0

    def check(what, got, want):
        nonlocal checks, failed
        checks += 1
        if got != want:
            failed += 1
            print("stack selftest: %s: %r, expected %r" % (what, got, want))

    f = {}
    for arch, lines in SELFTEST.items():
        funcs, by_name = {}, {}
        read_disassembly("\n".join(lines), "libgcc.a", arch == "rv", funcs, by_name)
        for fn in funcs.values():
            fn.calls = [c.name if isinstance(c, Function) else c for c in fn.calls]
            f[fn.name] = fn
    # a store with a write-back to sp allocates (ARM and Thumb)
    check("__aeabi_dcmpeq frame", f["__aeabi_dcmpeq"].frame, 8)
    check("__aeabi_dcmpeq calls", f["__aeabi_dcmpeq"].calls, ["__aeabi_cdcmple"])
    check("__aeabi_ldivmod frame", f["__aeabi_ldivmod"].frame, 16)
    check("__aeabi_ldivmod calls", f["__aeabi_ldivmod"].calls,
          ["__aeabi_ldiv0", "__udivmoddi4"])
    # a jump into another function without a relocation is a call of it
    check("__aeabi_ui2d calls", f["__aeabi_ui2d"].calls, ["__adddf3"])
    check("__aeabi_ui2d frame", f["__aeabi_ui2d"].frame, 12)
    check("__adddf3 calls", f["__adddf3"].calls, [])
    # bx by a register other than lr is an indirect jump
    check("_call_via_r3 indirect", f["_call_via_r3"].indirect, True)
    check("__aeabi_ldivmod indirect", f["__aeabi_ldivmod"].indirect, False)
    # a form not read is named, data is not
    check("mov sp, r7 not read", f["super_head_like"].unread, ["5e: mov sp, r7"])
    check("dcmpeq all read", f["__aeabi_dcmpeq"].unread + f["__aeabi_ui2d"].unread, [])
    # RISC-V: a branch to a label of another function, the fall through
    check("__divsi3 calls", f["__divsi3"].calls, ["__umodsi3", "__umodsi3",
                                                  "__hidden___udivsi3"])
    check("__umodsi3 calls", f["__umodsi3"].calls,
          ["__hidden___udivsi3", "__hidden___udivsi3"])
    check("__hidden___udivsi3 calls", f["__hidden___udivsi3"].calls, [])
    check("f frame", f["f"].frame, 16)
    check("f indirect", f["f"].indirect, True)
    check("f not read", f["f"].unread, ["4: addi sp,s0,-48"])
    # single forms
    for op, args, want in (
            ("pusheq", "{lr, pc}", ("alloc", 8, False)),
            ("vpush", "{s16-s17}", ("alloc", 8, False)),
            ("vpush", "{d8-d9}", ("alloc", 16, False)),
            ("stmdb", "sp!, {r4, r5, r6, lr}", ("alloc", 16, False)),
            ("str.w", "ip, [sp, #-4]!", ("alloc", 4, False)),
            ("streq", "lr, [sp, #-8]!", ("alloc", 8, False)),
            ("sub", "sp, #56", ("alloc", 56, False)),
            ("subw", "sp, sp, #1032", ("alloc", 1032, False)),
            ("sub.w", "sp, sp, r1", ("dynamic", None, False)),
            ("add", "sp, fp, #0", ("unread", None, False)),
            ("ldr", "sp, [pc, #220]", ("unread", None, False)),
            ("ldr.w", "pc, [sp], #8", ("return", None, True)),
            ("ldmia.w", "sp!, {r4, pc}", ("return", None, True)),
            ("popne", "{r4, r5, pc}", ("return", None, False)),
            ("bls", "50 <x+0x50>", ("branch", 0x50, False)),
            ("blt.n", "42 <x+0x42>", ("branch", 0x42, False)),
            ("bleq", "1e0 <__aeabi_dmul+0x1e0>", ("call", 0x1e0, False)),
            ("blx", "r3", ("indirect", None, False)),
            ("bx", "pc", ("none", None, False)),
            ("mov", "pc, lr", ("return", None, True)),
            ("ldr", "pc, [r3, #4]", ("indirect", None, True)),
            ("str", "sp, [fp, #-60]", ("none", None, False)),
            ("ldm", "sp, {r2, r7}", ("none", None, False)),
            ("tbb", "[pc, r1]", ("none", None, True)),
            ("subs", "pc, lr, #4", ("unread", None, False))):
        check("%s %s" % (op, args), arm_effect(op, args), want)
    for op, args, want in (
            ("sub", "sp,sp,a1", ("dynamic", None, False)),
            ("add", "sp,sp,a4", ("unread", None, False)),
            ("mv", "sp,s0", ("unread", None, False)),
            ("sw", "sp,-100(s0)", ("none", None, False)),
            ("jalr", "a5", ("indirect", None, False))):
        check("%s %s" % (op, args), rv_effect(op, args, None), want)
    # a function of a stated frame (--external) is a callee like any
    # other, its frame counted below its callers, one object per name
    EXTERNAL["rom_f"] = 16
    a = Function("a", "a", 32, "a.ci")
    b = Function("b", "b", 48, "b.ci")
    a.calls, b.calls = ["rom_f"], ["a", "rom_f"]
    resolve(a, {}, {}, None)
    resolve(b, {"a": [a]}, {}, None)
    check("external callee", [c.name for c in b.callees], ["a", "rom_f"])
    check("external one object", b.callees[1] is a.callees[0], True)
    check("external depth", depth(b, []), 48 + 32 + 16)
    check("external not outside", OUTSIDE_CALLS, [])
    del EXTERNAL["rom_f"]
    EXTERNAL_FUNCS.clear()
    print("stack selftest: %d checks, %d failed" % (checks, failed))
    sys.exit(1 if failed else 0)


def main():
    global INDIRECT, UNBOUNDED
    if sys.argv[1:] == ["--selftest"]:
        selftest()
    ap = argparse.ArgumentParser()
    ap.add_argument("--objdir", required=True)
    ap.add_argument("--rts", required=True)
    ap.add_argument("--objdump", required=True)
    ap.add_argument("--budget", type=int, default=0)
    ap.add_argument("--top", type=int, default=20)
    ap.add_argument("--path", action="append", default=[],
                    help="also print the deepest path from this subprogram "
                         "(assembler name, e.g. evc_sdm__step)")
    ap.add_argument("--entry", action="append", default=[])
    ap.add_argument("--dynamic", action="append", default=[])
    ap.add_argument("--indirect-ok", action="store_true")
    ap.add_argument("--outside", action="append", default=[],
                    help="a function no library read holds: listed, not "
                    "followed, the worst case a lower bound")
    ap.add_argument("--external", action="append", default=[],
                    help="NAME=BYTES: a function outside the program with "
                    "a stated depth, counted into the bound")
    ap.add_argument("--dynamic-lower", action="store_true")
    ap.add_argument("--libgcc", help="libgcc.a when the runtime has none")
    ap.add_argument("--object", action="append", default=[],
                    help="an object linked ahead of the runtime: its "
                    "functions replace the runtime's of the same name")
    ap.add_argument("--self-once", action="append", default=[])
    args = ap.parse_args()
    if args.entry:
        ENTRIES[:] = args.entry
    for d in args.dynamic:
        name, _, size = d.partition("=")
        DYNAMIC[name] = int(size)
    if args.indirect_ok:
        INDIRECT = []
    if args.dynamic_lower:
        UNBOUNDED = []
    SELF_ONCE[:] = args.self_once
    OUTSIDE[:] = args.outside
    for d in args.external:
        name, _, size = d.partition("=")
        EXTERNAL[name] = int(size)

    funcs, by_name = read_call_graphs(args.objdir, args.objdump)
    libs = [os.path.join(args.rts, "adalib", "libgnat.a"),
            args.libgcc or os.path.join(args.rts, "adalib", "libgcc.a")]
    rt_funcs, rt_by_name = read_runtime(args.objdump, libs)
    if args.object:
        ob_funcs, ob_by_name = read_runtime(args.objdump, args.object)
        rt_funcs.update(ob_funcs)
        rt_by_name.update(ob_by_name)
        libs = args.object + libs

    for fn in funcs.values():
        resolve(fn, by_name, rt_by_name, None)
    # the runtime: only what the on-board reaches
    todo = [c for fn in funcs.values() for c in fn.callees if c.key in rt_funcs]
    seen = set()
    runtime_used = []
    while todo:
        fn = todo.pop()
        if fn.key in seen:
            continue
        seen.add(fn.key)
        runtime_used.append(fn)
        if fn.indirect:
            fail("indirect call in the runtime: %s (%s)" % (fn.name, fn.where))
        if fn.dynamic:
            fail("dynamic frame in the runtime: %s (%s)" % (fn.name, fn.where))
        if fn.unread:
            fail("instructions not read in the runtime's %s (%s): %s"
                 % (fn.name, fn.where, "; ".join(fn.unread[:4])))
        resolve(fn, {}, rt_by_name, lambda f: f.where)
        todo.extend(fn.callees)

    for fn in list(funcs.values()) + runtime_used:
        depth(fn, [])

    # the entry points: the four of EVC_Core and the elaboration
    rows = []
    for e in ENTRIES:
        fns = by_name.get(e)
        if not fns:
            fail("entry point %s not found" % e)
        rows.append((e, fns[0]))
    elab = [f for f in funcs.values()
            if f.name.endswith(("___elabs", "___elabb"))]
    if elab:
        rows.append(("elaboration (deepest of %d)" % len(elab),
                     max(elab, key=lambda f: f.depth)))
    extra = []
    for e in args.path:
        fns = by_name.get(e)
        if not fns:
            fail("subprogram %s not found" % e)
        extra.append((e + " (asked)", fns[0]))

    # (a) frames of what the entry points reach (the subprograms only the
    # tests call are left out)
    reach = set()
    todo = [fn for _, fn in rows] + elab
    while todo:
        fn = todo.pop()
        if fn.key in reach:
            continue
        reach.add(fn.key)
        todo.extend(fn.callees)
    mine = [f for f in funcs.values() if f.key in reach]
    print("Frames of the on-board, largest first (bytes; %d subprograms "
          "reached from the entry points, %d others not):"
          % (len(mine), len(funcs) - len(mine)))
    for fn in sorted(mine, key=lambda f: (-f.frame, f.name))[:args.top]:
        print("  %7d  %s  %s" % (fn.frame, fn.name, fn.where.split("/")[-1]))

    print("\nRuntime reached from the on-board (frame, depth; from the "
          "disassembly of %s):" % ", ".join(os.path.basename(l) for l in libs))
    for fn in sorted(runtime_used, key=lambda f: (-f.depth, f.name)):
        print("  %5d %5d  %s  %s" % (fn.frame, fn.depth, fn.name, fn.where))
    print("  (%d functions read, %d of them with an instruction the tool does "
          "not read, an indirect jump or a dynamic frame: none reached)"
          % (len(rt_funcs), len([f for f in rt_funcs.values()
                                 if f.unread or f.indirect or f.dynamic])))
    if EXTERNAL_FUNCS:
        print("\nOutside the program, a stated frame (--external, counted):")
        for name in sorted(EXTERNAL_FUNCS):
            callers = sorted({f.name for f in funcs.values()
                              if EXTERNAL_FUNCS[name] in f.callees})
            print("  %5d  %s  called by %s" % (EXTERNAL_FUNCS[name].frame,
                                              name, ", ".join(callers)))

    # (b) entry points
    worst = 0
    print("\nWorst-case depth from each entry point (bytes):")
    for label, fn in rows + extra:
        if (label, fn) in rows:
            worst = max(worst, fn.depth)
        print("\n  %s: %d" % (label, fn.depth))
        total = 0
        for step in path_of(fn):
            total += step.frame
            print("    %7d %7d  %s  %s" % (step.frame, total, step.name,
                                          step.where.split("/")[-1]))

    # an indirect call in a subprogram no entry point reaches (a host's
    # own entry point, as the hosted DMI's streams) costs the program's
    # stack nothing; one that is reached is not followed, and the worst
    # case is then a lower bound
    if OUTSIDE_CALLS:
        print("\nCalls to functions outside the libraries read (--outside, "
              "not followed):")
        for c in sorted(set(OUTSIDE_CALLS)):
            print("  " + c)
        print("\nWorst case: at least %d bytes (a lower bound)" % worst)
        if args.budget:
            fail("a lower bound is no bound: the budget of %d cannot be "
                 "verified" % args.budget)
        print("stack: ok (a lower bound)")
        return
    callers = sorted(set(INDIRECT or []), key=lambda f: f.name)
    reached = [fn for fn in callers if fn.key in reach]
    if [fn for fn in callers if fn.key not in reach]:
        print("\nIndirect calls in subprograms no entry point reaches (not "
              "part of the worst case):")
        for fn in callers:
            if fn.key not in reach:
                print("  %s  %s" % (fn.name, fn.where.split("/")[-1]))
    if reached:
        print("\nIndirect calls not followed (what they call is not counted):")
        for fn in reached:
            print("  %s  %s" % (fn.name, fn.where.split("/")[-1]))
        print("\nWorst case: at least %d bytes (a lower bound: %d indirect "
              "calls reached)" % (worst, len(reached)))
        if args.budget:
            fail("a lower bound is no bound: the budget of %d cannot be "
                 "verified" % args.budget)
        print("stack: ok (a lower bound)")
        return
    if UNBOUNDED:
        print("\nDynamic frames counted at their static part (bytes + ?):")
        for line in sorted(UNBOUNDED):
            print("  " + line.split("/")[0] + line.split("/")[-1]
                  if "/" in line else "  " + line)
        print("\nWorst case: at least %d bytes (a lower bound: %d dynamic "
              "frames unbounded)" % (worst, len(UNBOUNDED)))
        if args.budget:
            fail("a lower bound is no bound: the budget of %d cannot be "
                 "verified" % args.budget)
        print("stack: ok (a lower bound)")
        return
    print("\nWorst case: %d bytes" % worst)
    if args.budget:
        print("Budget:     %d bytes (margin %d bytes, %.0f %%)"
              % (args.budget, args.budget - worst,
                 100.0 * (args.budget - worst) / args.budget))
        if worst > args.budget:
            fail("worst case %d bytes over the budget of %d" % (worst, args.budget))
    print("stack: ok")


if __name__ == "__main__":
    main()
