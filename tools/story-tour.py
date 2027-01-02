#!/usr/bin/env python3
"""A tour of the story on the two test games, unattended: cutscenes and
scripted scenes of every kind played by the host with a guest beside it, each
judged as the two players lived it (docs/architecture/testing.md, "The story
tour"; the judge: tools/story-judge.py; the hands: tools/story-play.py).

  tools/story-tour.py run [STOP...]   the stops (none named: all), one after
        the other. One already judged is not played again (--again: it is);
        one that fails or crashes ends alone. The table, then both instances
        as they were. --name NAME: another run than this commit's
  tools/story-tour.py list            the stops and their moments: how each is
        reached, what both players should live, what it proves, the time
  tools/story-tour.py report          the table of a run, from what is kept
  tools/story-tour.py restore         after a run that was killed: both games
        stopped, their own saves and settings back
  tools/story-tour.py --self-test

Kept under ~/.cache/tandem/tour/NAME/STOP/: both logs, moments.json,
scores.json, timeline.txt, NN-ID-TIME-host.jpg and -guest.jpg.
Refused while another run holds the games: one of them up, its saves put
aside by another run, or a story-play, scenario or sweep on this machine.
Never the Steam game, never a save of the player's (the backup is copied).
"""

import argparse
import concurrent.futures
import contextlib
import fcntl
import importlib.util
import io
import json
import os
import re
import subprocess
import sys
import time
import traceback
from pathlib import Path

HERE = Path(__file__).resolve().parent


def module(name):
    spec = importlib.util.spec_from_file_location(name.replace("-", "_"), HERE / f"{name}.py")
    found = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(found)
    return found


sp, judge = module("story-play"), module("story-judge")
KEPT = Path.home() / ".cache/tandem/tour"
MINE = "run/story-saves/tour"  # in an instance: its saves were put aside by this tool
GUEST_SAVE = "ManualSave-15"
SECONDS_A_START = 210  # both games up and joined

# A moment: id, what it is for, what the guest should live (story-judge.py),
# when it begins (`at`: the host's objective; `sign`: a line of its log, its
# state or its tier) and ends (`to`: the objective that follows, or `over`: a
# line), and what the players should live in words.


def moment(id, kind, expect, should, at="", sign="", to="", over="", fight=False, cap=240):
    return dict(id=id, kind=kind, expect=expect, should=should, at=at, sign=sign, to=to, over=over, fight=fight, cap=cap)


SEATED = r"tier [345] "
RIDE_ON, RIDE_OFF = r"our ride: kind 3\b", r"our ride: kind [^3]"

