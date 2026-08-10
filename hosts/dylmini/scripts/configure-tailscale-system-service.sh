#!/bin/sh
set -eu

service_label="homebrew.mxcl.tailscale"

if ! command -v brew >/dev/null 2>&1; then
  printf '%s\n' 'Homebrew is required before configuring Tailscale.' >&2
  exit 1
fi

if ! brew list --versions tailscale >/dev/null 2>&1; then
  printf '%s\n' 'Installing Tailscale from the dylmini host Brewfile...'
  repo_root=$(CDPATH= cd -- "$(dirname -- "$0")/../../.." && pwd)
  brew bundle --no-upgrade --file="$repo_root/hosts/dylmini/Brewfile"
fi

if sudo launchctl print "system/$service_label" >/dev/null 2>&1; then
  printf '%s\n' "Tailscale system service is already loaded: $service_label"
else
  printf '%s\n' 'Loading Tailscale as a root system service...'
  sudo brew services start tailscale
fi

if ! sudo launchctl print "system/$service_label" >/dev/null 2>&1; then
  printf '%s\n' "Tailscale service failed to load: $service_label" >&2
  exit 1
fi

printf '%s\n' 'Tailscale system service is loaded and configured to start at boot.'

if tailscale status >/dev/null 2>&1; then
  printf '%s\n' 'Tailscale is connected.'
else
  printf '%s\n' \
    'The daemon is loaded, but connection status could not be confirmed.' \
    'If this host has not been authenticated, run: sudo tailscale up --ssh'
fi
