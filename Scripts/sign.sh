#!/bin/sh
# Signs the built app: Scripts/sign.sh <app>            uses the local certificate if there is one, else ad hoc
#                      Scripts/sign.sh --create         creates the local certificate (once, your choice)
#
# macOS remembers permissions per signature. An ad hoc signature changes with every build, so the
# Accessibility permission is lost each time. A fixed certificate, even a self-signed one, keeps it.
# It lives in a keychain file of its own, the login keychain and the trust settings stay untouched.
# For a release use a Developer ID: make build-universal CODESIGN_IDENTITY="Developer ID Application: ..."
set -eu

DIR="${CONDUCT_SIGNING_DIR:-$HOME/Library/Application Support/Conduct/signing}"
KEYCHAIN="$DIR/conduct.keychain-db"
NAME="Conduct Local Signing"
ENTITLEMENTS="$(dirname "$0")/../Sources/Conduct.entitlements"

create() {
    [ ! -f "$KEYCHAIN" ] || { echo "exists already: $KEYCHAIN"; return 0; }
    mkdir -p "$DIR" && chmod 700 "$DIR"
    (umask 077; /usr/bin/openssl rand -hex 24 > "$DIR/password")
    pass="$(cat "$DIR/password")"
    tmp="$(mktemp -d)"
    # A half finished keychain would be taken for a good one next time
    trap 'rm -rf "$tmp"; [ -n "${created:-}" ] || rm -rf "$DIR"' EXIT
    printf '%s\n' '[req]' 'distinguished_name=dn' 'x509_extensions=ext' 'prompt=no' '[dn]' "CN=$NAME" '[ext]' \
        'basicConstraints=critical,CA:false' 'keyUsage=critical,digitalSignature' \
        'extendedKeyUsage=critical,codeSigning' > "$tmp/cnf"
    /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 7300 -config "$tmp/cnf" -keyout "$tmp/key" -out "$tmp/crt" 2>/dev/null
    /usr/bin/openssl pkcs12 -export -inkey "$tmp/key" -in "$tmp/crt" -name "$NAME" -out "$tmp/id.p12" -passout "pass:$pass"
    security create-keychain -p "$pass" "$KEYCHAIN"
    security set-keychain-settings "$KEYCHAIN"
    security unlock-keychain -p "$pass" "$KEYCHAIN"
    security import "$tmp/id.p12" -f pkcs12 -k "$KEYCHAIN" -P "$pass" -T /usr/bin/codesign > /dev/null
    security set-key-partition-list -S apple-tool:,apple: -s -k "$pass" "$KEYCHAIN" > /dev/null 2>&1
    created=1
    echo "created: $KEYCHAIN"
}

if [ "${1:-}" = "--create" ]; then create; exit 0; fi
app="$1"
if [ -n "${CODESIGN_IDENTITY:-}" ]; then
    set -- --sign "$CODESIGN_IDENTITY"
elif [ -f "$KEYCHAIN" ]; then
    security unlock-keychain -p "$(cat "$DIR/password")" "$KEYCHAIN"
    set -- --keychain "$KEYCHAIN" --sign "$(security find-certificate -c "$NAME" -Z "$KEYCHAIN" | awk '/SHA-1/ { print $3; exit }')"
else
    echo "signing ad hoc (permissions are lost with the next build, see Scripts/sign.sh)"
    set -- --sign -
fi
# Never --deep: it would break Sparkle's helpers
codesign --force "$@" --entitlements "$ENTITLEMENTS" "$app"
