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
    --entrypoint python "$bridge" - <<'PY'
from contextlib import ExitStack
import os
import secrets
import subprocess
import time
import urllib.request

import chess.engine
from lib.config import load_config
from lib.engine_wrapper import create_engine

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

    with create_engine(config) as wrapper:
        print("Bridge configuration and engine startup passed.", flush=True)
        board = chess.Board()
        for ply in range(1, 5):
            try:
                move = wrapper.engine.play(board, chess.engine.Limit(depth=2)).move
            except chess.engine.EngineError as exc:
                raise SystemExit(f"UCI failure at ply {ply}: {exc}") from exc
            if move not in board.legal_moves:
                raise SystemExit(f"Illegal move at ply {ply}: {move}")
            board.push(move)
        print("Four legal plies:", " ".join(move.uci() for move in board.move_stack))

        for _ in range(40):
            with urllib.request.urlopen("http://127.0.0.1:9090/metrics", timeout=2) as response:
                lines = response.read().decode().splitlines()
            if any(line.startswith('uci_searches_total{engine="miso",') and 'outcome="completed"' in line
                   for line in lines):
                print("Received completed Miso searches on /metrics.")
                break
            time.sleep(0.05)
        else:
            raise SystemExit("No completed Miso searches on /metrics")
PY
