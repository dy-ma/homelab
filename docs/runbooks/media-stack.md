# Media stack operations

This runbook is the entry point for administering the media stack on `dylmini`.
Run diagnostics before opening application databases or reverse-engineering APIs:

```sh
cd /Users/dyma/homelab
./scripts/media-status.sh doctor
```

The script is read-only except for a temporary hard-link probe created and
immediately removed by `doctor`. It reads API keys from private application
state but never prints them. Do not use raw API responses in reports: responses
can contain download URLs with embedded credentials.

## Common commands

```sh
./scripts/homelab-status.sh
./scripts/homelab-status.sh --json
./scripts/media-status.sh health
./scripts/media-status.sh issues
./scripts/media-status.sh queues
./scripts/media-status.sh storage
./scripts/media-status.sh network
./scripts/media-status.sh indexers
./scripts/media-status.sh trace "The Empire Strikes Back"
./scripts/media-status.sh --json
```

`homelab-status.sh` is the preferred shallow first check for Hermes and routine
monitoring. It covers all currently managed services and prints no secrets.
Escalate to the media-specific commands only when that summary reports a media
warning or a user asks for deeper detail.

The token-free Hermes watchdog also runs `media-status.sh issues`. This reports
only Sonarr/Radarr health warnings and queue/import failures; normal active
downloads remain silent. It is notification-only and does not retry, import,
cancel, or delete anything.

Exit status is zero when no warning was found, one when a check produced a
warning, and two for invalid command usage. `--json` is intentionally a small,
stable machine-readable health summary.

## Canonical layout

- Compose: `/Users/dyma/homelab/services/media/compose.yaml`
- Private state: `/Users/dyma/Library/Application Support/Homelab/media`
- Host data: `/Volumes/Media01/data`
- Container data: `/data/disk1`
- Inventory: `/Users/dyma/homelab/inventory/media-services.yaml`

Sonarr, Radarr, SABnzbd, and qBittorrent must all use paths below
`/data/disk1`. Do not add remote-path mappings for the current stack. The
single bind mount preserves atomic moves and hard links.

## Normal request path

Seerr sends a request to Sonarr or Radarr. The Arr application selects a
Prowlarr-supplied release, normally preferring Usenet, and sends it to SABnzbd
or qBittorrent. The Arr application imports it into the appropriate media root;
Jellyfin scans that native macOS path.

For an agent-assisted movie request, use the guarded Seerr client:

```sh
media-request search "Dune"
media-request show 438631
media-request submit 438631 --confirm "Dune (2021)"
```

Search and show are read-only. Before `submit`, repeat the selected title, year,
director, and TMDB ID to the user and obtain confirmation. The script requires
the exact canonical `Title (Year)` string and refuses duplicate active requests
or movies already available. It reads Seerr's API key from private state and
prints only projected fields.

Use `trace TITLE` first when a request appears stuck. Then inspect the relevant
Arr history and download-client queue. A completed SAB job with no Arr import
usually indicates parsing, category, or path trouble—not a need to copy files
by hand.

## Safe restart

Validate Compose before changing runtime state:

```sh
cd /Users/dyma/homelab/services/media
docker compose --profile torrent config --quiet
docker compose --profile torrent ps
```

Restart only the affected container. Do not restart `media-torrent-vpn` casually:
qBittorrent shares its network namespace. After any torrent-sidecar change, run
`./scripts/media-status.sh network` and confirm the exit node is online and the
reported torrent egress IP is not the host's normal public address.

## Jellyfin on macOS

Jellyfin is native, not part of Compose. Its libraries point to:

- `/Volumes/Media01/data/media/movies`
- `/Volumes/Media01/data/media/tv`
- `/Volumes/Media01/data/media/anime`

If files exist but a scan finds nothing, check macOS **System Settings → Privacy
& Security → Files & Folders → Jellyfin → Removable Volumes**. This permission
was required during initial deployment. Restart Jellyfin after changing it.

## Storage safety

Verify `Media01` by UUID, not name alone. The expected UUID is recorded in the
inventory and checked by `storage`. Never let Compose create an empty host path
while the disk is absent. Never move managed library files behind Sonarr or
Radarr; use their root-folder move/import functions.

Before deleting a title or its files, obtain explicit user approval for the
exact title. Removing a Seerr request, deleting an Arr database entry, cancelling
a client job, and deleting media files are distinct actions.

## Service access

Administrative upstreams bind to loopback and are published through Tailscale
Services, except qBittorrent: its sidecar publishes port 8080 directly on the
host's Tailscale IP. Canonical tailnet URLs are listed in the inventory. Access
grants and service approvals live in the Tailscale admin policy; changing them
is an access-control action and requires explicit approval.

## Secrets and logs

Interactive credentials remain in each application's private state. Do not copy
API keys, provider credentials, raw SAB configuration, or Prowlarr download URLs
into Git, shell history, reports, or agent messages. When investigating logs,
project only required fields and redact query parameters named `apikey`, `key`,
`token`, or `password`.

## Current policy

- Default target quality is manageable 1080p; Remux-1080p should not be selected
  for normal requests.
- Usenet is preferred for speed and operational simplicity; torrents are the
  fallback and must remain behind the Mullvad sidecar.
- Anime may prioritize Japanese audio with English subtitles. Dual audio is
  welcome but not required.
- Radarr/Sonarr own organization and filenames. Manual import does not transcode.
