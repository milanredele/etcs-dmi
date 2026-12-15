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
(libgnat.a, libgcc.a of the runtime given): the prologue of each
function (push, vpush, sub sp) is its frame, its calls are its
relocations, and the same walk applies.

The analysis is sound only for a call graph without indirect calls,
without recursion and with every frame static.  The on-board has no
dispatching, no access to subprogram and no recursion: the tool fails
when it finds an indirect call (GCC's __indirect_call node, a blx to a
register in the runtime), a cycle, a call to a symbol defined nowhere,
or a frame that is dynamic and not listed in DYNAMIC below with a bound
argued from the source.

Usage: stack.py --objdir DIR --rts DIR --objdump PATH [--budget BYTES]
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
and lists it: the worst case is then a lower bound, and says so.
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
RELOC = re.compile(r'^\s+[0-9a-f]+: (R_ARM_(?:CALL|JUMP24|THM_CALL|THM_JUMP24|PC24)'
                   r'|R_RISCV_(?:CALL_PLT|CALL|JAL))\s+(\S+)')
FUNC = re.compile(r'^[0-9a-f]+ <([^>]+)>:$')
OBJ = re.compile(r'^(\S+\.o):\s+file format')
SYM = re.compile(r'^([0-9a-f]{8}) [lgw ][ w]....F (\S+)\s+[0-9a-f]{8}\s+(?:\.hidden )?(\S+)$')


def regs_in(lst):
    n = 0
    for part in lst.strip("{} ").split(","):
        part = part.strip()
        m = re.match(r'^[rd](\d+)-[rd](\d+)$', part)
        n += int(m.group(2)) - int(m.group(1)) + 1 if m else 1
    return n


def read_runtime(objdump, libs):
    """Functions of the runtime libraries from their disassembly."""
    funcs = {}
    by_name = {}
    insn = INSN_RV if "riscv" in os.path.basename(objdump) else INSN
    for lib in libs:
        out = subprocess.run([objdump, "-dr", lib], capture_output=True,
                             text=True, check=True).stdout
        obj = os.path.basename(lib)
        cur = None
        pending_bl = None
        for line in out.splitlines():
            m = OBJ.match(line)
            if m:
                obj = os.path.basename(lib) + (
                    "(" + m.group(1) + ")" if m.group(1) != lib else "")
                cur = None
                continue
            m = FUNC.match(line)
            if m and m.group(1).startswith(".L"):
                # a local label inside the function (RISC-V objects keep
                # them as symbols): the function goes on
                continue
            if m:
                name = m.group(1)
                auipc = None
                cur = Function(obj + ":" + name, name, 0, obj)
                cur.indirect = False
                cur.dynamic = False
                funcs[cur.key] = cur
                by_name.setdefault(name, []).append(cur)
                pending_bl = None
                continue
            if cur is None:
                continue
            m = RELOC.match(line)
            if m:
                # a jump to a local label of the function is no call
                if not m.group(2).startswith(".L"):
                    cur.calls.append(m.group(2))
                pending_bl = None
                continue
            if pending_bl:
                cur.calls.append(pending_bl)
                pending_bl = None
            m = insn.match(line)
            if not m:
                continue
            op, args = m.group(1), m.group(2)
            if op.endswith((".w", ".n")):
                # Thumb-2's width suffix ("push.w", "sub.w")
                op = op[:-2]
            if op == "subw":
                op = "sub"
            if op == "sub" and re.match(r'sp, [#r]', args):
                # Thumb's two-operand form, "sub sp, #56"
                args = "sp, " + args
            if op in ("push", "stmdb", "stmfd") and (op == "push" or args.startswith("sp!")):
                cur.frame += 4 * regs_in(args[args.index("{"):args.index("}") + 1])
            elif op == "vpush":
                cur.frame += 8 * regs_in(args[args.index("{"):args.index("}") + 1])
            elif op == "sub" and args.startswith("sp, sp, "):
                imm = re.match(r'sp, sp, #(\d+)', args)
                if imm:
                    cur.frame += int(imm.group(1))
                else:
                    cur.dynamic = True
            elif op == "addi" and args.startswith("sp,sp,"):
                # RISC-V: the frame is allocated by one "addi sp,sp,-N"
                imm = re.match(r'sp,sp,-(\d+)', args)
                if imm:
                    cur.frame += int(imm.group(1))
            elif op in ("sub", "add") and args.startswith("sp,sp,"):
                cur.dynamic = True
            elif op == "jalr" and not (args.startswith("ra") or "(ra)" in args):
                # a call by a register other than the "auipc ra" of a
                # call's relocation (RISC-V)
                cur.indirect = True
            elif op == "jal" and re.search(r'<([^>+.][^>+]*)>$', args):
                t = re.search(r'<([^>+]+)>$', args)
                pending_bl = t.group(1)
            elif op == "auipc":
                # the first half of a call or tail call (its relocation
                # names the callee) or of an address
                auipc = args.split(",")[0]
            elif op == "jr":
                # "jr ra" returns; "jr t1" after "auipc t1" with a call's
                # relocation is a tail call already counted; a jump by any
                # other register is an indirect (tail) call
                r = re.match(r'(\w+)', args)
                if r and r.group(1) != "ra" and r.group(1) != auipc:
                    cur.indirect = True
            elif op == "j":
                # a direct tail call inside the object carries no
                # relocation: "j 0 <name>" (a jump inside the function
                # names a local label or the function's own address)
                t = re.search(r'<([^>+]+)>$', args)
                if t and not t.group(1).startswith(".L") and t.group(1) != cur.name:
                    pending_bl = t.group(1)
            elif op.startswith("blx") and re.match(r'r\d|ip|lr', args):
                cur.indirect = True
            elif op == "bl":
                # a local call carries no relocation: its target is in
                # the instruction ("bl 1c <name>")
                t = re.search(r'<([^>+]+)>$', args)
                pending_bl = t.group(1) if t else None
        if pending_bl and cur:
            cur.calls.append(pending_bl)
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


def main():
    global INDIRECT, UNBOUNDED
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
