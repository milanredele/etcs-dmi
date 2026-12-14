#!/bin/sh
# The worst-case stack of the DMI on the Cortex-M7, on the on-board's tool
# (ports/tms570/stack.py): builds the trial program of ports/dmi for the
# Cortex-M7 (light-cortex-m7df) with GCC's stack usage and call graph of
# every unit (-fstack-usage -fcallgraph-info=su,da) and reports the
# frames, the runtime reached and the worst-case depth from each entry
# point of DMI_Core a host calls: Initialise, Handle_Message, Tick,
# Render, Take_Outbox (and the elaboration).
#
#   ports/dmi/stack.sh                   # build, report, fail above 32 KiB
#   STACK_BUDGET=8192 ports/dmi/stack.sh # another budget
#   STACK_NO_BUILD=1 ports/dmi/stack.sh  # report on the last build
#
# The result is a bound, checked against the DMI's budget (32 KiB, the
# user's decision of 2026-12-13; the margin printed). What does not
# carry over from the on-board: the DMI's code has indirect calls, the
# dispatching Ada.Streams.Write of Display.Screen.Write, Write_Raw and
# DMI_Core.Flush_Outbox, entry points of a host with a stream (the TCP
# host, the tests) that no entry point of a bare board reaches: the tool
# lists them apart and fails into a lower bound should one be reached
# (--indirect-ok); a frame GCC reports as dynamic has its bound below
# (--dynamic), any other fails the tool; a recursion fails it as it does
# for the on-board, but for the runtime's Float'Decompose (under logf),
# which calls itself once for a denormal (--self-once: its frame counted
# twice). Not counted: the secondary stack of the light runtime (the
# results of functions returning a string), a static area of its own.
# The program's start (ports/dmi/arm/start.S) is not analysed: it calls
# the main once. Exit 77 with "dmi-stack: SKIPPED: ..." without the
# cross toolchain or runtime.
#
# The DMI's board is the ESP32-P4 (RV32, the riscv program of ports/dmi
# on light-rv32imafc, the board's switches): each core is measured with
# its own runtime, libgcc and disassembly, against the same budget
# (DMI_STACK_ARCH="arm riscv", the default, or one of them). Beside
# each figure: the light runtime's secondary stack, one of the size the
# binder gives (the runtime's default, Runtime_Default_Sec_Stack_Size),
# and no interrupt frame (no interrupt is enabled by the DMI's programs
# today: a handler's frame comes on top when one is). On RV32 the
# runtime's disassembly is read with its local labels inside their
# function, "jr" by a register and "j" to a function (ports/tms570/
# stack.py): the runtime's last-chance handler, which the analysis takes
# in place of the program's own, then reaches putchar and __gnat_exit,
# which no library read holds (--outside): the RV32 figure is a lower
# bound and the budget's check fails until the program's own handler is
# counted.
set -e

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
ETCS_TOOLS=${ETCS_TOOLS:-$HOME/.local/share/etcs-dmi}
if ! command -v gprbuild >/dev/null; then
   for d in "$HOME"/.local/share/alire/toolchains/gprbuild_*/bin; do
      [ -x "$d/gprbuild" ] && PATH=$d:$PATH
   done
fi

