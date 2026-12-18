#!/usr/bin/env python3
"""The host's side of ports/esp32p4/run.sh echo: datagrams to the
ESP32-P4's echo program under the ESP Emulator, through the emulator's
forwarded UDP port on the host's loopback, and what comes back compared.

    udp_echo.py PORT [SOURCE_PORT [BOARD OWN]]

With BOARD and OWN (two IPv4 addresses) the board itself is asked over a
cable instead of the emulator: the datagrams go from OWN:SOURCE_PORT to
BOARD:PORT (`udp_echo.py 5000 5001 10.0.2.2 10.0.2.1`, the host's
Ethernet interface set to 10.0.2.1 by its user beforehand, the board
running the echo program's board build, `ESP32P4_HOST=board
ports/esp32p4/build.sh echo`, obj/esp32p4/eth-board/echo.bin: it keeps
the segment's rules, so the host's UDP checksums and its own port 5001
are what it takes, and it sends no datagram before the first one comes;
the host asks for the board's MAC by ARP). The part of 1473 bytes is
left out there: a host's stack sends it as two fragments of IP, never as
one frame of 1515 B, so it would show nothing of the driver's length
check. Not tried over a cable yet (no cable on the bench).

Sends from 127.0.0.1:SOURCE_PORT (default 5001, the partner's port the
program is configured with) to 127.0.0.1:PORT: one datagram (repeated
until the first echo, the box's ARP request for its partner coming
first), a hundred in a row each awaited, one of 1046 bytes (two link
frames of common/dmi_link at their largest, 2 x 523 B), one of 1472 (the
largest of ports/net), one of 1473 (a frame of 1515 B: longer than the
driver's 1514, its echo must not come), then "stats", the program's
counters, of which the driver's rx_long must be 1 (the 1473 bytes and
nothing else refused as too long). Prints one line per part and the counters; exit 0 when every
part held, 1 else. Binds nothing but the loopback (OWN over a cable);
sends nothing elsewhere.
"""
import socket
import sys
import time


def main():
    port = int(sys.argv[1])
    source = int(sys.argv[2]) if len(sys.argv) > 2 else 5001
    board = sys.argv[3] if len(sys.argv) > 4 else "127.0.0.1"
    own = sys.argv[4] if len(sys.argv) > 4 else "127.0.0.1"
    cable = len(sys.argv) > 4
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((own, source))
    to = (board, port)
    failures = 0

    def ask(data, wait):
        s.settimeout(wait)
        s.sendto(data, to)
        try:
            back, _ = s.recvfrom(4096)
            return back
        except socket.timeout:
            return None

    def report(ok, what):
        nonlocal failures
        print(("ok:     " if ok else "FAILED: ") + what)
        if not ok:
            failures += 1

    # one datagram, repeated until the first echo
    first = b"etcs-dmi echo 0"
    start = time.time()
    back = None
    for _ in range(30):
        back = ask(first, 1.0)
        if back is not None:
            break
    report(back == first,
           "one datagram echoed (%.1f s to the first echo)" % (time.time() - start))
    if back != first:
        print("udp_echo: no echo, the rest not tried")
        return 1
    # drain the echoes of the repeats
    s.settimeout(0.5)
    try:
        while True:
            s.recvfrom(4096)
    except socket.timeout:
        pass

    # a hundred in a row
    good = 0
    start = time.time()
    for n in range(100):
        data = ("etcs-dmi echo %d " % (n + 1)).encode() + bytes(range(n % 200))
        if ask(data, 2.0) == data:
            good += 1
    report(good == 100, "a hundred in a row: %d echoed equal (%.2f s)"
           % (good, time.time() - start))

    sizes = ((1046, True), (1472, True)) if cable else \
        ((1046, True), (1472, True), (1473, False))
    for size, expect in sizes:
        data = bytes((i * 7 + size) % 256 for i in range(size))
        back = ask(data, 2.0)
        if expect:
            report(back == data, "%d bytes echoed equal" % size)
        else:
            report(back is None, "%d bytes (a frame of %d B): no echo"
                   % (size, size + 42))

    stats = ask(b"stats", 2.0)
    report(stats is not None and stats.startswith(b"stats"),
           "the counters: %s" % (stats.decode(errors="replace") if stats else "none"))
    # the 1473 bytes were refused by the driver as too long, and nothing
    # else was: the driver's counter rx_long is exactly 1
    words = stats.decode(errors="replace").split() if stats else []
    rx_long = (words[words.index("rx_long") + 1]
               if "rx_long" in words[:-1] else None)
    if cable:
        report(rx_long == "0", "the driver refused no frame as too long "
               "(rx_long %s)" % rx_long)
    else:
        report(rx_long == "1", "the driver refused one frame as too long "
               "(rx_long %s)" % rx_long)
    print("udp_echo: %d failures" % failures)
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
