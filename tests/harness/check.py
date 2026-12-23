#!/usr/bin/env python3
"""Every scenario has a story, passes on it, and fails on a silent game
(docs/architecture/testing.md, "The fake game").

  check.py [--shard I/N] [--changed REV]

A scenario with no story is learnt (learn.py NAME) or stands in
stories.none with the reason; that list only shrinks. Those changed since
REV are bent in every way mutate.py knows.
"""

import argparse
import subprocess
import sys
from pathlib import Path

import mutate
import stage

HERE = Path(__file__).resolve().parent


def without_story():
    lines = (HERE / "stories.none").read_text().splitlines()
    return {line.split(":", 1)[0] for line in lines if line and not line.startswith("#")}


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--shard", default="1/1")
    ap.add_argument("--changed", metavar="REV")
    args = ap.parse_args()
    names = stage.scenarios()
    there = {p.stem for p in (HERE / "stories").glob("*.json")}
    none, wrong = without_story(), []
    wrong += [f"{n}: no story: python3 tests/harness/learn.py {n}" for n in names if n not in there | none]
    wrong += [f"{n}: has a story: take it out of stories.none" for n in sorted(none & there)]
    wrong += [f"{n}: no such scenario any more (its story, or its line in stories.none)" for n in sorted((none | there) - set(names))]
    changed = set()
    if args.changed:
        out = subprocess.run(["git", "diff", "--name-only", args.changed, "--", "tools/scenarios"], cwd=stage.ROOT, capture_output=True, text=True, check=True)
        changed = {Path(p).stem for p in out.stdout.split()}
    part, parts = map(int, args.shard.split("/"))
    stage.prepare()
    for name in [n for n in names if n in there][part - 1::parts]:
        kinds = mutate.KINDS if name in changed else ["healthy", "mute"]
        _, runs, found, _ = mutate.one((name, str(HERE / "stories"), kinds))
        found = [f for f in found if f[0] != "twice"]
        print(f"{'BAD' if found else 'ok '} {name} ({runs} runs)", flush=True)
        for kind, what, said in found:
            wrong.append(f"{name}: {kind}{' ' + what if what else ''}: {said}")
    for line in wrong:
        print(line, file=sys.stderr)
    print(f"== {len(wrong)} to look at" if wrong else "== every scenario holds")
    return 1 if wrong else 0


if __name__ == "__main__":
    sys.exit(main())
