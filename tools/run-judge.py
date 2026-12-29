#!/usr/bin/env python3
"""What a player saw go wrong in a run, whatever the run was a test of.

  tools/run-judge.py GAME.log [PARTNER.log] [--brief]     (.gz too, - for standard input)
  tools/run-judge.py --kept [FOLDER...]    every pair of logs under the folders
                                           (default: every worktree's
                                           .cache/scenarios), findings only

A scenario waits for the lines of its own subject, and passes over the rest:
pair-traffic-drivers passed with a third of the street's cars empty
(2026-12-26). This reads both games' logs whole and says, a line for each
watch: "FAIL", "ok", or "--" (nothing in these logs to judge it by: never a
pass). Exit 1 on a FAIL, 2 when no watch had anything to judge.

- body (each game's log): a partner's V up, on foot and in nothing (no seat, no
  workspot) whose body is without our controller for FROZEN seconds: it
  stands still while its player walks. Not one let go on purpose ("its body
  free for the game's controllers").
- loading (each): our V behind a loading screen for LOADING seconds.
- riders (both logs): of the people one game says sit in its cars and who have a body
  on the other, those not in their seat RIDER seconds later. The body is out
  of sight meanwhile: what is seen is a car nobody drives. So counted from
  their car's body there, never one whose car has none, and no longer than
  they and their car are shared.
- empty cars (both, with `street list` in them): moving cars near V that stay
  without anybody inside while the game that runs them has somebody in them.
- no body (each, `street list`): a car the session shares near our V that has
  no body in the lists of BODILESS seconds.
- standing (each, `npcs: proxy N drawn in`): a rider in our view, in its
  seat, drawn upright: its hips over STANDS m from its body's root. (Out of
  view it is not animated and reads the same: not counted.)
- in one another (each, `street list`): two unlike cars standing with their
  middles under INSIDE m apart, for INSIDE_FOR seconds (two alike: doubles).
- coming back (each): a guest whose line is lost waits in the host's world, and
  neither comes back nor goes home in the time it said.
- prop (each): a scene's prop that stays over PROP_OFF m off the hand's grip.
- dead in a seat (each): a copy killed in its seat that is a ragdoll there and
  not the seat's own death.
- and tools/soak-watch.py's: records, controller (after a seat), doubles.

What it was proven on, its false alarms and what it cannot see:
docs/architecture/testing.md, "The judge of a run".
"""

import datetime
import glob
import gzip
import importlib.util
import math
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LINE = re.compile(r"\[(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d(?:\.\d+)?)\] \[[^]]*\] \[[^]]*\] \[tandem\] (?:\[script\] )?(.*)")
FROZEN = 8.0  # a knock-down is some 5
LOADING = 30.0  # the longest of 48 that ended: 13 s
RIDER = 5.0
RIDERS_LEAST, RIDERS_SHARE = 8, 0.25
# Near enough to see who drives. Three runs at one seat a second had 29 to 35 %
# empty there, the replay of one at four a second 4 % (50 m: 47 to 52, 17).
NEAR = 25.0
MOVING = 1.0
EMPTY_LEAST, EMPTY_SHARE = 10, 0.15
LISTS_APART = 3.0  # two games' lists of one moment, s
BODILESS = 10.0
BODILESS_NEAR = 60.0
# Hips over the body's root, m: 0.66 sitting, 0.95 to 1.01 upright, by riders
# looked at in pictures (2026-12-26); nobody looked at those between.
INSIDE, INSIDE_FOR = 1.7, 4.0  # (two of one record are parked 1.73 m apart by the city)
WAIT_OVER = 10.0  # s past the time the waiting guest gave itself
PROP_OFF = 0.05
STANDS, MAYBE_STANDS = 0.91, 0.80

PLAYER = re.compile(r"(?:puppet|player|puppet for player) (\d{1,4})\b:? (.*)")
LET_GO = re.compile(r"its body free for the game's controllers|deleting the body|leaving \(")
CAR = re.compile(
    r"street list: (\d+) (ours|proxy) (\S+) (?:(no body)(?: at (\S+) (\S+) (\S+))?|(\S+) at (\S+) (\S+) (\S+) yaw (\S+) .*?wreck (\S+) .*?seats (\S+))"
)
HERE = re.compile(r"street list: our V at (\S+) (\S+) (\S+)")
DRAWN = re.compile(r"npcs: proxy (\d+) drawn in (\S+) of vehicle (\d+) (\S+): hips (-?[\d.]+) m over its root, head (-?[\d.]+) m over its root, in view (\w+)")


