#!/bin/sh
# The DMI's board, Waveshare's ESP32-P4 kit, under Espressif's ESP Emulator
# (esp-emu, installed outside the repository by
# ports/esp32p4/setup-emulator.sh): the program built by
# ports/esp32p4/build.sh, packed into the image the chip's ROM starts from
# flash offset 0x2000, run headless with the chip's own mask ROM (built
# into the emulator) and a time limit, its lines on UART0 compared with
# the expected ones.
#
#   ports/esp32p4/run.sh          # first: the first program's three lines
#   ports/esp32p4/run.sh dmi      # the DMI renders planning_fs: the
#                                 # frame's SHA-256 against the golden
#   ports/esp32p4/run.sh probe    # what the ROM leaves and checks: prints
#                                 # the answers, compares nothing
#   ports/esp32p4/run.sh echo     # the EMAC's driver and ports/net: UDP
#                                 # datagrams from the host echoed back
#   ports/esp32p4/run.sh dsi      # the display's driver: the host and the
#                                 # D-PHY up, the panel's commands received
#                                 # by a co-simulated panel (tools/dsi_panel.py),
#                                 # a test picture's frame from the PSRAM
#   ports/esp32p4/run.sh picture  # the DMI's planning_fs on the panel's
#                                 # frame: the frame the co-simulated panel
#                                 # received against the host's picture
#                                 # (ESP32P4_TEST=area: enlarged by area)
#   ports/esp32p4/run.sh i2c     # the I2C bus against register files:
#                                 # the scan, the codec, the panel's power
#                                 # and backlight, the touch's report
#   ports/esp32p4/run.sh restart  # the dmi program's test variants: the
#                                 # guard overwritten and an exception,
#                                 # each restarting the chip (rst:0x3)
#   EMU_TIME=60 ports/esp32p4/run.sh dmi   # the time limit of a run (s)
#
# The flash given to the emulator is a whole flash image as esptool's
# merge-bin makes it: erased (0xFF) but for the image at 0x2000 (and, for
# the DMI, its code at 0x10000, mapped by the program through the MMU).
# The ROM reads the image's header there: byte 0x2002 the SPI mode and
# byte 0x2003 the flash's size and clock (it prints "SPI mode:DIO, clock
# div:2" from them); the bytes 0x0 .. 0x1FFF are erased on a real flash
# too (esptool writes nothing there). An emulator is not the chip: what it
# accepts the chip may refuse, so every result here is "under the
# emulator" and the first hour with the board stays (README.md).
#
# The echo mode opens one port on the host, for as long as that emulator
# runs and no longer (EMU_TIME at most; it is stopped when the datagrams
# are done): the emulator's user network forwards UDP from 127.0.0.1 port
# ESP_ECHO_PORT (15000 by default; the loopback only, never 0.0.0.0) to
# the chip's 10.0.2.2 port 5000, and the host's datagrams leave from
# 127.0.0.1 port 5001 (tools/udp_echo.py); restrict=yes keeps every
# connection the chip would start from the host's network.
#
# Exit status 0 when every expected line came, 1 on a difference or a
# failure, 77 with a line "esp32p4: SKIPPED: ..." when the emulator, the
# toolchain or gprbuild is absent: a chain must not read 77 as a pass.
set -e

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
ETCS_TOOLS=${ETCS_TOOLS:-$HOME/.local/share/etcs-dmi}
EMU_VERSION=1.5.0
EMU_TIME=${EMU_TIME:-30}
MODE=${1:-first}
SKIPPED=77
PY="python3 -I"
PACK=$ROOT/ports/esp32p4/tools/esp_image.py

EMU=
for e in "$ETCS_TOOLS"/esp-emu-$EMU_VERSION/esp-emu-$EMU_VERSION-*/esp-emu; do
   [ -x "$e" ] && EMU=$e
done
if [ -z "$EMU" ]; then
   echo "esp32p4: SKIPPED: no ESP Emulator $EMU_VERSION (ports/esp32p4/setup-emulator.sh; exit status $SKIPPED)"
   exit $SKIPPED
fi

OUT=$ROOT/obj/esp32p4/run
mkdir -p "$OUT"
# the emulator's background self-update off: the pinned version is run
echo '{"autoupdate": false}' > "$OUT/settings.json"

# emulate flash seconds exit-on: run the flash image under the emulator
# until the line exit-on comes or the time is out; UART0 into $OUT/uart.txt.
# The emulator always has a network backend (no "none" on macOS); the
# user-mode one, with no hostfwd rule it listens on no host port, and
# restrict=yes blocks every connection the chip would start (DNS aside):
# our programs use no network.
emulate () {
   set -- "$1" "$2" "$3"
   rm -f "$OUT/uart.txt" "$OUT/emu.log"
   "$EMU" --config "$OUT/settings.json" --chip esp32p4 --firmware "$1" \
      --console uart0 --net user,net=10.0.2.0/24,restrict=yes \
      --timeout "${2}s" \
      ${3:+--exit-on "$3"} --log-file "$OUT/emu.log" \
      < /dev/null > "$OUT/uart.raw" 2> "$OUT/emu.err" || true
   tr -d '\r' < "$OUT/uart.raw" > "$OUT/uart.txt"
}

# build: the first program and the probe (build.sh skips with 77)
build_first () {
   B=0
   sh "$ROOT/ports/esp32p4/build.sh" > "$OUT/build.txt" 2>&1 || B=$?
   if [ $B -eq $SKIPPED ]; then
      grep SKIPPED "$OUT/build.txt"
      exit $SKIPPED
   elif [ $B -ne 0 ]; then
      cat "$OUT/build.txt"
      exit 1
   fi
}

