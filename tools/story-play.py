#!/usr/bin/env python3
"""A story quest played unattended on two real games, the partner beside it.

The host instance (TANDEM_INSTANCE, default a) plays the tracked quest as a
player would: the first dialogue option, the prompt's key, its V put at the
objective's marker when nothing else moves the quest on. The guest instance
(TANDEM_PARTNER, default c) has joined and does nothing (or --misbehave). At
every new objective both games are compared (tools/world-compare.py, two
screenshots), and the whole run is a timeline of what each showed.

  tools/story-play.py setup [--host SAVE] [--guest SAVE]
        both instances' saves put aside (INSTANCE/run/story-saves/original)
        and one save of the backup copied into each
  tools/story-play.py start [--only NAME]   deploy, both games up (or that
        one), the guest joined
  tools/story-play.py play [--until REGEX] [--minutes M] [--out NAME]
        play until the objective's path matches, or it sticks
  tools/story-play.py keep NAME     the host saves here; kept as a stage
  tools/story-play.py stage NAME    the host's one save is that stage's
  tools/story-play.py both TEXT     a command to both; host|guest TEXT: to one
  tools/story-play.py look [NAME]   the state line and a screenshot of both
  tools/story-play.py walk host|guest X Y Z   its V there on foot
  tools/story-play.py stop | restore   both games stopped; restore: then the
        instances' own saves put back

Evidence: ~/.cache/tandem/heist/OUT/ (timeline.txt, NN-GOAL-host.png...).
The test commands it plays by are scripts/tandem/StoryTest.reds.
"""

import argparse
import os
import re
import shlex
import subprocess
import sys
import time
from pathlib import Path

HOST = os.environ.get("TANDEM_INSTANCE", "a")
GUEST = os.environ.get("TANDEM_PARTNER", "c")
MACHINE = os.environ.get("GAME_HOST", "anya")
ROOT = "/data/Steam/tandem-instances"
BACKUP = f"{ROOT}/saves-backup-2026-11-21/Cyberpunk 2077"
SAVES = "compatdata/pfx/drive_c/users/steamuser/Saved Games/CD Projekt Red/Cyberpunk 2077"
OUT = Path.home() / ".cache/tandem/heist"
# What an objective needs beyond going there: where V stands, what it scans.
SCANS = {"find_entry_point": ((-2203.7, 1790.0, 163.1), (-2203.99, 1792.84, 163.3))}
# Where V must stand, and look, to be offered an objective's choice.
STANDS = {"take_control_chip": ((-2201.3, 1783.9, 163.1), (-2199.86, 1784.05, 163.9))}
PREFER = re.compile(r"let's go|let's do|I'm ready|Ready", re.I)
RING = [(0, 0), (1.3, 0), (-1.3, 0), (0, 1.3), (0, -1.3), (1.0, 1.0), (-1.0, -1.0), (2.2, 0), (-2.2, 0)]
F, C, SPACE, ESC = 33, 46, 57, 1
# What goes wrong in a log whatever the stage.
ALARMS = re.compile(
    r"watchdog: game thread silent|curtain: black too long|degraded: (state|fallback) (?!v lipsync)|did not hold|"
    r"spectate: (watching|still|our own)|company:|ride: |travel: |arrival: |revive: |hunted: |"
    r"\[(warning|error)\]",
)


def run(*args, check=True, env=None):
    done = subprocess.run(args, capture_output=True, text=True, env={**os.environ, **(env or {})})
    if check and done.returncode:
        sys.exit(f"{' '.join(args)}: {(done.stdout + done.stderr).strip()[-900:]}")
    return done


def remote(script, check=True):
    return run("ssh", "-o", "ControlMaster=auto", "-o", "ControlPath=/tmp/story-play-%C", "-o", "ControlPersist=120", MACHINE, f"bash -c {shlex.quote(script)}", check=check).stdout


class Game:
    def __init__(self, name):
        self.name = name
        self.dir = f"{ROOT}/{name}/game"
        self.seen = None  # (file, bytes read)

    def sh(self, *args, check=True):
        env = {"TANDEM_INSTANCE": self.name, "TANDEM_PREBUILT": "1"}
        return run("tools/game.sh", *args, check=check, env=env)

    def key(self, *codes):
        names = ["Escape" if c == ESC else str(c + 8) for c in codes]
        run("tools/instance.sh", "xdo", self.name, "key", *names, check=False)

    def wheel_down(self):
        run("tools/instance.sh", "xdo", self.name, "click", "5", check=False)

    def shot(self, into):
        done = self.sh("shot", f"story-{self.name}", check=False)
        path = done.stdout.strip().splitlines()[-1:] or [""]
        if done.returncode or not Path(path[0]).exists():
            return False
        run("magick", path[0], "-resize", "960x", "-quality", "82", str(into), check=False)
        return True


