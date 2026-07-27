#!/bin/zsh
set -euo pipefail

PROJECT_DIR="${0:A:h:h}"
BUILD_DIR="$PROJECT_DIR/.build"
DIST_DIR="$PROJECT_DIR/dist"
APP_DIR="$DIST_DIR/Cue.app"
SPARKLE_BIN="$BUILD_DIR/artifacts/sparkle/Sparkle/bin"
SPARKLE_ACCOUNT="${CUE_SPARKLE_ACCOUNT:-cue}"
STAGING_DIR=""

cleanup() {
    local exit_code=$?
    if [[ -n "$STAGING_DIR" && -d "$STAGING_DIR" ]]; then
        find "$STAGING_DIR" -depth -delete
    fi
    return $exit_code
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

"$PROJECT_DIR/Scripts/build-app.sh"

if [[ ! -x "$SPARKLE_BIN/generate_keys" \
    || ! -x "$SPARKLE_BIN/generate_appcast" ]]; then
    print -u2 "Sparkle update tools were not found in $SPARKLE_BIN."
    exit 1
fi

VERSION="$(/usr/libexec/PlistBuddy \
    -c "Print :CFBundleShortVersionString" \
    "$APP_DIR/Contents/Info.plist")"
BUILD_NUMBER="$(/usr/libexec/PlistBuddy \
    -c "Print :CFBundleVersion" \
    "$APP_DIR/Contents/Info.plist")"
EMBEDDED_PUBLIC_KEY="$(/usr/libexec/PlistBuddy \
    -c "Print :SUPublicEDKey" \
    "$APP_DIR/Contents/Info.plist")"
KEYCHAIN_PUBLIC_KEY="$("$SPARKLE_BIN/generate_keys" \
    --account "$SPARKLE_ACCOUNT" \
    -p)"

if [[ "$EMBEDDED_PUBLIC_KEY" != "$KEYCHAIN_PUBLIC_KEY" ]]; then
    print -u2 "The Sparkle key in Info.plist does not match account:"
    print -u2 "$SPARKLE_ACCOUNT"
    exit 1
fi

STAGING_DIR="$(mktemp -d "$DIST_DIR/.cue-update.XXXXXX")"
ARCHIVE_NAME="Cue-$VERSION-macos.zip"
STAGED_ARCHIVE="$STAGING_DIR/$ARCHIVE_NAME"
FINAL_ARCHIVE="$DIST_DIR/$ARCHIVE_NAME"
DOWNLOAD_PREFIX="https://github.com/exemchs/cue/releases/download/v$VERSION/"

ditto -c -k --sequesterRsrc --keepParent \
    "$APP_DIR" \
    "$STAGED_ARCHIVE"

"$SPARKLE_BIN/generate_appcast" \
    --account "$SPARKLE_ACCOUNT" \
    --download-url-prefix "$DOWNLOAD_PREFIX" \
    --link "https://github.com/exemchs/cue" \
    --maximum-versions 1 \
    --maximum-deltas 0 \
    -o "$STAGING_DIR/appcast.xml" \
    "$STAGING_DIR"

UPDATE_SIGNATURE="$(sed -n \
    's/.*sparkle:edSignature="\([^"]*\)".*/\1/p' \
    "$STAGING_DIR/appcast.xml")"
if [[ -z "$UPDATE_SIGNATURE" ]]; then
    print -u2 "The generated appcast does not contain an update signature."
    exit 1
fi
"$SPARKLE_BIN/sign_update" \
    --account "$SPARKLE_ACCOUNT" \
    --verify \
    "$STAGED_ARCHIVE" \
    "$UPDATE_SIGNATURE"

cp "$STAGING_DIR/appcast.xml" "$PROJECT_DIR/appcast.xml"
mv -f "$STAGED_ARCHIVE" "$FINAL_ARCHIVE"

codesign --verify --deep --strict "$APP_DIR"
unzip -tq "$FINAL_ARCHIVE" >/dev/null

echo "Cue $VERSION ($BUILD_NUMBER)"
echo "$FINAL_ARCHIVE"
echo "$PROJECT_DIR/appcast.xml"
