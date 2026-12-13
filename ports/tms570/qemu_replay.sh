#!/bin/sh
# A SUBSET-076 sequence replayed into the on-board compiled as for the
# TMS570, under QEMU's Cortex-R5F: the runner (obj/evc_s076_run, built by
# etcsdmi.gpr) records every call of EVC_Core of the sequence and the
# outputs it took (S076_RECORD, test/src/s076_bench.adb); the replay
# (qemu/qemu_replay.adb, built with qemu.sh's switches and link by
# qemu/setup.sh) makes the same calls on the target's code and writes the
# outputs it took; qemu/compare_replay.py compares the two.
#
#   ports/tms570/qemu_replay.sh <sequence> ...   # a name or a .scn path
#   QEMU_TIME=1800 ports/tms570/qemu_replay.sh ...   # the limit per run (s)
#
# One line per sequence: the runner's outcome, "equal" or the first
# difference, the cycles, the core's cycle counter around EVC_Core.Tick
# alone (worst, the cycle of the worst (the Ticks since the bench's Reset,
# as obj/evc_s076_time.txt counts them), mean: instructions under the
# emulator, not the board's time) and the main stack's high-water mark in
# the cycles. The files stay in obj/qemu/replay/<sequence>/. Exits 0 when
# every replay is equal, 1 otherwise; without qemu-system-arm or the
# cross toolchain it prints "qemu: SKIPPED: ..." and exits 77, which a
# chain must not read as a pass.
set -e

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
QEMU_TIME=${QEMU_TIME:-1800}
if [ $# -eq 0 ]; then
   echo "usage: ports/tms570/qemu_replay.sh <sequence> ..."
   exit 2
fi
. "$ROOT/ports/tms570/qemu/setup.sh"
if [ ! -x "$ROOT/obj/evc_s076_run" ]; then
   echo "qemu_replay: obj/evc_s076_run absent (gprbuild -P etcsdmi.gpr)"
   exit 1
fi

qemu_build
ELF=$QEMU_BIN/qemu_replay
FAILED=0
for SEQ in "$@"; do
   NAME=$(basename "$SEQ" .scn)
   DIR=$OUT/replay/$NAME
   mkdir -p "$DIR"
   rm -f "$DIR/record.bin" "$DIR/record.bin.out" "$DIR/outputs.bin"
   OUTCOME=$(cd "$ROOT" && S076_RECORD="$DIR/record.bin" \
      obj/evc_s076_run "$SEQ" | tail -1)
   if [ ! -s "$DIR/record.bin" ]; then
      echo "$NAME: no record ($OUTCOME)"
      FAILED=1
      continue
   fi
   cd "$DIR"
   qemu_run "$ELF"
   if [ "$QEMU_STATUS" -ne 0 ]; then
      cat run.log
      echo "$NAME: the replay ended with status $QEMU_STATUS (2: the record unread; 3: an exception; 4: records dropped; 10 + vector: a trap)"
      FAILED=1
      continue
   fi
   SAME=$(python3 "$ROOT/ports/tms570/qemu/compare_replay.py" outputs.bin \
      record.bin.out) || FAILED=1
   CYCLES=$(sed -n 's/^qemu_replay: [0-9]* records, \([0-9]*\) cycles.*/\1/p' run.log)
   STACK=$(sed -n 's/.*main stack \([0-9]*\) B in the cycles.*/\1/p' run.log)
   TICK=$(sed -n 's/^qemu_replay: counter per Tick: //p' run.log)
   echo "$NAME: $SAME; $CYCLES cycles; Tick $TICK instructions; main stack $STACK B; runner: ${OUTCOME#*: }"
   cd "$ROOT"
done
exit $FAILED
