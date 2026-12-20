"""Signals for the exception file's entries (docs/architecture/story-coop.md,
plan 10; research docs/research/engine/story.md §13.397, §13.398), from the
archive cache (~/.cache/tandem/archive/files, read as CR2W):

- phases: each quest phase's set of node classes; for each `phase` verdict
  of dist/exceptions.txt the single class (held or lacked) that best tells
  its phases from every other, and how many unlisted phases share a listed
  one's exact class set;
- contacts: the fields of every journal contact (gameJournalContact), the
  `contact … host` ones beside the rest.

    python3 -I tools/archive/signals.py phases
    python3 -I tools/archive/signals.py contacts
"""

from __future__ import annotations

import collections
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import cr2w  # noqa: E402
import rdar  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]


def read(path: str):
    name = f"{rdar.fnv1a64(path.lower()):016x}.0"
    cached = rdar.CACHE / "files" / name[:2] / name
    return cached.read_bytes() if cached.exists() else None


def files(suffix: str):
    for line in (rdar.CACHE / "paths.txt").read_text().splitlines():
        if line.strip().endswith(suffix):
            data = read(line.strip())
            if data and data[:4] == b"CR2W":
                try:
                    yield line.strip().lower(), cr2w.Cr2w(data)
                except Exception:  # unreadable: not counted
                    continue


def exceptions(kind: str) -> dict[str, str]:
    out = {}
    for line in (ROOT / "dist" / "exceptions.txt").read_text(encoding="utf-8").splitlines():
        words = line.split("#", 1)[0].split()
        if len(words) == 3 and words[0] == kind:
            out[words[1].lower()] = words[2]
    return out


def phases():
    verdict = exceptions("phase")
    sets = {path: frozenset(e.cls for e in c.exports) for path, c in files(".questphase")}
    print(f"phases: {len(sets)} read, {sum(1 for p in verdict if p in sets)} of {len(verdict)} listed found")
    holders = collections.defaultdict(set)
    for path, s in sets.items():
        for c in s:
            holders[c].add(path)
    signature = collections.Counter(sets.values())
    for v in sorted(set(verdict.values())):
        pos = {p for p in sets if verdict.get(p) == v}
        best = []
        for c, h in holders.items():
            for how, hit in (("has", h), ("lacks", set(sets) - h)):
                tp, fp = len(hit & pos), len(hit - pos)
                if tp:
                    best.append((tp - fp, tp, fp, c, how))
        best.sort(reverse=True)
        _, tp, fp, c, how = best[0]
        shared = sum(signature[sets[p]] - sum(1 for q in pos if sets[q] == sets[p]) for p in pos)
        print(f"{v}: {len(pos)} listed; best class: {how} {c} ({tp} listed, {fp} others); {shared} unlisted phase(s) share a listed one's class set")


def contacts():
    host = exceptions("contact")
    fields = collections.Counter()
    for _path, c in files(".journal"):
        for e in c.exports:
            if e.cls != "gameJournalContact":
                continue
            ident = str(e.props.get("id", ""))
            fields.update(e.props.keys())
            mark = "host " if any(ident.lower().startswith(k) for k in host) else "     "
            shown = {k: v for k, v in e.props.items() if k not in ("id", "name", "entries", "avatarID")}
            print(f"{mark}{ident}: {shown or '(defaults)'}")
    print(f"contacts: fields {dict(fields)}")


if __name__ == "__main__":
    {"phases": phases, "contacts": contacts}[sys.argv[1] if len(sys.argv) > 1 else "phases"]()
