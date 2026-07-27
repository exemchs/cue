#!/bin/zsh
set -euo pipefail

PROJECT_DIR="${0:A:h:h}"
DIST_DIR="$PROJECT_DIR/dist"
APP_DIR="$DIST_DIR/Cue.app"
SIGNING_IDENTITY="${CUE_CODESIGN_IDENTITY:-}"
BUNDLE_IDENTIFIER="${CUE_BUNDLE_IDENTIFIER:-}"
NOTARY_PROFILE="${CUE_NOTARY_PROFILE:-}"
STAGING_DIR=""

if [[ -z "$SIGNING_IDENTITY" || "$SIGNING_IDENTITY" != Developer\ ID\ Application:* ]]; then
    print -u2 "Set CUE_CODESIGN_IDENTITY to a Developer ID Application identity."
    exit 1
fi
if [[ -z "$BUNDLE_IDENTIFIER" || "$BUNDLE_IDENTIFIER" == local.* ]]; then
    print -u2 "Set CUE_BUNDLE_IDENTIFIER to the team's stable reverse-DNS identifier."
    exit 1
fi
if [[ -z "$NOTARY_PROFILE" ]]; then
    print -u2 "Set CUE_NOTARY_PROFILE to an xcrun notarytool keychain profile."
    exit 1
fi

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

STAGING_DIR="$(mktemp -d "$DIST_DIR/.cue-notary.XXXXXX")"

CUE_CODESIGN_IDENTITY="$SIGNING_IDENTITY" \
CUE_BUNDLE_IDENTIFIER="$BUNDLE_IDENTIFIER" \
    "$PROJECT_DIR/Scripts/build-app.sh"

VERSION="$(/usr/libexec/PlistBuddy \
    -c "Print :CFBundleShortVersionString" \
    "$APP_DIR/Contents/Info.plist")"
SUBMISSION_ARCHIVE="$STAGING_DIR/Cue-notarization.zip"
FINAL_ARCHIVE="$STAGING_DIR/Cue-$VERSION-macos.zip"

ditto -c -k --sequesterRsrc --keepParent \
    "$APP_DIR" \
    "$SUBMISSION_ARCHIVE"
xcrun notarytool submit \
    "$SUBMISSION_ARCHIVE" \
    --keychain-profile "$NOTARY_PROFILE" \
    --wait
xcrun stapler staple "$APP_DIR"
xcrun stapler validate "$APP_DIR"
codesign --verify --deep --strict "$APP_DIR"
spctl --assess --type execute --verbose=2 "$APP_DIR"

ditto -c -k --sequesterRsrc --keepParent \
    "$APP_DIR" \
    "$FINAL_ARCHIVE"
mv -f "$FINAL_ARCHIVE" "$DIST_DIR/Cue-$VERSION-macos.zip"

echo "$DIST_DIR/Cue-$VERSION-macos.zip"
