#!/usr/bin/env python3
"""The story's exception file against the game's data (task exceptions:check;
docs/architecture/story-coop.md, "The exception rule").

  tools/exceptions.py check [--strict] [--host HOST]
  tools/exceptions.py list          the entries, by kind

Always (CI too, no game data needed):
  - every line of dist/exceptions.txt is `KIND KEY VERDICT  # why; date;
    section`, of a known kind and verdict, its key shaped as its kind's,
    listed once; the date is a date; the section is a §13.x heading of
    docs/research/engine/ (the record of the general attempt that failed);
  - no phase list is back in core/include/tandem/openworld.hpp;
  - the mirrors agree: tools/archive/worldstate.py's GATING_NODES with core
    story::kGatingNodes, its RUNNING_ROOTS with the file's phase lines.

With the archive cache (~/.cache/tandem/archive, written by tools/archive
from the game's archives; never in CI):
  - every resource path (phase, scene, a moment's scene: or phase:) is a
    path of the game (paths.txt, the crawl's);
  - every contact is the start of a journal contact's id (ownership.json,
    `tools/archive/ownership.py scan`);
  - an actor is counted resolved when a .scene path names it; else it cannot
    be checked here (actor names are inside the scenes, which the cache does
    not hold whole);
  - the generated indexes are regenerated and compared with the committed
    ones: core/src/conversations.inc (conversations.py, from the cached
    scenes), core/src/host_world_catalog.inc (worldstate.py, from the cached
    scan worldstate.json: the classing rule is rerun, the archives are not
    reread).

With the game's archives (--host HOST over ssh, or TANDEM_ARCHIVE_ROOT on
this machine with --host ''):
  - core/src/own_catalog.inc is regenerated (owncontent.py) and compared;
  - the host's world catalogue is rescanned from the archives.

What cannot be checked where it runs is printed (`not checked: …`) and
fails only with --strict. A TweakDB record (interact) and a moment's
quest:TEXT are resolved by the running game alone (the fallback `story
exception stale`).
"""

from __future__ import annotations

import datetime
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tools" / "archive"))

FILE = ROOT / "dist" / "exceptions.txt"
RESEARCH = ROOT / "docs" / "research" / "engine"
OPENWORLD = ROOT / "core" / "include" / "tandem" / "openworld.hpp"
STORY = ROOT / "core" / "include" / "tandem" / "story.hpp"
WORLDSTATE = ROOT / "tools" / "archive" / "worldstate.py"

# Mirrors core/src/exceptions.cpp (tests/exceptions_test.cpp reads the same
# file through it).
VERDICTS = {
    "moment": ("watch", "play"),
    "phase": ("world", "activity", "gig", "story"),
    "actor": ("private",),
    "contact": ("host",),
    "scene": ("private", "public"),
    "interact": ("host", "allow"),
}


class Entry:
    def __init__(self, number, kind, key, verdict, why, date, section):
        self.number, self.kind, self.key, self.verdict = number, kind, key, verdict
        self.why, self.date, self.section = why, date, section

    def __str__(self):
        return f"{self.kind} {self.key} {self.verdict}"


def normal(path: str) -> str:
    return path.strip().lower().replace("/", "\\")


def parse(text: str):
    """(entries, errors) of the file's text."""
    entries, errors = [], []
    for number, raw in enumerate(text.splitlines(), 1):
        line, _, note = raw.partition("#")
        words = line.split()
        if not words:
            continue
        if len(words) != 3:
            errors.append(f"line {number}: a line is `KIND KEY VERDICT  # why; date; section`")
            continue
        kind, key, verdict = words[0].lower(), words[1], words[2].lower()
        if kind not in VERDICTS:
            errors.append(f"line {number}: unknown kind {kind}")
            continue
        if verdict not in VERDICTS[kind]:
            errors.append(f"line {number}: a {kind} is {' or '.join(VERDICTS[kind])}, not {verdict}")
            continue
        if kind in ("phase", "scene"):
            key = normal(key)
        parts = [part.strip() for part in note.split(";")] + ["", "", ""]
        entries.append(Entry(number, kind, key, verdict, parts[0], parts[1], parts[2]))
    return entries, errors


def sections() -> set[str]:
    found = set()
    for doc in RESEARCH.glob("*.md"):
        found |= set(re.findall(r"^#+ (13\.\d+)\b", doc.read_text(), re.M))
    return found


