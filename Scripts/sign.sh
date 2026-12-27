#!/bin/sh
# Signs the built app: Scripts/sign.sh <app>                  uses the certificate if there is one, else ad hoc
#                      Scripts/sign.sh --create               creates a certificate (once, your choice)
#                      Scripts/sign.sh --import <p12> <pass>  takes an existing one, for the release build
#
# macOS remembers permissions per signature. An ad hoc signature changes with every build, so the
# Accessibility permission is lost each time. A fixed certificate, even a self-signed one, keeps it.
# It lives in a keychain file of its own, the login keychain and the trust settings stay untouched.
# CONDUCT_SIGNING_DIR chooses another folder, CODESIGN_IDENTITY another identity (a Developer ID).
set -eu

DIR="${CONDUCT_SIGNING_DIR:-$HOME/Library/Application Support/Conduct/signing}"
KEYCHAIN="$DIR/conduct.keychain-db"
NAME="Conduct Local Signing"
ENTITLEMENTS="$(dirname "$0")/../Sources/Conduct.entitlements"

# import_p12 <p12> <its password>
import_p12() {
    [ ! -f "$KEYCHAIN" ] || { echo "exists already: $KEYCHAIN"; return 0; }
    mkdir -p "$DIR" && chmod 700 "$DIR"
    # A half finished keychain would be taken for a good one next time
    trap '[ -n "${ready:-}" ] || rm -f "$KEYCHAIN" "$DIR/password"' EXIT
    (umask 077; /usr/bin/openssl rand -hex 24 > "$DIR/password")
    pass="$(cat "$DIR/password")"
    security create-keychain -p "$pass" "$KEYCHAIN"
    security set-keychain-settings "$KEYCHAIN"
    security unlock-keychain -p "$pass" "$KEYCHAIN"
    security import "$1" -f pkcs12 -k "$KEYCHAIN" -P "$2" -T /usr/bin/codesign > /dev/null
    security set-key-partition-list -S apple-tool:,apple: -s -k "$pass" "$KEYCHAIN" > /dev/null 2>&1
    ready=1
    echo "ready: $KEYCHAIN"
}

create() {
    [ ! -f "$KEYCHAIN" ] || { echo "exists already: $KEYCHAIN"; return 0; }
    mkdir -p "$DIR" && chmod 700 "$DIR"
    tmp="$(mktemp -d)"
    printf '%s\n' '[req]' 'distinguished_name=dn' 'x509_extensions=ext' 'prompt=no' '[dn]' "CN=$NAME" '[ext]' \
        'basicConstraints=critical,CA:false' 'keyUsage=critical,digitalSignature' \
        'extendedKeyUsage=critical,codeSigning' > "$tmp/cnf"
    # The .p12 and its password stay beside the keychain, readable only by you: they are the backup
    umask 077
    /usr/bin/openssl rand -hex 24 > "$DIR/certificate-password"
    /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 7300 -config "$tmp/cnf" -keyout "$tmp/key" -out "$tmp/crt" 2>/dev/null
    /usr/bin/openssl pkcs12 -export -inkey "$tmp/key" -in "$tmp/crt" -name "$NAME" -out "$DIR/certificate.p12" \
        -passout "file:$DIR/certificate-password"
    rm -rf "$tmp"
    import_p12 "$DIR/certificate.p12" "$(cat "$DIR/certificate-password")"
}

case "${1:-}" in
    --create) create; exit 0 ;;
    --import)
        import_p12 "$2" "$3"
        # macOS 26 finds an identity only in the keychains of the search list, macOS 27 also in the one it is given.
        # Only here, on the build machine: xargs reads the quoted paths of the list.
        security list-keychains -d user | xargs security list-keychains -d user -s "$KEYCHAIN"
        exit 0 ;;
esac
app="$1"
if [ -n "${CODESIGN_IDENTITY:-}" ]; then
    set -- --sign "$CODESIGN_IDENTITY"
elif [ -f "$KEYCHAIN" ]; then
    security unlock-keychain -p "$(cat "$DIR/password")" "$KEYCHAIN"
    set -- --keychain "$KEYCHAIN" --sign "$(security find-certificate -a -Z "$KEYCHAIN" | awk '/SHA-1/ { print $3; exit }')"
elif [ -n "${REQUIRE_CERTIFICATE:-}" ]; then
    echo "no certificate, and an ad hoc release would cost every user the permission" >&2
    exit 1
else
    echo "signing ad hoc (permissions are lost with the next build, see Scripts/sign.sh)"
    set -- --sign -
fi
# Never --deep: it would break Sparkle's helpers
codesign --force "$@" --entitlements "$ENTITLEMENTS" "$app" || {
    [ ! -f "$KEYCHAIN" ] || echo "\"no identity found\"? Before macOS 27 the keychain must be in the search list: $KEYCHAIN" >&2
    exit 1
}
