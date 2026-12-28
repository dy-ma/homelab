"""Render the active Flux tree with fake substitutions, without a cluster or SOPS key."""
import functools
import itertools
import json
import os
from pathlib import Path
import re
import subprocess
import tarfile
import tempfile

import yaml

# Kubernetes treats a standalone "=" in the Prometheus CRDs as a string.
yaml.CSafeLoader.add_constructor("tag:yaml.org,2002:value", yaml.CSafeLoader.construct_scalar)

K8S = "1.37.0"
SCHEMAS = ("https://raw.githubusercontent.com/yannh/kubernetes-json-schema/"
           "d1c4696e4196b30341bd6831f1eaead0585ce936/v" + K8S +
           "-standalone-strict/{{.ResourceKind}}{{.KindSuffix}}.json")
ROOT = Path("kubernetes/clusters/homelab")
FIXTURES = {"RALLY_HOST": "rally.example.org", "LAB_DOMAIN": "lab.example.org", "INGRESS_IP": "192.0.2.1",
            "SERVICE_RANGE": "192.0.2.10-192.0.2.19"}
# Native APIs which are deprecated but can still pass schema validation.
DEPRECATED = {("v1", "Endpoints"), ("v1", "ComponentStatus"),
              ("discovery.k8s.io/v1beta1", "EndpointSlice"),
              ("networking.k8s.io/v1beta1", "Ingress")}


def run(*args, stdin=None):
    return subprocess.run(args, text=True, input=stdin, check=True,
                          stdout=subprocess.PIPE, timeout=150).stdout


def resources(stream):
    return [r for r in yaml.load_all(stream, Loader=yaml.CSafeLoader) if r]


def layers(repo):
    root = resources(run("kubectl", "kustomize", repo / ROOT))
    result = root.copy()
    for obj in root:
        if obj["kind"] != "Kustomization":
            continue
        path = Path(obj["spec"]["path"])
        if path == ROOT:
            continue
        if not (repo / path).resolve().is_relative_to((repo / "kubernetes").resolve()):
            raise ValueError("Flux paths must stay under kubernetes/")
        data = run("kubectl", "kustomize", repo / path)
        for name, value in FIXTURES.items():
            data = data.replace("${" + name + "}", value)
        result.extend(resources(data))
    return result


@functools.cache
def chart_path(url, chart, version):
    dest = Path(tempfile.mkdtemp(dir=work))
    if url == "https://github.com/rancher/local-path-provisioner.git":
        if not re.fullmatch("[0-9a-f]{40}", version) or chart != "./deploy/chart/local-path-provisioner":
            raise ValueError("Expected a commit-pinned local-path chart")
        run("curl", "-fsSL", "--retry", "3", "-o", dest / "chart.tgz",
            f"https://codeload.github.com/rancher/local-path-provisioner/tar.gz/{version}")
        with tarfile.open(dest / "chart.tgz") as archive:
            archive.extractall(dest, filter="data")
        return dest / f"local-path-provisioner-{version}" / chart
    if url == "oci://ghcr.io/controlplaneio-fluxcd/charts" and chart == "flux-operator":
        run("helm", "pull", f"{url}/{chart}", "--version", version, "--destination", dest)
        return next(dest.glob("*.tgz"))
    if not url.startswith("https://") or not re.fullmatch("[a-z0-9-]+", chart):
        raise ValueError("Expected an HTTPS Helm repository and simple chart name")
    run("helm", "pull", chart, "--repo", url, "--version", version, "--destination", dest)
    return next(dest.glob("*.tgz"))


def render(release, sources):
    spec, ns = release["spec"], release["metadata"]["namespace"]
    chart = spec["chart"]["spec"]
    ref = chart["sourceRef"]
    source = sources[ref["kind"], ns, ref["name"]]
    version = chart.get("version") or source["ref"]["commit"]
    print(f"Rendering {chart['chart']} {version}", flush=True)
    args = ["helm", "template", spec["releaseName"], chart_path(source["url"], chart["chart"], version),
            "-n", ns, "--kube-version", K8S, "--include-crds", "--no-hooks", "-f", "-"]
    if spec.get("install", {}).get("disableSchemaValidation"):
        args.append("--skip-schema-validation")
    for item in spec.get("valuesFrom", []):
        if item["name"] != "local-nvme-node" or item["valuesKey"] != "hostname":
            raise ValueError("Define a non-secret fixture for this valuesFrom reference")
        args += ["--set-string", item["targetPath"] + "=example-node"]
    rendered = run(*args, stdin=json.dumps(spec.get("values", {})))
    for post in spec.get("postRenderers", []):
        with tempfile.TemporaryDirectory(dir=work) as tmp:
            Path(tmp, "input.yaml").write_text(rendered)
            Path(tmp, "kustomization.yaml").write_text(
                yaml.safe_dump({"resources": ["input.yaml"], **post["kustomize"]}))
            rendered = run("kubectl", "kustomize", tmp)
    return resources(rendered)