# expect lines...: every line in order in the UART's output
expect () {
   MISSING=0
   for line in "$@"; do
      grep -qxF "$line" "$OUT/uart.txt" || { echo "  missing: $line"; MISSING=1; }
   done
   return $MISSING
}

# host_picture NAME DIR: the host's panel picture of the golden frame NAME
# as DIR/panel_3to2.ppm: the frame test/golden/NAME.actual (DUMP=1
# obj/dmi_test writes it) checked against test/golden/NAME.sha256, then
# obj/esp32p4_panel_test --pictures, which checks its picture against a
# second derivation first; 1 when either fails
host_picture () {
   G=$(cut -d' ' -f1 "$ROOT/test/golden/$1.sha256")
   F=$ROOT/test/golden/$1.actual
   HAVE=
   [ -f "$F" ] && HAVE=$(shasum -a 256 "$F" | cut -d' ' -f1)
   if [ "$HAVE" != "$G" ]; then
      (cd "$ROOT" && DUMP=1 obj/dmi_test > "$OUT/dmi_dump.txt" 2>&1) || true
      HAVE=$(shasum -a 256 "$F" | cut -d' ' -f1)
   fi
   if [ "$HAVE" != "$G" ]; then
      echo "esp32p4: the host's frame $F is not the golden $1"
      return 1
   fi
   rm -rf "$2"
   mkdir -p "$2"
   if ! "$ROOT/obj/esp32p4_panel_test" --pictures "$F" "$2" \
         > "$2/panel_test.txt" 2>&1; then
      cat "$2/panel_test.txt"
      echo "esp32p4: the host's panel picture of $1 failed its checks"
      return 1
   fi
}

