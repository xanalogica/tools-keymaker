#!/usr/bin/env bash
set -euo pipefail

IDENTITY="${1:?missing key selector}"
WORKDIR="${2:-}"

echo "About to delete local secret key material for: ${IDENTITY}"
echo "This does NOT affect keys already moved to YubiKey."
echo

gpg --list-secret-keys --keyid-format LONG "$IDENTITY"

read -r -p "Proceed with deleting local secret key material? [y/N] " ans
if [[ "${ans}" != "y" && "${ans}" != "Y" ]]; then
  echo "Aborted."
  exit 1
fi

PRIMARY_FPR="$(
  gpg --with-colons --list-secret-keys "$IDENTITY" | awk -F: '$1=="fpr"{print $10; exit}'
)"

if [[ -z "${PRIMARY_FPR}" ]]; then
  echo "ERROR: Could not resolve primary fingerprint." >&2
  exit 1
fi

gpg --batch --yes --delete-secret-keys "${PRIMARY_FPR}"

echo "Deleted local secret key material for ${PRIMARY_FPR}"

if [[ -n "${WORKDIR}" && -d "${WORKDIR}" ]]; then
  echo "Removing exported secret files from ${WORKDIR}"
  rm -f \
    "${WORKDIR}"/*.secret-full.asc \
    "${WORKDIR}"/*.secret-subkeys.asc \
    "${WORKDIR}"/*.revocation.asc
fi

echo "Done."