# A stop: where the host starts (stage: kept by The Heist's run; backup: the
# player's old saves, copied; new: the game's own New Game; scene: a scene out
# of its quest, from a save), until when, and for how many minutes at most.
STOPS = [
    dict(id="cab", source="stage:1-delamain", until=r"wait_for_jackie_trunk|follow_jackie", minutes=9, moments=[
        moment("cab-ride", "quest ride as a passenger, seated talk", "eyes", "the guest in the host's eyes from the seat to the arrival, every line and choice", "cab_ride/", RIDE_ON, over=RIDE_OFF, cap=420)]),
    dict(id="lift", source="stage:3-lift", until=r"go_to_room", minutes=6, moments=[
        moment("lift", "lift with an NPC, a hall with a crowd", "own", "both ride up, beside each other and Jackie", r"take_elevator", to=r"go_to_room|follow_jackie", cap=150)]),
    dict(id="suite", source="stage:4-floor42", until=r"find_entry_point", minutes=8, moments=[
        moment("locked-door", "a corridor, then a door the story locks", "own", "the guest walks along; brought in once if the door shuts on it", r"go_to_room|talk_with_tbug", to=r"find_entry_point", cap=300)]),
    dict(id="motel", source="backup:ManualSave-3", until=r"johnny/(landing|get_off|server)", minutes=22, moments=[
        moment("dex-talk", "seated talk, tier 3 to 4", "either", "the host's eyes while it is held, its own V before", r"return/(room|talk_dex)", SEATED, to=r"go_to_bathroom|prepare|exit_toilet|johnny/", cap=300),
        moment("mirror", "mirror, a small locked room", "either", "no second V in the mirror, no fetching at the bathroom's door", r"return/(go_to_bathroom|prepare)", to=r"exit_toilet|johnny/", cap=180),
        moment("knockout", "scripted knock-out, fade, the host taken elsewhere", "either", "the blow seen through the host's eyes, one black, then where the host is", r"exit_toilet", to=r"johnny/", cap=240),
        moment("johnny", "playing as Johnny, a crowd, time and place changed", "eyes", "in the host's eyes all along", r"johnny/(stage|microphone|kerry|rooftop)", to=r"johnny/av_enter|shoot_cables", cap=420),
        moment("johnny-av", "ride with a gunfight, AV flight", "eyes", "in the host's eyes, the guest's own V safe", r"johnny/(av_enter|shoot_cables)", to=r"johnny/(landing|get_off|server)", fight=True, cap=300)]),
    dict(id="relic", source="backup:ManualSave-4", until=r"takemura/(talk_takemura|talk_with_johnny)", minutes=12, moments=[
        moment("johnny-home", "scripted blows at home, the host held in a pose", "either", "the host's eyes while it is held; the glitch goes with it", r"base/(johnny_talk|get_up|take_pills|eat_pills)", to=r"base/(sleep|prepare|check|put_on|eat_some)|takemura/", cap=360)]),
    dict(id="clouds", source="backup:ManualSave-6", until=r"05_leave_dollhouse", minutes=20, moments=[
        moment("club-door", "weapons left at the door, a crowd, locked rooms", "own", "the guest walks in, its weapons away like the host's", r"dollhouse/(weapons|into_dollhouse|go_reception|reception|elevator)", to=r"room_|dollhouse/sit|search_evelyn|info_evelyn", cap=300),
        moment("doll-talk", "seated talk in a closed booth", "either", "the host's eyes while it sits", r"dollhouse/(room_|sit)", SEATED, to=r"search_evelyn|info_evelyn|talk_tom|03_investigation", cap=300),
        moment("woodman", "a talk that turns into a boss's fight", "either", "the talk shared, then the guest free to fight", r"04_woodman/(ask|02|confront|interrogate|kill|data)", to=r"05_leave|04_woodman/johnny", fight=True, cap=240)]),
    dict(id="judy", source="backup:ManualSave-10", until=r"leave_apartment|q110", minutes=16, moments=[
        moment("judy-talk", "seated talk, a fade between two times of day", "either", "the host's eyes while it sits; one black at the fade", r"judys/(talk_judy|talk_evelyn|sit|sit_table)", SEATED, to=r"watch_bd|bd_|editing_room", cap=300),
        moment("braindance", "braindance", "eyes", "the host's picture from the wreath on to its end", r"judys/(bd_|06b_bd|watch_bd)", r"another world|braindance|our story flags (1|17|33|49|65|81)\b", to=r"leave_apartment|talk_johnny|q110", cap=420)]),
    dict(id="roadhouse", source="backup:ManualSave-12", until=r"q103_warhead/(?!roadhouse)|q104", minutes=10, moments=[
        moment("bar", "cutscene tier (5), drinks at a bar", "eyes", "the host's eyes at once, every line", r"roadhouse/(sit_stool|talk_panam)", SEATED, to=r"follow_panam_room|go_to_room|bed_", cap=360),
        moment("night", "fade, the night skipped", "either", "one black, the same morning for both", r"roadhouse/(follow_panam_room|go_to_room|bed_)", to=r"q103_warhead/(?!roadhouse)|q104", cap=200)]),
    dict(id="stout", source="backup:ManualSave-8", until=r"^(?!.*q003_stout)", minutes=9, moments=[
        moment("private", "romance, the host undressed", "private", "nothing of it on the guest, which stays free", r"enjoy_evening", to=r"^(?!.*q003_stout)", cap=300)]),
    dict(id="saul", source="backup:QuickSave-3", until=r"03_escape/(panam_talk|heating|morning)", minutes=18, moments=[
        moment("chase", "ride with a gunfight, a sandstorm", "either", "the guest along in the car or in the host's eyes, the same storm", r"02_infiltration/truck|03_escape/(no_chase|defend)", RIDE_ON, over=RIDE_OFF, fight=True, cap=420),
        moment("farm", "seated talk, the light and the set changed", "either", "the same house and light for both", r"03_escape/(sit_down|talk_saul|farm_prep)", to=r"03_escape/(panam_talk|heating|morning)", cap=300)]),
    dict(id="bench", source="backup:ManualSave-15", until=r"00c_|q112_0[2-9]", minutes=9, moments=[
        moment("bench", "seated talk in the street, a walker beside", "either", "the host's eyes once it sits, its people never the guest's to hurt", r"00_secret_meeting/", SEATED, to=r"00c_|q112_0[2-9]", cap=420)]),
    dict(id="call", source="backup:ManualSave-7", until=r"10_med_center/10_(hack|look|reach|listen|pick)|1[1-3]_", minutes=5, moments=[
        moment("holocall", "holocall in the field", "own", "the call heard, both walk on", r"10_call", to=r"10_med_center/10_(hack|look|reach|listen|pick)|1[1-3]_", cap=150)]),
    dict(id="corpo", source="new:corpo", until=r"lizzies/", minutes=16, moments=[
        moment("corpo-mirror", "mirror and a walk in a crowd", "either", "the guest along from the first picture", r"lobby/|office/01", to=r"office/02|office/0[3-9]|lizzies", cap=240),
        moment("corpo-av", "AV flight", "eyes", "in the host's eyes from the seat to the landing", r"office/(08|09|10)", RIDE_ON, over=RIDE_OFF, cap=300)]),
    dict(id="liberty", source="new:liberty", until=r"01_border/(get_to_stadium|access_garage|find_)", minutes=16, moments=[
        moment("songbird", "Phantom Liberty: a holocall with its glitches, held in place", "either", "the glitch goes with the call", r"q301_crash/00_hook/talk_songbird", to=r"go_waiting|get_to_combat|follow_songbird|01_border", cap=300),
        moment("border", "Phantom Liberty: a crowd at the gate, a set piece that changes the place", "either", "the same gate, soldiers and hole for both", r"q301_crash/(00_hook/go_waiting|01_border/side)", to=r"01_border/(get_to_stadium|access_garage|find_)", cap=420)]),
    dict(id="shower", source="scene:QuickSave-4", minutes=2, at="-1397.31 1278.07 123.08 0", scene=r"base\quest\minor_quests\mq000\scenes\mq000_01_apartment.scene", entry="in_shower", moments=[
        moment("shower", "the host undressed, in a fixture (a scene out of its quest)", "private", "nothing of it on the guest", "scene", cap=90)]),
    dict(id="whiteroom", source="scene:QuickSave-4", minutes=2, at="-915.00 1879.50 36.19 0", scene=r"base\quest\main_quests\part1\q101\scenes\q101_07b_whiteroom.scene", entry="whiteroom", moments=[
        moment("cyberspace", "cyberspace (a scene out of its quest)", "eyes", "the host's picture to its end", "scene", cap=75)]),
]  # fmt: skip

