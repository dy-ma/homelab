"""Expose public Lichess account stats independently of the chess engine."""

import json
import os
import time
from http.client import HTTPException
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from threading import Thread
from urllib.error import HTTPError
from urllib.request import Request, urlopen

ACCOUNT = os.environ["LICHESS_ACCOUNT"]


def fetch(path):
    request = Request(
        "https://lichess.org/api/" + path,
        headers={"Accept": "application/json", "User-Agent": f"lichess-exporter/1 ({ACCOUNT})"},
    )
    with urlopen(request, timeout=6) as response:
        return json.load(response)


def status_metrics(users):
    user, = users
    # Lichess omits false flags. An absent account is a failed lookup.
    online = user.get("online", False)
    playing = user.get("playing", False)
    if user["id"] != ACCOUNT or not all(isinstance(v, bool) for v in (online, playing)):
        raise ValueError("Invalid account status")
    state = 2 if playing else int(online)
    return [f"lichess_account_status {state}"]


def count(value):
    if type(value) is not int or value < 0:
        raise ValueError("Invalid Lichess statistic")
    return value


def profile_metrics(user):
    if user["id"] != ACCOUNT:
        raise ValueError("Unexpected account")
    games = user["count"]
    metrics = [
        f'lichess_account_games {count(games["all"])}',
        f'lichess_account_rated_games {count(games["rated"])}',
    ]
    for pool in ("blitz", "rapid"):
        perf = user["perfs"][pool]
        played = count(perf["games"])
        metrics.append(f'lichess_pool_games{{pool="{pool}"}} {played}')
        # A new bot can have a placeholder rating before its first rated game.
        if played:
            standing = "Provisional" if perf.get("prov") else "Rating"
            metrics.append(
                f'lichess_rating{{pool="{pool}",standing="{standing}"}} {count(perf["rating"])}'
            )
    return metrics


def collect():
    lines = []
    success = {"status": 0, "profile": 0}
    delay = 30
    for source, path, parse in (
        ("status", f"users/status?ids={ACCOUNT}", status_metrics),
        ("profile", f"user/{ACCOUNT}", profile_metrics),
    ):
        try:
            lines.extend(parse(fetch(path)))
        except (OSError, HTTPException, ValueError, TypeError, KeyError, AttributeError) as exc:
            print(f"{source} lookup failed: {type(exc).__name__} {getattr(exc, 'code', '')}")
            if isinstance(exc, HTTPError) and exc.code == 429:
                delay = 90
                break
        else:
            success[source] = 1
        if source == "status":
            time.sleep(1)
    for source, value in success.items():
        lines.append(f'lichess_lookup_success{{source="{source}"}} {value}')
    return ("\n".join(lines) + "\n").encode(), delay


class Metrics(BaseHTTPRequestHandler):
    snapshot = (0, b"")

    def do_GET(self):
        if self.path != "/metrics":
            self.send_error(404)
            return
        updated, body = self.snapshot
        if time.monotonic() - updated > 75 or not body.strip():
            self.send_error(503)
            return
        self.send_response(200)
        self.send_header("Content-Type", "text/plain; version=0.0.4; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


if __name__ == "__main__":
    with ThreadingHTTPServer(("", 9090), Metrics) as server:
        Thread(target=server.serve_forever, daemon=True).start()
        while True:
            body, delay = collect()
            Metrics.snapshot = time.monotonic(), body
            time.sleep(delay)
