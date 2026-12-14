#!/bin/sh
# Whether a bare program's link map takes memcpy, memmove and memset from
# Mem_C (ports/mem, the object mem_c.o), the only memory routines of both
# boxes, and none of the runtime's (s-memcop.o, s-memmov.o, s-memset.o):
# a stale object, an archive's order or a project that leaves ports/mem
# out would link the runtime's silently, with equal outputs and other
# instruction counts. The builds of the bare DMI (ports/dmi/run.sh) and
# of the board's programs (ports/esp32p4/build.sh) call it after the
# link; ports/tms570/qemu/setup.sh checks its two mains the same way.
#
#   ports/mem/check_map.sh <program.map> [<label>]
#
# Exit 0 when the three come from mem_c.o; 1 with a line naming the
# object that holds a routine (or "nowhere") otherwise.
MAP=$1
LABEL=${2:-$MAP}
if [ ! -f "$MAP" ]; then
   echo "$LABEL: no link map $MAP"
   exit 1
fi
STATUS=0
for R in memcpy memmove memset; do
   # " .text.memcpy  0xADDR  0xSIZE  object" on one line, or the address,
   # size and object on the next when the section's name is long
   OBJ=$(awk -v s=".text.$R" '
      found { print $3; exit }
      $1 == s { if (NF >= 4) { print $4; exit } found = 1 }' "$MAP")
   case $OBJ in
      */mem_c.o|mem_c.o) ;;
      *) echo "$LABEL: $R is not Mem_C's: from ${OBJ:-nowhere} ($MAP)"
         STATUS=1 ;;
   esac
done
if grep -E 's-mem(cop|mov|set)\.o' "$MAP" >/dev/null; then
   echo "$LABEL: the runtime's memory routines are linked: $(grep -o -E '[^ ]*s-mem(cop|mov|set)\.o\)?' "$MAP" | sort -u | tr '\n' ' ')($MAP)"
   STATUS=1
fi
exit $STATUS
