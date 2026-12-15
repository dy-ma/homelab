#!/bin/sh
set -eu

label="com.dyma.jellyfin-watchdog"
user_id="$(id -u)"
repo_root=$(CDPATH= cd -- "$(dirname -- "$0")/../../.." && pwd)
source_plist="$repo_root/hosts/dylmini/launchd/$label.plist"
target_plist="/Users/dyma/Library/LaunchAgents/$label.plist"
watchdog_script="$repo_root/hosts/dylmini/scripts/ensure-jellyfin-running.sh"

if [ "$(id -un)" != "dyma" ]; then
  printf '%s\n' 'Run this script from the dyma account.' >&2
  exit 1
fi

/usr/bin/plutil -lint "$source_plist" >/dev/null
/bin/sh -n "$watchdog_script"
/bin/chmod 0755 "$watchdog_script"
/bin/mkdir -p "/Users/dyma/Library/LaunchAgents" "/Users/dyma/Library/Logs"
/usr/bin/install -m 0644 "$source_plist" "$target_plist"

if /bin/launchctl print "gui/$user_id/$label" >/dev/null 2>&1; then
  /bin/launchctl bootout "gui/$user_id/$label"
fi

/bin/launchctl enable "gui/$user_id/$label"
/bin/launchctl bootstrap "gui/$user_id" "$target_plist"
/bin/launchctl kickstart -k "gui/$user_id/$label"

if ! /bin/launchctl print "gui/$user_id/$label" >/dev/null 2>&1; then
  printf '%s\n' "Jellyfin watchdog failed to load: $label" >&2
  exit 1
fi

printf '%s\n' \
  'Jellyfin watchdog is loaded.' \
  'It verifies the Media01 UUID and library paths every 60 seconds, then starts Jellyfin when needed.'