# What no save, stage or scene of ours reaches, and what stands nearest.
UNREACHED = [
    ("a boss's own intro (Royce, Oda, Sasquatch, the Chimera, Smasher)", "no save near one; out of its quest its arena is not loaded. woodman is the nearest, the boss-* scenarios the fights"),
    ("the long tier 5 cutscenes (the montage, the endings, the coma)", "hours from any start; bar is the one tier 5 scene within reach"),
    ("a scene through a machine's camera (the Flathead)", "stage 6-flathead is there, but the host's aim is not unattended yet (tools/story-aim.py)"),
]


def check_table():
    """What can be wrong in the table, said before a game is started."""
    ids = [m["id"] for s in STOPS for m in s["moments"]] + [s["id"] for s in STOPS]
    bad = [f"{i}: twice" for i in {m["id"] for s in STOPS for m in s["moments"]} if ids.count(i) > 2]
    for s in STOPS:
        if not re.match(r"(stage|backup|new|scene):[\w-]+$", s["source"]):
            bad.append(f"{s['id']}: source {s['source']}")
        for m in s["moments"]:
            for key in ("at", "sign", "to", "over"):
                re.compile(m[key])
            if m["expect"] not in judge.MAIN or not (m["at"] or m["sign"]):
                bad.append(f"{m['id']}: {m['expect']}, at {m['at']!r}")
    return bad


class Lost(Exception):
    """A game that answers no more."""


