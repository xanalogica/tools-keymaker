#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage:
  bootstrap-openpgp-identity.sh  \
    --identity-name NAME         \
    --identity-kind human|agent  \
    --real-name "Real Name"      \
    --email "name@example.com"   \
    --uses-yubikey yes|no        \
    --staging-dir DIR            \
    --bundle-pass-file FILE

Notes:
  - GNUPGHOME must already be set to an ephemeral directory.
  - This script generates raw staging artifacts.
EOF
}

IDENTITY_NAME=""
IDENTITY_KIND=""
REAL_NAME=""
EMAIL=""
USES_YUBIKEY=""
STAGING_DIR=""
BUNDLE_PASS_FILE=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --identity-name) IDENTITY_NAME="$2"; shift 2 ;;
    --identity-kind) IDENTITY_KIND="$2"; shift 2 ;;
    --real-name) REAL_NAME="$2"; shift 2 ;;
    --email) EMAIL="$2"; shift 2 ;;
    --uses-yubikey) USES_YUBIKEY="$2"; shift 2 ;;
    --staging-dir) STAGING_DIR="$2"; shift 2 ;;
    --bundle-pass-file) BUNDLE_PASS_FILE="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "[!] Unknown argument: $1" >&2; usage; exit 1 ;;
  esac
done

[[ -n "${GNUPGHOME:-}" ]] || { echo "[!] GNUPGHOME is not set"; exit 1; }
[[ -d "$GNUPGHOME" ]] || { echo "[!] GNUPGHOME directory does not exist"; exit 1; }

[[ -n "$IDENTITY_NAME" ]] || { echo "[!] --identity-name required"; exit 1; }
[[ "$IDENTITY_KIND" == "human" || "$IDENTITY_KIND" == "agent" ]] || { echo "[!] --identity-kind must be human|agent"; exit 1; }
[[ -n "$REAL_NAME" ]] || { echo "[!] --real-name required"; exit 1; }
[[ -n "$EMAIL" ]] || { echo "[!] --email required"; exit 1; }
[[ "$USES_YUBIKEY" == "yes" || "$USES_YUBIKEY" == "no" ]] || { echo "[!] --uses-yubikey must be yes|no"; exit 1; }
[[ -n "$STAGING_DIR" ]] || { echo "[!] --staging-dir required"; exit 1; }
[[ -f "$BUNDLE_PASS_FILE" ]] || { echo "[!] --bundle-pass-file not found"; exit 1; }

mkdir -p "$STAGING_DIR"
RAW_DIR="$STAGING_DIR/raw"
mkdir -p "$RAW_DIR"

CREATED_UTC="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

echo "[*] Generating primary key..."
cat > "$RAW_DIR/genkey.batch" <<EOF
%echo Generating OpenPGP identity for $IDENTITY_NAME
Key-Type: RSA
Key-Length: 4096
Key-Usage: cert
Subkey-Type: RSA
Subkey-Length: 4096
Subkey-Usage: sign
Name-Real: $REAL_NAME
Name-Email: $EMAIL
Expire-Date: 0
%no-protection
%commit
%echo done
EOF

gpg --batch --generate-key "$RAW_DIR/genkey.batch"

PRIMARY_FPR="$(gpg --with-colons --list-keys "$EMAIL" | awk -F: '/^fpr:/ {print $10; exit}')"
[[ -n "$PRIMARY_FPR" ]] || { echo "[!] Failed to determine primary fingerprint"; exit 1; }

echo "[*] Adding encryption subkey..."
gpg --batch --pinentry-mode loopback --quick-add-key "$PRIMARY_FPR" rsa4096 encr 0

echo "[*] Exporting public material..."
gpg --armor --export "$PRIMARY_FPR" > "$RAW_DIR/openpgp-public.asc"
gpg --fingerprint --fingerprint "$PRIMARY_FPR" > "$RAW_DIR/fingerprint.txt"
gpg --list-keys --keyid-format LONG "$PRIMARY_FPR" > "$RAW_DIR/key-ids.txt"
gpg --with-colons --list-secret-keys "$PRIMARY_FPR" > "$RAW_DIR/secret-keys.colons"

