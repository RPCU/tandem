#!/usr/bin/env python3
"""Compare two games' `street list` blocks (docs/architecture/vehicles.md,
"How a copy is moved": the table's rows on vehicles).

    tools/street-compare.py HOST.log GUEST.log [--near 100] [--persist S]

`tools/game.sh cmd street list` (or `tools/instance.sh cmd NAME street
list`) on both games at about the same moment; their logs here. Blocks are
paired in order. Both games on one machine (two instances) share its clock:
a vehicle listed a moment earlier on one is carried on by its own velocity
to the other's moment before the two are compared.

For each pair: the shared vehicles with a body on both games and how far
apart the two bodies are (median, largest); every vehicle within --near m of
either V (shared, or a game's own one it shares with nobody) and how many of
them both games show; each one missing on a side, with why; and each one on
both whose look differs (record, appearance: its paint; headlights; wreck)
or whose dents differ (the session's word on its destruction grid and its
parts off: traffic.md, "Dents").

--link M (default 150, regions::kLinkIn): a pair of lists with the Vs
farther apart is not compared: unlinked games do not see each other's
street (tools/npc-compare.py, --link).

--min-lists N: fewer pairs compared than N fails too (tools/npc-compare.py,
--min-lists); each run ends with "compared N of M lists, P vehicles".

--persist S: a vehicle missing on a side in consecutive lists for S
seconds or more (a shared one by its id, a game's own unshared one by its
entity) is named with the last list's reason, and the exit status is 1
(tools/scenarios/pair-crowd-same.sh).
"""

import argparse
import datetime
import math
import re
import statistics

STAMP = r"\[(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\.\d+)\]"
ROW = re.compile(STAMP + r".*street list: (\d+) (ours|proxy) (\S+) (?:(\S+) at (\S+) (\S+) (\S+) yaw (\S+) flags (\d+) off (\S+)(?: v (\S+) (\S+))?(?: lamps (\d) wreck (\d))?|no body)")
OWN = re.compile(STAMP + r".*street list: own (\S+) at (\S+) (\S+) (\S+) unshared \(([^)]*)\)(?: v (\S+) (\S+))?(?: entity (\d+))?")
VAT = re.compile(STAMP + r".*street list: our V at (\S+) (\S+) (\S+)")
DENTS = re.compile(r" dents (\S+) parts (\d+)")
END = re.compile(STAMP + r".*street list: (\d+) vehicle\(s\), (\d+) with a body")


def when(stamp):
    return datetime.datetime.strptime(stamp, "%Y-%m-%d %H:%M:%S.%f").timestamp()


def blocks(path):
    out = []
    cur = {"t": None, "v": None, "rows": {}, "own": []}
    for line in open(path, errors="replace"):
        if m := VAT.search(line):
            cur["v"] = tuple(float(x) for x in m.group(2, 3, 4))
            cur["t"] = when(m.group(1))
        elif m := ROW.search(line):
            cur["t"] = cur["t"] or when(m.group(1))
            pos = tuple(float(x) for x in m.group(6, 7, 8)) if m.group(6) else None
            vel = (float(m.group(12)), float(m.group(13))) if m.group(12) else (0.0, 0.0)
            d = DENTS.search(line)
            dents = (float(d.group(1)), int(d.group(2))) if d else None
            cur["rows"][int(m.group(2))] = {"kind": m.group(3), "rec": m.group(4), "look": (m.group(5), m.group(14), m.group(15)), "pos": pos, "vel": vel, "dents": dents}
        elif m := OWN.search(line):
            vel = (float(m.group(7)), float(m.group(8))) if m.group(7) else (0.0, 0.0)
            pos = tuple(float(x) for x in m.group(3, 4, 5))
            cur["own"].append({"rec": m.group(2), "pos": pos, "why": m.group(6), "vel": vel, "entity": m.group(9)})
        elif m := END.search(line):
            cur["t"] = cur["t"] or when(m.group(1))
            out.append(cur)
            cur = {"t": None, "v": None, "rows": {}, "own": []}
    return out


def carried(pos, vel, dt):
    return (pos[0] + vel[0] * dt, pos[1] + vel[1] * dt)


