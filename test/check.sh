#!/bin/sh
# The whole host check of the repository, as AGENTS.md requires before a
# merge: build everything, run the four test programs, the generator and
# catalogue checks and the coverage matrix check, the ERTMSFormalSpecs
# frames (test/efs/, optional: both skip when the folder or the EFS
# checkout is absent) and the SUBSET-076 test sequences (also optional:
# evc_s076_check, the codec, and evc_s076_run, the sequences replayed
# against the on-board and compared with test/s076/baseline.csv, skip
# the corpus when the sibling checkout, ../etcs-subset076 or
# $S076_CHECKOUT, is absent; the runner's own fixture runs always). The SPARK proof (evc/prove.sh) and the
# cross build (ports/tms570/build.sh) are separate, they take long.
#
#   test/check.sh            # build and check
#   FUZZ_STEPS=1000000 test/check.sh
#
# On macOS the Alire toolchain needs the SDK path for the link; the
# native toolchain and gprbuild are taken from ~/.local/share/alire if
# they are not on PATH already.
set -e
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

if [ "$(uname)" = Darwin ] && [ -z "$SDKROOT" ]; then
   SDKROOT=$(xcrun --show-sdk-path)
   export SDKROOT
   export LIBRARY_PATH="$SDKROOT/usr/lib"
fi
# GNAT 15 derives the deployment target from the kernel's version, and
# from macOS 27 on the clang it calls refuses the value it derives
# ("invalid version number in '-mmacosx-version-min=18.0'"): name one
if [ "$(uname)" = Darwin ] && [ -z "$MACOSX_DEPLOYMENT_TARGET" ]; then
   export MACOSX_DEPLOYMENT_TARGET=15.0
fi
for d in "$HOME"/.local/share/alire/toolchains/gprbuild_*/bin \
         "$HOME"/.local/share/alire/toolchains/gnat_native_*/bin; do
   [ -d "$d" ] && PATH="$d:$PATH"
done
export PATH

steps=${FUZZ_STEPS:-200000}

# Both builds are silent: a warning or style message of the compiler
# fails the check, with its first lines shown (the clang driver's lines
# about the macOS deployment version are not ours and are left out). The
# units named in the messages lose their .ali, so that the next run
# compiles them again and prints the messages again instead of hiding
# them behind the incremental build.
silent_build() {   # silent_build <object dir> <gprbuild arguments...>
   objdir=$1
   shift
   out=$(mktemp "${TMPDIR:-/tmp}/etcs-build.XXXXXX")
   rc=0
   gprbuild "$@" > "$out" 2>&1 || rc=$?
   msgs=$(grep -v -e "warning: overriding deployment version" \
             "$out" || true)
   rm -f "$out"
   if [ "$rc" -ne 0 ] || [ -n "$msgs" ]; then
      echo "check.sh: gprbuild $* printed messages (none allowed):"
      printf '%s\n' "$msgs" | head -n 20
      printf '%s\n' "$msgs" \
         | sed -n -E 's/^([A-Za-z0-9_.-]+)\.ad[bs]:[0-9]+:.*/\1/p' \
         | sort -u | while read -r unit; do
              rm -f "$objdir/$unit.ali"
           done
      exit 1
   fi
}

# everything on the host (dmi/, common/, sim/, evc/, ports/, test/src/)
hostobj=obj
[ "${ETCS_BUILD:-fast}" = debug ] && hostobj=obj/debug
silent_build "$hostobj" -s -j0 -p -q -P etcsdmi.gpr
# the on-board alone, with its own switches: the style checks and the
# restrictions of evc/restrictions.adc
silent_build obj/evc -s -j0 -p -q -P etcs_evc.gpr
# the PC's side of the bench's tunnel: the environment of sim/ on the
# proxy of EVC_Core (the board's side, obj/evc_tunnel_board, is above)
silent_build obj/bench_pc -s -j0 -p -q -P ports/bench/bench_pc.gpr
# and its board's side with the on-board's switches and restrictions
silent_build obj/bench_board -s -j0 -p -q -P ports/bench/bench_board.gpr
# the link's units and instances of its proof, with the on-board's style
silent_build obj/link -c -s -j0 -p -q -P etcs_link.gpr
# the network layers between the boxes with the on-board's switches and
# restrictions (their test, obj/net_test, is built above)
silent_build obj/net -s -j0 -p -q -P ports/net/net.gpr
# the memory routines of the bare targets with the on-board's switches
# and restrictions (their test, obj/mem_test, is built above)
silent_build obj/mem -s -j0 -p -q -P ports/mem/mem.gpr

