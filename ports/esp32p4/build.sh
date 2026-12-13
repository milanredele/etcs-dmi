#!/bin/sh
# The first program for the DMI's board, Waveshare's ESP32-P4 kit
# (ports/esp32p4/first), built with the RISC-V cross compiler and the light
# runtime light-rv32imafc that ports/dmi/setup-toolchain.sh installs, and
# packed by ports/esp32p4/tools/esp_image.py into the image the chip's ROM
# loads from flash offset 0x2000. Nothing of it runs on this host (no
# emulator has the ESP32-P4): the build without a message, the sizes and the
# image read back are what is checked here.
#
#   ports/esp32p4/build.sh        # obj/esp32p4/first/first.bin
#
# Exit status 0 when the image is built and reads back, 1 on a failure or a
# message of the build, 77 with a line "esp32p4: SKIPPED: ..." when gprbuild,
# the toolchain or the runtime is absent: a chain must not read 77 as a pass.
# The flashing is the user's, with Espressif's esptool on the bench's PC (the
# kit's "UART" USB-C port, the CH343P bridge; the line printed at the end).
set -e

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
ETCS_TOOLS=${ETCS_TOOLS:-$HOME/.local/share/etcs-dmi}
SKIPPED=77
RTS=$ETCS_TOOLS/runtimes/light-rv32imafc
TRIPLET=riscv64-elf

if ! command -v gprbuild >/dev/null; then
   for d in "$HOME"/.local/share/alire/toolchains/gprbuild_*/bin; do
      [ -x "$d/gprbuild" ] && PATH=$d:$PATH
   done
fi
if ! command -v gprbuild >/dev/null; then
   echo "esp32p4: SKIPPED: no gprbuild (exit status $SKIPPED)"
   exit $SKIPPED
fi
TOOLCHAIN=
for d in "$ETCS_TOOLS"/gnat_riscv64_elf_16.1.0_*; do
   [ -x "$d/bin/$TRIPLET-gcc" ] && TOOLCHAIN=$d
done
if [ -z "$TOOLCHAIN" ] || [ ! -f "$RTS/adalib/a-stream.ali" ]; then
   echo "esp32p4: SKIPPED: no RISC-V toolchain or runtime (ports/dmi/setup-toolchain.sh; exit status $SKIPPED)"
   exit $SKIPPED
fi

OUT=$ROOT/obj/esp32p4/first
mkdir -p "$OUT"
# the start and the memory map are not in gprbuild's dependencies
rm -f "$OUT/first" "$OUT/first.bin"
if ! (cd "$ROOT" && PATH=$TOOLCHAIN/bin:$PATH gprbuild -p -j0 \
        -P ports/esp32p4/first/esp32p4_first.gpr \
        --target="$TRIPLET" --RTS="$RTS") > "$OUT/build.log" 2>&1; then
   tail -20 "$OUT/build.log"
   echo "esp32p4: the build failed (obj/esp32p4/first/build.log)"
   exit 1
fi
MSG='\.(ad[bs]|S|ld):[0-9]+:|warning'
if grep -E "$MSG" "$OUT/build.log" >/dev/null; then
   grep -E "$MSG" "$OUT/build.log" | head -10
   echo "esp32p4: the build has messages (obj/esp32p4/first/build.log)"
   exit 1
fi

"$TOOLCHAIN/bin/$TRIPLET-size" -A "$OUT/first" | \
   awk '$1 ~ /^\.(text|rodata|data|bss|stack)$/ { printf "%-8s %7d B at 0x%08x\n", $1, $2, $3 }'
python3 -I "$ROOT/ports/esp32p4/tools/esp_image.py" "$OUT/first" "$OUT/first.bin"
python3 -I "$ROOT/ports/esp32p4/tools/esp_image.py" --check "$OUT/first.bin"
echo "esp32p4: built; to flash, on the bench's PC with the kit's UART port:"
echo "  esptool.py --chip esp32p4 -p <port> -b 460800 write_flash 0x2000 obj/esp32p4/first/first.bin"
echo "  then a terminal at 115200 bit/s on the same port, and the RESET key"
