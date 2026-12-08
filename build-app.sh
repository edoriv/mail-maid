#!/bin/bash
set -euo pipefail
cd "$(cd "$(dirname "$0")" && pwd)"
APP="${APP_PATH:-$PWD/.build/Mail Maid.app}"
if [ "$(uname -s)" != Darwin ]; then
  echo "Mail Maid must be built on macOS." >&2
  exit 1
fi
swift build --build-system native -c release --product MailCleanup
BIN="$(swift build --build-system native -c release --show-bin-path)/MailCleanup"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/MailMaid"
osacompile -o "$APP/Contents/Resources/mail-maid.scpt" mail-cleanup.applescript
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Mail Maid</string>
<key>CFBundleDisplayName</key><string>Mail Maid</string>
<key>CFBundleIdentifier</key><string>com.edoriv.mail-maid</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleExecutable</key><string>MailMaid</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
<key>NSAppleEventsUsageDescription</key><string>Mail Maid reads selected Apple Mail rules and moves matching messages only when you authorize it.</string>
</dict></plist>
PLIST
codesign --force --sign "${CODESIGN_IDENTITY:--}" "$APP"
codesign --verify --strict --verbose=1 "$APP"
echo "Built: $APP"
