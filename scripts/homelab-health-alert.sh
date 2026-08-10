#!/bin/bash
set -u

# Hermes no-agent watchdog: healthy runs must produce no stdout because cron
# delivers any output directly to the configured messaging target.

status_command="$(command -v homelab-status 2>/dev/null || true)"
if [ -z "$status_command" ]; then
  status_command="/Users/dyma/homelab/scripts/homelab-status.sh"
fi

output="$($status_command 2>&1)"
status=$?

if [ "$status" -eq 0 ]; then
  exit 0
fi

printf '⚠️ Homelab health warning on dylmini (%s)\n\n%s\n' \
  "$(date '+%Y-%m-%d %H:%M %Z')" "$output"

# Return success after producing the alert so Hermes treats delivery as the
# result instead of replacing it with a generic job-failure notification.
exit 0
