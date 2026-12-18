#!/usr/bin/env python3
"""Take an encrypted, verified Authelia backup on a trusted admin machine."""
import datetime
import io
import json
import os
from pathlib import Path
import secrets
import subprocess
import tarfile

HOME = Path.home()
IDENTITY = HOME / ".config/homelab/authelia-backup.agekey"
BACKUPS = HOME / ".local/share/homelab/authelia-backups"
KUBECTL = ["kubectl", "--context=admin@homelab", "-n", "authelia", "--request-timeout=120s"]
IMAGE = "docker.io/library/python:3.13-alpine@sha256:8451adc2cf05f2fb0c76ef80e3a9f9b6866b1d20137f6d39e9dc955c41cb7f56"

# Open the live DB read-only. The SQLite backup API copies a consistent snapshot
# even if Authelia updates a session while the helper is running.
SNAPSHOT = """
import sqlite3, sys
src = sqlite3.connect("file:/data/db.sqlite3?mode=ro", uri=True)
dst = sqlite3.connect(":memory:")
src.backup(dst)
if dst.execute("PRAGMA integrity_check").fetchall() != [("ok",)]:
    sys.exit("SQLite integrity check failed")
sys.stdout.buffer.write(dst.serialize())
"""


def kube(*args, data=None):
    return subprocess.check_output([*KUBECTL, *args], input=data)


def snapshot():
    name = "authelia-backup-" + secrets.token_hex(5)
    pod = {
        "apiVersion": "v1", "kind": "Pod", "metadata": {"name": name},
        "spec": {
            "restartPolicy": "Never", "activeDeadlineSeconds": 240,
            "automountServiceAccountToken": False, "enableServiceLinks": False,
            "securityContext": {"runAsNonRoot": True, "runAsUser": 1000, "runAsGroup": 1000,
                                "seccompProfile": {"type": "RuntimeDefault"}},
            "containers": [{
                "name": "snapshot", "image": IMAGE, "command": ["sleep", "230"],
                "securityContext": {"allowPrivilegeEscalation": False, "readOnlyRootFilesystem": True,
                                    "capabilities": {"drop": ["ALL"]}},
                "volumeMounts": [{"name": "data", "mountPath": "/data", "readOnly": True}],
            }],
            "volumes": [{"name": "data", "persistentVolumeClaim": {"claimName": "authelia", "readOnly": True}}],
        },
    }
    kube("create", "-f", "-", data=json.dumps(pod).encode())
    try:
        kube("wait", "--for=condition=Ready", "pod/" + name, "--timeout=95s")
        return kube("exec", name, "--", "python3", "-I", "-c", SNAPSHOT)
    finally:
        kube("delete", "pod", name, "--ignore-not-found", "--wait=false")


def archive(users, db):
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w:gz") as tar:
        for name, content in (("users.yaml", users), ("db.sqlite3", db)):
            item = tarfile.TarInfo(name)
            item.size, item.mode = len(content), 0o600
            tar.addfile(item, io.BytesIO(content))
    return buf.getvalue()


def backup():
    os.umask(0o077)
    recipient = subprocess.check_output(["age-keygen", "-y", IDENTITY]).decode().strip()

    def users():
        return kube("exec", "deployment/authelia", "-c", "authelia", "--", "cat",
                    "/config/identity/users.yaml")

    before = users()
    db = snapshot()
    if not before.strip() or before != users() or not db.startswith(b"SQLite format 3"):
        raise SystemExit("User file missing or changed during backup, or invalid database. Retry.")
    plain = archive(before, db)
    encrypted = subprocess.check_output(["age", "-r", recipient], input=plain)
    verified = subprocess.check_output(["age", "-d", "-i", IDENTITY], input=encrypted)
    if verified != plain:
        raise SystemExit("Backup verification failed")
    BACKUPS.mkdir(mode=0o700, parents=True, exist_ok=True)
    stamp = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    output = BACKUPS / (stamp + ".tar.gz.age")
    with output.open("xb") as f:
        f.write(encrypted)
        f.flush()
        os.fsync(f.fileno())
    if output.read_bytes() != encrypted:
        raise SystemExit("Backup disk verification failed")
    print("Verified encrypted backup", output)


if __name__ == "__main__":
    backup()
