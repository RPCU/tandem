#!/usr/bin/env python3
"""How far past the place where it stops a partner's V is put, by a run
record's frame file (docs/architecture/recordings.md, "The run record").

A stop: the place the stream has it at (sync::Track, where the body is asked
to be) stays the same for STAND seconds, at least a metre from the stop
before. Printed for each: how fast it came, how far past that place the stream
had it on the way, and how far past its body stood, in metres along the
straight line from the stop before: only a V that goes straight from stop to
stop is measured right (round a corner or turning back, a way reads as past).

Usage: tools/run-stops.py FILE.tframes PLAYER [--since EPOCH_S] [--most M]
       [--least N]
  --since S  only from that time of the game machine's clock on (a session
             goes on through many scenarios)
  --most M   fail (exit 1) when the stream had it over M metres past any (the
             body is printed, not judged)
  --least N  fail with fewer than N stops
"""

import argparse
import math
import sys

STAND = 0.6  # s
STILL = 0.001  # m, from frame to frame
FASTEST = 12.0  # m/s: a faster way is a car's or a teleport's


def places(path, player, since_s):
    """(seconds, the stream's place, the body's) of PLAYER's body, each frame since then."""
    moment, at, out, first = 0, None, [], 0
    with open(path, encoding="utf-8") as file:
        for line in file:
            word = line.split()
            if not line.endswith("\n") or not word:
                break  # cut short
            if word[0] == "T":  # the wall clock and the moment it began at
                first = int(word[2]) + (since_s * 1000 - int(word[1])) * 1000
            elif word[0] == "F":
                moment += int(word[2])
            elif word[0] == "B" and int(word[1]) == player:
                step = [int(n) / 1e4 for n in word[3:6]]
                off = [int(n) / 1e4 for n in word[6:9]]
                at = step if at is None else [a + b for a, b in zip(at, step)]
                if since_s and moment < first:
                    continue
                out.append((moment / 1e6, tuple(at), tuple(a + b for a, b in zip(at, off))))
    return out


def stops(frames):
    """(speed it came at, the stream past, the body past) of each stop."""
    # `first`: where its last way began, a stop (none yet: where it appeared
    # is no place it left from).
    found, since, first = [], 0, None
    for n in range(1, len(frames) + 1):
        if n < len(frames) and math.dist(frames[n][1], frames[n - 1][1]) < STILL:
            continue
        # Still from frame `since` to n - 1.
        if frames[n - 1][0] - frames[since][0] >= STAND:
            place = frames[since][1]
            start = frames[first][1] if first is not None else place
            way = math.dist(place, start)
            if way >= 1.0:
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
    parser.add_argument("--since", type=int, default=0)
    parser.add_argument("--most", type=float)
    parser.add_argument("--least", type=int, default=0)
    args = parser.parse_args()
    found = stops(places(args.file, args.player, args.since))
    for speed, stream, stood in found:
        print(f"stop from {speed:.1f} m/s: the stream {stream:.2f} m past, its body {stood:.2f} m")
    worst = max((stream for _, stream, _ in found), default=0.0)
    body = max((stood for _, _, stood in found), default=0.0)
    print(f"{len(found)} stops: the stream {worst:.2f} m past at most, its body {body:.2f} m")
    if len(found) < args.least:
        print(f"too few stops: {args.least} wanted")
        return 1
    return int(args.most is not None and worst > args.most)


if __name__ == "__main__":
    sys.exit(main())
