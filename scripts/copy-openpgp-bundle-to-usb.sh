#!/usr/bin/env bash
set -euo pipefail

WORKDIR="${1:?missing workdir, e.g. keymaker-2026-03-22}"
USB_DIR="${2:?missing mounted encrypted USB path}"

BUNDLE="$(find "${WORKDIR}" -maxdepth 1 -name '*.backup-bundle.zip' | head -n1)"

if [[ -z "${BUNDLE}" ]]; then
  echo "ERROR: Could not find backup bundle in ${WORKDIR}" >&2
  exit 1
fi

cp -v "${BUNDLE}" "${USB_DIR}/"

COPIED_BUNDLE="${USB_DIR}/$(basename "${BUNDLE}")"

if [[ ! -f "${COPIED_BUNDLE}" ]]; then
  echo "ERROR: Copy failed." >&2
  exit 1
fi

echo "Copied bundle to: ${COPIED_BUNDLE}"

rm -v "${BUNDLE}"

echo "Removed local bundle: ${BUNDLE}"
echo
echo "Optional next step:"
echo "  remove local secret export files from ${WORKDIR} if no longer needed"
