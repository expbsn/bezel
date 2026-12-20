#!/usr/bin/env bash
# Bezel installer
#   curl -fsSL https://raw.githubusercontent.com/expbsn/bezel/main/install.sh | bash
#
# Downloads the latest release. If there is none (or BEZEL_FROM_SOURCE=1),
# it builds from source, which needs the Xcode Command Line Tools.
set -euo pipefail

REPO="${BEZEL_REPO:-expbsn/bezel}"
REF="${BEZEL_REF:-main}"

bold() { printf '\033[1m%s\033[0m\n' "$*"; }
say()  { printf '\033[1m==>\033[0m %s\n' "$*"; }
die()  { printf '\033[31mError:\033[0m %s\n' "$*" >&2; exit 1; }

[[ "$(uname)" == "Darwin" ]] || die "Bezel runs on macOS only."
major="$(sw_vers -productVersion | cut -d. -f1)"
(( major >= 13 )) || die "Bezel needs macOS 13 (Ventura) or newer."

if [[ -w /Applications ]]; then DEST="/Applications"; else DEST="$HOME/Applications"; mkdir -p "$DEST"; fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
APP=""

if [[ "${BEZEL_FROM_SOURCE:-0}" != "1" ]]; then
  say "Downloading the latest release…"
  if curl -fsSL -o "$TMP/Bezel.zip" "https://github.com/$REPO/releases/latest/download/Bezel.zip" 2>/dev/null; then
    ditto -x -k "$TMP/Bezel.zip" "$TMP/release"
    APP="$TMP/release/Bezel.app"
  else
    say "No release found, building from source instead."
  fi
fi

if [[ -z "$APP" ]]; then
  if ! xcrun --find swift >/dev/null 2>&1; then
    die "Building needs Apple's developer tools. Run 'xcode-select --install', then run this installer again."
  fi
  say "Downloading the source…"
  curl -fsSL "https://github.com/$REPO/archive/refs/heads/$REF.tar.gz" | tar -xz -C "$TMP"
  SRC="$(find "$TMP" -mindepth 1 -maxdepth 1 -type d -name '*-*' | head -n 1)"
  [[ -n "$SRC" ]] || die "Could not unpack the source."
  say "Building (this takes a minute)…"
  (cd "$SRC" && ./scripts/build-app.sh >/dev/null)
  APP="$SRC/build/Bezel.app"
fi

[[ -d "$APP" ]] || die "Build failed: Bezel.app not found."

say "Installing to $DEST/Bezel.app…"
pkill -x Bezel 2>/dev/null && sleep 1 || true
rm -rf "$DEST/Bezel.app"
ditto "$APP" "$DEST/Bezel.app"
xattr -dr com.apple.quarantine "$DEST/Bezel.app" 2>/dev/null || true

open "$DEST/Bezel.app"
echo
bold "Bezel is running. Look for its icon in the menu bar."
echo "  • Press ⌃⌥Space to see a card right away."
echo "  • Put your .md decks into the folder from Menu → Decks → Open Decks Folder."
echo "  • Uninstall: curl -fsSL https://raw.githubusercontent.com/$REPO/main/uninstall.sh | bash"
