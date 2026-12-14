#!/bin/bash
# ---------------------------------------------------------------
#  File Scout - one-time signing certificate (free, stays on this Mac)
#
#  macOS remembers privacy permissions (folder access, Full Disk Access) by an
#  app's signature. A fresh ad-hoc signature on every build looks like a new app,
#  so macOS asks again after each update. This makes one self-signed
#  "File Scout Local Signing" certificate, used only to sign File Scout, so every
#  build carries the same signature and permissions survive updates.
#
#  - Lives in its own keychain: ~/Library/Application Support/File Scout/signing/
#  - That keychain is NOT added to your keychain list, so nothing else sees it
#    and nothing asks you for it.
#  - macOS asks for your password once, to trust the certificate for signing.
#  - No Apple account, no paid Developer ID, nothing is uploaded.
#  To undo: delete the signing folder above, then remove "File Scout Local Signing"
#  in Keychain Access > login > Certificates if it is listed there.
# ---------------------------------------------------------------
SIGN_DIR="$HOME/Library/Application Support/File Scout/signing"
KC="$SIGN_DIR/filescout-signing.keychain-db"
PASS_FILE="$SIGN_DIR/keychain-password"
NAME="File Scout Local Signing"
OPENSSL=/usr/bin/openssl   # Apple's LibreSSL: its .p12 files import cleanly

trust() {   # $1 = certificate file. macOS asks for your LOGIN password here.
  security unlock-keychain -p "$(cat "$PASS_FILE")" "$KC"
  echo "macOS will ask for your login password once, to trust this certificate for code signing."
  if security add-trusted-cert -r trustRoot -p codeSign "$1"; then
    echo "Trusted for code signing."
  else
    echo "(Not marked as trusted. File Scout can usually still sign with it; setup will say if not.)"
  fi
  security lock-keychain "$KC"
}

if [ -f "$KC" ] && [ -f "$PASS_FILE" ]; then
  echo "The File Scout signing certificate already exists."
  if [ "$1" = "--trust" ]; then
    T="$(mktemp -d)"
    security unlock-keychain -p "$(cat "$PASS_FILE")" "$KC"
    security find-certificate -c "$NAME" -p "$KC" > "$T/cert.pem" && trust "$T/cert.pem"
    rm -rf "$T"
  fi
  exit 0
fi

set -e
mkdir -p "$SIGN_DIR"; chmod 700 "$SIGN_DIR"
umask 077
PASS="$($OPENSSL rand -hex 24)"
printf '%s' "$PASS" > "$PASS_FILE"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/cert.cfg" <<CFG
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
CFG
$OPENSSL req -x509 -newkey rsa:2048 -nodes -days 3650 -sha256 \
  -keyout "$TMP/key.pem" -out "$TMP/cert.pem" -config "$TMP/cert.cfg" 2>/dev/null
$OPENSSL pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -name "$NAME" \
  -out "$TMP/id.p12" -passout pass:"$PASS"

# Remember the keychain list, because create-keychain adds the new one to it.
SEARCH=()
while IFS= read -r line; do
  line="${line#"${line%%[![:space:]]*}"}"; line="${line#\"}"; line="${line%\"}"
  [ -n "$line" ] && SEARCH+=("$line")
done < <(security list-keychains -d user)

security create-keychain -p "$PASS" "$KC"
security list-keychains -d user -s "${SEARCH[@]}"      # put the list back as it was
security set-keychain-settings "$KC"                    # no auto-lock timer
# Check the saved password really opens it, before anything depends on it.
security lock-keychain "$KC"
if ! security unlock-keychain -p "$(cat "$PASS_FILE")" "$KC"; then
  echo "[!] The new keychain doesn't open with its saved password. Nothing else was changed."
  exit 1
fi
security import "$TMP/id.p12" -k "$KC" -P "$PASS" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$PASS" "$KC" >/dev/null

set +e
# codesign signs with an untrusted self-signed certificate, and the signature stays
# the same each build, which is what macOS permissions follow. Trust is only needed
# if signing fails: run this again with --trust then (asks for your login password).
security lock-keychain "$KC"
echo
echo "Done. Run \"Set up File Scout.command\" to rebuild File Scout with this signature."
echo "Allow folder access once more after that rebuild; later updates keep it."