# The checks are independent programs on one core each: they run side by
# side, every one into its own file, and are reported in this order when
# all have ended (CHECK_SERIAL=1 runs them one after the other, for a
# machine with few cores or to read a trace).
tmp=$(mktemp -d "${TMPDIR:-/tmp}/etcs-check.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
names=""
start() {   # start <name> <lines shown> <command...>
   name=$1
   lines=$2
   shift 2
   names="$names $name"
   echo "$lines" > "$tmp/$name.n"
   echo "$*" > "$tmp/$name.cmd"
   if [ -n "${CHECK_SERIAL:-}" ]; then
      "$@" > "$tmp/$name.out" 2>&1 && echo 0 > "$tmp/$name.rc" \
         || echo $? > "$tmp/$name.rc"
   else
      ( "$@" > "$tmp/$name.out" 2>&1 && echo 0 > "$tmp/$name.rc" \
           || echo $? > "$tmp/$name.rc" ) &
   fi
}

start dmi_test 1 ./obj/dmi_test
start dmi_fuzz 1 ./obj/dmi_fuzz
start evc_test 1 ./obj/evc_test
# the stored information phase: its line and the cycles by mode
start evc_fuzz 2 ./obj/evc_fuzz "$steps"
start gen_language 1 python3 evc/language/gen_language.py --check
start check_catalogue 1 python3 evc/language/check_catalogue.py
# the configuration tool's images, which evc_test compares with the
# encoders of EVC_Config (version 1, version 3 with zones, version 4 with
# the traction cut-off time, version 5 with the Train Data sets, version 6
# with the loop antenna, version 7 with the correction factors by
# combination of special brakes)
start evc_config 2 python3 test/tools/evc_config.py --compare \
   ports/hosted/evc.cfg test/wasm/onboard.cfg \
   test/config/zones_v3.toml test/config/zones_v3.img \
   test/config/traction_v4.toml test/config/traction_v4.img \
   test/config/sets_v5.toml test/config/sets_v5.img \
   test/config/loop_v6.toml test/config/loop_v6.img \
   test/config/brake_factors_v7.toml test/config/brake_factors_v7.img \
   test/config/lambda_v8.toml test/config/lambda_v8.img
start trace 1 python3 doc/SRS/tools/trace_subset026.py --check
start efs_frames 1 python3 test/tools/efs_frames.py --check
start golden_review 1 python3 test/tools/golden_review.py --check-tool
start subprogram_size 1 python3 test/tools/subprogram_size.py --check
start backlog 1 python3 test/tools/backlog.py --check
start rounds 1 python3 test/tools/rounds.py --check
start comments 1 python3 test/tools/comment_check.py --check
# the stack tool's reading of the runtimes' disassembly, on lines of it
start stack_selftest 1 python3 ports/tms570/stack.py --selftest
start evc_efs_test 1 ./obj/evc_efs_test
start evc_s076_check 1 ./obj/evc_s076_check
start evc_s076_run 1 ./obj/evc_s076_run
# the bench's tunnel: the golden in lock-step through a pipe
start evc_tunnel_test 1 ./obj/evc_tunnel_test
# the board's executive on a simulated timer
start evc_executive_test 1 ./obj/evc_executive_test
# the network layers: back to back, fuzz, bounds; their frames checked by
# python3's own build of them
start net_test 1 ./obj/net_test
start net_frames 1 python3 test/tools/net_frames.py
# the DMI's ESP32-P4 board: the packer of the ROM's image, the panel's
# picture and touch
start esp_image 1 python3 -I ports/esp32p4/tools/esp_image.py --selftest
start esp32p4_panel_test 1 ./obj/esp32p4_panel_test
start esp32p4_emac_ring_test 1 ./obj/esp32p4_emac_ring_test
start esp32p4_dsi_test 1 ./obj/esp32p4_dsi_test
start esp32p4_pack_test 1 ./obj/esp32p4_pack_test
start esp32p4_i2c_test 1 ./obj/esp32p4_i2c_test
start esp32p4_ldo_test 1 ./obj/esp32p4_ldo_test
start esp32p4_clock_test 1 ./obj/esp32p4_clock_test
start esp32p4_watchdog_test 1 ./obj/esp32p4_watchdog_test
start esp32p4_psram_tuning_test 1 ./obj/esp32p4_psram_tuning_test
start esp32p4_supply_test 1 ./obj/esp32p4_supply_test
start esp32p4_cache_test 1 ./obj/esp32p4_cache_test
# the memory routines of the bare targets: every alignment and length
start mem_test 1 ./obj/mem_test
# the website's documentation: every chapter converts, every link and demo
# exists, the tables of site/js/generated/ are today's (its self-test too)
start site_docs 1 python3 test/tools/site_docs.py --check
wait

# Every result in the order above; a failing check shows its last lines
# and fails the script with its exit status (a plain "cmd | tail -1"
# would take the exit status of tail and lose the check's).
failed=0
for name in $names; do
   status=$(cat "$tmp/$name.rc" 2>/dev/null || echo 99)
   if [ "$status" -ne 0 ]; then
      tail -n 12 "$tmp/$name.out"
      echo "check.sh: FAILED: $(cat "$tmp/$name.cmd") (exit $status)" >&2
      [ "$failed" -ne 0 ] || failed=$status
   else
      tail -n "$(cat "$tmp/$name.n")" "$tmp/$name.out"
   fi
done
[ "$failed" -eq 0 ] || exit "$failed"
echo "check.sh: ok"
