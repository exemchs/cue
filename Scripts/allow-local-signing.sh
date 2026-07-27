#!/bin/zsh
set -euo pipefail

SIGNING_NAME="Cue Local Signing"
PRIVATE_KEY_LABEL="Cue Local Signing Private Key"
LOGIN_KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"
TEMP_DIR=""

if [[ ! -t 0 ]]; then
    print -u2 "Run this script once in Terminal so the keychain password can be entered securely."
    exit 1
fi

if ! security find-identity -v -p codesigning "$LOGIN_KEYCHAIN" \
    | grep -Fq "\"$SIGNING_NAME\""; then
    print -u2 "Missing code-signing identity: $SIGNING_NAME"
    print -u2 "Run ./Scripts/setup-signing-identity.sh first."
    exit 1
fi

if ! security find-key \
    -l "$PRIVATE_KEY_LABEL" \
    -t private \
    "$LOGIN_KEYCHAIN" >/dev/null 2>&1; then
    PRIVATE_KEY_LABEL="Imported Private Key"
fi

cleanup() {
    local exit_code=$?
    unset KEYCHAIN_PASSWORD
    if [[ -n "$TEMP_DIR" && -d "$TEMP_DIR" ]]; then
        find "$TEMP_DIR" -depth -delete
    fi
    return $exit_code
}
trap cleanup EXIT

read -s "KEYCHAIN_PASSWORD?Mac 로그인 키체인 암호 (화면에 표시되지 않음): "
print

if [[ -z "$KEYCHAIN_PASSWORD" ]]; then
    print -u2 "No password entered."
    exit 1
fi

security set-key-partition-list \
    -l "$PRIVATE_KEY_LABEL" \
    -t private \
    -s \
    -S "apple-tool:,apple:,codesign:" \
    -k "$KEYCHAIN_PASSWORD" \
    "$LOGIN_KEYCHAIN"

unset KEYCHAIN_PASSWORD

TEMP_DIR="$(mktemp -d -t cue-signing-check)"
cp /usr/bin/true "$TEMP_DIR/CueSigningCheck"
codesign \
    --force \
    --keychain "$LOGIN_KEYCHAIN" \
    --sign "$SIGNING_NAME" \
    --timestamp=none \
    "$TEMP_DIR/CueSigningCheck"
codesign --verify --strict "$TEMP_DIR/CueSigningCheck"

echo "Cue Local Signing is ready. Future local builds should not ask again."
