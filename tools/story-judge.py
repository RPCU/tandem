#!/usr/bin/env python3
"""How a moment of the story felt to the host and to the guest beside it
(docs/architecture/testing.md, "The story tour").

  tools/story-judge.py RUN                 a stop of the tour (RUN/moments.json,
        host.log, guest.log, its screenshots and comparisons): a scorecard per
        moment (RUN/scores.json), one line each
  tools/story-judge.py --host LOG --guest LOG --from HH:MM:SS --to HH:MM:SS
        [--expect own|eyes|either|private] [--fight] [--name NAME] [-v]
        one moment of two games' logs
  tools/story-judge.py --timeline FILE --from … --to …   the same from
        tools/story-play.py's timeline alone (the logs gone): what it does not
        say is "not measured", never good
  tools/story-judge.py --thresholds        the one table of what is good, poor, broken
  tools/story-judge.py --self-test

Good, poor or broken by the worst measure. A measure nobody took is listed,
and a moment with none of its main ones taken is "not judged".

What each player should live through (story.md, "Spectating" and "In the
host's company"), --expect:
  own      the guest plays on from its own V beside the host (a walk and talk,
           a lift, a fight)
  eyes     it is put in the host's eyes (a cutscene, a seated talk, another
           world, a ride with no seat)
  either   both happen in it (a talk of several tiers)
  private  the host's alone: no picture, no line of it on the guest
"""

import argparse
import json
import math
import re
import subprocess
import sys
import tempfile
from pathlib import Path

GOOD, POOR, BROKEN = "good", "poor", "broken"
RANK = {GOOD: 0, POOR: 1, BROKEN: 2}
INF = float("inf")

# The one table: measure, whose, good up to, poor up to (above: broken), its
# words, why. A lower number is always better.
THRESHOLDS = [
    ("host_black", "host", 0, 0.5, "{:.1f} s of our black on the host's screen", "nothing of ours may cover the host's picture"),
    ("host_messages", "host", 1, 3, "{:.0f} messages on the host's screen", "one line may say who sees through its eyes, or who comes; more is talk over its scene"),
    ("host_held", "host", 0, 0, "{:.0f} holds of ours on the host's V", "a hold is for a guest; on the host it is lost control"),
    ("host_hostile", "host", 0, 4, "the host fought for {:.0f} s in a calm scene", "a fight the scene does not start was brought by the guest, or by us; a glance of suspicion ends in a few seconds"),
    ("host_freeze", "host", 100, 400, "our part held the host's game for {:.0f} ms at once", "3 frames at 30 a second are felt as a hitch, 0.4 s as a freeze"),
    ("host_rate", "host", 30, 50, "the host's game ran {:.0f} % under its 30 frames a second", "two games share the test machine, which costs up to a third; half is unplayable, and not the sharing alone"),
    ("black", "guest", 2, 6, "{:.1f} s of black or loading screen for the guest", "a switch of eyes is 0.9 s of black: in and out; 6 s is a line of dialogue missed"),
    ("late", "guest", 3, 8, "the guest was in the host's eyes {:.1f} s after the moment began", "a scene's first line comes 2 to 4 s in"),
    ("thrown_out", "guest", 2, 5, "the guest was put out of the host's eyes with {:.0f} s of the moment to go", "1.5 s is the hold between two sections of a scene; past it the guest stands outside"),
    ("flaps", "guest", 0, 1, "its eyes left the host and came back {:.0f} times", "each is two blacks; twice is a flicker"),
    ("view_off", "guest", 1, 4, "{:.1f} s in the host's eyes with the picture somewhere else", "a cut may take a sample (1.5 s) to follow"),
    ("seat_off", "guest", 0.05, 0.3, "in the host's car its picture sat {:.2f} m from the host's eyes", "5 cm is the camera's own sway; 0.3 m is inside a headrest"),
    ("frozen", "guest", 2, 5, "its picture stood still for {:.1f} s while the host's moved", "one sample late is the line; three are a frozen picture"),
    ("picture", "guest", 0.2, 0.25, "its picture differs from the host's by {:.2f} (0 the same, 1 the opposite)", "the two screens are taken a second apart: the same view gave 0.05 to 0.17 on 2027-01-02, a view behind a headrest 0.30, another view 0.35 and more (a dark scene hides a difference)"),
    ("behind", "guest", 5, 15, "{:.0f} s more than 25 m from the host, on its own", "the company rule brings a guest along after 2 to 8 s (20 s by stairs)"),
    ("moved", "guest", 1, 2, "its V was moved to the host {:.0f} times", "once is being brought along; each is a black and a jump"),
    ("lines", "guest", 10, 34, "{:.0f} % of the host's lines never reached it", "a line or two at the moment's edge are not missed; a third is not following the story"),
    ("choices", "guest", 10, 34, "{:.0f} % of the host's choices were not on its screen", "the same bar as the lines"),
    ("people", "guest", 2, 5, "{:.0f} people near them stood in one game only", "a passer-by at the edge of the street; five are the scene's own"),
    ("apart", "guest", 0.5, 1.5, "someone near stood {:.1f} m apart in the two games", "half a metre is a step; more is another place in the scene"),
    ("messages", "guest", 2, 4, "{:.0f} messages on the guest's screen", "one says what happens, one what it can do"),
    ("messages_over", "guest", 1, 2, "{:.0f} messages over the host's picture", "the one line that says whose eyes they are"),
    ("fallbacks", "guest", 1, 3, "{:.0f} kinds of lesser way taken", "a declared one may be all there is (no seat left); several are a scene that does not work here"),
    ("stray", "guest", 0, 1, "{:.0f} locks left on it with no reason", "the net lifts one after 3 s: felt once, a fault each time"),
    ("hostile", "guest", 1, 5, "the guest was fought for {:.0f} s in a calm scene", "nobody may see it beside the host at peace"),
    ("not_back", "guest", 0, 1, "at the end its V still lacked {:.0f} of: its eyes, movement, view, weapons, phone", "the host free again, so is the guest"),
    ("effects", "guest", 0, 1, "{:.0f} effects of the moment left on it", "a glitch or a hold that outlives its moment"),
    ("end_far", "guest", 15, 40, "it ended {:.0f} m from the host", "beside the host is the same room; 40 m is where a moment stops being shared"),
    ("intruded", "guest", 0, 0, "{:.0f} lines or pictures of a private scene reached it", "private is private"),
]
TABLE = {row[0]: row for row in THRESHOLDS}
# A moment none of these was taken of is not judged.
MAIN = {"own": {"behind", "lines", "moved"}, "eyes": {"late", "thrown_out"}, "either": {"behind", "moved"}, "private": {"intruded"}}

