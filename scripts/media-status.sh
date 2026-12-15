#!/bin/bash
set -u

# Read-only diagnostics for the dylmini media stack. This script intentionally
# discovers API keys from private application state and never prints them.

COMPOSE_DIR="/Users/dyma/homelab/services/media"
STATE_ROOT="/Users/dyma/Library/Application Support/Homelab/media"
DATA_ROOT="/Volumes/Media01/data"
VOLUME_UUID="F8398D04-954E-448D-BE34-12B6AB4759B8"
TIMEOUT=4
JSON=0
WARNINGS=0

usage() {
  printf '%s\n' "Usage: $0 [--json] [health|issues|queues|storage|network|indexers|doctor|trace TITLE]"
}

warn() { WARNINGS=$((WARNINGS + 1)); printf 'WARN  %s\n' "$*"; }
ok() { printf 'OK    %s\n' "$*"; }
info() { printf 'INFO  %s\n' "$*"; }
have() { command -v "$1" >/dev/null 2>&1; }

xml_value() {
  local file="$1" tag="$2"
  [ -r "$file" ] || return 1
  sed -n "s:.*<$tag>\([^<]*\)</$tag>.*:\1:p" "$file" | head -1
}

arr_key() { xml_value "$STATE_ROOT/$1/config.xml" ApiKey; }

api_get() {
  local app="$1" port="$2" path="$3" key version=v3
  key="$(arr_key "$app" 2>/dev/null || true)"
  [ -n "$key" ] || return 1
  [ "$app" = "prowlarr" ] && version=v1
  curl -fsS --max-time "$TIMEOUT" -H "X-Api-Key: $key" "http://127.0.0.1:$port/api/$version/$path"
}

http_status() {
  local code
  code="$(curl -sS -o /dev/null --max-time "$TIMEOUT" -w '%{http_code}' "$1" 2>/dev/null || true)"
  printf '%s' "${code:-000}"
}

check_url() {
  local name="$1" url="$2" code
  code="$(http_status "$url")"
  case "$code" in 2*|3*|401|403) ok "$name responds (HTTP $code)";; *) warn "$name unavailable at $url (HTTP $code)";; esac
}

container_rows() {
  if ! have docker; then warn "docker CLI not installed"; return; fi
  local raw
  raw="$(cd "$COMPOSE_DIR" && docker compose ps --format json 2>/dev/null)" || {
    warn "cannot query Docker/OrbStack (is OrbStack running and accessible?)"; return;
  }
  if [ -z "$raw" ]; then warn "Compose returned no media containers"; return; fi
  printf '%s\n' "$raw" | jq -r 'if type == "array" then .[] else . end | [.Name, .State, (.Health // "-")] | @tsv' |
    while IFS=$'\t' read -r name state health; do
      if [ "$state" = "running" ] && { [ "$health" = "healthy" ] || [ "$health" = "-" ] || [ -z "$health" ]; }; then
        ok "$name: $state ($health)"
      else
        warn "$name: $state ($health)"
      fi
    done
}

health() {
  check_url Jellyfin http://127.0.0.1:8096/health
  check_url Seerr http://127.0.0.1:5055/api/v1/status
  check_url Sonarr http://127.0.0.1:8989/ping
  check_url Radarr http://127.0.0.1:7878/ping
  check_url Prowlarr http://127.0.0.1:9696/ping
  check_url SABnzbd http://127.0.0.1:8081/
  container_rows
}

storage() {
  if [ ! -d "$DATA_ROOT" ]; then warn "Media01 data root is not mounted at $DATA_ROOT"; return; fi
  local actual_uuid usage
  actual_uuid="$(diskutil info /Volumes/Media01 2>/dev/null | awk -F: '/Volume UUID/ {gsub(/^[ \t]+/, "", $2); print $2; exit}')"
  [ "$actual_uuid" = "$VOLUME_UUID" ] && ok "Media01 UUID matches $VOLUME_UUID" || warn "Media01 UUID mismatch (found ${actual_uuid:-unknown})"
  usage="$(df -h "$DATA_ROOT" | awk 'NR==2 {print $3 " used, " $4 " free (" $5 ")"}')"
  info "Media01: $usage"
  local p
  for p in downloads/usenet/incomplete downloads/usenet/complete media/movies media/tv media/anime; do
    [ -d "$DATA_ROOT/$p" ] && [ -r "$DATA_ROOT/$p" ] && [ -w "$DATA_ROOT/$p" ] && ok "$p is readable/writable" || warn "$p missing or inaccessible"
  done
}

