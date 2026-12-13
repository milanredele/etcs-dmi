#!/bin/sh
# ETCS on-board (EVC): flow analysis and proof of the SPARK units of evc/
# with gnatprove (doc/EVC-PLAN.md §2). Fails unless every check is
# proved.
#
# gnatprove is not a dependency of the crate: install it outside the
# repository (never run alr inside it), e.g.
#     mkdir -p ~/dev/tools && cd ~/dev/tools && alr get gnatprove=15.1.0
# and put its bin/ directory on PATH, or point GNATPROVE at the binary.
# The GNAT compiler must be on PATH as for the build.
#
# Usage: evc/prove.sh [extra gnatprove switches]
# e.g. evc/prove.sh --report=all to list every proved check,
#      evc/prove.sh -u evc_fixed.adb for one unit during development,
#      also by its name: -u EVC_Core.Modes or -u evc_core-modes.
#      evc/prove.sh -u evc_core --limit-subp=evc_core.ads:308 proves one
#      subprogram (no flow analysis of the rest of the unit); several
#      --limit-subp are proved one after the other, each in its own run
#      (gnatprove alone keeps only the last).
# A merge is verified by the full run, not by gnatprove's --replay: the
# file cache below answers a known condition before why3 sees it, so
# the sessions under obj/evc/gnatprove keep the goals of the last real
# prover run and a replay reports the current checks unproved.
# The full report is obj/evc/gnatprove/gnatprove.out.
#
# Proof results are shared across worktrees and branches through
# gnatprove's file cache (package Prove in etcs_evc.gpr): the directory
# ETCS_PROOF_CACHE, by default ~/.local/share/etcs-dmi/proof-cache. A
# fresh worktree therefore re-proves only what changed.
#
# One proof at a time on the machine: a run takes every core, and two at
# once only slow each other down. A second prove.sh waits for the first
# (the lock is a directory in the cache; ETCS_PROVE_NOLOCK=1 skips it).
#
# Why3's garbage collector: gnatwhy3 is an OCaml program that runs on
# the collector's defaults, and a third of its time is the collector's
# on the large subprograms. OCAMLRUNPARAM (a larger minor heap, a lazier
# major collection) is set here unless the caller sets it; it changes
# no prover input. Measured on 2026-11-30: EVC_Core.Tick alone 734 s
# to 515 s, a full run 856 s to 657 s, the largest gnatwhy3 process
# 1.8 GB to 2.4 GB.
#
# The margin: the limit of a prover attempt is 100000 steps with 60 s as
# a backstop (package Prove). A check that is proved with more than
# ETCS_PROOF_MAX_STEPS (default 60000) steps or ETCS_PROOF_MAX_SECONDS
# (default 20) seconds fails the run although it is proved: it is too
# close to the limit to stay proved when the code around it changes, and
# is to be made easier (an assertion, a lemma, a smaller subprogram).
#
# The conditions (VCs) of a check: a loop without a loop invariant of at
# most 20 iterations (by its bounds, or by the range of their types) is
# unrolled by gnatprove, every check of its body proved once per
# iteration and path (16 or 32 VCs where 1 or 2 do).
# The run prints the number of checks of 16 VCs or more and the largest,
# and fails when there are more than ETCS_PROOF_MAX_WIDE (default 6) of
# them: today 4, postconditions over many paths (EVC-PLAN §2); a new one
# is most likely a loop that needs an invariant; evc/prove.sh --wide
# lists them from the last run's log. --info lists the loops
# gnatprove unrolls ("unrolling loop"); the run counts them when given.
#
# No warnings: the on-board proves without a warning of gnatprove or of
# the compiler (a dead statement, an unused variable or initial value,
# ...). A "warning:" line in the log fails the run; remove the warning at
# its cause (pragma Warnings (Off) only when the warning is wrong, with
# the reason next to it).

set -eu

here=$(cd "$(dirname "$0")/.." && pwd)
cd "$here"