class Watch:
    """Follows one stop's moments in what both games say, and takes its
    screenshots. Fed by every look story-play takes at the games."""

    def __init__(self, stop, out, now=time.time):
        self.out, self.now = out, now
        self.found = [dict(m, **{"to_goal": m["to"], "from": None, "to": None, "shots": [], "compares": []}) for m in stop["moments"]]
        self.goal, self.signs, self.clock = "", "", 0.0
        self.shot_at, self.fight_since, self.heard = 0.0, None, {"H": now(), "G": now()}

    def first(self):
        return next((m for m in self.found if m["from"] is not None and m["to"] is None), None)

    def feed(self, host, guest):
        for who, lines in (("H", host), ("G", guest)):
            if any("test story state: at" in x for x in lines):
                self.heard[who] = self.now()
        quiet = max((self.now() - t, who) for who, t in self.heard.items())
        if quiet[0] > 120:
            raise Lost(f"the {'host' if quiet[1] == 'H' else 'guest'}'s game has said nothing for {quiet[0]:.0f} s")
        said = [m.groups() for x in host if (m := judge.LOG.match(x))]
        if said:
            d = said[-1]
            self.clock = int(d[1]) * 3600 + int(d[2]) * 60 + int(d[3]) + float(d[4] or 0)
        texts = [d[5] for d in said]
        for x in texts:
            if x.startswith("test story goal: "):
                self.goal = x[17:].split(" | ")[0]
            if re.match(r"our ride: kind ", x):
                self.signs = x
        state = next((x for x in reversed(texts) if x.startswith("test story state: at")), "")
        now = "\n".join([*texts, self.signs])
        # (By the log's own clock: both games' logs share the machine's.)
        for m in self.found:
            if m["from"] is None:
                if (not m["at"] or re.search(m["at"], self.goal)) and (not m["sign"] or re.search(m["sign"], now)):
                    m["from"], m["began"] = self.clock - 2, self.now()
            elif m["to"] is None:
                ended = "the next objective" if m["to_goal"] and re.search(m["to_goal"], self.goal) else ""
                if not ended and m["over"] and re.search(m["over"], self.signs):
                    ended = "its own end"
                if not ended and self.now() - m["began"] > m["cap"]:
                    ended = f"cut at {m['cap']} s"
                if ended:
                    # A little after: what comes back to the guest's V.
                    m["to"], m["ended"] = self.clock + 6, ended
        self.fight_since = (self.fight_since or self.now()) if "combat true" in state else None

    def pictures(self, pair):
        """A pair of screenshots of the moment that runs, now and then."""
        m = self.first()
        if m and self.now() - self.shot_at > 20 and len(m["shots"]) < 8:
            self.shot_at = self.now()
            n = f"{self.found.index(m) + 1:02d}-{m['id']}-{len(m['shots']) + 1}"
            names = {who: f"{n}-{who}.jpg" for who in ("host", "guest")}
            if pair(self.out / names["host"], self.out / names["guest"]):
                m["shots"].append({"t": self.clock, **names})

    def compared(self, name):
        m = self.first()
        if m:
            m["compares"].append(name)

    def close(self, why):
        for m in self.found:
            if m["from"] is not None and m["to"] is None:
                m["to"], m["ended"] = self.clock, why
            elif m["from"] is None:
                m["why"] = f"its moment did not begin ({why}; the objective then: {self.goal or 'none'})"
        keep = [{k: x for k, x in m.items() if k not in ("began",)} for m in self.found]
        (self.out / "moments.json").write_text(json.dumps(keep, indent=1))


# ---------------------------------------------------------------- the games


def busy(local=None):
    """Why the games are not ours to take, or ''."""
    local = subprocess.run(["pgrep", "-af", r"story-play\.py (play|start|setup)|tools/(scenario|sweep)\.sh"], capture_output=True, text=True).stdout if local is None else local
    others = [x for x in local.splitlines() if "pgrep" not in x and "story-tour" not in x]
    if others:
        return f"another run on this machine: {others[0][:160]}"
    who = sp.run("tools/instance.sh", "who", check=False).stdout
    if "no game running" not in who:
        return f"a game is up: {who.strip()[:300] or 'the machine did not answer'}"
    for name in (sp.HOST, sp.GUEST):
        if sp.remote(f"cd '{sp.ROOT}/{name}' && [ -d run/story-saves/original ] && [ ! -e {MINE} ] && echo held || true").strip():
            return f"instance {name}: its saves were put aside by another run (tools/story-play.py restore gives them back)"
    return ""


