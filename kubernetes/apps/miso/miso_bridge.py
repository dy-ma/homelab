"""Start lichess-bot with separate UCI counters for each starting clock."""

from lib import engine_wrapper
from lib.lichess_bot import start_program


def game_labels(game):
    speed = game.speed
    if speed == "correspondence":
        return speed, "no-clock"
    if speed not in ("ultraBullet", "bullet", "blitz", "rapid", "classical"):
        return "unknown", "unknown"

    base = game.clock_initial.total_seconds()
    increment = game.clock_increment.total_seconds()
    # Lichess displays whole minutes for the base and seconds for the increment.
    initial = f"{base / 60:g}" if base % 60 == 0 else f"{base:g}s"
    return speed, f"{initial}+{increment:g}"


create_engine = engine_wrapper.create_engine


def create_labeled_engine(engine_config, game=None):
    # The startup probe has no game. Never mutate shared options between games.
    if game is not None:
        speed, clock = game_labels(game)
        options = engine_config.engine.interpreter_options.copy()
        separator = options.index("--")
        options[separator:separator] = [
            f"--game-type={speed}", f"--time-control={clock}",
        ]
        engine = engine_config.engine.config | {"interpreter_options": options}
        engine_config = engine_config | {"engine": engine}
    return create_engine(engine_config, game)


# lichess-bot spawns workers, so install the hook when each worker imports us.
engine_wrapper.create_engine = create_labeled_engine

if __name__ == "__main__":
    start_program()