FIRST=$ROOT/obj/esp32p4/first
case $MODE in
   first)
      build_first
      $PY "$PACK" --flash "$OUT/first_flash.bin" 0x10000 \
         "0x2000=$FIRST/first.bin"
      START=$(date +%s)
      emulate "$OUT/first_flash.bin" "$EMU_TIME" \
         "etcs-dmi esp32p4: the panel's mapping holds"
      END=$(date +%s)
      if expect "entry 0x4ffaa000" \
            "etcs-dmi esp32p4: a line from Ada" \
            "etcs-dmi esp32p4: elaboration ran, the frame is 640 x 480" \
            "etcs-dmi esp32p4: the panel's mapping holds"; then
         echo "esp32p4: first: the ROM started the image and the three lines came (esp-emu $EMU_VERSION, $((END - START)) s)"
         exit 0
      fi
      cat "$OUT/uart.txt"
      echo "esp32p4: first: lines missing (obj/esp32p4/run/uart.txt, emu.log)"
      exit 1 ;;
   dmi)
      PICTURE=${DMI_PICTURE:-planning_fs}
      case $PICTURE in
         planning_fs) GOLDEN_NAME=planning_fs ;;
         driver_id)   GOLDEN_NAME=startup_driver_id ;;
         *)           GOLDEN_NAME= ;;
      esac
      B=0
      DMI_PICTURE=$PICTURE sh "$ROOT/ports/esp32p4/build.sh" dmi \
         > "$OUT/build.txt" 2>&1 || B=$?
      if [ $B -eq $SKIPPED ]; then
         grep SKIPPED "$OUT/build.txt"
         exit $SKIPPED
      elif [ $B -ne 0 ]; then
         cat "$OUT/build.txt"
         exit 1
      fi
      grep -E '^\.[a-z]+ ' "$OUT/build.txt"
      DMI=$ROOT/obj/esp32p4/dmi-$PICTURE
      $PY "$PACK" --flash "$OUT/dmi_flash.bin" 0x100000 \
         "0x2000=$DMI/dmi.bin" "0x10000=$DMI/dmi.xip"
      START=$(date +%s)
      emulate "$OUT/dmi_flash.bin" "$EMU_TIME" "etcs-dmi esp32p4: done"
      END=$(date +%s)
      grep '^etcs-dmi\|^esp32p4' "$OUT/uart.txt" || true
      DIGEST=$(sed -n 's/^etcs-dmi esp32p4: frame sha256 //p' "$OUT/uart.txt")
      if [ -z "$DIGEST" ]; then
         cat "$OUT/uart.txt"
         echo "esp32p4: dmi: no frame digest within $EMU_TIME s (obj/esp32p4/run/uart.txt, emu.log)"
         exit 1
      fi
      if ! grep -q "^etcs-dmi esp32p4: the stack's guard intact" "$OUT/uart.txt"; then
         echo "esp32p4: dmi: the stack's guard not reported intact"
         exit 1
      fi
      if [ -z "$GOLDEN_NAME" ]; then
         echo "esp32p4: dmi: $PICTURE rendered, frame sha256 $DIGEST (no golden; $((END - START)) s)"
         exit 0
      fi
      GOLDEN=$(cut -d' ' -f1 "$ROOT/test/golden/$GOLDEN_NAME.sha256")
      if [ "$DIGEST" = "$GOLDEN" ]; then
         echo "esp32p4: dmi: $PICTURE rendered from flash, frame equal to the golden $GOLDEN_NAME (esp-emu $EMU_VERSION, $((END - START)) s)"
         exit 0
      fi
      echo "esp32p4: dmi: $PICTURE: frame sha256 $DIGEST differs from the golden $GOLDEN_NAME $GOLDEN"
      exit 1 ;;
   probe)
      build_first
      $PY "$PACK" "$FIRST/probe" "$OUT/probe.bin" > /dev/null
      printf 'DMI!' > "$OUT/marker.bin"
      $PY "$PACK" --flash "$OUT/probe_flash.bin" 0x20000 \
         "0x2000=$OUT/probe.bin" "0x10000=$OUT/marker.bin"
      emulate "$OUT/probe_flash.bin" "${EMU_TIME}" ""
      echo "== the probe, $EMU_TIME s, the watchdogs not stopped"
      cat "$OUT/uart.txt"
      for KIND in checksum chip address digest; do
         $PY "$PACK" --bad "$KIND" "$FIRST/first.bin" "$OUT/bad_$KIND.bin"
         $PY "$PACK" --flash "$OUT/bad_flash.bin" 0x10000 \
            "0x2000=$OUT/bad_$KIND.bin"
         emulate "$OUT/bad_flash.bin" 4 ""
         echo "== a bad $KIND, 4 s"
         head -12 "$OUT/uart.txt"
         # an image the emulator refuses before the ROM runs
         [ -s "$OUT/uart.txt" ] || tail -1 "$OUT/emu.err"
      done
      exit 0 ;;
   echo)
      ECHO_PORT=${ESP_ECHO_PORT:-15000}
      ECHO_TIME=${EMU_TIME_ECHO:-120}
      B=0
      # the chip's twin built too (ESP32P4_HOST=board, obj/esp32p4/eth-board:
      # no adaptation of the emulator's network), so that it does not rot
      ESP32P4_HOST=board sh "$ROOT/ports/esp32p4/build.sh" echo > "$OUT/build.txt" 2>&1 || B=$?
      [ $B -ne 0 ] || sh "$ROOT/ports/esp32p4/build.sh" echo > "$OUT/build.txt" 2>&1 || B=$?
      if [ $B -eq $SKIPPED ]; then
         grep SKIPPED "$OUT/build.txt"
         exit $SKIPPED
      elif [ $B -ne 0 ]; then
         cat "$OUT/build.txt"
         exit 1
      fi
      $PY "$PACK" --flash "$OUT/echo_flash.bin" 0x10000 \
         "0x2000=$ROOT/obj/esp32p4/eth/echo.bin"
      rm -f "$OUT/uart.raw" "$OUT/emu.log"
      START=$(date +%s)
      "$EMU" --config "$OUT/settings.json" --chip esp32p4 \
         --firmware "$OUT/echo_flash.bin" --console uart0 \
         --net "user,net=10.0.2.0/24,restrict=yes,hostfwd=udp:127.0.0.1:$ECHO_PORT-:5000" \
         --timeout "${ECHO_TIME}s" --log-file "$OUT/emu.log" \
         < /dev/null > "$OUT/uart.raw" 2> "$OUT/emu.err" &
      EMU_PID=$!
      READY=0
      for i in $(seq 1 100); do
         if grep -q 'eth: ready' "$OUT/uart.raw" 2>/dev/null; then
            READY=1
            break
         fi
         kill -0 $EMU_PID 2>/dev/null || break
         sleep 0.1
      done
      R=1
      if [ $READY -eq 1 ]; then
         R=0
         $PY "$ROOT/ports/esp32p4/tools/udp_echo.py" "$ECHO_PORT" \
            > "$OUT/echo.txt" 2>&1 || R=$?
      fi
      kill $EMU_PID 2>/dev/null || true
      wait $EMU_PID 2>/dev/null || true
      END=$(date +%s)
      tr -d '\r' < "$OUT/uart.raw" > "$OUT/uart.txt"
      grep '^etcs-dmi' "$OUT/uart.txt" || true
      [ -f "$OUT/echo.txt" ] && cat "$OUT/echo.txt"
      if [ $READY -eq 1 ] && [ $R -eq 0 ]; then
         echo "esp32p4: echo: UDP over the EMAC's driver and ports/net echoed: one, a hundred, 1046 and 1472 bytes equal, 1473 dropped and counted rx_long 1 (esp-emu $EMU_VERSION, $((END - START)) s)"
         exit 0
      fi
      [ $READY -eq 1 ] || { cat "$OUT/uart.txt"; tail -5 "$OUT/emu.err"; }
      echo "esp32p4: echo: failed (obj/esp32p4/run/uart.txt, echo.txt, emu.log)"
      exit 1 ;;
   dsi)
      # the co-simulation bus on 127.0.0.1 only, for as long as that
      # emulator runs; our panel (tools/dsi_panel.py) is its one consumer
      DSI_PORT=${ESP_DSI_PORT:-15002}
      DSI_TIME=${EMU_TIME_DSI:-60}
      HOST=$ROOT/obj/esp32p4_dsi_test
      if [ ! -x "$HOST" ]; then
         echo "esp32p4: dsi: no $HOST (the host's build: gprbuild -P etcsdmi.gpr, or test/check.sh)"
         exit 1
      fi
      B=0
      sh "$ROOT/ports/esp32p4/build.sh" dsi > "$OUT/build.txt" 2>&1 || B=$?
      if [ $B -eq $SKIPPED ]; then
         grep SKIPPED "$OUT/build.txt"
         exit $SKIPPED
      elif [ $B -ne 0 ]; then
         cat "$OUT/build.txt"
         exit 1
      fi
      $PY "$PACK" --flash "$OUT/dsi_flash.bin" 0x100000 \
         "0x2000=$ROOT/obj/esp32p4/dsi/dsi.bin" \
         "0x10000=$ROOT/obj/esp32p4/dsi/dsi.xip"
      "$HOST" --commands > "$OUT/dsi_expected.txt"
      "$HOST" --frame "$OUT/dsi_expected.ppm"
      rm -rf "$OUT/uart.raw" "$OUT/emu.log" "$OUT/dsi"
      START=$(date +%s)
      "$EMU" --config "$OUT/settings.json" --chip esp32p4 \
         --firmware "$OUT/dsi_flash.bin" --console uart0 \
         --net user,net=10.0.2.0/24,restrict=yes \
         --cosim-tcp "127.0.0.1:$DSI_PORT" \
         --timeout "${DSI_TIME}s" --log-file "$OUT/emu.log" \
         < /dev/null > "$OUT/uart.raw" 2> "$OUT/emu.err" &
      EMU_PID=$!
      R=0
      $PY "$ROOT/ports/esp32p4/tools/dsi_panel.py" "$DSI_PORT" "$OUT/dsi" \
         --last --idle 3 --time "$DSI_TIME" > "$OUT/dsi_panel.txt" 2>&1 || R=$?
      kill $EMU_PID 2>/dev/null || true
      wait $EMU_PID 2>/dev/null || true
      END=$(date +%s)
      tr -d '\r' < "$OUT/uart.raw" > "$OUT/uart.txt"
      grep -a -E '^(etcs-dmi|dsi:)' "$OUT/uart.txt" || true
      cat "$OUT/dsi_panel.txt"
      N=$(wc -l < "$OUT/dsi_expected.txt" | tr -d ' ')
      if [ $R -eq 0 ] && expect "dsi: host OK, phy status 0x000001fd, host version 0x3134312a" \
            "dsi: commands sent $N, bytes 415, OK" \
         && expect "dsi: video started, vdma status 0x00000000" \
         && cmp -s "$OUT/dsi_expected.txt" "$OUT/dsi/commands.txt" \
         && grep -q -E ', ([2-9]|[1-9][0-9]+) frames, distinct pictures ([2-9]|[1-9][0-9]+)$' "$OUT/dsi_panel.txt" \
         && cmp -s "$OUT/dsi_expected.ppm" "$OUT/dsi/frame.ppm"; then
         echo "esp32p4: dsi: the host and the D-PHY up (PLL locked, lanes in stop state), the panel's $N commands received by the co-simulated panel equal to the sequence; the stream's first frame black, the test picture drawn a second later, the rows of the later frames laid over the first equal to ESP32P4_Panel's 720 x 1280 frame: the VDMA read the PSRAM again after its first frame (esp-emu $EMU_VERSION, $((END - START)) s)"
         exit 0
      fi
      diff "$OUT/dsi_expected.txt" "$OUT/dsi/commands.txt" | head -5 || true
      echo "esp32p4: dsi: failed (obj/esp32p4/run/uart.txt, dsi_panel.txt, dsi/commands.txt, emu.log)"
      exit 1 ;;
   picture)
      # the DMI's planning_fs on the panel's frame: the DMI frame's digest
      # against the golden, the frame the co-simulated panel received
      # against the host's picture of the golden frame (the host's DMI
      # frame by DUMP=1 obj/dmi_test, checked against the golden digest;
      # its panel picture by obj/esp32p4_panel_test --pictures, which
      # checks it against a second derivation first); the co-simulation
      # bus on 127.0.0.1 only, as the dsi mode's; the test variant area
      # against the host's picture by area
      DSI_PORT=${ESP_DSI_PORT:-15002}
      DSI_TIME=${EMU_TIME_DSI:-60}
      case ${ESP32P4_TEST:-none} in
         area) HOST_PPM=$OUT/picture_host/panel_3to2_area.ppm
               HOW="enlarged 3:2 by area" ;;
         *)    HOST_PPM=$OUT/picture_host/panel_3to2.ppm
               HOW="enlarged 3:2" ;;
      esac
      for H in esp32p4_dsi_test esp32p4_panel_test dmi_test; do
         if [ ! -x "$ROOT/obj/$H" ]; then
            echo "esp32p4: picture: no obj/$H (the host's build: gprbuild -P etcsdmi.gpr, or test/check.sh)"
            exit 1
         fi
      done
      B=0
      sh "$ROOT/ports/esp32p4/build.sh" picture > "$OUT/build.txt" 2>&1 || B=$?
      if [ $B -eq $SKIPPED ]; then
         grep SKIPPED "$OUT/build.txt"
         exit $SKIPPED
      elif [ $B -ne 0 ]; then
         cat "$OUT/build.txt"
         exit 1
      fi
      grep -E '^\.[a-z]+ ' "$OUT/build.txt"
      PIC=$ROOT/obj/esp32p4/picture
      $PY "$PACK" --flash "$OUT/picture_flash.bin" 0x100000 \
         "0x2000=$PIC/picture.bin" "0x10000=$PIC/picture.xip"
      GOLDEN=$(cut -d' ' -f1 "$ROOT/test/golden/planning_fs.sha256")
      host_picture planning_fs "$OUT/picture_host" || exit 1
      "$ROOT/obj/esp32p4_dsi_test" --commands > "$OUT/dsi_expected.txt"
      rm -rf "$OUT/uart.raw" "$OUT/emu.log" "$OUT/picture"
      START=$(date +%s)
      "$EMU" --config "$OUT/settings.json" --chip esp32p4 \
         --firmware "$OUT/picture_flash.bin" --console uart0 \
         --net user,net=10.0.2.0/24,restrict=yes \
         --cosim-tcp "127.0.0.1:$DSI_PORT" \
         --timeout "${DSI_TIME}s" --log-file "$OUT/emu.log" \
         < /dev/null > "$OUT/uart.raw" 2> "$OUT/emu.err" &
      EMU_PID=$!
      R=0
      # the panel's picture after the moving dial: every frame's rows laid
      # over the first, until the rows stop (the program streams on)
      $PY "$ROOT/ports/esp32p4/tools/dsi_panel.py" "$DSI_PORT" "$OUT/picture" \
         --last --idle 3 --time "$DSI_TIME" > "$OUT/dsi_panel.txt" 2>&1 || R=$?
      kill $EMU_PID 2>/dev/null || true
      wait $EMU_PID 2>/dev/null || true
      END=$(date +%s)
      tr -d '\r' < "$OUT/uart.raw" > "$OUT/uart.txt"
      grep -a -E '^(etcs-dmi|dsi:|picture:)' "$OUT/uart.txt" || true
      cat "$OUT/dsi_panel.txt"
      N=$(wc -l < "$OUT/dsi_expected.txt" | tr -d ' ')
      DIGEST=$(sed -n 's/^picture: frame sha256 //p' "$OUT/uart.txt")
      DIAL=$(sed -n "s/^picture: the dial's last frame sha256 //p" "$OUT/uart.txt")
      if [ $R -eq 0 ] && [ "$DIGEST" = "$GOLDEN" ] && [ "$DIAL" = "$GOLDEN" ] \
         && expect "dsi: host OK, phy status 0x000001fd" \
            "dsi: commands sent $N, bytes 415, OK" \
            "dsi: video started, vdma status 0x00000000" \
            "picture: the stack's guard intact" \
         && grep -q -E 'distinct pictures ([2-9]|[1-9][0-9])' "$OUT/dsi_panel.txt" \
         && cmp -s "$OUT/dsi_expected.txt" "$OUT/picture/commands.txt" \
         && cmp -s "$HOST_PPM" "$OUT/picture/frame.ppm"; then
         echo "esp32p4: picture: planning_fs rendered from flash (frame equal to the golden), drawn into the panel's frame in the PSRAM and streamed; the 720 x 1280 frame the co-simulated panel received equal to the host's picture of the golden frame, $HOW and turned (esp-emu $EMU_VERSION, $((END - START)) s)"
         exit 0
      fi
      [ "$DIGEST" = "$GOLDEN" ] || echo "  the DMI's frame: ${DIGEST:-none}, the golden planning_fs $GOLDEN"
      cmp "$HOST_PPM" "$OUT/picture/frame.ppm" || true
      echo "esp32p4: picture: failed (obj/esp32p4/run/uart.txt, dsi_panel.txt, picture/, emu.log)"
      exit 1 ;;
   link)
      LINK_PORT=${ESP_LINK_PORT:-15001}
      LINK_TIME=${EMU_TIME_LINK:-120}
      HOST=$ROOT/obj/esp32p4_link_host
      if [ ! -x "$HOST" ]; then
         echo "esp32p4: link: no $HOST (the host's build: gprbuild -P etcsdmi.gpr, or test/check.sh)"
         exit 1
      fi
      B=0
      # the chip's twin built too (ESP32P4_HOST=board: no adaptation of
      # the emulator's network, the board's clock check), so that it does
      # not rot; the run's own is the emulator's with the test's touch
      # before the on-board's first frame (ESP32P4_TEST=touch: the box
      # drops it, the host's program checks that it never comes)
      ESP32P4_HOST=board sh "$ROOT/ports/esp32p4/build.sh" link > "$OUT/build.txt" 2>&1 || B=$?
      [ $B -ne 0 ] || ESP32P4_TEST=touch sh "$ROOT/ports/esp32p4/build.sh" link > "$OUT/build.txt" 2>&1 || B=$?
      if [ $B -eq $SKIPPED ]; then
         grep SKIPPED "$OUT/build.txt"
         exit $SKIPPED
      elif [ $B -ne 0 ]; then
         cat "$OUT/build.txt"
         exit 1
      fi
      LINK=$ROOT/obj/esp32p4/link
      $PY "$PACK" --flash "$OUT/link_flash.bin" 0x100000 \
         "0x2000=$LINK/link.bin" "0x10000=$LINK/link.xip"
      rm -rf "$OUT/uart.raw" "$OUT/emu.log" "$OUT/link.txt" "$OUT/link_panel"
      # the box draws on the panel after every Render: the co-simulated
      # panel on 127.0.0.1 (ESP_DSI_PORT, as the dsi mode's) keeps the
      # frames' rows until they stop, compared at the end with the host's
      # picture of planning_fs (the picture back)
      DSI_PORT=${ESP_DSI_PORT:-15002}
      host_picture planning_fs "$OUT/link_host_picture" || exit 1
      START=$(date +%s)
      "$EMU" --config "$OUT/settings.json" --chip esp32p4 \
         --firmware "$OUT/link_flash.bin" --console uart0 \
         --net "user,net=10.0.2.0/24,restrict=yes,hostfwd=udp:127.0.0.1:$LINK_PORT-:5000" \
         --cosim-tcp "127.0.0.1:$DSI_PORT" \
         --timeout "${LINK_TIME}s" --log-file "$OUT/emu.log" \
         < /dev/null > "$OUT/uart.raw" 2> "$OUT/emu.err" &
      EMU_PID=$!
      $PY "$ROOT/ports/esp32p4/tools/dsi_panel.py" "$DSI_PORT" "$OUT/link_panel" \
         --last --idle 6 --time "$LINK_TIME" > "$OUT/link_panel.txt" 2>&1 &
      PANEL_PID=$!
      READY=0
      for i in $(seq 1 100); do
         if grep -q 'link: ready' "$OUT/uart.raw" 2>/dev/null; then
            READY=1
            break
         fi
         kill -0 $EMU_PID 2>/dev/null || break
         sleep 0.1
      done
      R=1
      R2=1
      if [ $READY -eq 1 ]; then
         # the picture, the silence, the on-board back, a datagram lost
         # (esp32p4_link_host events, epoch 7, about 10 s), then at once a
         # restarted on-board (epoch 8, 2.5 s): the box asks for the
         # picture after each of the last three
         R=0
         "$HOST" "$LINK_PORT" 5001 3 7 events > "$OUT/link.txt" 2>&1 || R=$?
         R2=0
         "$HOST" "$LINK_PORT" 5001 3 8 restart > "$OUT/link_restart.txt" 2>&1 || R2=$?
         # the box's last cycles printed, the panel's rows ended
         sleep 2
         P=0
         wait $PANEL_PID || P=$?
      fi
      kill $EMU_PID 2>/dev/null || true
      wait $EMU_PID 2>/dev/null || true
      kill $PANEL_PID 2>/dev/null || true
      END=$(date +%s)
      tr -d '\r' < "$OUT/uart.raw" > "$OUT/uart.txt"
      grep '^etcs-dmi' "$OUT/uart.txt" | cut -c1-200 || true
      [ -f "$OUT/link.txt" ] && cat "$OUT/link.txt"
      [ -f "$OUT/link_restart.txt" ] && cat "$OUT/link_restart.txt"
      # the last cycle with the link up before the first with it lost,
      # that first lost one, and the last cycle with the link up after it
      # (the picture back, after the gap and the restart)
      UP=$(awk '/link: cycle .*the link up/ { if (lost == "") up = $0 }
         /link: cycle .*the link lost/ { if (up != "" && lost == "") lost = $0 }
         END { print up }' "$OUT/uart.txt")
      LOST=$(awk '/link: cycle .*the link up/ { up = $0 }
         /link: cycle .*the link lost/ { if (up != "" && lost == "") lost = $0 }
         END { print lost }' "$OUT/uart.txt")
      BACK=$(awk '/link: cycle .*the link lost/ { lost = 1 }
         /link: cycle .*the link up/ { if (lost) back = $0 }
         END { print back }' "$OUT/uart.txt")
      PICTURE=${UP##*frame sha256 }
      FAILURE=${LOST##*frame sha256 }
      RETURNED=${BACK##*frame sha256 }
      G_PICTURE=$(cut -d' ' -f1 "$ROOT/test/golden/planning_fs.sha256")
      G_FAILURE=$(cut -d' ' -f1 "$ROOT/test/golden/evc_link_lost.sha256")
      F=0
      [ $READY -eq 1 ] || { cat "$OUT/uart.txt"; tail -5 "$OUT/emu.err"; F=1; }
      [ $R -eq 0 ] || { echo "  the host's checks failed"; F=1; }
      [ $R2 -eq 0 ] || { echo "  the restarted host's checks failed"; F=1; }
      cat "$OUT/link_panel.txt"
      cmp -s "$OUT/link_host_picture/panel_3to2.ppm" "$OUT/link_panel/frame.ppm" || { echo "  the panel's last picture differs from the host's picture of planning_fs (obj/esp32p4/run/link_panel/frame.ppm)"; F=1; }
      grep -q 'distinct pictures [3-9]\|distinct pictures [1-9][0-9]' "$OUT/link_panel.txt" || { echo "  the panel showed fewer than three pictures (the start, planning_fs, the failure picture)"; F=1; }
      # the box checks the guard below its stack every cycle and halts
      # with a line when it is overwritten
      ! grep -q "the stack's guard overwritten" "$OUT/uart.txt" || { echo "  the stack's guard overwritten"; F=1; }
      [ -n "$UP" ] && [ "$PICTURE" = "$G_PICTURE" ] || { echo "  the picture: ${PICTURE:-none}, the golden planning_fs $G_PICTURE"; F=1; }
      [ -n "$LOST" ] && [ "$FAILURE" = "$G_FAILURE" ] || { echo "  after the silence: ${FAILURE:-none}, the golden evc_link_lost $G_FAILURE"; F=1; }
      [ -n "$BACK" ] && [ "$RETURNED" = "$G_PICTURE" ] || { echo "  the picture back: ${RETURNED:-none}, the golden planning_fs $G_PICTURE"; F=1; }
      # the silence the box measured (the system timer's ms: under the
      # emulator the host's time) from its last message taken to the
      # cycle that showed the failure picture: never below the DMI's
      # 1000 ms (General_Parameters.EVC_Link_Timeout_Ms) and not above
      # SILENCE_MAX: the bound and one cycle of the box, which the
      # emulator stretches to about 750 ms when that cycle printed a
      # digest (a test's tolerance for the host's time on a loaded
      # machine, not a property of the DMI: on the board a cycle more at
      # most, B10680)
      SILENCE_MAX=2000
      AT_MS=$(echo "$LOST" | sed -n 's/.* at \([0-9]*\) ms (mcycle.*/\1/p')
      LAST_MS=$(echo "$LOST" | sed -n 's/.*the last at \([0-9]*\) ms.*/\1/p')
      SILENCE=$(( ${AT_MS:-0} - ${LAST_MS:-0} ))
      [ -n "$AT_MS" ] && [ -n "$LAST_MS" ] && [ $SILENCE -ge 1000 ] && [ $SILENCE -le $SILENCE_MAX ] || { echo "  the silence measured: $SILENCE ms, outside the DMI's 1000 ms to $SILENCE_MAX"; F=1; }
      if [ $F -eq 0 ]; then
         echo "esp32p4: link: the DMI's box took the picture over its own Ethernet and DMI_Link, frame equal to planning_fs, its frames valid on the host, the failure picture after $SILENCE ms of the on-board's silence (1000 to $SILENCE_MAX) equal to evc_link_lost, the picture back after it, the box asking for the picture at the on-board's return, after a lost datagram and at a restart (esp-emu $EMU_VERSION, $((END - START)) s)"
         exit 0
      fi
      echo "esp32p4: link: failed (obj/esp32p4/run/uart.txt, link.txt, link_restart.txt, emu.log)"
      exit 1 ;;
   i2c)
      # the I2C program against the emulator's register files on I2C0
      # (--i2c-dev: they acknowledge, keep what is written and read it
      # back; the emulator's own EEPROM answers at 0x50): the codec's
      # identifier, the panel's microcontroller (every register 0), the
      # touch IC at 0x5D with the product "9271", a configuration of
      # 720 x 1280 and ten points, and one report ready: one point at
      # the panel's (360, 640). The run ends at the touch's first report
      # (the ten seconds of polling are 400 million instructions here)
      B=0
      sh "$ROOT/ports/esp32p4/build.sh" i2c > "$OUT/build.txt" 2>&1 || B=$?
      if [ $B -eq $SKIPPED ]; then
         grep SKIPPED "$OUT/build.txt"
         exit $SKIPPED
      elif [ $B -ne 0 ]; then
         cat "$OUT/build.txt"
         exit 1
      fi
      $PY "$PACK" --flash "$OUT/i2c_flash.bin" 0x10000 \
         "0x2000=$ROOT/obj/esp32p4/i2c/i2c.bin"
      rm -f "$OUT/uart.txt" "$OUT/emu.log"
      START=$(date +%s)
      "$EMU" --config "$OUT/settings.json" --chip esp32p4 \
         --firmware "$OUT/i2c_flash.bin" --console uart0 \
         --net user,net=10.0.2.0/24,restrict=yes \
         --i2c-dev 0:0x18,reg=0xfd=0x83,reg=0xfe=0x11,reg=0xff=0x00,reg=0x17=0x00 \
         --i2c-dev 0:0x45,fill=0 \
         --i2c-dev 0:0x5d,width=2,fill=0,reg=0x8140=0x39,reg=0x8141=0x32,reg=0x8142=0x37,reg=0x8143=0x31,reg=0x8047=0x41,reg=0x8048=0xd0,reg=0x8049=0x02,reg=0x804a=0x00,reg=0x804b=0x05,reg=0x804c=0x0a,reg=0x804d=0x0d,reg=0x814e=0x81,reg=0x814f=0x00,reg=0x8150=0x68,reg=0x8151=0x01,reg=0x8152=0x80,reg=0x8153=0x02,reg=0x8154=0x20 \
         --timeout "${EMU_TIME}s" --exit-on "i2c: touch report" \
         --log-file "$OUT/emu.log" \
         < /dev/null > "$OUT/uart.raw" 2> "$OUT/emu.err" || true
      END=$(date +%s)
      tr -d '\r' < "$OUT/uart.raw" > "$OUT/uart.txt"
      grep -a '^i2c:' "$OUT/uart.txt" || true
      if expect "i2c: started: I2C0 from XTAL_CLK 40000000 Hz / 4 = I2C_SCLK 10000000 Hz, SCL 100000 Hz, 90909 with the whole rise (low 49, high 41, wait 10, filter 7, time-out 14): ok" \
            "i2c: scan 0x08..0x77: 0x18 0x45 0x50 0x5d (4 answered)" \
            "i2c: codec 0x18 chip id 1, 2 and version (0xfd, 0xfe, 0xff): 0x83 0x11 0x00" \
            "i2c: codec register 0x17 was 0x00, wrote 0x5a, read 0x5a, restored 0x00: written and read back" \
            "i2c: panel start sequence: 0x0300 20 ms 0x0310 20 ms 0x0311 20 ms 0x0311 60 ms 0x0313 60 ms; read back tp 0x03 lcd 0x13" \
            "i2c: touch 0x5d product id \"9271\" firmware 0x0000: 0x39 0x32 0x37 0x31 0x00 0x00" \
            "i2c: touch config version 0x41 resolution 720 x 1280, points 10, switch 0x0d: 0x41 0xd0 0x02 0x00 0x05 0x0a 0x0d" \
            "i2c: backlight 10 % (0x96 := 0x19, 0x95 := 0x17): read back 0x96 0x19 0x95 0x17" \
            "i2c: backlight 0 % (0x96 := 0x00, 0x95 := 0x13): read back 0x96 0x00 0x95 0x13" \
            "i2c: touch report, status 0x81, 1 point(s): id 0 x 360 y 640 size 32 -> DMI (320, 239)"; then
         echo "esp32p4: i2c: the bus at 100 kHz from the crystal, the scan, the codec's identity and a register written and read back, the panel's start sequence and backlight written and read back, the touch's identity, configuration and one report to a DMI point, against the emulator's register files (esp-emu $EMU_VERSION, $((END - START)) s)"
         exit 0
      fi
      echo "esp32p4: i2c: lines missing (obj/esp32p4/run/uart.txt, emu.log)"
      exit 1 ;;
   psram)
      # the PSRAM's program: the board's build kept building, the
      # emulator's run (no command to the device: its
      # ESP32P4_PSRAM_Target)
      for T in board emulator; do
         B=0
         ESP32P4_HOST=$T sh "$ROOT/ports/esp32p4/build.sh" psram > "$OUT/build.txt" 2>&1 || B=$?
         if [ $B -eq $SKIPPED ]; then
            grep SKIPPED "$OUT/build.txt"
            exit $SKIPPED
         elif [ $B -ne 0 ]; then
            cat "$OUT/build.txt"
            exit 1
         fi
      done
      $PY "$PACK" --flash "$OUT/psram_flash.bin" 0x10000 \
         "0x2000=$ROOT/obj/esp32p4/psram-emulator/psram.bin"
      START=$(date +%s)
      emulate "$OUT/psram_flash.bin" "${EMU_TIME_PSRAM:-120}" "psram: done"
      END=$(date +%s)
      grep -a '^psram: ' "$OUT/uart.txt" || true
      if expect "psram: identity not asked (emulator)" \
            "psram: mapped 256 pages, entry 0 0x00000c00, last 0x00000cff" \
            "psram: 16777216 B through 0x48000000, 0 differences" \
            "psram: done, 0 differences"; then
         echo "esp32p4: psram: the controller's registers written, 256 MMU entries, the emulator's 16 MB written and read with its address, its complement, a walking bit and the pages' ends, again after a second, 0 differences (esp-emu $EMU_VERSION, $((END - START)) s)"
         exit 0
      fi
      echo "esp32p4: psram: failed (obj/esp32p4/run/uart.txt, emu.log)"
      exit 1 ;;
   restart)
      # the box's restart on a fault (ESP32P4_Board.Restart): the dmi
      # program's test variants (ESP32P4_TEST, never shipped) after the
      # picture, the guard below the stack overwritten and an exception
      # without a handler; each must give its line, the restart's line,
      # the ROM's banner again with the reason of a software reset
      # (rst:0x3) and the program from its start again; then the shipped
      # build again, so that run.sh dmi finds it
      F=0
      for V in guard raise; do
         B=0
         ESP32P4_TEST=$V sh "$ROOT/ports/esp32p4/build.sh" dmi > "$OUT/build.txt" 2>&1 || B=$?
         if [ $B -eq $SKIPPED ]; then
            grep SKIPPED "$OUT/build.txt"
            exit $SKIPPED
         elif [ $B -ne 0 ]; then
            cat "$OUT/build.txt"
            exit 1
         fi
         DMI=$ROOT/obj/esp32p4/dmi-planning_fs
         $PY "$PACK" --flash "$OUT/restart_flash.bin" 0x100000 \
            "0x2000=$DMI/dmi.bin" "0x10000=$DMI/dmi.xip"
         emulate "$OUT/restart_flash.bin" "${EMU_TIME_RESTART:-20}" ""
         cp "$OUT/uart.txt" "$OUT/restart_$V.txt"
         case $V in
            guard) LINE="etcs-dmi esp32p4: the stack's guard overwritten, word 1 of 16 holds 0x00000000"
                   AFTER="etcs-dmi esp32p4: restart" ;;
            raise) LINE="esp32p4: last chance handler: esp32p4_dmi_main.adb:114"
                   AFTER="esp32p4: restart" ;;
         esac
         # the line, the restart's, then a banner of a software reset and
         # the program's first line after it
         if awk -v l="$LINE" -v a="$AFTER" '
               $0 == l { s = 1; next }
               s == 1 && $0 == a { s = 2; next }
               s == 2 && /^rst:0x3 / { s = 3; next }
               s == 3 && /the DMI.s code runs from flash/ { s = 4 }
               END { exit s == 4 ? 0 : 1 }' "$OUT/uart.txt"; then
            N=$(grep -c '^rst:0x3 ' "$OUT/uart.txt" || true)
            echo "  $V: the line, the restart, rst:0x3 and the program again ($N software resets in ${EMU_TIME_RESTART:-20} s)"
         else
            grep -a 'rst:\|esp32p4' "$OUT/uart.txt" | head -12
            echo "  $V: no restart after the line (obj/esp32p4/run/restart_$V.txt)"
            F=1
         fi
      done
      B=0
      sh "$ROOT/ports/esp32p4/build.sh" dmi > "$OUT/build.txt" 2>&1 || B=$?
      [ $B -eq 0 ] || { cat "$OUT/build.txt"; exit 1; }
      if [ $F -eq 0 ]; then
         echo "esp32p4: restart: the guard overwritten and the last chance handler each restart the chip by LP_SYSTEM_SYS_SW_RST, the ROM's banner with rst:0x3 and the program again (esp-emu $EMU_VERSION)"
         exit 0
      fi
      echo "esp32p4: restart: failed (obj/esp32p4/run/restart_guard.txt, restart_raise.txt)"
      exit 1 ;;
   *)
      echo "esp32p4: unknown mode $MODE (first, dmi, probe, echo, link, dsi, picture, i2c, psram, restart)"
      exit 1 ;;
esac