LOG = re.compile(r"^\[(\d{4}-\d\d-\d\d) (\d\d):(\d\d):(\d\d)(\.\d+)?\] \[\w+ *\] \[ *\d+\] \[tandem\] (?:\[script\] )?(.*)")
TIME = re.compile(r"^(\d\d):(\d\d):(\d\d) (.*)")
STATE = re.compile(r"at (-?[\d.]+) (-?[\d.]+) (-?[\d.]+) yaw (-?[\d.]+) tier (\d+) combat (\w+) .*? car (\w+) ?(.*?) selected (-?\d+) hubs(.*)")
FELT = re.compile(
    r"black (\w+) eyes (\w+) cam (-?[\d.]+) (-?[\d.]+) (-?[\d.]+) yaw (-?[\d.]+) pitch (-?[\d.]+) move (\w+) weapons (\w+) "
    r"phone (\w+) look (\w+) seen (\w+) health (-?[\d.]+) wanted (\d+) worn (.*)"
)
LOADING = re.compile(r"travel: joining .* behind the fast travel's loading screen|arrival: joining .* behind the fast travel's loading screen")
# The guest's own doing, or the test's: not thrown out.
OWN_LEAVE = re.compile(r"spectate: our own V again \(we left it")
NOTICE = re.compile(r"coop notice: .*\]$")


def clock(text):
    h, m, s = text.split(":")
    return int(h) * 3600 + int(m) * 60 + float(s)


def hours(t):
    return f"{int(t // 3600) % 24:02d}:{int(t // 60) % 60:02d}:{t % 60:04.1f}"


def read_log(path):
    """[(seconds of its first day, text)] of a game's tandem log."""
    out, first = [], None
    for line in Path(path).read_text(errors="replace").splitlines():
        m = LOG.match(line)
        if m:
            first = first or m[1]
            out.append((int(m[2]) * 3600 + int(m[3]) * 60 + int(m[4]) + float(m[5] or 0) + (86400 if m[1] > first else 0), m[6]))
    return out


