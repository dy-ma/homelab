# Import cluster secrets from the laptop

Work offline from the repository root. This repo is **public**. Import only
the intended cluster inputs. Leave Mac credentials, kubeconfigs, talosconfigs,
rendered machine configs and private age identities outside the checkout.
Never paste credentials into chat, command arguments, reports or examples.
Disable shell tracing. Keep the originals and independent recovery backups.

## 1. Configure public recipients

Use SOPS, age and Gitleaks (`brew install sops age gitleaks` on macOS).
Use existing age identities where available. If a required identity is missing,
generate only that identity with `age-keygen -o /private/path/to/new.agekey`
in a protected directory outside Git. Back it up securely before proceeding.
Do not replace an existing identity or regenerate Talos cluster secrets.

Set these paths to the two local **identity files**. Only their public
recipients will go in [the SOPS rules](../../.sops.yaml).

```sh
set +x
umask 077
export TALOS_ID="$HOME/.config/homelab/talos.agekey"
export K8S_ID="$HOME/.config/homelab/kubernetes.agekey"
age-keygen -y "$TALOS_ID"
age-keygen -y "$K8S_ID"
```

Replace the two placeholders in `.sops.yaml` with the corresponding distinct
`age1…` recipients. The placeholders deliberately fail encryption. If real
recipients are already set, verify them before proceeding. Changing a rule
does not rotate existing files.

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
