#!/usr/bin/env python3
"""Keeps the test games busy: takes scenarios from a file and runs them on
two instances, the next one made ready while the present one still plays.
(The evening of 2026-12-23: no run going for 248 of 505 min. A pair run lost
for want of TANDEM_PARTNER, one for a mock player of another build.)

  tools/run-queue.py FILE [--games a,c] [--out DIR] [--stay] [--dry-run]

FILE, read again before each run (lines may be added while it runs; the same
line twice is two runs; what has run is in FILE.ran, so a queue started again
goes on where it was; a refused one is looked at again then):
  WHERE WORKTREE SCENARIO [KEY=VALUE...]
    WHERE     a, c      that game
              any       whichever is free
              pair      both: the first game hosts, the second is its partner
    WORKTREE  a folder, or the name of one beside this worktree
    KEY=VALUE environment of tools/scenario.sh for this run
  ---         what follows waits until everything above is done
  # a note
Between two --- lines a free game takes a run of the worktree it already
plays first (no new start), then the file's order. A game kept back for a
pair that waits for the other game takes meanwhile only runs of the pair's
worktree.

Before a run takes a game: its worktree, scenario, DLL and mock player are
there, the two binaries have one core, and the checks of its deploy have
passed (tools/checks-once.sh, where the worktree has it). One that is not
ready is REFUSED in words and takes no game.

A game that crashed, froze or no longer plays, or whose run ended without
saying why, is HELD: nothing runs on it, so
nothing restarts it, until FILE.release-GAME exists (then removed). Every
verdict: one line here and in DIR/results.tsv, the run's words in DIR.
--stay: wait for new lines at the end. FILE.stop ends it after the runs that
play. It never touches a game itself: tools/scenario.sh does (AGENTS.md: only
the agent that has the game machine runs this).
"""

import argparse
import collections
import os
import re
import subprocess
import sys
import threading
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BUILD = re.compile(rb"(?<![\w.])\d+\.\d+\.\d+\+([0-9a-f]{7,12})(?![\w.])")
# The words of a run after which its game is evidence. On a line that says
# so (a scenario's own first line may tell of a crash it tests).
LOST = re.compile(r"^\s*(FAIL|harness|crash|verdict)\b.*(crash|no longer plays|game thread (is )?silent|frozen|does not tick|command not taken|hang)", re.M | re.I)
# What the queue itself decides: a line that sets one could play on another
# game than the one it took, the player's own at worst.
OURS = ("TANDEM_INSTANCE", "TANDEM_PARTNER", "TANDEM_PARALLEL", "TANDEM_PREBUILT", "TANDEM_STEAM_GAME")
MODS = "/data/Steam/steamapps/common/Cyberpunk 2077"  # Taskfile.yml's MODS_GAME_DIR

Run = collections.namedtuple("Run", "key block where tree name env")


def say(text):
    print(f"{time.strftime('%H:%M:%S')} {text}", flush=True)


def tree_of(word):
    path = Path(word).expanduser()
    return path if path.is_absolute() else ROOT.parent / word


def read(path):
    """The file's runs, and what is wrong with the lines that are none."""
    runs, wrong, block, seen = [], [], 0, collections.Counter()
    for number, line in enumerate(path.read_text().splitlines(), 1):
        line = line.split("#")[0].strip()
        if not line:
            continue
        if set(line) == {"-"}:
            block += 1
            continue
        words = line.split()
        env = dict(w.split("=", 1) for w in words[3:] if "=" in w)
        if len(words) < 3 or len(env) != len(words) - 3 or not re.fullmatch(r"any|pair|\w", words[0]):
            wrong.append(f"line {number}: not WHERE WORKTREE SCENARIO [KEY=VALUE...]: {line}")
            continue
        if set(env) & set(OURS):
            wrong.append(f"line {number}: {', '.join(sorted(set(env) & set(OURS)))} is the queue's to set: {line}")
            continue
        seen[line] += 1
        runs.append(Run((line, seen[line]), block, words[0], tree_of(words[1]), words[2], env))
    return runs, wrong


def build_name(path):
    names = {m.group(1).decode() for m in BUILD.finditer(path.read_bytes())}
    return names.pop() if len(names) == 1 else ""


