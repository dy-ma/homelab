#!/usr/bin/env python3
"""Read the Cloudflare CLI tunnel token into SOPS without writing plaintext."""
import base64
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import uuid

ROOT = Path(__file__).resolve().parents[1]
DEST = Path("kubernetes/infrastructure/cloudflared/token.sops.yaml")


def fetch():
    target = json.loads((Path.home() / ".local/share/homelab/cloudflare/private.tfvars.json").read_text())
    account = target["account_id"]
    tunnel = str(uuid.UUID(target["existing_tunnel_id"]))
    if not re.fullmatch("[0-9a-f]{32}", account):
        sys.exit("Unexpected account ID")
    result = subprocess.run(
        ["cf", "tunnels", "token", "get", tunnel, "--profile", "homelab-tunnel"],
        env={**os.environ, "CLOUDFLARE_ACCOUNT_ID": account}, capture_output=True, text=True)
    if result.returncode:
        sys.exit("Token lookup failed. Check the homelab-tunnel profile and tunnel permissions.")
    raw = result.stdout.strip()
    token = json.loads(raw) if raw.startswith('"') else raw
    if not re.fullmatch(r"[A-Za-z0-9_+/=-]+", token) or len(token) < 64:
        sys.exit("Unexpected connector token format")
    return token


def encrypt(token):
    encoded = base64.b64encode(token.encode()).decode()
    secret = {"apiVersion": "v1", "kind": "Secret", "type": "Opaque",
              "metadata": {"name": "cloudflared-token", "namespace": "cloudflared"},
              "data": {"token": encoded}}
    recipient = subprocess.check_output(["age-keygen", "-y", os.environ["SOPS_AGE_KEY_FILE"]]).strip()
    filename = ["--filename-override", str(DEST)]
    ciphertext = subprocess.check_output(
        ["sops", "encrypt", *filename, "--input-type", "json", "--output-type", "yaml"],
        input=json.dumps(secret).encode())
    if (token.encode() in ciphertext or encoded.encode() in ciphertext
            or b"token: ENC[AES256_GCM," not in ciphertext
            or re.findall(rb"recipient: (\S+)", ciphertext) != [recipient]):
        sys.exit("Unexpected encryption or Kubernetes recipient")
    check = subprocess.check_output(
        ["sops", "decrypt", *filename, "--input-type", "yaml", "--output-type", "json"],
        input=ciphertext)
    if json.loads(check) != secret:
        sys.exit("Secret round trip failed")
    return ciphertext


if __name__ == "__main__":
    os.chdir(ROOT)
    os.umask(0o077)
    os.environ.setdefault("SOPS_AGE_KEY_FILE", str(Path.home() / ".config/homelab/kubernetes.agekey"))
    ciphertext = encrypt(fetch())
    with tempfile.NamedTemporaryFile(dir=DEST.parent, delete=False) as tmp:
        tmp.write(ciphertext)
    Path(tmp.name).replace(DEST)
    print("Verified Kubernetes recipient and Secret round trip. Wrote", DEST)
