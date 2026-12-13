#!/usr/bin/env python3
"""The packer of the DMI's ESP32-P4 programs: an ELF of ours into the
image the chip's ROM loads from flash offset 0x2000, in Espressif's
documented format (ports/esp32p4/README.md, "The ROM's boot from flash":
ESP-IDF's App Image Format page and esp_app_format.h, esptool's Firmware
Image Format page, read 2026-12-13). Standard library only.

  esp_image.py ELF IMAGE [--spi-mode dio] [--flash-size 16MB]
               [--min-rev N] [--max-rev N] [--xip FILE]
               (--xip: the ELF's segments at 0x4001_0000 and above, in the
               flash's window, go to FILE for flash offset 0x10000, mapped
               by the program itself; the image holds the others)
  esp_image.py --check IMAGE      # the image read back and verified
  esp_image.py --selftest         # a synthetic ELF packed and checked
  esp_image.py --flash OUT SIZE OFFSET=FILE...   # a whole flash, 0xFF
               elsewhere (what the emulator takes as --firmware)
  esp_image.py --bad KIND IMAGE OUT   # one rule broken: checksum, chip,
               address or digest (what the ROM checks, asked under the
               emulator: ports/esp32p4/run.sh probe)

The image: a 24-byte header (magic 0xE9, the segment count, the SPI mode,
the flash size and frequency nibbles, the entry address, the extended
header with the chip id 0x0012 of the ESP32-P4 and the revision range,
hash_appended 1), one segment per loadable part of the ELF with file
contents (load address, length, data padded with zeros to 4 bytes), zeros
up to one byte less than a multiple of 16, the checksum (0xEF xor every
byte of the segments' data), then the SHA-256 of everything before it.
Nothing of the ELF is mapped from flash: every segment is loaded by the
ROM into L2MEM (0x4FF0_0000 .. 0x4FFB_FFFF), which the packer checks.
"""

import hashlib
import struct
import sys

MAGIC = 0xE9
CHIP_ID_ESP32P4 = 0x0012
MAX_SEGMENTS = 16
CHECKSUM_SEED = 0xEF
WP_PIN_DISABLED = 0xEE
HEADER_LENGTH = 24
L2MEM = (0x4FF00000, 0x4FFC0000)
# the external flash's window of the cache and the MMU (TRM Table 9.3-1),
# and where our programs put their code mapped from flash: offset 0x10000
XIP_WINDOW = (0x40000000, 0x44000000)
XIP_BASE = 0x40010000
SPI_MODES = {"qio": 0, "qout": 1, "dio": 2, "dout": 3}
FLASH_SIZES = {"1MB": 0, "2MB": 1, "4MB": 2, "8MB": 3, "16MB": 4,
               "32MB": 5, "64MB": 6, "128MB": 7}
FLASH_FREQ_40M = 0  # esptool rewrites the mode and size bytes on flashing
EM_RISCV = 0xF3
PT_LOAD = 1


class ImageError(Exception):
    pass


def elf_segments(elf):
    """The entry address and the (address, data) of every PT_LOAD with
    file contents of a 32-bit little-endian RISC-V ELF."""
    if elf[:4] != b"\x7fELF" or elf[4] != 1 or elf[5] != 1:
        raise ImageError("not a 32-bit little-endian ELF")
    (e_machine, _, e_entry, e_phoff, _, _, _, e_phentsize,
     e_phnum) = struct.unpack_from("<HIIIIIHHH", elf, 18)
    if e_machine != EM_RISCV:
        raise ImageError("not a RISC-V ELF (machine %d)" % e_machine)
    segments = []
    for i in range(e_phnum):
        (p_type, p_offset, p_vaddr, _, p_filesz, _, _,
         _) = struct.unpack_from("<IIIIIIII", elf, e_phoff + i * e_phentsize)
        if p_type == PT_LOAD and p_filesz > 0:
            segments.append((p_vaddr, elf[p_offset:p_offset + p_filesz]))
    return e_entry, segments


