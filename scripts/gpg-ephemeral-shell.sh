#!/usr/bin/env bash
set -euo pipefail

# --- Safety: refuse to run if already inside ephemeral shell ---
if [[ -n "${GNUPGHOME:-}" ]]; then
  echo "[!] GNUPGHOME already set. Refusing to nest ephemeral shell."
  exit 1
fi

# --- Create ephemeral GNUPGHOME ---
GNUPGHOME="$(mktemp -d -t gnupg-ephemeral-XXXXXX)"
chmod 700 "$GNUPGHOME"
export GNUPGHOME

# --- Optional: tighten permissions further ---
umask 077

# --- Track cleanup state ---
CLEANED_UP=0

cleanup() {
  if [[ "$CLEANED_UP" -eq 1 ]]; then
    return
  fi
  CLEANED_UP=1

  echo
  echo "[*] Cleaning up ephemeral GNUPGHOME..."

  # Kill gpg-agent and related daemons
  gpgconf --kill all || true

  # Extra paranoia: remove sockets first
  find "$GNUPGHOME" -type s -exec rm -f {} + 2>/dev/null || true

  # Shred files if available
  if command -v shred >/dev/null 2>&1; then
    find "$GNUPGHOME" -type f -exec shred -u -z -n 3 {} + 2>/dev/null || true
  fi

  # Remove directory
  rm -rf "$GNUPGHOME"

  unset GNUPGHOME

  echo "[*] Ephemeral GNUPGHOME destroyed."
}

# --- Ensure cleanup always happens ---
trap cleanup EXIT
trap 'exit 130' INT   # Ctrl+C
trap 'exit 143' TERM  # kill

# --- Visual indicator ---
export PS1="(gpg-ephemeral) \u@\h:\w\$ "

echo "[*] Entering ephemeral GPG shell"
echo "    GNUPGHOME=$GNUPGHOME"
echo "    All key operations are isolated."
echo "    Exit shell to destroy environment."
echo

# --- Disable history inside shell ---
export HISTFILE=/dev/null
export HISTSIZE=0
export HISTFILESIZE=0

# --- Force no pinentry caching ---
echo "default-cache-ttl 0" >> "$GNUPGHOME/gpg-agent.conf"
echo "max-cache-ttl 0" >> "$GNUPGHOME/gpg-agent.conf"
gpgconf --reload gpg-agent

# --- Launch subshell ---
bash --noprofile --norc

# cleanup will run automatically via trap
