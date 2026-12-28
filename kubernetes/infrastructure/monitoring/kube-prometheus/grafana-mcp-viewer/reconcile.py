"""Restore Grafana MCP access after loss of the ephemeral Grafana database."""
import base64
import http.client
import json
import os
from pathlib import Path
import ssl
import sys
import time

ACCOUNT = "homelab-mcp"
SECRET = "/api/v1/namespaces/kubernetes-mcp/secrets/grafana-mcp-viewer"
KUBE = Path("/var/run/secrets/kubernetes.io/serviceaccount")
ADMIN = Path("/admin")


def encode(value):
    return base64.b64encode(value).decode("ascii")


def request(host, auth, method, path, body=None, *, ca=None, allow_unauthorized=False, expected=dict):
    # Do not follow redirects or include response bodies, headers or exceptions in logs.
    context = ssl.create_default_context(cafile=ca)
    content_type = "application/merge-patch+json" if method == "PATCH" else "application/json"
    headers = {"Authorization": auth, "Content-Type": content_type}
    # Retry transient reads and version-guarded writes. Never replay a token issuance.
    for attempt in range(3):
        conn = http.client.HTTPSConnection(host, context=context, timeout=6)
        try:
            conn.request(method, path, None if body is None else json.dumps(body), headers)
            response = conn.getresponse()
            if response.status == 401 and allow_unauthorized:
                return None
            if response.status in (200, 201):
                result = json.load(response)
                if not isinstance(result, expected):
                    sys.exit("Unexpected API response")
                return result
            if response.status < 500 or method == "POST" or attempt == 2:
                sys.exit(f"{method} {path} returned HTTP {response.status}")
        except (OSError, http.client.HTTPException):
            if method == "POST" or attempt == 2:
                sys.exit(f"{method} {path} connection failed")
        finally:
            conn.close()
        time.sleep(2)


def secret(method, body=None):
    auth = "Bearer " + (KUBE / "token").read_text().strip()
    return request("kubernetes.default.svc", auth, method, SECRET, body, ca=KUBE / "ca.crt")


def grafana(auth, method, path, body=None, **options):
    return request(os.environ["GRAFANA_HOST"], auth, method, "/api/" + path, body, **options)


def viewer_valid(token):
    permissions = grafana("Bearer " + token, "GET", "access-control/user/permissions",
                          allow_unauthorized=True)
    if permissions is None:
        return False
    required = {"dashboards:read", "datasources:query"}
    forbidden = {"dashboards:write", "datasources:write", "serviceaccounts:write"}
    if not required <= permissions.keys() or forbidden.intersection(permissions):
        sys.exit("Unexpected Grafana permissions. Review Viewer access.")
    return True


def reconcile():
    current = secret("GET")
    version = current["metadata"]["resourceVersion"]
    old = base64.b64decode(current.get("data", {}).get("token", ""), validate=True).decode("ascii")
    if old and viewer_valid(old):
        return "Viewer access verified"

    # Never replace a disabled account, an intentionally revoked token or a
    # partially completed recovery. A fresh database has no matching account.
    auth = "Basic " + encode((ADMIN / "user").read_bytes() + b":" + (ADMIN / "password").read_bytes())
    matches = grafana(auth, "GET", "serviceaccounts/search?query=" + ACCOUNT)
    if matches["serviceAccounts"] != [] or matches["totalCount"] != 0:
        sys.exit("Matching account exists. Review the account and token before recovery.")

    # Grafana omits dashboards:read until the first dashboard is provisioned.
    # Wait before creating anything so the next run can retry safely.
    if not grafana(auth, "GET", "search?type=dash-db&limit=1", expected=list):
        return "Waiting for dashboard provisioning"

    account = grafana(auth, "POST", "serviceaccounts", {"name": ACCOUNT, "role": "Viewer"})
    if account["name"] != ACCOUNT or account["role"] != "Viewer" or account["isDisabled"] is not False:
        sys.exit("Unexpected Grafana service account. Review before recovery.")
    issued = grafana(auth, "POST", f"serviceaccounts/{int(account['id'])}/tokens",
                     {"name": "mcp-reader"})
    token = issued["key"]
    if not token or not viewer_valid(token):
        sys.exit("New Viewer token rejected. Review the account before recovery.")

    # A concurrent operator change must win. Never write credentials to Git.
    secret("PATCH", {"metadata": {"resourceVersion": version},
                     "data": {"token": encode(token.encode("ascii"))}})
    return "Restored Grafana MCP Viewer access"


if __name__ == "__main__":
    try:
        print(reconcile())
    except Exception:
        sys.exit("Invalid input or unexpected API response. Review the recovery job privately.")
