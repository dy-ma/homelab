# Miso on Lichess

This application is staged outside [the active apps list](../kustomization.yaml).
Building this directory renders a Deployment with a pending engine reference
and a required Secret reference. Do not apply it directly.

The bridge launches [uci-exporter](https://github.com/dy-ma/uci-exporter)
in proxy mode for each game. It removes `LICHESS_BOT_TOKEN` from the
environment before running the proxy and Miso. The proxy sends search
summaries through a Unix socket to a collector sidecar that stays up
across games. Both use the same executable on a read-only mount.

On each new pod, init containers copy Miso and download the exporter from
GitHub Releases. The [installer](install-exporter.sh) checks the unsigned
Linux amd64 or arm64 binary against a pinned SHA-256. An unavailable or
mismatched download blocks startup. No Service, Ingress, Kubernetes API
permissions or persistent storage is required.

## Before enabling

1. Wait for a release of [Miso](https://github.com/paroxysmic/miso) with
   working move history, search and clock handling. Check anonymous pull
   access and inspect the release with
   `docker buildx imagetools inspect ghcr.io/paroxysmic/miso:<version>`.
   Replace `pending-release` in [deployment.yaml](deployment.yaml) with the
   release tag and multi-platform index digest, in the form
   `<version>@sha256:<digest>`. Check the index includes the worker architecture.
2. From the repository root, run `kubernetes/apps/miso/check-engine.sh`.
   For a local build, pass an image name as the first argument. Docker
   pulls missing images and the installer downloads the exporter. With
   external networking disabled and a temporary test token, the bridge
   plays four plies through the proxy and the test checks `/metrics`.
   Also verify a full 3+2 game locally with move history and both clocks.
   The [exporter benchmarks](https://github.com/dy-ma/uci-exporter/blob/v0.1.0/docs/release-validation.md)
   found increased latency under CPU throttling. Keep CPU headroom for
   the proxy during search.
3. Use a dedicated Lichess BOT account and a token scoped to bot play.
   Prepare a v1 Secret named `miso-credentials` in namespace `miso` with a
   single `stringData.token` field **outside Git**. Follow the
   [SOPS runbook](../../../docs/runbooks/cluster-secrets.md) to encrypt and
   verify it as `kubernetes/apps/miso/credentials.sops.yaml`. Only add the
   verified ciphertext to [this resource list](kustomization.yaml).
4. Confirm the monitoring stack and PodMonitor CRD are ready. Stop any
   other bridge using that account. Add `- miso` under `resources`
   in [the parent list](../kustomization.yaml) in the activation change.
   Run the checks below before merging to main. Flux will start the bot.

```sh
kubectl kustomize kubernetes/apps/miso >/dev/null
kubectl kustomize kubernetes/apps >/dev/null
kubectl kustomize kubernetes/infrastructure >/dev/null
git diff --cached --check
git diff --cached --no-ext-diff | gitleaks stdin --redact --no-banner
```

## First game and updates

Check Flux readiness, both installers and the bridge and collector restart
counts. Challenge the bot to a casual standard 3+2 game. Anyone can send a
matching challenge, including other bots. Confirm legal replies and clock
handling before enabling rated play. Watch CPU and memory in Grafana.

The [PodMonitor](pod-monitor.yaml) scrapes the pod on port 9090 using the
stack's `no-auth` scrape class. In Prometheus, check
`up{namespace="miso",endpoint="uci-metrics"}` is 1. The endpoint is empty
until the first search. Check `uci_searches_total{engine="miso",outcome="completed"}`
and `uci_search_nodes_total{engine="miso"}` after a move. Delivery is best
effort. A collector restart resets counters and may lose summaries while
the proxy continues playing.

[config.yml](config.yml) allows one game at a time. Automatic challenges and
pondering are off. To start seeking opponents after ten idle minutes, enable
`matchmaking.allow_matchmaking`. Outgoing `matchmaking.challenge_mode` and
incoming `challenge.modes` are independent. Keep pondering off until the
engine supports it.

Renovate checks container images. Update the exporter version and both
checksums together in the installer and rerun the checks between games.
Changing the generated ConfigMap name triggers a replacement. Rotating the
Secret alone requires a separate pod restart. Recreate avoids overlapping
replicas during updates. The bridge gets SIGINT and up to eight minutes to
finish an active game. Longer games can be interrupted.

To pause, set `replicas: 0` in Git. To recover from a bad release, restore
the last working image pin and config. Removing the app from the parent
list alone leaves existing resources running because pruning is disabled.
