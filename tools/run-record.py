#!/usr/bin/env python3
"""The run records of in-game scenarios (docs/architecture/recordings.md,
"The run record"): what each test game said, heard and drew, every frame.

A test game writes each session's wire trace and frames (recordings/runs/
TIME-ROLE.ttrace and .tframes, plugin/src/run_record.hpp). After a scenario
tools/scenario.sh copies what is new of them (tools/game.sh fetch-runs) to
~/.cache/tandem/runs/sessions/GAME/ and notes here which files, from when to
when: a session goes on through many scenarios, so its files are kept once.
The last pass and the last failure of each scenario stay (NAME/pass.txt,
NAME/fail.txt, the mock players' own traces beside them).

Usage:
  tools/run-record.py note NAME pass|fail START_MS END_MS [--peers DIR] GAME...
                            NAME's last pass or failure; GAME: the games that
                            played it (their folders in sessions/)
  tools/run-record.py list [NAME]       what there is
  tools/run-record.py case NAME[/fail] [--game GAME]
                            what moved in each game of NAME's last run, over
                            the scenario's own seconds
  tools/run-record.py case NAME[/fail] THING OUT.ride [--game GAME] [--from S]
                       [--to S] [--what TEXT]
                            THING (player:1, npc:12, car:1, street:7) of that
                            run as a test case (tests/data/rides), by
                            tandem-peer run-case: the wire replayed through
                            this build's core, that game's own frames
"""

import argparse
import datetime
import gzip
import os
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
STORE = Path(os.environ.get("TANDEM_RUNS_DIR", Path.home() / ".cache/tandem/runs"))
PEER = Path(os.environ.get("TANDEM_PEER", ROOT / "build/linux/peer/tandem-peer"))
MOST_BYTES = 3 << 30  # the sessions' files; the oldest go


def began_ms(frames):
    """When a session began, by its frame file's T line (the game machine's clock)."""
    try:
        with open(frames, encoding="utf-8") as file:
            file.readline()
            line = file.readline().split()
    except OSError:
        return None
    return int(line[1]) if len(line) == 4 and line[0] == "T" else None


def sessions_of(game, start_ms, end_ms):
    """GAME's sessions that ran in that time: begun before its end, written since its start."""
    found = []
    for frames in sorted((STORE / "sessions" / game).glob("*.tframes")):
        began = began_ms(frames)
        if began is not None and began <= end_ms and frames.stat().st_mtime * 1000 >= start_ms:
            found.append(frames.with_suffix(""))
    return found


def prune():
    files = [p for p in (STORE / "sessions").glob("*/*") if p.is_file()]
    files.sort(key=lambda p: p.stat().st_mtime, reverse=True)
    total = 0
    for path in files:
        total += path.stat().st_size
        if total > MOST_BYTES:
            path.unlink()


def note(args):
    folder = STORE / args.name / args.verdict
    shutil.rmtree(folder, ignore_errors=True)
    folder.mkdir(parents=True)
    commit = subprocess.run(["git", "rev-parse", "HEAD"], cwd=ROOT, capture_output=True, text=True)
    lines = [
        f"scenario {args.name}",
        f"verdict {args.verdict}",
        f"commit {commit.stdout.strip()}",
        f"start_ms {args.start_ms}",
        f"end_ms {args.end_ms}",
    ]
    count = 0
    for game in args.games:
        for session in sessions_of(game, args.start_ms, args.end_ms):
            lines.append(f"session {session.relative_to(STORE)}")
            count += 1
    if args.peers:
        for trace in sorted(Path(args.peers).glob("peer-*.ttrace")):
            with open(trace, "rb") as source, gzip.open(folder / f"{trace.name}.gz", "wb", 6) as to:
                shutil.copyfileobj(source, to)
            lines.append(f"peer {(folder / f'{trace.name}.gz').relative_to(STORE)}")
    (folder / "run.txt").write_text("\n".join(lines) + "\n", encoding="utf-8")
    prune()
    print(f"run record: {count} session(s) of {' '.join(args.games)} ({folder}/run.txt)")


def show(args):
    for run in sorted(STORE.glob(f"{args.name or '*'}/*/run.txt")):
        pairs = [line.split(" ", 1) for line in run.read_text(encoding="utf-8").splitlines()]
        info = dict(pairs)
        at = datetime.datetime.fromtimestamp(int(info["start_ms"]) / 1000)
        seconds = (int(info["end_ms"]) - int(info["start_ms"])) // 1000
        kept = [value for key, value in pairs if key == "session" and any(
            (STORE / (value + end)).exists() for end in (".ttrace", ".tframes"))]
        print(f"{info['scenario']:32} {info['verdict']:4} {at:%m-%d %H:%M} {seconds:4} s"
              f"  {info['commit'][:9]}  {' '.join(kept) or '(its sessions are gone)'}")


def case(args):
    name, _, verdict = args.name.partition("/")
    record = STORE / name / (verdict or "pass") / "run.txt"
    if not record.exists():
        sys.exit(f"run-record: no {verdict or 'pass'} of {name} here (list)")
    if not PEER.exists():
        sys.exit(f"run-record: no {PEER} (task build:linux, or TANDEM_PEER=PATH)")
    pairs = [line.split(" ", 1) for line in record.read_text(encoding="utf-8").splitlines()]
    info = dict(pairs)
    # sessions/GAME/TIME-ROLE
    sessions = [value for key, value in pairs if key == "session"
                and (not args.game or value.split("/")[1] == args.game)]
    if not sessions:
        sys.exit(f"run-record: no session of {args.game or 'any game'} in {record}")
    if args.thing and not args.out:
        sys.exit("run-record: case NAME THING OUT.ride")
    status = 1
    for session in sessions:
        command = [str(PEER), "run-case", str(STORE / f"{session}.ttrace"),
                   "--wall-from", info["start_ms"], "--wall-to", info["end_ms"]]
        if args.thing:
            command += ["--thing", args.thing, "--out", args.out,
                        "--what", args.what or f"{args.thing} in {name}"]
            for flag, value in (("--from", args.start), ("--to", args.to)):
                if value is not None:
                    command += [flag, str(value)]
        else:
            command.append("--list")
        done = subprocess.run(command, check=False).returncode
        if done == 0:
            status = 0
            if args.thing:
                break
    return status


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n", 1)[0])
    commands = parser.add_subparsers(dest="command", required=True)
    one = commands.add_parser("note")
    one.add_argument("name")
    one.add_argument("verdict", choices=("pass", "fail"))
    one.add_argument("start_ms", type=int)
    one.add_argument("end_ms", type=int)
    one.add_argument("games", nargs="+")
    one.add_argument("--peers")
    one.set_defaults(run=note)
    every = commands.add_parser("list")
    every.add_argument("name", nargs="?")
    every.set_defaults(run=show)
    cut = commands.add_parser("case")
    cut.add_argument("name")
    cut.add_argument("thing", nargs="?")
    cut.add_argument("out", nargs="?")
    cut.add_argument("--game")
    cut.add_argument("--from", dest="start", type=float)
    cut.add_argument("--to", type=float)
    cut.add_argument("--what", default="")
    cut.set_defaults(run=case)
    args = parser.parse_args()
    return args.run(args) or 0


if __name__ == "__main__":
    sys.exit(main())
