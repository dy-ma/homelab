# Kubernetes changes

- Read [the layout](README.md) and the [secret runbook](../docs/runbooks/cluster-secrets.md).
- Keep Flux scoped to this tree. Leave generated `flux-system/` files to Flux.
  Keep application and infrastructure resources in their respective lists.
- Use SOPS for Secret payloads. Never put credentials in Helm values, ConfigMaps,
  annotations or Kustomize generators. The Talos private key stays off-cluster.
- Build affected Kustomize layers offline before committing. An offline change
  does not require cluster access. Verify context before any live operation.
