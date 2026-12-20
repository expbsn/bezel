#!/usr/bin/env bash
# Removes Bezel. Pass --purge to also delete your decks and progress.
#   curl -fsSL https://raw.githubusercontent.com/expbsn/bezel/main/uninstall.sh | bash -s -- --purge
set -euo pipefail

pkill -x Bezel 2>/dev/null || true
for dir in /Applications "$HOME/Applications"; do
  if [[ -d "$dir/Bezel.app" ]]; then
    rm -rf "$dir/Bezel.app"
    echo "Removed $dir/Bezel.app"
  fi
done

if [[ "${1:-}" == "--purge" ]]; then
  rm -rf "$HOME/Library/Application Support/Bezel"
  defaults delete io.github.expbsn.bezel 2>/dev/null || true
  echo "Removed decks, progress and settings."
else
  echo "Your decks and progress are kept in ~/Library/Application Support/Bezel"
  echo "(run with --purge to delete them too)."
fi
