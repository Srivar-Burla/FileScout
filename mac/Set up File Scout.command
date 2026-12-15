#!/bin/bash
# ---------------------------------------------------------------
#  File Scout - one-time setup for macOS
#  Builds File Scout.app and filescout-bench in this folder from the Swift sources,
#  using Apple's own Swift compiler (Xcode Command Line Tools). Nothing else is
#  downloaded or installed.
#  FILESCOUT_UNATTENDED=1 skips the Terminal prompts. FILESCOUT_NO_OPEN=1 skips opening the app.
# ---------------------------------------------------------------
cd "$(dirname "$0")" || exit 1
DIR="$(pwd)"
VERSION="0.9.0"

pause() { [ -n "$FILESCOUT_UNATTENDED" ] || read -n 1 -s -r -p "$1"; }
fail() { echo; echo "[!] $1"; echo "    See README.md."; pause "Press any key to close."; exit 1; }

echo
echo "=== File Scout setup ==="
echo

if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "Apple's Command Line Tools are needed to build File Scout (a one-time, free install from Apple)."
  [ -n "$FILESCOUT_UNATTENDED" ] || xcode-select --install 2>/dev/null
  fail "Finish the Command Line Tools install in the window that opened, then run this setup again."
fi
xcrun swiftc --version 2>&1 | head -1

osascript -e 'tell application "File Scout" to quit' >/dev/null 2>&1
pkill -x FileScout >/dev/null 2>&1

ARCH="$(uname -m)"
TARGET="$ARCH-apple-macos13.0"
APP="$DIR/File Scout.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" || fail "Could not create File Scout.app here."

