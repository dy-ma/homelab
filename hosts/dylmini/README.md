# dylmini

Host-specific configuration for the Mac mini that runs the homelab.

- `Brewfile` contains native server packages and applications.
- `launchd/` contains checked-in launch agents and daemons.
- `scripts/` contains idempotent host configuration that cannot be expressed
  safely in a Brewfile alone.

Install the host bundle without upgrading existing packages:

```sh
brew bundle --no-upgrade --file=hosts/dylmini/Brewfile
```

The portable developer bundle remains at the repository root and is installed
by `scripts/bootstrap-mac.sh`.

Configure Tailscale to start before user login:

```sh
./hosts/dylmini/scripts/configure-tailscale-system-service.sh
```

Configure native Jellyfin to start after login only when the expected Media01
volume and library paths are available:

```sh
./hosts/dylmini/scripts/configure-jellyfin-watchdog.sh
```

Configure the managed Codex Remote Control daemon to start at boot:

```sh
./hosts/dylmini/scripts/configure-codex-remote-control.sh
```

See `docs/runbooks/headless-access.md` for verification and the FileVault
recovery boundary.
