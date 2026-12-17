#!/usr/bin/env python3
# ETCS DMI
# Copyright (C) 2026  Milan Redele
#
# This program is free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program.  If not, see <https://www.gnu.org/licenses/>.

"""A co-simulated DSI panel for Espressif's ESP Emulator (--cosim-tcp).

Written by us from the messages of the emulator's proto/esp_cosim.proto
(tag v1.5.0, Apache-2.0; read as documentation, nothing of it copied, no
protobuf library): the frames on the socket are [u32 LE length][frame];
the emulator's frame is [u16 LE topic length][topic][EmulatorMessage],
ours a bare EmulatorMessage. We register (EmulatorMessage.register = 4:
Register.proto_version = 1 (PROTO_VERSION_CURRENT), name = 2, claims = 3:
Claim.dsi = 20, DsiClaim.virtual_channel = 1) and take the panel's events
(EmulatorMessage.dsi_event = 36: DsiEvent.command = 1 (DsiCommand dt = 1,
data = 2), format = 2 (DpiFormat streaming = 1, width = 2, height = 3,
format = 4: 1 RGB565 little-endian, 2 BGR888), rows = 3 (DpiRows frame = 1,
y = 2, rows = 3, pixels = 4)); register_ack = 5 (accepted = 5,
reject_reason = 6). Nothing is answered.

  dsi_panel.py PORT OUTDIR [--frame | --last] [--time SECONDS] [--idle SECONDS]

writes OUTDIR/commands.txt (one line a command: the data type and the
data in hex) and, with --frame, OUTDIR/frame.ppm (the first whole frame,
turned to RGB) and stops after it; with --last, the rows of every frame
laid over the first whole one (the emulator sends a frame's rows as it
has them), stopping --idle seconds after the last row once a whole frame
came, and frame.ppm that picture; else it stops after --idle seconds
without a command once one came. Exit 0 when registered and something
came, 1 otherwise.
"""

import hashlib
import os
import socket
import struct
import sys
import time


def varint(n):
    out = bytearray()
    while True:
        b = n & 0x7F
        n >>= 7
        if n:
            out.append(b | 0x80)
        else:
            out.append(b)
            return bytes(out)


def field(num, wire, payload):
    key = varint((num << 3) | wire)
    if wire == 0:
        return key + varint(payload)
    return key + varint(len(payload)) + payload


def parse(buf):
    """The fields of a message: a list of (number, value), a varint as
    an int, a length-delimited field as bytes; fixed fields skipped."""
    out = []
    i = 0
    while i < len(buf):
        key, i = read_varint(buf, i)
        num, wire = key >> 3, key & 7
        if wire == 0:
            v, i = read_varint(buf, i)
        elif wire == 2:
            n, i = read_varint(buf, i)
            v = buf[i:i + n]
            i += n
        elif wire == 1:
            v = buf[i:i + 8]
            i += 8
        elif wire == 5:
            v = buf[i:i + 4]
            i += 4
        else:
            raise ValueError('wire type %d' % wire)
        out.append((num, v))
    return out


def read_varint(buf, i):
    n = 0
    shift = 0
    while True:
        b = buf[i]
        i += 1
        n |= (b & 0x7F) << shift
        shift += 7
        if not b & 0x80:
            return n, i


def recv_exact(sock, n):
    data = bytearray()
    while len(data) < n:
        chunk = sock.recv(n - len(data))
        if not chunk:
            raise EOFError
        data.extend(chunk)
    return bytes(data)


