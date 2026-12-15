# Talos changes

- Read [the Talos layout](README.md) and the [secret runbook](../docs/runbooks/cluster-secrets.md).
- A secrets import is offline. Preserve existing cluster identity. Never
  regenerate a cluster CA or bootstrap, apply, upgrade, reset or wipe a node
  as part of an import.
- Only non-sensitive patches and SOPS-encrypted bundles belong here. Never
  include raw machine configs, client credentials or rendered output in Git,
  reports or terminal output.
