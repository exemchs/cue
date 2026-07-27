#!/bin/zsh
set -euo pipefail

PROJECT_DIR="${0:A:h:h}"
BUILD_DIR="$PROJECT_DIR/.build"
DIST_DIR="$PROJECT_DIR/dist"
APP_DIR="$PROJECT_DIR/dist/Cue.app"
SIGNING_IDENTITY="${CUE_CODESIGN_IDENTITY:-Cue Local Signing}"
BUNDLE_IDENTIFIER="${CUE_BUNDLE_IDENTIFIER:-local.chs.cue}"
LOGIN_KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"
LOCK_DIR="$BUILD_DIR/cue-package.lock"
STAGING_DIR=""
PREVIOUS_APP=""

mkdir -p "$BUILD_DIR" "$DIST_DIR"

if ! mkdir "$LOCK_DIR" 2>/dev/null; then
    print -u2 "Another Cue packaging/signing job is already running."
    print -u2 "Wait for it to finish instead of approving multiple prompts."
    exit 1
fi

cleanup() {
    local exit_code=$?

    if [[ -n "$PREVIOUS_APP" && -e "$PREVIOUS_APP" && ! -e "$APP_DIR" ]]; then
        mv "$PREVIOUS_APP" "$APP_DIR" 2>/dev/null || true
    fi
    if [[ -n "$STAGING_DIR" && -d "$STAGING_DIR" ]]; then
        find "$STAGING_DIR" -depth -delete
    fi
    rmdir "$LOCK_DIR" 2>/dev/null || true
    return $exit_code
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

if ! security find-identity -v -p codesigning \
    | grep -Fq "\"$SIGNING_IDENTITY\""; then
    print -u2 "Missing code-signing identity: $SIGNING_IDENTITY"
    print -u2 "Cue requires a stable identity so macOS permissions persist."
    exit 1
fi

cd "$PROJECT_DIR"
swift build -c release

STAGING_DIR="$(mktemp -d "$DIST_DIR/.cue-package.XXXXXX")"
STAGED_APP="$STAGING_DIR/Cue.app"
mkdir -p \
    "$STAGED_APP/Contents/MacOS" \
    "$STAGED_APP/Contents/Resources" \
    "$STAGED_APP/Contents/Frameworks"
cp "$BUILD_DIR/release/Cue" "$STAGED_APP/Contents/MacOS/Cue"

ditto "$BUILD_DIR/release/Sparkle.framework" \
    "$STAGED_APP/Contents/Frameworks/Sparkle.framework"

cp "$PROJECT_DIR/Sources/Cue/Resources/"*.mjs \
    "$STAGED_APP/Contents/Resources/"

ditto "$PROJECT_DIR/Sources/Cue/Resources/Fonts" \
    "$STAGED_APP/Contents/Resources/Fonts"
ditto "$PROJECT_DIR/Sources/Cue/Resources/Licenses" \
    "$STAGED_APP/Contents/Resources/Licenses"
cp "$BUILD_DIR/checkouts/Sparkle/LICENSE" \
    "$STAGED_APP/Contents/Resources/Licenses/Sparkle-LICENSE"

cp "$PROJECT_DIR/Info.plist" "$STAGED_APP/Contents/Info.plist"
plutil -replace CFBundleIdentifier \
    -string "$BUNDLE_IDENTIFIER" \
    "$STAGED_APP/Contents/Info.plist"

codesign_arguments=(
    --force \
    --deep \
    --keychain "$LOGIN_KEYCHAIN" \
    --sign "$SIGNING_IDENTITY"
)
if [[ "$SIGNING_IDENTITY" == Developer\ ID\ Application:* ]]; then
    codesign_arguments+=(--options runtime --timestamp)
else
    codesign_arguments+=(--timestamp=none)
fi

codesign "${codesign_arguments[@]}" "$STAGED_APP"
codesign --verify --deep --strict "$STAGED_APP"

if [[ -e "$APP_DIR" ]]; then
    PREVIOUS_APP="$STAGING_DIR/Cue.previous.app"
    mv "$APP_DIR" "$PREVIOUS_APP"
fi

if ! mv "$STAGED_APP" "$APP_DIR"; then
    print -u2 "Could not install the newly signed Cue.app."
    exit 1
fi

codesign --verify --deep --strict "$APP_DIR"

echo "$APP_DIR"