def aside():
    for name in (sp.HOST, sp.GUEST):
        sp.remote(f"""set -e; cd '{sp.ROOT}/{name}'; k=run/story-saves; mkdir -p $k; touch {MINE}
        if [ ! -d $k/original ]; then mv '{sp.SAVES}' $k/original; fi""")


def saves(name, source):
    """The instance's one save: a copy. `source`: a folder on the game machine."""
    sp.remote(f"""set -e; cd '{sp.ROOT}/{name}'; s='{sp.SAVES}'; test -e {MINE}; test -d run/story-saves/original; test -f '{source}/sav.dat'
    rm -rf "$s"; mkdir -p "$s"; cp -p run/story-saves/original/*.* "$s/"; cp -rp '{source}' "$s/ManualSave-0" """)


def up(name, role, called, port):
    game = sp.Game(name)
    game.sh("stop", check=False)
    game.sh("role", role)
    sp.run("task", "deploy:files", env={"GAME_DIR": game.dir})
    keys = "\\n".join([f"name = {called}", f"port = {port}", "saves = on", "host_world = on", "scene_test = on"])
    ini = f"{game.dir}/red4ext/plugins/tandem/tandem.ini"
    sp.remote(f"sed -i '/^\\(saves\\|host_world\\|name\\|port\\|scene_test\\) *=/d' '{ini}'; printf '{keys}\\n' >> '{ini}'")
    done = game.sh("start", check=False)
    if done.returncode:
        raise Lost(f"{name} did not start: {(done.stdout + done.stderr).strip()[-300:]}")
    return game


def until(game, pattern, secs, commands=(), key=None):
    """What the game's log says that matches, `commands` asked at each look."""
    end = time.time() + secs
    while time.time() < end:
        for line in sp.ask([game], {game.name: list(commands)}, 1)[game.name]:
            if re.search(pattern, line):
                return line
        if key:
            game.key(key)
    raise Lost(f"{game.name}: no '{pattern}' in {secs} s")


def new_game(game, which):
    """The game's own New Game from the co-op menu, each page by its command."""
    sp.ask([game], {game.name: []})
    sp.ask([game], {game.name: ["exit menu"]}, 1)
    until(game, r"campaign: reading the metadata", 60)
    time.sleep(8)
    until(game, r"coop: main menu page host:", 60, ["coop menu host"], key=sp.SPACE)
    until(game, r"coop: main menu: a new game", 20, ["coop pick start a new co-op game"])
    answers = {"start": "liberty" if which == "liberty" else "", "difficulty": "story", "lifepath": "corpo", "body": "male"}
    end = time.time() + 900
    while time.time() < end:
        line = until(game, r"newv: page \w+ ready|session: starting as host", 300)
        page = re.search(r"newv: page (\w+) ready", line)
        if not page:
            return
        sp.ask([game], {game.name: [f"coop newv next {answers.get(page[1], '')}".strip()]}, 1)
    raise Lost("the new game did not start in 15 min")


def scene(host, guest, stop, watch):
    """A scene out of its quest: started by the scene system's own entry."""
    x, y, z, yaw = stop["at"].split()
    sp.ask([host, guest], {host.name: [f"teleport {x} {y} {z} {yaw}"], guest.name: [f"teleport {float(x) + 2} {y} {z} {yaw}"]}, 12)
    sp.ask([host], {host.name: [f"story scene play info {stop['scene']}"]}, 5)
    said = sp.ask([host], {host.name: [f"story scene play {stop['scene']} {stop['entry']}"]}, 4)[host.name]
    answer = sp.last(said, "scene play: ")
    if "playing" not in "\n".join(said):
        raise Lost(f"the scene did not start: {answer[:200]}")
    watch.goal = "scene"
    end = time.time() + stop["moments"][0]["cap"] + 10
    while time.time() < end and watch.found[0]["to"] is None:
        said = sp.ask([host, guest], {host.name: ["test story state"], guest.name: ["test story state"]}, 0.6)
        if "hubs [" in sp.last(said[host.name], "test story state: "):
            host.key(sp.F)
        time.sleep(1)
    sp.ask([host], {host.name: ["story scene play stop"]}, 2)


