#!/usr/bin/env python3
"""What a long run's log tells that no scenario waited for (soak-host).

    tools/soak-watch.py GAME.log        ("-": standard input)

A line for each watch, "ok", "FAIL" or "--" (nothing in the log to judge
by); status 1 when one fails.

- records: the record watch (plugin/src/engine/record_watch.cpp, one line a
  second with test = on) says "destroyed", or a strong count of 0 or over
  1000: freed memory read as a count (2026-12-24 06:03: 2255047960, 7 s
  before "destroyed"). One bad line is enough: an ordinary one came in
  between.
- controller: a partner out of a seat, "on foot", whose movement controller is not back
  within 5 s, and who neither sits again nor leaves meanwhile (its puppet
  stays where it was, or goes astray).
- doubles: a car of one record twice within 1.5 m on this screen in two
  `street list`s in a row, 4 s or more apart. Only what this game lists: a
  double on the partner's screen, and people (alike in a crowd), are not
  seen here.
- slow ticks: how many a minute and the longest (perf's lines, one a second
  at most: those between are counted too). A figure, never a failure.
"""

import datetime
import math
import re
import sys

STAMP = re.compile(r"\[(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\.\d+)\]")
COUNT = re.compile(r", ([^,:]+(?::[^,:]+)*): strong (\d+) weak \d+")
FOOT = re.compile(r"\] player (\d+): on foot\s*$")
BACK = re.compile(r"\] player (\d+): on foot again, movement controller back \(true\)|\] puppet (\d+): controller attached")
# It sits (again); its body is made anew, or it left: no controller is due.
SEAT = re.compile(r"\] player (\d+): (?:seated in|gets into) ")
MOOT = re.compile(r"\] puppet for player (\d+) is entity|player (\d+) left|removing player (\d+)")
OVER = re.compile(r"session ended|left the session|a world loaded|loading our (?:last|own) save")
SLOW = re.compile(r"perf: slow tick ([\d.]+) ms.*?(?:; (\d+) slow tick\(s\) not logged before)?\s*$")
CAR = re.compile(r"street list: (\d+ (?:ours|proxy)|own) (\S+) (no body )?.*?\bat (-?[\d.]+) (-?[\d.]+) (-?[\d.]+)")
STATE = re.compile(r"\b(?:wreck|seats|dents|parts) [\d.]+")
MOST = 1000
DUE = 5.0
NEAR = 1.5
APART = 4.0


def twice(cars):
    found = {}
    for i, (kind, record, at, state) in enumerate(cars):
        for other, same, there, its in cars[i + 1 :]:
            if record == same and math.dist(at, there) < NEAR:
                found[(record, tuple(sorted((kind, other))))] = at, state or its
    return found


def watch(lines):
    first = last = None
    records, bad = 0, []
    due, seated, feet, lost = {}, set(), 0, []
    slow, between, longest = 0, 0, 0.0
    lists, cars, listing, before, doubles = 0, [], False, {}, []

    def settle(now):
        for player, since in list(due.items()):
            if now - since > DUE:
                lost.append((player, since))
                del due[player]

    for line in lines:
        stamp = STAMP.search(line)
        if not stamp:
            continue
        now = datetime.datetime.strptime(stamp[1], "%Y-%m-%d %H:%M:%S.%f").timestamp()
        first = now if first is None else first
        last = now
        settle(now)
        if "record watch" in line and "strong" in line:
            records += 1
            wrong = [f"{name} strong {n}" for name, n in COUNT.findall(line) if not 0 < int(n) <= MOST]
            if wrong or "(destroyed)" in line:
                bad.append((now, ", ".join(wrong) or "destroyed"))
        elif match := FOOT.search(line):
            # (Said once at each join too, of one who never sat.)
            if match[1] in seated:
                seated.discard(match[1])
                feet += 1
                due[match[1]] = now
        elif match := BACK.search(line):
            due.pop(match[1] or match[2], None)
        elif match := SEAT.search(line):
            seated.add(match[1])
            due.pop(match[1], None)
        elif match := MOOT.search(line):
            gone = next(g for g in match.groups() if g)
            seated.discard(gone)
            due.pop(gone, None)
        elif match := SLOW.search(line):
            slow += 1
            between += int(match[2] or 0)
            longest = max(longest, float(match[1]))
        elif "street list: our V at" in line:
            listing, cars = True, []
        elif listing and (match := CAR.search(line)):
            if not match[3]:
                cars.append((match[1], match[2], tuple(float(v) for v in match.groups()[3:]), " ".join(STATE.findall(line))))
        elif listing and re.search(r"street list: \d+ vehicle\(s\)", line):
            listing, lists = False, lists + 1
            here = twice(cars)
            doubles += [(now, key, *what) for key, what in here.items() if key in before and now - before[key] >= APART]
            before = {key: before.get(key, now) for key in here}
        if (due or seated) and OVER.search(line):
            due.clear()
            seated.clear()

    def clock(t):
        return datetime.datetime.fromtimestamp(t).strftime("%H:%M:%S")

    minutes = max((last - first) / 60 if first is not None else 0.0, 1 / 60)
    out = []
    if bad:
        out.append(("FAIL", "records", f"{len(bad)} bad line(s) of {records}, the first {clock(bad[0][0])}: {bad[0][1]}"))
    else:
        out.append(("ok" if records else "--", "records", f"{records} line(s) of the record watch"))
    if lost:
        out.append(("FAIL", "controller", f"{len(lost)} of {feet} time(s) on foot without it back in {DUE:.0f} s: "
                    + ", ".join(f"player {p} {clock(t)}" for p, t in lost[:5])))
    else:
        out.append(("ok" if feet else "--", "controller", f"{feet} time(s) a partner on foot"))
    if doubles:
        t, (record, kinds), at, state = doubles[0]
        spots = {(key[0], tuple(round(v) for v in at)) for _, key, at, _ in doubles}
        out.append(("FAIL", "doubles", f"{record} twice ({' and '.join(kinds)}) at {at[0]:.0f} {at[1]:.0f}, {clock(t)}; {len(spots)} car(s) so, in {len({row[0] for row in doubles})} of {lists} list(s); {state or 'its state not listed'}"
                    " (one of ours that is hurt, or a body somebody has sat in, is left so on purpose: look for either)"))
    else:
        out.append(("ok" if lists > 1 else "--", "doubles", f"{lists} car list(s)"))
    more = f" ({between} more within a second of one)" if between else ""
    out.append(("  ", "slow ticks", f"{slow} in {minutes:.1f} min, {slow / minutes:.2f} a minute, the longest {longest:.1f} ms{more}"))
    return out


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    with sys.stdin if sys.argv[1] == "-" else open(sys.argv[1], errors="replace") as log:
        out = watch(log)
    for verdict, name, what in out:
        print(f"{verdict:4} {name}: {what}")
    return any(verdict == "FAIL" for verdict, _, _ in out)


if __name__ == "__main__":
    sys.exit(main())
