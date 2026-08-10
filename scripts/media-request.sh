#!/bin/bash
set -u

# Guarded Seerr movie-request client. This script projects only safe fields and
# requires an exact canonical title/year confirmation before creating a request.

SEERR_URL="http://127.0.0.1:5055/api/v1"
SETTINGS="/Users/dyma/Library/Application Support/Homelab/media/seerr/settings.json"
TIMEOUT=10

usage() {
  printf '%s\n' \
    'Usage:' \
    '  media-request search QUERY' \
    '  media-request show TMDB_ID' \
    '  media-request submit TMDB_ID --confirm "Exact Title (Year)"'
}

die() { printf 'ERROR %s\n' "$*" >&2; exit 1; }

command -v jq >/dev/null 2>&1 || die 'jq is required'
[ -r "$SETTINGS" ] || die 'Seerr settings are unavailable'
API_KEY="$(jq -r '.main.apiKey // empty' "$SETTINGS" 2>/dev/null)"
[ -n "$API_KEY" ] || die 'Seerr API key is unavailable'

api_get() {
  curl -fsS --max-time "$TIMEOUT" -H "X-Api-Key: $API_KEY" "$@"
}

movie_details() {
  api_get "$SEERR_URL/movie/$1"
}

canonical_from_details() {
  jq -r 'if (.releaseDate // "") == "" then .title else "\(.title) (\(.releaseDate[0:4]))" end'
}

show_details() {
  jq -r '
    def availability:
      ({"1":"unknown","2":"pending","3":"processing","4":"partially available","5":"available","6":"deleted"}[(.mediaInfo.status // 1)|tostring] // "unknown");
    def request_state:
      ([.mediaInfo.requests[]?.status] | if any(. == 2) then "approved" elif any(. == 1) then "pending approval" elif any(. == 3) then "declined" else "none" end);
    "\(if (.releaseDate // "") == "" then .title else "\(.title) (\(.releaseDate[0:4]))" end) | director: \([.credits.crew[]? | select(.job == "Director") | .name] | unique | join(", ") // "unknown") | TMDB: \(.id) | availability: \(availability) | request: \(request_state)"'
}

command="${1:-}"
case "$command" in
  search)
    shift
    query="$*"
    [ -n "$query" ] || { usage; exit 2; }
    data="$(api_get -G --data-urlencode "query=$query" "$SEERR_URL/search")" || die 'Seerr search failed'
    ids="$(printf '%s' "$data" | jq -r '.results[]? | select(.mediaType == "movie") | .id' | head -8)"
    [ -n "$ids" ] || die 'no movie matches found'
    while IFS= read -r id; do
      details="$(movie_details "$id" 2>/dev/null || true)"
      if [ -n "$details" ]; then
        printf '%s\n' "$details" | show_details
      fi
    done <<< "$ids"
    ;;
  show)
    id="${2:-}"
    [[ "$id" =~ ^[0-9]+$ ]] || { usage; exit 2; }
    details="$(movie_details "$id")" || die 'movie lookup failed'
    printf '%s\n' "$details" | show_details
    ;;
  submit)
    id="${2:-}"
    flag="${3:-}"
    confirmation="${4:-}"
    [[ "$id" =~ ^[0-9]+$ ]] || { usage; exit 2; }
    [ "$flag" = --confirm ] && [ -n "$confirmation" ] || { usage; exit 2; }

    details="$(movie_details "$id")" || die 'movie lookup failed'
    canonical="$(printf '%s' "$details" | canonical_from_details)"
    [ "$confirmation" = "$canonical" ] || die "confirmation mismatch; expected: $canonical"

    availability="$(printf '%s' "$details" | jq -r '.mediaInfo.status // 0')"
    active_requests="$(printf '%s' "$details" | jq '[.mediaInfo.requests[]? | select(.status == 1 or .status == 2)] | length')"
    [ "$availability" != 5 ] || die "$canonical is already available"
    [ "$active_requests" = 0 ] || die "$canonical already has an active request"

    response_file="$(mktemp)"
    trap 'rm -f "$response_file"' EXIT
    http_code="$(curl -sS --max-time "$TIMEOUT" -o "$response_file" -w '%{http_code}' \
      -H "X-Api-Key: $API_KEY" -H 'Content-Type: application/json' \
      -d "$(jq -cn --argjson id "$id" '{mediaType:"movie",mediaId:$id,is4k:false}')" \
      "$SEERR_URL/request" 2>/dev/null || true)"
    case "$http_code" in
      2*)
        jq -r --arg canonical "$canonical" '
          "REQUESTED \($canonical) | request ID: \(.id) | status: \({"1":"pending approval","2":"approved","3":"declined"}[(.status // 0)|tostring] // "unknown")"' "$response_file"
        ;;
      *)
        message="$(jq -r '.message // .error // "request failed"' "$response_file" 2>/dev/null || printf 'request failed')"
        die "Seerr rejected the request (HTTP ${http_code:-000}): $message"
        ;;
    esac
    ;;
  -h|--help|help)
    usage
    ;;
  *)
    usage
    exit 2
    ;;
esac
