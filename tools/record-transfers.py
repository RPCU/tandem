#!/usr/bin/env python3
"""Lasting transfers of a strong reference between two records, read from
the record watch's lines (testing.md, "The record watch").

The target's last-shot field holds one strong reference to the record of
the gun that hit it last, so while two guns hit it two records' counts
flip between neighbouring states (7/16, 6/17: one up as the other is
down, their sum flat). A lost race on that field (two writers at once)
moves a reference for good: the pair of states itself shifts by one (7/16
and 6/17, then 6/17 and 5/18), the sum of every count still flat. The 2.51
host crash of 2026-12-23 (research re.md §13.406) is that, many times
over: Items.Preset_Pulsar_Neon's count run down while TweakDB still held
the record.

The readings during fire (from a part's `npc hostile weapons` reading,
its guns in hand, to the next kill, deletion, arming or spawn) are cut
into segments, each as long as no count spans more than one (a flip); a
segment of fewer than MIN_SEGMENT readings is a stir (a ganger changing
guns), and two stirs in a row part the segments around them. Two
segments in a row are compared:
- every record's lowest and highest the same: nothing moved; the time
  between their starts is watched when two records flip in both (the
  field rewritten by two guns: a race could have shown);
- one record's both one lower, another's both one higher, both flipping
  in both, every other the same, the lower one's weak count not lower (a
  ganger changing guns drops both): a transfer (watched);
- one record's both one lower, its weak count not lower, nothing else
  moved: a lone fall (a strong reference gone, none taken);
- anything else: unclear, not watched.

The flips are counted too (one record one lower and another one higher
from one reading to the next, nothing else changed: the field rewritten,
seen once a second): with no write of the field, none from the first
second, a stronger sign than no transfer.

Two guns fired in a minute when two records' weak counts (with --gun,
that gun's record and another's) each changed at least WEAK_FIRED times at readings where their strong counts held (what a
gun's shots hold in flight; still while held and not fired): what says a
quiet field is quiet with both guns firing, not for want of fire. The
control: the weak changes between an arming and the wake after it (the
gangers armed, no target yet; none, or that sign proves nothing).

Usage: record-transfers.py [--gun RECORD] RUN.txt [...]: one line per
file, `transfers N in M min watched, F min of fire, G min with two guns
firing (GUN A, another B), X flip(s) (R a minute), U unclear, L lone
fall(s): TIME FROM>TO ...; lone: TIME RECORD; control: C weak change(s)
in S s armed with no target`.
"""

import re
import sys

MIN_SEGMENT = 8
WEAK_FIRED = 2  # weak changes a minute that say a gun fired
EDGE = 10  # readings each end of a segment compared with its neighbours'
TS = re.compile(r"^\[\d+-\d+-\d+ (\d+):(\d+):(\d+)\.(\d+)\]")
COUNT = re.compile(r"([\w.<>:]+): strong (\d+) weak (\d+)")
ARMED = re.compile(r"npc hostile weapons: ")
WAKE = re.compile(r"npc hostile wake: ")
STOP = re.compile(r"npc hostile (kill|clear|arm): |npc hostile: \S+ spawning ")


def seconds(line):
    m = TS.match(line)
    if not m:
        return None
    h, mi, s, frac = m.groups()
    return int(h) * 3600 + int(mi) * 60 + int(s) + int(frac) / 10 ** len(frac)


def windows(lines):
    """Each stretch of fire: its readings (time, {record: (strong, weak)})."""
    out, cur, firing = [], [], False
    for line in lines:
        t = seconds(line)
        if t is None:
            continue
        if "record watch, " in line:
            if firing:
                cur.append((t, {n: (int(s), int(w)) for n, s, w in COUNT.findall(line)}))
        elif STOP.search(line):
            if cur:
                out.append(cur)
            cur, firing = [], False
        elif ARMED.search(line):
            firing = True  # (a reading every 30 s: the stretch goes on)
    if cur:
        out.append(cur)
    # From the first reading with every record the stretch's last one has
    # (a gun first held is watched from the next reading).
    trimmed = []
    for cur in out:
        names = set(cur[-1][1])
        start = next((i for i, (_, d) in enumerate(cur) if names <= set(d)), len(cur))
        if cur[start:]:
            trimmed.append(cur[start:])
    return trimmed


