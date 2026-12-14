#!/bin/sh
# The DMI (dmi/ and common/) compiled and linked for a bare core with a
# light runtime and run under QEMU without a board: the Cortex-M7 of the
# Arduino GIGA R1's STM32H747 on the machine mps2-an500, and a 32-bit
# RISC-V core (rv32imafc, the ESP32-P4's high-performance cores) on the
# machine virt. The program (ports/dmi/dmi_light_main.adb) gives the DMI
# the messages of the dmi_test scenario whose frame is the golden
# test/golden/planning_fs.sha256, one Tick and one Render; its frame,
# written to the PC by semihosting, is compared with that golden.
#
#   ports/dmi/run.sh              # both architectures
#   ports/dmi/run.sh arm          # one of arm, riscv
#   QEMU_TIME=60 ports/dmi/run.sh # the time limit of a run (s)
#   DMI_PICTURE=driver_id ports/dmi/run.sh   # another picture (pictures/)
#   DMI_PROFILE=1 ports/dmi/run.sh           # and the profile of Render
#
# The picture driver_id (the Driver ID window and its keyboard in Stand
# By) is compared with the golden startup_driver_id; messages_full has no
# golden: its frame's digest is printed. With
# DMI_PROFILE=1 the run is made under the QEMU plugin profile/pc_count.c
# (built with the C compiler beside QEMU's plugin header), which counts
# the instructions per address from the entry of DMI_Core.Render to its
# return; profile/profile.py prints them per subprogram, and the callers
# of GCC's software floating point, into obj/dmi_light/<arch>/run/
# profile.txt (its first lines are printed).
#
# Per architecture it prints the sizes (flash: code, constants and the
# initial values of the variables; RAM: the variables, the frame and the
# stack), the twenty largest objects, the instructions of the Tick and of
# the Render (RISC-V: minstret under -icount; the Cortex-M7: SysTick's
# ticks, calibrated by a loop of 2000000 instructions), the main stack's
# high-water mark, and "frame: equal" or the first pixel that differs.
# Exit status 0 when every frame is equal, 1 on a difference or a
# failure, 77 with a line "dmi-light: SKIPPED: ..." when QEMU, a cross
# toolchain or a runtime is absent (ports/dmi/setup-toolchain.sh installs
# the toolchains and the runtimes): a chain must not read 77 as a pass.
set -e

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
ETCS_TOOLS=${ETCS_TOOLS:-$HOME/.local/share/etcs-dmi}
QEMU_TIME=${QEMU_TIME:-60}
PICTURE=${DMI_PICTURE:-planning_fs}
case $PICTURE in
   planning_fs) GOLDEN_NAME=planning_fs ;;
   driver_id)   GOLDEN_NAME=startup_driver_id ;;
   *)           GOLDEN_NAME= ;;
esac
GOLDEN=$ROOT/test/golden/$GOLDEN_NAME.sha256
SUFFIX=
[ "$PICTURE" != planning_fs ] && SUFFIX=-$PICTURE
SKIPPED=77

# gprbuild: the one on PATH, else the one Alire installed for the host
if ! command -v gprbuild >/dev/null; then
   for d in "$HOME"/.local/share/alire/toolchains/gprbuild_*/bin; do
      [ -x "$d/gprbuild" ] && PATH=$d:$PATH
   done
fi
if ! command -v gprbuild >/dev/null; then
   echo "dmi-light: SKIPPED: no gprbuild (exit status $SKIPPED)"
   exit $SKIPPED
fi

# find tool: the tool on PATH or Homebrew's
find_tool () {
   T=$(command -v "$1" || true)
   [ -z "$T" ] && [ -x "/opt/homebrew/bin/$1" ] && T=/opt/homebrew/bin/$1
   echo "$T"
}

