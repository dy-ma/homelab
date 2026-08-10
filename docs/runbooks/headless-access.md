# Headless access readiness

`dylmini` must remain administrable without a local macOS desktop session.
Tailscale therefore runs as a root Homebrew system service, not as a per-user
LaunchAgent that starts only after `dyma` logs in.

## Configure Tailscale

From the repository root, run:

```sh
./hosts/dylmini/scripts/configure-tailscale-system-service.sh
```

The script installs the formula from `hosts/dylmini/Brewfile` if necessary,
loads `homebrew.mxcl.tailscale` in launchd's system domain, and verifies that
the daemon is loaded. It is safe to run again.

The script deliberately does not store or perform interactive Tailscale
authentication. Tailscale node keys and state remain under the system-managed
state directory and must never be committed. If this is a replacement host,
authenticate it separately after loading the service:

```sh
sudo tailscale up --ssh
```

## Verify before moving the host

Confirm the root service:

```sh
sudo launchctl print system/homebrew.mxcl.tailscale
sudo brew services info tailscale
tailscale status
```

Then perform both tests from another tailnet device:

1. Log out of macOS and verify `tailscale ping dylmini` and
   `tailscale ssh dyma@dylmini` while the login window is displayed.
2. Reboot without logging in, wait for networking to initialize, and repeat
both commands.

## Configure Codex Remote Control

The graphical Codex app belongs to a logged-in macOS desktop session. Headless
Remote Control instead uses the official managed standalone CLI and its
app-server daemon. The desktop app is optional and must not be the only remote
control process.

Install the official standalone CLI if it is not already present:

```sh
curl -fsSL https://chatgpt.com/codex/install.sh | sh
```

Then install the host's boot job:

```sh
./hosts/dylmini/scripts/configure-codex-remote-control.sh
```

The script bootstraps Codex's managed daemon with Remote Control enabled and
installs `com.dyma.codex-remote-control` in launchd's system domain. The job
runs as `dyma` at boot, invokes the stable managed CLI path, and exits after
starting Codex's own daemon. It is intentionally not a Homebrew service.

Verify the boot job and managed daemon:

```sh
sudo launchctl print system/com.dyma.codex-remote-control
~/.local/bin/codex app-server daemon version
~/.local/bin/codex remote-control start --json
```

The launchd job is one-shot, so launchd may report that the job itself is not
currently running after a successful start. The Codex commands above are the
authoritative checks for the long-running managed daemon and control-plane
connection.

The Codex desktop app and standalone daemon can contend for the same Remote
Control identity. Treat the standalone daemon as the authoritative headless
endpoint. A `409 Remote app server already online` message while the desktop
app owns the connection should resolve after the desktop session closes.

## FileVault boundary

A root LaunchDaemon can start at the normal macOS login window, but it cannot
start while FileVault is waiting in the preboot environment for the system disk
to be unlocked. If FileVault remains enabled, JetKVM is the independent recovery
path after a cold boot or power outage.

JetKVM must be tested at the FileVault screen and must have network and UPS
power independent of `dylmini`. Do not expose its management interface through
unrestricted router port forwarding.

## What is stored in Git

- Required Homebrew package: `hosts/dylmini/Brewfile`
- Checked-in launchd definitions under `hosts/dylmini/launchd/`
- Idempotent system-service setup under `hosts/dylmini/scripts/`
- Verification and recovery procedure: this runbook

Generated daemon state, Codex and Tailscale credentials, node keys, login
identities, and control-plane state are machine state and are not stored in Git.
