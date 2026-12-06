#!/bin/bash
# Build OpenVoice from source and install it to ~/Applications.
#
#   ./install.sh                 build, sign, install, launch
#   ./install.sh --uninstall     remove the app (keeps your saved transcripts)
#
# Environment:
#   DEST                      install folder (default: ~/Applications)
#   OPENVOICE_SIGN_IDENTITY   code-signing identity name (default: "OpenVoice Local Signing")
#   OPENVOICE_NO_LAUNCH=1     do not launch after installing
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="OpenVoice"
BUNDLE_ID="com.cosmix.openvoice"
DEST="${DEST:-$HOME/Applications}"
APP="$DEST/$APP_NAME.app"
IDENTITY="${OPENVOICE_SIGN_IDENTITY:-OpenVoice Local Signing}"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

say() { printf '\033[1m==> %s\033[0m\n' "$*"; }
die() { printf '\033[31merror:\033[0m %s\n' "$*" >&2; exit 1; }

quit_running() {
  # Only touch an instance that is running from the folder we are about to replace.
  pgrep -f "$APP/Contents/MacOS/$APP_NAME" >/dev/null 2>&1 || return 0
  osascript -e "tell application id \"$BUNDLE_ID\" to quit" >/dev/null 2>&1 || true
  sleep 1
  pkill -f "$APP/Contents/MacOS/$APP_NAME" >/dev/null 2>&1 || true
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
command -v swiftc >/dev/null || die "Swift compiler not found. Install the command line tools:  xcode-select --install"

# A stable signing identity keeps macOS permissions (Accessibility, Microphone)
# valid across rebuilds. Ad-hoc signatures change on every build.
have_identity() { security find-identity -p codesigning 2>/dev/null | grep -q "\"$IDENTITY\""; }

create_identity() {
  say "Creating local code-signing certificate \"$IDENTITY\" (one time)"
  local tmp; tmp="$(mktemp -d)"
  cat > "$tmp/openssl.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $IDENTITY
[ext]
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
basicConstraints = critical, CA:false
CNF
  /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$tmp/openssl.cnf" \
    -keyout "$tmp/key.pem" -out "$tmp/cert.pem" >/dev/null 2>&1
  /usr/bin/openssl pkcs12 -export -inkey "$tmp/key.pem" -in "$tmp/cert.pem" \
    -out "$tmp/id.p12" -name "$IDENTITY" -passout pass:openvoice >/dev/null 2>&1
  security import "$tmp/id.p12" -k "$KEYCHAIN" -P openvoice -T /usr/bin/codesign >/dev/null
  rm -rf "$tmp"
}

have_identity || create_identity

say "Compiling"
mkdir -p build
swiftc -O -o "build/$APP_NAME" Models.swift Views.swift main.swift 2>&1 | grep -E "error" -A3 || true
[[ -x "build/$APP_NAME" ]] || die "Build failed."

say "Assembling $APP"
quit_running
mkdir -p "$DEST"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/Info.plist"
cp "build/$APP_NAME" "$APP/Contents/MacOS/$APP_NAME"
cp assets/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

say "Signing"
if have_identity && codesign --force --sign "$IDENTITY" "$APP" >/dev/null 2>&1; then
  echo "Signed with \"$IDENTITY\""
else
  echo "warning: could not sign with \"$IDENTITY\"; falling back to an ad-hoc signature." >&2
  echo "         macOS will ask for Accessibility again after every rebuild." >&2
  codesign --force --sign - "$APP"
fi
touch "$APP"

say "Installed: $APP"
if [[ -z "${OPENVOICE_NO_LAUNCH:-}" ]]; then
  open "$APP"
  cat <<MSG

First launch: allow Microphone, then enable OpenVoice under
System Settings → Privacy & Security → Accessibility so it can paste.
Dictate anywhere with ⌥Space.
MSG
fi
