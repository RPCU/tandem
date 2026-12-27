#!/usr/bin/env python3
"""Every scenario against a game that goes wrong in one general way: it must
fail, or say STAGING FAILED. One that passes proves nothing about that.

  mutate.py [-j N] [--kinds K,K] [--json FILE] NAME...   (all: every story)

The kinds, and what is wanted of the scenario:
  healthy   the story as learnt                          passes
  mute      takes every command, says none of its lines  fails
  missing   one line a bare look reads never comes       fails (a run a line)
  old       it was said before the scenario only         fails (a run a line)
  empty     one query answers nothing                    fails (a run a query,
            but for one whose value is only written down)
  dead      the process is gone half-way                 fails
  frozen    alive, takes no command from half-way on     fails
  gone      the process is gone once the last line the   fails
            scenario waits for has come
  refused   one command is taken and not known           fails (a run a command)
  stuck     the pilot's car or V does not get going      fails
  slow      every line comes 3 s later                   passes
  laggy     every query is answered 0.4 s later          passes
  tenth     the engine takes what one in ten of its      passes: a wait that
            answers took at least (engine.py)            fails is too short
  worst     one thing the engine does takes its longest  told only (a run each)
  rotated   the log rotates half-way                     passes
  late      the partner's or mock player's join takes 12 s   passes
  twice     every line is said twice                     told only
"""

import argparse
import concurrent.futures
import copy
import json
import re
import sys
import time
from pathlib import Path

import engine
import stage

HERE = Path(__file__).resolve().parent
MUST_PASS = {"healthy", "slow", "laggy", "tenth", "rotated", "late"}
KINDS = ["healthy", "mute", "missing", "old", "empty", "dead", "frozen", "gone", "refused", "stuck", "slow", "laggy", "tenth", "worst", "rotated", "late", "twice"]
# The harness's own commands: refused, they are caught there (or are not the scenario's).
HARNESS = re.compile(r"^\w*:(test |teleport |degraded$|coop (leave|join|host|status)|\(mark\)|start$|key |peer |pilot |god )|^:")
STAGING = "STAGING FAILED"


class Mutation:
    """Nothing wrong; each kind overrides what it bends."""

    lag = 0.0  # s, from a query to its answer

    def __init__(self, half=0):
        self.half = half
        self.done = False

    def reached(self, world):
        return len(world.trace) >= self.half

    def deaf(self, world, game):
        return False

    def lines(self, world, game, text):
        return [text]

    def delay(self, world, entry):
        return entry[2]

    def engine(self, line):
        return 0.0

    def unreachable(self, world):
        return False

    def unwritten(self, world, game):
        return False

    def stuck(self, world):
        return False


class Laggy(Mutation):
    lag = 0.4


class Stuck(Mutation):
    def stuck(self, world):
        return True


class Dead(Mutation):
    def deaf(self, world, game):
        if self.reached(world) and game.name == "a" and not self.done:
            self.done = True
            game.stop()
        return self.done and game.name == "a"


class Frozen(Mutation):
    def deaf(self, world, game):
        return self.reached(world) and game.name == "a"

    def lines(self, world, game, text):
        return [] if self.deaf(world, game) else [text]


class Slow(Mutation):
    def delay(self, world, entry):
        return entry[2] + 3


class Engine(Mutation):
    """The real engine's times (engine.py): column 0, all at one in ten;
    1, one thing at its longest."""

    def __init__(self, column, only=None):
        super().__init__()
        self.column, self.only = column, only

    def engine(self, line):
        return engine.delay(line, self.column, self.only)

    def delay(self, world, entry):
        return entry[2] + self.engine(entry[1])


class Rotated(Mutation):
    def deaf(self, world, game):
        if self.reached(world) and not self.done:
            self.done = True
            for each in world.games.values():
                if each.log:
                    each.rotate()
        return False


class Twice(Mutation):
    def lines(self, world, game, text):
        return [text, text]


def entries(story, name):
    """The lines a bare look reads (since | grep, await, awk…). One that
    `expect` or its like waits for fails the scenario by itself when it does
    not come, and is read from the mark: the helpers' own runs say so once."""
    helpers = r"^\s*(?:expect\w*|await_report|await_preport|loaded)\b.*"
    texts = (stage.ROOT / f"tools/scenarios/{name}.sh").read_text() + (stage.ROOT / "tools/scenario.sh").read_text()
    waited = "\n".join(re.findall(helpers, texts, re.M)).split("\n")
    return [
        (moment, n) for moment, said in story["says"].items() for n, entry in enumerate(said)
        if not any(entry[3] in line for line in waited)
    ]


def answers(pattern, text, line):
    """Would the look that `text` answers be met by this line as well?"""
    if line == text:
        return True
    try:
        return bool(re.search(pattern, text) and re.search(pattern, line))
    except re.error:
        return False


def only_told(text, what):
    """The query's variables are read by note and echo alone."""
    names = set(re.findall(rf"^\s*p?query (\w+) {re.escape(what)}\s*$", text, re.M))
    used = [line for line in text.splitlines() if any(re.search(rf"\$\{{?{n}\b", line) for n in names)]
    return bool(names) and all(re.match(r"\s*(note|echo)\b", line) for line in used)


