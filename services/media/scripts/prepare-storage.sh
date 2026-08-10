#!/bin/sh

set -eu

media_volume="/Volumes/Media01"
media_root="$media_volume/data"
state_root="/Users/dyma/Library/Application Support/Homelab/media"

if ! mount | grep -Fq " on $media_volume "; then
  printf '%s\n' "Media01 is not mounted at $media_volume; refusing to create fallback directories." >&2
  exit 1
fi

mkdir -p \
  "$media_root/downloads/torrents/incomplete" \
  "$media_root/downloads/torrents/complete" \
  "$media_root/downloads/usenet/incomplete" \
  "$media_root/downloads/usenet/complete" \
  "$media_root/media/movies" \
  "$media_root/media/tv" \
  "$media_root/media/anime" \
  "$state_root/sonarr" \
  "$state_root/radarr" \
  "$state_root/prowlarr" \
  "$state_root/sabnzbd" \
  "$state_root/seerr" \
  "$state_root/tailscale-qbit" \
  "$state_root/qbittorrent"

chmod 0755 "$media_volume" "$media_root" "$media_root/downloads" "$media_root/media"
chmod 0775 \
  "$media_root/downloads/torrents" \
  "$media_root/downloads/torrents/incomplete" \
  "$media_root/downloads/torrents/complete" \
  "$media_root/downloads/usenet" \
  "$media_root/downloads/usenet/incomplete" \
  "$media_root/downloads/usenet/complete" \
  "$media_root/media/movies" \
  "$media_root/media/tv" \
  "$media_root/media/anime"
chmod 0700 "$state_root" "$state_root"/*

printf '%s\n' "Prepared media data at $media_root"
printf '%s\n' "Prepared private application state at $state_root"
