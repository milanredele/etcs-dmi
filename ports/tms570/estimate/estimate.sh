#!/bin/sh
# The time of the on-board's cycle on the TMS570LC4357 estimated from the
# instructions the target's code executes under QEMU and the cycle tables
# of ARM DDI 0460D Appendix B (estimate.py says which number is the
# manual's, the data sheet's or assumed).
#
#   ports/tms570/estimate/estimate.sh <sequence> ...   # a name or a .scn path
#   ports/tms570/estimate/estimate.sh --selftest       # the known loop
#
# Per sequence: the runner records it (S076_RECORD, as qemu_replay.sh);
# the replay (qemu/qemu_replay.adb, with retained.on: the kept image taken
# after every Tick) runs under QEMU with the plugin cycle_trace.c, which
# counts the instructions of every call of EVC_Core.Tick, Handle_Input,
# Take_Outputs and Take_Retained (the marks: their entries and the
# replay's return addresses, from the disassembly); a second run writes
# the instruction streams of the worst Tick, the median one and the
# cycle before each (which warms the caches); estimate.py prints the
# counts and an estimate per traced cycle, then the data of the worst
# and the median cycle per object of the linked image (its symbols: the
# lines touched, the accesses, the misses; the profile stores as a group
# and at half their elements' size). The files stay in
# obj/qemu/estimate/<sequence>/. Exits 0, 1 on a failure, 77 with a line
# "estimate: SKIPPED: ..." without the emulator, the cross toolchain, a
# C compiler or QEMU's plugin header.
set -e