def ask(games, commands, wait=0.5):
    """Each command given to each game in turn; what each log said since the
    last call: {name: [lines]}. One ssh for all."""
    script = ["shopt -s nullglob"]
    for game in games:
        file, size = game.seen or ("", 0)
        script.append(f"cd '{game.dir}'; l=$(ls -t red4ext/logs/tandem-*.log | head -1); s_{game.name}=$(stat -c %s $l)")
        for text in commands.get(game.name, []):
            script.append(
                "f=red4ext/plugins/tandem/tandem.cmd; for i in $(seq 1 60); do [ -e $f ] || break; sleep 0.05; done; "
                f"[ -e $f ] && echo '@@busy {game.name}' || {{ printf '%s\\n' {shlex.quote(text)} > $f.new; mv -f $f.new $f; }}"
            )
    script.append(f"sleep {wait}")
    for game in games:
        file, size = game.seen or ("", 0)
        script.append(
            f"cd '{game.dir}'; l=$(ls -t red4ext/logs/tandem-*.log | head -1); s=$(stat -c %s $l); "
            f"o={size}; [ \"$l\" = '{file}' ] || o={f'$s_{game.name}' if not file else 0}; [ $s -ge $o ] || o=0; "
            f"echo \"@@log {game.name} $l $s\"; tail -c +$((o + 1)) $l | head -c $((s - o))"
        )
    said, current, by = {g.name: [] for g in games}, None, {g.name: g for g in games}
    for line in remote("\n".join(script), check=False).splitlines():
        if line.startswith("@@log "):
            _, current, file, size = line.split()
            by[current].seen = (file, int(size))
        elif line.startswith("@@busy "):
            said[line.split()[1]].append("@@ takes no command")
        elif current:
            said[current].append(line)
    return said


def last(lines, what):
    for line in reversed(lines):
        if what in line:
            return line.split(what, 1)[1].strip()
    return ""


def place(game):
    said = last(ask([game], {game.name: ["test story state"]}, 0.15)[game.name], "test story state: at ")
    return [float(v) for v in said.split()[:3]] if said else None


def walk(game, x, y, z, within=1.2, limit=60):
    """Its V on foot along the game's own navmesh way, by the W key, its eyes
    on the next turn: what fires the areas a teleport jumps over."""
    begun, still, before = time.time(), 0, None
    while time.time() - begun < limit:
        here = place(game)
        if not here:
            continue
        if abs(here[0] - x) + abs(here[1] - y) < within:
            return True
        still = still + 1 if before and abs(here[0] - before[0]) + abs(here[1] - before[1]) < 0.15 else 0
        if still > 5:
            return False
        before = here
        way = last(ask([game], {game.name: [f"test query walk {x} {y} {z}"]}, 0.15)[game.name], " = ")
        turns = [[float(v) for v in t.split()] for t in way.split("|")] if way and way != "none" else [[x, y, z]]
        ahead = [t for t in turns if abs(t[0] - here[0]) + abs(t[1] - here[1]) > 0.8] or [[x, y, z]]
        far = ((ahead[0][0] - here[0]) ** 2 + (ahead[0][1] - here[1]) ** 2) ** 0.5
        ask([game], {game.name: [f"test story look {ahead[0][0]} {ahead[0][1]} {ahead[0][2] + 1.5}"]}, 0.45)
        game.sh("hold", f"{min(2.0, max(0.3, far / 3)):.1f}", "17", check=False)
    return False


def scan(game, stand, at):
    ask([game], {game.name: ["teleport {} {} {}".format(*stand)]}, 1)
    run("tools/instance.sh", "xdo", game.name, "keydown", "23", check=False)
    ask([game], {game.name: ["test story look {} {} {}".format(*at)]}, 4)
    run("tools/instance.sh", "xdo", game.name, "keyup", "23", check=False)


