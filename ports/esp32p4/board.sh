#!/bin/sh
# One run of a program on the DMI's board itself, Waveshare's ESP32-P4 kit
# on the bench's PC: the image written to the flash through the kit's
# "UART" USB-C port with Espressif's esptool (the user's, installed outside
# the repository), the chip reset, and UART0 read by tools/uart_capture.py
# onto the standard output. What ports/esp32p4/run.sh does under the
# emulator, on the chip; the caller compares the lines.
#
#   ports/esp32p4/board.sh [-t SECONDS] [-u TEXT] [--times] IMAGE.bin [CODE.xip]
#   ports/esp32p4/board.sh [-t SECONDS] [-u TEXT] [--times] -n
#
# IMAGE.bin goes to flash offset 0x2000 (where the ROM looks for it) and
# CODE.xip, when given, to 0x10000 (the DMI's code, mapped by the program);
# nothing else of the flash is written, and nothing but the flash: no
# eFuse, no erase of the whole. -n writes nothing: a reset and a read of
# what is in the flash. -t the time to read (10 s), -u a text whose line
# ends the read, --times the milliseconds of each line since the reset.
#
# One board, many callers: the run holds a lock (a directory beside the
# tools, $ETCS_TOOLS/esp32p4-board.lock, with the holder's process id)
# from before the flashing to after the read, so that two runs never mix
# their programs; a caller waits for it, five minutes at most; a lock
# whose holder is gone is taken over, by one waiter at a time (a second
# directory, .takeover, guards the removal).
#
# ESP_PORT names the serial device (default: the one /dev/cu.usbmodem*),
# ESPTOOL the tool (default ~/dev/tools/esptool/bin/esptool).
# Exit status: the reader's (0, or 1 when TEXT did not come), 1 when the
# flashing failed, 77 with a line "esp32p4: SKIPPED: ..." without a board
# or the tool: a chain must not read 77 as a pass.
set -e

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
ETCS_TOOLS=${ETCS_TOOLS:-$HOME/.local/share/etcs-dmi}
ESPTOOL=${ESPTOOL:-$HOME/dev/tools/esptool/bin/esptool}
SKIPPED=77
SECONDS_TO_READ=10
UNTIL=
TIMES=
FLASH=1

while [ $# -gt 0 ]; do
   case $1 in
      -t) SECONDS_TO_READ=$2; shift 2 ;;
      -u) UNTIL=$2; shift 2 ;;
      --times) TIMES=--times; shift ;;
      -n) FLASH=0; shift ;;
      -*) echo "esp32p4: board.sh: unknown option $1"; exit 1 ;;
      *) break ;;
   esac
done
IMAGE=${1:-}
CODE=${2:-}
if [ $FLASH -eq 1 ] && [ ! -f "$IMAGE" ]; then
   echo "esp32p4: board.sh: no image file '$IMAGE'"
   exit 1
fi
if [ -n "$CODE" ] && [ ! -f "$CODE" ]; then
   echo "esp32p4: board.sh: no code file '$CODE'"
   exit 1
fi

if [ -z "${ESP_PORT:-}" ]; then
   COUNT=0
   for p in /dev/cu.usbmodem*; do
      [ -e "$p" ] && { ESP_PORT=$p; COUNT=$((COUNT + 1)); }
   done
   if [ $COUNT -ne 1 ]; then
      echo "esp32p4: SKIPPED: $COUNT serial devices /dev/cu.usbmodem* (the board's UART port; ESP_PORT names one; exit status $SKIPPED)"
      exit $SKIPPED
   fi
fi
if [ ! -e "$ESP_PORT" ]; then
   echo "esp32p4: SKIPPED: no serial device $ESP_PORT (exit status $SKIPPED)"
   exit $SKIPPED
fi
if [ $FLASH -eq 1 ] && [ ! -x "$ESPTOOL" ]; then
   echo "esp32p4: SKIPPED: no esptool at $ESPTOOL (the user installs it; exit status $SKIPPED)"
   exit $SKIPPED
fi

# the lock: a directory is made by one caller only
LOCK=$ETCS_TOOLS/esp32p4-board.lock
WAITED=0
until mkdir "$LOCK" 2>/dev/null; do
   HOLDER=$(cat "$LOCK/pid" 2>/dev/null || true)
   if [ -n "$HOLDER" ] && ! kill -0 "$HOLDER" 2>/dev/null; then
      # the holder is gone: its lock is removed by one waiter only (a
      # second directory made by one caller guards the removal, and the
      # holder is read again under it: another waiter may have taken the
      # board in between)
      if mkdir "$LOCK.takeover" 2>/dev/null; then
         AGAIN=$(cat "$LOCK/pid" 2>/dev/null || true)
         if [ "$AGAIN" = "$HOLDER" ]; then
            rm -rf "$LOCK"
         fi
         rmdir "$LOCK.takeover"
      fi
      continue
   fi
   if [ $WAITED -ge 300 ]; then
      echo "esp32p4: board.sh: the board is held by process ${HOLDER:-unknown} for five minutes ($LOCK)"
      exit 1
   fi
   sleep 1
   WAITED=$((WAITED + 1))
done
echo $$ > "$LOCK/pid"
trap 'rm -rf "$LOCK"' EXIT
trap 'exit 1' INT TERM

if [ $FLASH -eq 1 ]; then
   LOG=$(mktemp "${TMPDIR:-/tmp}/esp32p4-board.XXXXXX")
   if ! "$ESPTOOL" --chip esp32p4 -p "$ESP_PORT" -b 460800 write-flash \
         0x2000 "$IMAGE" ${CODE:+0x10000 "$CODE"} > "$LOG" 2>&1; then
      tail -15 "$LOG"
      rm -f "$LOG"
      echo "esp32p4: board.sh: the flashing failed"
      exit 1
   fi
   VERIFIED=$(grep -c 'Hash of data verified' "$LOG" || true)
   rm -f "$LOG"
   WANT=1
   [ -n "$CODE" ] && WANT=2
   if [ "$VERIFIED" -ne $WANT ]; then
      echo "esp32p4: board.sh: $VERIFIED of $WANT files verified after the write"
      exit 1
   fi
fi

set +e
python3 -I "$ROOT/ports/esp32p4/tools/uart_capture.py" "$ESP_PORT" \
   "$SECONDS_TO_READ" ${UNTIL:+--until "$UNTIL"} $TIMES
exit $?