def pack(entry, segments, spi_mode="dio", flash_size="16MB",
         min_rev=0, max_rev=0xFFFF):
    """The image of the segments [(address, data)] starting at entry."""
    if not 1 <= len(segments) <= MAX_SEGMENTS:
        raise ImageError("%d segments (1 to %d)" % (len(segments),
                                                    MAX_SEGMENTS))
    if not L2MEM[0] <= entry < L2MEM[1]:
        raise ImageError("entry 0x%08x outside L2MEM" % entry)
    header = struct.pack(
        "<BBBBIB3sHBHH4sB", MAGIC, len(segments), SPI_MODES[spi_mode],
        (FLASH_SIZES[flash_size] << 4) | FLASH_FREQ_40M, entry,
        WP_PIN_DISABLED, b"\x00\x00\x00", CHIP_ID_ESP32P4, min_rev // 100,
        min_rev, max_rev, b"\x00" * 4, 1)
    assert len(header) == HEADER_LENGTH
    body = bytearray(header)
    checksum = CHECKSUM_SEED
    for address, data in segments:
        data = bytes(data) + b"\x00" * (-len(data) % 4)
        if address % 4 or not (L2MEM[0] <= address
                               and address + len(data) <= L2MEM[1]):
            raise ImageError("segment 0x%08x+%d outside L2MEM or unaligned"
                             % (address, len(data)))
        body += struct.pack("<II", address, len(data)) + data
        for byte in data:
            checksum ^= byte
    body += b"\x00" * (15 - len(body) % 16)
    body.append(checksum)
    body += hashlib.sha256(body).digest()
    return bytes(body)


def check(image):
    """The image's entry and segments, every rule of the format checked
    (raises ImageError)."""
    if len(image) < HEADER_LENGTH + 32 + 16:
        raise ImageError("too short")
    (magic, count, _, _, entry, wp, _, chip, _, _, _, _,
     hashed) = struct.unpack_from("<BBBBIB3sHBHH4sB", image, 0)
    if magic != MAGIC or chip != CHIP_ID_ESP32P4 or wp != WP_PIN_DISABLED:
        raise ImageError("header: magic 0x%02x, chip 0x%04x" % (magic, chip))
    if hashed != 1:
        raise ImageError("no SHA-256 appended")
    body, digest = image[:-32], image[-32:]
    if hashlib.sha256(body).digest() != digest:
        raise ImageError("SHA-256 differs")
    if len(body) % 16:
        raise ImageError("length before the digest not a multiple of 16")
    at, checksum, segments = HEADER_LENGTH, CHECKSUM_SEED, []
    for _ in range(count):
        address, length = struct.unpack_from("<II", body, at)
        data = body[at + 8:at + 8 + length]
        if len(data) != length or length % 4:
            raise ImageError("segment 0x%08x: length %d" % (address, length))
        for byte in data:
            checksum ^= byte
        segments.append((address, data))
        at += 8 + length
    if len(body) - at != 16 - at % 16 or any(body[at:-1]):
        raise ImageError("padding")
    if body[-1] != checksum:
        raise ImageError("checksum 0x%02x, computed 0x%02x"
                         % (body[-1], checksum))
    return entry, segments


BAD_KINDS = ("checksum", "chip", "address", "digest")


def bad_image(image, kind):
    """A copy of a good image with one rule of the format broken, the
    SHA-256 recomputed unless the digest is the rule: the checksum byte
    changed, the chip id of the ESP32-S3 (0x0009), the first segment's
    load address in the PSRAM's window (0x4800_0000), or the digest
    changed. For asking the ROM which rule it checks."""
    bad = bytearray(image)
    body_end = len(bad) - 32
    if kind == "checksum":
        bad[body_end - 1] ^= 0x5A
    elif kind == "chip":
        struct.pack_into("<H", bad, 12, 0x0009)
    elif kind == "address":
        struct.pack_into("<I", bad, HEADER_LENGTH, 0x48000000)
    elif kind == "digest":
        bad[-1] ^= 0x01
        return bytes(bad)
    else:
        raise ImageError("no bad image of kind %s" % kind)
    bad[body_end:] = hashlib.sha256(bytes(bad[:body_end])).digest()
    return bytes(bad)