def moment_path(key: str) -> str | None:
    """The resource path a moment's key names (None: a hash or a journal text)."""
    kind, _, value = key.partition(":")
    if kind.lower() not in ("scene", "phase") or value.lower().startswith("0x"):
        return None
    return normal(value)


def check_form(entries, errors):
    known = sections()
    seen = {}
    for e in entries:
        at = f"line {e.number} ({e})"
        if (e.kind, e.key) in seen:
            errors.append(f"{at}: listed already at line {seen[(e.kind, e.key)]}")
        seen[(e.kind, e.key)] = e.number
        if not e.why:
            errors.append(f"{at}: no why")
        try:
            datetime.date.fromisoformat(e.date)
        except ValueError:
            errors.append(f"{at}: the date is YYYY-MM-DD, not `{e.date}`")
        if not re.fullmatch(r"§13\.\d+", e.section):
            errors.append(f"{at}: no research section (§13.x) recording the general attempt that failed")
        elif e.section[1:] not in known:
            errors.append(f"{at}: {e.section} is no section of docs/research/engine/")
        if e.kind == "phase" and not e.key.endswith((".questphase", ".quest")):
            errors.append(f"{at}: a phase is a .questphase resource path")
        if e.kind == "scene" and not e.key.endswith(".scene"):
            errors.append(f"{at}: a scene is a .scene resource path")
        if e.kind == "moment" and not re.fullmatch(r"(scene|phase|quest):\S+", e.key, re.I):
            errors.append(f"{at}: a moment's key is scene:PATH, phase:PATH or quest:TEXT")
        if e.kind in ("actor", "contact") and not re.fullmatch(r"[a-z0-9_]+", e.key):
            errors.append(f"{at}: a name in lower case, no path")
        if e.kind == "interact" and not re.fullmatch(r"\w+(\.\w+)+", e.key):
            errors.append(f"{at}: a TweakDB record's name (Group.Name)")


def check_mirrors(entries, errors):
    if re.search(r"\.questphase", OPENWORLD.read_text()):
        errors.append(f"{OPENWORLD.relative_to(ROOT)}: a quest phase path in code: it goes in {FILE.relative_to(ROOT)}")
    body = STORY.read_text().split("kGatingNodes{")[1].split("};")[0]
    core = re.findall(r'"(\w+)"', body)
    tool = WORLDSTATE.read_text()
    mirror = re.findall(r'"(\w+)"', tool.split("GATING_NODES = (")[1].split(")")[0])
    if sorted(core) != sorted(mirror):
        errors.append(
            "tools/archive/worldstate.py GATING_NODES differs from core story::kGatingNodes: "
            + ", ".join(sorted(set(core) ^ set(mirror)))
        )
    running = {e.key for e in entries if e.kind == "phase" and e.verdict in ("world", "activity")}
    roots = re.findall(r'"([^"]+\.questphase)"', tool.split("RUNNING_ROOTS = [")[1].split("]")[0])
    for root in roots:
        if normal(root.replace("\\\\", "\\")) not in running:
            errors.append(f"tools/archive/worldstate.py RUNNING_ROOTS names {root}: no world or activity phase of the file")


def run(args, **kwargs):
    return subprocess.run([sys.executable, "-I", *args], cwd=ROOT, capture_output=True, text=True, **kwargs)


def regenerated(label, committed: Path, args, out: Path, errors, skipped):
    result = run(args)
    if result.returncode != 0 or not out.exists():
        tail = (result.stderr or result.stdout).strip().splitlines()[-1:] or ["no output"]
        skipped.append(f"{committed.relative_to(ROOT)} not regenerated ({label}): {tail[0]}")
        return
    if out.read_text() != committed.read_text():
        errors.append(
            f"{committed.relative_to(ROOT)} differs from what {label} writes from this data: "
            "review the difference and commit the regenerated index"
        )
    else:
        print(f"exceptions: {committed.relative_to(ROOT)} is what {label} writes")


