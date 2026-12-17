#!/bin/sh
# Install the two cross toolchains of the DMI's bare-board trial and their
# light runtimes with Ada.Streams outside the repository. Idempotent: what
# is already in place is kept (delete a directory below to redo its step).
#
#   ETCS_TOOLS   install prefix (default ~/.local/share/etcs-dmi)
#
# 1. gnat_arm_elf 16.1.0 and gnat_riscv64_elf 16.1.0 (GNAT FSF, Alire's
#    community index) are fetched with `alr get` into $ETCS_TOOLS, as
#    ports/tms570/setup-toolchain.sh fetches the first; alr's default
#    toolchain selection is left alone: the compilers are put on PATH by
#    the scripts that use them, ports/dmi/run.sh and ports/dmi/stack.sh
#    (both), ports/esp32p4/build.sh (the RISC-V one). The RISC-V one
#    builds 32-bit code too (multilibs rv32imac/ilp32, rv32imafc/ilp32f).
# 2. The light runtimes light-cortex-m7df (the Arduino GIGA R1's
#    STM32H747) and light-rv32imafc (the ESP32-P4's high-performance
#    cores) are shipped without Ada.Streams, which common/ and dmi/ need
#    for their byte types. Each is copied to $ETCS_TOOLS/runtimes/<name>,
#    Ada.Streams and Ada.IO_Exceptions are added to its gnat_user source
#    directory from an embedded runtime of the same toolchain, and it is
#    rebuilt with its own build.py. Neither runtime has a start: the
#    trial's start and memory map are ports/dmi/<arch>/.
set -e

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
ETCS_TOOLS=${ETCS_TOOLS:-$HOME/.local/share/etcs-dmi}
GNAT_VERSION=16.1.0

case "$ETCS_TOOLS/" in
   "$ROOT"/*) echo "ETCS_TOOLS must be outside the repository" >&2; exit 1 ;;
esac
mkdir -p "$ETCS_TOOLS/runtimes"

# find_toolchain crate triplet: the directory alr made for the crate
find_toolchain () {
   for d in "$ETCS_TOOLS"/"$1"_"$GNAT_VERSION"_*; do
      if [ -x "$d/bin/$2-gcc" ]; then echo "$d"; return; fi
   done
}

# toolchain crate triplet: find it, else fetch it with alr
toolchain () {
   T=$(find_toolchain "$1" "$2")
   if [ -z "$T" ]; then
      command -v alr >/dev/null || { echo "alr (Alire) not on PATH" >&2; exit 1; }
      # Never inside the repository: alr would rewrite config/ there.
      (cd "$ETCS_TOOLS" && alr -n get "$1=$GNAT_VERSION") >&2
      T=$(find_toolchain "$1" "$2")
      [ -n "$T" ] || { echo "$1 not found after alr get" >&2; exit 1; }
   fi
   echo "$T"
}

# runtime toolchain triplet name donor: the runtime name with Ada.Streams
# added from the shipped runtime donor, rebuilt in $ETCS_TOOLS/runtimes
runtime () {
   SHIPPED=$1/$2/lib/gnat
   RTS=$ETCS_TOOLS/runtimes/$3
   if [ ! -f "$RTS/adalib/a-stream.ali" ] || [ ! -f "$RTS/adalib/libgnat.a" ]; then
      [ -d "$SHIPPED/$3" ] || { echo "$SHIPPED/$3 missing" >&2; exit 1; }
      rm -rf "$RTS"
      cp -R "$SHIPPED/$3" "$RTS"
      for f in a-stream.ads a-stream.adb a-ioexce.ads; do
         cp "$SHIPPED/$4/gnat/$f" "$RTS/gnat_user/$f"
      done
      (cd "$RTS" && PATH=$1/bin:$PATH python3 build.py) \
         > "$ETCS_TOOLS/runtimes/$3.build.log" 2>&1 || {
         echo "runtime build failed, see $ETCS_TOOLS/runtimes/$3.build.log" >&2
         exit 1
      }
   fi
   echo "runtime:   $RTS"
}

ARM=$(toolchain gnat_arm_elf arm-eabi)
RISCV=$(toolchain gnat_riscv64_elf riscv64-elf)
runtime "$ARM" arm-eabi light-cortex-m7df embedded-stm32f769disco
runtime "$RISCV" riscv64-elf light-rv32imafc embedded-polarfiresoc
echo "toolchain: $ARM ($("$ARM/bin/arm-eabi-gcc" --version | head -1))"
echo "toolchain: $RISCV ($("$RISCV/bin/riscv64-elf-gcc" --version | head -1))"
