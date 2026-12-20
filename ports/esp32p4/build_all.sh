#!/bin/sh
# Every program of the DMI's board, Waveshare's ESP32-P4 kit, built by
# ports/esp32p4/build.sh in every test variant (ESP32P4_TEST) for both hosts
# (ESP32P4_HOST emulator and board), one after the other; the first build
# that fails ends the run with its log's last lines, so that a variant that
# no longer builds (a region outgrown, a unit changed under it) is seen.
#
#   ports/esp32p4/build_all.sh            # every program
#   ports/esp32p4/build_all.sh dsi psram  # these programs only
#
# The variants are read where the projects name them: the values of
# Variant_T in the program's project (dsi, picture, psram, supply), the
# directories of ports/esp32p4/dmi/variant for dmi and link (their projects
# take any name there), none alone for the others. Each program's default
# (none) is built last for each host, so that the object directories are
# left as build.sh's default build leaves them.
#
# Exit status 0 when every build passed, 1 on the first failure, 77 with a
# line "esp32p4: SKIPPED: ..." when build.sh skips (no toolchain).
set -e

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
DIR=$ROOT/ports/esp32p4
LOG=$ROOT/obj/esp32p4/build_all.log
mkdir -p "$ROOT/obj/esp32p4"
: > "$LOG"

# the values of the project's type Variant_T, none first
typed () {
   sed -n '/type Variant_T is/,/);/p' "$1" | grep -o '"[a-z0-9_]*"' | tr -d '"'
}

variants () {
   case $1 in
      dsi)     typed "$DIR/dsi/esp32p4_dsi.gpr" ;;
      picture) typed "$DIR/picture/esp32p4_picture.gpr" ;;
      psram)   typed "$DIR/psram/esp32p4_psram.gpr" ;;
      supply|watchdog) typed "$DIR/supply/esp32p4_supply.gpr" ;;
      dmi|link) ls "$DIR/dmi/variant" ;;
      *)       echo none ;;
   esac
}

PROGRAMS=${*:-first dmi echo link dsi picture i2c psram clock supply watchdog}
N=0
START=$(date +%s)
for P in $PROGRAMS; do
   for H in emulator board; do
      # the default last
      for V in $(variants "$P" | grep -v '^none$') none; do
         R=0
         ESP32P4_TEST=$V ESP32P4_HOST=$H sh "$DIR/build.sh" "$P" \
            > "$ROOT/obj/esp32p4/build_one.txt" 2>&1 || R=$?
         cat "$ROOT/obj/esp32p4/build_one.txt" >> "$LOG"
         if [ $R -eq 77 ]; then
            grep SKIPPED "$ROOT/obj/esp32p4/build_one.txt"
            exit 77
         elif [ $R -ne 0 ]; then
            tail -8 "$ROOT/obj/esp32p4/build_one.txt"
            echo "esp32p4: build_all: $P, variant $V, host $H failed (after $N builds; $LOG)"
            exit 1
         fi
         N=$((N + 1))
      done
   done
done
echo "esp32p4: build_all: $N builds of $PROGRAMS passed in $(($(date +%s) - START)) s"
