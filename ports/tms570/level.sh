# Sourced by build.sh, stack.sh and qemu/setup.sh: the optimisation
# level of the on-board's cross builds, in one place.
#
#   ETCS_TMS570_OPT   the compiler's level, -O2 by default (the decision
#                     of doc/EVC-PLAN.md; another one is for measuring)
#
# Sets OPT_FLAG (the switch) and OPT_SUFFIX: empty at -O2, else the
# switch itself ("-Os"), appended to the object and output directories
# (obj/evc/tms570-Os, obj/qemu-Os) so that a build at another level
# never rebuilds or overwrites the default's objects.

OPT_FLAG=${ETCS_TMS570_OPT:--O2}
case "$OPT_FLAG" in
   -O0|-O1|-O2|-O3|-Os|-Og|-Oz) ;;
   *) echo "ETCS_TMS570_OPT: $OPT_FLAG is not one of -O0 -O1 -O2 -O3 -Os -Og -Oz" >&2
      exit 1 ;;
esac
if [ "$OPT_FLAG" = "-O2" ]; then
   OPT_SUFFIX=
else
   OPT_SUFFIX=$OPT_FLAG
fi
