#!/usr/bin/env python3
"""A scenario rehearsed before it takes a game: its own steps, by the real
tools/scenario.sh and game.sh, against a program that stands in for the games
(docs/architecture/testing.md, "A scenario rehearsed").

  rehearse.py [-j N] NAME...          (task rehearse -- NAME...)
  rehearse.py [-j N] --changed REV    the scenarios changed since REV (CI)

First it learns what a healthy game says there (learn.py: a real line of this
machine's kept logs where one fits, else the shortest the wait accepts). Then
the scenario plays on that and must pass, and on games that go wrong and must
not: one that says nothing, one gone or frozen half-way, one gone as the last
line has come, a pilot that does not
get going. Those are "WRONG", exit 1. A line or an answer that never comes and
the scenario passes all the same is told ("blind to"), a hole or on purpose:
no failure. One that cannot be learnt says why ("not rehearsed"), no failure
either: it proves nothing about the scenario, but that bash found no mistake
in it as far as it came (one is "WRONG").

It has no engine and runs none of our scripts: a pass here says nothing about
the mod, nor that the game says a line at all.
"""

import argparse
import concurrent.futures
import glob
import json
import os
import subprocess
import sys
import tempfile
import time
from pathlib import Path

import corpus
import learn
import mutate
import stage

HARD = ("healthy", "mute", "dead", "frozen", "gone", "stuck")
TOLD = ("missing", "empty", "refused")
KEPT = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "tandem/harness-corpus.pickle"
# Played beside the others: one of them that does not hold means the rehearsal
# itself does not work here (each game was refused on CI's first run, and three
# scenarios "not rehearsed" were a green job).
CONTROLS = ("glass-guest", "drive")
# (On a game that answers late, too: what is learnt here must not rest on this
# machine's speed, `drive` 2026-12-27.)
LEARN, LIMIT = 150, 240  # s of learning, of bends, a scenario


def lines_of_real_games():
    """The corpus of this machine's kept logs, a day old at most (None: no logs)."""
    if KEPT.exists() and time.time() - KEPT.stat().st_mtime < 86400:
        return KEPT
    # (The main checkout's and every worktree's.)
    common = subprocess.run(["git", "rev-parse", "--path-format=absolute", "--git-common-dir"], cwd=stage.HERE, capture_output=True, text=True, check=True).stdout.strip()
    top = Path(common).parent
    logs = {}
    for path in glob.glob(f"{top}/.cache/scenarios/*/*.log") + glob.glob(f"{top}/.claude/worktrees/*/.cache/scenarios/*/*.log"):
        if Path(path).name in ("game.log", "partner.log"):
            logs[Path(path).parent.name, Path(path).name, os.path.getsize(path)] = path
    if not logs:
        return None
    KEPT.parent.mkdir(parents=True, exist_ok=True)
    made = KEPT.with_suffix(f".{os.getpid()}")
    corpus.build(made, sorted(logs.values()))
    made.replace(KEPT)
    return KEPT


def one(job):
    name, kept, folder, more = job
    _, story, why, _ = learn.one((name, kept, LEARN, folder))
    if not story:
        if stage.MISTAKE.search(why):
            return name, "", 1, [("healthy", "", why)]
        return name, why, 0, []
    (folder / f"{name}.json").write_text(json.dumps(story))
    try:
        _, runs, found, _ = mutate.one((name, str(folder), [*HARD, *more, *TOLD], LIMIT))
    except Exception as error:  # noqa: BLE001 (reported per scenario)
        return name, f"mutate.py: {error!r}", 0, []
    return name, "", runs, found


# (The harness passed over any failed command that was not its own `fail`:
# `run NAME || status=$?` puts set -e out of force in all it calls, 2026-12-26;
# tools/scenario.sh, gave_up.)
PLANTED = """# Planted: a helper that is none
# shellcheck shell=bash disable=SC2317
ensure host
expcet 'playing' 5
note 'went on past it'
"""


def passes_over():
    """Whether the harness goes on past a command that is none."""
    (stage.SHARED / "tree/tools/scenarios/zz-planted.sh").write_text(PLANTED)
    run = stage.run("zz-planted", {"games": ["a", "b"], "says": {}, "answers": {}})
    return run.status == 0 or "went on past it" in run.output or "expcet: command not found" not in run.output


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("-j", type=int, default=2)
    ap.add_argument("--changed", metavar="REV")
    ap.add_argument("--controls", action="store_true", help="and two that are known to hold: exit 2 when they do not")
    ap.add_argument("names", nargs="*")
    args = ap.parse_args()
    names = args.names
    if args.changed:
        out = subprocess.run(["git", "diff", "--name-only", "--diff-filter=AMR", f"{args.changed}...HEAD", "--", "tools/scenarios"], cwd=stage.ROOT, capture_output=True, text=True, check=True)
        names = sorted({Path(p).stem for p in out.stdout.split() if p.endswith(".sh")})
    unknown = set(names) - set(stage.scenarios())
    if unknown:
        sys.exit(f"rehearse: no scenario {' '.join(sorted(unknown))}")
    controls = [n for n in CONTROLS if args.changed is not None or args.controls]
    if not names and not controls:
        print("rehearse: no scenario to rehearse")
        return 0
    names = [*names, *(n for n in controls if n not in names)]
    kept = lines_of_real_games()
    stage.prepare()
    wrong = blind = skipped = 0
    broken = []
    with tempfile.TemporaryDirectory() as folder, concurrent.futures.ProcessPoolExecutor(args.j) as pool:
        for name, why, runs, found in pool.map(one, [(n, kept, Path(folder), ("laggy",) if n in controls else ()) for n in names]):
            hard = [f for f in found if f[0] in (*HARD, "laggy")]
            told = [f for f in found if f[0] in TOLD]
            wrong, blind, skipped = wrong + bool(hard), blind + bool(told), skipped + bool(why)
            if name in controls and (why or hard):
                broken.append(name)
            print(f"{name}: " + (f"not rehearsed: {why[:200]}" if why else f"{'WRONG' if hard else 'holds'} ({runs} runs)"), flush=True)
            for kind, what, said in hard:
                print(f"  WRONG: {kind}{' ' + what if what else ''}: {said}", flush=True)
            for kind, what, said in told:
                print(f"  blind to: {kind} {what}", flush=True)
    print(f"rehearse: {wrong} wrong, {len(names) - wrong - skipped} hold ({blind} with something they are blind to), {skipped} not rehearsed")
    if controls and passes_over():
        print("rehearse: tools/scenario.sh goes on past a command that does not exist (or never came to it)")
        return 2
    if broken:
        run = stage.run(broken[0], {"games": ["a", "b"], "says": {}, "answers": {}})
        print(f"rehearse: {' and '.join(broken)}, known to hold, did not: the rehearsal does not work here. {broken[0]} on a silent game:\n{run.output[-3000:]}")
        return 2
    return 1 if wrong else 0


if __name__ == "__main__":
    sys.exit(main())
