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
3. The workload ResourceSet deploys the matching digest, a ClusterIP Service
   and a private Tailscale HTTPS Ingress for each PR. Each preview has one
   Rally pod, temporary storage, no Kubernetes token and no production
   credentials. Rebuilding interrupts playback. Check the deployed image
   against the PR head before testing.
4. Remove the label or close the PR to clean up. The Rally workflow also
   expires the label after 48 hours without activity on its hourly check.
   Allow several minutes for reconciliation. If cleanup stalls, check both
   providers and ResourceSets. Deleting a manifest from this Git tree does
   not prune it. Remove labels and verify cleanup before retiring the layer.

## Access

Use a PR head that includes Rally's `RALLY_AUTH_DISABLED` support. Older
images refuse to start on the network without credentials. Previews set
`RALLY_AUTH_DISABLED=true` and rely on [Tailscale ingress](../../README.md#private-tailscale-ingress)
for remote access. Review tailnet grants for `tag:k8s` on TCP 443. Keep
Funnel off. Any client that can reach the pod or Service directly can also
use Rally, including the video API and streams, without authentication.
Keep the flag out of production and production Access settings out of previews.

Replace 42 with the PR number. Wait for the operator to publish a hostname,
then open it over HTTPS on a permitted device connected to Tailscale.

```sh
kubectl config current-context
kubectl -n rally-preview get resourcesetinputproviders,resourcesets,deployments
kubectl -n rally-preview rollout status deployment/rally-pr-42
kubectl -n rally-preview get deployment rally-pr-42 -o jsonpath='{.spec.template.spec.containers[0].image}'
kubectl -n rally-preview get ingress rally-pr-42 -o jsonpath='{.status.loadBalancer.ingress[0].hostname}{"\n"}'
```

Verify the page opens without a password, import a video and seek during
playback. Check that the URL is unreachable off the tailnet. After removing
the label, verify that the Deployment, Service, Ingress, operator proxy and
tailnet device disappear. Keep the operator running during cleanup.