# --wide: the checks of 16 VCs or more of the last run's log (the whole
# on-board after a full run, the unit after -u), the largest first, with
# their VCs over the provers, places and kinds; nothing is proved.
if [ "${1:-}" = "--wide" ]; then
   if [ ! -f obj/evc/prove.log ]; then
      echo "prove.sh: no obj/evc/prove.log: run the proof first" >&2
      exit 2
   fi
   awk '/ info: .* proved \(/ {
      v = 0
      line = $0
      while (match(line, /[0-9]+ VC/)) {
         v += substr(line, RSTART, RLENGTH - 3)
         line = substr(line, RSTART + RLENGTH)
      }
      if (v >= 16) {
         what = $0
         sub(/ \(.*/, "", what)
         sub(/^[^ ]* info: /, "", what)
         printf "%3d VCs  %s  %s\n", v, $1, what
      }
   }' obj/evc/prove.log | sort -rn
   exit 0
fi

cache=${ETCS_PROOF_CACHE:-$HOME/.local/share/etcs-dmi/proof-cache}
mkdir -p "$cache"

OCAMLRUNPARAM=${OCAMLRUNPARAM:-s=4M,o=200}
export OCAMLRUNPARAM

# the deployment target GNAT derives is refused by the clang of macOS 27
# (see test/check.sh)
if [ "$(uname)" = Darwin ] && [ -z "${MACOSX_DEPLOYMENT_TARGET:-}" ]; then
   export MACOSX_DEPLOYMENT_TARGET=15.0
fi

gnatprove=${GNATPROVE:-gnatprove}
if ! command -v "$gnatprove" >/dev/null 2>&1; then
   echo "prove.sh: gnatprove not found (set PATH or GNATPROVE)" >&2
   exit 2
fi

lock=$cache/.prove.lock
if [ -z "${ETCS_PROVE_NOLOCK:-}" ]; then
   # how long this run waited for the lock and how long it held it, one
   # line per run in the cache: the number of proofs that can share the
   # machine is read from it
   asked=$(date +%s)
   what="$*"
   said=
   while ! mkdir "$lock" 2>/dev/null; do
      holder=$(cat "$lock/pid" 2>/dev/null || true)
      if [ -n "$holder" ] && ! kill -0 "$holder" 2>/dev/null; then
         rm -rf "$lock"   # the holder is gone
         continue
      fi
      if [ -z "$said" ]; then
         echo "prove.sh: waiting for the proof of process ${holder:-?}" >&2
         said=1
      fi
      sleep 5
   done
   echo $$ > "$lock/pid"
   got=$(date +%s)
   trap 'rm -rf "$lock"; echo "$(date +%Y-%m-%dT%H:%M:%S) waited=$((got - asked)) ran=$(($(date +%s) - got)) ${what:-all} ($PWD)" >> "$cache/prove-times.log"' EXIT
   trap 'exit 130' INT TERM
fi

# The switches of package Prove in etcs_evc.gpr apply: --mode=all
# (flow analysis and proof), CVC5 and Z3 with a limit in steps,
# --checks-as-errors=on (an unproved check fails the run).
# --report=statistics gives the steps and the time of every proved
# check for the margin; only what is not proved is shown here, the rest
# is in the log.
#
# -u takes a file (evc_fixed.adb, evc_core-modes.adb) or a unit, by its
# Ada name or its file stem (EVC_Core.Modes, evc_core-modes): lowercased,
# "." to "-", the body if evc/ has one, else the spec.
unit_file() {
   case $1 in
      *.adb | *.ads) echo "$1"; return ;;
   esac
   stem=$(echo "$1" | tr 'A-Z.' 'a-z-')
   if [ -n "$(find evc common ports/net ports/mem -name "$stem.adb" | head -1)" ]; then
      echo "$stem.adb"
   elif [ -n "$(find evc common ports/net ports/mem -name "$stem.ads" | head -1)" ]; then
      echo "$stem.ads"
   else
      echo "$1"
   fi
}
# The link between the boxes (common/dmi_link*, etcs_link.gpr) and the
# network's layers (ports/net, ports/net/net.gpr: Ethernet II, ARP,
# IPv4, UDP, Net_Box) and the memory routines of the bare targets
# (ports/mem, ports/mem/mem.gpr) are proved beside the on-board, with the
# same switches and limits, each counted apart; a -u of a unit of the
# link, of the network or of the memory routines proves that project
# alone, a -u of the on-board's or a --limit-subp the on-board's alone.
after_u=
u_evc=
u_link=
u_net=
u_mem=
for arg do
   shift
   case $arg in
      -u) after_u=1 ;;
      -*) after_u= ;;
      *) if [ -n "$after_u" ]; then
            arg=$(unit_file "$arg")
            case $arg in
               dmi_link*) u_link=1 ;;
               net_*) u_net=1 ;;
               mem_*) u_mem=1 ;;
               *) u_evc=1 ;;
            esac
         fi ;;
   esac
   set -- "$@" "$arg"
