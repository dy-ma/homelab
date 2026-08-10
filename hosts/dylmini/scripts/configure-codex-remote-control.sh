#!/bin/sh
set -eu

label="com.dyma.codex-remote-control"
managed_codex="/Users/dyma/.codex/packages/standalone/current/codex"
codex_command="/Users/dyma/.local/bin/codex"
target_plist="/Library/LaunchDaemons/$label.plist"
repo_root=$(CDPATH= cd -- "$(dirname -- "$0")/../../.." && pwd)
source_plist="$repo_root/hosts/dylmini/launchd/$label.plist"

if [ "$(id -un)" != "dyma" ]; then
  printf '%s\n' 'Run this script from the dyma account.' >&2
  exit 1
fi

if [ ! -x "$managed_codex" ] || [ ! -x "$codex_command" ]; then
  printf '%s\n' \
    'The official managed Codex CLI is required.' \
    'Install it, then rerun this script:' \
    '  curl -fsSL https://chatgpt.com/codex/install.sh | sh' >&2
  exit 1
fi

plutil -lint "$source_plist" >/dev/null
mkdir -p "/Users/dyma/Library/Logs"

printf '%s\n' 'Bootstrapping the managed Codex app-server daemon...'
"$codex_command" app-server daemon bootstrap --remote-control

printf '%s\n' "Installing $target_plist..."
sudo install -o root -g wheel -m 0644 "$source_plist" "$target_plist"

if sudo launchctl print "system/$label" >/dev/null 2>&1; then
  sudo launchctl bootout "system/$label"
fi

sudo launchctl bootstrap system "$target_plist"

if ! sudo launchctl print "system/$label" >/dev/null 2>&1; then
  printf '%s\n' "Codex launchd job failed to load: $label" >&2
  exit 1
fi

printf '%s\n' 'Codex boot job is loaded. Checking the managed daemon...'
"$codex_command" app-server daemon version
"$codex_command" remote-control start --json

printf '%s\n' \
  'Codex Remote Control is configured to start at boot.' \
  'The launchd job is one-shot; a not-running launchd state is normal after it starts the managed daemon.'