CORE=(Sources/Core/*.swift)
ERR="${TMPDIR:-/tmp}/filescout-build-$$.txt"

build_all() {
  xcrun swiftc -O -swift-version 5 -target "$TARGET" "$@" -module-name FileScout \
    -o "$APP/Contents/MacOS/FileScout" "${CORE[@]}" Sources/App/*.swift \
    -framework AppKit -framework CoreServices -framework UniformTypeIdentifiers -framework Quartz -framework QuickLookThumbnailing -lsqlite3 || return 1
  xcrun swiftc -O -swift-version 5 -target "$TARGET" "$@" -module-name FileScoutBench \
    -o "$DIR/filescout-bench" "${CORE[@]}" Sources/Bench/main.swift \
    -framework CoreServices -lsqlite3 || return 1
}

echo "Building File Scout.app and filescout-bench for $ARCH (about a minute) ..."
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
    [ -n "$FILESCOUT_VERBOSE" ] && cat "$ERR"
    rm -f "$ERR"
    fail "The build failed. Send the messages above to Claude."
  fi
fi
rm -f "$ERR"

# Linework fonts (Hanken Grotesk, JetBrains Mono; SIL Open Font License)
mkdir -p "$APP/Contents/Resources/Fonts"
cp Resources/Fonts/* "$APP/Contents/Resources/Fonts/" 2>/dev/null || echo "(Fonts missing; the system font is used.)"

# Icon from AppIcon.png
ICONSET="${TMPDIR:-/tmp}/FileScout-$$.iconset"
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
  <key>CFBundleName</key><string>File Scout</string>
  <key>CFBundleDisplayName</key><string>File Scout</string>
  <key>CFBundleIdentifier</key><string>local.linework.filescout</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleExecutable</key><string>FileScout</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <!-- Lists File Scout in Open With for folders. Other apps hand it a folder or file with open -a "File Scout" PATH.
       Rank Alternate: File Scout is offered in Open With, never made the default. -->
  <key>CFBundleDocumentTypes</key>
  <array>
    <dict>
      <key>CFBundleTypeName</key><string>Folder</string>
      <key>CFBundleTypeRole</key><string>Viewer</string>
      <key>LSHandlerRank</key><string>Alternate</string>
      <key>LSItemContentTypes</key><array><string>public.folder</string></array>
    </dict>
  </array>
  <key>NSDesktopFolderUsageDescription</key><string>File Scout shows the files in your Desktop folder.</string>
  <key>NSDocumentsFolderUsageDescription</key><string>File Scout shows the files in your Documents folder.</string>
  <key>NSDownloadsFolderUsageDescription</key><string>File Scout shows the files in your Downloads folder.</string>
  <key>NSRemovableVolumesUsageDescription</key><string>File Scout shows the files on your drives.</string>
  <key>NSNetworkVolumesUsageDescription</key><string>File Scout shows the files on network drives.</string>
</dict>
</plist>
PLIST

# Signature. With the File Scout signing certificate (made once by
# "Make File Scout signing certificate.command") every build carries the same
# signature, so macOS keeps folder access and Full Disk Access across updates.
# Without it: an ad-hoc signature, and macOS asks for permissions again after updates.
SIGN_DIR="$HOME/Library/Application Support/File Scout/signing"
SIGN_KC="$SIGN_DIR/filescout-signing.keychain-db"
SIGNED=""
# First install on this Mac: make the File Scout signing certificate (no prompts,
# free, stays on this Mac), so permissions granted once survive every update.
if [ -z "$FILESCOUT_ADHOC" ] && [ ! -f "$SIGN_KC" ] && [ -f "$DIR/Make File Scout signing certificate.command" ]; then
  echo "Making the File Scout signing certificate (one time)..."
  bash "$DIR/Make File Scout signing certificate.command" >/dev/null 2>&1 || echo "(Couldn't make it; using an ad-hoc signature.)"
fi
if [ -z "$FILESCOUT_ADHOC" ] && [ -f "$SIGN_KC" ] && [ -f "$SIGN_DIR/keychain-password" ]; then
  security unlock-keychain -p "$(cat "$SIGN_DIR/keychain-password")" "$SIGN_KC" 2>/dev/null
  # codesign only finds identities in keychains on the search list, so the File Scout
  # keychain joins the list for the moment of signing and the list is put back after.
  KC_LIST=()
  while IFS= read -r line; do
    line="${line#"${line%%[![:space:]]*}"}"; line="${line#\"}"; line="${line%\"}"
    [ -n "$line" ] && [ "$line" != "$SIGN_KC" ] && KC_LIST+=("$line")
  done < <(security list-keychains -d user)
  restore_kc() { security list-keychains -d user -s "${KC_LIST[@]}"; security lock-keychain "$SIGN_KC" 2>/dev/null; }
  trap restore_kc EXIT
  security list-keychains -d user -s "${KC_LIST[@]}" "$SIGN_KC"
  if codesign --force --keychain "$SIGN_KC" --sign "File Scout Local Signing" \
       --identifier local.linework.filescout "$APP" >/dev/null 2>&1; then
    SIGNED="File Scout Local Signing"
  else
    echo "(The File Scout certificate could not sign; using an ad-hoc signature instead.)"
  fi
  restore_kc
  trap - EXIT
fi
if [ -z "$SIGNED" ]; then
  codesign --force --sign - --identifier local.linework.filescout "$APP" >/dev/null 2>&1 || echo "(Signing skipped; the app still runs.)"
  SIGNED="ad-hoc"
fi
echo "Signed: $SIGNED"
codesign --force --sign - "$DIR/filescout-bench" >/dev/null 2>&1
defaults write local.linework.filescout NSQuitAlwaysKeepsWindows -bool false 2>/dev/null
xattr -dr com.apple.quarantine "$DIR" 2>/dev/null
touch "$APP"

echo
echo "Setup finished."
echo "  File Scout.app      the file browser"
echo "  filescout-bench    the speed check: ./filescout-bench --app 'File Scout.app'"
[ -n "$FILESCOUT_NO_OPEN" ] || open "$APP"
echo
pause "Press any key to close."
echo
