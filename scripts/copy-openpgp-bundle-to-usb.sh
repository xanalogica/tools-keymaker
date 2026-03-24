#!/usr/bin/env bash
set -euo pipefail

FULL_BACKUP_FILE="${1:?missing full backup file path}"
USB_DIR="${2:?missing mounted encrypted USB path}"

if [[ ! -f "${FULL_BACKUP_FILE}" ]]; then
  echo "ERROR: Full backup file does not exist: ${FULL_BACKUP_FILE}" >&2
  exit 1
fi

if [[ ! -d "${USB_DIR}" ]]; then
  echo "ERROR: USB mount path is not a directory: ${USB_DIR}" >&2
  exit 1
fi

BASENAME="$(basename "${FULL_BACKUP_FILE}")"
DEST="${USB_DIR}/${BASENAME}"

echo "[*] Copying full backup to encrypted USB..."
cp -v -- "${FULL_BACKUP_FILE}" "${DEST}"

if [[ ! -f "${DEST}" ]]; then
  echo "ERROR: Copy failed: ${DEST} was not created" >&2
  exit 1
fi

echo "[*] Verifying copied file size..."
SRC_SIZE="$(stat -c '%s' "${FULL_BACKUP_FILE}")"
DST_SIZE="$(stat -c '%s' "${DEST}")"

if [[ "${SRC_SIZE}" != "${DST_SIZE}" ]]; then
  echo "ERROR: Size mismatch after copy" >&2
  echo "  source:      ${SRC_SIZE}" >&2
  echo "  destination: ${DST_SIZE}" >&2
  exit 1
fi

SHA_FILE="${FULL_BACKUP_FILE%.tgz.gpg}.sha256"
SIG_FILE="${FULL_BACKUP_FILE%.tgz.gpg}.sha256.asc"

if [[ -f "${SHA_FILE}" ]]; then
  cp -v -- "${SHA_FILE}" "${USB_DIR}/"
fi

if [[ -f "${SIG_FILE}" ]]; then
  cp -v -- "${SIG_FILE}" "${USB_DIR}/"
fi

echo
echo "[*] Copied to USB:"
echo "    ${DEST}"

if [[ -f "${USB_DIR}/$(basename "${SHA_FILE}")" ]]; then
  echo "    ${USB_DIR}/$(basename "${SHA_FILE}")"
fi

if [[ -f "${USB_DIR}/$(basename "${SIG_FILE}")" ]]; then
  echo "    ${USB_DIR}/$(basename "${SIG_FILE}")"
fi

echo
echo "[*] Local full backup artifact remains in place."
echo "    Delete it manually later if desired, after verifying USB backup."