def read_timeline(path):
    """The same of a story-play timeline, its two games apart."""
    host, guest = [], []
    for line in Path(path).read_text(errors="replace").splitlines():
        m = TIME.match(line)
        if not m:
            continue
        t, rest = int(m[1]) * 3600 + int(m[2]) * 60 + int(m[3]), m[4]
        who = {"H": host, "G": guest}.get(rest[:1]) if rest[1:2] == " " else None
        if who is None:
            continue
        rest = rest[1:].strip()
        if rest.startswith("|"):
            text = re.sub(r"^\| *(\[\w+ *\] )?(\[ *\d+\] )?(\[tandem\] )?(\[script\] )?", "", rest)
            who.append((t, text))
        elif rest.startswith("at "):
            who.append((t, "test story state: " + rest))
    return host, guest


def states(lines):
    out = []
    for t, text in lines:
        if text.startswith("test story state: at ") and (m := STATE.match(text[18:])):
            out.append({"t": t, "at": tuple(map(float, m.groups()[:3])), "tier": int(m[5]), "combat": m[6] == "true", "car": m[7] != "none"})
    return out


def felts(lines):
    out = []
    for t, text in lines:
        if text.startswith("test story felt: ") and (m := FELT.match(text[17:])):
            yes = [v == "true" for v in m.groups()]
            out.append({"t": t, "black": yes[0], "eyes": yes[1], "cam": tuple(map(float, m.groups()[2:5])), "yaw": float(m[6]), "pitch": float(m[7]),
                        "move": yes[7], "weapons": yes[8], "phone": yes[9], "look": yes[10], "seen": yes[11], "worn": set(m[15].split(",")) - {"none"}})  # fmt: skip
    return out


def held(samples, a, b, what, longest=6):
    """Seconds of [a, b] in which `what` held, each sample until the next
    (`longest` at most: nobody looked after that)."""
    total = 0.0
    for i, s in enumerate(samples):
        end = min(samples[i + 1]["t"] if i + 1 < len(samples) else s["t"] + 2, s["t"] + longest, b)
        if what(s) and end > max(a, s["t"]):
            total += end - max(a, s["t"])
    return total


def nearest(samples, t, within=1.5):
    best = min(samples, key=lambda s: abs(s["t"] - t), default=None)
    return best if best and abs(best["t"] - t) <= within else None


def spans(lines, a, b, on, off, limit=INF):
    """The seconds of [a, b] between a line of `on` and the next of `off`."""
    out, since = [], None
    for t, text in lines:
        if on(text) and since is None:
            since = t
        elif off(text) and since is not None:
            out.append((since, min(t, since + limit)))
            since = None
    if since is not None:
        out.append((since, since + min(limit, max(0, b - since))))
    return [(max(a, x), min(b, y)) for x, y in out if y > a and x < b]


def union(ranges):
    total, last = 0.0, -INF
    for x, y in sorted(ranges):
        total += max(0, y - max(x, last))
        last = max(last, y)
    return total


def eyes_of(guest, a, b):
    """When the guest was in the host's eyes: [(from, to, how it ended)]."""
    out, since = [], None
    for t, text in guest:
        if text.startswith("spectate: watching through the host's camera"):
            since = t if since is None else since
        elif text.startswith("spectate: our own V again") and since is not None:
            out.append((since, t, text))
            since = None
    if since is not None:
        out.append((since, INF, ""))
    return [e for e in out if e[1] > a and e[0] < b]


def moment_of(host, felt_from, a, b):
    """When the host's own moment ran in [a, b]: by its tier or its ride (the
    game's word, not our rule's, which may be what is wrong)."""
    st = states(host)
    riding = spans(host, a, b, lambda x: re.match(r"our ride: kind 3\b", x), lambda x: re.match(r"our ride: kind [^3]", x))
    seated = []
    for i, s in enumerate(st):
        if s["tier"] >= felt_from:
            end = st[i + 1]["t"] if i + 1 < len(st) else min(b, s["t"] + 2)
            if end > a and s["t"] < b:
                seated.append((max(a, s["t"]), min(b, end)))
    out = []
    for x, y in sorted(riding + seated):
        if out and x <= out[-1][1] + 2:
            out[-1][1] = max(out[-1][1], y)
        else:
            out.append([x, y])
    return out


