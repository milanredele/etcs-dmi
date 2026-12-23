#!/bin/sh
# Assemble the project's website (GitHub Pages):
#   test/wasm/site.sh <output directory>
# The browser test bench where it has always been, test/wasm/ of the site,
# with the repository's layout kept so that the page finds the sounds under
# doc/ exactly as it does when the repository itself is served; the
# modules once, there (the demos of the other pages load these copies);
# then test/tools/site_docs.py writes the landing page at the root, the
# style and the scripts of site/, the developer documentation of doc/dev/
# under docs/ and the guide of doc/guide/ under guide/. Build the modules
# first (build.sh).
set -e
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
OUT=${1:?usage: site.sh <output directory>}
SOUNDS=doc/SRS/ERA_ERTMS_015560_v400/sounds

for f in dmi.wasm evc.wasm onboard.wasm; do
   [ -f "$ROOT/test/wasm/$f" ] || { echo "missing test/wasm/$f: run test/wasm/build.sh" >&2; exit 1; }
done

rm -rf "$OUT"
mkdir -p "$OUT/test/wasm" "$OUT/$SOUNDS"
cp "$ROOT/test/wasm/index.html" "$ROOT/test/wasm/dmi.wasm" "$ROOT/test/wasm/evc.wasm" \
   "$ROOT/test/wasm/onboard.wasm" "$ROOT/test/wasm/onboard.cfg" "$OUT/test/wasm/"
cp "$ROOT/$SOUNDS"/*.wav "$OUT/$SOUNDS/"
python3 "$ROOT/test/tools/site_docs.py" "$OUT"
du -sh "$OUT"
