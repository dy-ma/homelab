# Rally previews

On an owner-authored PR from the Rally repository into main, add the
`preview` label. Only the Rally workflow builds the PR head. The cluster
uses the Deployment template from homelab main and receives no PR manifests.
Use only trusted code. Pods share the cluster network and can reach other
services. The restricted namespace and quota do not isolate network traffic.

1. The public GitHub provider polls every three minutes for up to three
   open labeled PRs. Keep at most three labeled to avoid displacing an
   existing preview. GitHub can still build additional labeled PRs.
2. The image ResourceSet creates a GHCR provider for each eligible PR. Only
   the exact `preview-<number>-<head-sha>` tag matches. GHCR is polled every
   minute. A failed build can leave the current PR without a running preview.
3. The workload ResourceSet deploys the matching digest. Each PR has one
   pod, temporary storage, no Kubernetes token and no production credentials.
   Rebuilding interrupts playback. Check the deployed image against the
   PR head before testing.
4. Remove the label or close the PR to clean up. The Rally workflow also
   expires the label after 48 hours without activity on its hourly check.
   Allow several minutes for reconciliation. If cleanup stalls, check both
   providers and ResourceSets. Deleting a manifest from this Git tree does
   not prune it. Remove labels and verify cleanup before retiring the layer.

## Verify

The current listener is on pod loopback. There is no DNS record, Ingress or
Service for previews. From a client with authorized Kubernetes API access,
replace 42 with the PR number and open http://127.0.0.1:4317 while forwarding.
Stop forwarding after testing. Local processes can also use the open port.

```sh
kubectl config current-context
kubectl -n rally-preview get resourcesetinputproviders,resourcesets,deployments
kubectl -n rally-preview rollout status deployment/rally-pr-42
kubectl -n rally-preview get deployment rally-pr-42 -o jsonpath='{.spec.template.spec.containers[0].image}'
kubectl -n rally-preview port-forward --address 127.0.0.1 deployment/rally-pr-42 4317:4317
```

Before exposing remote URLs, provision a dedicated preview Access application,
verified edge certificate and separate SOPS-managed audience. Follow the
[tunnel runbook](../../../docs/runbooks/cloudflare-tunnel.md). Keep production
Access credentials and the private SSO cookie domain out of previews.
