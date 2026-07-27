#!/bin/zsh
set -euo pipefail

SIGNING_NAME="Cue Local Signing"
ROOT_NAME="Cue Local Root CA"
LOGIN_KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"
TEMP_DIR="$(mktemp -d -t cue-signing)"

cleanup() {
    for item in root.key root.crt leaf.key leaf.csr leaf.crt identity.p12; do
        if [[ -e "$TEMP_DIR/$item" ]]; then
            rm "$TEMP_DIR/$item"
        fi
    done
    rmdir "$TEMP_DIR"
}
trap cleanup EXIT

if security find-certificate -c "$SIGNING_NAME" "$LOGIN_KEYCHAIN" \
    >/dev/null 2>&1; then
    echo "$SIGNING_NAME already exists in the login keychain."
    security find-identity -v -p codesigning "$LOGIN_KEYCHAIN"
    echo "Run ./Scripts/allow-local-signing.sh once if codesign still asks for approval."
    exit 0
fi

openssl req -x509 -newkey rsa:3072 -sha256 -nodes \
    -keyout "$TEMP_DIR/root.key" \
    -out "$TEMP_DIR/root.crt" \
    -days 3650 \
    -subj "/CN=$ROOT_NAME/O=Cue Local Development" \
    -addext "basicConstraints=critical,CA:TRUE,pathlen:0" \
    -addext "keyUsage=critical,keyCertSign,cRLSign" \
    -addext "subjectKeyIdentifier=hash"

openssl req -new -newkey rsa:3072 -sha256 -nodes \
    -keyout "$TEMP_DIR/leaf.key" \
    -out "$TEMP_DIR/leaf.csr" \
    -subj "/CN=$SIGNING_NAME/O=Cue Local Development"

CERT_SERIAL="$(openssl rand -hex 16)"
openssl x509 -req \
    -in "$TEMP_DIR/leaf.csr" \
    -CA "$TEMP_DIR/root.crt" \
    -CAkey "$TEMP_DIR/root.key" \
    -set_serial "0x$CERT_SERIAL" \
    -out "$TEMP_DIR/leaf.crt" \
    -days 1825 \
    -sha256 \
    -extfile <(printf '%s\n' \
        '[code_sign]' \
        'basicConstraints=critical,CA:FALSE' \
        'keyUsage=critical,digitalSignature' \
        'extendedKeyUsage=critical,codeSigning' \
        'subjectKeyIdentifier=hash' \
        'authorityKeyIdentifier=keyid,issuer') \
    -extensions code_sign

P12_PASSWORD="$(openssl rand -hex 32)"
openssl pkcs12 -export \
    -name "$SIGNING_NAME" \
    -inkey "$TEMP_DIR/leaf.key" \
    -in "$TEMP_DIR/leaf.crt" \
    -certfile "$TEMP_DIR/root.crt" \
    -out "$TEMP_DIR/identity.p12" \
    -passout "pass:$P12_PASSWORD"

security import "$TEMP_DIR/identity.p12" \
    -k "$LOGIN_KEYCHAIN" \
    -f pkcs12 \
    -P "$P12_PASSWORD" \
    -x \
    -T /usr/bin/codesign \
    -T /usr/bin/security

security add-trusted-cert \
    -r trustRoot \
    -p codeSign \
    -k "$LOGIN_KEYCHAIN" \
    "$TEMP_DIR/root.crt"

security find-identity -v -p codesigning "$LOGIN_KEYCHAIN"
echo "Run ./Scripts/allow-local-signing.sh once to prevent per-build approval prompts."
