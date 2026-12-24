#!/usr/bin/env python3
"""Was this line ever seen in a real log? For each line a scenario must meet
(`expect`, `expect_partner`, `expect_peer`, `await…`), look in the logs kept
of runs in game (`.cache/scenarios/*/*.log` of every worktree of this machine,
the main checkout's too) and name those none of them holds.

A warning, never a refusal (exit 0): a new line has never been said, and a
machine without logs (CI) has nothing to say. tools/scenarios-patterns.py
proves that some line of the sources could match; this one tells which waits
rest on that alone, so read the source line before a run in game rests on them
(2026-12-24: "player 2 abilities 0" was waited for, and could never be said).

What was found stays found (~/.cache/tandem/lines-seen.json), whatever becomes
of the log; a line not found is looked for in the newer logs alone.

Usage: tools/scenarios-seen.py [NAME...|--all]   (default: the scenarios this
branch changes against main, those not committed too)
"""

import json
import os
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
FOLDER = ROOT / "tools/scenarios"
KEPT = Path(os.environ.get("TANDEM_LINES_SEEN", Path.home() / ".cache/tandem/lines-seen.json"))
CALL = re.compile(
    r"""^[ \t]*(?:\w+=)?(?:\$\w+[ \t]+)?(expect|expect_partner|expect_peer2?|await|pawait|await_report|await_preport|\$says)[ \t]+"""
    r"""(?:[0-9]+[ \t]+)?(?:'([^']*)'|"((?:\\.|[^"\\])*)")""", re.M)
MOST = 30  # warnings of a run without names
ANY = "\x01"  # a shell expansion


def git(*args):
    done = subprocess.run(("git", "-C", str(ROOT), *args), capture_output=True, text=True)
    return done.stdout if done.returncode == 0 else ""


def changed():
    mains = [r for r in git("for-each-ref", "--format=%(refname)", "refs/remotes/*/main").split()]
    base = git("merge-base", "HEAD", mains[0]).strip() if mains else ""
    names = git("diff", "--name-only", base or "HEAD", "--", "tools/scenarios").split()
    names += git("ls-files", "--others", "--exclude-standard", "--", "tools/scenarios").split()
    return sorted({Path(n).stem for n in names if n.endswith(".sh") and (ROOT / n).exists()})


def awaited(text):
    """(line number, pattern as Python reads it) of each line that must come."""
    out = []
    # (A substitution of the same length in lines: the numbers stay.)
    text = re.sub(r"\$\((?:[^()\n]|\([^()\n]*\))*\)", ANY, text)
    for m in CALL.finditer(text):
        pattern = m[2]
        if pattern is None:
            pattern = re.sub(r"(?<!\\)\$(?:\{[^}]*\}|\w+)", ANY, m[3])
            pattern = re.sub(r'\\(["`$\\])', r"\1", pattern).replace(ANY + "$", ANY)
        pattern = pattern.replace(ANY, ".*").replace("[[:space:]]", r"\s")
        if len(pattern.replace(".*", "")) < 6:
            continue
        out.append((text.count("\n", 0, m.start(1)) + 1, pattern))
    return out


def literal(pattern):
    """The longest text every match holds, by a rough reading ("" for none):
    looked for first, ten times faster than the pattern."""
    if "|" in pattern:
        return b""
    plain = re.sub(r"\((?:[^()\\]|\\.)*\)(?:[*+?]|\{[^}]*\})?", "\n", re.sub(r"\[[^\]]*\](?:[*+?]|\{[^}]*\})?", "\n", re.sub(r"\\[()\[\].?*+$^{}]", "\x02", pattern)))
    if "(" in plain or "[" in plain:
        return b""
    plain = re.sub(r"\\.|.[*?{]|[.+^$\x02]", "\n", plain)
    return max(plain.split("\n"), key=len).encode()


def logs():
    folders = {ROOT}
    for line in git("worktree", "list", "--porcelain").split("\n"):
        if line.startswith("worktree "):
            folders.add(Path(line[9:]))
    found = []
    for folder in folders:
        for path in (folder / ".cache/scenarios").glob("*/*.log"):
            try:
                found.append((path.stat().st_mtime, path))
            except OSError:
                pass
    return sorted(found, reverse=True)


def main():
    args = sys.argv[1:]
    if args == ["--all"]:
        names = sorted(p.stem for p in FOLDER.glob("*.sh"))
    else:
        names = args or changed()
    waits = {}
    for name in names:
        path = FOLDER / f"{name}.sh"
        if not path.exists():
            print(f"no scenario {name}", file=sys.stderr)
            return 2
        for line, pattern in awaited(path.read_text()):
            waits.setdefault(pattern, []).append(f"tools/scenarios/{name}.sh:{line}")
    kept = logs()
    if not waits or not kept:
        return 0
    try:
        state = json.loads(KEPT.read_text())
    except (OSError, ValueError):
        state = {}
    # pattern -> True (seen), or the time of the newest log it was sought in.
    left = {}
    for pattern in waits:
        if state.get(pattern) is True:
            continue
        try:
            left[pattern] = re.compile(pattern.encode(), re.M), literal(pattern)
        except re.error:
            pass  # (scenarios-patterns.py refuses what grep -E cannot read)
    for when, path in kept:
        due = [p for p in left if state.get(p, 0) < when]
        if not due:
            break
        try:
            text = path.read_bytes().replace(b"\r\n", b"\n")
        except OSError:
            continue
        for pattern in due:
            regex, held = left[pattern]
            if held in text and regex.search(text):
                state[pattern] = True
                del left[pattern]
    for pattern in left:
        state[pattern] = kept[0][0]
    try:
        KEPT.parent.mkdir(parents=True, exist_ok=True)
        fresh = KEPT.with_suffix(f".{os.getpid()}")
        fresh.write_text(json.dumps(state))
        fresh.replace(KEPT)
    except OSError:
        pass
    never = sorted((w[0], p) for p, w in waits.items() if p in left)
    for where, pattern in never if args else never[:MOST]:
        print(f"{where}: warning: never seen in a log: {pattern}")
    if not args and len(never) > MOST:
        print(f"… and {len(never) - MOST} more: tools/scenarios-seen.py NAME… for a scenario's")
    if left:
        print(f"lines seen: {len(left)} of {len(waits)} awaited lines are in none of the {len(kept)} logs kept here: "
              "new, or never said (read the source line that says each)")
    return 0


sys.exit(main())