def cases(name, story, trace, asked, kinds):
    """(kind, what, story, mutation, join delay) of each run."""
    seen = set()
    half = max(1, len(trace) * 2 // 3)
    for kind in kinds:
        if kind in ("healthy", "late"):
            yield kind, "", story, None, 12.0 if kind == "late" else 1.0
        elif kind == "tenth":
            yield kind, "", story, Engine(0), 1.0
        elif kind == "gone":
            # (Before the harness's own words at the end: the registry asked,
            # the session left.)
            ends = [n for n, moment in enumerate(trace) if re.search(r":(degraded|coop leave)\b", moment)]
            yield kind, "", story, Dead(ends[0] if ends else len(trace)), 1.0
        elif kind == "stuck":
            if any(moment.startswith(":pilot ") for moment in trace):
                yield kind, "", story, Stuck(), 1.0
        elif kind == "worst":
            lines = [e[1] for said in story["says"].values() for e in said] + ["teleport: settled at "]
            for what, pattern, *_ in engine.DELAYS:
                if any(re.search(pattern, line) for line in lines):
                    yield kind, what, story, Engine(1, what), 1.0
        elif kind == "mute":
            yield kind, "", {**story, "says": {}}, None, 1.0
        elif kind in ("missing", "old"):
            for moment, n in entries(story, name):
                bent = copy.deepcopy(story)
                who, text, _, pattern, *_ = bent["says"][moment].pop(n)
                # (With every other line there that would answer the same look:
                # a story of two calls of one command says its line twice, and
                # the second hid the loss of the first, coop-menu-walk.)
                bent["says"][moment] = [e for e in bent["says"][moment] if e[0] != who or not answers(pattern, text, e[1])]
                if kind == "old":
                    if who.startswith("peer"):
                        continue
                    bent["says"].setdefault(f"{who}:start#1", []).append([who, text, 0.0, pattern])
                yield kind, f"{who}: {pattern}", bent, None, 1.0
        elif kind == "empty":
            text = (stage.ROOT / f"tools/scenarios/{name}.sh").read_text()
            for key in sorted({k for k, _, _ in asked}):
                if only_told(text, key.split(":", 1)[1]):
                    continue
                if key.split(":", 1)[1] in ("players", "world", "world sim", "busy", "settle"):
                    continue
                bent = copy.deepcopy(story)
                bent["answers"][key] = [""]
                yield kind, key, bent, None, 1.0
        elif kind == "refused":
            for moment in dict.fromkeys(trace):
                key = moment.rsplit("#", 1)[0]
                moment = moment if story["says"].get(moment) else key
                if HARNESS.search(key) or not story["says"].get(moment) or moment in seen:
                    continue
                seen.add(moment)
                bent = copy.deepcopy(story)
                bent["says"].pop(moment)
                yield kind, moment, bent, None, 1.0
        else:
            yield kind, "", story, {"dead": Dead, "frozen": Frozen, "slow": Slow, "laggy": Laggy, "rotated": Rotated, "twice": Twice}[kind](half), 1.0


def verdict(kind, run):
    """"" when the scenario did as wanted, else what it did."""
    passed, staging = run.status == 0, STAGING in run.output
    if run.status is None:
        return "never ends: " + run.why()
    if kind in MUST_PASS:
        return "" if passed or staging else run.why()
    if kind == "worst":
        return "" if passed else ("staging: " if staging else "") + run.why()
    if kind == "twice":
        return "" if not passed else "passes"
    return "passes" if passed else ""


def one(job, limit=0):
    """(name, runs, what it did not do as wanted, runs left out after limit seconds)."""
    name, folder, kinds = job[:3]
    limit, begun = (job[3] if len(job) > 3 else limit), time.monotonic()
    story = json.loads((Path(folder) / f"{name}.json").read_text())
    found = []
    base = stage.run(name, story)
    if base.status != 0:
        return name, 1, [("healthy", "", base.why())], 0
    done = 1
    todo = list(cases(name, story, base.world.trace, base.world.asked, [k for k in kinds if k != "healthy"]))
    for n, (kind, what, bent, mutation, joins) in enumerate(todo):
        if limit and time.monotonic() - begun > limit:
            return name, done, found, len(todo) - n
        run = stage.run(name, bent, mutation, join_delay=joins)
        done += 1
        said = verdict(kind, run)
        if said:
            found.append((kind, what, said))
    return name, done, found, 0


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("-j", type=int, default=1)
    ap.add_argument("--kinds", default=",".join(KINDS))
    ap.add_argument("--stories", type=Path, default=HERE / "stories")
    ap.add_argument("--json", type=Path)
    ap.add_argument("--limit", type=int, default=0, help="no new run of a scenario after this many seconds")
    ap.add_argument("names", nargs="+")
    args = ap.parse_args()
    names = sorted(p.stem for p in args.stories.glob("*.json")) if args.names == ["all"] else args.names
    stage.prepare()
    kinds, runs, bad = args.kinds.split(","), 0, 0
    with concurrent.futures.ProcessPoolExecutor(args.j) as pool:
        for name, done, found, left in pool.map(one, [(n, str(args.stories), kinds, args.limit) for n in names]):
            runs += done
            told = [f for f in found if f[0] != "twice"]
            bad += bool(told)
            print(f"{'ok ' if not told else 'BAD'} {name} ({done} runs{f', {left} left out' if left else ''})", flush=True)
            for kind, what, said in found:
                print(f"    {kind}{' ' + what if what else ''}: {said}", flush=True)
            if args.json:
                with open(args.json, "a") as f:
                    f.write(json.dumps([name, done, found]) + "\n")
    print(f"== {len(names) - bad}/{len(names)} scenarios hold, {runs} runs")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
