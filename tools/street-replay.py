#!/usr/bin/env python3
"""A street a real run saw, played to our game outside the game: what would its
player have seen?

  tools/street-replay.py [CASE.street...] [--every S] [--keep FOLDER]
        plays each (default: tests/data/streets) and says what was seen, a line a case;
        exit 1 when the judge of a run (tools/run-judge.py) finds something wrong
  tools/street-replay.py cut RUNS.log SHOWS.log OUT.street "WHERE FROM"
        a case out of the two logs of a run with `street list` in them:
        the game that runs the street, the one that shows it
  tools/street-replay.py compare RUNS.log SHOWS.log CASE.street [--every S]
        the numbers of the real run beside its replay's: is the replay to be believed?

The case is what the street did: each car as it was announced, its places, its
end, who sat in it, and where our V was. A real endpoint says it to our whole
scripts on the plugin's own natives (the script bench, docs/architecture/
script-bench.md); the engine's part, a body made and a seat taken, is the
living world's (tests/scripts/Street.reds). The two logs it writes are read as
a real run's are.

A case's `# own: X Y Z YAW[ all];…` line: vehicles our V left standing there
(`all`: its own one, which every game has). `# joins: X Y Z YAW;…`: where the
engine put each standing car handed to us as it joined the lanes, in turn.

--every S  one seat every S seconds, whatever core says (1: as until #1409)

Needs the game's script bundle and the plugin's Linux build (tools/bench-lib.sh
fetch); exit 3 without them. What it cannot see: docs/architecture/testing.md,
"A recorded street".
"""

import importlib.util
import os
import re
import statistics
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CASES = ROOT / "tests/data/streets"


