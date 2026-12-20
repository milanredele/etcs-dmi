#!/bin/sh
# The programs for the DMI's board, Waveshare's ESP32-P4 kit: the first
# program and its probe (ports/esp32p4/first) or the DMI (ports/esp32p4/dmi),
# built with the RISC-V cross compiler and the light runtime light-rv32imafc
# that ports/dmi/setup-toolchain.sh installs, and packed by
# ports/esp32p4/tools/esp_image.py into the image the chip's ROM loads from
# flash offset 0x2000 (the DMI's code apart, for flash offset 0x10000). The
# build without a message, the sizes and the image read back are what is
# checked here; ports/esp32p4/run.sh runs them under Espressif's ESP
# Emulator.
#
#   ports/esp32p4/build.sh        # obj/esp32p4/first/first.bin, probe.bin
#   ports/esp32p4/build.sh dmi    # obj/esp32p4/dmi-planning_fs/dmi.bin and
#                                 # dmi.xip (DMI_PICTURE as in ports/dmi)
#   ports/esp32p4/build.sh echo   # obj/esp32p4/eth/echo.bin: the EMAC's
#                                 # driver and ports/net echoing UDP
#   ports/esp32p4/build.sh link   # obj/esp32p4/link/link.bin and link.xip:
#                                 # the DMI's box with its link to the
#                                 # on-board over the EMAC (ports/esp32p4/link)
#   ports/esp32p4/build.sh dsi    # obj/esp32p4/dsi/dsi.bin and dsi.xip: the
#                                 # display's driver and the panel's start
#                                 # (ports/esp32p4/dsi)
#   ports/esp32p4/build.sh picture  # obj/esp32p4/picture/picture.bin and
#                                 # picture.xip: the DMI's planning_fs on the
#                                 # panel's frame (ports/esp32p4/picture)
#   ports/esp32p4/build.sh i2c    # obj/esp32p4/i2c/i2c.bin: the I2C bus,
#                                 # the panel's power and the touch
#                                 # (ports/esp32p4/i2c)
#   ports/esp32p4/build.sh psram  # obj/esp32p4/psram-emulator/psram.bin
#                                 # (psram-board with ESP32P4_HOST=board):
#                                 # the external RAM's supply, controller
#                                 # and memory test (ports/esp32p4/psram)
#   ports/esp32p4/build.sh clock  # obj/esp32p4/clock/clock.bin: the core's
#                                 # clock measured, switched to the PLL and
#                                 # measured again (ports/esp32p4/clock)
#
# ESP32P4_HOST chooses what differs between the chip and the emulator in
# every program (the clock's cross-check, the PSRAM's commands): emulator
# (the default, what run.sh runs), board (what board.sh is given), fault
# (the clock's forced fault, run.sh link's red case).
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

# dsi and picture keep their objects apart per host (their projects'
# Object_Dir): obj/esp32p4/dsi, dsi-board, dsi-fault
case ${ESP32P4_HOST:-emulator} in
   board) HOST_DIR=-board ;;
   fault) HOST_DIR=-fault ;;
   *)     HOST_DIR= ;;
esac
case ${1:-first} in
   first) PROJECT=first/esp32p4_first.gpr; EXE=first
          OUT=$ROOT/obj/esp32p4/first ;;
   dmi)   PICTURE=${DMI_PICTURE:-planning_fs}
          PROJECT=dmi/esp32p4_dmi.gpr; EXE=dmi
          OUT=$ROOT/obj/esp32p4/dmi-$PICTURE ;;
   echo)  PROJECT=eth/esp32p4_eth.gpr; EXE=echo
          case ${ESP32P4_HOST:-emulator} in
             board) OUT=$ROOT/obj/esp32p4/eth-board ;;
             *)     OUT=$ROOT/obj/esp32p4/eth ;;
          esac ;;
   link)  PROJECT=link/esp32p4_link.gpr; EXE=link
          case ${ESP32P4_HOST:-emulator} in
             board) OUT=$ROOT/obj/esp32p4/link-board ;;
             fault) OUT=$ROOT/obj/esp32p4/link-fault ;;
             *)     OUT=$ROOT/obj/esp32p4/link ;;
          esac ;;
   dsi)   PROJECT=dsi/esp32p4_dsi.gpr; EXE=dsi
          OUT=$ROOT/obj/esp32p4/dsi$HOST_DIR ;;
   picture) PROJECT=picture/esp32p4_picture.gpr; EXE=picture
          OUT=$ROOT/obj/esp32p4/picture$HOST_DIR ;;
   i2c)   PROJECT=i2c/esp32p4_i2c.gpr; EXE=i2c
          OUT=$ROOT/obj/esp32p4/i2c ;;
   psram) PROJECT=psram/esp32p4_psram.gpr; EXE=psram
          case ${ESP32P4_HOST:-emulator} in
             board) OUT=$ROOT/obj/esp32p4/psram-board ;;
             *)     OUT=$ROOT/obj/esp32p4/psram-emulator ;;
          esac ;;
   clock) PROJECT=clock/clock_probe.gpr; EXE=clock
          OUT=$ROOT/obj/esp32p4/clock ;;
   supply) PROJECT=supply/esp32p4_supply.gpr; EXE=supply
          OUT=$ROOT/obj/esp32p4/supply ;;
   watchdog) PROJECT=supply/esp32p4_supply.gpr; EXE=watchdog
          OUT=$ROOT/obj/esp32p4/supply ;;
   *)   echo "esp32p4: unknown program $1 (first, dmi, echo, link, dsi, picture, i2c, psram, clock, supply)"; exit 1 ;;
