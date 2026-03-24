#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage:
  ceremony-openpgp-identity.sh \
    --identity-name NAME \
    --identity-kind human|agent \
    --real-name "Real Name" \
    --email "name@example.com" \
    --uses-yubikey yes|no \
    --output-dir DIR \
    --bundle-pass-file FILE \
    --backup-pass-file FILE \
    [--trust-anchors FILE] \
    [--usb-mount DIR]

Notes:
  - Must be run inside the ephemeral GNUPGHOME shell.
  - Calls:
      bootstrap-openpgp-identity.sh
      package-openpgp-identity.sh
      emit-openpgp-inventory-note.sh   (if present)
      copy-openpgp-bundle-to-usb.sh    (if present and --usb-mount provided)
EOF
}

IDENTITY_NAME=""
IDENTITY_KIND=""
REAL_NAME=""
EMAIL=""
USES_YUBIKEY=""
OUTPUT_DIR=""
BUNDLE_PASS_FILE=""
BACKUP_PASS_FILE=""
TRUST_ANCHORS=""
USB_MOUNT=""

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --identity-name) IDENTITY_NAME="$2"; shift 2 ;;
    --identity-kind) IDENTITY_KIND="$2"; shift 2 ;;
    --real-name) REAL_NAME="$2"; shift 2 ;;
    --email) EMAIL="$2"; shift 2 ;;
    --uses-yubikey) USES_YUBIKEY="$2"; shift 2 ;;
    --output-dir) OUTPUT_DIR="$2"; shift 2 ;;
    --bundle-pass-file) BUNDLE_PASS_FILE="$2"; shift 2 ;;
    --backup-pass-file) BACKUP_PASS_FILE="$2"; shift 2 ;;
    --trust-anchors) TRUST_ANCHORS="$2"; shift 2 ;;
    --usb-mount) USB_MOUNT="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "[!] Unknown argument: $1" >&2; usage; exit 1 ;;
  esac
done

[[ -n "${GNUPGHOME:-}" ]] || { echo "[!] GNUPGHOME must already be set"; exit 1; }
[[ -d "$GNUPGHOME" ]] || { echo "[!] GNUPGHOME directory not found"; exit 1; }

[[ -n "$IDENTITY_NAME" ]] || { echo "[!] --identity-name required"; exit 1; }
[[ "$IDENTITY_KIND" == "human" || "$IDENTITY_KIND" == "agent" ]] || { echo "[!] --identity-kind must be human|agent"; exit 1; }
[[ -n "$REAL_NAME" ]] || { echo "[!] --real-name required"; exit 1; }
[[ -n "$EMAIL" ]] || { echo "[!] --email required"; exit 1; }
[[ "$USES_YUBIKEY" == "yes" || "$USES_YUBIKEY" == "no" ]] || { echo "[!] --uses-yubikey must be yes|no"; exit 1; }
[[ -n "$OUTPUT_DIR" ]] || { echo "[!] --output-dir required"; exit 1; }
[[ -f "$BUNDLE_PASS_FILE" ]] || { echo "[!] --bundle-pass-file missing"; exit 1; }
[[ -f "$BACKUP_PASS_FILE" ]] || { echo "[!] --backup-pass-file missing"; exit 1; }

mkdir -p "$OUTPUT_DIR"
WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT

echo "[*] Starting OpenPGP ceremony for: $IDENTITY_NAME"
echo "    kind:         $IDENTITY_KIND"
echo "    email:        $EMAIL"
echo "    uses yubikey: $USES_YUBIKEY"
echo "    output dir:   $OUTPUT_DIR"
echo

"$SCRIPT_DIR/bootstrap-openpgp-identity.sh" \
  --identity-name "$IDENTITY_NAME" \
  --identity-kind "$IDENTITY_KIND" \
  --real-name "$REAL_NAME" \
  --email "$EMAIL" \
  --uses-yubikey "$USES_YUBIKEY" \
  --staging-dir "$WORK_DIR" \
  --bundle-pass-file "$BUNDLE_PASS_FILE"

if [[ "$USES_YUBIKEY" == "yes" ]]; then
  echo
  read -r -p "[?] Have you completed manual YubiKey transfer and verification? [y/N] " RESP
  if [[ "${RESP,,}" != "y" ]]; then
    echo "[!] Aborting before packaging."
    exit 1
  fi
fi

PACKAGE_ARGS=(
  --identity-name "$IDENTITY_NAME"
  --staging-dir "$WORK_DIR"
  --output-dir "$OUTPUT_DIR"
  --backup-pass-file "$BACKUP_PASS_FILE"
)

if [[ -n "$TRUST_ANCHORS" ]]; then
  PACKAGE_ARGS+=( --trust-anchors "$TRUST_ANCHORS" )
fi

"$SCRIPT_DIR/package-openpgp-identity.sh" "${PACKAGE_ARGS[@]}"

IDENTITY_DIR="$OUTPUT_DIR/identity-$IDENTITY_NAME"
FULL_BACKUP_PATH="$IDENTITY_DIR/full/${IDENTITY_NAME}-full-backup.tgz.gpg"
BUNDLE_DIR="$IDENTITY_DIR/bundle"
INVENTORY_NOTE="$IDENTITY_DIR/inventory/proton-note.txt"

if [[ ! -f "$FULL_BACKUP_PATH" ]]; then
  echo "[!] Missing full backup artifact: $FULL_BACKUP_PATH"
  exit 1
fi
if [[ ! -f "$BUNDLE_DIR/openpgp-public.asc" ]]; then
  echo "[!] Missing operational bundle public cert"
  exit 1
fi
if [[ ! -f "$BUNDLE_DIR/secret-subkeys.asc.gpg" ]]; then
  echo "[!] Missing operational secret-subkeys bundle"
  exit 1
fi
if [[ ! -f "$BUNDLE_DIR/bundle.sha256" || ! -f "$BUNDLE_DIR/bundle.sha256.asc" ]]; then
  echo "[!] Missing bundle integrity artifacts"
  exit 1
fi
if [[ ! -f "$INVENTORY_NOTE" ]]; then
  echo "[!] Missing Proton inventory note"
  exit 1
fi

if [[ -x "$SCRIPT_DIR/emit-openpgp-inventory-note.sh" ]]; then
  echo
  echo "[*] Inventory note:"
  "$SCRIPT_DIR/emit-openpgp-inventory-note.sh" "$INVENTORY_NOTE" || true
else
  echo
  echo "[*] Inventory note path: $INVENTORY_NOTE"
fi

if [[ -n "$USB_MOUNT" ]]; then
  if [[ -x "$SCRIPT_DIR/copy-openpgp-bundle-to-usb.sh" ]]; then
    echo
    echo "[*] Copying full backup to USB..."
    "$SCRIPT_DIR/copy-openpgp-bundle-to-usb.sh" "$FULL_BACKUP_PATH" "$USB_MOUNT"
  else
    echo "[!] --usb-mount provided, but copy-openpgp-bundle-to-usb.sh is not executable."
    exit 1
  fi
fi

echo
echo "[*] Ceremony complete."
echo "    identity dir: $IDENTITY_DIR"
echo "    full backup:  $FULL_BACKUP_PATH"
echo "    bundle dir:   $BUNDLE_DIR"
echo "    inventory:    $INVENTORY_NOTE"
