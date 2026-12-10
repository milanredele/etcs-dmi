#!/usr/bin/env python3
"""Check the frames of the network layers of ports/net with an implementation
of their own.

Runs `obj/net_test --dump`, which prints the frames its units built, and
checks every one here without them: python3's struct lays out the Ethernet
II header, the ARP packet (RFC 826), the IPv4 header (RFC 791) and the UDP
header (RFC 768) from the fields the dump names, this file's RFC 1071 sum
(the whole sum folded once at the end, where the Ada unit folds at every
word) gives the checksums, zlib.crc32 gives the frame check sequence the
test's controller model computes; a datagram's frame must be the same bytes
as the one built here, and its checksums must verify.

What this is not: the kernel's own bytes. Sending or capturing a raw frame
needs privileges the tests do not have (a raw socket, BPF); the first
interoperation with another stack is a board or a tap device.

Usage: test/tools/net_frames.py [path of net_test]
"""

import struct
import subprocess
import sys
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def rfc1071(data: bytes) -> int:
    """The one's complement sum of 16-bit words, folded once at the end."""
    if len(data) % 2:
        data += b"\0"
    total = sum(struct.unpack("!%dH" % (len(data) // 2), data))
    while total >> 16:
        total = (total & 0xFFFF) + (total >> 16)
    return total


def checksum(data: bytes) -> int:
    return ~rfc1071(data) & 0xFFFF


def udp_frame(dst_mac, src_mac, src_ip, dst_ip, sport, dport, ident,
              payload):
    """An Ethernet II frame of an IPv4/UDP datagram, built here."""
    src = struct.pack("!I", src_ip)
    dst = struct.pack("!I", dst_ip)
    ulen = 8 + len(payload)
    pseudo = struct.pack("!4s4sBBH", src, dst, 0, 17, ulen)
    udp = struct.pack("!HHHH", sport, dport, ulen, 0) + payload
    usum = checksum(pseudo + udp) or 0xFFFF
    udp = udp[:6] + struct.pack("!H", usum) + udp[8:]
    ip = struct.pack("!BBHHHBBH4s4s", 0x45, 0, 20 + ulen, ident, 0x4000, 64,
                     17, 0, src, dst)
    ip = ip[:10] + struct.pack("!H", checksum(ip)) + ip[12:]
    frame = dst_mac + src_mac + struct.pack("!H", 0x0800) + ip + udp
    return frame + b"\0" * max(0, 60 - len(frame))


def verify_udp(frame: bytes) -> None:
    """The checksums of a received datagram, verified from its bytes."""
    ip = frame[14:34]
    assert rfc1071(ip) == 0xFFFF, "IPv4 header checksum"
    total = struct.unpack("!H", ip[2:4])[0]
    udp = frame[34:14 + total]
    pseudo = ip[12:20] + struct.pack("!BBH", 0, 17, len(udp))
    assert struct.unpack("!H", udp[4:6])[0] == len(udp), "UDP length"
    assert struct.unpack("!H", udp[6:8])[0] != 0, "UDP checksum sent"
    assert rfc1071(pseudo + udp) == 0xFFFF, "UDP checksum"


def verify_arp(frame: bytes) -> None:
    assert len(frame) == 60, "an ARP frame is padded to 60"
    dst, src, kind = struct.unpack("!6s6sH", frame[:14])
    assert kind == 0x0806, "type ARP"
    htype, ptype, hlen, plen, op, sha, spa, tha, tpa = struct.unpack(
        "!HHBBH6s4s6s4s", frame[14:42])
    assert (htype, ptype, hlen, plen) == (1, 0x0800, 6, 4), "ARP fields"
    assert op in (1, 2), "ARP operation"
    assert sha == src, "the sender is the frame's source"
    if op == 1:
        assert dst == b"\xff" * 6 and tha == b"\0" * 6, "a request"
    else:
        assert dst == tha, "a reply to its asker"
    assert frame[42:] == b"\0" * 18, "padding"


def main() -> int:
    program = sys.argv[1] if len(sys.argv) > 1 else str(ROOT / "obj/net_test")
    if not Path(program).exists():
        print("net_frames: %s not built" % program)
        return 1
    out = subprocess.run([program, "--dump"], capture_output=True, text=True,
                         check=True).stdout
    built = arp = fcs = 0
    for line in out.splitlines():
        words = line.split()
        kind = words[0]
        if kind == "fcs":
            data = bytes.fromhex(words[1])
            assert zlib.crc32(data) == int(words[2]), "FCS: " + line[:60]
            fcs += 1
        elif kind == "arp":
            verify_arp(bytes.fromhex(words[1]))
            arp += 1
        elif kind == "udp":
            (dst_mac, src_mac, src_ip, dst_ip, sport, dport, ident,
             payload, frame) = words[1:]
            frame = bytes.fromhex(frame)
            ours = udp_frame(bytes.fromhex(dst_mac), bytes.fromhex(src_mac),
                             int(src_ip), int(dst_ip), int(sport),
                             int(dport), int(ident),
                             bytes.fromhex(payload[1:]))
            assert frame == ours, "datagram differs: " + line[:80]
            verify_udp(frame)
            built += 1
        else:
            raise AssertionError("unknown line: " + line[:60])
    if built == 0 or arp == 0 or fcs == 0:
        print("net_frames: the dump is missing a kind of frame")
        return 1
    print("net_frames: %d datagram frames the same bytes as python3's struct"
          " built them, their checksums verified; %d ARP frames; %d FCS"
          " against zlib.crc32: ok" % (built, arp, fcs))
    return 0


if __name__ == "__main__":
    sys.exit(main())