def main(argv):
    port = int(argv[1])
    outdir = argv[2]
    want_last = '--last' in argv
    want_frame = '--frame' in argv or want_last
    frames = 1
    pictures = set()
    last_rows = time.time()
    limit = float(argv[argv.index('--time') + 1]) if '--time' in argv else 60
    idle = float(argv[argv.index('--idle') + 1]) if '--idle' in argv else 3
    os.makedirs(outdir, exist_ok=True)
    start = time.time()
    sock = None
    while time.time() - start < limit:
        try:
            sock = socket.create_connection(('127.0.0.1', port), timeout=1)
            break
        except OSError:
            time.sleep(0.1)
    if sock is None:
        print('dsi_panel: no emulator on port %d' % port)
        return 1
    sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
    claim = field(20, 2, b'')
    register = (field(1, 0, 1) + field(2, 2, b'etcs-dmi-panel')
                + field(3, 2, claim))
    msg = field(4, 2, register)
    sock.sendall(struct.pack('<I', len(msg)) + msg)
    sock.settimeout(0.5)
    accepted = None
    commands = []
    width = height = fmt = 0
    frame = None
    frame_id = None
    rows_seen = set()
    last = time.time()
    done = False
    while not done and time.time() - start < limit:
        try:
            n = struct.unpack('<I', recv_exact(sock, 4))[0]
            body = recv_exact(sock, n)
        except socket.timeout:
            if commands and not want_frame and time.time() - last > idle:
                break
            if (want_last and len(rows_seen) >= height
                    and time.time() - last_rows > idle):
                break
            continue
        except EOFError:
            break
        if commands and not want_frame and time.time() - last > idle:
            break
        tlen = struct.unpack('<H', body[:2])[0]
        for num, v in parse(body[2 + tlen:]):
            if num == 5:
                f = dict(parse(v))
                accepted = bool(f.get(5, 0))
                if not accepted:
                    print('dsi_panel: refused: %s'
                          % f.get(6, b'').decode(errors='replace'))
                    return 1
            elif num == 36:
                for kind, ev in parse(v):
                    f = dict(parse(ev))
                    if kind == 1:
                        commands.append((f.get(1, 0), bytes(f.get(2, b''))))
                        last = time.time()
                    elif kind == 2:
                        width, height = f.get(2, 0), f.get(3, 0)
                        fmt = f.get(4, 0)
                        print('dsi_panel: format streaming %d %d x %d '
                              'format %d' % (f.get(1, 0), width, height, fmt))
                        if width and height:
                            frame = bytearray(width * height * 3)
                            rows_seen = set()
                            frame_id = None
                    elif kind == 3 and frame is not None and fmt == 2:
                        fid, y, rows = f.get(1, 0), f.get(2, 0), f.get(3, 0)
                        pix = f.get(4, b'')
                        if frame_id is None:
                            frame_id = fid
                        if fid != frame_id and not want_last:
                            continue
                        if fid != frame_id:
                            frame_id = fid
                            frames += 1
                            if len(rows_seen) >= height:
                                pictures.add(hashlib.sha256(frame).digest())
                        off = y * width * 3
                        frame[off:off + len(pix)] = pix
                        rows_seen.update(range(y, y + rows))
                        last_rows = time.time()
                        if (want_frame and not want_last
                                and len(rows_seen) >= height):
                            done = True
        if (want_last and len(rows_seen) >= height
                and time.time() - last_rows > idle):
            break
    sock.close()
    with open(os.path.join(outdir, 'commands.txt'), 'w') as out:
        for dt, data in commands:
            out.write('%02x %s\n' % (dt, data.hex()))
    if frame is not None and rows_seen:
        rgb = bytearray(len(frame))
        rgb[0::3] = frame[2::3]
        rgb[1::3] = frame[1::3]
        rgb[2::3] = frame[0::3]
        with open(os.path.join(outdir, 'frame.ppm'), 'wb') as out:
            out.write(b'P6\n%d %d\n255\n' % (width, height))
            out.write(rgb)
    print('dsi_panel: registered %s, %d commands, %d rows of a frame'
          % (accepted, len(commands), len(rows_seen))
          + (', %d frames, distinct pictures %d'
             % (frames, len(pictures | {hashlib.sha256(frame).digest()}))
             if want_last and frame is not None else ''))
    return 0 if accepted and (commands or rows_seen) else 1


if __name__ == '__main__':
    sys.exit(main(sys.argv))
