#!/usr/bin/env python3
"""A fake game machine for tools/scenario.sh (docs/architecture/testing.md,
"The fake game"): one or two games that take tandem.cmd, write tandem's log
and answer what every scenario asks (test reset, test query, teleport,
degraded, coop), on a virtual clock (vclock.c), with the rest of what they
say taken from a story (tests/harness/stories/NAME.json).

stage.py runs a scenario against it; this file is the server its programs
(bin/, fgc) talk to over one socket, one request at a time: a run is the
same whatever the load of the machine.
"""

import heapq
import mmap
import os
import re
import shutil
import signal
import socket
import struct
import subprocess
import time
from pathlib import Path

FIELD = "\x1f"
BOOT = [
    "tandem 0.0.0+0000000 loaded (protocol 1)",
    "game 3.0.88.65183 (built for patch 2.51, 3.0.88.65183)",
    "engine: 46 features on, 0 off, 2 not asked for",
    "[script] system attached",
    "[script] main menu world: not a game",
]
ANSWERS = {
    "world": "running", "busy": "workspot 0 tier 1", "settle": "armed", "mounted": "none", "health": "100",
    "players": "none",
}
GAME_EXE = "S:\\tandem\\bin\\x64\\Cyberpunk2077.exe"
FIELD_SPOT = (-915.0, 1879.5, 36.19)


# The games' instances: names no real one can have (tools/instance.sh create
# refuses them). A story calls them a and b.
FAKE = "fake-"


def instance_of(name):
    return FAKE + name.removeprefix(FAKE)


class Peer:
    def __init__(self, pid, log, args, number):
        self.pid, self.log, self.args, self.number = pid, Path(log), args, number