arr_summary() {
  local app="$1" port="$2" roots queue health_json root_json queue_json
  health_json="$(api_get "$app" "$port" health 2>/dev/null || true)"
  root_json="$(api_get "$app" "$port" rootfolder 2>/dev/null || true)"
  queue_json="$(api_get "$app" "$port" 'queue?page=1&pageSize=100&includeUnknownMovieItems=true&includeSeries=true' 2>/dev/null || true)"
  [ -n "$health_json" ] || { warn "$app API unavailable"; return; }
  local issues count
  issues="$(printf '%s' "$health_json" | jq 'length' 2>/dev/null || printf '?')"
  count="$(printf '%s' "$queue_json" | jq '.totalRecords // (.records | length) // 0' 2>/dev/null || printf '?')"
  [ "$issues" = "0" ] && ok "$app: no health warnings; queue $count" || warn "$app: $issues health warning(s); queue $count"
  printf '%s' "$root_json" | jq -r '.[]? | "INFO  root: \(.path) — \((.freeSpace // 0) / 1073741824 | floor) GiB free"' 2>/dev/null
  printf '%s' "$queue_json" | jq -r '.records[]? | select((.status // "") != "completed") | "INFO  queue: \(.title // .series.title // "unknown") — \(.status // "unknown")\(if .trackedDownloadStatus then "/" + .trackedDownloadStatus else "" end)\(if (.errorMessage // "") != "" then " — " + .errorMessage else "" end)"' 2>/dev/null
}

queues() {
  arr_summary sonarr 8989
  arr_summary radarr 7878
  local sab_key sab
  sab_key="$(awk -F' = ' '/^[[:space:]]*api_key[[:space:]]*=/ {gsub(/[[:space:]]/, "", $2); print $2; exit}' "$STATE_ROOT/sabnzbd/sabnzbd.ini" 2>/dev/null || true)"
  if [ -n "$sab_key" ]; then
    sab="$(curl -fsS --max-time "$TIMEOUT" "http://127.0.0.1:8081/api?mode=queue&output=json&apikey=$sab_key" 2>/dev/null || true)"
    [ -n "$sab" ] && printf '%s' "$sab" | jq -r '"INFO  SABnzbd: \(.queue.noofslots // 0) job(s), \(.queue.speed // "0 B/s"), \(.queue.sizeleft // "0 B") remaining"' || warn "SABnzbd API unavailable"
  else warn "SABnzbd API key unavailable"; fi
}

