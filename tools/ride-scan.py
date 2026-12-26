#!/usr/bin/env python3
"""What a slow motion did to a car, by a ride record (`vehicle ride record`,
docs/architecture/recordings.md): the engine's own dilation, the car as its
driver's game says it (`local` rows) or as the other game draws it (`draw`).

The driver's: its speed in its own world as the slow motion ends, and just
after it (a car that loses speed to the slow motion comes out slower). The
passenger's: how far its copy is off the car from the end on.
A second between two queries lasts two here and the road turns: metres between
them said a car at 22 m/s went 53 m a second, then 23 (2026-12-26).

Usage: tools/ride-scan.py FILE.csv [--keeps SHARE] [--off METRES]
  --keeps SHARE  the driver's: fail (exit 1) when it comes out with less than
                 SHARE of its speed
  --off METRES   the passenger's: fail when its copy is farther off
Exit 2: no slow motion ends in the record, or the car stood by then.
"""

import argparse
import csv
import math
import sys

SLOWED = 0.9
AFTER = 0.25  # s after the end: before a driver's brake has changed much
STOOD = 3.0  # m/s
WATCH = 3.0  # s after the end the copy is watched


def frames(path):
    out = []
    with open(path, newline="") as file:
        for row in csv.DictReader(file):
            if row["kind"] not in ("local", "draw") or not row["details_dilation"]:
                continue
            out.append(
                (
                    row["kind"],
                    int(row["frame_start_us"]) / 1e6,
                    float(row["details_dilation"]),
                    tuple(float(row[axis]) for axis in "xyz"),
                    float(row["offset_m"] or 0),
                )
            )
    return out


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("file")
    parser.add_argument("--keeps", type=float, default=0.0)
    parser.add_argument("--off", type=float, default=math.inf)
    asked = parser.parse_args()
    rows = frames(asked.file)
    drawn = [row for row in rows if row[0] == "draw"]
    rows = drawn or [row for row in rows if row[0] == "local"]
    ends = [
        i for i in range(1, len(rows)) if rows[i - 1][2] < SLOWED <= rows[i][2]
    ]
    if not ends:
        print("no slow motion ends in this record")
        return 2
    end = ends[-1]
    if drawn:
        off = max(r[4] for r in rows[end:] if r[1] - rows[end][1] <= WATCH)
        print(f"copy: {off:.2f} m off its car at most, {WATCH:.0f} s from the slow motion's end")
        return 1 if off > asked.off else 0

    def speed(i):  # in its own world
        step = rows[i][1] - rows[i - 1][1]
        return math.dist(rows[i][3], rows[i - 1][3]) / step / max(rows[i][2], 1e-3)

    before = [speed(i) for i in range(max(1, end - 6), end) if rows[i - 1][2] < SLOWED]
    # (The frame it ends in moved partly slowed.)
    after = [
        speed(i) for i in range(end + 1, len(rows)) if rows[i][1] - rows[end][1] <= AFTER
    ]
    if not before or not after:
        print("too few frames at the slow motion's end")
        return 2
    was, now = sum(before) / len(before), max(after)
    if was < STOOD:
        print(f"the car stood already ({was:.2f} m/s in its world): nothing to keep")
        return 2
    print(f"car: {was:.2f} m/s in its world as the slow motion ends, {now:.2f} just after")
    return 1 if now < asked.keeps * was else 0


if __name__ == "__main__":
    sys.exit(main())
