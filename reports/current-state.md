# Current State

Last updated: 2026-08-09

## Host and access

- Apple M4 Mac mini `dylmini`, used as the homelab control plane, native media
  server, and remote-development host.
- Remote administration is through Tailscale SSH/desktop with JetKVM fallback.
- Media service upstreams bind to `127.0.0.1` and are published tailnet-only
  through Tailscale Services. qBittorrent is the exception: its sidecar binds
  port 8080 directly to the host Tailscale IP. Canonical URLs are recorded in
  `inventory/media-services.yaml`.

## Storage

- External 2 TB Crucial CT2000P510SSD8 in an ASMedia 246x USB4 enclosure.
- Unencrypted APFS volume `Media01`, mounted at `/Volumes/Media01`, volume UUID
  `F8398D04-954E-448D-BE34-12B6AB4759B8`; SMART status Verified.
- One tree at `/Volumes/Media01/data` is mounted into relevant containers as
  `/data/disk1`. Host-native and in-container hard-link tests passed.
- Media roots are `media/movies`, `media/tv`, and `media/anime`; Usenet and
  torrent clients have separate complete/incomplete trees below `downloads`.

## Media stack

- Native Jellyfin 10.11.11 runs from `/Applications/Jellyfin.app` with Apple
  VideoToolbox. Its three libraries map directly to the Media01 media roots.
- Jellyfin requires **Privacy & Security → Files & Folders → Jellyfin →
  Removable Volumes**. Without this permission, scans report empty libraries.
- OrbStack Compose under `services/media/` runs Sonarr, Radarr, Prowlarr,
  SABnzbd, Seerr, FlareSolverr, qBittorrent, and its Tailscale/Mullvad sidecar.
  All containers were running and defined health checks passed on 2026-08-07.
- Private state persists under
  `/Users/dyma/Library/Application Support/Homelab/media`. Credentials and API
  keys remain there and are not stored in Git.
- Sonarr uses TV and Anime roots; Radarr uses Movies. Both use SABnzbd and
  qBittorrent with separate categories and shared `/data/disk1` paths.
- Prowlarr synchronizes seven enabled indexers: one Usenet indexer and six
  torrent indexers. FlareSolverr is available for tagged indexers.
- SABnzbd uses Frugal's west-coast main server at priority 0 and bonus server at
  priority 1. qBittorrent shares the authenticated, tag-owned `dylmini-qbit`
  sidecar network namespace and the current San Jose Mullvad exit node
  `us-sjc-wg-001` (`100.77.97.67`). The sidecar Compose arguments explicitly
  preserve disabled Tailscale DNS, exit-node LAN access, and the selected exit
  node across restarts.
- SABnzbd's custom local ranges include the OrbStack subnet plus Tailscale's
  IPv4 and IPv6 ranges (`100.64.0.0/10` and `fd7a:115c:a1e0::/48`). This avoids
  rejecting Tailscale Serve requests whose `X-Forwarded-For` address is IPv6.
- Seerr is connected to Jellyfin, Sonarr, and Radarr with separate TV, anime,
  and movie roots. Normal policy is manageable 1080p, Usenet preferred, and
  torrents as the VPN-gated fallback.
- End-to-end movie requests through Seerr → Radarr → SABnzbd → import →
  Jellyfin scan/playback were verified with Star Wars and The Empire Strikes
  Back.
- Post-outage recovery was verified on 2026-08-09: Jellyfin and the media
  containers were restored, the torrent sidecar was healthy and connected to
  Mullvad, qBittorrent responded, and torrent egress differed from host egress.

## Operations

- `scripts/homelab-status.sh` provides the quick cross-service status summary
  for Hermes and humans; `--json` provides stable machine-readable output.
- `media-request` is the guarded Seerr movie-request client. Search/show are
  read-only; submit requires an exact canonical `Title (Year)` confirmation
  after presenting year, director, and TMDB ID to the user.
- Hermes runs the tracked `homelab-health-alert.sh` watchdog every three hours
  without an LLM. Healthy runs are silent; warnings go to Discord `#service`.
  A forced healthy execution completed successfully and emitted no alert on
  2026-08-09. The watchdog also projects Sonarr/Radarr health warnings and
  queue/import failures while ignoring normal active downloads.
- Hermes gateway PID 1751 is supervised by the `gui/501/ai.hermes.gateway`
  LaunchAgent with `RunAtLoad` and `KeepAlive`. From an SSH shell,
  `hermes gateway status` incorrectly reports it as detached because that
  command uses legacy `launchctl list` domain lookup; `launchctl print
  gui/501/ai.hermes.gateway` is the authoritative check.
- Run `scripts/media-status.sh doctor` before querying raw application APIs.
  See `docs/runbooks/media-stack.md` for operations and safety boundaries.
- Never print raw download URLs or unprojected API/log responses: they can
  contain API keys or provider credentials.
- A private SearXNG stack for Hermes runs at `http://127.0.0.1:8888`; its JSON
  search endpoint was verified with live results on 2026-08-06.

## Open items

- Investigate the pending *Star Wars: Visions Presents - The Ninth Jedi*
  season-pack import if it does not complete. The latest diagnostic showed
  eight Sonarr queue records and zero imported episode files.
- Define and test backup/recovery for private application state.
- Automated remediation remains out of scope until explicit safe boundaries
  are defined; current monitoring is notification-only.
- Configure Hermes to use local SearXNG and choose an extraction backend.
- Record remaining host, network, storage, and UPS inventory.
