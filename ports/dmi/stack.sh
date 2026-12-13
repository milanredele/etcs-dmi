#!/bin/sh
# The worst-case stack of the DMI on the Cortex-M7, on the on-board's tool
# (ports/tms570/stack.py): builds the trial program of ports/dmi for the
# Cortex-M7 (light-cortex-m7df) with GCC's stack usage and call graph of
# every unit (-fstack-usage -fcallgraph-info=su,da) and reports the
# frames, the runtime reached and the worst-case depth from each entry
# point of DMI_Core a host calls: Initialise, Handle_Message, Tick,
# Render, Take_Outbox (and the elaboration).
#
#   ports/dmi/stack.sh                   # build and report
#   STACK_BUDGET=8192 ports/dmi/stack.sh # and fail above a budget
#   STACK_NO_BUILD=1 ports/dmi/stack.sh  # report on the last build
#
# What does not carry over from the on-board: the DMI's code has indirect
# calls (the dispatching Ada.Streams.Write of Display.Screen.Write and of
# DMI_Core's outbox, used by the hosts with a stream): they are listed and
# what they call is not counted (--indirect-ok); a frame GCC reports as
# dynamic (a copy of a Symbol.T, a string of a length known at run time)
# has no bound argued yet: it is counted at its static part and listed,
# and the worst case printed is a lower bound (--dynamic-lower); a
# recursion fails the tool as it does for the on-board, but for the
# runtime's Float'Decompose (under logf), which calls itself once for a
# denormal (--self-once: its frame counted twice). The program's start
# (ports/dmi/arm/start.S) is not analysed: it calls the main once. Exit 77
# with "dmi-stack: SKIPPED: ..." without the cross toolchain or runtime.
set -e

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
ETCS_TOOLS=${ETCS_TOOLS:-$HOME/.local/share/etcs-dmi}
RTS=$ETCS_TOOLS/runtimes/light-cortex-m7df
TOOLCHAIN=
for d in "$ETCS_TOOLS"/gnat_arm_elf_16.1.0_*; do
   [ -x "$d/bin/arm-eabi-objdump" ] && TOOLCHAIN=$d
done
if [ -z "$TOOLCHAIN" ] || [ ! -f "$RTS/adalib/a-stream.ali" ]; then
   echo "dmi-stack: SKIPPED: no cross toolchain or runtime (ports/dmi/setup-toolchain.sh; exit status 77)"
   exit 77
fi
if ! command -v gprbuild >/dev/null; then
   for d in "$HOME"/.local/share/alire/toolchains/gprbuild_*/bin; do
      [ -x "$d/gprbuild" ] && PATH=$d:$PATH
   done
fi

OUT=$ROOT/obj/dmi_light/arm
STACK=$ROOT/obj/dmi_light/stack
if [ -z "${STACK_NO_BUILD:-}" ]; then
   mkdir -p "$OUT"
   if ! (cd "$ROOT" && PATH=$TOOLCHAIN/bin:$PATH gprbuild -f -p -j0 \
           -P ports/dmi/dmi_light.gpr -XDMI_ARCH=arm \
           --target=arm-eabi --RTS="$RTS" \
           -cargs:Ada -fstack-usage -fcallgraph-info=su,da) \
         > "$OUT/stack-build.log" 2>&1; then
      tail -20 "$OUT/stack-build.log"
      echo "dmi-stack: the build failed (obj/dmi_light/arm/stack-build.log)"
      exit 1
   fi
fi
# the objects and call graphs of the DMI's units (dmi/, common/, and the
# memset of ports/dmi), not the trial program's own (its main, pictures
# and semihosting, which calls into the start)
rm -rf "$STACK"
mkdir -p "$STACK"
for ci in "$OUT"/*.ci; do
   case $(basename "$ci") in
      dmi_light_*|b__dmi_light_main.ci|target_host.ci) continue ;;
   esac
   cp "$ci" "${ci%.ci}.o" "$STACK/"
done

exec python3 "$ROOT/ports/tms570/stack.py" \
   --objdir "$STACK" --rts "$RTS" \
   --objdump "$TOOLCHAIN/bin/arm-eabi-objdump" \
   --libgcc "$TOOLCHAIN/lib/gcc/arm-eabi/16.1.0/thumb/v7e-m+dp/hard/libgcc.a" \
   --budget "${STACK_BUDGET:-0}" --top "${STACK_TOP:-20}" --indirect-ok --dynamic-lower \
   --self-once system__fat_flt__attr_float__decompose \
   --entry dmi_core__initialise --entry dmi_core__handle_message \
   --entry dmi_core__tick --entry dmi_core__render \
   --entry dmi_core__take_outbox "$@"
