#!/usr/bin/env python3
"""How long the engine takes to answer us, read from the game logs our runs
keep: the numbers the stand-ins of the engine (tests/scripts' living world,
the simulated games, the fake game) should be as slow as
(docs/research/engine/measurements.md, "Delays").

  tools/engine-delays.py [LOG|FOLDER...]   default: every worktree's
                                           .cache/scenarios

Each row: from a line that asks to the line that shows it done, by player.
Our own steps and the frame time are in it, so a row is an upper bound of the
engine's part. "no end": asked and never seen done before the log ended or it
was asked again, for any reason (the run over, the player gone).
"""

import collections
import datetime
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LINE = re.compile(r"\[(\d{4}-\d\d-\d\d) (\d\d):(\d\d):(\d\d\.\d+)\] \[[^]]*\] \[[^]]*\] \[tandem\] (?:\[script\] )?(.*)")
PAIRS = [
    ("a puppet's body asked -> it animates", r"puppet for player (\d+) is entity", r"poses: player (\d+)'s puppet animates"),
    ("a puppet's body asked -> our controller on it", r"puppet for player (\d+) is entity", r"puppet (\d+): controller attached"),
    ("a car's copy asked -> its driver seated in it", r"player (\d+): drives \S+, copy spawning", r"player (\d+): seated in"),
    ("out of a seat asked -> the controller off", r"vehicle reseat: player (\d+)$", r"puppet (\d+): controller detached"),
    ("out of a seat and in again asked -> seated", r"vehicle reseat: player (\d+)$", r"player (\d+): seated in"),
    ("a puppet hidden for a jump -> shown", r"player (\d+): arriving from", r"player (\d+): arrived, faded in"),
    ("a loading screen in a session", r"our V behind a loading", r"our V out of its loading"),
    ("the plugin loaded -> the main menu", r"tandem \S+ loaded", r"main menu world: "),
    ("the main menu -> closed by the game itself", r"main menu world: ", r"coop: main menu closed"),
    ("the world loaded -> playing", r"campaign: a world loaded", r"playing"),
]
SAID = [
    ("a deletion asked before it could be done -> done", r"deleted ([\d.]+) s after it was asked"),
    ("a vehicle asked -> there (bodies watch)", r"^bodies watch: vehicle .* came ([\d.]+) s after"),
    ("another body asked -> there (bodies watch)", r"^bodies watch: body .* came ([\d.]+) s after"),
    ("a body asked, not there after the wait (bodies watch)", r"^bodies watch: body .* not here yet ([\d.]+) s after"),
    ("a workspot left by its jump -> out of it", r"ran to its exit ([\d.]+) s after its jump"),
    ("a teleport -> settled (whole seconds)", r"^teleport: settled .* after ([\d.]+) s"),
]


def seconds(m):
    return datetime.date.fromisoformat(m[1]).toordinal() * 86400 + int(m[2]) * 3600 + int(m[3]) * 60 + float(m[4])


def read(path, took, lost):
    pairs = [(name, re.compile(a), re.compile(b)) for name, a, b in PAIRS]
    said = [(name, re.compile(p)) for name, p in SAID]
    asked = {}
    with open(path, errors="replace") as log:
        for line in log:
            m = LINE.match(line)
            if not m:
                continue
            at, words = seconds(m), m[5]
            for name, pattern in said:
                n = pattern.search(words)
                if n:
                    took[name].append(float(n[1]))
            for name, begin, end in pairs:
                n = end.match(words)
                if n:
                    since = asked.pop((name, *n.groups()), None)
                    if since is not None:
                        took[name].append(at - since)
                n = begin.match(words)
                # (An NPC's proxy is numbered from 65536: not a player.)
                if n and not (n.groups() and int(n[1]) >= 65536):
                    if (name, *n.groups()) in asked:
                        lost[name] += 1
                    asked[(name, *n.groups())] = at
    for name, *_ in asked:
        lost[name] += 1


def main(argv):
    if argv and argv[0].startswith("-"):
        sys.exit(__doc__)
    places = [Path(a) for a in argv] or sorted({*ROOT.parent.glob("*/.cache/scenarios"), ROOT / ".cache/scenarios"})
    logs = [f for p in places for f in ([p] if p.is_file() else sorted(p.rglob("*.log"))) if p.is_file() or f.name in ("game.log", "partner.log")]
    took, lost = collections.defaultdict(list), collections.Counter()
    for log in logs:
        read(log, took, lost)
    print("| what | seen | least | half by | 9 of 10 by | 99 of 100 by | longest | no end |")
    print("| --- | --- | --- | --- | --- | --- | --- | --- |")
    for name in [p[0] for p in PAIRS] + [p[0] for p in SAID]:
        v = sorted(took[name])
        if v:
            cells = [v[0]] + [v[min(len(v) - 1, int(p * len(v)))] for p in (0.5, 0.9, 0.99)] + [v[-1]]
            print(f"| {name} | {len(v)} | " + " | ".join(f"{c:.2f} s" for c in cells) + f" | {lost[name]} |")
    print(f"\n{len(logs)} logs", file=sys.stderr)


if __name__ == "__main__":
    main(sys.argv[1:])
