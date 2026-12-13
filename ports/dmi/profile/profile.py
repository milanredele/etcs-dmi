#!/usr/bin/env python3
"""The profile of one Render of the DMI's trial program under QEMU
(ports/dmi/run.sh with DMI_PROFILE=1): the instructions per subprogram.

    profile.py <objdump> <elf> <counts> [--top N]

<counts> is the plugin pc_count's file (an address and its executions a
line, only between the entry of DMI_Core.Render and its return). From
the disassembly every address is given its subprogram; printed are the
instructions of each subprogram's own code ("self"), an estimate of what
it costs with its callees ("with callees": the callees' cost a call taken
as their average, summed over the calls counted at each call instruction;
an indirect call is not followed), the calls, and for each subprogram of
GCC's software arithmetic (__muldf3, __adddf3, ...) its callers with the
calls they make.
"""
import re
import subprocess
import sys
from collections import defaultdict

SOFT = re.compile(r"^__(add|sub|mul|div|neg|cmp|eq|ne|lt|le|gt|ge|unord|fix|"
                  r"fixuns|float|floatun|extend|trunc)[a-z]*[sdt]f[0-9a-z]*$")
INSN = re.compile(r"^\s*([0-9a-f]+):\s")
HEAD = re.compile(r"^([0-9a-f]+) <([^>]+)>:$")


def marks(dis, target="dmi_core__render"):
    """The entry of target and the address after its call in the main"""
    entry = stop = None
    lines = dis.splitlines()
    for i, line in enumerate(lines):
        h = HEAD.match(line)
        if h and h.group(2) == target:
            entry = int(h.group(1), 16)
        if re.search(r"\s(bl|blx|jal|call)\s.*<%s>" % target, line):
            for nxt in lines[i + 1:]:
                m = INSN.match(nxt)
                if m:
                    stop = int(m.group(1), 16)
                    break
    return entry, stop


def main():
    objdump, elf = sys.argv[1:3]
    dis = subprocess.run([objdump, "-d", "--no-show-raw-insn", elf],
                         capture_output=True, text=True, check=True).stdout
    if sys.argv[3] == "--marks":
        entry, stop = marks(dis)
        print("%x %x" % (entry, stop))
        return
    counts = sys.argv[3]
    top = int(sys.argv[sys.argv.index("--top") + 1]) if "--top" in sys.argv else 40
    owner = {}
    calls_at = {}
    current = None
    for line in dis.splitlines():
        h = HEAD.match(line)
        if h:
            current = h.group(2)
            continue
        m = INSN.match(line)
        if m and current:
            pc = int(m.group(1), 16)
            owner[pc] = current
            c = re.search(r"\s(bl|blx|jal|call)\s+(?:ra,)?\s*([0-9a-f]+)\s+<([^>+]+)>", line)
            if c:
                calls_at[pc] = c.group(3)
    self_n = defaultdict(int)
    edges = defaultdict(int)
    total = 0
    for line in open(counts):
        pc_s, n_s = line.split()
        pc, n = int(pc_s, 16), int(n_s)
        f = owner.get(pc, "?%x" % pc)
        self_n[f] += n
        total += n
        if pc in calls_at:
            edges[(f, calls_at[pc])] += n
    calls = defaultdict(int)
    for (_, g), n in edges.items():
        calls[g] += n
    incl = {}

    def inclusive(f, depth=0):
        if f in incl:
            return incl[f]
        incl[f] = self_n[f]
        if depth > 60:
            return incl[f]
        s = self_n[f]
        for (a, g), n in edges.items():
            if a == f and g != f and calls[g]:
                s += n * inclusive(g, depth + 1) / calls[g]
        incl[f] = s
        return s

    for f in list(self_n):
        inclusive(f)
    print("instructions counted: %d" % total)
    print("%10s %6s %10s %10s  %s" % ("self", "%", "w/callees", "calls", "subprogram"))
    for f, n in sorted(self_n.items(), key=lambda x: -x[1])[:top]:
        print("%10d %6.2f %10d %10d  %s" % (n, 100.0 * n / total, incl[f], calls[f], f))
    print("software arithmetic, its callers (calls):")
    for g in sorted(self_n, key=lambda x: -self_n[x]):
        if SOFT.match(g):
            who = ", ".join("%s %d" % (a, n) for (a, h), n in
                            sorted(edges.items(), key=lambda x: -x[1]) if h == g)
            print("  %s: %d instructions, %d calls: %s" % (g, self_n[g], calls[g], who))


if __name__ == "__main__":
    main()
