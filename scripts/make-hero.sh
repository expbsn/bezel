#!/bin/bash
# Renders the README animation (docs/hero.webp) from the real card view.
# Needs img2webp (brew install webp).
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -q
frames="$(mktemp -d)"
trap 'rm -rf "$frames"' EXIT
.build/debug/Bezel --render-hero "$frames"
args=(-loop 0 -lossy -q 82 -m 6)
while read -r name ms; do
  args+=(-d "$ms" "$frames/$name")
done < "$frames/frames.txt"
img2webp "${args[@]}" -o docs/hero.webp
echo "Wrote docs/hero.webp ($(du -h docs/hero.webp | cut -f1))"
