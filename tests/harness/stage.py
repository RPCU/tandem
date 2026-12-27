#!/usr/bin/env python3
"""One scenario, start to end, against the fake game (fakegame.py).

  stage.py NAME [--story FILE] [--keep]   its output, then where it was kept

The real tools/scenario.sh and tools/game.sh run, copied to a staged tree:
what they reach the game machine with (ssh, scp, rsync, tools/instance.sh)
and what they start (tandem-peer, tandem-pilot, the relay) are the programs
of bin/. Nothing outside the run's own folder is read or written.
"""

import argparse
import atexit
import base64
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

import fakegame

# In a process namespace of its own, where nothing else of this machine can be
# seen or stopped: the harness's own test, played as instance "a", ended the
# real a's mock player (2026-12-24 06:43).
# (A shell first in it: it collects the children nobody waits for.)
if os.environ.get("TANDEM_BOXED") != "1":
    ALONE = ["unshare", "--user", "--map-current-user", "--pid", "--fork", "--kill-child", "--mount-proc"]
    if subprocess.run([*ALONE, "true"], stderr=subprocess.DEVNULL).returncode == 0:
        os.execvp(ALONE[0], [*ALONE, "bash", "-c", '"$@"; exit $?', "box", "env", "TANDEM_BOXED=1", *sys.orig_argv])
    if os.environ.get("GITHUB_ACTIONS") != "true":
        sys.exit("stage.py: no process namespace here (unshare --user --pid): not run, it could stop another game's processes")

# (The game's log and the programs it runs beside read one clock.)
os.environ["TZ"] = "UTC"
time.tzset()

HERE = Path(__file__).resolve().parent
# (FAKEGAME_TREE: another worktree's tools and scenarios, tried on this fake game.)
ROOT = Path(os.environ.get("FAKEGAME_TREE", HERE.parent.parent))
# (A folder of this run's own: named by the process, each run in its namespace
# was fakegame-2, and played on the tools an earlier one had staged there.)
if "FAKEGAME_STAGE" not in os.environ:
    os.environ["FAKEGAME_STAGE"] = tempfile.mkdtemp(prefix="fakegame-")
    atexit.register(shutil.rmtree, os.environ["FAKEGAME_STAGE"], ignore_errors=True)
SHARED = Path(os.environ["FAKEGAME_STAGE"])
PIXEL = base64.b64decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==")
RUNS = 'case ${1:-list} in\nlist)'


def scenarios():
    return sorted(p.stem for p in (ROOT / "tools/scenarios").glob("*.sh"))


def two_games(name):
    text = (SHARED / f"tree/tools/scenarios/{name}.sh").read_text()
    return "\n# needs two games" in text


def prepare():
    """What every run shares: the staged tools, the programs."""
    os.environ["FAKEGAME_STAGE"] = str(SHARED)
    done = SHARED / "ready"
    if done.exists():
        return
    lacks = [name for name in ("zsh", "gawk", "bash", os.environ.get("CC", "cc")) if not shutil.which(name)]
    if lacks:
        sys.exit(f"stage.py: this machine has no {', no '.join(lacks)}: nothing can be rehearsed here")
    shutil.rmtree(SHARED, ignore_errors=True)
    programs = SHARED / "bin"
    programs.mkdir(parents=True)
    for source in (HERE / "bin").iterdir():
        shutil.copy(source, programs / source.name)
    compiler = os.environ.get("CC", "cc")
    subprocess.run([compiler, "-O2", "-Wall", "-o", programs / "fgc", HERE / "fgc.c"], check=True)
    subprocess.run([compiler, "-O2", "-Wall", "-shared", "-fPIC", "-o", SHARED / "vclock.so", HERE / "vclock.c"], check=True)
    for name in ("grep", "sed", "awk"):
        (programs / name).symlink_to("fgc")
    (programs / "shot.png").write_bytes(PIXEL)
    real = SHARED / "real"
    real.mkdir()
    for name in ("grep", "sed", "awk"):
        (real / name).symlink_to(shutil.which(name))
    tree = SHARED / "tree"
    shutil.copytree(ROOT / "tools", tree / "tools", ignore=shutil.ignore_patterns("re", "pilot", "archive", "__pycache__"))
    (tree / "tools/pilot").symlink_to(ROOT / "tools/pilot")
    for name in ("core", "scripts", "tweaks", "dist", "plugin", "peer", "docs", "tests"):
        (tree / name).symlink_to(ROOT / name)
    (tree / "relay").mkdir()
    shutil.copy(HERE / "bin/instance.sh", tree / "tools/instance.sh")
    scenario = tree / "tools/scenario.sh"
    text = scenario.read_text()
    if text.count(RUNS) != 1:
        sys.exit("stage.py: tools/scenario.sh no longer runs its scenarios after 'case ${1:-list} in': say where hook.sh goes")
    scenario.write_text(text.replace(RUNS, f". '{SHARED}/hook.sh'\n{RUNS}"))
    game = tree / "tools/game.sh"
    game.write_text(game.read_text().replace("\n", "\nexport FAKEGAME_NOWISH=1\n", 1))
    shutil.copy(HERE / "hook.sh", SHARED / "hook.sh")
    done.touch()


