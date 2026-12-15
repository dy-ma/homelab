# Kubernetes

The intended Flux sync path on `main` is `./kubernetes/clusters/homelab`.
This is a scaffold. Flux has not been bootstrapped by this repository change.

1. Prepare the Kubernetes age identity on the laptop using the
   [secrets runbook](../docs/runbooks/cluster-secrets.md).
2. Once the cluster is ready, verify the target context. Bootstrap Flux with
   the path above and the default `flux-system` GitRepository and namespace.
   Flux writes its own manifests under `flux-system/`. Let it generate the
   root resource list so those manifests and both sibling YAMLs are included.
3. Provision the Kubernetes age identity as Secret `sops-age` in namespace
   `flux-system` out of band. Use a data key ending in `.agekey`. See
   [Flux SOPS setup](https://fluxcd.io/flux/guides/mozilla-sops/).
4. Add cluster services under `infrastructure/<component>/` and workloads
   under `apps/<name>/`. Give each a Kustomize resource list and reference
   its directory in the corresponding parent `kustomization.yaml`.

Flux waits for infrastructure to be ready before reconciling apps. Both
lists start empty. Pruning is disabled initially, so removing a resource
from Git leaves it live. Review deletions separately before enabling pruning.
Keep the Git source read-only for the cluster when possible.

From the repository root, check both layers offline with `kubectl kustomize
kubernetes/infrastructure` and `kubectl kustomize kubernetes/apps`. Empty
output is expected until the first component is added. After bootstrap,
check `flux get kustomizations` and verify both layers are Ready.
