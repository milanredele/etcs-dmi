#!/bin/sh
# Install Espressif's ESP Emulator (esp-emu, Apache-2.0, the release pinned
# below) outside the repository, for ports/esp32p4/run.sh: it emulates the
# ESP32-P4 with the chip's own mask ROM built in. A test tool, as QEMU is
# for ports/dmi and ports/tms570: nothing of it is copied into the
# repository. Idempotent: an installed one is found and kept.
#
#   ETCS_TOOLS   install prefix (default ~/.local/share/etcs-dmi)
#
# The archive for the host (macOS on Apple silicon, Linux on x86-64 or
# AArch64) is fetched from the project's release page, its SHA-256 checked
# against the one below (the release's own listing, read 2026-12-13)
# before it is unpacked into $ETCS_TOOLS/esp-emu-<version>/. A settings
# file with the emulator's background self-update off is written beside
# it: run.sh passes it, so that the pinned version stays the one run.
set -e

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
ETCS_TOOLS=${ETCS_TOOLS:-$HOME/.local/share/etcs-dmi}
VERSION=1.5.0
DIR=$ETCS_TOOLS/esp-emu-$VERSION
SITE=https://github.com/espressif/esp-emulator/releases/download/v$VERSION

case "$ETCS_TOOLS/" in
   "$ROOT"/*) echo "ETCS_TOOLS must be outside the repository" >&2; exit 1 ;;
esac

case "$(uname -s) $(uname -m)" in
   "Darwin arm64")
      TRIPLE=aarch64-apple-darwin
      SHA=92be71a6952934ce0c44dd96754fe94b30156b3e7212edd185ad48de076f3336 ;;
   "Linux x86_64")
      TRIPLE=x86_64-unknown-linux-gnu
      SHA=6913e0dca08023ed0e298499a05ef05518feecfca8c6812ca93ebd9fe5adb9c9 ;;
   "Linux aarch64")
      TRIPLE=aarch64-unknown-linux-gnu
      SHA=db3547cd824963a517a372cd646b63e4182110102934b5a02072af57de9cf48f ;;
   *) echo "esp-emu $VERSION: no release for $(uname -s) $(uname -m)" >&2
      exit 1 ;;
esac
NAME=esp-emu-$VERSION-$TRIPLE
EMU=$DIR/$NAME/esp-emu

mkdir -p "$DIR"
if [ ! -f "$DIR/settings.json" ]; then
   echo '{"autoupdate": false}' > "$DIR/settings.json"
fi
if [ -x "$EMU" ]; then
   echo "esp-emu $VERSION: installed, $EMU"
   exit 0
fi

ARCHIVE=$DIR/$NAME.tar.gz
if [ ! -f "$ARCHIVE" ]; then
   curl -fL --retry 2 -o "$ARCHIVE.part" "$SITE/$NAME.tar.gz"
   mv "$ARCHIVE.part" "$ARCHIVE"
fi
if command -v sha256sum >/dev/null; then
   GOT=$(sha256sum "$ARCHIVE" | cut -d' ' -f1)
else
   GOT=$(shasum -a 256 "$ARCHIVE" | cut -d' ' -f1)
fi
if [ "$GOT" != "$SHA" ]; then
   echo "esp-emu $VERSION: $ARCHIVE has SHA-256 $GOT, expected $SHA" >&2
   echo "(the archive is left there for a look; delete it to fetch again)" >&2
   exit 1
fi
tar -xzf "$ARCHIVE" -C "$DIR"
[ -x "$EMU" ] || { echo "esp-emu $VERSION: $EMU missing after unpacking" >&2; exit 1; }
echo "esp-emu $VERSION: installed, $EMU"
