#!/bin/sh
# The link end to end over TCP, without a browser: the hub
# (test/tools/server.js), the on-board (obj/evc_onboard) and the DMI
# (obj/dmi), built by gprbuild -P etcsdmi.gpr. It runs them for RUN
# seconds (60 unless given), kills the DMI by its pid and starts it
# again, runs RUN seconds more, then does the same with the on-board, and
# prints the link counters each of the three reported last, and the
# DMI's verdict on the on-board's speed. Expected: after the DMI's
# restart the hub's end towards it (a stand-in of the on-board's end)
# takes the new DMI's frames, none stale or lost (a DMI's start steps
# nothing); after the on-board's restart the DMI's end counts one
# restart more and none of the three reports the speed too old at the
# end. Run from the repository's root:
#   NODE=/path/to/node sh test/tools/link_e2e.sh [RUN]
# NODE is the node to run the hub with (the one on PATH if not given);
# NODE_PATH must find the module ws (test/tools/node_modules). The logs
# are in obj/link_e2e/.
RUN=${1:-60}
NODE=${NODE:-node}
LOGS=obj/link_e2e
mkdir -p "$LOGS"
rm -f "$LOGS"/*.log

"$NODE" test/tools/server.js > "$LOGS/hub.log" 2>&1 &
HUB=$!
sleep 1
obj/evc_onboard > "$LOGS/evc_1.log" 2>&1 &
EVC=$!
sleep 1
obj/dmi > "$LOGS/dmi_1.log" 2>&1 &
DMI=$!

sleep "$RUN"
echo "the DMI killed (pid $DMI) and started again"
kill "$DMI"
wait "$DMI" 2> /dev/null
obj/dmi > "$LOGS/dmi_2.log" 2>&1 &
DMI=$!

sleep "$RUN"
echo "the on-board killed (pid $EVC) and started again"
kill "$EVC"
wait "$EVC" 2> /dev/null
obj/evc_onboard > "$LOGS/evc_2.log" 2>&1 &
EVC=$!

sleep "$RUN"
kill "$DMI" "$EVC" "$HUB"
wait 2> /dev/null

for f in "$LOGS"/hub.log "$LOGS"/evc_1.log "$LOGS"/dmi_1.log "$LOGS"/dmi_2.log "$LOGS"/evc_2.log; do
	echo "$f:"
	grep -i 'link' "$f" | tail -2
done
