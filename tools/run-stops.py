#!/usr/bin/env python3
"""How far past the place where it stops a partner's V is drawn, by a run
record's frame file (docs/architecture/recordings.md, "The run record").

A stop: its body's place in the stream stays the same for STAND seconds after
at least a metre on foot. Printed for each: how fast it came, how far past the
place the stream had it before (drawn) and how far past its body stood
(stood), in metres along its way.

Usage: tools/run-stops.py FILE.tframes PLAYER [--most M] [--least N]
  --most M   fail (exit 1) when any was drawn over M metres past
  --least N  fail with fewer than N stops
"""

import argparse
import math
import sys

STAND = 0.6  # s
STILL = 0.01  # m, from frame to frame
FASTEST = 12.0  # m/s: a faster way is a car's or a teleport's


def places(path, player):
    """(seconds, the stream's place, the body's) of PLAYER's body, each frame."""
    moment, at, out = 0, None, []
    with open(path, encoding="utf-8") as file:
        for line in file:
            word = line.split()
            if not line.endswith("\n") or not word:
                break  # cut short
            if word[0] == "F":
                moment += int(word[2])
            elif word[0] == "B" and int(word[1]) == player:
                step = [int(n) / 1e4 for n in word[3:6]]
                off = [int(n) / 1e4 for n in word[6:9]]
                at = step if at is None else [a + b for a, b in zip(at, step)]
                out.append((moment / 1e6, tuple(at), tuple(a + b for a, b in zip(at, off))))
    return out


def stops(frames):
    """(speed it came at, drawn past, stood past) of each stop."""
    found, since, first = [], 0, 0  # `first`: where its last way began
    for n in range(1, len(frames) + 1):
        if n < len(frames) and math.dist(frames[n][1], frames[n - 1][1]) < STILL / 10:
            continue
        # Still from frame `since` to n - 1.
        if frames[n - 1][0] - frames[since][0] >= STAND:
            place, start = frames[since][1], frames[first][1]
            way = math.dist(place, start)
            if first != since and way >= 1.0:
                unit = [(a - b) / way for a, b in zip(place, start)]
                walked = frames[first:n]

                def past(which):
                    return max(sum((a - b) * u for a, b, u in zip(f[which], place, unit))
                               for f in walked)

                speeds = [math.dist(b[1], a[1]) / (b[0] - a[0])
                          for a, b in zip(walked, walked[1:]) if b[0] > a[0]]
                speed = sorted(s for s in speeds if s > 0.3)
                typical = speed[len(speed) // 2] if speed else 0.0
                if typical < FASTEST:
                    found.append((typical, max(0.0, past(1)), max(0.0, past(2))))
            first = n - 1
        since = n
    return found


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n", 1)[0])
    parser.add_argument("file")
    parser.add_argument("player", type=int)
    parser.add_argument("--most", type=float)
    parser.add_argument("--least", type=int, default=0)
    args = parser.parse_args()
    found = stops(places(args.file, args.player))
    for speed, drawn, stood in found:
        print(f"stop from {speed:.1f} m/s: drawn {drawn:.2f} m past, its body {stood:.2f} m")
    worst = max((drawn for _, drawn, _ in found), default=0.0)
    body = max((stood for _, _, stood in found), default=0.0)
    print(f"{len(found)} stops: drawn {worst:.2f} m past at most, its body {body:.2f} m")
    if len(found) < args.least:
        print(f"too few stops: {args.least} wanted")
        return 1
    return int(args.most is not None and worst > args.most)


if __name__ == "__main__":
    sys.exit(main())
