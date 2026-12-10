#!/bin/sh
# The on-board compiled as for the TMS570 (the switches of build.sh, the
# same light runtime), linked BE-8 with the bench's environment of sim/
# and run under QEMU's Cortex-R5F on the machine "none": the DMI frames
# of the bench's scenario against the host's golden
# test/golden/evc/bench_onboard.sha256 (ports/tms570/qemu/: the project,
# the main, the start and the memory map; qemu/setup.sh the tools and the
# build shared with qemu_replay.sh).
#
#   ports/tms570/qemu.sh          # build, run, compare: one line, the status
#   QEMU_TIME=120 ports/tms570/qemu.sh   # the time limit of the run (s)
#
# Prints "equal" or the first difference (the cycle, the port, the frame;
# the host's frames from EVC_DUMP=dir obj/evc_test when obj/evc_test is
# built) and exits 0 when equal, 1 otherwise. Without qemu-system-arm or
# the cross toolchain it prints "qemu: SKIPPED: ..." and exits 77: a
# chain tells a skip from a pass by that status.
#
# Why the link differs from the board's: QEMU's v7 cores run BE-8 (code
# little endian, data big endian), not the BE-32 of the TMS570; ld --be8
# turns the same big-endian objects into a BE-8 image (the compiler's
# -mbe32 only selects the link's format). The runtime's crt0 and loader
# scripts set up the chip's registers, absent on the machine "none":
# qemu/qemu_start.S and qemu/qemu.ld replace them (-XLOADER=USER).
set -e

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
QEMU_TIME=${QEMU_TIME:-120}
. "$ROOT/ports/tms570/qemu/setup.sh"

qemu_build
ELF=$OUT/qemu/qemu_bench

cd "$OUT/run"
rm -f frames.bin
qemu_run "$ELF"
cat run.log
if [ "$QEMU_STATUS" -ne 0 ]; then
   echo "qemu: the program ended with status $QEMU_STATUS (10 + vector: a trap; 3: an exception)"
   exit 1
fi

HOST_DUMP=
if ! python3 "$ROOT/ports/tms570/qemu/compare.py" frames.bin \
      "$ROOT/test/golden/evc/bench_onboard.sha256" >/dev/null; then
   if [ -x "$ROOT/obj/evc_test" ]; then
      mkdir -p host
      (cd "$ROOT" && EVC_DUMP="$OUT/run/host" obj/evc_test > "$OUT/run/host.log" 2>&1) || true
      [ -f host/bench_onboard.bin ] && HOST_DUMP=host/bench_onboard.bin
   fi
fi
# shellcheck disable=SC2086
python3 "$ROOT/ports/tms570/qemu/compare.py" frames.bin \
   "$ROOT/test/golden/evc/bench_onboard.sha256" $HOST_DUMP
