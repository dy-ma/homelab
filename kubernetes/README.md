# Kubernetes

Flux reads the public repository over HTTPS every minute. The root
Kustomization on main uses `./kubernetes/clusters/homelab`. Flux needs
no GitHub credentials. The separate Renovate job uses its own GitHub App.
Review changes to main as cluster changes.

## Deployments

Add a component under `infrastructure/` or `apps/` and list its directory in
the corresponding parent kustomization.yaml. Build both layers offline with
`kubectl kustomize kubernetes/infrastructure` and `kubectl kustomize kubernetes/apps`.
An empty apps layer renders no resources. Applications wait for infrastructure
readiness. Pruning is disabled, so review removals separately.

Use the [SOPS runbook](../docs/runbooks/cluster-secrets.md) for encrypted
Kubernetes Secrets. Keep both private keys out of Git. Only the Kubernetes
identity goes into the cluster.

## Miso

The [Miso runbook](apps/miso/) covers engine checks, UCI search metrics,
the Lichess bot credential and activation. The app and its PodMonitor stay
outside the active Flux resource list until the release and account are ready.

## Rockchip NPU

The [device plugin](infrastructure/rockchip-npu/daemonset.yaml) runs on
ARM64 workers with the Talos `rockchip-rknn` extension label. Keep the
[board overlay and driver](../talos/schematics/) in future Talos images.
Each worker exposes one accelerator shared by its three hardware cores.
The plugin mounts only that character device and the kubelet registration
directory. Treat changes to its image and mounts as node-level changes.

Request the device under the inference container. Kubernetes assigns the
device and schedules the pod on an eligible node. No privileged container
or application host mount is needed.

```yaml
resources:
  limits:
    devic.es/rockchip-npu: 1
```

Use a Rocket-compatible runtime such as Mesa Teflon. Check
`kubectl -n kube-system rollout status daemonset/rockchip-npu` and the
allocatable count on each worker. A missing character device can block
the plugin before it starts. Verify the Talos driver first. To retire
the plugin, move consumers off it before removing the manifests. Flux
pruning is disabled, so remove the live DaemonSet separately.

## Flux Operator

The [operator layer](infrastructure/flux-operator/) installs the ResourceSet
APIs through an OCI Helm release. Bootstrap and upgrades of the existing Flux
controllers stay with the checked-in manifests. Leave FluxInstance absent.
The UI and chart's cluster-admin and aggregated role bindings are disabled.

The [operator role](infrastructure/flux-operator/rbac.yaml) watches Flux
objects and writes its report and offline entitlement in flux-system. The
ResourceSet metadata watches require cluster-wide list/watch on Secrets and
ConfigMaps. Kubernetes also permits reading their contents with those verbs.
Treat the controller as trusted and review its image and RBAC on upgrade.
Give each ResourceSet a dedicated namespaced service account and grant the
operator impersonation of only that account in that namespace.

After bootstrap, wait for the flux-operator Kustomization before applying
ResourceSets. Check the release and both APIs after each upgrade.

```sh
kubectl config current-context
flux get helmrelease flux-operator -n flux-system
kubectl -n flux-system rollout status deployment/flux-operator
kubectl get crd resourcesets.fluxcd.controlplane.io resourcesetinputproviders.fluxcd.controlplane.io
```

The [Rally preview layer](apps/rally-preview/) depends on this release and
uses the `preview` PR label to opt into short-lived, digest-pinned deployments.

## Private Tailscale ingress

The [Tailscale Operator](infrastructure/networking/tailscale/) has a separate
Flux layer. It watches Ingresses and Services cluster-wide. Only trusted
maintainers should be able to create routes. The API server proxy and
impersonation are disabled. Use standalone HTTP Ingresses with
`ingressClassName: tailscale` and a ClusterIP backend. The namespace enforces
baseline pod security and excludes privileged kernel-mode proxies.
Keep Funnel off. Production routes continue to use Traefik and Cloudflare.

