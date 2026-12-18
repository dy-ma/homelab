#!/usr/bin/env bash
# Copy the latest code from the single-user filesystem notifier on a trusted Mac.
set -euo pipefail
set +x
command -v pbcopy >/dev/null || { echo "Requires macOS pbcopy." >&2; exit 1; }
code=$(
  kubectl --context=admin@homelab -n authelia exec deploy/authelia -c authelia -- cat /tmp/notification.txt |
    awk '/^A ONE-TIME CODE HAS BEEN GENERATED/ { notice=1; next }
         notice && /^--------/ { body=1; next }
         body && NF { if (length($0)==8 && $0 ~ /^[[:alnum:]]+$/) print; exit }'
)
if [[ "${#code}" -ne 8 ]]; then
  echo "Request a fresh enrollment code in Authelia first." >&2
  exit 1
fi
printf '%s' "$code" | pbcopy
echo "Enrollment code copied. Paste it into the Authelia verification prompt."
