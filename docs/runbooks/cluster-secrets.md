# Import cluster secrets from the laptop

Work offline from the repository root. This repo is **public**. Import only
the intended cluster inputs. Leave Mac credentials, kubeconfigs, talosconfigs,
rendered machine configs and private age identities outside the checkout.
Never paste credentials into chat, command arguments, reports or examples.
Disable shell tracing. Keep the originals and independent recovery backups.

## 1. Configure public recipients

Use SOPS, age and Gitleaks (`brew install sops age gitleaks` on macOS).
Restore missing identities from secure backups. Generating a new identity
cannot recover existing ciphertext. Never regenerate Talos cluster secrets.
The Talos recipient uses hybrid age encryption. Recovery was tested with
age 1.4.0 and SOPS 3.13.3.

Set these paths to the two local **identity files**. Only their public
recipients belong in [the SOPS rules](../../.sops.yaml).

```sh
set +x
umask 077
export TALOS_ID="$HOME/.config/homelab/talos.agekey"
export K8S_ID="$HOME/.config/homelab/kubernetes.agekey"
age-keygen -y "$TALOS_ID"
age-keygen -y "$K8S_ID"
```

Compare each public recipient with the corresponding rule in `.sops.yaml`.
Stop if either differs. Changing a rule does not rotate existing files.

## 2. Encrypt only the inputs you have

Use private YAML source files outside Git. Run each example separately and
substitute the real source path and workload name. Choose unused destinations
for new imports. If a destination already exists, review it before replacing it.

**Talos** — use the original Talos secrets bundle, if available. All values
are encrypted. Skip this step if the laptop only has client credentials.

```sh
dest=talos/secrets.sops.yaml
test ! -e "$dest" &&
  sops encrypt --filename-override "$dest" --output "$dest" < "$HOME/private/talos-secrets.yaml" &&
  SOPS_AGE_KEY_FILE="$TALOS_ID" sops decrypt "$dest" >/dev/null
```

For a private node patch, use `talos/nodes/<alias>.sops.yaml` with the
Talos identity. Use a public-safe alias and omit private comments. To
recover the tracked inputs, run this in a subshell from the checkout root
with `TALOS_ID` set as above. Keep the resulting directory private.

```sh
(
  set -eu
  umask 077
  export SOPS_AGE_KEY_FILE="${TALOS_ID:?Set TALOS_ID first}"
  out=$(mktemp -d "$HOME/talos-recovery.XXXXXXXX")
  printf 'Recovery directory: %s\n' "$out"
  sops decrypt talos/secrets.sops.yaml > "$out/secrets.yaml"
  sops decrypt talos/nodes/hostname.sops.yaml > "$out/hostname.yaml"
)
```

**Kubernetes** — use one ordinary v1 Secret per YAML file. Only `data` and
`stringData` values are encrypted. Names, key names, annotations, labels
and filenames remain public. Remove sensitive metadata and comments,
especially any last-applied configuration. Do not use this rule for Helm
values, ConfigMaps, arbitrary YAML or raw key files.

```sh
dest=kubernetes/apps/example/secret.sops.yaml
mkdir -p "$(dirname "$dest")"
test ! -e "$dest" &&
  sops encrypt --filename-override "$dest" --output "$dest" < "$HOME/private/example-secret.yaml" &&
  SOPS_AGE_KEY_FILE="$K8S_ID" sops decrypt "$dest" >/dev/null
```

Use the same convention under `kubernetes/infrastructure/<component>/`.
Keep imports out of the Kustomize resource lists until deployment is intended.

## 3. Verify before committing

Stop on any error. Verify successful decryption with the matching identity
and compare the decrypted YAML to the source locally without logging either.
Check that each sensitive value is encrypted, the intended recipient is in
the SOPS metadata and no sensitive information is in visible fields.

Stage only the exact verified files. Adapt this list to the actual import.

```sh
git add -- .sops.yaml talos/secrets.sops.yaml kubernetes/apps/example/secret.sops.yaml
git diff --cached --name-only
git diff --cached --check
git diff --cached --no-ext-diff | gitleaks stdin --redact --no-banner
```

Review every staged path before committing. Scanners can miss secrets.
If plaintext was staged, unstage it and investigate before proceeding. If
published, revoke or rotate the exposed credential immediately.

## 4. Later deployment and recovery

Only the Kubernetes identity belongs in the cluster. Follow the
[Flux setup](../../kubernetes/README.md) separately. Keep the Talos identity
off-cluster. Restore from the encrypted file and the corresponding backed-up
identity in a private directory, redirecting decryption output to a protected
file. To undo an incorrect import, revert its Git commit and verify that the
previous ciphertext still decrypts. Keep the original backups until recovery
has been tested.
