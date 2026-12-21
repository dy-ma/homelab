# Private Authentik pilot

Use `https://authentik.${LAB_DOMAIN}/` from a trusted LAN client. The pilot
has its own local accounts. The library is intentionally empty. No provider,
outpost, Grafana client, Homepage tile or ForwardAuth rule connects the pilot
to other services. As with other hosts below this domain, browsers can send
the parent-domain Authelia cookie here. Keep this host trusted. A separate
browser profile keeps the two login sessions apart.

## First sign-in

On the trusted setup Mac, confirm the context is `admin@homelab`. Use a
private clipboard with clipboard history and syncing off. Verify the hostname
and valid wildcard certificate before pasting.

```sh
kubectl config current-context
host=$(kubectl --context admin@homelab -n authentik get ingress authentik -o jsonpath='{.spec.rules[0].host}')
test -n "$host" && open "https://$host/"
pbcopy < "$HOME/.config/homelab/authentik-first-login"
```

Sign in as **akadmin** and clear the clipboard with `pbcopy < /dev/null`.
Change the password in **Settings → User details → Change password** and save the new one
in a password manager. Confirm a fresh login before retiring the initial
file. Enroll a local authenticator under **Settings → Credentials → MFA Devices** and
protect recovery codes. No email is sent. Use **Admin interface** to inspect
the pilot. Never enter a password into an initial setup wizard. An unexpected
wizard indicates a failed bootstrap or the wrong database.

## How it starts

The dedicated [Flux layer](../../clusters/homelab/authentik.yaml) depends
on private ingress. A Recreate Deployment keeps the server and worker
(`allinone`) on the same node as a PostgreSQL 17 native sidecar. PostgreSQL
listens only on pod loopback. The init SQL creates a non-superuser database
owner on an empty volume. The application receives only that database login,
its signing secret and the initial password hash. The PostgreSQL superuser
credential stays in the database container.

Use the [SOPS runbook](../../../docs/runbooks/cluster-secrets.md) with the
Kubernetes recipient. For a new installation generate independent random
`secret-key`, `postgres-password` and `database-password` values and use the
pinned image's [password hasher](https://docs.goauthentik.io/core/password-hashes/)
for `bootstrap-hash`. Keep the initial password outside Git. The
[automated setup](https://docs.goauthentik.io/install-config/automated-install/)
reads the verifier once. Changing it does not reset an existing account.
For a fresh deployment, omit the Ingress from the resource list until setup
is closed, the brand is applied and login works through a loopback-only
port-forward. A HEAD request to `/setup` should give 503 after setup and
`/-/health/ready/` should return 200. Never reuse the initial password or
old bootstrap hash for a replacement database.

The [brand blueprint](brand.yaml) loads [custom CSS](custom.css) and uses
three local SVGs under `/static/dist/homelab/`. Edit these files in Git.
Kustomize versions the ConfigMap and rolls the pod. Check **Customization →
Blueprints** for a successful Homelab import, the portal and settings at
desktop and phone widths, and focus, contrast and error states after updates.
The brand is managed in Git. Uploaded files in the
container are disposable.

## Check and recover

After verifying context, check `flux get kustomizations` and
`kubectl -n authentik get deploy,pods,pvc,ingress`. Both containers should
be Ready. Test a fresh sign-in and logout after an approved restart. The
old Homepage must still redirect to Authelia and Grafana must still offer
its original login. No WAN provider, SMTP, Gravatar, telemetry or update
check is required for the [offline login path](https://docs.goauthentik.io/install-config/air-gapped/).
Keep time, private DNS, the local control plane, networking, Traefik and
its valid TLS certificate available. Both digest-pinned images use
`IfNotPresent`. A restart depends on the storage node and cached images,
including cluster dependencies. A cache eviction, rebuild, Flux fetch,
certificate renewal or upgrade may require WAN access. Check upstream
security releases separately.

The 4 GiB local claim is neither replicated nor backed up automatically.
Before upgrades, save an encrypted PostgreSQL dump off the node with the
matching SOPS recovery material. Use a protected backup recipient outside
Git, a trusted admin shell with pipe failure checking, and a fresh file.

```sh
(
  set -euo pipefail
  umask 077
  out=$(mktemp "$HOME/authentik-backup.XXXXXXXX")
  kubectl --context admin@homelab -n authentik exec deploy/authentik -c postgres -- \
    pg_dump -U postgres -d authentik -Fc --no-acl |
    age -R "${RECIPIENTS:?Set the backup recipients file}" -o "$out"
  age -d -i "${IDENTITY:?Set the backup identity file}" "$out" |
    kubectl --context admin@homelab -n authentik exec -i deploy/authentik -c postgres -- \
    pg_restore --list >/dev/null
  echo "$out"
)
```

Test restore into an isolated empty database with the same roles and signing
secret before relying on the archive. A listing checks readability only.
Obtain approval for account recovery or restore. For a lost local password
use `kubectl --context admin@homelab -n authentik exec -it deploy/authentik -c authentik -- ak changepassword akadmin`
interactively. Keep recovery links private. Review restored sessions,
passwords, MFA and privileges before reopening access.

## Pause or roll back

With approval, remove the Ingress from the pilot resource list and set
`replicas: 0` in the Deployment, then validate, publish and wait for Flux.
Pruning is off. Explicitly delete only the pilot Ingress after the change
syncs, using `kubectl --context admin@homelab -n authentik delete ingress authentik`.
Verify the route is gone and the pod stopped. Leave the namespace, PVC,
Secret and Flux layer in place. Restore replicas first and verify login
before restoring the route. Removing the Flux reference alone leaves live
objects running. Deleting the namespace or claim can erase the database
and requires separate approval. No changes to the existing SSO system are
needed in either direction.