esac
mkdir -p "$OUT"
# the start and the memory map are not in gprbuild's dependencies
rm -f "$OUT/$EXE" "$OUT/$EXE.bin" "$OUT/$EXE.xip" "$OUT/probe"
# a test's variant (ESP32P4_TEST) or a host other than the last built
# here: every unit compiled again (the variants' files may share a time
# stamp, which is all gprbuild compares; clock, i2c and supply keep one
# object directory for both hosts)
VARIANT="${ESP32P4_TEST:-none} ${ESP32P4_HOST:-emulator}"
FORCE=
LAST_VARIANT="none emulator"
[ -f "$OUT/variant" ] && LAST_VARIANT=$(cat "$OUT/variant")
[ "$LAST_VARIANT" = "$VARIANT" ] || FORCE=-f
echo "$VARIANT" > "$OUT/variant"
if ! (cd "$ROOT" && PATH=$TOOLCHAIN/bin:$PATH gprbuild -p -j0 $FORCE \
        -P "ports/esp32p4/$PROJECT" ${PICTURE:+-XDMI_PICTURE="$PICTURE"} \
        -XESP32P4_HOST="${ESP32P4_HOST:-emulator}" \
        -XESP32P4_TEST="${ESP32P4_TEST:-none}" \
        --target="$TRIPLET" --RTS="$RTS") > "$OUT/build.log" 2>&1; then
   tail -20 "$OUT/build.log"
   echo "esp32p4: the build failed ($OUT/build.log)"
   exit 1
fi
MSG='\.(ad[bs]|S|ld):[0-9]+:|warning'
if grep -E "$MSG" "$OUT/build.log" >/dev/null; then
   grep -E "$MSG" "$OUT/build.log" | head -10
   echo "esp32p4: the build has messages ($OUT/build.log)"
   exit 1
fi
# memcpy, memmove and memset are Mem_C's (ports/mem), never the runtime's
sh "$ROOT/ports/mem/check_map.sh" "$OUT/$EXE.map" "esp32p4: $EXE" || exit 1

"$TOOLCHAIN/bin/$TRIPLET-size" -A "$OUT/$EXE" | \
   awk '$1 ~ /^\.(loader|text|rodata|data|bss|stack)$/ { printf "%-8s %7d B at 0x%08x\n", $1, $2, $3 }'
if [ "$EXE" = echo ] || [ "$EXE" = i2c ] || [ "$EXE" = psram ] || [ "$EXE" = clock ] || [ "$EXE" = supply ] || [ "$EXE" = watchdog ]; then
   python3 -I "$ROOT/ports/esp32p4/tools/esp_image.py" "$OUT/$EXE" "$OUT/$EXE.bin"
else
   python3 -I "$ROOT/ports/esp32p4/tools/esp_image.py" "$OUT/$EXE" "$OUT/$EXE.bin" \
      --xip "$OUT/$EXE.xip"
fi
python3 -I "$ROOT/ports/esp32p4/tools/esp_image.py" --check "$OUT/$EXE.bin"
if [ "$EXE" = dmi ] || [ "$EXE" = link ] || [ "$EXE" = dsi ] || [ "$EXE" = picture ]; then
   echo "esp32p4: built; to flash: write_flash 0x2000 $OUT/$EXE.bin 0x10000 $OUT/$EXE.xip"
   exit 0
elif [ "$EXE" = echo ] || [ "$EXE" = i2c ] || [ "$EXE" = psram ] || [ "$EXE" = clock ] || [ "$EXE" = supply ] || [ "$EXE" = watchdog ]; then
   echo "esp32p4: built; to flash: write_flash 0x2000 $OUT/$EXE.bin"
   exit 0
fi
python3 -I "$ROOT/ports/esp32p4/tools/esp_image.py" "$OUT/probe" "$OUT/probe.bin"
echo "esp32p4: built; to flash, on the bench's PC with the kit's UART port:"
echo "  esptool.py --chip esp32p4 -p <port> -b 460800 write_flash 0x2000 obj/esp32p4/first/first.bin"
echo "  then a terminal at 115200 bit/s on the same port, and the RESET key"
