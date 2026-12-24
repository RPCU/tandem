#!/usr/bin/env python3
"""A split's two halves at one moment, from the games' own logs.

  sync.py LEFT_CLIP LEFT_INSTANCE 'LEFT_RE' RIGHT_CLIP RIGHT_INSTANCE 'RIGHT_RE' [IN_LEFT]

Each half's clip is placed on the game machine's clock by an event its own
screen shows and its own game logs (LEFT_RE, RIGHT_RE: the first line of
the take that matches, e.g. Nova's 'phone: opening the contacts list',
Rook's 'holocall: ringing from'). Both instances run on one machine, so
their logs share one clock (milliseconds). The recording's start on that
clock is first guessed from the file on the game machine (its last write
less its length), then set by the picture: the frame where the screen
changes most within 1.5 s of the log line's moment is the event drawn.
Prints each clip's start, the picture's correction, and IN_RIGHT for
IN_LEFT (the timeline's split line). Run from the repository; ffmpeg on
PATH (trailer.sh's), GAME_HOST (anya).
"""
import os
import re
import shlex
import subprocess
import sys
from datetime import datetime

HOST = os.environ.get("GAME_HOST", "anya")
CLIPS = os.environ.get("SHOWCASE_CLIPS", ".cache/showcase/clips")
ROOT_OF = "/data/Steam/tandem-instances/{}"


def remote(command):
    return subprocess.run(["ssh", HOST, command], check=True, capture_output=True, text=True).stdout


def duration(path):
    out = subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", path],
                         check=True, capture_output=True, text=True).stdout
    return float(out.strip())


def stamp(text):
    return datetime.strptime(text, "%Y-%m-%d %H:%M:%S.%f").timestamp()


def first_event(instance, pattern, after, before):
    """The game log's first line matching pattern within [after, before]."""
    root = ROOT_OF.format(instance)
    lines = remote(f"cd {shlex.quote(root)}/game/red4ext/logs && grep -ahE {shlex.quote(pattern)} "
                   f"$(ls -t tandem-*.log | head -3)").splitlines()
    best = None
    for line in lines:
        m = re.match(r"\[(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\.\d+)\]", line)
        if not m:
            continue
        t = stamp(m.group(1))
        if after <= t <= before and (best is None or t < best[0]):
            best = (t, line)
    if best is None:
        sys.exit(f"sync: no line '{pattern}' in instance {instance}'s logs during the take")
    return best


def changes(path, start, length):
    """(time, change) of each frame from start for length s: the mean
    difference from the frame before (ffmpeg's YDIF)."""
    out = subprocess.run(
        ["ffmpeg", "-hide_banner", "-nostats", "-ss", f"{max(0.0, start):.3f}", "-t", f"{length:.3f}", "-i", path,
         "-vf", "scale=480:-1,signalstats,metadata=print:key=lavfi.signalstats.YDIF:file=-", "-f", "null", "-"],
        check=True, capture_output=True, text=True).stdout
    result, t = [], None
    for line in out.splitlines():
        m = re.search(r"pts_time:([\d.]+)", line)
        if m:
            t = float(m.group(1)) + max(0.0, start)
        m = re.search(r"YDIF=([\d.]+)", line)
        if m and t is not None:
            result.append((t, float(m.group(1))))
    return result[1:]  # the first frame has no frame before it


def place(clip, instance, pattern):
    path = os.path.join(CLIPS, clip + ".mkv")
    length = duration(path)
    root = ROOT_OF.format(instance)
    written = float(remote(f"stat -c %.9Y {shlex.quote(root)}/run/showcase/{shlex.quote(clip)}.mkv").strip())
    guess = written - length
    t_event, line = first_event(instance, pattern, guess - 2.0, written)
    at = t_event - guess
    frames = changes(path, at - 1.5, 3.0)
    if not frames:
        sys.exit(f"sync: no frames around {at:.2f} s in {clip}")
    seen, change = max(frames, key=lambda f: f[1])
    start = t_event - seen
    print(f"{clip}: recording from {datetime.fromtimestamp(start).strftime('%H:%M:%S.%f')[:-3]}"
          f" (the file's guess {at:.2f} s, the picture's {seen:.2f} s: {seen - at:+.2f} s, change {change:.1f})")
    print(f"  event: {line[:160]}")
    return start


def main():
    if len(sys.argv) not in (7, 8):
        sys.exit(__doc__)
    left = place(sys.argv[1], sys.argv[2], sys.argv[3])
    right = place(sys.argv[4], sys.argv[5], sys.argv[6])
    print(f"the right clip starts {right - left:+.3f} s after the left one")
    if len(sys.argv) == 8:
        in_left = float(sys.argv[7])
        print(f"IN_LEFT {in_left:.2f} -> IN_RIGHT {in_left - (right - left):.2f}")


if __name__ == "__main__":
    main()
