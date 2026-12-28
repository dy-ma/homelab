# Cloudflare Tunnel

One remotely managed tunnel named `homelab` serves approved HTTP applications.
Its only default rule returns 404. No wildcard DNS, private network route,
inbound firewall change or additional load balancer is needed.

Flux reconciles [two connectors](../../kubernetes/infrastructure/cloudflared/)
after Traefik. They share one SOPS-encrypted runtime token and require
different nodes. Permit outbound TCP and UDP 7844 to Cloudflare and HTTPS
for Access key retrieval. The replicas protect against a connector failure.
An in-progress stream on a failed connector may need to reconnect.

The [Traefik release](../../kubernetes/infrastructure/networking/traefik/release.yaml)
keeps unannotated routes on the default LAN listeners. The separate
`traefik-tunnel` ClusterIP sends HTTPS to port 9443. Cloudflare uses the
public hostname for HTTP routing and a name covered by the lab wildcard
for TLS verification. Keep certificate verification enabled. ClusterIP is
reachable inside the cluster. Treat cluster workloads as trusted or also
validate Access JWTs in the app when internal callers must authenticate.

## Bootstrap and recovery

On the trusted admin machine, keep the account and tunnel IDs in
`~/.local/share/homelab/cloudflare/private.tfvars.json` as `account_id` and
`existing_tunnel_id`. Use a 0700 directory and 0600 file, and back up
that directory privately. Never commit Terraform state, plans, credentials,
hostnames or email addresses. Use the [SOPS runbook](cluster-secrets.md).

Use the Cloudflare CLI (`cf`) with a dedicated profile. Verify the selected
account and look for the existing tunnel first. Only on initial creation,
create one remotely managed tunnel and set its configuration to
`{"config":{"ingress":[{"service":"http_status:404"}]}}` before connecting.
For recovery, reuse the existing tunnel and configuration. Do not replace
them or reset a live routing table.

```sh
cf auth create homelab-tunnel --scopes account:read user:read argotunnel.read argotunnel.write
cf tunnels list --profile homelab-tunnel --name homelab --is-deleted=false
python3 scripts/cloudflared-token.py
```

The helper retrieves the runtime token from Cloudflare, verifies the recipient
and decrypts the result in memory before replacing the encrypted Secret.
The account credential stays on the admin machine. For scheduled rotation,
rotate the tunnel token in Cloudflare, rerun the helper, and bump a pod
template annotation in the same commit. Review and scan only intended paths.
Check that both new replicas are connected. In a compromise, also revoke
old connections. A surge rollout needs a third schedulable node.

## Configure an application

[Terraform](../../cloudflare/) manages Cloudflare configuration separately
from Flux. Run it on the trusted machine with a short-lived provider token.
Scope tunnel edit to the account. For publication also grant Access apps
and policies edit and DNS edit on the intended zone. Keep the certificate
issuer credential separate. Never run an apply against an empty state
without reviewing imports. Back up state and private inputs after changes.

```sh
set +x
umask 077
private="$HOME/.local/share/homelab/cloudflare"
terraform -chdir=cloudflare init -backend-config="path=$private/terraform.tfstate"
terraform -chdir=cloudflare validate
terraform -chdir=cloudflare test
export CLOUDFLARE_API_TOKEN="$(cat "${TOKEN_FILE:?Use a protected API token file}")"
terraform -chdir=cloudflare plan -var-file="$private/private.tfvars.json" -out="$private/review.tfplan"
# Apply only after reviewing the plan privately.
terraform -chdir=cloudflare apply "$private/review.tfplan"
unset CLOUDFLARE_API_TOKEN
```

1. First import the CLI-created tunnel and its configuration using the two
   IDs with an empty application map. Check that the plan adopts the existing
   objects and keeps the 404. Restore prior state if other apps already exist.
2. Deploy the app separately as a ClusterIP Service. Give its Ingress
   `ingressClassName: traefik`, the annotation
   `traefik.ingress.kubernetes.io/router.entrypoints: tunnel`, and the
   exact public hostname in both TLS hosts and rules. Supply that hostname
   via an encrypted Flux substitution. Keep it outside the private SSO cookie
   domain. Test that the LAN listener does not serve the app.
3. Confirm Zero Trust has One-time PIN enabled. Check for conflicting DNS,
   Access applications, bypass rules and tunnel routes. After approval,
   extend the private JSON with the following fields, using real values.

```json
{
  "team_name": "example",
  "origin_server_name": "tunnel.lab.example.org",
  "otp_id": "existing-one-time-pin-provider-id",
  "applications": {
    "Rally": {
      "hostname": "rally.example.org",
      "zone_id": "00000000000000000000000000000000",
      "emails": ["owner@example.org"]
    }
  }
}
```

4. Review the plan for a separate Access application and exact email
   allowlist per host. Each route requires its own Access audience.
   Proxied DNS depends on the protected route. Retain all previously
   approved applications in the map. Omitting an entry plans removal.
5. Verify signed-out requests reach Access, an unlisted identity is denied
   and the approved account can sign in. For Rally, route to HTTP port 4317.
   Check an authenticated video request with `Range: bytes=0-1023` returns
   206 and a matching Content-Range. Check caching and seeking with real
   media before inviting anyone else.

## Rally

The [Rally workload](../../kubernetes/apps/rally/) uses the tunnel entry point
and a single replica because the server keeps temporary stream URLs in memory.
The apps layer obtains `RALLY_HOST` from the encrypted `rally-host` Secret in
`flux-system`. The app checks the signed Access assertion using its own
`rally-access` Secret. When recreating the Access application, update the
audience and roll out a new pod before routing traffic to it.

Deploy an update by pinning the tested public multi-architecture image digest
in the Deployment. The rollout ends active YouTube sessions. Check for a 403
directly on port 4317 without an Access assertion and a 404 on the LAN
listener. Use a signed-in browser for the video check above.

## Verify and disable

```sh
kubectl config current-context
flux get kustomizations
kubectl -n cloudflared rollout status deployment/cloudflared
kubectl -n cloudflared get pods -o wide
kubectl -n traefik get service traefik traefik-tunnel
cf tunnels list --profile homelab-tunnel --name homelab --is-deleted=false
```

Check two Ready pods on separate nodes and two distinct connector IDs in
Cloudflare. Readiness uses /ready. A network outage alone should not cause
liveness restarts. Keep operational output private.

To disable one app, block access first and verify denial. With removal
approval, withdraw its DNS and tunnel route before removing the Access app.
Flux pruning is disabled, so verify and explicitly remove retired Ingresses.
For a complete shutdown, block all routes and set connector replicas to
zero in Git. Retain the tunnel and Secret for recovery.
