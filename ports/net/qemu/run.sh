#!/bin/sh
# The back-to-back loop of the network layers (test/src/net_loop) compiled
# for the TMS570 (the switches of ports/tms570/build.sh, its light
# runtime), linked BE-8 and run under QEMU's Cortex-R5F like
# ports/tms570/qemu.sh; its line is compared with the host's
# (obj/net_test). Equal digests: the same frames' bytes on the big-endian
# target as on the little-endian host.
#
#   ports/net/qemu/run.sh       # build, run, compare: the two lines, the status
#
# Skips, succeeding, when qemu-system-arm or the cross toolchain is absent.
set -e

ROOT=$(cd "$(dirname "$0")/../../.." && pwd)
ETCS_TOOLS=${ETCS_TOOLS:-$HOME/.local/share/etcs-dmi}
RTS=$ETCS_TOOLS/runtimes/light-tms570lc

if [ -n "${QEMU_SYSTEM_ARM:-}" ]; then
   QEMU=$QEMU_SYSTEM_ARM
else
   QEMU=$(command -v qemu-system-arm || true)
   [ -z "$QEMU" ] && [ -x /opt/homebrew/bin/qemu-system-arm ] && \
      QEMU=/opt/homebrew/bin/qemu-system-arm
fi
if [ -z "$QEMU" ] || [ ! -x "$QEMU" ]; then
   echo "net qemu: skipped: no qemu-system-arm"
   exit 0
fi
TOOLCHAIN=
for d in "$ETCS_TOOLS"/gnat_arm_elf_16.1.0_*; do
   [ -x "$d/bin/arm-eabi-gcc" ] && TOOLCHAIN=$d
done
if [ -z "$TOOLCHAIN" ] || [ ! -f "$RTS/adalib/libgnat.a" ]; then
   echo "net qemu: skipped: no cross toolchain (ports/tms570/setup-toolchain.sh)"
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
HOST_PATH=$PATH
PATH=$TOOLCHAIN/bin:$GPRBUILD_BIN:$PATH
export PATH

TARGET_FLAGS="-mbig-endian -mbe32 -marm -mcpu=cortex-r5 -mfpu=vfpv3-d16 -mfloat-abi=hard"
OUT=$ROOT/obj/net_qemu
mkdir -p "$OUT/run"
cd "$ROOT"
# shellcheck disable=SC2086
if ! gprbuild -p -j0 -P ports/net/qemu/net_qemu.gpr --target=arm-eabi \
      --RTS="$RTS" --subdirs=qemu -XLOADER=USER \
      -cargs $TARGET_FLAGS -O2 -ffunction-sections -fdata-sections \
      -largs $TARGET_FLAGS -Wl,--gc-sections > "$OUT/build.log" 2>&1; then
   tail -20 "$OUT/build.log"
   echo "net qemu: the build failed (obj/net_qemu/build.log)"
   exit 1
fi
MSG='\.(ad[bs]|S):[0-9]+:[0-9]+:|ld: warning|ld:.*warning'
if grep -E "$MSG" "$OUT/build.log" >/dev/null; then
   grep -E "$MSG" "$OUT/build.log" | head -10
   echo "net qemu: the build has messages (obj/net_qemu/build.log)"
   exit 1
fi

cd "$OUT/run"
"$QEMU" -M none -m 8M -cpu cortex-r5f,cfgend=on -nographic \
   -monitor none -serial none -icount shift=0 \
   -semihosting-config enable=on,target=native \
   -device loader,file="$OUT/qemu/net_qemu",cpu-num=0 > run.log 2>&1 &
QP=$!
N=0
while kill -0 $QP 2>/dev/null && [ $N -lt 120 ]; do
   sleep 1
   N=$((N + 1))
done
if kill -0 $QP 2>/dev/null; then
   kill $QP
   echo "net qemu: no end within 120 s"
fi
status=0
wait $QP || status=$?
target=$(sed -n 's/^net_qemu: //p' run.log)
PATH=$HOST_PATH
host=$("$ROOT/obj/net_test" | sed -n 's/^net_test: //p' | grep '^loop ')
echo "target: $target"
echo "host:   $host"
if [ "$status" -ne 0 ] || [ -z "$target" ] || [ "$target" != "$host" ]; then
   echo "net qemu: differ (exit $status, obj/net_qemu/run/run.log)"
   exit 1
fi
echo "net qemu: equal"