def flat(a, b):
    return math.dist(a[:2], b[:2])


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("a")
    ap.add_argument("b")
    ap.add_argument("--near", type=float, default=100.0)
    ap.add_argument("--link", type=float, default=150.0,
                    help="lists with the Vs farther apart (not linked) are not compared")
    ap.add_argument("--min-lists", type=int, default=0,
                    help="fail when fewer pairs of lists than this were compared")
    ap.add_argument("--persist", type=float, default=0.0,
                    help="fail on a vehicle missing on a side in consecutive lists for this many seconds")
    args = ap.parse_args()
    # Missing vehicles (--persist): key -> [first list's time, last's, what].
    lasting, worst = {}, {}
    pairs, compared, vehicles = 0, 0, 0
    for a, b in zip(blocks(args.a), blocks(args.b)):
        pairs += 1
        now_missing = {}
        # Everything carried to the later list's moment.
        t = max(a["t"], b["t"])
        da, db = t - a["t"], t - b["t"]
        vs = [carried(x["v"], (0.0, 0.0), 0) for x in (a, b) if x["v"]]
        print(f"== {a['t']:.3f} / {b['t']:.3f} ({abs(a['t'] - b['t']):.2f} s apart): "
              f"{len(a['rows'])} and {len(b['rows'])} shared, {len(a['own'])} and {len(b['own'])} own unshared")
        if len(vs) == 2 and flat(*vs) > args.link:
            print(f"  Vs {flat(*vs):.0f} m apart, not linked (over {args.link:.0f} m): not compared")
            lasting = {}
            continue

        def near(p):
            return min((flat(p, v) for v in vs), default=float("nan"))

        apart, missing, looks, dents, total, both = [], [], [], [], 0, 0
        for i in sorted(set(a["rows"]) | set(b["rows"])):
            x, y = a["rows"].get(i), b["rows"].get(i)
            px = x and x["pos"] and carried(x["pos"], x["vel"], da)
            py = y and y["pos"] and carried(y["pos"], y["vel"], db)
            ref = px or py
            d = near(ref) if ref else float("nan")
            inside = ref and d <= args.near
            total += 1 if inside else 0
            if px and py:
                apart.append(flat(px, py))
                both += 1 if inside else 0
                if inside and (x["rec"], x["look"]) != (y["rec"], y["look"]):
                    looks.append(f"shared {i} ({x['rec']}): host {x['look']}, guest {y['look']}, {d:.0f} m from a V")
                # Dents: the grid's sum within a cell's rounding (1/255 each).
                dx, dy = x["dents"], y["dents"]
                if inside and dx and dy and (abs(dx[0] - dy[0]) > 0.1 or dx[1] != dy[1]):
                    dents.append(f"shared {i} ({x['rec']}): host dents {dx[0]:.2f} parts {dx[1]}, guest dents {dy[0]:.2f} parts {dy[1]}")
            elif inside:
                missing.append(f"shared {i} ({(x or y)['rec']}): host {'body' if px else 'none'}, guest {'body' if py else 'none'}, {d:.0f} m from a V")
                now_missing[("shared", i)] = missing[-1]
        for side, other, blk, dt in (("host", "guest", a, da), ("guest", "host", b, db)):
            for o in blk["own"]:
                p = carried(o["pos"], o["vel"], dt)
                d = near(p)
                if d <= args.near:
                    total += 1
                    missing.append(f"{side}'s own {o['rec']} ({o['why']}): not on the {other}, {d:.0f} m from a V"
                                   + (f", entity {o['entity']}" if o["entity"] else ""))
                    key = o["entity"] or f"{o['rec']}@{round(o['pos'][0])},{round(o['pos'][1])}"
                    now_missing[(side, key)] = missing[-1]
        if apart:
            print(f"  shared with a body on both: {len(apart)}, median {statistics.median(apart):.3f} m apart, largest {max(apart):.3f} m")
        print(f"  within {args.near:.0f} m of either V: {both} of {total} on both games, {both - len(looks)} of them the same look")
        compared += 1
        vehicles += total
        for line in missing:
            print("  missing: " + line)
        for line in looks:
            print("  look: " + line)
        for line in dents:
            print("  dents: " + line)
        t = min(a["t"], b["t"])
        lasting = {k: [lasting[k][0] if k in lasting else t, t, what] for k, what in now_missing.items()}
        for k, (first, last, what) in lasting.items():
            if last - first > worst.get(k, (0.0, ""))[0]:
                worst[k] = (last - first, what)
    print(f"== compared {compared} of {pairs} lists, {vehicles} vehicles")
    if args.persist > 0.0:
        held = sorted(((d, k, what) for k, (d, what) in worst.items() if d >= args.persist), reverse=True)
        print(f"== missing on a side for {args.persist:g} s or more: {len(held)}")
        for d, _, what in held:
            print(f"  lasting: {d:.1f} s: {what}")
        if held:
            raise SystemExit(1)
    if compared < args.min_lists:
        print(f"== fewer lists compared than {args.min_lists}: nothing to pass on")
        raise SystemExit(1)


if __name__ == "__main__":
    main()
