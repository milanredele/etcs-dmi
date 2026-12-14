# Sourced by ports/tms570/qemu.sh and ports/tms570/qemu_replay.sh, with
# ROOT set to the repository: finds the emulator (QEMU) and the cross
# toolchain, and builds the two mains of qemu/evc_qemu.gpr into
# obj/qemu/qemu (qemu_build). Without the emulator or the toolchain it
# prints a line beginning "qemu: SKIPPED:" and exits with status 77,
# which a chain must not read as a pass (0 is a pass, 1 a failure).

ETCS_TOOLS=${ETCS_TOOLS:-$HOME/.local/share/etcs-dmi}
RTS=$ETCS_TOOLS/runtimes/light-tms570lc
SKIPPED=77
# the level (level.sh): another than -O2 builds into obj/qemu/qemu-Os
# and writes its runs under obj/qemu-Os
. "$ROOT/ports/tms570/level.sh"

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
   echo "qemu: SKIPPED: no qemu-system-arm (exit status $SKIPPED)"
   exit $SKIPPED
fi
TOOLCHAIN=
for d in "$ETCS_TOOLS"/gnat_arm_elf_16.1.0_*; do
   [ -x "$d/bin/arm-eabi-gcc" ] && TOOLCHAIN=$d
done
if [ -z "$TOOLCHAIN" ] || [ ! -f "$RTS/adalib/libgnat.a" ]; then
   echo "qemu: SKIPPED: no cross toolchain (ports/tms570/setup-toolchain.sh; exit status $SKIPPED)"
   exit $SKIPPED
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

SUFFIX=$OPT_SUFFIX
OUT=$ROOT/obj/qemu$SUFFIX
# the mains (evc_qemu.gpr's Exec_Dir and the subdirectory of the level)
QEMU_BIN=$ROOT/obj/qemu/qemu$SUFFIX
mkdir -p "$OUT/run"

# Build both mains; on a failure or a message of the compilers or of the
# linker, print it and exit 1
qemu_build() {
   # shellcheck disable=SC2086
   if ! (cd "$ROOT" && gprbuild -p -j0 -P ports/tms570/qemu/evc_qemu.gpr \
         --target=arm-eabi --RTS="$RTS" --subdirs="qemu$SUFFIX" -XLOADER=USER \
         -cargs $TARGET_FLAGS $OPT_FLAG -ffunction-sections -fdata-sections \
         -largs $TARGET_FLAGS -Wl,--gc-sections) > "$OUT/build.log" 2>&1; then
      tail -20 "$OUT/build.log"
      echo "qemu: the build failed (obj/qemu/build.log)"
      exit 1
   fi
   # a message of the compilers or of the linker (the binder's, of the
   # restrictions tolerated by -t, are expected: qemu/evc_qemu.gpr)
   MSG='\.(ad[bs]|S):[0-9]+:[0-9]+:|ld: warning|ld:.*warning'
   if grep -E "$MSG" "$OUT/build.log" >/dev/null; then
      grep -E "$MSG" "$OUT/build.log" | head -10
      echo "qemu: the build has messages (obj/qemu/build.log)"
      exit 1
   fi
   # memcpy, memmove and memset of each main are Mem_C's (ports/mem),
   # never the runtime's (s-memcop.o, s-memmov.o, s-memset.o): a stale
   # object of the unit Mem_C links the runtime's, whose outputs are
   # equal and whose instruction counts are wrong
   for m in qemu_bench qemu_replay; do
      MAP=$QEMU_BIN/$m.map
      if [ "$(grep -A1 -E '^ \.text\.(memcpy|memmove|memset)' "$MAP" | grep -c 'mem_c\.o')" -ne 3 ] \
         || grep -E 's-mem(cop|mov|set)\.o' "$MAP" >/dev/null; then
         echo "qemu: $m does not link memcpy, memmove and memset of Mem_C ($MAP)"
         exit 1
      fi
   done
}

# Run the program $1 under the emulator in the current directory, at
# most QEMU_TIME seconds; its exit status in QEMU_STATUS, its output in
# run.log; exit 1 when the time ran out
qemu_run() {
   "$QEMU" -M none -m 8M -cpu cortex-r5f,cfgend=on -nographic \
      -monitor none -serial none -icount shift=0 \
      -semihosting-config enable=on,target=native \
      -device loader,file="$1",cpu-num=0 > run.log 2>&1 &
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
   QEMU_STATUS=0
   wait $QP || QEMU_STATUS=$?
}
