# Talos

This directory holds provisioning inputs. Follow the [recovery
instructions](../docs/runbooks/cluster-secrets.md) to decrypt
`secrets.sops.yaml` and `nodes/hostname.sops.yaml` outside Git. Use the
hostname patch only for its intended node. Each node needs a unique name.

`patches/controlplane/allow-workloads.yaml` removes the control-plane
scheduling taint. Apply it only when that taint exists and the node should
accept workloads. Talos rejects the deletion if the taint is already absent.

- Put shared patches in `patches/common/` and role-specific patches in
  `patches/controlplane/` or `patches/worker/`.
- Put one final patch per node in `nodes/<name>.yaml`. Apply common, role and
  node patches in that order. Keep private addresses and hardware identifiers
  out of public patches when they are sensitive.
- Keep generated machine configurations, `talosconfig` and `kubeconfig` outside
  Git. Direct any local output to `talos/_out/` or an external private directory.
- For an existing cluster, preserve its original secrets bundle. Follow the
  [laptop runbook](../docs/runbooks/cluster-secrets.md) for an encrypted copy.
  Back up the originals and the age identity separately.

Before provisioning, pin compatible Talos and Kubernetes versions, confirm
node roles and disk identifiers, and validate each rendered configuration
offline. Record the bootstrap and recovery steps for the chosen hardware.
The Kubernetes API must be available before [Flux](../kubernetes/README.md)
can manage workloads.