# A mistake of the script itself, in bash's words.
MISTAKE = re.compile(r"\.sh: line \d+: .*(?:command not found|unbound variable|syntax error|bad substitution|unexpected (?:EOF|end))")


class Run:
    def __init__(self, name, status, output, seconds, world):
        self.name, self.status, self.output, self.seconds, self.world = name, status, output, seconds, world

    def why(self):
        """The failure in a line."""
        if self.status is None:
            return f"still running after {self.seconds:.0f} s of real time: " + self.output.rstrip().rsplit("\n", 1)[-1]
        mistakes = [line for line in self.output.splitlines() if MISTAKE.search(line)]
        if mistakes:
            return mistakes[0].strip()
        lines = [line for line in self.output.splitlines() if "FAIL:" in line]
        odd = [line for line in self.output.splitlines() if ".sh: line" in line]
        return (lines or odd or [self.output.rstrip().rsplit("\n", 2)[0][-200:]])[0].strip()


def run(name, story, mutation=None, learning=None, limit=120, keep=None, join_delay=1.0):
    prepare()
    root = Path(tempfile.mkdtemp(prefix=f"{name}-", dir=SHARED))
    try:
        tree = root / "tree"
        tree.mkdir()
        for entry in (SHARED / "tree").iterdir():
            (tree / entry.name).symlink_to(entry if entry.name != "relay" else entry)
        (root / "bin").symlink_to(SHARED / "bin")
        (root / "remote/red4ext").mkdir(parents=True)
        for folder in ("build/linux/peer", "build/linux/pilot", "build/windows/plugin", ".cache", "recordings"):
            (tree / folder).mkdir(parents=True)
        shutil.copy(SHARED / "bin/tandem-peer", tree / "build/linux/peer/tandem-peer")
        # (Of the DLL's build, or the harness refuses it: mock_fits.)
        with (tree / "build/linux/peer/tandem-peer").open("ab") as mock:
            mock.write(b"\n# 0.0.0+0000000\n")
        (tree / "build/windows/plugin/tandem.dll").write_bytes(b"MZ\x000.0.0+0000000\0")
        home = root / "home"
        recorded = home / ".cache/tandem/recordings"
        recorded.mkdir(parents=True)
        (home / ".cache/tandem/looks").mkdir()
        for body in ("male", "female"):
            (home / f".cache/tandem/looks/{body}.keys").write_text("1\n")
        text = (SHARED / f"tree/tools/scenarios/{name}.sh").read_text()
        for word in set(fake_words(text)):
            (recorded / Path(word).name).write_text("")
        world = fakegame.World(root, story, mutation, learning)
        world.join_delay = join_delay
        env = {
            "PATH": f"{SHARED}/bin:{os.environ['PATH']}", "HOME": str(home), "LANG": "C.UTF-8", "TZ": "UTC",
            "FAKEGAME_ROOT": str(root), "FAKEGAME_CLOCK": str(root / "clock"), "FAKEGAME_SOCKET": world.socket_path.rstrip("\0"),
            "FAKEGAME_REAL": str(SHARED / "real"), "LD_PRELOAD": str(SHARED / "vclock.so"),
            "GAME_HOST": "fake", "TANDEM_INSTANCE": fakegame.instance_of("a"), "TANDEM_SSH_MUX": "0", "USER": "tester",
        }
        if learning:
            env["FAKEGAME_LEARN"] = "1"
        world.game("a")
        if two_games(name):
            env["TANDEM_PARTNER"] = fakegame.instance_of("b")
            world.game("b")
        for key in ("TANDEM_INSTANCE", "TANDEM_PARTNER"):
            if not env.get(key, fakegame.FAKE).startswith(fakegame.FAKE):
                sys.exit(f"stage.py: {key}={env[key]} could be a real instance")
        begun = time.monotonic()
        output = root / "output"
        with open(output, "wb") as f:
            process = subprocess.Popen(
                ["bash", "tools/scenario.sh", name], cwd=tree, env=env, stdin=subprocess.DEVNULL, stdout=f,
                stderr=subprocess.STDOUT, start_new_session=True)
            try:
                status = world.serve(process, limit)
            finally:
                try:
                    os.killpg(process.pid, 9)
                except OSError:
                    pass
                world.close()
        result = Run(name, status, output.read_text(errors="replace"), time.monotonic() - begun, world)
        if keep:
            shutil.copytree(root, keep, symlinks=True, ignore=shutil.ignore_patterns("fifo.*", "socket"))
        return result
    finally:
        shutil.rmtree(root, ignore_errors=True)


def fake_words(text):
    import re
    return re.findall(r"recordings/[\w./-]+|[\w-]+\.(?:tnpc|tplay|tsession|trec)", text)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("name")
    ap.add_argument("--story", type=Path)
    ap.add_argument("--keep", type=Path)
    args = ap.parse_args()
    path = args.story or HERE / f"stories/{args.name}.json"
    story = json.loads(path.read_text()) if path.exists() else {}
    done = run(args.name, story, keep=args.keep)
    print(done.output, end="")
    print(f"-- status {done.status}, {done.seconds:.1f} s here, {done.world.offset:.0f} s in the game, {done.world.sleeps} waits")
    shutil.rmtree(SHARED, ignore_errors=True)
    return 0 if done.status == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
