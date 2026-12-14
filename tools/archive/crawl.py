"""Every quest, phase, scene and workspot the game's quests can reach, by
their own imports, from the root quests; names every path met on the way.

    python3 -I tools/archive/crawl.py [--host anya] [--out FILE]

Writes the paths (one per line, sorted) to ~/.cache/tandem/archive/paths.txt.
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import cr2w  # noqa: E402
import rdar  # noqa: E402

ROOTS = [
    "base\\quest\\cyberpunk2077.quest",
    "ep1\\quest\\ep1.quest",
    "ep1\\quest\\ep1.questphase",
]
# Followed: what can hold or start a scene or a workspot.
FOLLOW = (".quest", ".questphase", ".scene", ".workspot")


def crawl(depot: rdar.Depot, roots=ROOTS, log=print):
    seen: set[str] = set()
    names: set[str] = set()
    todo = [r for r in roots if depot.find(r)]
    while todo:
        path = todo.pop()
        if path in seen:
            continue
        seen.add(path)
        data = depot.read(path)
        if not data or data[:4] != b"CR2W":
            continue
        try:
            file = cr2w.Cr2w(data)
        except Exception as error:  # a file we cannot read: named, not followed
            log(f"crawl: {path}: {error}")
            continue
        for imp in file.imports:
            p = imp.path
            names.add(p)
            if p.lower().endswith(FOLLOW) and p not in seen and depot.find(p):
                todo.append(p)
        if len(seen) % 500 == 0:
            log(f"crawl: {len(seen)} read, {len(todo)} to go, {len(names)} names")
    return seen, names


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--host", default=rdar.HOST)
    parser.add_argument("--out", default=str(rdar.CACHE / "paths.txt"))
    args = parser.parse_args()
    depot = rdar.Depot(args.host)
    seen, names = crawl(depot)
    found = sorted({n for n in names | seen if depot.find(n)})
    Path(args.out).write_text("\n".join(found) + "\n")
    print(f"crawl: {len(seen)} files read, {len(found)} paths named -> {args.out}")


if __name__ == "__main__":
    main()