def setup(host_save, guest_save):
    for name, save in ((HOST, host_save), (GUEST, guest_save)):
        print(
            remote(f"""set -e; cd '{ROOT}/{name}'; s='{SAVES}'; k=run/story-saves
            mkdir -p $k; if [ ! -d $k/original ]; then mv "$s" $k/original; fi
            rm -rf "$s"; mkdir -p "$s"; cp -p $k/original/*.* "$s/"; cp -rp '{BACKUP}/{save}' "$s/"; echo {name}: $(ls "$s" | tr '\\n' ' ')""").strip()
        )


def start(keys, only=""):
    who = run("tools/instance.sh", "who").stdout
    if "player's" in who:
        sys.exit(f"the player's game runs: not started\n{who}")
    host, guest = Game(HOST), Game(GUEST)
    port = run("tools/instance.sh", "port", HOST).stdout.strip().split()[-1]
    for game, role, name in ((host, "host", "Nova"), (guest, "off", "Rook")):
        if only and game.name != only:
            continue
        game.sh("stop", check=False)
        game.sh("role", role)
        run("task", "deploy:files", env={"GAME_DIR": game.dir})
        extra = "\\n".join([f"name = {name}", f"port = {port}", "saves = on", "host_world = on", *keys])
        ini = f"{game.dir}/red4ext/plugins/tandem/tandem.ini"
        remote(f"sed -i '/^\\(saves\\|host_world\\|name\\|port\\) *=/d' '{ini}'; printf '{extra}\\n' >> '{ini}'")
    for game in (host, guest):
        if only and game.name != only:
            continue
        done = game.sh("start", check=False)
        print(f"{game.name}: {(done.stdout + done.stderr).strip().splitlines()[-1][:200]}")
        if done.returncode:
            sys.exit(1)
    join(port)


def join(port=None):
    host, guest = Game(HOST), Game(GUEST)
    port = port or run("tools/instance.sh", "port", HOST).stdout.strip().split()[-1]
    ask([guest], {GUEST: []})
    guest.sh("cmd", f"coop join 127.0.0.1:{port}")
    begun, lines = time.time(), []
    while time.time() - begun < 150:
        time.sleep(2)
        lines += ask([guest], {})[GUEST]
        text = "\n".join(lines)
        if "in the session as player" in text and re.search(r"travel: arrived next to|arrival: beside .* already|arrival: given up", text):
            print("joined:", re.search(r"(travel: arrived next to|arrival: ).*", text)[0])
            return
    print("the guest did not arrive in 150 s:", "\n".join(lines[-5:]))


def compare(host, guest, out, tag):
    for game in (host, guest):
        game.shot(out / f"{tag}-{'host' if game is host else 'guest'}.jpg")
    done = run("tools/world-compare.py", "--instances", HOST, GUEST, "--near", "40", check=False)
    (out / f"{tag}-compare.txt").write_text(done.stdout + done.stderr)
    return len(re.findall(r"^  ", done.stdout, re.M))


