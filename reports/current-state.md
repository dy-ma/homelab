# Current state

Last updated 2026-12-15. This is a public operational summary. Keep private
diagnostics, user reports and incident timelines in ignored local storage.

## Talos and Kubernetes

- The repository now has Talos patch directories and a Flux sync path at
  `kubernetes/clusters/homelab`. Infrastructure and app resource lists are
  intentionally empty. No cluster was provisioned or reconciled.
- Both Kustomize layers built offline. SOPS round trips with disposable age
  identities confirmed that each key decrypted only its own test data.
- The [laptop import](../docs/runbooks/cluster-secrets.md) is pending. Replace
  both invalid placeholders in `.sops.yaml` with distinct public recipients
  before importing secrets. Keep the Talos recovery identity off-cluster.

## Mac mini

- `dylmini` hosts native Jellyfin with VideoToolbox and the OrbStack Compose
  stacks. Media services bind to loopback and use Tailscale for remote access.
  See [media inventory](../inventory/media-services.yaml) for service mappings.
- Media01 holds Usenet downloads and media on one filesystem. The containers
  use a common mount at `/data/disk1` to preserve hard links and atomic moves.
  Private application state lives outside Git.
- The Jellyfin LaunchAgent checks the volume UUID and all three library paths
  every minute after login before starting the app. Jellyfin needs macOS
  permission to access removable volumes. Unload the watchdog before keeping
  Jellyfin stopped for maintenance.
- Seerr sends requests to Sonarr and Radarr. Prowlarr supplies Usenet results
  and SABnzbd handles downloads. The torrent client and VPN sidecar were
  retired in October. Leave historical data untouched.
- The last recorded recovery on 2026-11-28 restored the six media containers
  and SearXNG. The quick health check, media URLs and hard-link probe passed
  then. No live service changes were made during the December repo review.
- The December review validated the media Compose definition against the
  example environment, the inventory YAML, shell syntax and the watchdog plist.

## Operations

- Start with `scripts/homelab-status.sh --json` on the Mac mini. For media
  diagnostics follow the [runbook](../docs/runbooks/media-stack.md).
- Hermes runs `scripts/homelab-health-alert.sh` every three hours. Healthy
  checks are silent. Alerts are notification-only. For gateway status over
  SSH use `launchctl print gui/$(id -u)/ai.hermes.gateway`.
- Use the guarded `media-request` client for movie requests. Confirm the exact
  title and year before submitting. Keep API responses and raw URLs private.

## Open items

- The media policy check can count disabled Sonarr and Radarr indexers as
  active. Verify the enable flags before acting on this warning.
- Bound Docker and Tailscale calls in the quick health check so a stalled
  daemon cannot hang it.
- Test recovery of private application state, finish the private hardware
  inventory and verify the Hermes integration with local SearXNG.
