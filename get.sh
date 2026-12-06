#!/bin/bash
# Install the prebuilt OpenVoice app from the latest GitHub release. No Xcode needed.
#
#   curl -fsSL https://raw.githubusercontent.com/sk1122/openvoice/main/get.sh | bash
#
# Options (pass after `bash -s --`):
#   --uninstall          remove the app (saved transcripts are kept)
# Environment:
#   VERSION=v0.2.0       install a specific release instead of the latest
#   DEST=~/Applications  install folder
#   OPENVOICE_NO_LAUNCH=1  do not launch after installing
set -euo pipefail

REPO="sk1122/openvoice"
ASSET="OpenVoice-macos-arm64.zip"
DEST="${DEST:-$HOME/Applications}"
APP="$DEST/OpenVoice.app"
BUNDLE_ID="com.cosmix.openvoice"

say() { printf '\033[1m==> %s\033[0m\n' "$*"; }
die() { printf '\033[31merror:\033[0m %s\n' "$*" >&2; exit 1; }

quit_running() {
  pgrep -f "$APP/Contents/MacOS/OpenVoice" >/dev/null 2>&1 || return 0
  osascript -e "tell application id \"$BUNDLE_ID\" to quit" >/dev/null 2>&1 || true
  sleep 1
  pkill -f "$APP/Contents/MacOS/OpenVoice" >/dev/null 2>&1 || true
}

if [[ "${1:-}" == "--uninstall" ]]; then
  say "Removing $APP"
  quit_running
  rm -rf "$APP"
  echo "Done. Transcripts are kept in ~/Library/Application Support/OpenVoice."
  echo "To also reset permissions:  tccutil reset All $BUNDLE_ID"
  exit 0
fi

[[ "$(uname)" == "Darwin" ]] || die "OpenVoice only runs on macOS."
[[ "$(uname -m)" == "arm64" ]] || die "The prebuilt app is Apple silicon only. On Intel, build from source: git clone https://github.com/$REPO && cd openvoice && ./install.sh"
major="$(sw_vers -productVersion | cut -d. -f1)"
[[ "$major" -ge 13 ]] || die "OpenVoice needs macOS 13 or later (you have $(sw_vers -productVersion))."

if [[ -n "${VERSION:-}" ]]; then
  base="https://github.com/$REPO/releases/download/$VERSION"
else
  base="https://github.com/$REPO/releases/latest/download"
fi

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

say "Downloading OpenVoice (${VERSION:-latest})"
curl -fL --progress-bar -o "$tmp/$ASSET" "$base/$ASSET" || die "Download failed. Check https://github.com/$REPO/releases"
curl -fsSL -o "$tmp/SHA256SUMS" "$base/SHA256SUMS" || die "Could not download the checksum file."

say "Verifying checksum"
expected="$(awk -v f="$ASSET" '$2 == f { print $1 }' "$tmp/SHA256SUMS")"
actual="$(shasum -a 256 "$tmp/$ASSET" | awk '{ print $1 }')"
[[ -n "$expected" && "$expected" == "$actual" ]] || die "Checksum mismatch. Refusing to install."

say "Installing to $APP"
mkdir -p "$DEST"
ditto -x -k "$tmp/$ASSET" "$tmp/unpacked"
[[ -d "$tmp/unpacked/OpenVoice.app" ]] || die "Unexpected archive layout."
quit_running
rm -rf "$APP"
mv "$tmp/unpacked/OpenVoice.app" "$APP"
xattr -dr com.apple.quarantine "$APP" 2>/dev/null || true

say "Installed: $APP"
if [[ -z "${OPENVOICE_NO_LAUNCH:-}" ]]; then
  open "$APP"
  cat <<MSG

First launch: allow Microphone, then enable OpenVoice under
System Settings → Privacy & Security → Accessibility so it can paste.
It uses your Claude Code login (run \`claude auth login\` if you haven't).
Dictate anywhere with ⌥Space.
MSG
fi