done

mkdir -p obj/evc obj/link obj/net obj/mem
log=obj/evc/prove.log
gpr=etcs_evc.gpr
summary=obj/evc/gnatprove/gnatprove.out
link_summary=obj/link/gnatprove/gnatprove.out
net_summary=obj/net/gnatprove/gnatprove.out
mem_summary=obj/mem/gnatprove/gnatprove.out
status=0

# gnatprove keeps only the last of several --limit-subp switches: each one
# is proved in a run of its own, with the other switches, the logs one
# after the other in $log.
limits=
for arg do
   case $arg in
      --limit-subp=*) limits="$limits ${arg#--limit-subp=}" ;;
   esac
done
if [ -n "$limits" ]; then
   for arg do
      shift
      case $arg in
         --limit-subp=*) ;;
         *) set -- "$@" "$arg" ;;
      esac
   done
fi

# One gnatprove run, its log appended to $log. The summary's Unproved
# column is read too: a run fails on an unproved check even when
# gnatprove prints no message line for it and exits 0.
prove_once() {
   "$gnatprove" -P "$gpr" -j0 --report=statistics "$@" >> "$log" 2>&1 \
      || status=$?
   if [ -f "$summary" ]; then
      unproved=$(awk '/^Total/ { print $NF; exit }' "$summary")
      if [ -n "$unproved" ] && [ "$unproved" != "." ]; then
         echo "prove.sh: the summary counts unproved checks ($*)" >> "$log"
         [ "$status" -ne 0 ] || status=1
      fi
   fi
}

: > "$log"
rm -f "$log.sum" "$log.link" "$log.net" "$log.mem"
if [ -z "$limits" ]; then
   if [ -z "$u_link$u_net$u_mem" ] || [ -n "$u_evc" ]; then
      if [ -n "$u_link$u_net$u_mem" ]; then
         echo "prove.sh: -u of the on-board and of the link: the on-board's units only" >> "$log"
      fi
      prove_once "$@"
   else
      rm -f "$summary"
   fi
   if [ -z "$u_evc$u_net$u_mem" ]; then
      echo "prove.sh: the link (etcs_link.gpr)" >> "$log"
      gpr=etcs_link.gpr
      evc_summary=$summary
      summary=$link_summary
      prove_once "$@"
      summary=$evc_summary
      gpr=etcs_evc.gpr
      [ -f "$link_summary" ] && cp "$link_summary" "$log.link"
   fi
   if [ -z "$u_evc$u_link$u_mem" ]; then
      echo "prove.sh: the network (ports/net/net.gpr)" >> "$log"
      gpr=ports/net/net.gpr
      evc_summary=$summary
      summary=$net_summary
      prove_once "$@"
      summary=$evc_summary
      gpr=etcs_evc.gpr
      [ -f "$net_summary" ] && cp "$net_summary" "$log.net"
   fi
   if [ -z "$u_evc$u_link$u_net" ]; then
      echo "prove.sh: the memory routines (ports/mem/mem.gpr)" >> "$log"
      gpr=ports/mem/mem.gpr
      evc_summary=$summary
      summary=$mem_summary
      prove_once "$@"
      summary=$evc_summary
      gpr=etcs_evc.gpr
      [ -f "$mem_summary" ] && cp "$mem_summary" "$log.mem"
   fi
else
   for subp in $limits; do
      echo "prove.sh: --limit-subp=$subp" >> "$log"
      prove_once "$@" "--limit-subp=$subp"
      if [ -f "$summary" ]; then
         sed -n '/^Summary of SPARK analysis/,/^Total/p' "$summary" >> "$log.sum"
      fi
   done
fi
grep -v ': info: ' "$log" || true

if [ -n "$limits" ] && [ -f "$log.sum" ]; then
   cat "$log.sum"
   rm -f "$log.sum"
