#!/usr/bin/env python3
"""Compare the outputs of a replay under QEMU (outputs.bin of
qemu_replay.adb) with those the SUBSET-076 runner's on-board gave in the
recorded run (the record's ".out" file, test/src/s076_bench.adb).

Both are records: kind u8, length u16 little endian, payload; a record
of kind 0x17 opens each taking of the outputs (payload u32: the cycles
since the bench's Reset), the others are the on-board's output records
(EVC_Core.Take_Outputs: the port, EVC_Ports.Port_T'Pos).

Prints "equal (N takings, M records)" and exits 0, or the first
difference (the cycle, the port, the record within the taking) and
exits 1.
"""
import sys

TAKEN = 0x17
PORTS = ["BTM", "RTM", "Odometer", "TIU", "DMI", "ATO", "JRU", "LTM"]


def records(data):
    pos = 0
    while pos + 3 <= len(data):
        kind = data[pos]
        length = data[pos + 1] | (data[pos + 2] << 8)
        yield kind, data[pos + 3:pos + 3 + length]
        pos += 3 + length
    if pos != len(data):
        yield None, data[pos:]


def name(kind):
    if kind is None:
        return "a truncated record"
    if kind == TAKEN:
        return "the taking's record"
    return PORTS[kind] if kind < len(PORTS) else "kind %d" % kind


def main():
    if len(sys.argv) != 3:
        print("usage: compare_replay.py outputs.bin record.out")
        return 2
    with open(sys.argv[1], "rb") as f:
        ours = list(records(f.read()))
    with open(sys.argv[2], "rb") as f:
        theirs = list(records(f.read()))
    cycle, takings, within = 0, 0, 0
    for i in range(max(len(ours), len(theirs))):
        if i >= len(ours) or i >= len(theirs):
            short = "the replay" if i >= len(ours) else "the runner"
            print("differs: %s ends first, after cycle %d (%d records "
                  "against %d)" % (short, cycle, len(ours), len(theirs)))
            return 1
        a, b = ours[i], theirs[i]
        if a != b:
            print("differs: cycle %d, record %d of its taking: the replay "
                  "%s of %d B, the runner %s of %d B; first byte apart %s"
                  % (cycle, within, name(a[0]), len(a[1]), name(b[0]),
                     len(b[1]),
                     next((str(k) for k in range(min(len(a[1]), len(b[1])))
                           if a[1][k] != b[1][k]), "none (lengths)")))
            return 1
        if a[0] == TAKEN and len(a[1]) == 4:
            cycle = int.from_bytes(a[1], "little")
            takings += 1
            within = 0
        else:
            within += 1
    print("equal (%d takings, %d records)" % (takings, len(ours)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
