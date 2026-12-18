# Kubernetes

Flux reads the public repository over HTTPS every minute. The root
Kustomization on main uses `./kubernetes/clusters/homelab`. The cluster
holds no GitHub credentials. Review changes to main as cluster changes.

## Deployments

Add a component under `infrastructure/` or `apps/` and list its directory in
the corresponding parent kustomization.yaml. Build both layers offline with
`kubectl kustomize kubernetes/infrastructure` and `kubectl kustomize kubernetes/apps`.
An empty apps layer renders no resources. Applications wait for infrastructure
readiness. Pruning is disabled, so review removals separately.

Use the [SOPS runbook](../docs/runbooks/cluster-secrets.md) for encrypted
Kubernetes Secrets. Keep both private keys out of Git. Only the Kubernetes
identity goes into the cluster.

## Recovery

Verify the target context before running commands. From the repository root,
install the checked-in controllers first. On a fresh cluster, provision the
Kubernetes age identity from a protected local file before starting sync.

```sh
kubectl apply --server-side --field-manager=kustomize-controller -f kubernetes/clusters/homelab/flux-system/gotk-components.yaml
kubectl -n flux-system create secret generic sops-age --from-file=kubernetes.agekey="$HOME/.config/homelab/kubernetes.agekey"
kubectl apply --server-side --field-manager=kustomize-controller -f kubernetes/clusters/homelab/flux-system/gotk-sync.yaml
flux check
flux get kustomizations
```

Regenerate the controller manifest with a reviewed Flux CLI release using
`flux install --export`. Keep the GitRepository public HTTPS source without
a secret reference and the root sync path scoped to this tree.

## Metrics Server

Use the [shared Talos patch](../talos/patches/common/kubelet-serving.yaml)
on every node. Metrics Server verifies serving certificates against the
cluster CA using node IPs. The upstream APIService uses its default
self-signed endpoint for the separate aggregation connection.

Review pending serving certificate requests on new nodes, IP changes and
renewals. Run `kubectl get csr` and examine each request individually.
Verify the signer is `kubernetes.io/kubelet-serving`, the requesting node,
subject, DNS and IP names match inventory, and usages are limited to serving.
Approve only verified requests by exact name with `kubectl certificate approve`.
There is no automatic serving certificate approver.

Check `kubectl top nodes` and `kubectl top pods -A` after reconciliation.
