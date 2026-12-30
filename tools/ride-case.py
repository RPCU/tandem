#!/usr/bin/env python3
"""A ride record of the two games (plugin/src/ride_record.cpp) as a test case.

  tools/ride-case.py --driver A.csv --passenger C.csv --out NAME.ride \
      --what "what happened" [--cut FROM:TO]... [--drawn]

What the replay needs and nothing else (docs/architecture/recordings.md,
"Ride moments"; tests/ride_replay.hpp reads it): the driver's submissions,
which of them came and when, the passenger's frames. Times start at 0 and
each cut's positions at its first submission; no name, address, date or
path is kept. FROM and TO are seconds since the passenger's first frame
(--list shows the drive second by second); no --cut: all of it.
--append adds the cuts to a case that exists, and --then SECONDS:METRES
makes the first of them go on with the same car, silent that long and found
that far away (a parked car driven off from elsewhere, out of two rides).
--drawn adds what the game drew, to compare a replay with (never committed: a
better drawing would differ).
"""

import argparse
import csv
import sys


def rows(path):
    with open(path, encoding="utf-8") as file:
        return list(csv.DictReader(file))


def us(row, column):
    return int(row[column])


def tenth_mm(row, column):
    return round(float(row[column]) * 10_000)


def turn_of(row):
    """The quaternion's four parts by 1e4, none from a record without them."""
    if not row.get("qr"):
        return []
    return [round(float(row[part]) * 10_000) for part in ("qi", "qj", "qk", "qr")]


def frames_of(passenger):
    """The passenger's draws, one a frame, and the states that came, as they happened."""
    events, seen = [], set()
    for row in passenger:
        if row["kind"] == "state":
            events.append(row)
        elif row["kind"] == "draw" and row["engine_frame"] not in seen:
            seen.add(row["engine_frame"])
            events.append(row)
    return events


def cut_lines(driver, events, start, end, drawn):
    """One cut's lines; the times and places relative to its own start."""
    frames = [e for e in events if e["kind"] == "draw" and start <= us(e, "host_now_us") < end]
    if not frames:
        sys.exit("ride-case: no frame in that cut")
    states = [e for e in events if e["kind"] == "state" and start <= us(e, "host_now_us") < end]
    index = {us(row, "stamp_us"): n for n, row in enumerate(driver)}
    known = [index[us(s, "stamp_us")] for s in states if us(s, "stamp_us") in index]
    if not known:
        sys.exit("ride-case: no state in that cut is the driver's (two different rides?)")
    first, last = min(known), max(known)
    base = min(us(driver[first], "stamp_us"), us(frames[0], "host_now_us"), start) - 1_000
    origin = [tenth_mm(driver[first], axis) for axis in "xyz"]
    lines = []
    then, at = base, origin
    for row in driver[first : last + 1]:
        here = [tenth_mm(row, axis) for axis in "xyz"]
        speed = [round(float(row[axis]) * 100) for axis in ("vx", "vy", "vz")]
        parts = [us(row, "stamp_us") - then, *(b - a for a, b in zip(at, here)), *speed]
        lines.append((us(row, "stamp_us"), "D", parts + turn_of(row)))
        then, at = us(row, "stamp_us"), here
    then, before = base, first - 1
    local_then = None
    for event in events:
        now = us(event, "host_now_us")
        if not start <= now < end:
            continue
        if event["kind"] == "state":
            n = index.get(us(event, "stamp_us"))
            if n is None or n < first:
                continue
            lines.append((None, "A", [now - then, n - before]))
            then, before = now, n
            continue
        local = us(event, "frame_start_us")
        offset = now - local
        if local_then is None:
            local_then = base - offset
        step = event.get("details_step_ms") or event["world_step_ms"]
        # The driver's body's delay; a record from before it was a column has
        # only the target, the larger of it and the car's own pace.
        floor = us(event, "body_delay_us" if event.get("body_delay_us") else "target_delay_us")
        parts = [local - local_then, offset, round(float(step) * 1_000), floor]
        lines.append((None, "F", parts))
        local_then = local
        if drawn:
            place = [tenth_mm(event, axis) - o for axis, o in zip("xyz", origin)]
            lines.append((None, "W", place))
    # The driver's rows first: the reader looks each up by its number.
    return [f"{kind} {' '.join(map(str, parts))}" for _, kind, parts in lines]


def show(driver, events):
    """What each second of the ride holds, to choose the cuts from."""
    begin = next(us(e, "host_now_us") for e in events if e["kind"] == "draw")
    seconds = {}
    for row in driver:
        entry = seconds.setdefault((us(row, "stamp_us") - begin) // 1_000_000, [])
        entry.append(row)
    print("second  submissions  speed m/s  longest gap ms")
    then = None
    for second in sorted(seconds):
        gap = 0
        for row in seconds[second]:
            if then is not None:
                gap = max(gap, us(row, "stamp_us") - then)
            then = us(row, "stamp_us")
        speeds = [float(row["speed"]) for row in seconds[second]]
        print(
            f"{second:6}  {len(speeds):11}  {min(speeds):4.1f}-{max(speeds):4.1f}  {gap / 1000:8.0f}"
        )


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n", 1)[0])
    parser.add_argument("--driver", required=True, help="the driver's ride-*.csv")
    parser.add_argument("--passenger", required=True, help="the passenger's ride-*.csv")
    parser.add_argument("--out", help="the case to write")
    parser.add_argument("--what", default="", help="what happened, one line")
    parser.add_argument("--cut", action="append", default=[], help="FROM:TO seconds")
    parser.add_argument("--append", action="store_true", help="add to --out")
    parser.add_argument("--then", help="SECONDS:METRES, the same car goes on")
    parser.add_argument("--drawn", action="store_true", help="what the game drew too")
    parser.add_argument("--list", action="store_true", help="the drive second by second")
    args = parser.parse_args()
    driver = [row for row in rows(args.driver) if row["kind"] == "local"]
    events = frames_of(rows(args.passenger))
    if not driver or not any(e["kind"] == "draw" for e in events):
        sys.exit("ride-case: no local row in the driver's record, or no draw in the passenger's")
    if args.list:
        show(driver, events)
        return
    if not args.out:
        sys.exit("ride-case: --out NAME.ride")
    begin = next(us(e, "host_now_us") for e in events if e["kind"] == "draw")
    end = max(us(e, "host_now_us") for e in events) + 1
    cuts = []
    for cut in args.cut or [f"0:{(end - begin) / 1e6}"]:
        start, stop = (float(part) for part in cut.split(":"))
        cuts.append((begin + round(start * 1e6), min(end, begin + round(stop * 1e6))))
    lines = ["tandem-ride 1", f"what {args.what}"]
    if args.append:
        with open(args.out, encoding="utf-8") as file:
            lines = file.read().splitlines()
    for n, (start, stop) in enumerate(cuts):
        if args.then and n == 0:
            silent, away = (float(part) for part in args.then.split(":"))
            lines.append(f"then {round(silent * 1e6)} {round(away * 1e4)}")
        else:
            lines.append("cut")
        lines += cut_lines(driver, events, start, stop, args.drawn)
    with open(args.out, "w", encoding="utf-8") as file:
        file.write("\n".join(lines) + "\n")
    print(f"ride-case: {args.out}: {len(cuts)} cut(s), {len(lines)} lines")


if __name__ == "__main__":
    main()