def split_xip(segments):
    """The segments the ROM loads (in L2MEM) and the flash's part that the
    program maps itself through the MMU, one to one (the address 0x4000_0000
    + n at flash offset n): the bytes from XIP_BASE to the end of the last
    segment in the flash's window, erased (0xFF) between segments."""
    loaded = [s for s in segments if not XIP_WINDOW[0] <= s[0] < XIP_WINDOW[1]]
    mapped = [s for s in segments if XIP_WINDOW[0] <= s[0] < XIP_WINDOW[1]]
    if not mapped:
        return loaded, b""
    if min(address for address, _ in mapped) < XIP_BASE:
        raise ImageError("a flash segment below 0x%08x" % XIP_BASE)
    end = max(address + len(data) for address, data in mapped)
    if end > XIP_WINDOW[1]:
        raise ImageError("a flash segment beyond the window")
    blob = bytearray(b"\xff" * (end - XIP_BASE))
    for address, data in mapped:
        blob[address - XIP_BASE:address - XIP_BASE + len(data)] = data
    return loaded, bytes(blob)


def flash_image(size, parts):
    """A flash of size bytes erased (0xFF) with each (offset, data) of
    parts written at its offset, as esptool's merge-bin makes it."""
    flash = bytearray(b"\xff" * size)
    for offset, data in parts:
        if offset < 0 or offset + len(data) > size:
            raise ImageError("0x%x+%d outside a flash of %d B"
                             % (offset, len(data), size))
        flash[offset:offset + len(data)] = data
    return bytes(flash)


def synthetic_elf(entry, loads):
    """A minimal ELF: (address, file data, memory size) per PT_LOAD."""
    phoff, phentsize = 52, 32
    offset = phoff + phentsize * len(loads)
    phdrs, payload = b"", b""
    for address, data, memsz in loads:
        phdrs += struct.pack("<IIIIIIII", PT_LOAD, offset + len(payload),
                             address, address, len(data), memsz, 7, 4)
        payload += data
    ident = b"\x7fELF" + bytes([1, 1, 1]) + b"\x00" * 9
    head = ident + struct.pack("<HHIIIIIHHHHHH", 2, EM_RISCV, 1, entry,
                               phoff, 0, 0, 52, phentsize, len(loads),
                               40, 0, 0)
    return head + phdrs + payload