def hooked(watch, host, guest):
    """story-play's own look at the games, ours along: both games' moment as
    felt with each, the moments followed, the screenshots taken."""
    plain, plain_compare = sp.ask, sp.compare
    missed = {host.name: [], guest.name: []}  # said between two looks (a walk's own)

    def pair(one, two):
        with concurrent.futures.ThreadPoolExecutor(2) as pool:
            return all(pool.map(lambda x: x[0].shot(x[1]), ((host, one), (guest, two))))

    def ask(games, commands, wait=0.5):
        look = len(games) == 2 and "test story state" in commands.get(host.name, [])
        if look:
            commands = {k: [*v, "test story felt"] for k, v in commands.items()}
        said = plain(games, commands, wait)
        for name, lines in said.items():
            missed[name] += lines
        if look:
            watch.feed(missed[host.name], missed[guest.name])
            missed[host.name], missed[guest.name] = [], []
            watch.pictures(pair)
            if watch.fight_since and time.time() - watch.fight_since > 25:
                watch.fight_since = None
                plain([host], {host.name: ["test story clear"]}, 0.5)
        return said

    def compare(a, b, out, tag):
        count = plain_compare(a, b, out, tag)
        watch.compared(f"{tag}-compare.txt")
        return count

    sp.ask, sp.compare = ask, compare
    return lambda: (setattr(sp, "ask", plain), setattr(sp, "compare", plain_compare))


def fetch(out):
    for name, as_ in ((sp.HOST, "host.log"), (sp.GUEST, "guest.log")):
        newest = sp.remote(f"ls -t '{sp.ROOT}/{name}/game/red4ext/logs/'tandem-*.log | head -1", check=False).strip()
        if newest:
            (out / as_).write_text(sp.remote(f"cat '{newest}'", check=False))


def play(stop, out):
    """One stop, from its saves to its scores. Why it ended early, or ''."""
    kind, _, where = stop["source"].partition(":")
    folder = f"{sp.ROOT}/{sp.HOST}/run/story-saves/stages/{where}" if kind == "stage" else f"{sp.BACKUP}/{'ManualSave-2' if kind == 'new' else where}"
    watch, undo, why = Watch(stop, out), lambda: None, ""
    host, guest = sp.Game(sp.HOST), sp.Game(sp.GUEST)
    try:
        saves(sp.HOST, folder)
        saves(sp.GUEST, f"{sp.BACKUP}/{GUEST_SAVE}")
        port = sp.run("tools/instance.sh", "port", sp.HOST).stdout.strip().split()[-1]
        host = up(sp.HOST, "host", "Nova", port)
        guest = up(sp.GUEST, "off", "Rook", port)
        if kind == "new":
            new_game(host, where)
        sp.join(port)
        if not sp.remote(f"cd '{guest.dir}'; grep -l 'in the session as player' $(ls -t red4ext/logs/tandem-*.log | head -1) || true").strip():
            raise Lost("the guest did not join")
        # Nobody dies on the way: what is looked at is the scene.
        sp.ask([host, guest], {host.name: ["god immortal"], guest.name: ["god immortal"]}, 1)
        watch.heard = dict.fromkeys(watch.heard, time.time())
        undo = hooked(watch, host, guest)
        if kind == "scene":
            scene(host, guest, stop, watch)
        else:
            sp.OUT = out.parent
            sp.play(argparse.Namespace(out=out.name, minutes=stop["minutes"], also=[], verbose=False, compare=True, until=stop["until"], jump=18, walks=2, stuck=170))
            for _ in range(6):  # the last moment's end, and what comes after
                sp.ask([host, guest], {host.name: ["test story goal", "test story state"], guest.name: ["test story state"]}, 1)
                time.sleep(1)
    except (Lost, SystemExit, subprocess.SubprocessError, OSError, ValueError, AttributeError, IndexError) as error:
        why = str(error)[:300] or type(error).__name__
        (out / "why.txt").write_text(traceback.format_exc())
        for game in (host, guest):
            (out / f"{game.name}-stacks.txt").write_text(game.sh("bt", check=False).stdout)
    finally:
        undo()
        for what in (lambda: watch.close(why or "the run's end"), lambda: fetch(out), lambda: host.sh("stop", check=False), lambda: guest.sh("stop", check=False)):
            try:
                what()
            except Exception as error:  # noqa: BLE001  (the next stop goes on)
                print(f"    {stop['id']}: {error}"[:200])
    if (out / "host.log").exists() and (out / "guest.log").exists():
        judge.judge_run(out)
    if why:
        (out / "failed.txt").write_text(why)
    return why