def soak():
    spec = importlib.util.spec_from_file_location("soak_watch", ROOT / "tools/soak-watch.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def clock(t):
    return datetime.datetime.fromtimestamp(t).strftime("%H:%M:%S")


class Log:
    """A game's log, its tandem lines with their times."""

    def __init__(self, path):
        self.raw = []
        self.lines = []
        opened = open(0, errors="replace", closefd=False) if str(path) == "-" else gzip.open(path, "rt", errors="replace") if str(path).endswith(".gz") else open(path, errors="replace")
        day, base = None, 0.0
        with opened as file:
            for line in file:
                if match := LINE.match(line):
                    stamp = match[1]
                    if stamp[:10] != day:
                        day = stamp[:10]
                        base = datetime.datetime.strptime(day, "%Y-%m-%d").timestamp()
                    at = base + int(stamp[11:13]) * 3600 + int(stamp[14:16]) * 60 + float(stamp[17:])
                    self.raw.append(line)
                    self.lines.append((at, match[2]))
        self.end = self.lines[-1][0] if self.lines else 0.0


def body(log):
    """A partner up and on foot without our controller."""
    state = {}
    found, seen = [], set()

    def of(player):
        return state.setdefault(player, {"seat": False, "life": 0, "busy": False, "kept": True, "off": False, "since": None})

    def settle(player, now):
        one = state[player]
        walks = one["off"] and one["kept"] and not one["seat"] and one["life"] == 0 and not one["busy"]
        if walks and one["since"] is None:
            one["since"] = now
        elif not walks and one["since"] is not None:
            if now - one["since"] > FROZEN:
                found.append((player, one["since"], now - one["since"]))
            one["since"] = None

    for now, said in log.lines:
        if "session ended" in said or "a world loaded" in said or said.startswith("our V behind a loading"):
            for player in state:
                state[player]["off"] = False
                settle(player, now)
            state.clear()
            continue
        match = PLAYER.match(said)
        if not match:
            continue
        player, word = match[1], match[2]
        one = of(player)
        if word.startswith("controller attached") or re.match(r"\d+ frames, body", word) or word.startswith("is entity"):
            one["off"] = False
            if "controller" in word:
                seen.add(player)
        elif word.startswith("controller detached"):
            one["off"] = True
        elif LET_GO.match(word):
            one["kept"] = False
        elif word.startswith("its body kept by our controller"):
            one["kept"] = True
        elif word.startswith(("seated in", "gets into", "in its seat")):
            one["seat"] = True
        elif word.startswith(("on foot", "out of its seat")):
            one["seat"] = False
        elif life := re.match(r"life (\d)", word):
            one["life"] = int(life[1])
        elif busy := re.match(r"busy (\d)", word):
            one["busy"] = busy[1] != "0"
        elif word == "left":
            one["off"] = False
        settle(player, now)
    for player, one in state.items():
        one["life"] = -1
        settle(player, log.end)
    if found:
        return "FAIL", f"{len(found)} time(s) a partner's V was up and on foot without our controller: " + ", ".join(
            f"player {p} {clock(t)} for {d:.0f} s" for p, t, d in found[:4]
        )
    return ("ok" if seen else "--"), f"{len(seen)} partner's V(s) on our controller"


def loading(log):
    since, times, worst = None, 0, (0.0, 0.0)
    for now, said in log.lines + [(log.end, "our V out of its loading screen")]:
        if said.startswith("our V behind a loading screen"):
            since, times = now, times + 1
        elif since is not None and said.startswith(("our V out of its loading screen", "session ended")):
            worst = max(worst, (now - since, since))
            since = None
    if worst[0] > LOADING:
        return "FAIL", f"our V behind a loading screen for {worst[0]:.0f} s from {clock(worst[1])} on"
    return ("ok" if times else "--"), f"{times} loading screen(s), the longest {worst[0]:.0f} s"


def car_bodies(shows):
    """The cars announced to `shows`: when the body of each was there (None: never)."""
    here, asked, said = {}, {}, False
    for now, line in shows.lines:
        if match := re.match(r"street: vehicle (\d+)'s body is here", line):
            said = True
            if here.get(match[1]) is None:
                here[match[1]] = now
        elif match := re.match(r"street: vehicle (\d+) .*spawning at", line):
            here.setdefault(match[1], None)
            asked.setdefault(match[1], now)
        elif match := re.match(r"street: check: vehicle (\d+)'s body asked for \(put off", line):
            asked[match[1]] = now
    # A log older than that line: from when it was asked for.
    return here if said else asked


def waits(runs, shows):
    """Those `runs` says sit in its cars with a body on `shows`, and their
    car's there too: each one's seconds from the last of these to its seat (or
    its end, or its car's) and whether it sat, by length; how many never sat."""
    told, here, sat, gone, away = {}, {}, {}, {}, {}
    for now, said in runs.lines:
        if match := re.match(r"npcs: (\d+) sits in \S+ of shared vehicle (\d+)", said):
            told.setdefault(match[1], (now, match[2]))
    for now, said in shows.lines:
        if match := re.match(r"levels: proxy (\d+) ", said):
            here.setdefault(match[1], now)
        elif match := re.match(r"npcs: proxy (\d+) seated in", said):
            sat.setdefault(match[1], now)
        elif match := re.match(r"npcs: proxy (\d+)\b.*(?:gone|leaves its seat|no longer shared|removed|died)", said):
            gone.setdefault(match[1], now)
    for log in (runs, shows):
        for now, said in log.lines:
            if match := re.match(r"street: (?:check: )?vehicle (\d+) .*no longer shared", said):
                away[match[1]] = min(now, away.get(match[1], now))
    bodies = car_bodies(shows)
    out = []
    for npc, (at, car) in told.items():
        # (One never announced there is a car of that game's own.)
        there = bodies.get(car, at)
        if npc not in here or there is None:
            continue
        since = max(at, here[npc], there)
        end = sat.get(npc, min(gone.get(npc, shows.end), away.get(car, shows.end)))
        if npc in sat or end > since:
            out.append((max(0.0, end - since), npc in sat))
    return sorted(out), sum(not done for _, done in out)


def riders(runs, shows):
    """Who sat late on `shows`."""
    those, never = waits(runs, shows)
    if not those:
        return "--", "nobody with a body here said to sit in a car of theirs"
    late = [wait for wait, _ in those if wait > RIDER]
    what = f"{len(late)} of {len(those)} with a body here over {RIDER:.0f} s without their seat ({never} never had it), {those[len(those) // 2][0]:.1f} s in the middle, {those[-1][0]:.0f} s at worst"
    if len(late) >= RIDERS_LEAST and len(late) >= RIDERS_SHARE * len(those):
        return "FAIL", what
    return ("ok" if len(those) >= RIDERS_LEAST else "--"), what


def lists(log):
    """Each `street list`: when, our V, the shared cars (id: ours, body, place, wreck, seats)."""
    out = []
    for now, said in log.lines:
        if not said.startswith("street list: "):
            continue
        if match := HERE.match(said):
            out.append((now, tuple(map(float, match.groups())), {}))
        elif out and (match := CAR.match(said)):
            place = match.groups()[4:7] if match[4] else match.groups()[8:11]
            out[-1][2][match[1]] = {
                "ours": match[2] == "ours",
                "record": match[3],
                "body": not match[4],
                "at": tuple(map(float, place)) if place[0] else None,
                "yaw": float(match[12] or 0),
                "wreck": match[13] == "1",
                "seats": match[14],
                "v": 0.0,
            }
    for i, (now, _, cars) in enumerate(out):
        for j in (i - 1, i + 1):
            if 0 <= j < len(out) and out[j][0] != now:
                for car, one in cars.items():
                    other = out[j][2].get(car)
                    if other and other["at"] and one["at"]:
                        one["v"] = max(one["v"], math.dist(one["at"], other["at"]) / abs(out[j][0] - now))
    return out


def empties(shows, runs, near=NEAR):
    """Moving cars near V on this game that somebody sits in on the one that
    runs them, list by list: how many, and how many have nobody in them here,
    in the list before or after as well (a rider of a moment ago is on its way
    to its seat)."""
    seen = empty = 0
    for i, (now, here, cars) in enumerate(shows):
        there = min(runs, key=lambda one: abs(one[0] - now), default=None)
        if not there or abs(there[0] - now) > LISTS_APART:
            continue
        for car, one in cars.items():
            driven = there[2].get(car, {"seats": "0"})["seats"] != "0"
            if one["body"] and not one["wreck"] and one["v"] >= MOVING and driven and math.dist(one["at"], here) <= near:
                seen += 1
                beside = [shows[j][2].get(car) for j in (i - 1, i + 1) if 0 <= j < len(shows)]
                empty += one["seats"] == "0" and any(other and other["body"] and other["seats"] == "0" for other in beside)
    return seen, empty


def empty_cars(shows, runs):
    seen, empty = empties(shows, runs)
    what = f"{empty} of {seen} sightings of a moving car within {NEAR:.0f} m with nobody in it, driven on the other game"
    if seen < EMPTY_LEAST:
        return "--", what
    return ("FAIL" if empty >= EMPTY_LEAST and empty > EMPTY_SHARE * seen else "ok"), what


def no_body(all_lists):
    since, found = {}, {}
    for now, here, cars in all_lists:
        for car in list(since):
            if car not in cars or cars[car]["body"]:
                del since[car]
        for car, one in cars.items():
            if not one["body"] and one["at"] and math.dist(one["at"], here) <= BODILESS_NEAR:
                since.setdefault(car, now)
                if now - since[car] >= BODILESS:
                    found[car] = (one, now - since[car], since[car])
    if found:
        return "FAIL", f"{len(found)} car(s) of the session near our V with no body here: " + ", ".join(
            f"{car} {one['record']} for {d:.0f} s from {clock(t)}" for car, (one, d, t) in list(found.items())[:4]
        )
    return ("ok" if len(all_lists) > 1 else "--"), f"{len(all_lists)} car list(s)"


def in_one_another(all_lists):
    since, found = {}, {}
    for now, _, cars in all_lists:
        stand = [(car, one) for car, one in cars.items() if one["body"] and one["v"] < MOVING / 2]
        close = {
            (a, b)
            for i, (a, one) in enumerate(stand)
            for b, other in stand[i + 1 :]
            if one["record"] != other["record"] and math.dist(one["at"], other["at"]) < INSIDE
        }
        since = {pair: since.get(pair, now) for pair in close}
        for (a, b), first in since.items():
            if now - first >= INSIDE_FOR:
                found[a, b] = (math.dist(cars[a]["at"], cars[b]["at"]), now - first, first)
    if found:
        return "FAIL", f"{len(found)} pair(s) of cars stand in one another: " + ", ".join(
            f"{a} and {b}, {apart:.1f} m apart for {d:.0f} s from {clock(t)}" for (a, b), (apart, d, t) in list(found.items())[:4]
        )
    return ("ok" if len(all_lists) > 1 else "--"), f"{len(all_lists)} car list(s)"


def coming_back(log):
    """(The session's words, not the notices': one language, whatever the game's.)"""
    since = most = None
    waits, home, wrong = 0, 0, []
    for now, said in log.lines + [(log.end, "")]:
        if since is not None and now - since > most + WAIT_OVER:
            wrong.append(f"{clock(since)}: neither back nor home {now - since:.0f} s later ({most:.0f} s at most)")
            since = None
        if match := re.match(r"session: waiting for the host, (\d+) s at most", said):
            # (Said again as it tries again: one wait.)
            if since is None:
                since, most, waits = now, float(match[1]), waits + 1
        elif said.startswith("session: back by itself"):
            since = None
        elif said.startswith("session: waited for the host in vain"):
            since, home = None, home + 1
    if wrong:
        return "FAIL", f"{len(wrong)} of {waits} wait(s) for a lost host went wrong: " + ", ".join(wrong[:3])
    return ("ok" if waits else "--"), f"{waits} wait(s) for a lost host, {home} ended at home"


def prop(log):
    off = [(float(match[2]), match[1], now) for now, said in log.lines if (match := re.match(r"scene: prop (\d+) did not take the host's grip \((-?[\d.]+) m off", said))]
    held = sum(bool(re.match(r"scene: prop \d+ set to the host's grip", said)) for _, said in log.lines)
    far = [one for one in off if one[0] > PROP_OFF]
    if far:
        return "FAIL", f"{len(far)} prop(s) of a scene off their hand: " + ", ".join(f"prop {n} {d:.2f} m, {clock(t)}" for d, n, t in far[:4])
    return ("ok" if held else "--"), f"{held} prop(s) set in a hand"


def dead_in_seat(log):
    last = {}
    for now, said in log.lines:
        if match := re.match(r"reaction: proxy (\d+) dead in its seat: .*ragdoll (\w+)", said):
            last[match[1]] = (match[2] == "true", now)
    limp = {npc: t for npc, (ragdoll, t) in last.items() if ragdoll}
    if limp:
        return "FAIL", f"{len(limp)} of {len(last)} killed in a seat are ragdolls in it: " + ", ".join(f"proxy {npc} {clock(t)}" for npc, t in list(limp.items())[:4])
    return ("ok" if last else "--"), f"{len(last)} killed in a seat"


def two_there(what, other):
    """The two cars soak-watch names as one twice are two on the other game
    as well (its traffic drove two of a record a metre apart,
    2026-12-26). It names one pair of them all: a run with more than one is
    judged as it is."""
    match = re.search(r"\((\d+) (?:proxy|ours) and (\d+) (?:proxy|ours)\).*; 1 car\(s\) so", what)
    if not match:
        return False
    both = [(cars[match[1]]["at"], cars[match[2]]["at"]) for _, _, cars in other if match[1] in cars and match[2] in cars]
    return any(a and b and math.dist(a, b) < 2 * soak().NEAR for a, b in both)


def standing(log):
    """By each rider's last measure in view."""
    drawn = {}
    unseen = 0
    for now, said in log.lines:
        if match := DRAWN.match(said):
            if match[7] == "true":
                drawn[match[1]] = (float(match[5]), match[4], now)
            else:
                unseen += 1
    wrong = {npc: row for npc, row in drawn.items() if row[0] > STANDS}
    maybe = sum(MAYBE_STANDS <= hips <= STANDS for hips, _, _ in drawn.values())
    what = f"{len(drawn)} riders measured in view" + (f", {maybe} neither sitting nor upright by their hips: look" if maybe else "")
    if wrong:
        return "FAIL", f"{len(wrong)} drawn upright in their seat (" + ", ".join(
            f"proxy {npc} hips {hips:.2f} m in {record}, {clock(t)}" for npc, (hips, record, t) in list(wrong.items())[:4]
        ) + f"); {what}"
    return ("ok" if drawn else "--"), what if drawn or not unseen else f"{unseen} measure(s), none in view"


def judge(game, partner=None):
    """(verdict, whose screen, watch, what) of each watch."""
    logs = [("ours", Log(game))] + ([("partner", Log(partner))] if partner else [])
    streets = {who: lists(log) for who, log in logs}
    watch = soak().watch
    out = []
    for i, (who, log) in enumerate(logs):
        out.append((*body(log), who, "body"))
        out.append((*loading(log), who, "loading"))
        if len(logs) == 2:
            other, runs = logs[1 - i]
            out.append((*riders(runs, log), who, "riders"))
            out.append((*empty_cars(streets[who], streets[other]), who, "empty cars"))
        out.append((*no_body(streets[who]), who, "no body"))
        out.append((*standing(log), who, "standing"))
        out.append((*in_one_another(streets[who]), who, "in one another"))
        out.append((*coming_back(log), who, "coming back"))
        out.append((*prop(log), who, "prop"))
        out.append((*dead_in_seat(log), who, "dead in a seat"))
        for verdict, name, what in watch(log.raw):
            if name == "doubles" and verdict == "FAIL" and len(logs) == 2 and two_there(what, streets[logs[1 - i][0]]):
                verdict, what = "ok", "two of one record side by side, on both games"
            if verdict.strip():
                out.append((verdict, what, who, name))
    return [(verdict, who, name, what) for verdict, what, who, name in out]


def pairs(folders):
    kept = set()
    for folder in folders:
        for path in sorted(glob.glob(f"{folder}/**/game.log", recursive=True) + glob.glob(f"{folder}/**/street-ours.log", recursive=True)):
            path = Path(path)
            size = (path.parent.name, path.stat().st_size)
            if size not in kept:
                kept.add(size)
                other = path.with_name("partner.log" if path.name == "game.log" else "street-partner.log")
                yield path, other if other.exists() else None


def main():
    words = [a for a in sys.argv[1:] if not a.startswith("--")]
    if "--kept" in sys.argv:
        tops = {ROOT, *(Path(p).parents[1] for p in glob.glob(str(ROOT.parent / "*/.cache/scenarios")))}
        runs = found = 0
        for game, partner in pairs(words or [f"{top}/.cache/scenarios" for top in sorted(tops)]):
            runs += 1
            wrong = [row for row in judge(game, partner) if row[0] == "FAIL"]
            found += bool(wrong)
            for _, who, name, what in wrong:
                print(f"{game.parent.name}: {who}: {name}: {what}")
        print(f"run-judge: {found} of {runs} runs show something wrong")
        return 0
    if not 1 <= len(words) <= 2 or "--help" in sys.argv:
        sys.exit(__doc__)
    rows = judge(*words)
    wrong = [row for row in rows if row[0] == "FAIL"]
    said = sum(row[0] == "ok" for row in rows) + len(wrong)
    for verdict, who, name, what in rows:
        if verdict == "FAIL" or "--brief" not in sys.argv:
            print(f"{verdict:4} {who}: {name}: {what}")
    print(f"run-judge: {len(wrong)} wrong, {said - len(wrong)} right, {len(rows) - said} with nothing to judge by")
    return 1 if wrong else 0 if said else 2


if __name__ == "__main__":
    sys.exit(main())