def judge():
    spec = importlib.util.spec_from_file_location("run_judge", ROOT / "tools/run-judge.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def cut(runs, shows, out, where):
    tool = judge()
    theirs, ours = tool.Log(runs), tool.Log(shows)
    start = max(theirs.lines[0][0], ours.lines[0][0])
    end = min(theirs.end, ours.end)
    rows = []

    def say(now, kind, *words):
        if now <= end:
            rows.append((max(0.0, now - start), kind, " ".join(str(w) for w in words)))

    announced, gone = {}, {}
    for now, said in ours.lines:
        if match := re.match(r"street: vehicle (\d+) \S+ of player \d+ \(flags (\d+)\) spawning at \((\S+), (\S+), (\S+)\)", said):
            announced.setdefault(match[1], (now, match.groups()[2:], match[2]))
    for now, said in theirs.lines:
        if match := re.match(r"street: vehicle (\d+) \S+ (?:no longer shared|of ours left our world)", said):
            gone.setdefault(match[1], now)
        elif match := re.match(r"street: vehicle 0x([0-9a-f]+) given to player", said):
            gone.setdefault(str(int(match[1], 16)), now)
    seen = set()
    for now, here, cars in tool.lists(theirs):
        say(now, "H", *here)
        for car, one in cars.items():
            if not one["ours"] or not one["at"] or now >= gone.get(car, end + 1):
                continue
            if car not in seen:
                seen.add(car)
                # (Shared before it was first listed: from its body's line on the other game.)
                first, at, flags = announced.get(car, (now, one["at"], "0"))
                if first < now:
                    say(first, "C", car, *at, flags, one["yaw"])
                    say(now, "P", car, *one["at"])
                else:
                    say(now, "C", car, *one["at"], flags, one["yaw"])
            else:
                say(now, "P", car, *one["at"])
    # Those that came and went between two lists.
    for car, (now, at, flags) in announced.items():
        if car not in seen and now < gone.get(car, 0):
            seen.add(car)
            say(now, "C", car, *at, flags, 0.0)
    for car in seen & gone.keys():
        say(gone[car], "G", car)
    for now, here, _ in tool.lists(ours):
        say(now, "V", *here)
    told = set()
    for now, said in theirs.lines:
        if match := re.match(r"npcs: (\d+) sits in (\S+) of shared vehicle (\d+)", said):
            if match[1] not in told and match[3] in seen:
                told.add(match[1])
                say(now, "R", match[1], match[3], match[2])
    # (At one moment: the car before who sits in it, its end last.)
    rows.sort(key=lambda row: (row[0], "HVCPRG".index(row[1])))
    with open(out, "w") as file:
        file.write(f"# {where}\n# Written by tools/street-replay.py cut; the lines: bench/src/partner.cpp, Street.\n")
        for now, kind, words in rows:
            words = re.sub(r"-?\d+\.\d+", lambda number: f"{float(number[0]):.2f}", words)
            file.write(f"{kind} {now:.2f} {words}\n")
    print(f"{out}: {len(seen)} cars, {len(told)} riders, {end - start:.0f} s")


def numbers(tool, runs, shows):
    """What a player saw of the street's riders, by the two logs."""
    theirs, ours = tool.Log(runs), tool.Log(shows)
    waits, never = tool.waits(theirs, ours)
    out = {"riders with a body": len(waits), "never seated": never}
    sat = sorted(wait for wait, done in waits if done)
    if sat:
        out |= {"to the seat, median s": statistics.median(sat), "75 %": sat[int(0.75 * len(sat))], "90 %": sat[int(0.9 * len(sat))], "longest": sat[-1]}
    lists = tool.lists(ours), tool.lists(theirs)
    for near in (25, 50):
        seen, empty = tool.empties(*lists, near)
        out |= {f"moving cars within {near} m": seen, f"empty, % ({near} m)": 100 * empty / max(seen, 1)}
    return out


def play(case, folder, every):
    own = re.search(r"^# own: (.*)$", case.read_text(), re.M)
    joins = re.search(r"^# joins: (.*)$", case.read_text(), re.M)
    env = {**os.environ, "TANDEM_BENCH_LOGS": str(folder), "TANDEM_STREET": str(case), "TANDEM_STREET_EVERY": str(every), "TANDEM_STREET_OWN": own[1] if own else "", "TANDEM_STREET_JOINS": joins[1] if joins else ""}
    done = subprocess.run([ROOT / "tools/scripts-test.sh", "TandemVmTestRealReplay"], env=env, capture_output=True, text=True)
    if done.returncode:
        said = [line for line in (done.stdout + done.stderr).splitlines() if re.match(r"FAIL|FAILED|\[ERROR|Error|error", line)]
        sys.stderr.write("\n".join(said[:20]) + "\n")
        sys.exit("street-replay: the replay itself failed (above)")
    return folder / "game.log", folder / "partner.log"


def ready():
    base = Path(os.environ.get("TANDEM_REDSCRIPT_BASE", Path.home() / ".cache/tandem/redscript-base"))
    if not base.exists():
        print("street-replay: no script bundle of the game here: not run")
        sys.exit(3)
    if "TANDEM_BENCH_LIB" not in os.environ:
        found = subprocess.run([ROOT / "tools/bench-lib.sh", "fetch"], capture_output=True, text=True)
        if found.returncode:
            print(f"street-replay: {found.stderr.strip()}: not run")
            sys.exit(3)
        os.environ["TANDEM_BENCH_LIB"] = found.stdout.strip().splitlines()[-1]


def main():
    words, options = [], {}
    rest = iter(sys.argv[1:])
    for word in rest:
        if word in ("--every", "--keep"):
            options[word] = next(rest)
        else:
            words.append(word)
    if words[:1] == ["cut"] and len(words) == 5:
        return cut(*words[1:])
    if "--help" in words or words[:1] == ["cut"]:
        sys.exit(__doc__)
    tool = judge()
    ready()
    every = float(options.get("--every", 0))
    real = None
    if words[:1] == ["compare"]:
        real, words = words[1:3], words[3:]
    wrong = 0
    for i, case in enumerate(words or sorted(CASES.glob("*.street"))):
        case = Path(case).resolve()
        with tempfile.TemporaryDirectory() as made:
            folder = Path(options.get("--keep", made)) / case.stem
            folder.mkdir(parents=True, exist_ok=True)
            if i:
                os.environ["NOCOMPILE"] = "1"
            logs = play(case, folder, every)
            found = numbers(tool, *logs)
            if real:
                was = numbers(tool, *real)
                for name in was:
                    print(f"{name:28} real {was[name]:8.1f}   replayed {found.get(name, 0):8.1f}")
                continue
            rows = [row for row in tool.judge(*logs) if row[1] == "partner" and row[0] == "FAIL"]
            wrong += bool(rows)
            what = "; ".join(f"{name}: {said}" for _, _, name, said in rows)
            print(f"{case.stem}: {'WRONG: ' + what if rows else 'right'} ({found['riders with a body']} riders, {found['never seated']} never seated, {found['empty, % (25 m)']:.0f} % of the moving cars within 25 m empty)")
    return 1 if wrong else 0


if __name__ == "__main__":
    sys.exit(main())
