#!/bin/bash
# ---------------------------------------------------------------
#  Treeline - one-time setup for macOS
#  Builds Treeline.app and treeline-bench in this folder from the Swift sources,
#  using Apple's own Swift compiler (Xcode Command Line Tools). Nothing else is
#  downloaded or installed.
#  TREELINE_UNATTENDED=1 skips the Terminal prompts. TREELINE_NO_OPEN=1 skips opening the app.
# ---------------------------------------------------------------
cd "$(dirname "$0")" || exit 1
DIR="$(pwd)"
VERSION="0.1"

pause() { [ -n "$TREELINE_UNATTENDED" ] || read -n 1 -s -r -p "$1"; }
fail() { echo; echo "[!] $1"; echo "    See README.md."; pause "Press any key to close."; exit 1; }

echo
echo "=== Treeline setup ==="
echo

if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "Apple's Command Line Tools are needed to build Treeline (a one-time, free install from Apple)."
  [ -n "$TREELINE_UNATTENDED" ] || xcode-select --install 2>/dev/null
  fail "Finish the Command Line Tools install in the window that opened, then run this setup again."
fi
xcrun swiftc --version 2>&1 | head -1

osascript -e 'tell application "Treeline" to quit' >/dev/null 2>&1
pkill -x Treeline >/dev/null 2>&1

ARCH="$(uname -m)"
TARGET="$ARCH-apple-macos13.0"
APP="$DIR/Treeline.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" || fail "Could not create Treeline.app here."

CORE=(Sources/Core/*.swift)
ERR="${TMPDIR:-/tmp}/treeline-build-$$.txt"

build_all() {
  xcrun swiftc -O -swift-version 5 -target "$TARGET" "$@" -module-name Treeline \
    -o "$APP/Contents/MacOS/Treeline" "${CORE[@]}" Sources/App/*.swift \
    -framework AppKit -framework CoreServices -framework UniformTypeIdentifiers -lsqlite3 || return 1
  xcrun swiftc -O -swift-version 5 -target "$TARGET" "$@" -module-name TreelineBench \
    -o "$DIR/treeline-bench" "${CORE[@]}" Sources/Bench/main.swift \
    -framework CoreServices -lsqlite3 || return 1
}

echo "Building Treeline.app and treeline-bench for $ARCH (about a minute) ..."
# Some Command Line Tools ship an SDK newer than their own compiler. If the default
# SDK fails, try the other installed SDKs, newest first.
if ! build_all 2>"$ERR"; then
  built=0
  for sdk in $(ls -d /Library/Developer/CommandLineTools/SDKs/MacOSX[0-9]*.sdk 2>/dev/null | sort -r); do
    echo "The default SDK didn't work; trying $(basename "$sdk") ..."
    if build_all -sdk "$sdk" 2>>"$ERR"; then built=1; break; fi
  done
  if [ $built -ne 1 ]; then
    grep -E "error|warning: unre" "$ERR" | head -40
    [ -n "$TREELINE_VERBOSE" ] && cat "$ERR"
    rm -f "$ERR"
    fail "The build failed. Send the messages above to Claude."
  fi
fi
rm -f "$ERR"

# Icon from AppIcon.png
ICONSET="${TMPDIR:-/tmp}/Treeline-$$.iconset"
mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
  sips -z $s $s AppIcon.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null 2>&1
  sips -z $((s*2)) $((s*2)) AppIcon.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null 2>&1
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns" 2>/dev/null || echo "(Icon skipped.)"
rm -rf "$ICONSET"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Treeline</string>
  <key>CFBundleDisplayName</key><string>Treeline</string>
  <key>CFBundleIdentifier</key><string>local.linework.treeline</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleExecutable</key><string>Treeline</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSDesktopFolderUsageDescription</key><string>Treeline shows the files in your Desktop folder.</string>
  <key>NSDocumentsFolderUsageDescription</key><string>Treeline shows the files in your Documents folder.</string>
  <key>NSDownloadsFolderUsageDescription</key><string>Treeline shows the files in your Downloads folder.</string>
  <key>NSRemovableVolumesUsageDescription</key><string>Treeline shows the files on your drives.</string>
  <key>NSNetworkVolumesUsageDescription</key><string>Treeline shows the files on network drives.</string>
</dict>
</plist>
PLIST

# Ad-hoc signature: for this Mac only, no Apple Developer ID.
codesign --force --sign - --identifier local.linework.treeline "$APP" >/dev/null 2>&1 || echo "(Signing skipped; the app still runs.)"
codesign --force --sign - "$DIR/treeline-bench" >/dev/null 2>&1
defaults write local.linework.treeline NSQuitAlwaysKeepsWindows -bool false 2>/dev/null
xattr -dr com.apple.quarantine "$DIR" 2>/dev/null
touch "$APP"

echo
echo "Setup finished."
echo "  Treeline.app      the file browser"
echo "  treeline-bench    the speed check: ./treeline-bench --app Treeline.app"
[ -n "$TREELINE_NO_OPEN" ] || open "$APP"
echo
pause "Press any key to close."
echo
