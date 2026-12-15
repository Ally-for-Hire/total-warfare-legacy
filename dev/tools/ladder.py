"""Strategy ladder: the current AI against the previous one, on dedicated server clones.

Both bases field the same faction with the same supply and income. One side plays without the newest strategy layer
(base.TW_Previous, read by the layer itself). Each map is played twice with the sides swapped, so a better start does not
count as a better AI. A match goes to the side holding more of the map at the end (within MARGIN: a draw).

    python dev/tools/ladder.py --rounds 8 --maps gm_construct,gm_flatgrass --duration 600
    python dev/tools/ladder.py --self-test

It will not start while the game client is open (the servers would slow it down) unless --game-open says so.
"""
import argparse, json, math, pathlib, subprocess, sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import selftest as S

HERE = pathlib.Path(__file__).resolve().parent
MARGIN = 0.05  # share of the map's worth


def result_of(counters):
    """"new", "prev" or "draw" from a run's counters, or None when the run did not measure them."""
    new, prev = counters.get("ladder_new_share"), counters.get("ladder_prev_share")
    if new is None or prev is None or counters.get("ladder_planned") == 0:  # the newest layer never acted: nothing to compare
        return None
    if abs(new - prev) <= MARGIN:
        return "draw"
    return "new" if new > prev else "prev"


def interval(wins, games, z=1.96):
    """Wilson 95% bounds on a win rate; a draw counts as half a win."""
    if games == 0:
        return 0.0, 1.0
    p = wins / games
    mid = p + z * z / (2 * games)
    spread = z * math.sqrt(p * (1 - p) / games + z * z / (4 * games * games))
    return max(0.0, (mid - spread) / (1 + z * z / games)), min(1.0, (mid + spread) / (1 + z * z / games))


def verdict(tally):
    games = tally["new"] + tally["prev"] + tally["draw"]
    wins = tally["new"] + tally["draw"] / 2
    low, high = interval(wins, games)
    word = "stronger" if low > 0.5 else "weaker" if high < 0.5 else "not shown either way"
    rate = wins / games if games else 0.0
    return (f"new AI vs previous: {tally['new']} won, {tally['prev']} lost, {tally['draw']} drawn of {games}; "
            f"win rate {rate:.0%} (95% {low:.0%} to {high:.0%}): {word}")


def self_test():
    assert result_of({"ladder_new_share": 0.6, "ladder_prev_share": 0.2}) == "new"
    assert result_of({"ladder_new_share": 0.2, "ladder_prev_share": 0.6}) == "prev"
    assert result_of({"ladder_new_share": 0.30, "ladder_prev_share": 0.33}) == "draw"
    assert result_of({}) is None
    assert result_of({"ladder_new_share": 0.6, "ladder_prev_share": 0.2, "ladder_planned": 0}) is None
    low, high = interval(30, 30)
    assert low > 0.85 and high == 1.0
    assert "not shown" in verdict({"new": 3, "prev": 2, "draw": 0})
    assert "stronger" in verdict({"new": 28, "prev": 4, "draw": 0})
    assert "weaker" in verdict({"new": 4, "prev": 28, "draw": 0})
    print("ladder self-test: ok")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--rounds", type=int, default=8, help="paired rounds; each map is played twice per round")
    ap.add_argument("--maps", default="gm_construct,gm_flatgrass")
    ap.add_argument("--duration", type=int, default=600)
    ap.add_argument("--units", type=int, default=3)
    ap.add_argument("--tag", default="ladder")
    ap.add_argument("--game-open", action="store_true", help="run beside an open game: the player has said they are not using it")
    ap.add_argument("--self-test", action="store_true")
    args = ap.parse_args()
    if args.self_test:
        return self_test()
    if S.running("gmod.exe") and not args.game_open:
        sys.exit("not started: the game is open (run the ladder while nobody is playing)")
    tally = {"new": 0, "prev": 0, "draw": 0}
    for n in range(args.rounds):
        for side in ("Red", "Blue"):  # the side that plays the previous AI
            tag = f"{args.tag}-{n + 1}-{side}"
            subprocess.run([sys.executable, str(HERE / "swarm.py"), "--maps", args.maps, "--tag", tag, "--duration",
                            str(args.duration), "--units", str(args.units), "--seed", str(1000 + n), "--ladder", side])
            for run in sorted((HERE / "runs").glob(tag + "-*")):
                try:
                    counters = json.loads((run / "result.json").read_text(encoding="utf-8", errors="replace"))["counters"]
                except (OSError, ValueError, KeyError):
                    counters = {}
                won = result_of(counters)
                print(f"[{run.name}] {won or 'no measurement'}")
                if won:
                    tally[won] += 1
            print(verdict(tally))


if __name__ == "__main__":
    main()