def controls(lines):
    """The controls: readings from an arming to the wake after it (the
    four armed, no target yet), when a half minute or more. The weak count
    changes there at readings where the strong count held, and the seconds:
    none, or the firing sign proves no firing."""
    changes, span, cur = 0, 0.0, None
    for line in lines:
        t = seconds(line)
        if t is None:
            continue
        if "record watch, " in line:
            if cur is not None:
                cur.append((t, {n: (int(s), int(w)) for n, s, w in COUNT.findall(line)}))
        elif WAKE.search(line):
            if cur and cur[-1][0] - cur[0][0] >= 30:
                span += cur[-1][0] - cur[0][0]
                for (_, a), (_, b) in zip(cur, cur[1:]):
                    changes += sum(1 for k in set(a) & set(b) if a[k][1] != b[k][1] and a[k][0] == b[k][0])
            cur = None
        elif re.search(r"npc hostile arm: ", line):
            cur = []
        elif STOP.search(line) or ARMED.search(line):
            cur = None
    return changes, span


def levels(part, names):
    lo = {n: min(d[n][0] for _, d in part) for n in names}
    hi = {n: max(d[n][0] for _, d in part) for n in names}
    weak = {n: min(d[n][1] for _, d in part) for n in names}
    return lo, hi, weak


def segments(readings):
    """Each run of readings in which no count spans more than one: its
    readings, and the levels of its first and last EDGE readings."""
    if not readings:
        return
    names = set.intersection(*(set(d) for _, d in readings))
    i = 0
    while i < len(readings):
        lo = {n: readings[i][1][n][0] for n in names}
        hi = dict(lo)
        j = i + 1
        while j < len(readings):
            d = readings[j][1]
            if any(max(hi[n], d[n][0]) - min(lo[n], d[n][0]) > 1 for n in names):
                break
            for n in names:
                lo[n], hi[n] = min(lo[n], d[n][0]), max(hi[n], d[n][0])
            j += 1
        part = readings[i:j]
        yield part, levels(part[:EDGE], names), levels(part[-EDGE:], names), (lo, hi)
        i = j


def short(name):
    return name.replace("Items.Preset_", "")


def compare(a, b):
    """What moved from levels `a` to levels `b`: ("same", flipping),
    ("transfer", down, up), ("lone", down) or ("unclear",)."""
    (alo, ahi, aweak), (blo, bhi, bweak) = a, b
    names = set(alo) & set(blo)
    flipping = {k for k in names if ahi[k] - alo[k] == 1 and bhi[k] - blo[k] == 1}
    moved = {k: (blo[k] - alo[k], bhi[k] - ahi[k]) for k in names}
    # One end only, by one: a state of a flip seen on one side and not on
    # the other (the field rotating between three guns), nothing moved.
    moved = {k: d for k, d in moved.items() if d != (0, 0) and not (0 in d and abs(sum(d)) == 1)}
    down = [k for k, d in moved.items() if d == (-1, -1)]
    up = [k for k, d in moved.items() if d == (1, 1)]
    if not moved:
        return ("same", flipping)
    if len(moved) == 2 and len(down) == 1 and len(up) == 1 and {down[0], up[0]} <= flipping and bweak[down[0]] >= aweak[down[0]]:
        return ("transfer", down[0], up[0])
    if len(moved) == 1 and len(down) == 1 and ahi[down[0]] == alo[down[0]] and bhi[down[0]] == blo[down[0]] and bweak[down[0]] >= aweak[down[0]]:
        return ("lone", down[0])
    return ("unclear",)


def flips(readings):
    """Readings after which one record is one lower and another one higher,
    nothing else changed: the field rewritten from the one gun to the other
    (seen once a second: a lower bound)."""
    n = 0
    for (_, a), (_, b) in zip(readings, readings[1:]):
        names = set(a) & set(b)
        d = sorted(b[k][0] - a[k][0] for k in names if b[k][0] != a[k][0])
        n += d == [-1, 1]
    return n