def play(args):
    host, guest = Game(HOST), Game(GUEST)
    out = OUT / (args.out or time.strftime("play-%m%d-%H%M"))
    out.mkdir(parents=True, exist_ok=True)
    log = (out / "timeline.txt").open("a")

    def say(text):
        line = f"{time.strftime('%H:%M:%S')} {text}"
        print(line[:420], file=log, flush=True)
        if args.verbose:
            print(line[:420], flush=True)

    shown, goal, number, moved, jumped = {}, "", 0, time.time(), 0
    tries, ring, hub_was, end = 0, 0, "", time.time() + 60 * args.minutes
    verdict, pin_was = "time is up", None
    begun = time.time()
    while time.time() < end:
        words = ["test story goal", "test story state", *args.also]
        said = ask([host, guest], {HOST: words, GUEST: ["test story state"]}, 0.6)
        for who, name in (("H", HOST), ("G", GUEST)):
            for line in said[name]:
                if ALARMS.search(line) and "test story" not in line and "command:" not in line:
                    body = line.split("[tandem] ", 1)[-1]
                    if body != shown.get(who + "alarm"):
                        shown[who + "alarm"] = body
                        say(f"{who}   | {body}")
            state = last(said[name], "test story state: ")
            if state:
                coarse = re.sub(r"^at \S+ \S+ \S+ yaw \S+ |selected \S+ ", "", state)
                if coarse != shown.get(who):
                    shown[who] = coarse
                    say(f"{who} {state}")
                shown[who + "full"] = state
        now = last(said[HOST], "test story goal: ")
        if now:
            paths = re.sub(r" -?\d+\.\d+ -?\d+\.\d+ -?\d+\.\d+ \d+\.\d+|\*| -(?= |$)", "", now)
            if paths != goal:
                goal, number, moved, jumped, tries, ring = paths, number + 1, time.time(), 0, 0, 0
                say(f"== GOAL {number}: {now}")
                if args.compare:
                    tag = f"{number:02d}-" + re.sub(r"\W+", "_", paths.split(" ")[0].split("/", 1)[-1])[:50]
                    say(f"   compared: {compare(host, guest, out, tag)} lines ({tag})")
                if args.until and re.search(args.until, paths.split(" | ")[0]) and number > 1:
                    verdict = f"reached {paths.split(' | ')[0]}"
                    break
            # A marker on the move (who V follows) is the quest going on.
            pin = re.search(r" (-?\d+\.\d+) (-?\d+\.\d+) -?\d", now)
            if pin and (pin_was is None or abs(float(pin[1]) - pin_was[0]) + abs(float(pin[2]) - pin_was[1]) > 3):
                pin_was = (float(pin[1]), float(pin[2]))
                moved = time.time() if time.time() - moved > 20 else moved
        wants = next((SCANS[k] for k in SCANS if k in goal.split(" | ")[0]), None)
        if wants and time.time() - max(moved, jumped) > args.jump:
            jumped = time.time()
            say("   the host scans")
            scan(host, *wants)
        wants = next((STANDS[k] for k in STANDS if k in goal.split(" | ")[0]), None)
        if wants and "hubs [" not in shown.get("Hfull", "") and time.time() - max(moved, jumped) > args.jump:
            jumped = time.time()
            ask([host], {HOST: ["teleport {} {} {}".format(*wants[0])]}, 1)
            ask([host], {HOST: ["test story look {} {} {}".format(*wants[1])]}, 0.8)
            continue
        state = shown.get("Hfull", "")
        hubs = re.search(r"hubs( \[.*\])", state)
        if hubs:
            if hubs[1] != hub_was:
                hub_was, tries, moved = hubs[1], 0, time.time()
            tries += 1
            # The option that goes on with the quest, else the first; then
            # down the list.
            options = re.sub(r"^ \[[^/]*/ |\].*", "", hubs[1]).split(" / ")
            better = [i for i, o in enumerate(options) if PREFER.search(o)]
            for _ in range(better[0] if better and tries == 1 else 0):
                host.wheel_down()
            if tries > 3:
                host.wheel_down()
            host.key(F)
        elif " prompt" in state and "car none" in state:
            tries += 1
            if tries < 6:
                host.key(F)
        else:
            hub_was, tries = "", 0
            away = re.search(r" (\d+\.\d+)(?: \||$)", now.split(" | ")[0]) if now else None
            idle = time.time() - max(moved, jumped)
            if args.jump and away and idle > (args.jump if float(away[1]) > 5 else 3 * args.jump) and "car none" in state and re.search("tier [12]", state):
                jumped = time.time()
                # Onto the marker first, then around it, its eyes on it: an
                # interaction is offered from some sides only (the cab's door).
                x, y, z = re.search(r" (-?\d+\.\d+) (-?\d+\.\d+) (-?\d+\.\d+) ", now).groups()
                if ring < args.walks and walk(host, float(x), float(y), float(z) - 1.6, 2.0, 15):
                    jumped = time.time()
                    ring += 1 if float(away[1]) < 5 else 0
                    say(f"   the host walked to its marker ({away[1]} m)")
                    continue
                dx, dy = RING[max(0, ring - args.walks) % len(RING)]
                ring += 1
                here = float(state.split()[3])
                floor = here if abs(here - float(z)) < 2.5 else float(z)
                say(f"   the host to its marker ({away[1]} m), {dx} {dy} off it")
                ask([host], {HOST: [f"teleport {float(x) + dx:.2f} {float(y) + dy:.2f} {floor:.2f}"]}, 1)
                ask([host], {HOST: [f"test story look {x} {y} {min(float(z), floor + 1.4):.2f}"]}, 0.8)
        if time.time() - moved > args.stuck:
            verdict = f"STUCK {args.stuck:.0f} s at {now or 'no objective'}"
            break
        time.sleep(0.8)
    compare(host, guest, out, f"{number + 1:02d}-end")
    say(f"== {verdict}")
    print(f"{verdict}; {number} goals in {time.time() - begun:.0f} s; {out}/timeline.txt")