# The frames and the worst case of the core $1 (arm or riscv); returns
# the tool's status, 77 without its toolchain or runtime
measure() {
   case $1 in
      arm) RTS=$ETCS_TOOLS/runtimes/light-cortex-m7df
           TRIPLET=arm-eabi; CRATE=gnat_arm_elf
           LIBGCC=lib/gcc/arm-eabi/16.1.0/thumb/v7e-m+dp/hard/libgcc.a ;;
      riscv) OUTSIDE="--outside putchar --outside __gnat_exit"
           RTS=$ETCS_TOOLS/runtimes/light-rv32imafc
           TRIPLET=riscv64-elf; CRATE=gnat_riscv64_elf
           LIBGCC=lib/gcc/riscv64-elf/16.1.0/rv32imafc/ilp32f/libgcc.a ;;
      *) echo "dmi-stack: unknown architecture $1 (arm, riscv)"
         return 1 ;;
   esac
   TOOLCHAIN=
   for d in "$ETCS_TOOLS"/${CRATE}_16.1.0_*; do
      [ -x "$d/bin/$TRIPLET-objdump" ] && TOOLCHAIN=$d
   done
   if [ -z "$TOOLCHAIN" ] || [ ! -f "$RTS/adalib/a-stream.ali" ]; then
      echo "dmi-stack: $1: SKIPPED: no cross toolchain or runtime (ports/dmi/setup-toolchain.sh)"
      return 77
   fi
   OUT=$ROOT/obj/dmi_light/$1
   STACK=$ROOT/obj/dmi_light/stack-$1
   if [ -z "${STACK_NO_BUILD:-}" ]; then
      mkdir -p "$OUT"
      if ! (cd "$ROOT" && PATH=$TOOLCHAIN/bin:$PATH gprbuild -f -p -j0 \
              -P ports/dmi/dmi_light.gpr -XDMI_ARCH="$1" \
              --target="$TRIPLET" --RTS="$RTS" \
              -cargs:Ada -fstack-usage -fcallgraph-info=su,da) \
            > "$OUT/stack-build.log" 2>&1; then
         tail -20 "$OUT/stack-build.log"
         echo "dmi-stack: the build failed (obj/dmi_light/$1/stack-build.log)"
         return 1
      fi
   fi
   # the objects and call graphs of the DMI's units (dmi/, common/, and
   # the memory routines of ports/mem), not the trial program's own (its
   # main, pictures and semihosting, which calls into the start)
   rm -rf "$STACK"
   mkdir -p "$STACK"
   for ci in "$OUT"/*.ci; do
      case $(basename "$ci") in
         dmi_light_*|b__dmi_light_main.ci|target_host.ci) continue ;;
      esac
      cp "$ci" "${ci%.ci}.o" "$STACK/"
   done
   echo "== $1 ($TRIPLET, $(basename "$RTS"))"
   # shellcheck disable=SC2086
   python3 "$ROOT/ports/tms570/stack.py" \
      --objdir "$STACK" --rts "$RTS" \
      --objdump "$TOOLCHAIN/bin/$TRIPLET-objdump" \
      --libgcc "$TOOLCHAIN/$LIBGCC" \
      --budget "${STACK_BUDGET:-32768}" --top "${STACK_TOP:-20}" --indirect-ok \
      $DYNAMIC $OUTSIDE \
      --self-once system__fat_flt__attr_float__decompose \
      --entry dmi_core__initialise --entry dmi_core__handle_message \
      --entry dmi_core__tick --entry dmi_core__render \
      --entry dmi_core__take_outbox $EXTRA || return $?
   SS=$(sed -n 's/.*Runtime_Default_Sec_Stack_Size : constant Size_Type := \([0-9]*\);.*/\1/p' \
        "$RTS/gnat/s-parame.ads")
   echo "dmi-stack: $1: beside it the secondary stack, ${SS:-?} B (the binder's one, the runtime's default), and no interrupt frame (none enabled)"
}

# The frames GCC reports as dynamic, each with its bound (bytes above the
# static part GCC gives), from the allocations of the object's code
# (a "sub sp, sp, rN" each, located by its line):
# - Display.E_Area.Draw: Draw_Messages inlined, its two temporaries of
#   "hh:mm" (Two (Hour) & ":" & Two (Minute), Two at most 2 characters
#   of Image (N mod 100)): at most 5 wide characters, 10 B, 16 with the
#   alignment of 8, each: 2 x 16.
# - Display.G_Area.Draw: five temporaries of the inlined drawers: the
#   local time and the ETA "hh:mm:ss" (8 wide characters, 16 B; the
#   local time twice), the stopping point's name (DMI_ATO.Max_Name 32
#   wide characters, 64 B), the dwell time's seconds (":", "0" and the
#   image of a Natural, 10 digits: 12 wide characters, 24 B): 3 x 16 +
#   64 + 24 = 136, not freed between them: 160.
# - DMI_Core.Handle_Message: "dynamic,bounded" (Apply_Text inlined): the
#   bound is GCC's own number, nothing above it.
# - DMI_Data_Entry.Render: the completion question (Draw_Echo_Line and
#   the window inlined): Entry_Complete_Before & the title & After, the
#   longest pair of the three languages 17 characters (German "Eingabe "
#   and " beendet?"), the title at most Max_Label 30: 47 wide
#   characters, 94 B, 96 aligned; an intermediate as large: 192.
DYNAMIC="--dynamic display__e_area__draw=32"
DYNAMIC="$DYNAMIC --dynamic display__g_area__draw=160"
DYNAMIC="$DYNAMIC --dynamic dmi_core__handle_message=0"
DYNAMIC="$DYNAMIC --dynamic dmi_data_entry__render=192"

# The budget: 32 KiB (the user's decision of 2026-12-13), the tool
# fails above it and prints the margin, for each core; the script fails
# when one fails, and exits 77 only when every core was skipped
EXTRA="$*"
STATUS=77
for A in ${DMI_STACK_ARCH:-arm riscv}; do
   R=0
   measure "$A" || R=$?
   case $R in
      0) [ "$STATUS" = 77 ] && STATUS=0 ;;
      77) ;;
      *) STATUS=1 ;;
   esac
done
exit $STATUS
