# Miso on Lichess

This application is staged outside [the active apps list](../kustomization.yaml).
Building this directory renders a Deployment with a pending engine reference
and a required Secret reference. Do not apply it directly.

The init container copies the static Miso binary into a temporary volume.
The bridge mounts it read-only and launches a UCI process for each game.
Only the bridge container receives the bot token, but its child processes can
inherit it. Review both images before upgrading. No ingress, Service, API
permissions or persistent storage is required.

## Before enabling

The local engine test produced a legal opening move, then Miso repeated
White's move as Black. Keep the bot disabled until a release passes the
move sequence check and a full timed game.

1. Wait for a release of [Miso](https://github.com/paroxysmic/miso) with
   working move history, search and clock handling. Check anonymous pull
   access and inspect the release with
   `docker buildx imagetools inspect ghcr.io/paroxysmic/miso:<version>`.
   Replace `pending-release` in [deployment.yaml](deployment.yaml) with the
   release tag and multi-platform index digest, in the form
   `<version>@sha256:<digest>`. Check the index includes the worker architecture.
2. From the repository root, run `kubernetes/apps/miso/check-engine.sh`.
   For a local build, pass an image name as the first argument. Docker may
   need to pull images. The test containers have networking disabled and use
   a temporary test value for the bridge's token check. The test loads the
   bridge configuration and plays four plies through UCI. Also verify a full
   timed game locally, including Black's replies and clock use.
3. Use a dedicated Lichess BOT account and a token scoped to bot play.
   Prepare a v1 Secret named `miso-credentials` in namespace `miso` with a
   single `stringData.token` field **outside Git**. Follow the
   [SOPS runbook](../../../docs/runbooks/cluster-secrets.md) to encrypt and
   verify it as `kubernetes/apps/miso/credentials.sops.yaml`. Only add the
   verified ciphertext to [this resource list](kustomization.yaml).
4. Stop any other bridge using that account. Add `- miso` under `resources`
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

Check Flux readiness, the init container exit status and the bridge restart
count. Challenge the bot to a casual standard 3+2 game. Anyone can send a
matching challenge, including other bots. Confirm legal replies and clock
handling before enabling rated play. Watch CPU and memory in Grafana. The
bridge has no Prometheus endpoint configured.

[config.yml](config.yml) allows one game at a time. Automatic challenges and
pondering are off. To start seeking opponents after ten idle minutes, enable
`matchmaking.allow_matchmaking`. Outgoing `matchmaking.challenge_mode` and
incoming `challenge.modes` are independent. Keep pondering off until the
engine supports it.

Renovate checks both images in the Deployment. Review updates between games.
Changing the generated ConfigMap name triggers a replacement. Rotating the
Secret alone requires a separate pod restart. Recreate avoids overlapping
replicas during updates. The bridge gets SIGINT and up to eight minutes to
finish an active game. Longer games can be interrupted.

To pause, set `replicas: 0` in Git. To recover from a bad release, restore
the last working image pin and config. Removing the app from the parent
list alone leaves existing resources running because pruning is disabled.
