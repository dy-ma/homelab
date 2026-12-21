#!/usr/bin/env python3
"""Create or recover the homelab Grafana MCP Viewer and encrypt its token locally."""
import base64
import http.client
import json
import os
from pathlib import Path
import re
import secrets
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
DEST = Path("kubernetes/apps/kubernetes-mcp/grafana.sops.yaml")
ACCOUNT = "homelab-mcp"
CONTEXT = "admin@homelab"
KUBE = ["kubectl", "--context", CONTEXT, "-n", "monitoring"]


def request(port, path, auth, body=None):
    conn = http.client.HTTPConnection("127.0.0.1", port, timeout=15)
    try:
        conn.request("GET" if body is None else "POST", "/api/" + path,
                     json.dumps(body) if body is not None else None,
                     {"Authorization": auth, "Content-Type": "application/json"})
        response = conn.getresponse()
        if response.status not in (200, 201):
            sys.exit(f"Grafana {path} returned HTTP {response.status}")
        return json.load(response)
    finally:
        conn.close()


def encrypt(token):
    encoded = base64.b64encode(token.encode()).decode()
    secret = {"apiVersion": "v1", "kind": "Secret", "type": "Opaque",
              "metadata": {"name": "grafana-mcp-viewer", "namespace": "kubernetes-mcp"},
              "data": {"token": encoded}}
    filename = ["--filename-override", str(DEST)]
    ciphertext = subprocess.check_output(
        ["sops", "encrypt", *filename, "--input-type", "json", "--output-type", "yaml"],
        input=json.dumps(secret).encode())
    if (token.encode() in ciphertext or encoded.encode() in ciphertext
            or b"token: ENC[AES256_GCM," not in ciphertext):
        sys.exit("Secret encryption check failed")
    check = subprocess.check_output(
        ["sops", "decrypt", *filename, "--input-type", "yaml", "--output-type", "json"],
        input=ciphertext)
    if json.loads(check) != secret:
        sys.exit("Secret round trip failed")
    return ciphertext


def provision(port):
    # Admin credentials stay in memory on the trusted operator machine.
    data = json.loads(subprocess.check_output(
        [*KUBE, "get", "secret", "grafana-admin", "-o", "json"]))["data"]
    creds = b":".join(base64.b64decode(data["admin-" + k]) for k in ("user", "password"))
    auth = "Basic " + base64.b64encode(creds).decode()
    matches = request(port, "serviceaccounts/search?query=" + ACCOUNT, auth)["serviceAccounts"]
    if matches:
        sys.exit("A matching account already exists. Inspect it before issuing any new token.")
    sa = request(port, "serviceaccounts", auth, {"name": ACCOUNT, "role": "Viewer"})
    if sa["role"] != "Viewer" or sa["name"] != ACCOUNT:
        sys.exit("Unexpected service account role or name")
    token = request(port, f"serviceaccounts/{sa['id']}/tokens", auth, {"name": "mcp-reader"})["key"]
    # Save only a verified ciphertext. Keep the existing file until encryption succeeds.
    ciphertext = encrypt(token)
    tmp = DEST.with_suffix(".tmp-" + secrets.token_hex(6))
    tmp.write_bytes(ciphertext)
    tmp.replace(DEST)
    perms = request(port, "access-control/user/permissions", "Bearer " + token)
    if not {"dashboards:read", "datasources:query"} <= perms.keys() or any(
            k in perms for k in ("dashboards:write", "datasources:write", "serviceaccounts:write")):
        sys.exit("Unexpected Grafana permissions. Do not publish the Secret.")
    print("Viewer created and checked. Only verified SOPS ciphertext written to", DEST)


if __name__ == "__main__":
    os.chdir(ROOT)
    os.umask(0o077)
    os.environ.setdefault("SOPS_AGE_KEY_FILE", str(Path.home() / ".config/homelab/kubernetes.agekey"))
    if subprocess.check_output(["kubectl", "config", "current-context"], text=True).strip() != CONTEXT:
        sys.exit("Select the homelab context first")
    encrypt("local-preflight-" + secrets.token_hex(18))
    with subprocess.Popen([*KUBE, "port-forward", "--address", "127.0.0.1",
                           "service/monitoring-grafana", ":80"],
                          stdout=subprocess.PIPE, text=True) as forward:
        try:
            match = re.search(r"127\.0\.0\.1:(\d+)", forward.stdout.readline())
            if not match:
                sys.exit("Grafana port-forward failed")
            provision(int(match[1]))
        finally:
            forward.terminate()