def firing(readings, gun):
    """Seconds of minutes in which GUN's record and another record both
    fired (any two records when GUN is None), and the seconds in which each
    side did: each with WEAK_FIRED weak count changes or more at readings
    where its strong count held (what its shots' flight holds; none while
    held and not fired, 2026-12-24, and none of the target's field, which
    is strong)."""
    both, mine, other, i = 0.0, 0.0, 0.0, 0
    while i < len(readings):
        j = i
        while j < len(readings) and readings[j][0] - readings[i][0] < 60:
            j += 1
        part = readings[max(i - 1, 0) : j]
        names = set.intersection(*(set(d) for _, d in part))
        fired = set()
        for k in names:
            n = sum(1 for (_, a), (_, b) in zip(part, part[1:]) if a[k][1] != b[k][1] and a[k][0] == b[k][0])
            if n >= WEAK_FIRED:
                fired.add(k)
        span = readings[j - 1][0] - readings[i][0]
        if gun is None:
            ok_mine, ok_other = len(fired) >= 1, len(fired) >= 2
        else:
            ok_mine, ok_other = gun in fired, bool(fired - {gun})
        mine += span if ok_mine else 0.0
        other += span if ok_other else 0.0
        both += span if ok_mine and ok_other else 0.0
        i = j
    return both, mine, other


def judge(lines, gun=None):
    moves, watched, unclear, lone, fire, flipped = [], 0.0, 0, [], 0.0, 0
    fired = [0.0, 0.0, 0.0]
    for readings in windows(lines):
        fire += readings[-1][0] - readings[0][0]
        flipped += flips(readings)
        fired = [a + b for a, b in zip(fired, firing(readings, gun))]
        prev, stirs = None, 0
        for part, head, tail, (lo, hi) in segments(readings):
            if len(part) < MIN_SEGMENT:
                # The step itself may leave a short run between the two
                # pairs of states: one is stepped over.
                stirs += 1
                if stirs > 1:
                    prev = None
                continue
            stirs = 0
            t = part[0][0]
            inside = compare(head, tail) if len(part) >= 2 * EDGE else ("same", set())
            if inside[0] == "lone":
                lone.append((part[len(part) // 2][0], inside[1]))
            if inside[0] in ("same", "lone") and sum(1 for k in lo if hi[k] - lo[k] == 1) >= 2:
                watched += part[-1][0] - t
            if prev is not None:
                step = compare(prev, head)
                if step[0] == "transfer":
                    moves.append((t, step[1], step[2]))
                elif step[0] == "lone":
                    lone.append((t, step[1]))
                elif step[0] == "unclear":
                    unclear += 1
            prev = tail
    return moves, watched / 60.0, unclear, lone, fire / 60.0, flipped, [f / 60.0 for f in fired]


def clock(t):
    t = int(t)
    return f"{t // 3600:02d}:{t // 60 % 60:02d}:{t % 60:02d}"


def main():
    args, gun = sys.argv[1:], None
    if args[:1] == ["--gun"]:
        gun, args = args[1], args[2:]
    for path in args:
        try:
            lines = open(path, errors="replace").read().splitlines()
        except OSError as e:
            print(f"{path}: {e}")
            continue
        moves, minutes, unclear, lone, fire, flipped, (fired, mine, other) = judge(lines, gun)
        still, held = controls(lines)
        listed = " ".join(f"{clock(t)} {short(a)}>{short(b)}" for t, a, b in moves)
        alone = " ".join(f"{clock(t)} {short(a)}" for t, a in lone)
        print(
            f"transfers {len(moves)} in {minutes:.1f} min watched, {fire:.1f} min of fire, {fired:.1f} min with two guns firing "
            f"({short(gun) if gun else 'one'} {mine:.1f}, {'another' if gun else 'two'} {other:.1f}), "
            f"{flipped} flip(s) ({flipped / fire if fire else 0:.1f} a minute), {unclear} unclear, {len(lone)} lone fall(s)"
            + (f": {listed}" if listed else "")
            + (f"; lone: {alone}" if alone else "")
            + (f"; control: {still} weak change(s) in {held:.0f} s armed with no target" if held else "; control: none")
        )


if __name__ == "__main__":
    main()