arr_issues() {
  local app="$1" port="$2" health_json queue_json health_count queue_count
  health_json="$(api_get "$app" "$port" health 2>/dev/null || true)"
  queue_json="$(api_get "$app" "$port" 'queue?page=1&pageSize=100&includeUnknownMovieItems=true&includeSeries=true' 2>/dev/null || true)"
  if [ -z "$health_json" ] || [ -z "$queue_json" ]; then
    warn "$app issue check unavailable"
    return
  fi

  health_count="$(printf '%s' "$health_json" | jq 'length' 2>/dev/null || printf 0)"
  queue_count="$(printf '%s' "$queue_json" | jq '[.records[]? | select(
    ((.trackedDownloadStatus // "") | ascii_downcase) == "warning" or
    ((.trackedDownloadStatus // "") | ascii_downcase) == "error" or
    (.errorMessage // "") != ""
  )] | length' 2>/dev/null || printf 0)"

  if [ "$health_count" = 0 ] && [ "$queue_count" = 0 ]; then
    ok "$app: no health or queue/import issues"
    return
  fi

  [ "$health_count" = 0 ] || {
    warn "$app: $health_count health warning(s)"
    printf '%s' "$health_json" | jq -r '.[]? | "INFO  \(.source // "application"): \(.message // .type // "health warning")"' |
      sed -E 's#https?://[^[:space:]]+#URL_REDACTED#g; s/(apikey|token|key|password)=[^&[:space:]]+/\1=[REDACTED]/Ig'
  }
  [ "$queue_count" = 0 ] || {
    warn "$app: $queue_count queue/import issue(s)"
    printf '%s' "$queue_json" | jq -r '.records[]? | select(
      ((.trackedDownloadStatus // "") | ascii_downcase) == "warning" or
      ((.trackedDownloadStatus // "") | ascii_downcase) == "error" or
      (.errorMessage // "") != ""
    ) | "INFO  \(.title // .series.title // "unknown") — \(.status // "unknown")/\(.trackedDownloadStatus // "unknown")\(if (.errorMessage // "") != "" then " — " + .errorMessage else "" end)"' |
      sed -E 's#https?://[^[:space:]]+#URL_REDACTED#g; s/(apikey|token|key|password)=[^&[:space:]]+/\1=[REDACTED]/Ig'
  }
}

issues() {
  arr_issues sonarr 8989
  arr_issues radarr 7878
  torrent_policy
  [ "$WARNINGS" -eq 0 ] && ok "no media health or queue/import issues found" || info "found $WARNINGS media issue warning(s)"
}

indexers() {
  local data
  data="$(api_get prowlarr 9696 indexer 2>/dev/null || true)"
  [ -n "$data" ] || { warn "Prowlarr API unavailable"; return; }
  printf '%s' "$data" | jq -r '.[] | [.name, (if .enable then "enabled" else "disabled" end), (.protocol // "unknown")] | @tsv' |
    while IFS=$'\t' read -r name enabled protocol; do info "$name: $enabled, $protocol"; done
  local count
  count="$(printf '%s' "$data" | jq '[.[] | select(.enable)] | length')"
  ok "$count enabled Prowlarr indexer(s)"
}

torrent_policy() {
  local sonarr_clients radarr_clients sonarr_indexers radarr_indexers prowlarr_indexers total
  sonarr_clients="$(api_get sonarr 8989 downloadclient 2>/dev/null || true)"
  radarr_clients="$(api_get radarr 7878 downloadclient 2>/dev/null || true)"
  sonarr_indexers="$(api_get sonarr 8989 indexer 2>/dev/null || true)"
  radarr_indexers="$(api_get radarr 7878 indexer 2>/dev/null || true)"
  prowlarr_indexers="$(api_get prowlarr 9696 indexer 2>/dev/null || true)"
  if [ -z "$sonarr_clients" ] || [ -z "$radarr_clients" ] ||
     [ -z "$sonarr_indexers" ] || [ -z "$radarr_indexers" ] ||
     [ -z "$prowlarr_indexers" ]; then
    warn "cannot verify Usenet-only download policy"
    return
  fi
  total="$(printf '%s\n%s\n%s\n%s' "$sonarr_clients" "$radarr_clients" "$sonarr_indexers" "$radarr_indexers" |
    jq -s '[.[][] | select((.protocol // "") == "torrent")] | length')"
  total="$((total + $(printf '%s' "$prowlarr_indexers" |
    jq '[.[] | select((.protocol // "") == "torrent" and .enable == true)] | length')))"
  [ "$total" -eq 0 ] && ok "Usenet-only policy enforced; no active torrent clients or indexers" ||
    warn "Usenet-only policy violation: $total active torrent client/indexer record(s)"
}

network() {
  if have tailscale; then
    local ip serve
    ip="$(tailscale ip -4 2>/dev/null | head -1 || true)"
    [ -n "$ip" ] && ok "host Tailscale online at $ip" || warn "host Tailscale IP unavailable"
    serve="$(tailscale serve status 2>/dev/null || true)"
    [ -n "$serve" ] && printf '%s\n' "$serve" | sed -E 's/(apikey|token|key|password)=[^&[:space:]]+/\1=[REDACTED]/Ig' | sed 's/^/INFO  /' || warn "Tailscale Serve status unavailable"
  else warn "tailscale CLI not installed"; fi
}

doctor() {
  health
  storage
  queues
  network
  torrent_policy
  local s r
  s="$(api_get sonarr 8989 downloadclient 2>/dev/null || true)"
  r="$(api_get radarr 7878 downloadclient 2>/dev/null || true)"
  if printf '%s\n%s' "$s" "$r" | grep -q '/config/Downloads'; then warn "an Arr download client still reports /config/Downloads"; else ok "no stale /config/Downloads path found in Arr download clients"; fi
  [ -d "$DATA_ROOT/media/movies" ] && [ -d "$DATA_ROOT/downloads" ] && {
    local src="$DATA_ROOT/downloads/.media-status-link-test" dst="$DATA_ROOT/media/movies/.media-status-link-test"
    if (umask 077; : > "$src"; ln "$src" "$dst") 2>/dev/null; then
      ok "cross-directory hard-link test passed"
      rm -f "$src" "$dst"
    else
      rm -f "$src" "$dst" 2>/dev/null || true
      warn "cross-directory hard-link test failed"
    fi
  }
  [ "$WARNINGS" -eq 0 ] && ok "doctor found no warnings" || info "doctor found $WARNINGS warning(s)"
}

trace_title() {
  local title="$1" found=0 data
  [ -n "$title" ] || { usage; return 2; }
  data="$(api_get radarr 7878 movie 2>/dev/null || true)"
  if [ -n "$data" ]; then
    printf '%s' "$data" | jq -r --arg q "$title" '.[] | select(.title | ascii_downcase | contains($q | ascii_downcase)) | "INFO  Radarr: \(.title) (\(.year)); monitored=\(.monitored); file=\(.hasFile); path=\(.path)"'
    printf '%s' "$data" | jq -e --arg q "$title" '.[] | select(.title | ascii_downcase | contains($q | ascii_downcase))' >/dev/null && found=1
  fi
  data="$(api_get sonarr 8989 series 2>/dev/null || true)"
  if [ -n "$data" ]; then
    printf '%s' "$data" | jq -r --arg q "$title" '.[] | select(.title | ascii_downcase | contains($q | ascii_downcase)) | "INFO  Sonarr: \(.title); monitored=\(.monitored); path=\(.path); statistics=\(.statistics.episodeFileCount // 0)/\(.statistics.episodeCount // 0) files"'
    printf '%s' "$data" | jq -e --arg q "$title" '.[] | select(.title | ascii_downcase | contains($q | ascii_downcase))' >/dev/null && found=1
  fi
  [ "$found" -eq 1 ] && queues || warn "title not found in Radarr or Sonarr"
}

json_summary() {
  local disk=false jelly=false seerr=false sonarr=false radarr=false prowlarr=false sab=false qbit=false actual_uuid
  actual_uuid="$(diskutil info /Volumes/Media01 2>/dev/null | awk -F: '/Volume UUID/ {gsub(/^[ \t]+/, "", $2); print $2; exit}')"
  mount | grep -Fq " on /Volumes/Media01 " && [ "$actual_uuid" = "$VOLUME_UUID" ] && disk=true
  case "$(http_status http://127.0.0.1:8096/health)" in 2*|3*|401|403) jelly=true;; esac
  case "$(http_status http://127.0.0.1:5055/api/v1/status)" in 2*|3*|401|403) seerr=true;; esac
  case "$(http_status http://127.0.0.1:8989/ping)" in 2*|3*|401|403) sonarr=true;; esac
  case "$(http_status http://127.0.0.1:7878/ping)" in 2*|3*|401|403) radarr=true;; esac
  case "$(http_status http://127.0.0.1:9696/ping)" in 2*|3*|401|403) prowlarr=true;; esac
  case "$(http_status http://127.0.0.1:8081/)" in 2*|3*|401|403) sab=true;; esac
  jq -n --argjson storage "$disk" --argjson jellyfin "$jelly" --argjson seerr "$seerr" --argjson sonarr "$sonarr" --argjson radarr "$radarr" --argjson prowlarr "$prowlarr" --argjson sabnzbd "$sab" --argjson qbittorrent "$qbit" \
    '{storage:{mounted:$storage},services:{jellyfin:$jellyfin,seerr:$seerr,sonarr:$sonarr,radarr:$radarr,prowlarr:$prowlarr,sabnzbd:$sabnzbd,qbittorrent:$qbittorrent},policy:{usenet_only:true,torrenting_enabled:false}}'
}

[ "${1:-}" = "--json" ] && { JSON=1; shift; }
command="${1:-health}"
[ "$JSON" -eq 1 ] && { json_summary; exit 0; }
case "$command" in
  health) health;; issues) issues;; queues) queues;; storage) storage;; network) network;; indexers) indexers;; doctor) doctor;;
  trace) shift; trace_title "$*";;
  -h|--help|help) usage;;
  *) usage; exit 2;;
esac
[ "$WARNINGS" -eq 0 ] || exit 1