def look(name):
    host, guest = Game(HOST), Game(GUEST)
    said = ask([host, guest], {HOST: ["test story goal", "test story state"], GUEST: ["test story state"]}, 0.8)
    print("goal ", last(said[HOST], "test story goal: ") or "?")
    OUT.mkdir(parents=True, exist_ok=True)
    for who, game in (("host ", host), ("guest", guest)):
        print(who, last(said[game.name], "test story state: ") or "no answer")
        game.shot(OUT / f"{name}-{who.strip()}.jpg")
    print(f"{OUT}/{name}-host.jpg, -guest.jpg")


def keep(name):
    host = Game(HOST)
    before = remote(f"ls -t '{ROOT}/{HOST}/{SAVES}'").split("\n")[0]
    said = ask([host], {HOST: [f"test story save {name}"]}, 6)[HOST]
    answer = last(said, "test story save: ") or "no answer"
    if answer != "asked":
        sys.exit(f"not kept: {answer}")
    print(
        remote(f"""cd '{ROOT}/{HOST}'; s='{SAVES}'; n=$(ls -td "$s"/*/ | head -1); sleep 2; mkdir -p run/story-saves/stages
        rm -rf 'run/story-saves/stages/{name}'; cp -rp "$n" 'run/story-saves/stages/{name}'; echo "$(basename "$n") (before: {before}) kept as {name}, $(stat -c %y "$n/sav.dat" | cut -c12-19)" """).strip()
    )


def stage(name):
    print(
        remote(f"""set -e; cd '{ROOT}/{HOST}'; s='{SAVES}'; test -d run/story-saves/original; test -d 'run/story-saves/stages/{name}'
        rm -rf "$s"/*Save-*; cp -rp 'run/story-saves/stages/{name}' "$s/ManualSave-0"; ls "$s" """).strip()
    )


def restore():
    for name in (HOST, GUEST):
        Game(name).sh("stop", check=False)
        print(
            remote(f"""set -e; cd '{ROOT}/{name}'; s='{SAVES}'; k=run/story-saves/original
            if [ -d $k ]; then rm -rf "$s"; mv $k "$s"; echo "{name}: its own saves are back ($(ls "$s" | wc -l))"; else echo "{name}: nothing to put back"; fi""").strip()
        )


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("verb", choices="setup start join play keep stage both host guest walk look stop restore".split())
    parser.add_argument("text", nargs="*", help="(a negative number after --)")
    parser.add_argument("--host", default="ManualSave-2")
    parser.add_argument("--guest", default="ManualSave-15")
    parser.add_argument("--all", action="store_true", help="every line said since, not the command's alone")
    parser.add_argument("--also", action="append", default=[], help="a command more to the host at each look")
    parser.add_argument("--only", default="")
    parser.add_argument("--until", default="")
    parser.add_argument("--minutes", type=float, default=20)
    parser.add_argument("--stuck", type=float, default=150)
    parser.add_argument("--jump", type=float, default=25, help="seconds idle before the host goes to its marker (0: never)")
    parser.add_argument("--walks", type=int, default=3, help="tries on foot before it is put there")
    parser.add_argument("--out", default="")
    parser.add_argument("--no-compare", dest="compare", action="store_false")
    parser.add_argument("-v", "--verbose", action="store_true")
    args = parser.parse_args()
    os.chdir(Path(__file__).resolve().parent.parent)
    text = " ".join(args.text)
    if args.verb == "setup":
        setup(args.host, args.guest)
    elif args.verb == "start":
        start(args.text, args.only)
    elif args.verb == "join":
        join()
    elif args.verb == "play":
        play(args)
    elif args.verb == "keep":
        keep(text)
    elif args.verb == "stage":
        stage(text)
    elif args.verb == "look":
        look(text or "look")
    elif args.verb in ("both", "host", "guest"):
        games = [Game(n) for n in {"both": (HOST, GUEST), "host": (HOST,), "guest": (GUEST,)}[args.verb]]
        ask(games, {})
        for name, lines in ask(games, {g.name: [text] for g in games}, 1.5).items():
            print("\n".join(f"{name} {line[:600]}" for line in lines[-400:] if args.all or "command:" not in line and text.split()[0] in line))
    elif args.verb == "walk":
        who, *to = args.text
        game = Game({"host": HOST, "guest": GUEST}[who])
        ask([game], {})
        print("there" if walk(game, *map(float, to)) else "not there", place(game))
    elif args.verb == "stop":
        for name in (HOST, GUEST):
            Game(name).sh("stop", check=False)
    else:
        restore()


if __name__ == "__main__":
    main()
