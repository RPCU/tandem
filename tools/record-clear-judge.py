#!/usr/bin/env python3
"""A round of record-clear judged (tools/scenarios/record-clear.sh,
round_judge): record-clear-judge.py ROUND.log AFTER-CLEAR.txt AT CASE RUN.log
prints "ok: ..." or "FAIL: ...", and keeps the counts after the clear in
AFTER-CLEAR.txt for the next round. RUN.log: every round so far, the guns
the four gangers held in it (`npc hostile weapons`). A street NPC's gun
moves its own record: Items.Preset_Unity_Default +1, 3 s after a clear,
held by none of the four (2026-12-24)."""

import re
import sys

COUNT = re.compile(r"([\w.<>:]+): strong (\d+) weak (\d+)")
lines = open(sys.argv[1], errors="replace").read().splitlines()
at, case = sys.argv[3], sys.argv[4]
run = open(sys.argv[5], errors="replace").read()
held = set(" ".join(re.findall(r"npc hostile weapons: .*?holding: ([^;]*)", run)).split())
reads = [{n: (int(s), int(w)) for n, s, w in COUNT.findall(l)} for l in lines if "record watch" in l and "strong" in l]
bad = sorted({f"{n} {v[0]}" for r in reads for n, v in r.items() if v[0] < 2 or v[0] > 1000})
out, fail = [], False
if bad:
    out.append("a record destroyed: " + ", ".join(bad[:4]))
    fail = True
last = {n: v[0] for n, v in reads[-1].items()} if reads else {}
try:
    prev = {n: int(v) for n, v in (l.split() for l in open(sys.argv[2]).read().splitlines() if l.strip())}
except OSError:
    prev = None
if prev is not None and last:
    moved = {n: last[n] - prev[n] for n in prev if n in last and last[n] != prev[n]}
    if moved:
        what = ", ".join(f"{n} {d:+d}" for n, d in sorted(moved.items()))
        out.append(f"after the clear, not as after the round before: {what} (sum {sum(moved.values()):+d})")
        # A gun none of the four ever held is the street's.
        ours = {n for n in moved if n in held or not n.startswith(("Items.", "<"))}
        if not ours:
            out[-1] += "; none of the four held it: the street's"
        fail = fail or (bool(ours) and at != "solo")
if case in ("fire", "stand"):
    fired = set()
    for k in {n for r in reads for n in r}:
        n = sum(1 for a, b in zip(reads, reads[1:]) if k in a and k in b and a[k][1] != b[k][1] and a[k][0] == b[k][0])
        if n >= 2:
            fired.add(k)
    if "Items.Preset_Pulsar_Neon" not in fired or not (fired - {"Items.Preset_Pulsar_Neon"}):
        out.append("not both guns fired (weak counts: " + (" ".join(sorted(fired)) or "none") + ")")
        fail = True
with open(sys.argv[2], "w") as f:
    for n, v in sorted(last.items()):
        f.write(f"{n} {v}\n")
print(("FAIL: " if fail else "ok: ") + ("; ".join(out) or "counts whole, as after the round before, both guns fired"))
