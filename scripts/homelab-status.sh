#!/bin/bash
set -u

# Fast, read-only status summary for humans and local agents. Keep this shallow:
# use media-status.sh doctor only when this script identifies a media warning.

DATA_ROOT="/Volumes/Media01/data"
VOLUME_UUID="F8398D04-954E-448D-BE34-12B6AB4759B8"
TIMEOUT=2

usage() { printf '%s\n' "Usage: $0 [--json]"; }

http_ok() {
  local code
  code="$(curl -sS -o /dev/null --max-time "$TIMEOUT" -w '%{http_code}' "$1" 2>/dev/null || true)"
  case "$code" in 2*|3*|401|403) printf true;; *) printf false;; esac
}

container_ok() {
  local state health
  state="$(docker inspect "$1" --format '{{.State.Status}}' 2>/dev/null || true)"
  health="$(docker inspect "$1" --format '{{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}' 2>/dev/null || true)"
  if [ "$state" = running ] && { [ "$health" = healthy ] || [ "$health" = none ]; }; then
    printf true
  else
    printf false
  fi
}

tailscale=false
command -v tailscale >/dev/null 2>&1 && [ -n "$(tailscale ip -4 2>/dev/null | head -1)" ] && tailscale=true

storage=false
if mount | grep -Fq " on /Volumes/Media01 " && [ -d "$DATA_ROOT" ]; then
  actual_uuid="$(diskutil info /Volumes/Media01 2>/dev/null | awk -F: '/Volume UUID/ {gsub(/^[ \t]+/, "", $2); print $2; exit}')"
  [ "$actual_uuid" = "$VOLUME_UUID" ] && storage=true
fi

docker=false
command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1 && docker=true

jellyfin="$(http_ok http://127.0.0.1:8096/health)"
seerr="$(http_ok http://127.0.0.1:5055/api/v1/status)"
sonarr="$(http_ok http://127.0.0.1:8989/ping)"
radarr="$(http_ok http://127.0.0.1:7878/ping)"
prowlarr="$(http_ok http://127.0.0.1:9696/ping)"
sabnzbd="$(http_ok http://127.0.0.1:8081/)"
searxng="$(http_ok http://127.0.0.1:8888/)"

flaresolverr=false
qbittorrent=false
torrent_vpn=false
if [ "$docker" = true ]; then
  flaresolverr="$(container_ok media-flaresolverr)"
  docker exec media-qbittorrent curl -fsS --max-time "$TIMEOUT" http://127.0.0.1:8080/ >/dev/null 2>&1 && qbittorrent=true
  docker exec media-torrent-vpn tailscale status --json 2>/dev/null |
    jq -e '.ExitNodeStatus.Online == true' >/dev/null 2>&1 && torrent_vpn=true
fi

all_ok=true
for value in "$tailscale" "$storage" "$docker" "$jellyfin" "$seerr" "$sonarr" \
  "$radarr" "$prowlarr" "$sabnzbd" "$flaresolverr" "$qbittorrent" \
  "$torrent_vpn" "$searxng"; do
  [ "$value" = true ] || all_ok=false
done

if [ "${1:-}" = --json ]; then
  jq -n \
    --argjson ok "$all_ok" \
    --argjson tailscale "$tailscale" \
    --argjson storage "$storage" \
    --argjson docker "$docker" \
    --argjson jellyfin "$jellyfin" \
    --argjson seerr "$seerr" \
    --argjson sonarr "$sonarr" \
    --argjson radarr "$radarr" \
    --argjson prowlarr "$prowlarr" \
    --argjson sabnzbd "$sabnzbd" \
    --argjson flaresolverr "$flaresolverr" \
    --argjson qbittorrent "$qbittorrent" \
    --argjson torrent_vpn "$torrent_vpn" \
    --argjson searxng "$searxng" \
    '{status:(if $ok then "ok" else "warning" end),
      host:{tailscale:$tailscale,docker:$docker},
      storage:{media01:$storage},
      services:{jellyfin:$jellyfin,seerr:$seerr,sonarr:$sonarr,radarr:$radarr,
        prowlarr:$prowlarr,sabnzbd:$sabnzbd,flaresolverr:$flaresolverr,
        qbittorrent:$qbittorrent,torrent_vpn:$torrent_vpn,searxng:$searxng}}'
elif [ "$#" -ne 0 ]; then
  usage
  exit 2
else
  while IFS='|' read -r name value; do
    if [ "$value" = true ]; then
      printf 'OK    %s\n' "$name"
    else
      printf 'WARN  %s\n' "$name"
    fi
  done <<EOF
Tailscale|$tailscale
Media01 mounted with expected UUID|$storage
OrbStack/Docker|$docker
Jellyfin|$jellyfin
Seerr|$seerr
Sonarr|$sonarr
Radarr|$radarr
Prowlarr|$prowlarr
SABnzbd|$sabnzbd
FlareSolverr|$flaresolverr
qBittorrent|$qbittorrent
Torrent VPN exit node|$torrent_vpn
SearXNG|$searxng
EOF
fi

[ "$all_ok" = true ] || exit 1
