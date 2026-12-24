#!/usr/bin/env python3
"""Each placed person once on one game's screen, from its `npc placed` lists.

    tools/placed-once.py LOG [--near 30] [--persist 2] [--min-lists 10]

LOG: a game's log with `npc list: our V at` and `npc placed` lines, list after
list (tools/scenarios/pair-placed-once.sh). For every community entry, in each
list: its own copies (`own`, and `ours` of our own world) say how many people
it posts there; those shown are our own shown ones, the ones this game runs
and the proxies of its members. More shown than there are: one is there
twice; fewer: a post is empty. An entry whose proxies outnumber our own
copies (they are streaming in) is not judged, nor one with a dead one (which
of ours is kept out is the ledger's count).

An entry wrong within --near metres of our V in lists --persist seconds apart
or more fails (exit 1); every wrong one is printed with its times.
"""
import argparse
import datetime
import re
import sys

STAMP = re.compile(r"(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\.\d+)")
HERE = re.compile(r"npc list: our V at (-?[\d.]+) (-?[\d.]+) (-?[\d.]+)")
ROW = re.compile(
    r"npc placed: (ours|proxy|own) (\d+) (\S+) entry (\S+) member (\S+) at "
    r"(-?[\d.]+) (-?[\d.]+) (-?[\d.]+) (\w+)"
)
END = re.compile(r"npc placed: \d+ ours, ")
MEMBERS = 16384  # core regions::kEntryMembers


def when(line):
    stamp = STAMP.search(line)
    return datetime.datetime.strptime(stamp[1], "%Y-%m-%d %H:%M:%S.%f").timestamp() if stamp else 0.0


def lists(path):
    """(time, our V, rows) of each whole list."""
    here, rows = None, []
    with open(path, errors="replace") as log:
        for line in log:
            if at := HERE.search(line):
                here = tuple(map(float, at.groups()))
            elif row := ROW.search(line):
                rows.append(row.groups())
            elif END.search(line):
                yield when(line), here, rows
                rows = []


def number(text):
    return int(text, 16) if text != "-" else 0


def judge(rows):
    """entry -> (record, place, people, shown) for the entries judged."""
    copies = {}
    for kind, _, record, entry, _, x, y, z, state in rows:
        if kind != "proxy" and number(entry):
            copies.setdefault(number(entry), []).append((kind, record, (float(x), float(y), float(z)), state))
    out = {}
    for entry, ours in copies.items():
        member = [
            r for r in rows if number(r[4]) and 0 <= number(r[4]) - entry < MEMBERS and not (r[0] == "ours" and number(r[3]))
        ]
        if len(member) > len(ours) or any(c[3] == "dead" for c in ours) or any(r[8] == "dead" for r in member):
            continue
        shown = sum(c[0] == "ours" or c[3] == "shown" for c in ours) + len(member)
        out[entry] = (ours[0][1], ours[0][2], len(ours), shown)
    return out


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("log")
    parser.add_argument("--near", type=float, default=30.0)
    parser.add_argument("--persist", type=float, default=2.0)
    parser.add_argument("--min-lists", type=int, default=10)
    args = parser.parse_args()
    since, worst, seen, total = {}, {}, set(), 0
    for time, here, rows in lists(args.log):
        total += 1
        wrong = {}
        for entry, (record, at, people, shown) in judge(rows).items():
            if here is None or sum((a - b) ** 2 for a, b in zip(here, at)) > args.near**2:
                continue
            seen.add(entry)
            if shown != people:
                wrong[(entry, "twice" if shown > people else "missing")] = (record, people, shown)
        since = {key: since.get(key, time) for key in wrong}
        for key, what in wrong.items():
            lasted = time - since[key]
            if key not in worst or lasted > worst[key][0]:
                worst[key] = (lasted, what)
    failed = 0
    for (entry, kind), (lasted, (record, people, shown)) in sorted(worst.items(), key=lambda e: -e[1][0]):
        bad = lasted >= args.persist
        failed += bad
        print(f"{'  lasting' if bad else '  short'}: {kind} for {lasted:.1f} s: {record} entry {entry:x}, {shown} shown of {people}")
    print(f"== {len(seen)} entries within {args.near:g} m over {total} lists, {failed} wrong for {args.persist:g} s or more")
    if total < args.min_lists or not seen:
        print(f"== fewer than asked: {total} lists (want {args.min_lists}), {len(seen)} entries near (want 1)")
        failed += 1
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