def selftest():
    failures, checks = [], [0]

    def expect(ok, what):
        checks[0] += 1
        if not ok:
            failures.append(what)

    text = bytes(range(1, 6))           # 5 bytes: padded to 8
    data = bytes(range(0x40, 0x50))     # 16 bytes
    elf = synthetic_elf(0x4FF00000, [(0x4FF00000, text, 5),
                                     (0x4FF00100, data, 16),
                                     (0x4FF00200, b"", 64)])
    entry, segments = elf_segments(elf)
    expect(entry == 0x4FF00000 and len(segments) == 2, "ELF read")
    image = pack(entry, segments)
    expect(image[:HEADER_LENGTH] == bytes.fromhex(
        "e9020240" "0000f04f" "ee000000" "1200" "00" "0000" "ffff"
        "00000000" "01"), "header bytes")
    expect(image[24:32] == struct.pack("<II", 0x4FF00000, 8)
           and image[32:40] == text + b"\x00\x00\x00", "first segment")
    expect(image[40:48] == struct.pack("<II", 0x4FF00100, 16)
           and image[48:64] == data, "second segment")
    checksum = 0xEF
    for byte in text + data:
        checksum ^= byte
    expect(len(image) == 112 and image[79] == checksum
           and not any(image[64:79]), "padding and checksum")
    expect(image[80:] == hashlib.sha256(image[:80]).digest(), "digest")
    expect(check(image) == (entry, [(0x4FF00000, text + b"\x00" * 3),
                                    (0x4FF00100, data)]), "read back")
    for at, what in ((33, "a data byte"), (79, "the checksum"),
                     (0, "the magic"), (100, "the digest")):
        bad = bytearray(image)
        bad[at] ^= 0x01
        if at != 100:
            bad[80:] = hashlib.sha256(bytes(bad[:80])).digest()
        try:
            check(bytes(bad))
            expect(False, "a changed %s accepted" % what)
        except ImageError:
            expect(True, what)
    for loads, what in (([(0x4FF00002, text, 5)], "an unaligned address"),
                        ([(0x40000000, text, 5)], "a flash address"),
                        ([(0x4FF00000 + 16 * i, text, 5)
                          for i in range(17)], "17 segments")):
        try:
            pack(*elf_segments(synthetic_elf(0x4FF00000, loads)))
            expect(False, "%s accepted" % what)
        except ImageError:
            expect(True, what)
    try:
        elf_segments(elf[:18] + b"\x28\x00" + elf[20:])
        expect(False, "an ARM ELF accepted")
    except ImageError:
        expect(True, "an ARM ELF")
    for kind in BAD_KINDS:
        try:
            check(bad_image(image, kind))
            expect(kind == "address", "a bad %s accepted" % kind)
        except ImageError:
            expect(kind != "address", "a bad %s refused" % kind)
    loaded, xip = split_xip([(0x4FF00000, b"ab"), (0x40010000, b"cd"),
                             (0x40010008, b"ef")])
    expect(loaded == [(0x4FF00000, b"ab")]
           and xip == b"cd" + b"\xff" * 6 + b"ef", "flash part split")
    flash = flash_image(0x4000, [(0x2000, image)])
    expect(len(flash) == 0x4000 and flash[:0x2000] == b"\xff" * 0x2000
           and flash[0x2000:0x2000 + len(image)] == image
           and flash[0x2000 + len(image):] == b"\xff" * (
               0x2000 - len(image)), "flash image")
    for failure in failures:
        print("esp_image selftest: FAILED: %s" % failure)
    print("esp_image selftest: %d checks, %d failed"
          % (checks[0], len(failures)))
    return 1 if failures else 0


def main(argv):
    if argv[1:] == ["--selftest"]:
        return selftest()
    if len(argv) >= 4 and argv[1] == "--flash":
        parts = []
        for part in argv[4:]:
            offset, name = part.split("=", 1)
            parts.append((int(offset, 0), open(name, "rb").read()))
        open(argv[2], "wb").write(flash_image(int(argv[3], 0), parts))
        return 0
    if len(argv) == 5 and argv[1] == "--bad":
        open(argv[4], "wb").write(bad_image(open(argv[3], "rb").read(),
                                            argv[2]))
        return 0
    if len(argv) == 3 and argv[1] == "--check":
        entry, segments = check(open(argv[2], "rb").read())
        print("entry 0x%08x" % entry)
        for address, data in segments:
            print("segment 0x%08x %d B" % (address, len(data)))
        return 0
    if len(argv) < 3:
        print(__doc__)
        return 2
    options = dict(zip(argv[3::2], argv[4::2]))
    entry, segments = elf_segments(open(argv[1], "rb").read())
    segments, xip = split_xip(segments)
    if xip:
        if "--xip" not in options:
            raise ImageError("segments in the flash's window: --xip FILE")
        open(options["--xip"], "wb").write(xip)
        print("%s: %d B for flash offset 0x%x, mapped at 0x%08x"
              % (options["--xip"], len(xip), XIP_BASE - XIP_WINDOW[0],
                 XIP_BASE))
    image = pack(entry, segments,
                 spi_mode=options.get("--spi-mode", "dio"),
                 flash_size=options.get("--flash-size", "16MB"),
                 min_rev=int(options.get("--min-rev", "0")),
                 max_rev=int(options.get("--max-rev", "65535")))
    open(argv[2], "wb").write(image)
    print("%s: entry 0x%08x, %d segments, %d B"
          % (argv[2], entry, len(segments), len(image)))
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv))
    except ImageError as error:
        print("esp_image: %s" % error)
        sys.exit(1)