def restore():
    for name in (sp.HOST, sp.GUEST):
        ours = sp.remote(f"cd '{sp.ROOT}/{name}' && [ -e {MINE} ] && echo yes || true").strip()
        if not ours:
            print(f"{name}: nothing of ours to put back")
            continue
        game = sp.Game(name)
        game.sh("stop", check=False)
        print(sp.remote(f"""set -e; cd '{sp.ROOT}/{name}'; s='{sp.SAVES}'; k=run/story-saves/original
        if [ -d $k ]; then rm -rf "$s"; mv $k "$s"; fi; rm -f {MINE}; echo "{name}: its own saves are back ($(ls "$s" | wc -l))" """).strip())
        game.sh("role", "player", check=False)


# ---------------------------------------------------------------- the words


def minutes_of(stops):
    return sum(s["minutes"] for s in stops) + len(stops) * SECONDS_A_START / 60


def listed():
    for s in STOPS:
        print(f"{s['id']}  ({s['source']}, {s['minutes']} min at most)")
        for m in s["moments"]:
            print(f"    {m['id']:13} {m['kind']}\n{'':18}{m['expect']}: {m['should']}")
    print("\nA scene: stop shows the scene's own classes, tiers and holds: not that the quest brings both there, nor what follows it.")
    for what, why in UNREACHED:
        print(f"not reached: {what}: {why}")
    print(f"{sum(len(s['moments']) for s in STOPS)} moments, {len(STOPS)} stops, {minutes_of(STOPS) / 60:.1f} h at most")


def report(root):
    count = dict.fromkeys(("good", "poor", "broken", "not reached", "not judged"), 0)
    print(f"\n{'moment':14}{'verdict':13}in plain words")
    for s in STOPS:
        out = root / s["id"]
        scores = json.loads((out / "scores.json").read_text()) if (out / "scores.json").exists() else {}
        for m in s["moments"]:
            one = scores.get(m["id"], {"verdict": "not reached", "words": "its stop was not played" if not out.exists() else "its stop gave no logs"})
            count[one["verdict"]] += 1
            print(f"{m['id']:14}{one['verdict']:13}{one['words'][:230]}")
        if (out / "failed.txt").exists():
            print(f"{'':14}({s['id']} ended early: {(out / 'failed.txt').read_text()[:160]})")
    print("  ".join(f"{k} {n}" for k, n in count.items()) + f"\nscreenshot pairs, logs and scores: {root}")


def run(root, names, again):
    stops = [s for s in STOPS if not names or s["id"] in names]
    unknown = set(names) - {s["id"] for s in STOPS}
    if unknown:
        sys.exit(f"no such stop: {' '.join(sorted(unknown))} (tools/story-tour.py list)")
    KEPT.mkdir(parents=True, exist_ok=True)
    lock = (KEPT / "lock").open("w")
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        sys.exit("another tour runs on this machine")
    if not Path("build/windows/plugin/tandem.dll").exists():
        sys.exit("no build/windows/plugin/tandem.dll: take this commit's from CI first")
    held = busy()
    if held:
        sys.exit(f"not started: {held}")
    left = [s for s in stops if again or not (root / s["id"] / "scores.json").exists() or (root / s["id"] / "failed.txt").exists()]
    print(f"{len(left)} stops to play, {minutes_of(left):.0f} min at most; kept in {root}", flush=True)
    failed = 0
    try:
        aside()
        for s in left:
            out = root / s["id"]
            if out.exists():
                out.rename(out.with_name(f"{s['id']}.{time.strftime('%m%d-%H%M%S')}"))
            out.mkdir(parents=True)
            print(f"== {s['id']} ({time.strftime('%H:%M')})", flush=True)
            why = play(s, out)
            failed = failed + 1 if why else 0
            if why:
                print(f"    ended early: {why}", flush=True)
            if failed == 4:
                print("four stops in a row failed: the rest is left")
                break
    finally:
        restore()
    report(root)


# ---------------------------------------------------------------- the test


