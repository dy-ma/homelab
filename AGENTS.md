# Agent operating notes

This is a public repository. Keep personal information, private incident notes,
device details and raw logs in ignored local storage such as `reports/history/`.
Publish only a sanitized operational summary.

## Cluster and laptop work

- Read the applicable [Talos](talos/AGENTS.md) or [Kubernetes](kubernetes/AGENTS.md)
  instructions and [offline import runbook](docs/runbooks/cluster-secrets.md).
- Never print secret values, add unencrypted inputs to Git or stage the whole
  checkout during an import. Only verified SOPS ciphertext and public age
  recipients may be committed for cluster secrets. Keep private identities
  outside the repository. Base64 alone is public.
- Skip Mac bootstrap, service diagnostics and live cluster operations for an
  offline import. Keep Flux resources under `kubernetes/`.

## General operations

- Read `reports/current-state.md` before investigating or changing the system.
- Keep Mac credentials outside Git and reference their locations.
- Preserve manual changes until their purpose is understood.
- Prefer idempotent scripts and declarative configuration.
- Validate configuration before restarting services.
- Record material changes, verification results, and unresolved issues in
  `reports/current-state.md`.
- Store timestamped automated reports in `reports/history/`; these are local and
  ignored by Git unless intentionally promoted into documentation.
- Destructive storage, media-library, networking, or access-control actions
  require explicit user approval.
- On `dylmini`, run `scripts/homelab-status.sh` for the quick cross-service summary before
  deeper service-specific investigation; use `--json` for agent parsing.
- For media-stack work, read `docs/runbooks/media-stack.md` and run
  `scripts/media-status.sh` before querying raw application APIs. Never print
  raw download URLs or API responses that may contain credentials.
- For movie requests, use `media-request search/show` to identify the exact
  title, year, director, and TMDB ID. Obtain user confirmation before running
  `media-request submit`; never improvise a direct Seerr/Radarr API write.