For [installation or recovery](https://tailscale.com/docs/kubernetes-operator/install-operator),
enable MagicDNS and HTTPS in the tailnet. Define `tag:k8s-operator` as an
owner of `tag:k8s`. Give a dedicated OAuth client tagged `tag:k8s-operator`
write access to General/Services, Devices/Core and Keys/Auth Keys. Review
existing grants, including broad defaults, before allowing testers to reach
`tag:k8s` on TCP 443. Tag ownership alone does not restrict connections.
Certificate names are public in Certificate Transparency logs. Choose
non-sensitive names and keep the actual tailnet suffix out of Git.

Use the [SOPS runbook](../docs/runbooks/cluster-secrets.md) with the Kubernetes
recipient to store the client in `oauth.sops.yaml` as the `operator-oauth`
Secret in `tailscale`, using keys `client_id` and `client_secret`. Keep Helm
values credential-free. For rotation, change the operator pod template
annotation in the same commit to trigger a restart. Verify the new client
can provision an ingress before retiring the old client.

```sh
kubectl config current-context
flux get kustomization tailscale
flux get helmrelease tailscale-operator -n tailscale
kubectl -n tailscale rollout status deployment/operator
kubectl get ingressclass tailscale
```

Confirm the operator is connected in the Tailscale admin console. For a
private route, use the full hostname from the Ingress status on an authorized
tailnet device. Test HTTPS and application authentication separately.
Remove retired Ingresses while the operator is running, then verify proxy
and tailnet device cleanup. Flux pruning is disabled. Removing the layer
from Git alone leaves the installation running.

## Kubernetes MCP

The [homelab MCP deployment](apps/kubernetes-mcp/) runs Kubernetes MCP,
Grafana MCP, agentgateway and one outbound [OpenAI Secure MCP Tunnel](https://developers.openai.com/api/docs/guides/secure-mcp-tunnels).
The tunnel's main channel reaches the [gateway](apps/kubernetes-mcp/gateway.yaml)
on pod loopback. All callers have the same read access to both systems.
Restrict the tunnel and plugin to trusted users. There is no MCP Service or
Ingress. Each backend mounts its own credential. Only the tunnel client
receives the tunnel ID and runtime key. The gateway receives neither.

For direct testing on a trusted machine, keep this command running only
while using the endpoint. Any local process can use the forwarded port.

```sh
kubectl config current-context
kubectl -n kubernetes-mcp port-forward --address 127.0.0.1 deployment/kubernetes-mcp 8082:8082
```

Connect an MCP client to `http://127.0.0.1:8082/mcp`. Use this exact host
and port because Grafana MCP checks the forwarded Host header. Use
`resources_list` for Nodes, workloads and Flux readiness, `pods_list`
or `pods_list_in_namespace` for pod state, `events_list` for warnings,
and `nodes_top` or `pods_top` for CPU and memory. Stop forwarding with
Ctrl+C. Port forwarding requires separate permissions from the caller.

Kubernetes MCP uses its own projected service account token. Review the
[role](apps/kubernetes-mcp/rbac.yaml) and [tool list](apps/kubernetes-mcp/config.toml)
together on upgrades. Kubernetes list access can return full specs, and
events may contain private data. Treat results as untrusted input. Keep
Secrets, pod logs, exec, node proxy and writes out of the role. Check
the six Kubernetes tools and denied permissions again after updates.

Grafana MCP uses verified HTTPS through the private ingress, with the
same host alias pattern as Grafana's login flow. The apps layer reads
`INGRESS_IP` from the existing LAN substitution Secret. A dedicated Viewer
token, read-only server mode and gateway allowlist limit the nine Grafana
tools to dashboard lookup, links, data source discovery and Prometheus
queries. Keep tool names unique. After an update, refresh the existing
ChatGPT plugin and verify `nodes_top`, `search_dashboards` and a range
query for `count(up == 1)` on the same connection.

### Grafana MCP recovery

Grafana keeps SQLite on ephemeral storage. After pod replacement, the
[recovery CronJob](infrastructure/monitoring/kube-prometheus/grafana-mcp-viewer/)
checks access every five minutes. It uses verified HTTPS and reads the
mounted Grafana admin credentials only if the Viewer token is absent or
returns 401. If `homelab-mcp` is missing, the job waits for at least one
dashboard before creating the account. An empty catalog defers recovery
to the next run because Grafana omits dashboard read permissions until
provisioning starts. The job verifies the new token's read and query
permissions before updating the Secret. Allow another minute or two for propagation.
Grafana MCP rereads the file on each request. No tunnel change is needed.

The [apps layer](apps/kubernetes-mcp/grafana-viewer.yaml) uses Flux
`IfNotPresent` to keep the existing Secret on upgrade and create an empty
Secret on fresh installs. The monitoring job can get and patch only
`kubernetes-mcp/grafana-mcp-viewer`. Keep the old encrypted Viewer file
out of the resource list. Its token becomes stale after a database reset.
The former manual provisioning script does not update the runtime Secret.

After both Flux layers reconcile, verify the intended context and check
`kubectl -n monitoring get cronjob grafana-mcp-viewer` and recent Jobs.
After the next planned Grafana replacement, verify `search_dashboards`
and a Prometheus range query for `count(up == 1)` through the existing
connection. Check a fresh Authelia sign-in and the expected Grafana role.

If a Job fails, check its status and sanitized error privately. A matching
account with an invalid token, unexpected permissions or an interrupted
issuance requires operator review. Never print Secret data. To pause
recovery or intentionally withdraw access, set the CronJob's `spec.suspend`
to true in Git and wait for active Jobs to finish before revocation.
Deleting the account alone triggers recovery. With explicit approval,
resolve a partial issuance by removing only the confirmed orphaned MCP
account and resuming the job. To roll back automation, keep it suspended
and retain the working runtime Secret. Flux pruning is off, so reverting
Git alone can leave the job active and restore stale credentials.

### Tunnel health

To check the tunnel, forward local port 18081 to pod port 8081 using
the same command with `18081:8081`. Check `/readyz` and inspect
`/health/control-plane` locally for recent successful polls. Verify tool
discovery and a node query from the linked ChatGPT workspace separately.
Keep health details private. The tunnel requires outbound HTTPS and a
runtime key with Tunnels Read and Use. To rotate it, re-encrypt the
Secret using the [SOPS runbook](../docs/runbooks/cluster-secrets.md)
and change a pod template annotation in the same commit to reload the
environment. Confirm polling before revoking the previous key. To cut
off access immediately revoke the dedicated key in Platform settings.

## Dependency updates

[Renovate](apps/renovate/) checks this repository every six hours at
00:17, 06:17, 12:17 and 18:17 UTC when enabled. The [policy](../renovate.json)
limits it to application and infrastructure manifests and the single
[CoreDNS control-plane patch](../talos/patches/controlplane/coredns.yaml).
The generated Flux controllers, other Talos files, encrypted inputs and
commit-pinned storage provisioner are outside the update scope.
Keep Authelia's server and init image in sync.
The monitoring chart has a dedicated match for its templated HelmRelease.

Use the GitHub Dependency Dashboard issue to request major update PRs.
Patch and minor updates can open automatically, with at most three concurrent
PRs. Automerge is disabled. Check release notes, chart and CRD changes and
rendered manifests before merging. Then check Flux readiness and application
health. A successful Renovate run says nothing about rollout health.

Routine updates with release timestamps wait at least three days. Unknown
timestamps are allowed so unsupported registries stay visible. Renovate
vulnerability alerts bypass the delay, but depend on supported GitHub alerts
and App permissions. Never assume an urgent chart or image fix will be
recognized. For an affected deployment, open a targeted PR immediately,
check the upstream advisory and rendered diff, then verify the running image
and its next scan. No automatic merge or direct remediation is enabled.

The [read-only workflow](../.github/workflows/validate.yaml) runs on PRs
to main and relevant pushes. It builds the active Flux layers, renders Helm
charts with synthetic addresses and a dummy storage hostname, and checks
native Kubernetes schemas and the OpenAPI schemas from served CRDs. The PR
job summary lists resource and field changes. Secret bodies are omitted.
Review chart hooks, CRD changes, security permissions and upstream migration
notes separately. This check uses no cluster credentials, performs no admission
or runtime testing, and only flags selected deprecated APIs. Request a focused
Codex review on high-risk changes when GitHub code review is enabled.

Run `python3 scripts/validate-cluster.py` from the root with the workflow's
Python, PyYAML, kubectl, Helm and kubeconform versions. Set `COMPARE_BASE` to
a separate local checkout for a comparison. Use a disposable runner for
untrusted changes. Chart and schema downloads require internet access.

The GitHub App is installed only on this repository. No webhook, callback,
client secret or Kubernetes API token is needed. Only the init container
mounts the SOPS-managed App key. It requests a repository-scoped installation
token for the main container through an in-memory volume. For key rotation,
generate a replacement on the same App and follow the [SOPS runbook](../docs/runbooks/cluster-secrets.md)
with the existing Secret name and keys. Verify a run before revoking the old key.

To pause scheduled runs, set `spec.suspend` to true on the CronJob in Git.
For a preview, check the cluster context and run the following while no
other job is active. This adds dry-run mode before creating the Job.

```sh
kubectl -n renovate create job --from=cronjob/renovate "preview-$(date +%s)" --dry-run=client -o json |
  jq '(.spec.template.spec.containers[] | select(.name=="renovate").env) |=
    (map(select(.name!="RENOVATE_DRY_RUN")) + [{"name":"RENOVATE_DRY_RUN","value":"full"}])' |
  kubectl -n renovate create -f -
```

Check the installation scope, job status and issue permissions if updates
stop. Never log credentials.

### CoreDNS updates

Talos supplies CoreDNS at bootstrap. Renovate tracks the image tag and
multi-platform digest in the control-plane patch. Merging a PR updates the
recovery input only. Flux does not deploy this patch.

1. Review the release and verify the digest covers all node architectures.
   Confirm the Talos and Kubernetes contexts, the current image and both
   ready replicas. Test service discovery and external DNS before changing it.
2. With rollout approval, preview the patch on each control-plane node with
   `talosctl -n "$NODE" patch mc --mode=no-reboot --dry-run --patch @talos/patches/controlplane/coredns.yaml`.
   Keep the preview private. If only the expected image changes, repeat
   without `--dry-run`. Include the patch when provisioning a control plane.
3. Talos skips existing bootstrap resources. For the running cluster, select
   only the `kube-system/coredns` Deployment from the updated Talos
   `11-core-dns` manifest. Preserve its live `config.k8s.io/owning-inventory`
   annotation. Preview with `kubectl apply --server-side --field-manager=talos
   --dry-run=server` and confirm only the image changes. Apply that Deployment
   without the dry-run flag. Stop on conflicts or unrelated differences.
4. Run `kubectl -n kube-system rollout status deployment/coredns`. Check
   both ready pods' image IDs, test internal and external resolution through
   each pod and the service, then check the new Trivy report by digest.
   To roll back, repeat with the previous pin and revert the Git change.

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

## Private ingress and DNS

MetalLB advertises the private ingress address over Layer 2. The encrypted
LAN settings supply its address pool. Traefik waits for networking and a
Ready wildcard certificate before deploying. Use the explicit `traefik`
IngressClass and a single hostname label under `${LAB_DOMAIN}`. Flux reads
the suffix from the domain-only encrypted Secret. The apps layer uses Flux
post-build substitution, so escape expressions meant for a workload with
`$${VAR}` (two dollar signs). The wildcard does not cover the bare domain.

Traefik redirects HTTP to HTTPS and uses the default TLSStore in the
cert-manager namespace. The namespaced Issuer selects the wildcard only.
Keep the Cloudflare token in a password manager and provision it separately
in Kubernetes. The public repo contains no copy of that token. Restrict
DNS edit and zone read permissions to the intended Cloudflare zone.

For a fresh restore, create the cert-manager namespace from its manifest
before enabling sync, then populate the token Secret from a protected,
newline-free file outside the checkout using the verified context.

```sh
kubectl apply --server-side --field-manager=kustomize-controller -f kubernetes/infrastructure/cert-manager/namespace.yaml
kubectl -n cert-manager create secret generic cloudflare-api-token --from-file=api-token="${TOKEN_FILE:?Set a protected file path}"
```

For rotation, use a fresh token and pipe the same create command with
`--dry-run=client -o yaml` directly to `kubectl apply --server-side -f -`.
Avoid printing the manifest. Check `kubectl -n cert-manager get issuer,certificate`
and the certificate renewal time. Restore the token independently if the
cluster is rebuilt. Protect cluster backups and restrict write access to
the reconciled branch.

## Opt-in DNS filtering

[Blocky](apps/blocky/) serves DNS on TCP and UDP 53. Flux takes the first
address of the private `SERVICE_RANGE` (start-end format) for this Service.
Keep that address available to Blocky when restoring or changing the pool.
The two replicas forward allowed queries to Cloudflare over HTTPS. They
load HaGeZi Multi PRO and Threat Intelligence Feeds before serving and
refresh every six hours. Query logs and per-client metric labels are off.
Only the DNS ports are published. Keep port 53 private.

Check the context and test from the intended client network before changing
DNS. A successful test on the cluster LAN does not prove another Wi-Fi
network can reach it.

```sh
kubectl config current-context
kubectl -n blocky rollout status deployment/blocky
resolver=$(kubectl -n blocky get service blocky -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
dig @"${resolver:?No MetalLB address yet}" example.org A
dig @"$resolver" +tcp example.org A
dig @"$resolver" googleads.g.doubleclick.net A
```

Expect two successful answers and an NXDOMAIN for the ad host while it is
listed. Check **Services → Blocky** in Grafana for two healthy targets, both
lists and response counts. If the lists cannot load, check outbound DNS and
HTTPS from the cluster before restarting pods. A config change generates a
new ConfigMap and rolls the Deployment. Revert the change in Git to restore
the previous config.

For a trial, set just one device's Wi-Fi DNS to the Service IP. Other
resolvers, VPNs and browser-specific DNS can bypass the filter. Restore
automatic DNS on that network to end the trial or recover from a failure.
No router, CoreDNS, public DNS record or tunnel changes are required.

## Cloudflare Tunnel

The [tunnel runbook](../docs/runbooks/cloudflare-tunnel.md) covers the
two outbound connectors and the dedicated Traefik `tunnel` entry point.
The ordinary LAN entry points remain the defaults. Publishing an app
requires an explicit tunnel Ingress, Access policy, route and DNS record.

## Local storage

The default `local-nvme` StorageClass uses Rancher Local Path Provisioner.
Request a filesystem PVC with `ReadWriteOnce`. Binding waits for a consuming
pod, which must be eligible to run on the storage node. The controller uses
a dedicated subdirectory of the existing writable Talos kubelet mount at
`/var/lib/kubelet/local-path-provisioner`. No additional disk is required.

The encrypted node Secret supplies both the Kubernetes hostname selector
and the provisioner's only node path. On recovery, verify that the node name
and its `kubernetes.io/hostname` label match the intended disk owner. Keep
the provisioner namespace dedicated to its controller and host mount helpers.

Pod replacement preserves files while the claim exists. Deleting the claim
deletes its storage after it is released. There is no replication or enforced
per-claim quota. Set application retention limits and watch free space on
`/var`, which is shared with the system. A node reset can erase these files.

## Monitoring

The separate `monitoring` Flux Kustomization waits for the private ingress
and installs a pinned kube-prometheus-stack chart. The chart provisions
Grafana dashboards, Prometheus and Alertmanager data sources. Put additional
dashboards in labeled ConfigMaps in the monitoring namespace. Grafana UI
changes and Alertmanager silences are ephemeral. Only Grafana has an
ingress at `grafana.${LAB_DOMAIN}`.

The [Services folder](infrastructure/monitoring/kube-prometheus/dashboards/)
groups Traefik, Flux, cert-manager, MetalLB, Authelia and Trivy. PodMonitors use
internal ports. No metrics ingress is needed. The Flux readiness collector
lists and watches CustomResourceDefinitions and three Flux resource kinds.
Temporary dependency waits during reconciliation are normal.

MetalLB uses separate controller and speaker certificates issued by the
cert-manager release in the MetalLB namespace. The monitors trust their
CA and use the existing projected Prometheus token over verified HTTPS.
Check certificate readiness before rolling MetalLB. Plan CA rotation before
the ten-year root expires. After a CA change, reissue both leaf certificates
and verify all speaker and controller targets. Do not bypass verification.

For the initial Grafana login, use the admin account. On a trusted Mac,
copy its password directly to the clipboard and clear it after use.

```sh
kubectl --context=admin@homelab -n monitoring get secret grafana-admin -o jsonpath='{.data.admin-password}' | base64 -D | pbcopy
```

The encrypted admin Secret initializes the ephemeral Grafana database.
Rotate the Secret through SOPS and recreate the Grafana pod for rotation.
Keep the monitoring namespace dedicated to trusted workloads because Node
Exporter uses host mounts and host PID access.

Prometheus uses one local 20 GiB claim. Retention is 14 days or 15 GB,
whichever is reached first. Check node free space independently. Kubelet
scrapes verify the Kubernetes CA. Controller manager, scheduler, kube-proxy
and etcd metrics are omitted because their endpoints are unavailable to
cluster pods. Review CRD changes before chart upgrades.

```sh
flux get kustomizations
kubectl -n monitoring get pods,pvc,ingress
kubectl -n monitoring port-forward service/monitoring-kube-prometheus-prometheus 9090:9090
```

### Image vulnerability reports

The [Trivy layer](infrastructure/monitoring/trivy/) waits for monitoring.
It scans public workload images from registries and refreshes reports on
a 24-hour TTL. It omits unfixed findings. A fixed package version does
not guarantee an updated application image is available. Private images,
unavailable registries, platform differences and failed jobs can leave gaps.
An empty result alone does not establish a clean cluster.

The operator reads workload specs and manages VulnerabilityReports across
namespaces. Job writes, pod logs and Secret permissions stay in trivy-system.
Scan pods have no API token or host mounts. Keep the namespace dedicated.
On upgrades verify the post-rendered chart adds no cluster-wide Job writes,
Secret or log access, node proxy or aggregated viewer permissions.

Prometheus scrapes the operator with the no-auth scrape class. One grouped
critical alert fires after 15 minutes of fixable critical findings.
Follow **View in Grafana** in Discord or open **Services → Trivy**.
The tables default to Critical. Select High to investigate those findings.
Package fixes groups matching findings across workload revisions. Check
the image digest and desired ReplicaSet count in Workload reports before
upgrading. A scaled-down revision can still have a report and trigger the
alert. Confirm the running image and its next scan after an update.

The operator exports package details to the internal metrics endpoint.
The PodMonitor drops medium, low and unknown package details before
storage. Summary counts remain available for all severities. If affected
reports appear without package details, check `trivy_vulnerability_id`
in Explore and inspect the reports privately. Keep image names, CVEs and
report bodies out of Discord and public issues.

```sh
kubectl --context admin@homelab -n trivy-system get deployment,jobs
kubectl --context admin@homelab get vulnerabilityreports -A
```

In Grafana Explore, query `trivy_image_vulnerabilities{severity="Critical"} > 0`.
Confirm the target is up and reports are current before interpreting a recovery.

### Discord alerts

Alertmanager groups alerts by name, namespace and severity. Warnings and
critical alerts go to a dedicated Discord incoming webhook. It waits 30
seconds for initial grouping and sends changes at one-minute intervals.
Ongoing warnings repeat every 12 hours and critical alerts every four hours.
Resolved notifications are enabled. The chart's inhibition rules still
apply. Watchdog, InfoInhibitor and other severities are quiet.

The webhook can post to its channel. Restrict channel access. Alert messages
include the shared summary (up to 180 characters), counts, up to five
resource labels and a private Grafana link. Keep rule summaries safe to
share in Discord. Descriptions and runbook links stay on the alert.

Choose a dashboard with labels shared by the group. A single pod, workload,
volume claim or Kubernetes node can link directly to its dashboard. Several
pods can share a namespace view. Node exporter alerts use the nodes overview.
The cluster dashboard is the fallback. Check dashboard UIDs and variables
against the chart when upgrading.

For an app-specific dashboard, set the rule's `dashboard_url` annotation to
a Grafana path such as `/d/example/app?var-service=api`. A shared path or
URL on this Grafana host takes priority. Keep credentials out of links.
For triage, match the alert name, namespace and resource in Prometheus.
Read its `runbook_url` for upstream guidance and check the app's manifests
and README for local differences before changing anything.

No bot token or relay is required. For rotation, replace the SOPS-encrypted
Secret in the monitoring layer using the [secret runbook](../docs/runbooks/cluster-secrets.md).
Keep its name and the `url` data key. The operator mounts it as a file.
Never paste the URL into Helm values, command arguments or logs.

The webhook name and avatar are configured in Discord. Check active routes,
the configuration reload metric and Discord delivery and failure counters.
This receiver only delivers existing rules. It cannot report a full outage
of the cluster or its uplink.

## Homepage

The apps layer deploys Homepage at `home.${LAB_DOMAIN}` behind Traefik
ForwardAuth. Direct sign-ins at the Authelia portal default to this page.
The dashboard requires two factors and membership in `grafana-viewers`.
It shows monitoring data, so review that access before adding users.
Grafana retains its own OIDC client and the monitoring APIs remain internal.

Homepage lists standard Kubernetes Ingresses across all namespaces and
adds tiles for those that opt in. To publish a tile, add these annotations
under the Ingress metadata. See the [Authelia example](infrastructure/authelia/ingress.yaml)
for a custom destination, icon, order and HTTP health check.

```yaml
annotations:
  gethomepage.dev/enabled: "true"
  gethomepage.dev/name: Example
  gethomepage.dev/group: Shortcuts
  gethomepage.dev/external: "true"
```

The link defaults to the first Ingress host and path. Use `external` to skip
pod status checks. This setting leaves network exposure and access rules
unchanged. Remove the discovery annotations to hide a tile. Flux pruning
is disabled, so deleting the manifest from Git can leave a live Ingress.

Only trusted operators should edit Ingresses because annotations can direct
Homepage widget requests. Keep credentials out of annotations. The dedicated
[discovery account](apps/homepage/discovery.yaml) uses a projected token.
Its only assigned permission is to list Ingresses. Traefik IngressRoute and
Gateway API discovery are disabled.

Use [manual tiles](apps/homepage/services.yaml) for other links and widgets.
Avoid duplicating discovered tiles. Set groups in the
[layout](apps/homepage/settings.yaml). Kustomize generates versioned
ConfigMaps for settings and local icons, so edits roll the pod. Use absolute
internal service names with a trailing dot to avoid DNS search suffix
timeouts. Live metrics come from Prometheus. Homepage has no database or
persistent volume.

Check the Homepage deployment and the apps and authelia Flux Kustomizations.
In a signed-out browser, `https://home.${LAB_DOMAIN}/` should redirect to
Authelia. After login, check the service indicators and the two cluster
widgets. If changing the destination, verify the new protected route before
updating Authelia's `default_redirection_url`.

## Authelia and Grafana login

Flux deploys one Authelia replica with a 1 GiB SQLite volume on local storage.
A Recreate rollout avoids concurrent database writers. Protect the database
and its encryption key together for recovery. Losing the volume can require
MFA re-enrollment and relinking OIDC accounts.

Ordinary sessions expire after 12 hours idle or 24 hours total. Remembered
sessions can last 90 days. Use Remember me only on trusted devices. Keep
the normal two-factor policies for the dashboard and Grafana.

A Redis sidecar stores Authelia sessions on the separate 1 GiB
`authelia-sessions` local claim. It starts before Authelia and uses a
private Unix socket with TCP disabled. The existing SOPS-managed session
key protects stored session values. Redis syncs its append-only file on
each write. Its 32 MiB data limit uses no eviction. Check memory and disk
space if writes fail. The pod and both volumes depend on one storage node.

For verification, use `kubectl -n authelia exec deploy/authelia -c redis --
redis-cli -s /run/redis/redis.sock INFO persistence` and check AOF status.
Treat session data as sensitive and disposable. Never restore old session
files during account recovery, as this could revive revoked sessions.
Restoring accounts with an empty session store requires a fresh sign-in.
To revert to in-memory sessions, remove the Redis settings, sidecar and
mounts together. Keep the claim pending separate review.

Grafana uses the authorization code flow with PKCE. All SSO users must
belong to `grafana-viewers`. They receive Viewer access by default. Add
`grafana-admins` as a second group for Grafana organization Admin access.
Remove just that second group to return a user to Viewer. Keep the local
Grafana server administrator for recovery. Grafana's local database is ephemeral.
The encrypted client secret lives in monitoring. Its Argon2id digest lives
in the separate Authelia Secret. Rotate both together and roll both pods.

Signed-in users can change passwords under **Settings → Security** at
`auth.${LAB_DOMAIN}/settings/security`. Signed-out users can request a
password reset at `auth.${LAB_DOMAIN}/reset-password/step1`. The link sent
to the account email expires after five minutes. The separate signing key
is stored as `reset-jwt` in the SOPS-encrypted `authelia-secrets` Secret.

The live user directory, including salted Argon2id hashes and
group assignments, is `/config/identity/users.yaml` on the same volume as
`/config/db.sqlite3`. Flux manages the service and keys. Never reseed
accounts from Git or roll back to an old password hash.

For group changes, back up the directory first and preserve all unrelated
fields and file permissions. Validate the file and restart Authelia to
reload it. Back up the updated directory and sign out of both Authelia and
Grafana before signing in again. Grafana syncs the role at login. When
revoking access, invalidate active sessions in both services as well.

Authelia sends verification codes and account notifications using Cloudflare
Email Sending with implicit TLS on port 465. Use a dedicated Email Sending
token. Keep the token, sender address and startup check recipient in the
SOPS-encrypted `authelia-smtp` Secret. Restart Authelia after rotating it.
The startup check requires SMTP connectivity. On the free plan verify each
destination address in Cloudflare before using it in the user file. The
startup check recipient does not override per-user delivery.

Use the code sent to the account inbox when prompted. The clipboard helper
only applies to the previous filesystem notifier.
Avoid restoring an older snapshot over newer
credentials or MFA enrollments just to change a delivery address.

### Account backups

Run `scripts/authelia-backup.py` on the trusted Mac after password, user
or MFA changes. Backups are on demand. The script requires Python 3,
kubectl, age and age-keygen. It uses the homelab admin context and a
temporary read-only helper pod for a consistent SQLite backup. It checks
database integrity, verifies the user file did not change mid-backup, and
tests decryption before saving to `~/.local/share/homelab/authelia-backups/`.

Keep the separate `~/.config/homelab/authelia-backup.agekey` identity and
Kubernetes SOPS identity securely backed up off the laptop. The archive
includes only `users.yaml` and `db.sqlite3`. Preserve the matching Authelia
storage encryption key in the encrypted Kubernetes Secret. On a new
installation create a dedicated age identity with age-keygen for backups.
Never replace an existing key or store private identities in Git.

For recovery, stop the writer and prevent Flux from starting it during
restore. Decrypt a verified archive privately and restore both files to
the paths above as UID/GID 1000 with mode 0600, using a 0700 identity
directory. Do not mix in stale SQLite journal or WAL files. Restore the
matching Secret before resuming Flux. The init container blocks startup
if either file is missing. Verify login and MFA after restoring. Review
passwords and enrolled devices for changes since the snapshot.

Grafana uses its own OIDC client. For a future app requiring a proxy login,
add an explicit access rule and opt its Traefik ingress into
`authelia-forward-auth@kubernetescrd`. Unlisted hosts default to deny.
Keep all applications under the shared session cookie domain trusted.

The Authelia chart references a remote JSON schema unsupported by Flux's
Helm version. Validate with a local Helm version that resolves that schema
before changing chart versions or values. Use only the public values from
the HelmRelease for this check. The cluster still validates API objects.
