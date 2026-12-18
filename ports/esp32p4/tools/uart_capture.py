#!/usr/bin/env python3
"""The bench's ear on the ESP32-P4 kit: resets the chip through the kit's
"UART" USB-C port and prints what UART0 says, so a run on the board can be
read and kept as a run under the emulator is (ports/esp32p4/run.sh).

    uart_capture.py PORT SECONDS [--until TEXT] [--no-reset] [--times]

Opens PORT (the CH343P's serial device) at 115200 bit/s, 8 data bits, no
parity, raw; resets the chip by the bridge's modem lines (RTS asserted
with DTR released pulls ESP_EN low through the kit's two transistors;
both released lets the chip start from flash: the state with DTR alone
asserted, which holds BOOT low, is never passed through); prints every
byte that comes for SECONDS, or until a line holding TEXT came. Bytes
that are not text are printed as \\xNN. With --times every line begins
with the milliseconds since the reset at which its first byte was read
(the host's clock and the USB bridge's delay: good to a few ms). Exit 0
when TEXT came (or without --until), 1 when the time ran out first.

The standard library only; the flashing itself is Espressif's esptool,
the user's on the bench's PC (README.md, the first program).
"""
import fcntl
import os
import struct
import sys
import termios
import time


def line(fd, bit, on):
    fcntl.ioctl(fd, termios.TIOCMBIS if on else termios.TIOCMBIC,
                struct.pack("I", bit))


def main():
    args = sys.argv[1:]
    until = None
    reset = True
    if "--until" in args:
        i = args.index("--until")
        until = args[i + 1].encode()
        del args[i:i + 2]
    times = "--times" in args
    if times:
        args.remove("--times")
    if "--no-reset" in args:
        args.remove("--no-reset")
        reset = False
    if len(args) != 2:
        print(__doc__)
        return 2
    port, seconds = args[0], float(args[1])

    fd = os.open(port, os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK)
    attr = termios.tcgetattr(fd)
    attr[0] = 0                                   # no input processing
    attr[1] = 0                                   # no output processing
    attr[2] = termios.CS8 | termios.CREAD | termios.CLOCAL
    attr[3] = 0                                   # raw
    attr[4] = attr[5] = termios.B115200
    attr[6][termios.VMIN] = 0
    attr[6][termios.VTIME] = 0
    termios.tcsetattr(fd, termios.TCSANOW, attr)

    if reset:
        line(fd, termios.TIOCM_RTS, True)
        line(fd, termios.TIOCM_DTR, False)        # ESP_EN low
        time.sleep(0.1)
        termios.tcflush(fd, termios.TCIFLUSH)
        line(fd, termios.TIOCM_RTS, False)        # released: the ROM starts
    else:
        line(fd, termios.TIOCM_DTR, False)
        line(fd, termios.TIOCM_RTS, False)

    start = time.time()
    at_line_start = True
    end = start + seconds
    seen = b""
    found = until is None
    while time.time() < end:
        try:
            data = os.read(fd, 4096)
        except BlockingIOError:
            data = b""
        if not data:
            time.sleep(0.001)
            continue
        seen += data
        text = "".join(
            chr(b) if b in (10, 13) or 32 <= b < 127 else "\\x%02x" % b
            for b in data).replace("\r", "")
        if times:
            stamp = "%7d ms  " % ((time.time() - start) * 1000)
            out = ""
            for c in text:
                if at_line_start:
                    out += stamp
                out += c
                at_line_start = c == "\n"
            text = out
        sys.stdout.write(text)
        sys.stdout.flush()
        if until is not None and until in seen:
            tail = seen[seen.rindex(until):]
            if b"\n" in tail:
                found = True
                break
    os.close(fd)
    if not found:
        print("\nuart_capture: '%s' did not come in %g s"
              % (until.decode(), seconds))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
