# Media stack

The media automation services run in OrbStack from compose.yaml. Jellyfin runs
natively on macOS and is managed separately under hosts/dylmini.

## Paths

- Host media tree: /Volumes/Media01/data
- Container media tree: /data/disk1
- Persistent state:
  /Users/dyma/Library/Application Support/Homelab/media

The download client and Servarr applications receive the same /data/disk1
mount. Do not replace it with separate download and library mounts: doing so
breaks hard-link and atomic-move detection.

## Prepare and start

Create the required directories after verifying that Media01 is mounted:

    ./scripts/prepare-storage.sh
    cp .env.example .env
    docker compose config --quiet
    docker compose up -d sonarr radarr prowlarr sabnzbd seerr
    docker compose ps

The environment file contains paths and non-secret runtime identifiers only.
Provider passwords and application API keys are entered in the applications
and persist under the state directory; they never belong in this repository.

Local administration endpoints:

| Service | URL |
| --- | --- |
| Sonarr | http://127.0.0.1:8989 |
| Radarr | http://127.0.0.1:7878 |
| Prowlarr | http://127.0.0.1:9696 |
| SABnzbd | http://127.0.0.1:8081 |
| Seerr | http://127.0.0.1:5055 |

The admin upstreams bind to loopback and are published through Tailscale
Services.

## Download policy

This host is Usenet-only. Torrent clients and their VPN sidecars are not defined
in active Compose. Sonarr and Radarr must use SABnzbd only, and Prowlarr torrent
indexers must remain disabled. Historical qBittorrent state and torrent data
may remain on disk for investigation, but no service in this repository starts
or consumes them.

## Operations

The stack is configured. Use `/Users/dyma/homelab/scripts/media-status.sh`
for read-only diagnostics and
`/Users/dyma/homelab/docs/runbooks/media-stack.md` for the operational runbook.
