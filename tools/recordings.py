#!/usr/bin/env python3
"""Which recordings must be made anew before these scenarios run?

  tools/recordings.py NAME...           a line for each recording they replay that
                                        this tree's mock player cannot read
  tools/recordings.py --makers NAME...  only the scenarios that record them, one a
                                        line (tools/sweep.sh plays those first)

A message that changed since a recording was made decodes no more, and what
replays it goes on without: a host with no NPC (protocol 57, 2026-12-27:
npcs.rec, 42 scenarios). `tandem-peer recording-check` reads each file whole;
tools/scenarios/recordings.txt says how each is made. A look of a second, and
no game. Exit 0, and what could not be looked at is said: no mock player built
here, or one from before the check; a file that is neither in recordings/ nor
in the machine's shared copy.
"""

import os
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SCENARIOS = Path(os.environ.get("TANDEM_SCENARIO_DIR", ROOT / "tools/scenarios"))
PEER = Path(os.environ.get("TANDEM_PEER", ROOT / "build/linux/peer/tandem-peer"))
SHARED = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "tandem/recordings"
STALE = re.compile(r"^replay: (.+) is of another build: (.+) not readable; record it anew$")


def text_of(name, seen=()):
    """A scenario's lines, comments left out, with those of the ones it sources."""
    path = SCENARIOS / f"{name}.sh"
    if name in seen or not path.is_file():
        return ""
    lines = path.read_text().replace("\\\n", " ").splitlines()
    text = "\n".join(line for line in lines if not line.lstrip().startswith("#"))
    for other in re.findall(r"^\s*(?:source|\.) tools/scenarios/([\w-]+)\.sh", text, re.M):
        text += "\n" + text_of(other, (*seen, name))
    return text


def replayed(name):
    """The recordings it has a mock player replay, as recordings/... paths."""
    text = text_of(name)
    session = re.search(r"\bSESSION=([\w-]+)", text)
    session = f"recordings/session/{session[1] if session else os.environ.get('SESSION', 'city')}.tsession"
    found = set(re.findall(r"--(?:replay|play-session|play) [\"']?(recordings/[\w./-]+)", text))
    for replay in re.findall(r"^\s*host_world (\S+)", text, re.M):
        # (tools/scenario.sh: the recorded session where there is one.)
        if (ROOT / session).exists():
            found.add(session)
        elif replay.strip("\"'").startswith("recordings/"):
            found.add(replay.strip("\"'"))
    found |= {f"recordings/play/{play}.tplay" for play in re.findall(r"^\s*play ([\w-]+)", text, re.M)}
    return found


def makers():
    out = {}
    for line in (SCENARIOS / "recordings.txt").read_text().splitlines():
        if line and not line.startswith("#"):
            file, how = line.split(None, 1)
            out[file] = how.strip()
    return out


def main():
    names = [word for word in sys.argv[1:] if not word.startswith("--")]
    only_makers = "--makers" in sys.argv
    if not names or "--help" in sys.argv:
        sys.exit(__doc__)
    users = {}
    for name in names:
        for file in replayed(name):
            users.setdefault(file, []).append(name)
    there = {}
    for file in sorted(users):
        # As tools/scenario.sh finds it: this tree's, else the shared copy.
        path = next((p for p in (ROOT / file, SHARED / Path(file).name) if p.is_file()), None)
        if path:
            there[str(path)] = file
        elif not file.startswith("recordings/play/"):  # (Without a play: synthetic motion.)
            print(f"recordings: no {file} here, {len(users[file])} scenario(s) want it", file=sys.stderr)
    if not there:
        return 0
    try:
        checked = subprocess.run([PEER, "recording-check", *there], capture_output=True, text=True, timeout=60)
        said = checked.stdout.splitlines()
    except (OSError, subprocess.TimeoutExpired):
        said = []
    if len(said) != len(there):
        print(f"recordings: not looked at: {PEER} is not built, or is from before the check", file=sys.stderr)
        return 0
    how = makers()
    done = set()
    for line in said:
        if not (match := STALE.match(line)):
            continue
        file = there[match[1]]
        maker = how.get(Path(file).name, "by hand")
        if not only_makers:
            by = "by hand (docs/architecture/recordings.md)" if maker == "by hand" else f"with scenario {maker}"
            print(f"recordings: {file}, replayed by {len(users[file])} of these, is of another build ({match[2]}): record it anew {by}")
        elif maker != "by hand" and maker not in done:
            done.add(maker)
            print(maker)
    return 0


if __name__ == "__main__":
    sys.exit(main())