def build(repo):
    objects = layers(repo)
    sources = {(r["kind"], r["metadata"]["namespace"], r["metadata"]["name"]): r["spec"]
               for r in objects if r["kind"] in ("HelmRepository", "GitRepository")}
    for release in [r for r in objects if r["kind"] == "HelmRelease"]:
        objects.extend(render(release, sources))
    return objects


def identity(obj):
    meta = obj["metadata"]
    return "/".join([obj["kind"], meta.get("namespace", "-"), meta["name"]])


def validate(objects):
    # Native schemas omit CRDs. Use served OpenAPI schemas from this exact build.
    schemas = Path(work, "schemas")
    schemas.mkdir()
    custom = {}
    for r in objects:
        if r["kind"] != "CustomResourceDefinition":
            continue
        spec = r["spec"]
        group, kind = spec["group"], spec["names"]["kind"]
        for v in spec["versions"]:
            if not v["served"]:
                continue
            version = v["name"]
            filename = f"{group}-{kind.lower()}-{version}.json"
            if not re.fullmatch(r"[a-z0-9.-]+", filename):
                raise ValueError("Invalid CRD schema filename")
            custom[group + "/" + version, kind] = v
            (schemas / filename).write_text(json.dumps(v["schema"]["openAPIV3Schema"]))
    checked = []
    for r in objects:
        key = r["apiVersion"], r["kind"]
        if key in DEPRECATED or custom.get(key, {}).get("deprecated"):
            print("Deprecated API:", key[0], identity(r))
        if r["kind"] not in ("Secret", "CustomResourceDefinition"):
            checked.append(r)
    print(f"{len(objects)} resources. Checking {len(checked)} excluding Secrets and CRD definitions.", flush=True)
    local = str(schemas / "{{.Group}}-{{.ResourceKind}}-{{.ResourceAPIVersion}}.json")
    subprocess.run(["kubeconform", "-strict", "-summary", "-schema-location", local,
                    "-schema-location", SCHEMAS],
                   input=yaml.dump_all(checked, Dumper=yaml.CSafeDumper), text=True, check=True)


def changes(old, new, path=""):
    """Show which fields changed without exposing values in the public log."""
    if old == new:
        return
    if isinstance(old, dict) and isinstance(new, dict):
        for k in sorted(old.keys() | new.keys()):
            name = f"{path}.{k}" if path else k
            if k not in old or k not in new:
                yield name
            else:
                yield from changes(old[k], new[k], name)
    elif isinstance(old, list) and isinstance(new, list) and len(old) == len(new):
        for i, (a, b) in enumerate(zip(old, new)):
            yield from changes(a, b, f"{path}[{i}]")
    else:
        yield path


def compare(base, head):
    # Never publish manifest bodies, Secret payloads or generated credentials.
    def index(items):
        return {identity(r): r for r in items if r["kind"] != "Secret"}

    old, new = index(base), index(head)
    lines = []
    for name in sorted(old.keys() | new.keys()):
        if name not in old:
            lines.append("+ " + name)
        elif name not in new:
            lines.append("- " + name)
        elif old[name] != new[name]:
            fields = list(itertools.islice(changes(old[name], new[name]), 11))
            if len(fields) == 11:
                fields[-1] = "..."
            lines.append("~ " + name + " (" + ", ".join(fields) + ")")
    print(f"Rendered resource changes: {len(lines)}")
    summary = "### Rendered changes (Secrets omitted)\n\n"
    summary += "\n".join("    " + line for line in lines) or "No changes."
    print(summary)
    if os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as out:
            print(summary, file=out)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as work:
        os.environ.update(KUBECONFIG=os.devnull, HELM_CONFIG_HOME=work, HELM_DATA_HOME=work,
                          HELM_CACHE_HOME=work, HELM_PLUGINS=work + "/no-plugins")
        head = build(Path("."))
        validate(head)
        if os.getenv("COMPARE_BASE"):
            compare(build(Path(os.environ["COMPARE_BASE"])), head)
