#!/usr/bin/env bash
set -euo pipefail

NOTE_FILE="${1:?missing proton-note.txt path}"

if [[ ! -f "${NOTE_FILE}" ]]; then
  echo "ERROR: Note file not found: ${NOTE_FILE}" >&2
  exit 1
fi

echo "============================================================"
echo "Proton Pass Inventory Note"
echo "============================================================"
cat "${NOTE_FILE}"
echo "============================================================"