echo "[*] Exporting secret material..."
gpg --armor --export-secret-keys "$PRIMARY_FPR" > "$RAW_DIR/secret-full.asc"
gpg --armor --export-secret-subkeys "$PRIMARY_FPR" > "$RAW_DIR/secret-subkeys.asc"

echo "[*] Generate revocation certificate now:"
echo "    gpg --output \"$RAW_DIR/revocation-cert.asc\" --gen-revoke \"$PRIMARY_FPR\""
echo
read -r -p "[?] Have you generated revocation-cert.asc? [y/N] " RESP
if [[ "${RESP,,}" != "y" ]]; then
  echo "[!] Aborting: revocation cert not confirmed."
  exit 1
fi

[[ -f "$RAW_DIR/revocation-cert.asc" ]] || {
  echo "[!] Missing revocation certificate: $RAW_DIR/revocation-cert.asc"
  exit 1
}

echo "[*] Encrypting runtime secret-subkeys export..."
gpg --batch --yes --pinentry-mode loopback \
  --passphrase-file "$BUNDLE_PASS_FILE" \
  --symmetric --cipher-algo AES256 \
  --output "$RAW_DIR/secret-subkeys.asc.gpg" \
  "$RAW_DIR/secret-subkeys.asc"

SIGNING_SUBKEY_ID="$(awk -F: '/^ssb:/ && $12 ~ /s/ {print $5; exit}' "$RAW_DIR/secret-keys.colons")"
ENCRYPTION_SUBKEY_ID="$(awk -F: '/^ssb:/ && $12 ~ /e/ {print $5; exit}' "$RAW_DIR/secret-keys.colons")"

cat > "$RAW_DIR/identity.yaml" <<EOF
identity: $IDENTITY_NAME
kind: $IDENTITY_KIND
created: $CREATED_UTC
uses_yubikey: $( [[ "$USES_YUBIKEY" == "yes" ]] && echo true || echo false )

openpgp:
  primary_fpr: "$PRIMARY_FPR"
  signing_subkey_id: "$SIGNING_SUBKEY_ID"
  encryption_subkey_id: "$ENCRYPTION_SUBKEY_ID"

git:
  user_name: "$REAL_NAME"
  user_email: "$EMAIL"
  signing_key: "$SIGNING_SUBKEY_ID"

roles:
  - git-signing
  - git-crypt-decrypt
EOF

cat > "$RAW_DIR/git-config-snippet.txt" <<EOF
[user]
    name = $REAL_NAME
    email = $EMAIL
    signingkey = $SIGNING_SUBKEY_ID

[commit]
    gpgsign = true

[gpg]
    program = gpg
EOF

cat > "$RAW_DIR/bootstrap-notes.txt" <<EOF
Identity: $IDENTITY_NAME
Kind: $IDENTITY_KIND
Created: $CREATED_UTC
Primary fingerprint: $PRIMARY_FPR
Signing subkey ID: $SIGNING_SUBKEY_ID
Encryption subkey ID: $ENCRYPTION_SUBKEY_ID
Uses YubiKey: $USES_YUBIKEY
EOF

if [[ "$USES_YUBIKEY" == "yes" ]]; then
  cat > "$RAW_DIR/yubikey-transfer-instructions.txt" <<EOF
Run the following manually:

  gpg --edit-key $PRIMARY_FPR

Inside gpg:
  key 1
  keytocard
  key 2
  keytocard

Then verify:
  gpg --card-status

After successful transfer, continue packaging.
EOF

  echo
  echo "[*] YubiKey identity detected."
  echo "[*] IMPORTANT: secret exports were captured BEFORE keytocard."
  echo "[*] Perform manual keytocard now if desired:"
  echo "    gpg --edit-key $PRIMARY_FPR"
  echo
fi

echo "[*] Bootstrap complete."
echo "    Primary fingerprint:  $PRIMARY_FPR"
echo "    Signing subkey ID:    $SIGNING_SUBKEY_ID"
echo "    Encryption subkey ID: $ENCRYPTION_SUBKEY_ID"
echo "    Raw staging dir:      $RAW_DIR"