STATUS=0
for ARCH in ${*:-arm riscv}; do
   case $ARCH in
      arm)   TRIPLET=arm-eabi;    CRATE=gnat_arm_elf
             RTS=$ETCS_TOOLS/runtimes/light-cortex-m7df
             QEMU=$(find_tool qemu-system-arm)
             MACHINE="-M mps2-an500" ;;
      riscv) TRIPLET=riscv64-elf; CRATE=gnat_riscv64_elf
             RTS=$ETCS_TOOLS/runtimes/light-rv32imafc
             QEMU=$(find_tool qemu-system-riscv32)
             MACHINE="-M virt -cpu rv32 -m 16M -bios none" ;;
      *)     echo "dmi-light: unknown architecture $ARCH (arm, riscv)"
             exit 1 ;;
   esac
   TOOLCHAIN=
   for d in "$ETCS_TOOLS"/"$CRATE"_16.1.0_*; do
      [ -x "$d/bin/$TRIPLET-gcc" ] && TOOLCHAIN=$d
   done
   if [ -z "$QEMU" ]; then
      echo "dmi-light: SKIPPED: $ARCH: no QEMU for it (exit status $SKIPPED)"
      [ $STATUS -eq 0 ] && STATUS=$SKIPPED
      continue
   fi
   if [ -z "$TOOLCHAIN" ] || [ ! -f "$RTS/adalib/a-stream.ali" ]; then
      echo "dmi-light: SKIPPED: $ARCH: no cross toolchain or runtime (ports/dmi/setup-toolchain.sh; exit status $SKIPPED)"
      [ $STATUS -eq 0 ] && STATUS=$SKIPPED
      continue
   fi

   OUT=$ROOT/obj/dmi_light/$ARCH$SUFFIX
   mkdir -p "$OUT/run"
   # the start and the memory map are not in gprbuild's dependencies
   rm -f "$OUT/dmi_light"
   if ! (cd "$ROOT" && PATH=$TOOLCHAIN/bin:$PATH gprbuild -p -j0 \
           -P ports/dmi/dmi_light.gpr -XDMI_ARCH="$ARCH" -XDMI_PICTURE="$PICTURE" \
           --target="$TRIPLET" --RTS="$RTS") > "$OUT/build.log" 2>&1; then
      tail -20 "$OUT/build.log"
      echo "dmi-light: $ARCH: the build failed (obj/dmi_light/$ARCH/build.log)"
      STATUS=1
      continue
   fi
   MSG='\.(ad[bs]|S|ld):[0-9]+:|warning'
   if grep -E "$MSG" "$OUT/build.log" >/dev/null; then
      grep -E "$MSG" "$OUT/build.log" | head -10
      echo "dmi-light: $ARCH: the build has messages (obj/dmi_light/$ARCH/build.log)"
      STATUS=1
      continue
   fi
   # memcpy, memmove and memset are Mem_C's (ports/mem), never the runtime's
   if ! sh "$ROOT/ports/mem/check_map.sh" "$OUT/dmi_light.map" "dmi-light: $ARCH"; then
      STATUS=1
      continue
   fi
   ELF=$OUT/dmi_light

   echo "== $ARCH ($TRIPLET, $(basename "$RTS"), $QEMU $MACHINE)"
   "$TOOLCHAIN/bin/$TRIPLET-size" -A "$ELF" | awk '
      $1 == ".vectors" || $1 == ".text" || $1 == ".rodata" { flash += $2 }
      $1 == ".data" { flash += $2; ram += $2 }
      $1 == ".bss" || $1 == ".stack" { ram += $2 }
      $1 ~ /^\.(vectors|text|rodata|data|bss|stack)$/ { printf "%-9s %8d B\n", $1, $2 }
      END { printf "flash %d B of 2097152, RAM %d B of 1048576\n", flash, ram }'
   echo "the twenty largest objects (B, kind, name):"
   # the linker's symbols (the stack's bounds, RISC-V's global pointer)
   # are no objects
   "$TOOLCHAIN/bin/$TRIPLET-nm" -S --size-sort -r -C --radix=d "$ELF" | \
      awk '$4 !~ /^__(stack_|global_pointer)/' | head -20 | \
      awk '{ printf "  %8d %s %s\n", $2 + 0, $3, $4 }'

   PLUGIN=
   if [ -n "$DMI_PROFILE" ]; then
      QINC=$(cd "$(dirname "$QEMU")/../include" && pwd)
      SO=$ROOT/obj/dmi_light/pc_count.so
      UNDEF=
      [ "$(uname)" = Darwin ] && UNDEF="-undefined dynamic_lookup"
      # shellcheck disable=SC2046,SC2086
      if ! ${CC:-cc} -O2 -Wall -Wextra -shared -fPIC $UNDEF -I"$QINC" \
            $(pkg-config --cflags glib-2.0) -o "$SO" \
            "$ROOT/ports/dmi/profile/pc_count.c"; then
         echo "dmi-light: the profile's plugin did not build"
         exit 1
      fi
      set -- $(python3 "$ROOT/ports/dmi/profile/profile.py" \
                  "$TOOLCHAIN/bin/$TRIPLET-objdump" "$ELF" --marks)
      PLUGIN="-plugin $SO,start=$1,stop=$2,out=$OUT/run/pc_count.txt"
   fi

   cd "$OUT/run"
   rm -f frame.bin
   # shellcheck disable=SC2086
   "$QEMU" $MACHINE -nographic -monitor none -serial none -icount shift=0 \
      -semihosting-config enable=on,target=native $PLUGIN \
      -kernel "$ELF" > run.log 2>&1 &
   QP=$!
   N=0
   while kill -0 $QP 2>/dev/null && [ $N -lt "$QEMU_TIME" ]; do
      sleep 1
      N=$((N + 1))
   done
   if kill -0 $QP 2>/dev/null; then
      kill $QP
      echo "dmi-light: $ARCH: the run did not end within $QEMU_TIME s"
      STATUS=1
      cd "$ROOT"
      continue
   fi
   RUN=0
   wait $QP || RUN=$?
   cd "$ROOT"
   if [ $RUN -ne 0 ]; then
      cat "$OUT/run/run.log"
      echo "dmi-light: $ARCH: the program ended with status $RUN (10 + a fault's number; 3: an exception)"
      STATUS=1
      continue
   fi
   # the counters: per 2000000 instructions of the calibration loop
   awk '
      /^spin/   { spin = $NF }
      /^tick:/  { tick = $NF }
      /^render:/ { render = $NF }
      /^stack:/ { stack = $NF }
      END {
         f = 2000000 / spin
         printf "instructions: Tick %d, Render %d (%.3f a count of the counter)\n", tick * f, render * f, f
         printf "main stack: %d B used\n", stack }' "$OUT/run/run.log"
   if [ -n "$DMI_PROFILE" ]; then
      python3 "$ROOT/ports/dmi/profile/profile.py" \
         "$TOOLCHAIN/bin/$TRIPLET-objdump" "$ELF" "$OUT/run/pc_count.txt" \
         > "$OUT/run/profile.txt"
      head -30 "$OUT/run/profile.txt"
      grep -A20 '^software' "$OUT/run/profile.txt"
   fi
   if [ -z "$GOLDEN_NAME" ]; then
      echo "frame: $PICTURE, sha256 $(shasum -a 256 "$OUT/run/frame.bin" | cut -d' ' -f1)"
      continue
   fi
   if python3 - "$OUT/run/frame.bin" "$GOLDEN" "$GOLDEN_NAME" <<'EOF'
import hashlib, sys
frame = open(sys.argv[1], "rb").read()
golden = open(sys.argv[2]).read().split()[0]
digest = hashlib.sha256(frame).hexdigest()
if digest == golden:
    print("frame: equal to the golden %s (%s)" % (sys.argv[3], digest))
    sys.exit(0)
print("frame: differs from the golden %s: %s, %d bytes, golden %s"
      % (sys.argv[3], digest, len(frame), golden))
host = sys.argv[2].replace(".sha256", ".actual")
try:
    other = open(host, "rb").read()
except OSError:
    print("  the host's frame: DUMP=1 obj/dmi_test writes %s" % host)
    sys.exit(1)
for i, (a, b) in enumerate(zip(frame, other)):
    if a != b:
        print("  first pixel that differs: x %d, y %d: colour %d, the host's %d"
              % (i % 640, i // 640, a, b))
        break
sys.exit(1)
EOF
   then :; else STATUS=1; fi
done
exit $STATUS
