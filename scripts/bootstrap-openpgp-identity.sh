#!/usr/bin/env bash
set -euo pipefail

NAME_REAL="${1:?missing Name-Real}"
NAME_EMAIL="${2:?missing Name-Email}"
SLUG="${3:?missing slug}"
PURPOSE="${4:-Identity purpose not specified}"

UID="${NAME_REAL} <${NAME_EMAIL}>"

PRIMARY_EXPIRE="5y"
SIGN_EXPIRE="1y"
ENC_EXPIRE="2y"

STAMP="$(date +%F)"
OUTDIR="${SLUG}-${STAMP}"
mkdir -p "${OUTDIR}"
chmod 700 "${OUTDIR}"

PRIMARY_FPR_FILE="${OUTDIR}/${SLUG}.primary.fpr"
INVENTORY_FILE="${OUTDIR}/${SLUG}.inventory.txt"
REVOCATION_FILE="${OUTDIR}/${SLUG}.revocation.asc"
PUB_FILE="${OUTDIR}/${SLUG}.public.asc"
SECRET_FULL_FILE="${OUTDIR}/${SLUG}.secret-full.asc"
SECRET_SUBKEYS_FILE="${OUTDIR}/${SLUG}.secret-subkeys.asc"
COLONS_FILE="${OUTDIR}/${SLUG}.secret-keys.colons.txt"
FINGERPRINTS_FILE="${OUTDIR}/${SLUG}.fingerprints.txt"
ARCHIVE_FILE="${OUTDIR}/${SLUG}.backup-bundle.zip"

PRIMARY_FPR="$(
  gpg --batch --yes --status-fd 1 \
    --quick-generate-key "${UID}" ed25519 cert "${PRIMARY_EXPIRE}" \
    2>/dev/null \
  | awk '$1=="[GNUPG:]" && $2=="KEY_CREATED" { print $4; exit }'
)"

if [[ -z "${PRIMARY_FPR}" ]]; then
  echo "ERROR: Failed to capture primary fingerprint." >&2
  exit 1
fi

printf '%s\n' "${PRIMARY_FPR}" > "${PRIMARY_FPR_FILE}"

echo "Creating revocation certificate for ${PRIMARY_FPR} ..."
echo "Use standard policy: reason=0, comment blank."
gpg --output "${REVOCATION_FILE}" --gen-revoke "${PRIMARY_FPR}"

gpg --batch --yes --quick-add-key "${PRIMARY_FPR}" ed25519 sign "${SIGN_EXPIRE}"
gpg --batch --yes --quick-add-key "${PRIMARY_FPR}" cv25519 encrypt "${ENC_EXPIRE}"

gpg --armor --export "${PRIMARY_FPR}" > "${PUB_FILE}"
gpg --armor --export-secret-keys "${PRIMARY_FPR}" > "${SECRET_FULL_FILE}"
gpg --armor --export-secret-subkeys "${PRIMARY_FPR}" > "${SECRET_SUBKEYS_FILE}"

gpg --with-colons --list-secret-keys "${PRIMARY_FPR}" > "${COLONS_FILE}"

./emit-openpgp-inventory-note.sh "${PRIMARY_FPR}" "${PURPOSE}" > "${INVENTORY_FILE}"

{
  echo "Primary Fingerprint:"
  cat "${PRIMARY_FPR_FILE}"
  echo ""
  cat "${INVENTORY_FILE}"
} > "${FINGERPRINTS_FILE}"

zip -j "${ARCHIVE_FILE}" \
  "${SECRET_FULL_FILE}" \
  "${REVOCATION_FILE}" \
  "${FINGERPRINTS_FILE}" >/dev/null

cat <<EOF

Created identity successfully.

UID:            ${UID}
Primary FPR:    ${PRIMARY_FPR}
Working dir:    ${OUTDIR}

Files created:
  ${PRIMARY_FPR_FILE}
  ${INVENTORY_FILE}
  ${PUB_FILE}
  ${SECRET_FULL_FILE}
  ${SECRET_SUBKEYS_FILE}
  ${COLONS_FILE}
  ${REVOCATION_FILE}
  ${FINGERPRINTS_FILE}
  ${ARCHIVE_FILE}

Next:
  1. Copy ${ARCHIVE_FILE} to encrypted USB with copy-openpgp-bundle-to-usb.sh
  2. Review ${INVENTORY_FILE} and paste into Proton Pass
  3. Provision YubiKeys
  4. Purge local secret key material if desired
EOF
