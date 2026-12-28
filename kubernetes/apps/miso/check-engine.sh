#!/bin/sh
# Check a local build or the pinned release without an account or cluster access.
set -eu
cd "$(dirname "$0")"

kubectl kustomize . >/dev/null
bridge=$(awk '$1 == "image:" && /lichess-bot-devs\/lichess-bot:/ {print $2}' deployment.yaml)
alpine=$(awk '$1 == "image:" && /library\/alpine:/ {print $2; exit}' deployment.yaml)
engine=${1:-$(awk '$1 == "image:" && /paroxysmic\/miso:/ {print $2}' deployment.yaml)}
case "$engine" in
    ""|*:pending-release)
        echo "Pin a Miso release or supply a local image as the first argument." >&2
        exit 2
        ;;
esac

# Emulate the shared engines emptyDir.
work=$(mktemp -d)
cleanup() {
    rm -f "$work/engines/miso" "$work/engines/uci-exporter" "$work/engines/uci-exporter.tmp"
    rmdir "$work/engines" "$work"
}
trap cleanup EXIT
mkdir -m 777 "$work/engines"

run() {
    docker run --rm --read-only --user 65532:65532 \
        --cap-drop ALL --security-opt no-new-privileges "$@"
}

# Only the installer needs network access. It checks the pinned SHA-256.
run -v "$work/engines:/engines" -v "$PWD/install-exporter.sh:/install.sh:ro" "$alpine" sh /install.sh
run --network none -v "$work/engines:/engines" --entrypoint cp "$engine" /usr/local/bin/miso /engines/miso
run --network none -i --tmpfs /run/uci:uid=65532,mode=0700 --tmpfs /tmp:size=64m \
    -v "$work/engines:/engines:ro" \
    -v "$PWD/config.yml:/lichess-bot/config/config.yml:ro" \
    -v "$PWD/miso_bridge.py:/lichess-bot/config/miso_bridge.py:ro" \
    --entrypoint python "$bridge" -B - <<'PY'
from contextlib import ExitStack
from datetime import timedelta
import os
import secrets
import subprocess
import time
import urllib.request

import chess.engine
from lib.config import load_config
from config import miso_bridge  # Installs the same engine factory as the pod.
from lib import engine_wrapper, model

os.environ["LICHESS_BOT_TOKEN"] = secrets.token_hex(16)
config = load_config("config.yml")
if config.token != os.environ.pop("LICHESS_BOT_TOKEN"):
    raise SystemExit("Bridge did not load the test token from the environment")


with ExitStack() as stack:
    collector = stack.enter_context(subprocess.Popen([
        "/engines/uci-exporter", "serve", "--socket=/run/uci/events.sock",
    ]))
    stack.callback(collector.terminate)
    for _ in range(100):
        if os.path.exists("/run/uci/events.sock"):
            break
        time.sleep(0.05)
    else:
        raise SystemExit("Collector did not start")

    with engine_wrapper.create_engine(config):
        print("Bridge configuration and engine startup passed.", flush=True)

    for speed, base, inc, clock in [
        ("blitz", 180, 2, "3+2"),
        ("rapid", 600, 5, "10+5"),
        ("correspondence", None, None, "no-clock"),
        ("blitz", 300, 0, "5+0"),
    ]:
        game = model.Game({
            "id": "fixture", "speed": speed, "createdAt": 0,
            "clock": {"initial": base * 1000, "increment": inc * 1000} if base else None,
            "variant": {"name": "Standard"}, "white": {"name": "miso"},
            "black": {"name": "fixture"}, "state": {},
        }, "miso", "https://example.org", timedelta(seconds=20))
        with engine_wrapper.create_engine(config, game) as wrapper:
            board = chess.Board()
            if base:
                limit = chess.engine.Limit(depth=2, white_clock=base, black_clock=base,
                                           white_inc=inc, black_inc=inc)
            else:
                limit = chess.engine.Limit(time=0.05)
            for ply in range(1, 5):
                move = wrapper.engine.play(board, limit).move
                if move not in board.legal_moves:
                    raise SystemExit(f"Illegal move at ply {ply}: {move}")
                board.push(move)

            labels = ('engine="miso"', f'game_type="{speed}"', f'time_control="{clock}"')
            expected = {"uci_search_duration_seconds_count": 4}
            if base:
                expected.update(uci_search_clock_seconds_sum=4 * base,
                                uci_search_opponent_clock_seconds_sum=4 * base,
                                uci_search_increment_seconds_sum=4 * inc)
            else:
                expected["uci_search_movetime_seconds_sum"] = 0.2
            for _ in range(40):
                with urllib.request.urlopen("http://127.0.0.1:9090/metrics", timeout=2) as response:
                    lines = response.read().decode().splitlines()
                values = {line.partition("{")[0]: float(line.split()[-1]) for line in lines
                          if all(label in line for label in labels)}
                if all(values.get(key) == value for key, value in expected.items()):
                    print(f"Four completed searches for {speed} {clock}.")
                    break
                time.sleep(0.05)
            else:
                raise SystemExit(f"Missing searches or incorrect clocks for {speed} {clock}")
PY
