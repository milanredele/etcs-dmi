#!/bin/sh
# The on-board compiled as for the TMS570 (the switches of build.sh, the
# same light runtime), linked BE-8 with the bench's environment of sim/
# and run under QEMU's Cortex-R5F on the machine "none": the DMI frames
# of the bench's scenario against the host's golden
# test/golden/evc/bench_onboard.sha256 (ports/tms570/qemu/: the project,
# the main, the start and the memory map).
#
#   ports/tms570/qemu.sh          # build, run, compare: one line, the status
#   QEMU_TIME=120 ports/tms570/qemu.sh   # the time limit of the run (s)
#
# Prints "equal" or the first difference (the cycle, the port, the frame;
# the host's frames from EVC_DUMP=dir obj/evc_test when obj/evc_test is
# built) and exits 0 when equal, 1 otherwise. Skips, succeeding, when
# qemu-system-arm or the cross toolchain is absent.
#
# Why the link differs from the board's: QEMU's v7 cores run BE-8 (code
# little endian, data big endian), not the BE-32 of the TMS570; ld --be8
# turns the same big-endian objects into a BE-8 image (the compiler's
# -mbe32 only selects the link's format). The runtime's crt0 and loader
# scripts set up the chip's registers, absent on the machine "none":
# qemu/qemu_start.S and qemu/qemu.ld replace them (-XLOADER=USER).
set -e

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
ETCS_TOOLS=${ETCS_TOOLS:-$HOME/.local/share/etcs-dmi}
RTS=$ETCS_TOOLS/runtimes/light-tms570lc
QEMU_TIME=${QEMU_TIME:-120}

# QEMU_SYSTEM_ARM names the emulator; else qemu-system-arm on PATH or
# Homebrew's
if [ -n "${QEMU_SYSTEM_ARM:-}" ]; then
   QEMU=$QEMU_SYSTEM_ARM
else
   QEMU=$(command -v qemu-system-arm || true)
   [ -z "$QEMU" ] && [ -x /opt/homebrew/bin/qemu-system-arm ] && \
      QEMU=/opt/homebrew/bin/qemu-system-arm
fi
if [ -z "$QEMU" ] || [ ! -x "$QEMU" ]; then
   echo "qemu: skipped: no qemu-system-arm"
   exit 0
fi
TOOLCHAIN=
for d in "$ETCS_TOOLS"/gnat_arm_elf_16.1.0_*; do
   [ -x "$d/bin/arm-eabi-gcc" ] && TOOLCHAIN=$d
done
if [ -z "$TOOLCHAIN" ] || [ ! -f "$RTS/adalib/libgnat.a" ]; then
   echo "qemu: skipped: no cross toolchain (ports/tms570/setup-toolchain.sh)"
   exit 0
fi
GPRBUILD_BIN=
if command -v gprbuild >/dev/null; then
   GPRBUILD_BIN=$(dirname "$(command -v gprbuild)")
else
   for d in "$HOME"/.local/share/alire/toolchains/gprbuild_*/bin; do
      [ -x "$d/gprbuild" ] && GPRBUILD_BIN=$d
   done
fi
PATH=$TOOLCHAIN/bin:$GPRBUILD_BIN:$PATH
export PATH

# the switches of build.sh, to the letter
TARGET_FLAGS="-mbig-endian -mbe32 -marm -mcpu=cortex-r5 -mfpu=vfpv3-d16 -mfloat-abi=hard"

OUT=$ROOT/obj/qemu
mkdir -p "$OUT/run"
cd "$ROOT"
# shellcheck disable=SC2086
if ! gprbuild -p -j0 -P ports/tms570/qemu/evc_qemu.gpr --target=arm-eabi \
      --RTS="$RTS" --subdirs=qemu -XLOADER=USER \
      -cargs $TARGET_FLAGS -O2 -ffunction-sections -fdata-sections \
      -largs $TARGET_FLAGS -Wl,--gc-sections > "$OUT/build.log" 2>&1; then
   tail -20 "$OUT/build.log"
   echo "qemu: the build failed (obj/qemu/build.log)"
   exit 1
fi
ELF=$OUT/qemu/qemu_bench
# a message of the compilers or of the linker (the binder's, of the
# restrictions tolerated by -t, are expected: qemu/evc_qemu.gpr)
MSG='\.(ad[bs]|S):[0-9]+:[0-9]+:|ld: warning|ld:.*warning'
if grep -E "$MSG" "$OUT/build.log" >/dev/null; then
   grep -E "$MSG" "$OUT/build.log" | head -10
   echo "qemu: the build has messages (obj/qemu/build.log)"
   exit 1
fi

cd "$OUT/run"
rm -f frames.bin
"$QEMU" -M none -m 8M -cpu cortex-r5f,cfgend=on -nographic \
   -monitor none -serial none -icount shift=0 \
   -semihosting-config enable=on,target=native \
   -device loader,file="$ELF",cpu-num=0 > run.log 2>&1 &
QP=$!
N=0
while kill -0 $QP 2>/dev/null && [ $N -lt "$QEMU_TIME" ]; do
   sleep 1
   N=$((N + 1))
done
if kill -0 $QP 2>/dev/null; then
   kill $QP
   wait $QP || true
   cat run.log
   echo "qemu: the run did not end within $QEMU_TIME s"
   exit 1
fi
STATUS=0
wait $QP || STATUS=$?
cat run.log
if [ "$STATUS" -ne 0 ]; then
   echo "qemu: the program ended with status $STATUS (10 + vector: a trap; 3: an exception)"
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