def not_ready(run):
    """Why a run would lose its game's time ('' when it is ready)."""
    scenario = run.tree / "tools/scenarios" / f"{run.name}.sh"
    if not (run.tree / "tools/scenario.sh").exists():
        return f"no worktree {run.tree}"
    if not scenario.exists():
        return f"no scenario {run.name} in {run.tree.name}"
    text = scenario.read_text()
    two = re.search(r"^# needs two games", text, re.M)
    if two and run.where != "pair":
        return "it needs two games: say pair"
    if run.where == "pair" and not two:
        return "it plays one game: say any"
    dll, mock = run.tree / "build/windows/plugin/tandem.dll", run.tree / "build/linux/peer/tandem-peer"
    if not dll.exists():
        return "no DLL in its worktree (tools/ci-build.py)"
    if re.search(r"^\s*(peer|peer2|play|host_world)\s", text, re.M):
        if not os.access(mock, os.X_OK):
            return "no mock player in its worktree (tools/ci-build.py)"
        plugin, player = build_name(dll), build_name(mock)
        if not player:
            return "its mock player names no build"
        alike = subprocess.run(["git", "diff", "--quiet", plugin, player, "--", "core", "vendor"], cwd=run.tree, capture_output=True)
        if plugin != player and alike.returncode and not re.search(r"^# mock of another build", text, re.M):
            return f"its mock player ({player}) has another core than its DLL ({plugin})"
    once = run.tree / "tools/checks-once.sh"
    if once.exists():
        # Word for word what its deploy asks (Taskfile.yml, deploy:files):
        # passed here, the deploy does not check again.
        host = run.env.get("GAME_HOST", os.environ.get("GAME_HOST", "anya"))
        mods = os.environ.get("TANDEM_MODS_GAME_DIR", MODS)
        where = {"GAME_HOST": host, "GAME_DIR": mods}
        checks = subprocess.run([once, "task", "natives:check", "scripts:check", *(f"{k}={v}" for k, v in where.items())], cwd=run.tree, env={**os.environ, **where}, capture_output=True, text=True)
        if checks.returncode:
            words = (checks.stdout + checks.stderr).strip().splitlines()
            return "its scripts do not pass: " + " / ".join(words[-3:])[:300]
    return ""


