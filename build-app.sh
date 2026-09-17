#!/bin/bash
#
# Rebuild "Mail Cleanup.app" from the Swift package + mail-cleanup.applescript.
#
# The app is the menubar and the TCC identity (Automation + Accessibility).
# It embeds a compiled copy of the AppleScript engine, so run this after
# every edit to the source or the app will silently keep running the old logic.
#

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$SCRIPT_DIR"

APP="$HOME/Applications/Mail Cleanup.app"
SOURCE="$SCRIPT_DIR/mail-cleanup.applescript"
ICON_SRC="$SCRIPT_DIR/Resources/AppIcon.icns"

if ! command -v swift >/dev/null 2>&1; then
  echo "Mail Cleanup needs the Swift toolchain. Install Xcode or the Command Line Tools:" >&2
  echo "  xcode-select --install" >&2
  exit 1
fi

echo "Building MailCleanup…"
swift build -c release --product MailCleanup
BIN="$SCRIPT_DIR/.build/release/MailCleanup"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$BIN" "$APP/Contents/MacOS/MailCleanup"
osacompile -o "$APP/Contents/Resources/mail-cleanup.scpt" "$SOURCE"
if [ -f "$ICON_SRC" ]; then
  cp "$ICON_SRC" "$APP/Contents/Resources/AppIcon.icns"
fi

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>Mail Cleanup</string>
    <key>CFBundleDisplayName</key>
    <string>Mail Cleanup</string>
    <key>CFBundleIdentifier</key>
    <string>com.mail-cleanup.app</string>
    <key>CFBundleVersion</key>
    <string>2</string>
    <key>CFBundleShortVersionString</key>
    <string>1.1.0</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleExecutable</key>
    <string>MailCleanup</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSAppleEventsUsageDescription</key>
    <string>Mail Cleanup clears junk, trash and rule-matched messages in Apple Mail.</string>
</dict>
</plist>
PLIST

# Pick the identity: CODESIGN_IDENTITY if set, else the first valid
# code-signing certificate in the keychain (an Apple Development or Developer
# ID cert is stable across rebuilds), else ad-hoc as a last resort.
IDENTITY="${CODESIGN_IDENTITY:-}"
if [ -z "$IDENTITY" ]; then
  IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null \
    | sed -n 's/^ *1) \([0-9A-F]\{40\}\) .*/\1/p')"
fi
if [ -z "$IDENTITY" ]; then
  IDENTITY="-"
  echo "WARNING: no code-signing certificate found; signing ad-hoc." >&2
  echo "         Accessibility must be re-granted after every rebuild." >&2
else
  echo "Signing with: $(security find-identity -v -p codesigning | grep "$IDENTITY" | sed 's/^ *[0-9]*) [0-9A-F]* //')"
fi
codesign --force --sign "$IDENTITY" "$APP"
codesign --verify --verbose=1 "$APP"

echo "Rebuilt: $APP"
