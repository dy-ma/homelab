# Miso on Lichess

Flux manages one bridge through [the apps layer](../kustomization.yaml) and
decrypts the bot credential in the cluster. Keep only one bridge connected
to the account. Miso plays one standard chess game at a time.

The bridge launches [uci-exporter](https://github.com/dy-ma/uci-exporter)
in proxy mode for each game. It removes `LICHESS_BOT_TOKEN` from the
environment before running the proxy and Miso. The proxy sends search
summaries through a Unix socket to a collector sidecar that stays up
across games. Both use the same executable on a read-only mount.

The [bridge entry point](miso_bridge.py) wraps lichess-bot's engine factory
in each worker. It reads the game's speed and starting clock before the
first move. It passes them to the proxy as `--game-type` and
`--time-control`. They stay fixed for the life of that proxy. Keep both
proxy and collector on the same binary. The v0.2.0 socket format is
incompatible with v0.1.0. Avoid game IDs, opponent names and changing
clock readings in labels.

On each new pod, init containers copy Miso and download the exporter from
GitHub Releases. The [installer](install-exporter.sh) checks the unsigned
Linux amd64 or arm64 binary against a pinned SHA-256. An unavailable or
mismatched download blocks startup. No Service, Ingress, Kubernetes API
permissions or persistent storage is required.

Keep `ndots: 1` on the pod so the installer and bridge resolve GitHub and
Lichess directly. If the installer reports a bad address, check the pod's
DNS options and external name resolution before changing the image pins.

## Release and credential checks

1. Check anonymous pull access and inspect the [Miso release](https://github.com/paroxysmic/miso/releases) with
   `docker buildx imagetools inspect ghcr.io/paroxysmic/miso:<version>`.
   Pin the image tag and multi-platform index digest in [deployment.yaml](deployment.yaml)
   as `<version>@sha256:<digest>`. Verify both worker architectures. Update
   `--version` in [config.yml](config.yml) to match the original UCI release
   tag in the same change. For example, image tag `1` corresponds to `v1`.
2. From the repository root, run `kubernetes/apps/miso/check-engine.sh`.
   For a local build, pass an image name as the first argument. Docker
   pulls missing images and the installer downloads the exporter. With
   external networking disabled and a temporary test token, the bridge
   plays four plies each for two blitz clocks, rapid and correspondence.
   The test checks for separate counters on `/metrics`. Rerun it on bridge
   upgrades because the entry point uses the Python engine factory.
   Also verify a full 3+2 game locally with move history and both clocks.
   The [exporter benchmarks](https://github.com/dy-ma/uci-exporter/blob/v0.1.0/docs/release-validation.md)
   found increased latency under CPU throttling. Keep CPU headroom for
   the proxy during search.
3. Use a dedicated Lichess BOT account and a token scoped to bot play.
   Prepare a v1 Secret named `miso-credentials` in namespace `miso` with a
   single `stringData.token` field **outside Git**. Follow the
   [SOPS runbook](../../../docs/runbooks/cluster-secrets.md) to encrypt and
   verify it at an unused path before replacing the encrypted
   `kubernetes/apps/miso/credentials.sops.yaml` during rotation.
4. Confirm the monitoring stack and PodMonitor CRD are ready. Run the
   checks below before merging to main. Flux will reconcile the bot.

```sh
kubectl kustomize kubernetes/apps/miso >/dev/null
kubectl kustomize kubernetes/apps >/dev/null
kubectl kustomize kubernetes/infrastructure >/dev/null
git diff --cached --check
git diff --cached --no-ext-diff | gitleaks stdin --redact --no-banner
```

## Matchmaking and challenges

After 15 idle minutes the bridge randomly chooses rated **3+2 blitz** or
**10+5 rapid** and looks for an online bot rated 1200–2500 in that pool.
Keep the two clocks in separate configurations in [config.yml](config.yml)
because the bridge picks the base and increment independently. The idle
delay helps pace bot games against the daily limit. Matchmaking continues
until disabled.

Check each rating and game count separately on Lichess. Once both ratings
settle, consider replacing the fixed range with `opponent_rating_difference`
to seek closer opponents. To stop sending challenges, set
`matchmaking.allow_matchmaking` to `false` in Git.

Incoming challenges are controlled independently by `challenge`. Humans
and bots can offer casual or rated blitz and rapid with 3–10 minutes per
side and 0–5 seconds of increment. This includes 3+2 and 10+0. Keep
pondering off until the engine supports it.

## Monitoring and updates

Check Flux readiness, both installers and the bridge and collector restart
counts. Confirm the bot is online and check for an active game before
rolling out changes. A casual standard 3+2 challenge can test clock handling.

In Grafana, open **Services → UCI**. The first row follows the selected
engine's Lichess account across releases. Click **Lichess · miso_bot**
beside **Services** or click the status value to open the profile in a new tab.
**Playing** means an active game, **Idle** means online between games and
**Offline** means Lichess reports the bot offline. **Unknown** means the
lookup or scrape is unavailable. Game counts are lifetime totals across all
time controls. Blitz and rapid show **Unrated** until the first rated game
in each pool. A question mark indicates a provisional rating.

The [Lichess exporter](lichess-exporter.yaml) runs separately so it can
observe a stopped bot. Set its pod label `engine` to the bridge's `--engine`
value and `lichess_account` to the lowercase Lichess username. The exporter
reads the username from that label. The PodMonitor copies both labels to
Prometheus so Grafana can find the profile even when a lookup fails.
The exporter reads the public status and profile APIs about
every 30 seconds without a token. Allow about a minute for polling, scraping
and dashboard refresh. Very short games can fall between polls. On HTTP 429
the exporter waits 90 seconds. Check `up{namespace="miso",endpoint="lichess-metrics"}`
and `lichess_lookup_success{namespace="miso"}` for both status and profile.
Run `python3 -B kubernetes/apps/miso/test_lichess_exporter.py` from the
repository root to test the collector offline.

For engine searches, select `miso` under **Engine**.
**Version** lists releases of that engine observed in the selected time
range. Choose one or more releases or leave **All** selected.
**Game type** selects one or more Lichess speeds. **Time control** lists
the starting clocks for those speeds. For example, select **blitz** to
compare all blitz games or add **3+2** for three minutes plus two seconds
per move. A base that isn't a whole minute uses seconds, such as `90s+2`.
Correspondence and unlimited games appear under **correspondence** with
`no-clock`. Both filters default to **All**, which includes historical
searches without these labels. Selecting a specific type or clock excludes
those older searches. Version, game type and clock do not filter account
stats. Container panels always show the Miso deployment.

**Mean clock at search start** compares the time left for the engine and
its opponent, as sent by the bridge. **Searches with 10 s or less** shows
the fraction of completed clocked searches that started with at most
ten seconds on the moving side's clock. Both panels use rolling windows.
They cannot reconstruct individual moves. A fixed `movetime` request
appears as **Requested** on the thinking time panel. If the bridge
supplies only a move budget, that search contributes no clock sample.

**Aggregation window** controls rolling search averages, activity and CPU
rates. **Auto** scales with the time range and uses at least two minutes.
The one-minute option can show gaps if a scrape is missed. Each point can
include several moves. UCI search counters reset with the collector.

To compare releases, choose a time range with searches from both versions.
The comparison uses the full time range regardless of the aggregation
window. It uses counter increases between scrapes, so the first search
before a new series is scraped can be missed. Nodes per second uses the
engine's reported time. Observed thinking time includes the whole search
through the proxy, including work after the last reported depth.

The [PodMonitor](pod-monitor.yaml) scrapes the pod on port 9090 using the
stack's `no-auth` scrape class. In Prometheus, check
`up{namespace="miso",endpoint="uci-metrics"}` is 1. The endpoint is empty
until the first search. After a move, verify the labels with
`sum by (engine, version, game_type, time_control) (uci_searches_total{namespace="miso",outcome="completed"})`.
Delivery is best effort. A collector restart resets counters and may lose
summaries while the proxy continues playing.

Renovate checks container images. Update the exporter version and both
checksums together in the installer and rerun the checks between games.
Changing the generated ConfigMap name triggers a replacement. Rotating the
Secret alone requires a separate pod restart. Recreate avoids overlapping
replicas during updates. The bridge gets SIGINT and up to eight minutes to
finish an active game. Longer games can be interrupted.

To pause play, set `replicas: 0` in [deployment.yaml](deployment.yaml).
To recover from a bad release, restore the last working image pin and config.
Removing the app from the parent list alone leaves existing resources
running because pruning is disabled.
