#!/usr/bin/env bash
set -euo pipefail

IDENTITY="${1:?missing key selector}"
PURPOSE="${2:-Identity purpose not specified}"

gpg --with-colons --list-secret-keys "$IDENTITY" | \
awk -F: -v identity="$IDENTITY" -v purpose="$PURPOSE" '
function fmt_date(epoch,   cmd, out) {
  if (epoch == "" || epoch == "0") return "never"
  cmd = "date -d @" epoch " +%F"
  cmd | getline out
  close(cmd)
  return out
}
BEGIN {
  primary_seen = 0
  waiting_sub = 0
  sub_count = 0
}
$1=="sec" && primary_seen==0 {
  p_keyid = $5
  p_created = $6
  p_expires = $7
  p_caps = $12
  next
}
$1=="uid" && uid=="" {
  uid = $10
  next
}
$1=="fpr" && primary_seen==0 {
  p_fpr = $10
  primary_seen = 1
  next
}
$1=="ssb" {
  s_keyid = $5
  s_created = $6
  s_expires = $7
  s_caps = $12

  s_label = "Subkey"
  if (s_caps ~ /s/) s_label = "Signing"
  else if (s_caps ~ /e/) s_label = "Encryption"
  else if (s_caps ~ /a/) s_label = "Authentication"

  waiting_sub = 1
  next
}
$1=="fpr" && waiting_sub==1 {
  sub_count++
  sub_label[sub_count] = s_label
  sub_keyid[sub_count] = s_keyid
  sub_fpr[sub_count] = $10
  sub_created[sub_count] = s_created
  sub_expires[sub_count] = s_expires
  sub_caps[sub_count] = s_caps
  waiting_sub = 0
  next
}
END {
  print "Identity: " identity
  print "UID: " uid
  print ""

  print "Primary:"
  print "  Key ID:       " p_keyid
  print "  Fingerprint:  " p_fpr
  print "  Created:      " fmt_date(p_created)
  print "  Expires:      " fmt_date(p_expires)
  if (p_caps ~ /c/) print "  Capabilities: Certify only"
  else print "  Capabilities: " p_caps
  print ""

  for (i = 1; i <= sub_count; i++) {
    print sub_label[i] " Subkey:"
    print "  Key ID:       " sub_keyid[i]
    print "  Fingerprint:  " sub_fpr[i]
    print "  Created:      " fmt_date(sub_created[i])
    print "  Expires:      " fmt_date(sub_expires[i])

    if (sub_caps[i] ~ /s/) cap_text = "Sign"
    else if (sub_caps[i] ~ /e/) cap_text = "Encrypt"
    else if (sub_caps[i] ~ /a/) cap_text = "Authenticate"
    else cap_text = sub_caps[i]

    print "  Capabilities: " cap_text
    print ""
  }

  print "Purpose:"
  print "  " purpose
  print ""
  print "Backups:"
  print "  - Revocation cert: <fill-me-in>"
  print "  - Full secret backup: <fill-me-in>"
  print "  - Encrypted USB: <fill-me-in>"
  print "  - Printed fingerprint record: <fill-me-in>"
}
'
