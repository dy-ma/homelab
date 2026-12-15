#!/bin/sh
set -eu

volume_path="/Volumes/Media01"
expected_uuid="F8398D04-954E-448D-BE34-12B6AB4759B8"
jellyfin_app="/Applications/Jellyfin.app"
jellyfin_process_pattern="/Applications/Jellyfin.app/Contents/MacOS/Jellyfin Server"

if /usr/bin/pgrep -f "$jellyfin_process_pattern" >/dev/null 2>&1; then
  exit 0
fi

if [ ! -d "$volume_path" ]; then
  exit 0
fi

actual_uuid=$(
  /usr/sbin/diskutil info "$volume_path" 2>/dev/null |
    /usr/bin/awk -F: '/Volume UUID/ {gsub(/^[ \t]+/, "", $2); print $2; exit}'
)

if [ "$actual_uuid" != "$expected_uuid" ]; then
  exit 0
fi

for library_path in \
  "$volume_path/data/media/movies" \
  "$volume_path/data/media/tv" \
  "$volume_path/data/media/anime"
do
  if [ ! -d "$library_path" ]; then
    exit 0
  fi
done

if [ ! -d "$jellyfin_app" ]; then
  printf '%s\n' "Jellyfin app is missing: $jellyfin_app" >&2
  exit 1
fi

printf '%s\n' "$(/bin/date -u '+%Y-%m-%dT%H:%M:%SZ') starting Jellyfin after Media01 verification"
/usr/bin/open -gj "$jellyfin_app"
