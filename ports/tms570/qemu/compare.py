#!/usr/bin/env python3
"""Compare the DMI frames of the on-board under QEMU with the host's golden.

frames.bin (written by qemu_bench.adb): per cycle a record, the cycle
(u16) and the length (u32), both big endian, then the bytes the host's
EVC_Test_Bench.Scenario_Bench_Onboard hashes. Their SHA-256 is compared
with test/golden/evc/bench_onboard.sha256. On a difference, and given the
host's dump of the same frames (EVC_DUMP=<dir> obj/evc_test writes
<dir>/bench_onboard.bin: per DMI frame the port u8, the length u16 little
endian, the bytes), the first differing cycle, the port and the frame's
message number are named.

Usage: compare.py <frames.bin> <golden.sha256> [host bench_onboard.bin]
Prints one line; exit status 0 equal, 1 different, 2 unreadable.
"""

import hashlib
import sys


def read_cycles(path):
    data = open(path, "rb").read()
    cycles, p = [], 0
    while p < len(data):
        if p + 6 > len(data):
            raise ValueError("truncated record header at byte %d" % p)
        cycle = int.from_bytes(data[p:p + 2], "big")
        n = int.from_bytes(data[p + 2:p + 6], "big")
        p += 6
        if p + n > len(data):
            raise ValueError("truncated record of cycle %d" % cycle)
        cycles.append((cycle, data[p:p + n]))
        p += n
    return cycles


def read_host(path):
    data = open(path, "rb").read()
    out, p = bytearray(), 0
    while p + 3 <= len(data):
        n = data[p + 1] + 256 * data[p + 2]
        out += data[p + 3:p + 3 + n]
        p += 3 + n
    return bytes(out)


def frame_at(stream, offset):
    """The start and the message number of the frame holding offset
    (a frame: type u8, length u16 little endian, two bytes more, payload,
    as EVC_Test_Bench.Dump_Frames walks them)."""
    p = 0
    while p < len(stream):
        n = 5 + stream[p + 1] + 256 * stream[p + 2] if p + 4 < len(stream) \
            else len(stream) - p
        if offset < p + n:
            return p, stream[p]
        p += n
    return p, None


def main(argv):
    if len(argv) < 3:
        print(__doc__)
        return 2
    try:
        cycles = read_cycles(argv[1])
        golden = open(argv[2]).read().split()[0]
    except (OSError, ValueError, IndexError) as e:
        print("qemu: unreadable output: %s" % e)
        return 2
    stream = b"".join(b for _, b in cycles)
    digest = hashlib.sha256(stream).hexdigest()
    if digest == golden:
        print("qemu: equal to the golden bench_onboard: %d cycles, %d bytes "
              "of DMI frames, sha256 %s" % (len(cycles), len(stream), digest))
        return 0
    where = ""
    if len(argv) > 3:
        host = read_host(argv[3])
        k = next((i for i in range(min(len(host), len(stream)))
                  if host[i] != stream[i]), min(len(host), len(stream)))
        start, acc = 0, 0
        for cycle, b in cycles:
            if k < acc + len(b):
                start = cycle
                break
            acc += len(b)
        f, msg = frame_at(stream, k)
        where = "; first difference at byte %d, cycle %d, port DMI, " \
                "the frame of message %s at byte %d (host %d bytes)" % (
                    k, start, msg, f, len(host))
    print("qemu: DIFFERENT from the golden bench_onboard: %d cycles, %d bytes, "
          "sha256 %s%s" % (len(cycles), len(stream), digest, where))
    return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
