#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage:
  package-openpgp-identity.sh \
    --identity-name NAME \
    --staging-dir DIR \
    --output-dir DIR \
    --backup-pass-file FILE \
    [--trust-anchors FILE]

Notes:
  - Expects raw artifacts under: STAGING_DIR/raw
  - Expects GNUPGHOME to still contain the newly generated identity so bundle hashes can be signed.
EOF
}

IDENTITY_NAME=""
STAGING_DIR=""
OUTPUT_DIR=""
BACKUP_PASS_FILE=""
TRUST_ANCHORS=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --identity-name) IDENTITY_NAME="$2"; shift 2 ;;
    --staging-dir) STAGING_DIR="$2"; shift 2 ;;
    --output-dir) OUTPUT_DIR="$2"; shift 2 ;;
    --backup-pass-file) BACKUP_PASS_FILE="$2"; shift 2 ;;
    --trust-anchors) TRUST_ANCHORS="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "[!] Unknown argument: $1" >&2; usage; exit 1 ;;
  esac
done

[[ -n "$IDENTITY_NAME" ]] || { echo "[!] --identity-name required"; exit 1; }
[[ -d "$STAGING_DIR/raw" ]] || { echo "[!] raw staging dir not found: $STAGING_DIR/raw"; exit 1; }
[[ -n "$OUTPUT_DIR" ]] || { echo "[!] --output-dir required"; exit 1; }
[[ -f "$BACKUP_PASS_FILE" ]] || { echo "[!] --backup-pass-file not found"; exit 1; }

RAW_DIR="$STAGING_DIR/raw"
IDENTITY_DIR="$OUTPUT_DIR/identity-$IDENTITY_NAME"
FULL_DIR="$IDENTITY_DIR/full"
BUNDLE_DIR="$IDENTITY_DIR/bundle"
INVENTORY_DIR="$IDENTITY_DIR/inventory"

mkdir -p "$FULL_DIR" "$BUNDLE_DIR" "$INVENTORY_DIR"

PRIMARY_FPR="$(awk -F'"' '/primary_fpr:/ {print $2; exit}' "$RAW_DIR/identity.yaml")"
[[ -n "$PRIMARY_FPR" ]] || { echo "[!] Could not extract primary fingerprint from identity.yaml"; exit 1; }

echo "[*] Building operational bundle..."
cp "$RAW_DIR/openpgp-public.asc" "$BUNDLE_DIR/"
cp "$RAW_DIR/secret-subkeys.asc.gpg" "$BUNDLE_DIR/"
cp "$RAW_DIR/fingerprint.txt" "$BUNDLE_DIR/"
cp "$RAW_DIR/key-ids.txt" "$BUNDLE_DIR/"
cp "$RAW_DIR/identity.yaml" "$BUNDLE_DIR/"
cp "$RAW_DIR/git-config-snippet.txt" "$BUNDLE_DIR/"
cp "$RAW_DIR/bootstrap-notes.txt" "$BUNDLE_DIR/"

if [[ -n "$TRUST_ANCHORS" ]]; then
  cp "$TRUST_ANCHORS" "$BUNDLE_DIR/trust-anchors.asc"
fi

(
  cd "$BUNDLE_DIR"
  sha256sum ./* > bundle.sha256
)

gpg --armor --detach-sign \
  --output "$BUNDLE_DIR/bundle.sha256.asc" \
  "$BUNDLE_DIR/bundle.sha256"

echo "[*] Building full backup archive..."
FULL_STAGING="$(mktemp -d)"
trap 'rm -rf "$FULL_STAGING"' EXIT

cp "$RAW_DIR/openpgp-public.asc" "$FULL_STAGING/"
cp "$RAW_DIR/secret-full.asc" "$FULL_STAGING/"
cp "$RAW_DIR/secret-subkeys.asc" "$FULL_STAGING/"
cp "$RAW_DIR/revocation-cert.asc" "$FULL_STAGING/"
cp "$RAW_DIR/fingerprint.txt" "$FULL_STAGING/"
cp "$RAW_DIR/key-ids.txt" "$FULL_STAGING/"
cp "$RAW_DIR/identity.yaml" "$FULL_STAGING/"
cp "$RAW_DIR/bootstrap-notes.txt" "$FULL_STAGING/"

tar -C "$FULL_STAGING" -czf "$FULL_DIR/${IDENTITY_NAME}-full-backup.tgz" .

gpg --batch --yes --pinentry-mode loopback \
  --passphrase-file "$BACKUP_PASS_FILE" \
  --symmetric --cipher-algo AES256 \
  --output "$FULL_DIR/${IDENTITY_NAME}-full-backup.tgz.gpg" \
  "$FULL_DIR/${IDENTITY_NAME}-full-backup.tgz"

rm -f "$FULL_DIR/${IDENTITY_NAME}-full-backup.tgz"

sha256sum "$FULL_DIR/${IDENTITY_NAME}-full-backup.tgz.gpg" > "$FULL_DIR/${IDENTITY_NAME}-full-backup.sha256"

gpg --armor --detach-sign \
  --output "$FULL_DIR/${IDENTITY_NAME}-full-backup.sha256.asc" \
  "$FULL_DIR/${IDENTITY_NAME}-full-backup.sha256"

echo "[*] Building Proton inventory artifacts..."
cp "$RAW_DIR/openpgp-public.asc" "$INVENTORY_DIR/proton-public.asc"
cp "$RAW_DIR/fingerprint.txt" "$INVENTORY_DIR/proton-fingerprint.txt"
cp "$RAW_DIR/key-ids.txt" "$INVENTORY_DIR/proton-key-ids.txt"

SIGNING_SUBKEY_ID="$(awk -F': ' '/Signing subkey ID:/ {print $2; exit}' "$RAW_DIR/bootstrap-notes.txt")"
ENCRYPTION_SUBKEY_ID="$(awk -F': ' '/Encryption subkey ID:/ {print $2; exit}' "$RAW_DIR/bootstrap-notes.txt")"
USES_YUBIKEY="$(awk -F': ' '/Uses YubiKey:/ {print $2; exit}' "$RAW_DIR/bootstrap-notes.txt")"
CREATED="$(awk -F': ' '/Created:/ {print $2; exit}' "$RAW_DIR/bootstrap-notes.txt")"
KIND="$(awk -F': ' '/Kind:/ {print $2; exit}' "$RAW_DIR/bootstrap-notes.txt")"

cat > "$INVENTORY_DIR/proton-note.txt" <<EOF
Identity: $IDENTITY_NAME
Kind: $KIND
Created: $CREATED
Uses YubiKey: $USES_YUBIKEY

Primary fingerprint:
$PRIMARY_FPR

Signing subkey ID:
$SIGNING_SUBKEY_ID

Encryption subkey ID:
$ENCRYPTION_SUBKEY_ID

Keep / store:
- Public cert: openpgp-public.asc
- Operational secret bundle: secret-subkeys.asc.gpg
- Identity metadata: identity.yaml

Offline only:
- Full backup: ${IDENTITY_NAME}-full-backup.tgz.gpg
- Revocation cert: included only in full backup archive

Purpose:
- Git signing via signing subkey
- git-crypt decrypt via encryption subkey
EOF

echo "[*] Packaging complete."
echo "    Identity dir: $IDENTITY_DIR"
