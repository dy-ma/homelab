# Media stack

The media automation services run in OrbStack from compose.yaml. Jellyfin runs
natively on macOS and is managed separately under hosts/dylmini.

## Paths

- Host media tree: /Volumes/Media01/data
- Container media tree: /data/disk1
- Persistent state:
  /Users/dyma/Library/Application Support/Homelab/media

All download clients and Servarr applications receive the same /data/disk1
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

The regular admin upstreams bind to loopback and are published through
Tailscale Services. qBittorrent is the exception: `MEDIA_BIND_ADDRESS` binds
its sidecar's port 8080 directly to the host Tailscale IPv4 address.

## Torrent VPN profile

qBittorrent is isolated in the Tailscale sidecar's network namespace. It is not
part of the default deployment and must not be started until the sidecar has
joined the tailnet, has Mullvad access, and a specific exit node has been set in
the ignored .env file.

Start only the sidecar first:

    docker compose --profile torrent up -d torrent-vpn
    docker compose --profile torrent logs torrent-vpn

After authenticating the sidecar and setting MULLVAD_EXIT_NODE, recreate it and
verify that its health check passes before starting qBittorrent:

    docker compose --profile torrent up -d --force-recreate torrent-vpn
    docker compose --profile torrent ps
    docker compose --profile torrent up -d qbittorrent

qBittorrent's Web UI is on port 8080 of the host Tailscale IPv4 address. Its
public IP must be verified as a Mullvad address, and fail-closed behavior must
be tested, before adding it to Sonarr or Radarr.

## Operations

The stack is configured. Use `/Users/dyma/homelab/scripts/media-status.sh`
for read-only diagnostics and
`/Users/dyma/homelab/docs/runbooks/media-stack.md` for the operational runbook.