elif [ -f "$summary" ]; then
   sed -n '/^Summary of SPARK analysis/,/^Total/p' "$summary"
fi
if [ -f "$log.link" ] || [ -f "$log.net" ] || [ -f "$log.mem" ]; then
   link_total=
   net_total=
   mem_total=
   if [ -f "$log.link" ]; then
      echo "The link (etcs_link.gpr):"
      sed -n '/^Summary of SPARK analysis/,/^Total/p' "$log.link"
      link_total=$(awk '/^Total/ { print $2; exit }' "$log.link")
      rm -f "$log.link"
   fi
   if [ -f "$log.net" ]; then
      echo "The network (ports/net/net.gpr):"
      sed -n '/^Summary of SPARK analysis/,/^Total/p' "$log.net"
      net_total=$(awk '/^Total/ { print $2; exit }' "$log.net")
      rm -f "$log.net"
   fi
   if [ -f "$log.mem" ]; then
      echo "The memory routines (ports/mem/mem.gpr):"
      sed -n '/^Summary of SPARK analysis/,/^Total/p' "$log.mem"
      mem_total=$(awk '/^Total/ { print $2; exit }' "$log.mem")
      rm -f "$log.mem"
   fi
   evc_total=
   if [ -f "$summary" ] && [ -z "$u_link$u_net$u_mem" ]; then
      evc_total=$(awk '/^Total/ { print $2; exit }' "$summary")
   fi
   echo "prove.sh: checks: the on-board ${evc_total:-not run}, the link ${link_total:-not run}, the network ${net_total:-not run}, the memory routines ${mem_total:-not run}"
fi

max_steps=${ETCS_PROOF_MAX_STEPS:-60000}
max_seconds=${ETCS_PROOF_MAX_SECONDS:-20}
max_wide=${ETCS_PROOF_MAX_WIDE:-6}
awk -v max_steps="$max_steps" -v max_seconds="$max_seconds" \
    -v max_wide="$max_wide" '
   / info: unrolling loop/ || /^  unrolling loop/ { unrolled++ }
   /warning:/ { warnings++ }
   / info: .* proved \(/ {
      where = $1
      line = $0
      top_s = 0; top_t = 0
      while (match(line, /in max [0-9.]+ seconds and [0-9]+ step/)) {
         part = substr(line, RSTART, RLENGTH)
         split(part, w, " ")
         if (w[3] + 0 > top_t) top_t = w[3] + 0
         if (w[6] + 0 > top_s) top_s = w[6] + 0
         line = substr(line, RSTART + RLENGTH)
      }
      vcs = 0   # the VCs of the check, over the provers
      line = $0
      while (match(line, /[0-9]+ VC/)) {
         vcs += substr(line, RSTART, RLENGTH - 3)
         line = substr(line, RSTART + RLENGTH)
      }
      if (vcs >= 16) wide++
      if (vcs > best_v) { best_v = vcs; best_v_at = where }
      n++
      if (top_s > best_s) { best_s = top_s; best_s_at = where }
      if (top_t > best_t) { best_t = top_t; best_t_at = where }
      if (top_s > max_steps || top_t > max_seconds) {
         printf "prove.sh: too close to the limit: %s %d steps, %.1f s\n",
                where, top_s, top_t
         bad++
      }
   }
   END {
      if (n == 0) {
         print "prove.sh: proof margin: no statistics in this run"
      } else {
         printf "prove.sh: proof margin: at most %d of 100000 steps (%s), %.1f of 60 s (%s)\n",
                best_s, best_s_at, best_t, best_t_at
         printf "prove.sh: checks of 16 VCs or more: %d of at most %d, the largest %d VCs (%s)\n",
                wide, max_wide, best_v, best_v_at
         if (wide > max_wide) {
            print "prove.sh: too many checks of 16 VCs or more: a loop without an invariant? (evc/prove.sh --info)"
            bad++
         }
      }
      if (unrolled > 0)
         printf "prove.sh: loops unrolled: %d\n", unrolled
      if (warnings > 0) {
         printf "prove.sh: %d warning lines (shown above; none allowed)\n",
                warnings
         bad++
      }
      exit (bad > 0) ? 1 : 0
   }' "$log" || { [ "$status" -ne 0 ] || status=1; }
exit $status