def check_data(entries, errors, skipped, host):
    import rdar  # noqa: PLC0415 (the archive tools' own path)

    cache = rdar.CACHE
    paths_file = cache / "paths.txt"
    if not paths_file.exists():
        skipped.append(
            f"no archive cache ({paths_file}): no entry resolved in the game's data, no index regenerated "
            "(tools/archive/crawl.py on a machine that reaches the game's archives)"
        )
        return
    paths = set(paths_file.read_text().splitlines())
    stamp = datetime.date.fromtimestamp(paths_file.stat().st_mtime)
    print(f"exceptions: the archive cache's {len(paths)} paths (crawled {stamp})")
    scenes = [p for p in paths if p.endswith(".scene")]
    contacts = None
    scan = cache / "ownership.json"
    if scan.exists():
        import json  # noqa: PLC0415

        journal = json.loads(scan.read_text())["journal"]
        contacts = [key.rsplit("/", 1)[-1] for key, entry in journal.items() if entry[0] == "gameJournalContact"]
    else:
        skipped.append(f"contacts not resolved: no {scan} (tools/archive/ownership.py scan)")
    resolved = 0
    for e in entries:
        at = f"line {e.number} ({e})"
        path = e.key if e.kind in ("phase", "scene") else moment_path(e.key) if e.kind == "moment" else None
        if path is not None:
            if path in paths:
                resolved += 1
            else:
                errors.append(f"{at}: no such resource in the game's data: the entry is stale")
        elif e.kind == "contact" and contacts is not None:
            if any(contact.lower().startswith(e.key) for contact in contacts):
                resolved += 1
            else:
                errors.append(f"{at}: no journal contact's id starts with {e.key}: the entry is stale")
        elif e.kind == "actor":
            if any(e.key in scene for scene in scenes):
                resolved += 1
            else:
                skipped.append(f"{at}: no .scene path names it; its scenes' actor names are not in the cache")
        elif e.kind in ("interact", "moment"):
            skipped.append(f"{at}: resolved by the running game only")
    print(f"exceptions: {resolved} of {len(entries)} entries resolved in the cached data")

    with tempfile.TemporaryDirectory() as scratch:
        scratch = Path(scratch)
        regenerated(
            "tools/archive/conversations.py",
            ROOT / "core/src/conversations.inc",
            ["tools/archive/conversations.py", "write", str(scratch / "conversations.inc")],
            scratch / "conversations.inc",
            errors,
            skipped,
        )
        if host is None:
            if (cache / "worldstate.json").exists():
                regenerated(
                    "tools/archive/worldstate.py (the cached scan)",
                    ROOT / "core/src/host_world_catalog.inc",
                    ["tools/archive/worldstate.py", "--from-json", "--table", str(scratch / "host_world.inc")],
                    scratch / "host_world.inc",
                    errors,
                    skipped,
                )
            else:
                skipped.append("core/src/host_world_catalog.inc not regenerated: no cached scan (worldstate.json)")
            skipped.append(
                "core/src/own_catalog.inc not regenerated, the host's world not rescanned: "
                "they read the game's archives (--host HOST, or TANDEM_ARCHIVE_ROOT with --host '')"
            )
        else:
            regenerated(
                "tools/archive/worldstate.py (the archives)",
                ROOT / "core/src/host_world_catalog.inc",
                [
                    "tools/archive/worldstate.py",
                    "--host",
                    host,
                    "--json",
                    str(scratch / "worldstate.json"),
                    "--table",
                    str(scratch / "host_world.inc"),
                ],
                scratch / "host_world.inc",
                errors,
                skipped,
            )
            regenerated(
                "tools/archive/owncontent.py",
                ROOT / "core/src/own_catalog.inc",
                ["tools/archive/owncontent.py", "--host", host, "--table", str(scratch / "own.inc")],
                scratch / "own.inc",
                errors,
                skipped,
            )


def main():
    args = sys.argv[1:]
    what = args[0] if args else "check"
    entries, errors = parse(FILE.read_text())
    if what == "list":
        for kind in VERDICTS:
            for e in entries:
                if e.kind == kind:
                    print(f"{e}  # {e.why}; {e.date}; {e.section}")
        return 0
    if what != "check":
        sys.exit(__doc__)
    strict = "--strict" in args
    host = args[args.index("--host") + 1] if "--host" in args else None
    skipped: list[str] = []
    check_form(entries, errors)
    check_mirrors(entries, errors)
    check_data(entries, errors, skipped, host)
    by_kind = {kind: sum(1 for e in entries if e.kind == kind) for kind in VERDICTS}
    print("exceptions: " + ", ".join(f"{count} {kind}" for kind, count in by_kind.items()) + f" in {FILE.name}")
    for line in skipped:
        print(f"exceptions: not checked: {line}")
    for line in errors:
        print(f"exceptions: FAIL: {line}", file=sys.stderr)
    if errors or (strict and skipped):
        print(f"exceptions: {len(errors)} failure(s), {len(skipped)} not checked", file=sys.stderr)
        return 1
    print(f"exceptions: ok ({len(skipped)} not checked here)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