ROOT=$(cd "$(dirname "$0")/../../.." && pwd)
QEMU_TIME=${QEMU_TIME:-1800}
if [ $# -eq 0 ]; then
   echo "usage: ports/tms570/estimate/estimate.sh <sequence> ... | --selftest"
   exit 2
fi
. "$ROOT/ports/tms570/qemu/setup.sh"
EST=$ROOT/ports/tms570/estimate
WORK=$OUT/estimate
mkdir -p "$WORK"

# the plugin: QEMU's header beside the emulator (Homebrew installs it),
# glib's headers, which it includes
QINC=$(cd "$(dirname "$QEMU")/../include" 2>/dev/null && pwd || true)
GINC=
if command -v pkg-config >/dev/null && pkg-config --exists glib-2.0; then
   GINC=$(pkg-config --cflags glib-2.0)
elif [ -d "$QINC/glib-2.0" ]; then
   GINC="-I$QINC/glib-2.0 -I$QINC/../lib/glib-2.0/include"
fi
CC=${CC:-cc}
if [ ! -f "$QINC/qemu-plugin.h" ] || [ -z "$GINC" ] || ! command -v "$CC" >/dev/null; then
   echo "estimate: SKIPPED: no C compiler, qemu-plugin.h or glib headers (exit status $SKIPPED)"
   exit $SKIPPED
fi
PLUGIN=$WORK/cycle_trace.so
UNDEF=
[ "$(uname)" = Darwin ] && UNDEF="-undefined dynamic_lookup"
# shellcheck disable=SC2086
if ! "$CC" -O2 -Wall -Wextra -shared -fPIC $UNDEF -I"$QINC" $GINC \
      -o "$PLUGIN" "$EST/cycle_trace.c" > "$WORK/plugin.log" 2>&1 \
   || [ -s "$WORK/plugin.log" ]; then
   cat "$WORK/plugin.log"
   echo "estimate: the plugin did not build cleanly"
   exit 1
fi

# Run $1 under the emulator as qemu_run does, with the plugin and its
# arguments $2, in the current directory
run_traced() {
   "$QEMU" -M none -m 8M -cpu cortex-r5f,cfgend=on -nographic \
      -monitor none -serial none -icount shift=0 \
      -semihosting-config enable=on,target=native \
      -plugin "$PLUGIN,$2" \
      -device loader,file="$1",cpu-num=0 > run.log 2>&1 || {
      S=$?
      cat run.log
      echo "estimate: the run ended with status $S"
      exit 1
   }
}

if [ "$1" = --selftest ]; then
   # the known loop, little-endian, alone: N iterations of load, add,
   # store, subtract, branch (known_loop.S)
   N=1000
   arm-eabi-gcc -nostdlib -mcpu=cortex-r5 -marm -DITERATIONS=$N \
      -Wl,-Ttext=0 -o "$WORK/known_loop" "$EST/known_loop.S"
   arm-eabi-objdump -d "$WORK/known_loop" > "$WORK/known_loop.dis"
   START=$(sed -n 's/^\([0-9a-f]*\) <known_loop>:$/\1/p' "$WORK/known_loop.dis")
   RESUME=$(sed -n 's/^ *\([0-9a-f]*\):.*bl.*<known_loop>$/\1/p' "$WORK/known_loop.dis")
   RESUME=$(printf '%x' $((0x$RESUME + 4)))
   cd "$WORK"
   "$QEMU" -M none -m 8M -cpu cortex-r5f -nographic -monitor none \
      -serial none -icount shift=0 -semihosting-config enable=on,target=native \
      -plugin "$PLUGIN,mark=loop:$START:$RESUME,trace=loop:1,out=$WORK/known" \
      -device loader,file="$WORK/known_loop",cpu-num=0 > run.log 2>&1
   python3 "$EST/estimate.py" selftest --dis "$WORK/known_loop.dis" \
      --trace "$WORK/known.loop.1.bin" --iterations $N
   exit $?
fi

if [ ! -x "$ROOT/obj/evc_s076_run" ]; then
   echo "estimate: obj/evc_s076_run absent (gprbuild -P etcsdmi.gpr)"
   exit 1
fi
qemu_build
ELF=$QEMU_BIN/qemu_replay
arm-eabi-objdump -d "$ELF" > "$WORK/replay.dis"
arm-eabi-objdump -h "$ELF" > "$WORK/sections.txt"
arm-eabi-nm -S -n "$ELF" > "$WORK/symbols.txt"
# the stores of EVC_Profiles.Store_T (lx_s and suit_s are of other types)
STORES='^evc_(track_(description|conditions)__(ssp|grad|asp|tsr|adh|pbd|cond|traction|current|bmm|platform)_s|profiles__empty_store)$'
MARKS=$(python3 "$EST/estimate.py" marks "$WORK/replay.dis")

for SEQ in "$@"; do
   NAME=$(basename "$SEQ" .scn)
   DIR=$WORK/$NAME
   mkdir -p "$DIR"
   rm -f "$DIR"/record.bin* "$DIR"/outputs.bin "$DIR"/trace.*
   (cd "$ROOT" && S076_RECORD="$DIR/record.bin" obj/evc_s076_run "$SEQ" > /dev/null) || true
   if [ ! -s "$DIR/record.bin" ]; then
      echo "$NAME: no record"
      exit 1
   fi
   cd "$DIR"
   touch retained.on
   run_traced "$ELF" "$MARKS,out=$DIR/trace"
   python3 "$ROOT/ports/tms570/qemu/compare_replay.py" outputs.bin record.bin.out \
      > compare.txt || { cat compare.txt; echo "$NAME: the outputs differ"; exit 1; }
   python3 "$EST/estimate.py" counts "$DIR/trace.counts" > counts.txt
   sed "s|$DIR/||" counts.txt | grep -v '^  WORST='
   sed -n 's/^qemu_replay: counter per Tick: /the replay'"'"'s counter per Tick (the plugin'"'"'s + the instructions between the two counter reads outside Tick): /p' run.log
   W=$(sed -n 's/^  WORST=\([0-9]*\) MEDIAN=.*/\1/p' counts.txt)
   M=$(sed -n 's/^  WORST=[0-9]* MEDIAN=\([0-9]*\)/\1/p' counts.txt)
   TR=""
   for C in $((W - 1)) "$W" $((M - 1)) "$M"; do
      [ "$C" -ge 1 ] && TR="$TR,trace=tick:$C"
   done
   run_traced "$ELF" "$MARKS$TR,trace=retained:$W,out=$DIR/trace"
   for C in "$W" "$M"; do
      WARM=
      [ -f "$DIR/trace.tick.$((C - 1)).bin" ] && WARM="--warm $DIR/trace.tick.$((C - 1)).bin"
      # shellcheck disable=SC2086
      python3 "$EST/estimate.py" cycle --dis "$WORK/replay.dis" \
         --sections "$WORK/sections.txt" --trace "$DIR/trace.tick.$C.bin" \
         $WARM --label "$NAME cycle $C"
   done
   python3 "$EST/estimate.py" cycle --dis "$WORK/replay.dis" --top 5 \
      --sections "$WORK/sections.txt" --trace "$DIR/trace.retained.$W.bin" \
      --label "$NAME Take_Retained after cycle $W"
   # the data lines and misses of the same two cycles per object of the
   # image, the profile stores (EVC_Track_Description, EVC_Track_Conditions
   # and Empty_Store) as a group, and their elements at half the size
   for C in "$W" "$M"; do
      WARM=
      [ -f "$DIR/trace.tick.$((C - 1)).bin" ] && WARM="--warm $DIR/trace.tick.$((C - 1)).bin"
      # shellcheck disable=SC2086
      python3 "$EST/estimate.py" objects --sections "$WORK/sections.txt" \
         --syms "$WORK/symbols.txt" --trace "$DIR/trace.tick.$C.bin" $WARM \
         --label "$NAME cycle $C" --group "profile stores=$STORES" \
         --group 'the stack=no symbol: the stack' --shrink "$STORES:0.5"
   done
   cd "$ROOT"
done