class Game:
    """One instance: its folder, its log, where its V stands."""

    def __init__(self, world, name, directory):
        self.world, self.name, self.dir = world, name, Path(directory)
        self.pid, self.log, self.role, self.at = None, None, "off", FIELD_SPOT
        self.queries, self.players, self.runs, self.taken = {}, {}, 0, 0
        self.start_sim, self.money, self.down_at = 0.0, 1000, 0.0
        self.child = None
        (self.dir / "red4ext/logs").mkdir(parents=True, exist_ok=True)
        (self.dir / "red4ext/plugins/tandem").mkdir(parents=True, exist_ok=True)
        (self.dir / "r6/logs").mkdir(parents=True, exist_ok=True)
        (self.dir.parent / "compatdata/pfx/drive_c/users/steamuser/Saved Games/CD Projekt Red/Cyberpunk 2077").mkdir(parents=True, exist_ok=True)
        (self.dir / "red4ext/plugins/tandem/tandem.ini").write_text("role = off\nport = 0\n")
        (self.dir / "red4ext/plugins/tandem/tandem.dll").write_bytes(b"MZ\0" + b"0.0.0+0000000\0")

    @property
    def cmd_file(self):
        return self.dir / "red4ext/plugins/tandem/tandem.cmd"

    def ini(self, key, default=""):
        text = (self.dir / "red4ext/plugins/tandem/tandem.ini").read_text()
        found = re.findall(rf"^{key} *= *(.*)$", text, re.M)
        return found[-1].strip() if found else default

    def start(self):
        self.stop()
        mark = self.dir.parent
        env = {"TANDEM_INSTANCE_ID": str(mark), "FAKEGAME_IDLE": "1", "PATH": os.environ["PATH"]}
        self.child = subprocess.Popen(
            [GAME_EXE], executable=str(self.world.root / "bin/fgc"), env=env,
            stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        self.pid = self.child.pid
        self.runs += 1
        stamp = time.strftime("%Y-%m-%d-%H-%M-%S", time.localtime(self.world.now()))
        self.log = self.dir / f"red4ext/logs/tandem-{stamp}.log"
        while self.log.exists():
            stamp += "0"
            self.log = self.dir / f"red4ext/logs/tandem-{stamp}.log"
        self.role, self.players, self.at = self.ini("role", "off"), {}, FIELD_SPOT
        self.start_sim = self.world.now()
        compiled = self.dir / "r6/logs/redscript_rCURRENT.log"
        compiled.write_text("[INFO] compiled\n")
        os.utime(compiled, (self.world.now() + 1,) * 2)
        for line in BOOT:
            self.say(line)
        self.say(f"[script] in game, body 2")
        if self.role != "off":
            self.say(f"session: chosen {self.role} on UDP {self.ini('port')} (tandem.ini)")
            self.begin(self.role)
        self.say("[script] playing" + (" (solo)" if self.role == "off" else ""))
        self.world.trigger(self, "start")

    def begin(self, role):
        self.role = role
        self.say(f"session: starting as {role} on UDP {self.ini('port')}")
        if role == "host":
            self.say(f"hosting on UDP {self.ini('port')}")
            self.say("in the session as player 1 (host 1)")

    def stop(self):
        if self.child:
            self.child.kill()
            self.child.wait()
        self.pid = self.child = None

    def alive(self):
        return self.child is not None and self.child.poll() is None

    def say(self, text):
        if not self.log or not self.alive():
            return
        world = self.world
        for line in world.mutate_line(self, text):
            now = world.now()
            stamp = time.strftime("%Y-%m-%d %H:%M:%S", time.localtime(now)) + f".{int(now % 1 * 1000):03d}"
            with open(self.log, "a") as f:
                f.write(f"[{stamp}] [info    ] [   320] [tandem] {line}\n")
            world.said.append((self.name, line))

    def rotate(self):
        """As the game's logger does at 10 MB: tandem-STAMP.log goes on
        empty, what it held is tandem-STAMP.1.log."""
        for n in range(8, 0, -1):
            old = self.log.with_suffix(f".{n}.log")
            if old.exists():
                old.rename(self.log.with_suffix(f".{n + 1}.log"))
        self.log.rename(self.log.with_suffix(".1.log"))
        self.log.touch()

    def answer(self, what):
        world = self.world
        told = world.story_answer(self.name, what)
        if told is not None:
            return told
        if what == "position":
            return "{:.2f} {:.2f} {:.2f}".format(*self.at)
        if what == "revive note":
            left = 120 - (world.now() - self.down_at) if self.down_at else 0
            return f"Up beside tandem-peer in {int(left + 0.99)} s if nobody revives you" if left > 0 else "none"
        if what == "money":
            return str(self.money)
        if what == "world sim":
            return f"{world.now() - self.start_sim + self.world.story.get('sim', 100):.2f}"
        if what == "players":
            return ", ".join(f"{n} {name}" for n, name in sorted(self.players.items())) or "none"
        if what.startswith("walk "):
            to = what.split()[1:4]
            return "{:.2f} {:.2f} {:.2f}|".format(*self.at) + " ".join(to)
        return world.default_answer(self.name, what, ANSWERS.get(what))

    def write_record(self, after=5.0):
        """The V's record a guest in the host's world keeps on disk."""
        stopped = after > 1 and self.world.mutation and self.world.mutation.unwritten(self.world, self)
        if not stopped and any("home: in the host" in line for _, line in self.world.said):
            path = self.dir / "red4ext/plugins/tandem/vrecord-1.txt"
            self.world.later(after, lambda: path.write_text(f"now money {self.money}\n") and None)

    def command(self, text):
        """What the game does with a command every scenario's harness uses;
        the rest is the story's."""
        say, later = self.say, self.world.later
        say(f"command: {text}")
        words = text.split()
        self.world.trigger(self, text)
        if text == "test reset":
            say("[script] test reset: start")
            self.at = FIELD_SPOT

            def ready():
                say("[script] teleport: settled at {:.2f} {:.2f} {:.2f} after 1.0 s".format(*self.at))
                say("[script] test reset: ready (on foot, at the test field)")

            later(1.5 + self.world.engine("teleport: settled at "), ready)
        elif words[:2] == ["comms", "aim"]:
            # (Our V turns to the first partner there; none, and it says so.)
            others = sorted(self.players) if hasattr(self, "players") else []
            say(f"[script] comms aim: player {others[0]}'s chest 0.4 degrees off, 2.0 m; the game looks at that body" if others else "[script] comms aim: no partner here")
        elif text == "test choice":
            say("[script] test choice: 0 hub(s) up, no call")
        elif words[:3] == ["test", "query", "vitem"] and words[3:4] == ["cash"]:
            self.money += int(words[4])
            say(f"[script] test query: {' '.join(words[2:])} = {self.money}")
            self.write_record()
        elif words[:2] == ["test", "query"]:
            what = " ".join(words[2:])
            answer = f"[script] test query: {what} = {self.answer(what)}"
            lag = self.world.mutation.lag if self.world.mutation else 0.0
            later(lag, lambda: say(answer)) if lag else say(answer)
            if what == "settle":
                later(1.0 + self.world.engine("teleport: settled at "), lambda: say("[script] teleport: settled at {:.2f} {:.2f} {:.2f} after 1.0 s".format(*self.at)))
        elif words[:3] == ["story", "world", "fact"] and len(words) == 4:
            # (The host's world while a guest is in one: --host-world NAME=V,…)
            value = self.world.host_facts().get(words[3]) or self.answer("fact " + words[3])
            say(f"[script] world: fact {words[3]} = {value}")
        elif words[0] == "teleport" and len(words) >= 4:
            self.at = tuple(float(w) for w in words[1:4])
            yaw = words[4] if len(words) > 4 else "0"
            say("[script] teleport: ({:.2f}, {:.2f}, {:.2f}) yaw {}".format(*self.at, yaw))
            at = self.at
            later(2.0 + self.world.engine("teleport: settled at "), lambda: say("[script] teleport: settled at {:.2f} {:.2f} {:.2f} after 1.0 s".format(*at)))
        elif text == "degraded":
            held = [f"degraded: state {i} [degraded]: declared by the scenario" for i in self.world.declared]
            say(f"degraded: registry: 0 core, {len(held)} degraded, 0 chosen, 0 fallbacks (0 times)")
            for line in held:
                say(line)
            say("degraded: registry end")
        elif words[:2] == ["coop", "leave"]:
            if self.role != "off":
                say("session ended")
                say("[script] save: leave cleaning -> solo")
                say("[script] story: off")
                self.world.left(self)
            self.role = "off"
        elif text == "revive down":
            self.down_at = self.world.now()
            for peer in self.world.peers:
                if "--revive" in peer.args:
                    later(float(peer.args[peer.args.index("--revive") + 1]), lambda: setattr(self, "down_at", 0.0))
        elif text == "save":
            say(f"save: guest: our V is saved (its record written whole, money {self.money})")
            self.write_record(0.1)
        elif words[:2] == ["coop", "host"]:
            self.begin("host")
        elif words[:2] == ["coop", "join"] and not re.search(r"[.:]", words[-1]):
            say(f"[script] coop: no game has the join code {words[-1]}: asking again")
        elif words[:2] == ["coop", "join"]:
            self.begin("join")
            later(self.world.join_delay, lambda: self.world.joins(self))


class World:
    def __init__(self, root, story, mutation=None, learning=None):
        self.root, self.story, self.mutation, self.learning = Path(root), story, mutation, learning
        self.clock_path, self.socket_path = self.root / "clock", f"fakegame-{os.getpid()}-{self.root.name}"[:100].ljust(107, "\0")
        self.clock_path.write_bytes(bytes(8))
        self.clock = mmap.mmap(os.open(self.clock_path, os.O_RDWR), 8)
        self.events, self.order, self.offset = [], 0, 0.0
        self.games, self.peers, self.said, self.declared = {}, [], [], []
        self.counts, self.trace, self.asked = {}, [], []
        self.last = ("", "start#1")
        self.quiet, self.reads, self.join_delay = 0.0, [], 1.0
        self.sleeps = 0

    # ---- time ----
    def now(self):
        return time.time() + self.offset

    def later(self, seconds, what):
        self.order += 1
        heapq.heappush(self.events, (self.now() + seconds, self.order, what))

    def pass_time(self, seconds):
        """Virtual time goes on by this wait; a wait repeated with nothing
        said for long grows (a check's 900 s limit is some fifty looks)."""
        said = len(self.said)
        step = seconds
        if seconds < 5 and self.quiet > 3:
            step = max(seconds, min(self.quiet / 8, 15))
            if self.events:
                step = min(step, max(seconds, self.events[0][0] - self.now()))
        until = self.now() + step
        self.poll()
        while self.events and self.events[0][0] <= until:
            at, _, what = heapq.heappop(self.events)
            self.jump(at)
            what()
            self.poll()
        self.jump(until)
        self.poll()
        self.quiet = 0.0 if len(self.said) > said else self.quiet + step

    def jump(self, at):
        ahead = at - self.now()
        if ahead > 0:
            self.offset += ahead
            self.clock[:8] = struct.pack("<q", int(self.offset * 1e9))

    # ---- the games ----
    def game(self, name):
        name = name.removeprefix(FAKE)
        if name not in self.games:
            self.games[name] = Game(self, name, self.root / f"remote/tandem-instances/{instance_of(name)}/Cyberpunk 2077")
        return self.games[name]

    def of_path(self, path):
        for game in self.games.values():
            if str(path).startswith(str(game.dir)):
                return game
        return None

    def poll(self):
        for peer in list(self.peers):
            if not os.path.exists(f"/proc/{peer.pid}") or zombie(peer.pid):
                self.peers.remove(peer)
                self.peer_gone(peer)
        for game in self.games.values():
            if not game.alive() or self.deaf(game):
                continue
            try:
                text = game.cmd_file.read_text().rstrip("\n")
                game.cmd_file.unlink()
            except OSError:
                continue
            self.quiet = 0.0
            game.command(text)

    def trigger(self, game, text):
        """Something happened that a story's lines may follow: a command, a
        mark, a mock player, a start. Counted by its text."""
        who = game.name if game else ""
        key = f"{who}:{text}"
        self.counts[key] = self.counts.get(key, 0) + 1
        moment = f"{key}#{self.counts[key]}"
        self.last = (who, moment)
        self.trace.append(moment)
        # What it brings each time it comes, then what only this time brings.
        says = self.story.get("says", {})
        for entry in says.get(key, []) + says.get(moment, []):
            self.tell(entry)

    def tell(self, entry):
        who, line = entry[0], entry[1]
        delay = self.mutate_delay(entry)
        if delay is None:
            return
        self.later(delay, lambda: self.utter(who, line))

    def utter(self, who, line):
        if who in ("peer", "peer2"):
            self.peer_say(who, line)
        elif who in self.games:
            self.games[who].say(line)

    # ---- the mock players ----
    def peer_say(self, which, line):
        path = self.root / "tree" / (self.peer_logs().get(which) or "none")
        if path.parent.exists():
            with open(path, "a") as f:
                f.write(line + "\n")
            self.said.append((which, line))

    def peer_logs(self):
        return {("peer2" if p.log.name == "peer2.log" else "peer"): p.log for p in self.peers} | self.old_logs

    old_logs = {}

    def peer_joins(self, pid, log, args):
        game = next(iter(self.games.values()), None)
        port = next((m.group(1) for a in args for m in [re.search(r":([0-9]+)$", a)] if m), None)
        for candidate in self.games.values():
            if port and candidate.ini("port") == port:
                game = candidate
        peer = Peer(pid, log, args, 2 + len(self.peers))
        self.peers.append(peer)
        self.old_logs = dict(self.old_logs)
        self.old_logs["peer2" if peer.log.name == "peer2.log" else "peer"] = peer.log
        name = args[args.index("--name") + 1] if "--name" in args else "tandem-peer"
        self.trigger(None, "peer " + (args[0] if args else ""))
        if not game or not game.alive():
            return
        if args and args[0] == "join":
            def joined():
                if peer in self.peers:
                    game.players[peer.number] = name
                    game.say(f"joined (player {peer.number}: {name})")

            self.later(self.join_delay, joined)
        else:
            def hosted():
                if peer in self.peers:
                    game.say("in the session as player 2 (host 1)")
                    game.players[1] = name

            self.later(self.join_delay, hosted)

    def host_facts(self):
        given = [p.args[p.args.index("--host-world") + 1] for p in self.peers if "--host-world" in p.args[:-1]]
        return dict(pair.split("=", 1) for text in given for pair in text.split(",") if "=" in pair)

    def peer_gone(self, peer):
        for game in self.games.values():
            if game.players.pop(peer.number, None) or (peer.args[:1] == ["host"] and game.players.pop(1, None)):
                game.say(f"player {peer.number} left")
                if peer.args[:1] == ["host"]:
                    game.say("session ended")
                    game.say("[script] save: leave cleaning -> solo")
                    game.say("[script] story: off")

    def joins(self, guest):
        host = next((g for g in self.games.values() if g is not guest and g.role == "host" and g.alive()), None)
        if not host or not guest.alive():
            return
        host.players[2], guest.players[1] = "Rook", "Nova"
        guest.say("in the session as player 2 (host 1)")
        host.say("joined (player 2: Rook)")
        self.later(1.0, lambda: guest.say("[script] travel: arrived next to player 1"))

    def left(self, game):
        for other in self.games.values():
            if other is not game and other.players.pop(2 if game.players.get(1) else 1, None):
                other.say(f"player {2 if game.players.get(1) else 1} left")
        game.players = {}

    # ---- the story, and how a mutation bends it ----
    def deaf(self, game):
        return bool(self.mutation) and self.mutation.deaf(self, game)

    def mutate_line(self, game, text):
        return self.mutation.lines(self, game, text) if self.mutation else [text]

    def engine(self, line):
        """What the engine's own time adds to a line of the game's."""
        return self.mutation.engine(line) if self.mutation else 0.0

    def mutate_delay(self, entry):
        return self.mutation.delay(self, entry) if self.mutation else entry[2]

    def story_answer(self, who, what):
        key = f"{who}:{what}"
        n = self.counts.get("?" + key, 0)
        self.counts["?" + key] = n + 1
        told = self.story.get("answers", {}).get(key)
        value = told[min(n, len(told) - 1)] if told else None
        self.asked.append([key, n, value])
        return value

    def default_answer(self, who, what, usual):
        if not self.learning:
            return usual or "0"
        value = self.learning.answer(what, usual)
        if value != (usual or "0"):
            # The story alone must answer it too.
            self.story["answers"].setdefault(f"{who}:{what}", []).append(value)
        return value

    # ---- requests ----
    def handle(self, verb, fields):
        """The answer: a status, then what the program prints."""
        if verb == "sleep":
            self.sleeps += 1
            self.pass_time(int(fields[0]) / 1e9)
            return None
        parents, words = fields[:3], [w.replace("\x1e", "\n") for w in fields[3:]]
        self.poll()
        source = None
        if words and words[0].startswith("source="):
            source = words.pop(0)[7:]
        if verb == "ssh":
            return (1, "") if self.mutation and self.mutation.unreachable(self) else (0, "")
        if verb == "read":
            self.reads.append([parents, words[0], words[1], int(words[2] or 0), False])
            del self.reads[:-40]
        elif verb in ("grep", "sed", "awk") and self.learning:
            self.learning.grep(self, parents, words, verb, source)
        elif verb == "mark":
            name = self.names()[1 if words[0] == "partner" else 0]
            if name in self.games:
                self.trigger(self.games[name], "(mark)")
        elif verb == "degraded":
            self.declared.append(words[0])
        elif verb == "peer":
            self.peer_joins(int(words[0]), words[1], words[2:])
        elif verb == "instance":
            return self.instance(words)
        elif verb == "pilot":
            if self.mutation and self.mutation.stuck(self):
                return 1, f"{words[-1]}: FAIL at line 6: not within 30 s: speed is 0 (want > 8)\n"
            self.trigger(None, "pilot " + words[-1])
            # (Each step as the pilot says it: a routine run beside the scenario
            # is followed by them.)
            routine = Path(words[0]) / words[-1]
            steps = [line.strip() for line in routine.read_text().splitlines()] if routine.is_file() else []
            said = "".join(f"pilot: [   0.1] line {n} ok: {line} (0.1 s)\n" for n, line in enumerate(steps, 1) if line and not line.startswith("#"))
            return 0, said + "PASS " + words[-1] + "\n"
        elif verb == "pgrep":
            return self.pgrep(words)
        elif verb == "play-info":
            return 0, "beside: teleport -915 1879.5 36.2\n"
        return 0, ""

    def pgrep(self, words):
        """The run's own processes, as pgrep -f and -x find them."""
        looked = re.compile(words[-1])
        there = [(g.pid, "Cyberpunk2077.ex", GAME_EXE) for g in self.games.values() if g.alive()]
        there += [(p.pid, "tandem-peer", "tandem-peer " + " ".join(p.args)) for p in self.peers]
        found = [
            str(pid) for pid, name, line in there
            if (looked.fullmatch(name) if "-x" in words else looked.search(line if "-f" in words else name))
        ]
        return (0 if found else 1), "".join(pid + "\n" for pid in found)

    def names(self):
        return self.story.get("games", ["a", "b"])

    def instance(self, words):
        verb, name = words[0], words[1] if len(words) > 1 else "a"
        game = self.game(name)
        if verb == "start":
            game.start()
        elif verb == "stop":
            game.stop()
        elif verb == "shot":
            path = self.root / f"remote/{name}-shot.png"
            shutil.copy(self.root / "bin/shot.png", path)
            return 0, f"{path}\n"
        elif verb == "xdo":
            self.trigger(game, "key " + " ".join(words[2:]))
        elif verb == "cmd":
            game.command(" ".join(words[2:]))
        return 0, ""

    def serve(self, process, limit):
        """Until the run ends (its exit status), or limit seconds of real time (None)."""
        server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        server.bind("\0" + self.socket_path)
        server.listen(64)
        server.settimeout(0.02)
        begun, waiting = time.monotonic(), []
        while process.poll() is None:
            if time.monotonic() - begun > limit:
                os.killpg(process.pid, signal.SIGKILL)
                process.wait()
                return None
            # A look whose read has not come yet: `since | grep` starts both at once.
            for item in list(waiting):
                link, verb, fields, until = item
                if self.has_read(fields) or time.monotonic() > until:
                    waiting.remove(item)
                    self.reply(link, verb, fields)
            try:
                link, _ = server.accept()
            except TimeoutError:
                continue
            link.settimeout(5)
            try:
                data = b""
                while not data.endswith(b"\n"):
                    more = link.recv(65536)
                    if not more:
                        break
                    data += more
                verb, *fields = data.decode(errors="replace").rstrip("\n").split(FIELD)
            except OSError:
                link.close()
                continue
            if self.learning and verb in ("grep", "sed", "awk") and not self.has_read(fields):
                waiting.append((link, verb, fields, time.monotonic() + 0.1))
            else:
                self.reply(link, verb, fields)
        return process.returncode

    def reply(self, link, verb, fields):
        with link:
            try:
                answer = self.handle(verb, fields)
                link.sendall(b"0" if answer is None else f"{answer[0]}\n{answer[1]}".encode())
            except OSError:
                pass

    def has_read(self, fields):
        """The log this look is at is known: named, or read by its sibling."""
        named = len(fields) > 3 and fields[3].startswith("source=")
        return named or any(not r[4] and set(r[0][1:2]) & set(fields[:2]) for r in self.reads)

    def close(self):
        for game in self.games.values():
            game.stop()
        for peer in self.peers:
            try:
                os.kill(peer.pid, signal.SIGKILL)
            except OSError:
                pass


def zombie(pid):
    try:
        return Path(f"/proc/{pid}/stat").read_text().rsplit(")", 1)[1].split()[0] == "Z"
    except OSError:
        return True