def shown(lines, a, b):
    return [(t, x) for t, x in lines if a <= t <= b and (NOTICE.match(x) or x.startswith("story card: ") and "(not shown" not in x)]


def rmse(one, two):
    """How far two screenshots are from each other, the middle of each (the
    HUDs are at the edges): 0 the same, 1 the opposite."""
    with tempfile.TemporaryDirectory() as d:
        for src, dst in ((one, "a"), (two, "b")):
            if subprocess.run(["magick", str(src), "-gravity", "center", "-crop", "60%x56%+0+0", "+repage", "-colorspace", "gray", "-resize", "320x180!", f"{d}/{dst}.png"], capture_output=True).returncode:
                return None
        said = subprocess.run(["magick", "compare", "-metric", "RMSE", f"{d}/a.png", f"{d}/b.png", "null:"], capture_output=True, text=True).stderr
    m = re.search(r"\(([\d.e-]+)\)", said)
    return float(m[1]) if m else None


def people(text, unseen=None):
    """Of a tools/world-compare.py report: (the people within 20 m of a V that
    one player sees and the other does not, how far apart the worst of the
    others within 15 m stands). `unseen`: the records the guest's log says it
    keeps out of sight (its own story's); None (no log): only who the guest
    lacks is counted."""
    if "== compared" not in text:
        return None, None
    lonely = 0
    for record, whose, d in re.findall(r"spawned: NPCPuppet (\S+) .* only on the (\w+) \((\d+) m from a V\)", text):
        lonely += int(d) <= 20 and (whose == "first" or unseen is not None and record not in unseen)
    far = [float(x) for x, d in re.findall(r"apart: \d+ .*?: ([\d.]+) m apart, (\d+) m from a V", text) if int(d) <= 15]
    return lonely, max(far, default=0.0)