class Queue:
    def __init__(self, path, games, out, dry):
        self.path, self.games, self.out, self.dry = path, games, out, dry
        self.lock = threading.Condition()
        ran = collections.Counter(self.aside(".ran").read_text().splitlines()) if self.aside(".ran").exists() else {}
        self.done = {(line, n + 1) for line, times in ran.items() for n in range(times)}
        self.taken, self.told = set(self.done), set()
        self.ready = {}  # a run's key: '' or why not; missing: not looked at
        self.busy = {}  # game: the run on it
        self.last = {}  # game: the worktree it plays
        self.held = {}  # game: why
        self.empty_since = dict.fromkeys(games, time.time())
        self.results = []

    def aside(self, what):
        return self.path.with_name(self.path.name + what)

    def open_runs(self):
        """The runs of the first block that is not done, in the file's order."""
        runs, wrong = read(self.path)
        for line in wrong:
            if line not in self.told:
                self.told.add(line)
                say(f"REFUSED {line}")
        left = [r for r in runs if r.key not in self.done]
        block = left[0].block if left else 0
        return [r for r in left if r.key not in self.taken and r.block == block], [r for r in left if r.key not in self.taken]

    def pick(self, runs):
        """The next (run, its games), or None: nothing fits the free games."""
        free = [g for g in self.games if g not in self.busy and g not in self.held]
        if not free:
            return None
        runs = [r for r in runs if self.ready.get(r.key) == ""]
        alive = [g for g in self.games if g not in self.held]
        pairs = [r for r in runs if r.where == "pair"] if len(alive) == len(self.games) else []
        if len(free) == len(self.games) and pairs:
            first = next((r for r in pairs if self.last.get(self.games[0]) == r.tree), pairs[0])
            # A pair goes first unless the file puts a single run above it.
            if runs[0].where == "pair" or first is runs[0]:
                return first, list(self.games)
        # A pair next in line, and one game still plays: keep to its worktree.
        kept = pairs[0].tree if pairs and runs[0].where == "pair" and len(free) < len(self.games) else None
        for game in free:
            mine = [r for r in runs if r.where in ("any", game) and kept in (None, r.tree)]
            mine.sort(key=lambda r: self.last.get(game) != r.tree)  # (stable)
            if mine:
                return mine[0], [game]
        return None

    def prepare(self):
        """One run not looked at yet, made ready beside the games."""
        with self.lock:
            here, all_left = self.open_runs()
            run = next((r for r in here + all_left if r.key not in self.ready), None)
        if run is None:
            return False
        try:
            why = not_ready(run)
        except Exception as error:  # any: this thread's end would leave the queue waiting for ever
            why = f"{type(error).__name__}: {error}"
        with self.lock:
            self.ready[run.key] = why
            if why:
                self.taken.add(run.key)
                self.done.add(run.key)
                self.report(run, "-", "REFUSED", 0, why)
            self.lock.notify_all()
        return True

    def report(self, run, game, verdict, seconds, words):
        line = "\t".join((time.strftime("%F %T"), run.name, game, run.tree.name, verdict, str(round(seconds)), words))
        self.results.append((verdict, seconds))
        with (self.out / "results.tsv").open("a") as out:
            out.write(line + "\n")
        say(f"{verdict} {run.name} on {game} ({run.tree.name}, {seconds:.0f} s) {words}")

    def play(self, run, games):
        kept = self.out / f"{time.strftime('%H%M%S')}-{run.name}-{''.join(games)}.txt"
        env = {**os.environ, "TANDEM_PREBUILT": "1", "TANDEM_INSTANCE": games[0], **run.env}
        for name in ("TANDEM_PARTNER", "TANDEM_PARALLEL", "TANDEM_STEAM_GAME"):
            env.pop(name, None)
        if len(games) > 1:
            env["TANDEM_PARTNER"] = games[1]
        else:
            env["TANDEM_PARALLEL"] = "1"  # as tools/sweep.sh: one start of a worktree at a time
        start = time.time()
        with kept.open("w") as out:
            status = subprocess.run(["tools/scenario.sh", run.name], cwd=run.tree, env=env, stdin=subprocess.DEVNULL, stdout=out, stderr=subprocess.STDOUT).returncode
        text = kept.read_text(errors="replace")
        failed = next((line.strip() for line in text.splitlines() if line.lstrip().startswith("FAIL:")), "")
        verdict = "PASS" if status == 0 else "STAGING" if "STAGING FAILED" in text else "FAIL"
        found = LOST.search(text) if status else None
        lost = found.group(0).strip() if found else ""
        if status and not failed and verdict != "STAGING":
            lost = lost or f"it ended ({status}) without a FAIL line: nobody knows how its game stands"
        with self.lock:
            for game in games:
                del self.busy[game]
                self.empty_since[game] = time.time()
                self.last[game] = run.tree
                if lost:
                    self.held[game] = run.name
            self.done.add(run.key)
            with self.aside(".ran").open("a") as ran:
                ran.write(run.key[0] + "\n")
            self.report(run, "+".join(games), verdict, time.time() - start, f"{failed[:200]} [{kept.name}]")
            if lost:
                say(f"HELD {'+'.join(games)}: the game is evidence ({lost[:120]}); nothing restarts it. To go on: touch {' '.join(str(self.aside('.release-' + g)) for g in games)}")
            self.lock.notify_all()

    def released(self):
        for game in list(self.held):
            sign = self.aside(f".release-{game}")
            if sign.exists():
                sign.unlink()
                say(f"released {game} (held since {self.held.pop(game)})")

    def run(self, stay):
        stop = threading.Event()

        def preparer():
            while not stop.is_set():
                if not self.prepare():
                    stop.wait(1)

        threading.Thread(target=preparer, daemon=True).start()
        while True:
            with self.lock:
                self.released()
                here, left = self.open_runs()
                ending = self.aside(".stop").exists()
                choice = None if ending else self.pick(here)
                if choice:
                    run, games = choice
                    self.taken.add(run.key)
                    empty = max(time.time() - self.empty_since[g] for g in games)
                    say(f"{'would run' if self.dry else 'run'} {run.name} on {'+'.join(games)} ({run.tree.name}; empty before: {empty:.0f} s; {len(left) - 1} left)")
                    if self.dry:
                        self.done.add(run.key)
                        self.last.update(dict.fromkeys(games, run.tree))
                    else:
                        self.busy.update(dict.fromkeys(games, run))
                        threading.Thread(target=self.play, args=(run, games)).start()
                    continue
                if not self.busy and (ending or not left and not stay):
                    break
                if left and not self.busy and self.held and all(r.key in self.ready for r in here) and "held" not in self.told:
                    self.told.add("held")
                    say(f"waiting: {len(left)} left, held: {', '.join(self.held)}")
                self.lock.wait(1)
        stop.set()
        counts = collections.Counter(v for v, _ in self.results)
        say("queue done: " + (", ".join(f"{n} {v}" for v, n in counts.items()) or "nothing ran"))
        return 0 if set(counts) <= {"PASS"} else 1


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("file", type=Path)
    parser.add_argument("--games", default="a,c")
    parser.add_argument("--out", type=Path)
    parser.add_argument("--stay", action="store_true")
    parser.add_argument("--dry-run", action="store_true")
    options = parser.parse_args()
    games = options.games.split(",")
    if len(games) > 2 or len(set(games)) != len(games) or not all(re.fullmatch(r"[a-z]", g) for g in games):
        parser.error("--games: one or two test instances (a,c), never the player's own game")
    out = options.out or options.file.with_name(options.file.name + ".out")
    out.mkdir(parents=True, exist_ok=True)
    sys.exit(Queue(options.file, games, out, options.dry_run).run(options.stay))


if __name__ == "__main__":
    main()
