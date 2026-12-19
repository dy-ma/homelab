#!/bin/sh
# Check a local build or the pinned release without an account or cluster access.
set -eu
cd "$(dirname "$0")"

kubectl kustomize . >/dev/null
bridge=$(awk '$1 == "image:" && /lichess-bot-devs\/lichess-bot:/ {print $2}' deployment.yaml)
engine=${1:-$(awk '$1 == "image:" && /paroxysmic\/miso:/ {print $2}' deployment.yaml)}
case "$engine" in
    ""|*:pending-release)
        echo "Pin a Miso release or supply a local image as the first argument." >&2
        exit 2
        ;;
esac

# Emulate the shared emptyDir. Only this temporary directory is writable.
work=$(mktemp -d)
trap 'rm -f "$work/engines/miso"; rmdir "$work/engines" "$work"' EXIT
mkdir -m 777 "$work/engines"
run() {
    docker run --rm --network none --read-only --user 65532:65532 \
        --cap-drop ALL --security-opt no-new-privileges "$@"
}
run -v "$work/engines:/engines" --entrypoint cp "$engine" /usr/local/bin/miso /engines/miso
run -i --tmpfs /tmp:size=64m -v "$work/engines:/engines:ro" \
    -v "$PWD/config.yml:/lichess-bot/config/config.yml:ro" \
    --entrypoint python "$bridge" - <<'PY'
import os
import secrets

import chess.engine
from lib.config import load_config
from lib.engine_wrapper import create_engine

os.environ["LICHESS_BOT_TOKEN"] = secrets.token_hex(16)
config = load_config("config.yml")
if config.token != os.environ.pop("LICHESS_BOT_TOKEN"):
    raise SystemExit("Bridge did not load the test token from the environment")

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
PY