def judge(host, guest, a, b, expect="either", fight=False, shots=(), compares=(), whole=True):
    """{measure: value or None} of one moment; lines are [(t, text)].
    `whole`: both games' whole logs are there (else the timeline's few)."""
    v = dict.fromkeys(TABLE)
    hs, gs, hf, gf = states(host), states(guest), felts(host), felts(guest)
    inside = lambda lines, pad=0: [(t, x) for t, x in lines if a <= t <= b + pad]  # noqa: E731
    hin, gin = inside(host), inside(guest)
    if not hin or not gin:
        return v  # a game that said nothing
    black = lambda lines: spans(lines, a, b, lambda x: x == "curtain: black", lambda x: x.startswith("curtain: lifted") or "too long, lifted" in x)  # noqa: E731
    eyes = eyes_of(guest, a, b)
    watched = lambda t: any(x <= t < y for x, y, _ in eyes)  # noqa: E731

    # --- the host: nothing of ours in its moment
    if whole:
        v["host_black"] = union(black(host))
        v["host_messages"] = len(shown(host, a, b))
        v["host_held"] = sum(1 for _, x in hin if re.match(r"story: \S+ on, with the host's moment", x))
        rates = [(int(m[2]), float(m[1])) for t, x in host if a <= t <= b + 60 and (m := re.match(r"perf: script tick .*? mean, ([\d.]+) ms max, (\d+)/s", x))]
        ticks = [float(m[1]) for _, x in hin if (m := re.match(r"perf: slow tick ([\d.]+) ms", x))]
        silent = [5000.0 for _, x in hin if "watchdog: game thread silent" in x]
        if rates:
            v["host_rate"] = max(0, 100 - 100 * sum(r for r, _ in rates) / len(rates) / 30)
            v["host_freeze"] = max(ticks + silent + [0.0])
    hin_s = [s for s in hs if a <= s["t"] <= b]
    gin_s = [s for s in gs if a <= s["t"] <= b]
    if hin_s and not fight:
        v["host_hostile"] = held(hs, a, b, lambda s: s["combat"])
    if gin_s and not fight:
        v["hostile"] = held(gs, a, b, lambda s: s["combat"])

    # --- the guest: what it saw
    private = expect == "private"
    began = moment_of(host, 3, a, b)
    # A talk that holds the host (tier 3 on, 8 s and more) takes the guest into
    # its eyes too, unless it has a seat of its own in the host's ride.
    asked = min((x for x, _ in began), default=None)
    if expect == "either":
        long = [x for x, y in moment_of([p for p in host if not p[1].startswith("our ride")], 3, a, b) if y - x >= 8]
        asked = None if any(s["car"] for s in gs if a <= s["t"] <= b) else min(long, default=None)
    if whole:
        loading = spans(guest, a, b, LOADING.match, lambda x: x.startswith("travel: screen restored"), 60)
        v["black"] = union(black(guest) + loading)
        v["moved"] = sum(1 for _, x in gin if x.startswith("company: the host's quest left our V behind"))
        v["messages"] = len(shown(guest, a, b))
        v["messages_over"] = sum(1 for t, _ in shown(guest, a, b) if watched(t))
        v["fallbacks"] = len({m[1] for _, x in gin if (m := re.match(r"degraded: (?:fallback|state) ([^:]+?)(?: x\d+)?:", x)) and m[1] != "stray lock"})
        v["stray"] = sum(1 for _, x in gin if re.match(r"degraded: fallback stray lock", x))
        lines = sum(1 for _, x in hin if x.startswith("subtitle: sent") and "our V alone" not in x)
        got = sum(1 for _, x in inside(guest, 2) if re.match(r"subtitle: (shown|not shown twice|the game shows it itself)", x))
        if lines:
            v["lines"] = max(0, 100 - 100 * got / lines)
        hubs = sum(1 for _, x in hin if re.match(r"choice: our hub \d+ sent", x) and "our V alone" not in x)
        drawn = sum(1 for _, x in inside(guest, 2) if x.startswith("choice: hub shown"))
        if hubs:
            v["choices"] = max(0, 100 - 100 * drawn / hubs)
    else:
        v["moved"] = sum(1 for _, x in gin if x.startswith("company: the host's quest left our V behind"))
    if private:
        v["intruded"] = len(eyes) + sum(1 for _, x in gin if re.match(r"subtitle: shown|choice: hub shown|scene: line voiced \(npc", x)) if whole else None
        for key in ("lines", "choices", "late", "behind", "people", "apart"):
            v[key] = None
    elif began:
        if asked is not None and expect != "own":
            v["late"] = max(0, min((e[0] for e in eyes), default=INF) - asked)
        if eyes:
            # Out while the host's moment went on, and not in again at once.
            lost = 0.0
            for i, (_, out_at, how) in enumerate(eyes):
                again = eyes[i + 1][0] if i + 1 < len(eyes) else INF
                if out_at < b and again - out_at > 3 and not OWN_LEAVE.match(how):
                    lost += sum(max(0, min(y, again) - max(x, out_at)) for x, y in began)
            v["thrown_out"] = lost
            v["flaps"] = sum(1 for p, n in zip(eyes, eyes[1:]) if n[0] - p[1] < 30)
    pairs = [(g, nearest(hs, g["t"])) for g in gs if a <= g["t"] <= b]
    apart = [{"t": g["t"], "far": math.dist(g["at"], h["at"])} for g, h in pairs if h]
    if apart and not private:
        if whole:
            v["behind"] = held(apart, a, b, lambda s: s["far"] > 25 and not watched(s["t"]))
        v["end_far"] = apart[-1]["far"] if not watched(apart[-1]["t"]) and apart[-1]["t"] > b - 10 else None

    # --- its picture, by what each game drew from
    seen_by = [(g, nearest(hf, g["t"], 1.0)) for g in gf if a <= g["t"] <= b and g["eyes"] and watched(g["t"])]
    seen_by = [(g, h) for g, h in seen_by if h]
    if seen_by:
        off = [{"t": g["t"], "off": math.dist(g["cam"], h["cam"]) > 3, "g": g, "h": h} for g, h in seen_by]
        v["view_off"] = held(off, a, b, lambda s: s["off"], 3)
        still = 0.0
        for p, n in zip(off, off[1:]):
            turned = lambda x, y: math.dist(x["cam"], y["cam"]) > 0.3 or abs((x["yaw"] - y["yaw"] + 180) % 360 - 180) > 5 or abs(x["pitch"] - y["pitch"]) > 5  # noqa: E731
            if turned(p["h"], n["h"]) and math.dist(p["g"]["cam"], n["g"]["cam"]) < 0.01 and p["g"]["yaw"] == n["g"]["yaw"] and n["t"] - p["t"] < 6:
                still += n["t"] - p["t"]
        v["frozen"] = still
    # (Said now and then while it rides: each by its frames.)
    sat = [(float(m[1]), int(m[2])) for _, x in inside(guest, 8) if (m := re.match(r"spectate: in the host's car the picture sat ([\d.]+) m from its eyes \(most [\d.]+ m, (\d+) frames\)", x))]
    if sum(n for _, n in sat):
        v["seat_off"] = sum(x * n for x, n in sat) / sum(n for _, n in sat)
    diffs = [d for t, one, two in shots if watched(t) and (d := rmse(one, two)) is not None]
    if diffs:
        v["picture"] = sorted(diffs)[len(diffs) // 2]
    unseen = {m[1] for t, x in guest if t <= b and (m := re.match(r"npcs: our own story's (\S+) .*unseen", x))} if whole else None
    told = [people(Path(c).read_text(errors="replace"), unseen) for c in compares if Path(c).exists()]
    if not private and [p for p in told if p[0] is not None]:
        v["people"] = sorted(p[0] for p in told if p[0] is not None)[-1]
        v["apart"] = max((p[1] for p in told if p[1] is not None), default=None)

    # --- after it: its own V, whole, once the host's is
    after_g, after_h = nearest(gf, b, 6), nearest(hf, b, 6)
    if after_g and after_h and after_h["move"] and after_h["weapons"] and after_h["phone"]:
        v["not_back"] = sum(not after_g[k] for k in ("move", "look", "weapons", "phone")) + after_g["eyes"]
    before_g = next((f for f in gf if f["t"] >= a - 20), None)
    if after_g and before_g and after_h:
        v["effects"] = len({e for e in after_g["worn"] - before_g["worn"] - after_h["worn"] if not re.search(r"Buff|Housing|Food|Drink|Well", e)})
    return v


def mark(key, value):
    _, _, good, poor, *_ = TABLE[key]
    return GOOD if value <= good else POOR if value <= poor else BROKEN


def verdict(values, expect):
    taken = {k: mark(k, x) for k, x in values.items() if x is not None}
    if not any(k in taken for k in MAIN[expect]):
        return "not judged", taken
    return max(taken.values(), key=RANK.get, default=GOOD), taken


def words(values, taken, limit=4):
    """The moment in one line: what was worst, the guest's first."""
    bad = [k for k in taken if taken[k] != GOOD]
    bad.sort(key=lambda k: (-RANK[taken[k]], TABLE[k][1] == "host", list(TABLE).index(k)))
    out = []
    for k in bad[:limit]:
        out.append("the guest was never put in the host's eyes" if k == "late" and values[k] == INF else TABLE[k][4].format(values[k]))
    if len(bad) > limit:
        out.append(f"{len(bad) - limit} more")
    return "; ".join(out) or "nothing changed for the host, the guest lived it beside it"


def card(name, values, expect, verbose=False):
    overall, taken = verdict(values, expect)
    print(f"{overall.upper():11} {name}: {words(values, taken)}")
    if verbose:
        for key, whose, good, poor, *_ in THRESHOLDS:
            x = values[key]
            said = "not measured" if x is None else "never" if x == INF else f"{x:.2f}".rstrip("0").rstrip(".")
            print(f"    {whose:5} {key:14} {said:>13}  {taken.get(key, '-'):7} (good to {good}, poor to {poor})")
    untaken = [k for k in MAIN[expect] if values[k] is None]
    if untaken:
        print(f"            (not measured: {', '.join(sorted(untaken))})")
    return overall


def judge_run(run, verbose=False):
    """Every moment of a tour's stop: {id: {...}}, kept as scores.json."""
    run = Path(run)
    host, guest = read_log(run / "host.log"), read_log(run / "guest.log")
    out = {}
    for m in json.loads((run / "moments.json").read_text()):
        if m.get("from") is None:
            out[m["id"]] = {"verdict": "not reached", "words": m.get("why", "its moment did not begin")}
            print(f"{'NOT REACHED':11} {m['id']}: {out[m['id']]['words']}")
            continue
        a, b = m["from"], m["to"]
        shots = [(s["t"], run / s["host"], run / s["guest"]) for s in m.get("shots", [])]
        values = judge(host, guest, a, b, m["expect"], m.get("fight", False), shots, [run / c for c in m.get("compares", [])])
        overall = card(f"{m['id']} ({hours(a)} to {hours(b)})", values, m["expect"], verbose)
        taken = verdict(values, m["expect"])[1]
        out[m["id"]] = {"verdict": overall, "words": words(values, taken), "values": {k: (None if x is None else "never" if x == INF else round(x, 2)) for k, x in values.items()}, "marks": taken, "ended": m.get("ended", "")}
    (run / "scores.json").write_text(json.dumps(out, indent=1))
    return out


def thresholds():
    print("| Measure | Whose | Good to | Poor to | Said as | Why |\n| --- | --- | --- | --- | --- | --- |")
    for key, whose, good, poor, said, why in THRESHOLDS:
        print(f"| `{key}` | {whose} | {good} | {poor} | {re.sub(r'{[^}]*}', 'N', said)} | {why} |")


def self_test():
    """Lines as the games wrote them on 2027-01-02 (the cab and the lift of
    The Heist), cut to what the judge reads."""

    def lines(text):
        out = []
        for line in text.strip().splitlines():
            t, _, rest = line.strip().partition(" ")
            out.append((clock(t), rest))
        return out

    def state(t, x, tier=1, car="none", combat="false", hubs=""):
        return f"{hours(t)} test story state: at {x} 0 0 yaw 0 tier {tier} combat {combat} detected 0 zone 0 menu false car {car} selected -1 hubs{hubs}"

    def felt(t, x, eyes="false", free="true", worn="none", yaw=0.0):
        return f"{hours(t)} test story felt: black false eyes {eyes} cam {x} 0 1.7 yaw {yaw} pitch 0 move {free} weapons {free} phone {free} look {free} seen true health 100 wanted 0 worn {worn}"

    def ride(out_after=None, late=1.5):
        h = ["0:0:10 our ride: kind 3, flags 2, station 0, next 0, seat seat_back_right, vehicle 9"]
        g = [f"{hours(10 + late)} spectate: watching through the host's camera (fov 51.0)", f"{hours(9.9 + late)} curtain: black", f"{hours(10.3 + late)} curtain: lifted"]
        for i in range(10, 100, 2):
            x = (i - 10) * 15
            in_eyes = out_after is None or i < 10 + out_after
            h += [state(i, x, 3, "vehicleCarBaseObject seat_back_right"), felt(i, x, yaw=float(i)), f"{hours(i)} subtitle: sent (type 1)"]
            g += [state(i, x if in_eyes else out_after * 15), felt(i, x + 0.1, "true" if in_eyes and i > 11 else "false", "false", yaw=float(i))]
            g += [f"{hours(i)} subtitle: shown"] if in_eyes else []
        if out_after is not None:
            g += [f"{hours(10 + out_after)} spectate: our own V again (the reason is over: (c) the host's V taken beyond our reach, no ride along, 16.26 m from the host, carried along)"]
        h += ["0:1:39 our ride: kind 0, flags 0, station 0, next 0, seat None, vehicle 0", state(99, 1400), state(103, 1400), felt(103, 1400)]
        g += [] if out_after is not None else ["0:1:39 spectate: our own V again (the reason is over: (c) x, 2 m from the host)", state(103, 1402), felt(103, 1402)]
        return [sorted(lines("\n".join(x)), key=lambda p: p[0]) for x in (h, g)]

    def lift(calls=0):
        h = [x for i in range(0, 40, 2) for x in (state(i, 0, 2), felt(i, 0), f"{hours(i)} subtitle: sent (type 1)")]
        g = [x for i in range(0, 40, 2) for x in (state(i, 2), felt(i, 2), f"{hours(i)} subtitle: shown")]
        g += [f"{hours(5 + 8 * i)} company: the host's quest left our V behind (9.7 m, 0 m up, a door shut true): brought along" for i in range(calls)]
        return [sorted(lines("\n".join(x)), key=lambda p: p[0]) for x in (h, g)]

    def check(what, got, want):
        if got != want:
            sys.exit(f"story-judge self-test: {what}: {got}, not {want}")

    values = judge(*ride(), 9, 104, "eyes")
    check("a ride in the host's eyes to its end", (verdict(values, "eyes")[0], values["thrown_out"], values["end_far"]), (GOOD, 0.0, 2.0))
    values = judge(*ride(out_after=40), 9, 101, "eyes")
    overall, taken = verdict(values, "eyes")
    check("a guest put out of the cab on the way", (overall, taken["thrown_out"], taken["behind"], taken["lines"]), (BROKEN, BROKEN, BROKEN, BROKEN))
    check("taken late", mark("late", judge(*ride(late=6), 9, 104, "eyes")["late"]), POOR)
    h, g = ride()
    never = judge(h, [x for x in g if "spectate" not in x[1]], 9, 104, "eyes")
    check("never taken", (never["late"], verdict(never, "eyes")[0]), (INF, BROKEN))
    values = judge(*lift(), 0, 38, "own")
    check("a lift together", (verdict(values, "own")[0], words(values, verdict(values, "own")[1])[:15]), (GOOD, "nothing changed"))
    check("fetched again and again in one room", verdict(judge(*lift(calls=4), 0, 38, "own"), "own")[0], BROKEN)
    h, g = lift()
    check("its weapons kept from it", mark("not_back", judge(h, [(t, x.replace("weapons true phone true", "weapons false phone false")) for t, x in g], 0, 38, "own")["not_back"]), BROKEN)
    check("a private scene heard", verdict(judge(h, g, 0, 38, "private"), "private")[0], BROKEN)
    check("a private scene kept", verdict(judge(h, [x for x in g if "subtitle" not in x[1]], 0, 38, "private"), "private")[0], GOOD)
    check("the host attacked", mark("host_hostile", judge([(t, x.replace("combat false", "combat true") if 10 < t < 20 else x) for t, x in h], g, 0, 38, "own")["host_hostile"]), BROKEN)
    held_h = [(t, x.replace("tier 2", "tier 3") if t > 12 else x) for t, x in h]
    check("held in a talk, the guest left outside", judge(held_h, g, 0, 38, "either")["late"], INF)
    check("a walk and talk asks for nobody's eyes", (judge(h, g, 0, 38, "either")["late"], judge(held_h, g, 0, 38, "own")["late"]), (None, None))
    check("nothing known", verdict(judge([], [], 0, 38, "own"), "own")[0], "not judged")
    frozen = [(t, re.sub(r"cam \S+ 0 1.7 yaw \S+", "cam 5 0 1.7 yaw 3", x)) for t, x in ride()[1]]
    values = judge(ride()[0], frozen, 9, 104, "eyes")
    check("a frozen picture", (mark("frozen", values["frozen"]), mark("view_off", values["view_off"])), (BROKEN, BROKEN))
    h, g = ride()
    sat = [(99.5, "spectate: in the host's car the picture sat 0.02 m from its eyes (most 0.10 m, 300 frames)"), (100.0, "spectate: in the host's car the picture sat 0.62 m from its eyes (most 0.90 m, 900 frames)")]
    check("the picture off its seat", mark("seat_off", judge(h, g + sat, 9, 104, "eyes")["seat_off"]), BROKEN)
    check("the picture in its seat", mark("seat_off", judge(h, g + sat[:1], 9, 104, "eyes")["seat_off"]), GOOD)
    for key, _, good, poor, *_ in THRESHOLDS:
        check(f"{key}: its bounds in order", good <= poor, True)
    print("story-judge self-test: ok")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("run", nargs="?")
    parser.add_argument("--host")
    parser.add_argument("--guest")
    parser.add_argument("--timeline")
    parser.add_argument("--from", dest="begin")
    parser.add_argument("--to")
    parser.add_argument("--expect", choices=list(MAIN), default="either")
    parser.add_argument("--fight", action="store_true")
    parser.add_argument("--shots", nargs=3, action="append", default=[], metavar=("HH:MM:SS", "HOST", "GUEST"))
    parser.add_argument("--compare", action="append", default=[])
    parser.add_argument("--name", default="the moment")
    parser.add_argument("--thresholds", action="store_true")
    parser.add_argument("--self-test", action="store_true")
    parser.add_argument("-v", "--verbose", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        return self_test()
    if args.thresholds:
        return thresholds()
    if args.run:
        judge_run(args.run, args.verbose)
        return None
    if not (args.begin and args.to and (args.timeline or args.host and args.guest)):
        parser.error("a RUN, or --from and --to with --host and --guest, or with --timeline")
    host, guest = read_timeline(args.timeline) if args.timeline else (read_log(args.host), read_log(args.guest))
    shots = [(clock(t), Path(one), Path(two)) for t, one, two in args.shots]
    values = judge(host, guest, clock(args.begin), clock(args.to), args.expect, args.fight, shots, args.compare, whole=not args.timeline)
    card(args.name, values, args.expect, args.verbose)
    return None


if __name__ == "__main__":
    main()
