# Agent operating notes

Treat this repository as the homelab's operational source of truth.

- Read `reports/current-state.md` before investigating or changing the system.
- Never place credentials or tokens in Git; use referenced secret locations.
- Preserve manual changes until their purpose is understood.
- Prefer idempotent scripts and declarative configuration.
- Validate configuration before restarting services.
- Record material changes, verification results, and unresolved issues in
  `reports/current-state.md`.
- Store timestamped automated reports in `reports/history/`; these are local and
  ignored by Git unless intentionally promoted into documentation.
- Destructive storage, media-library, networking, or access-control actions
  require explicit user approval.
- Run `scripts/homelab-status.sh` for the quick cross-service summary before
  deeper service-specific investigation; use `--json` for agent parsing.
- For media-stack work, read `docs/runbooks/media-stack.md` and run
  `scripts/media-status.sh` before querying raw application APIs. Never print
  raw download URLs or API responses that may contain credentials.
- For movie requests, use `media-request search/show` to identify the exact
  title, year, director, and TMDB ID. Obtain user confirmation before running
  `media-request submit`; never improvise a direct Seerr/Radarr API write.