def self_test():
    import tempfile

    bad = check_table()
    if bad:
        sys.exit("story-tour self-test: " + "; ".join(bad))

    def line(t, text):
        return f"[2027-01-02 {t // 3600:02d}:{t // 60 % 60:02d}:{t % 60:02d}.000] [info    ] [   516] [tandem] [script] {text}"

    def state(tier, combat="false"):
        return f"test story state: at 1 2 3 yaw 0 tier {tier} combat {combat} detected 0 zone 0 menu false car none selected -1 hubs"

    def check(what, got, want):
        if got != want:
            sys.exit(f"story-tour self-test: {what}: {got!r}, not {want!r}")

    at = [1000.0]
    motel = next(s for s in STOPS if s["id"] == "motel")
    with tempfile.TemporaryDirectory() as d:
        watch = Watch(motel, Path(d), now=lambda: at[0])

        def look(goal, tier, seconds=2):
            at[0] += seconds
            t = int(at[0])
            watch.feed([line(t, f"test story goal: q005_heist/{goal}* 1 2 3 4"), line(t, state(tier))], [line(t, state(1))])

        look("return/room", 2)
        check("the walk in is not the talk", watch.first(), None)
        look("return/room", 3)
        check("seated: the talk", watch.first()["id"], "dex-talk")
        watch.pictures(lambda one, two: True)
        look("return/go_to_bathroom", 2)
        check("the next moment", watch.first()["id"], "mirror")
        look("return/exit_toilet", 2)
        look("johnny/stage", 2)
        look("johnny/stage", 2, 430)
        watch.close("the run's end")
        kept = {m["id"]: m for m in json.loads((Path(d) / "moments.json").read_text())}
        check("the talk's window", (kept["dex-talk"]["from"], kept["dex-talk"]["to"], len(kept["dex-talk"]["shots"])), (1002.0, 1012.0, 1))
        check("its cap", kept["johnny"]["ended"], "cut at 420 s")
        check("one never begun", (kept["johnny-av"]["from"], "johnny/stage" in kept["johnny-av"]["why"]), (None, True))
        (Path(d) / "host.log").write_text("\n".join(line(i, state(3 if i < 1010 else 2)) for i in range(1000, 1500)))
        (Path(d) / "guest.log").write_text("\n".join(line(i, state(1)) for i in range(1000, 1500)))
        with contextlib.redirect_stdout(io.StringIO()):
            scores = judge.judge_run(d)
        check("scored from what was kept", (scores["mirror"]["verdict"], scores["johnny"]["verdict"], scores["johnny-av"]["verdict"]), ("good", "broken", "not reached"))
        at[0] += 130
        try:
            watch.feed([], [])
            check("a silent game", "went on", "lost")
        except Lost:
            pass
        ride = Watch(STOPS[0], Path(d), now=lambda: at[0])
        ride.feed([line(2000, "test story goal: q005_heist/cab_ride/talk* -"), line(2000, "our ride: kind 3, flags 2"), line(2000, state(3))], [line(2000, state(1))])
        ride.feed([line(2100, "our ride: kind 0, flags 0"), line(2100, state(2))], [line(2100, state(1))])
        check("a ride by its own signs", (ride.found[0]["from"], ride.found[0]["ended"]), (1998.0, "its own end"))
    check("another run's process", busy("12 python3 tools/story-play.py play --until x").startswith("another run"), True)
    print(f"story-tour self-test: ok ({sum(len(s['moments']) for s in STOPS)} moments, {len(STOPS)} stops)")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("verb", nargs="?", choices=("run", "list", "report", "restore"), default="list")
    parser.add_argument("stops", nargs="*")
    parser.add_argument("--again", action="store_true")
    parser.add_argument("--name", default="")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    os.chdir(HERE.parent)
    if args.self_test:
        return self_test()
    if args.verb == "list":
        return listed()
    root = KEPT / (args.name or "run-" + subprocess.run(["git", "rev-parse", "--short", "HEAD"], capture_output=True, text=True).stdout.strip())
    if args.verb == "restore":
        held = subprocess.run(["pgrep", "-af", r"story-tour\.py run"], capture_output=True, text=True).stdout
        if held.strip():
            sys.exit(f"a tour runs: {held.strip()[:160]}")
        return restore()
    return report(root) if args.verb == "report" else run(root, args.stops, args.again)


if __name__ == "__main__":
    main()
