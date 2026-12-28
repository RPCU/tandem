#!/usr/bin/env python3
"""A field of ours that keeps an entity alive (scripts:check).

A session goes on over a load, and what our systems hold with it: an NPC held
by a `ref` field went past its world and was destroyed with the next one's
systems, where its component let go of a persistent state whose count was
given back already (research re.md §13.642). A field that keeps an entity
from one frame to another is a `wref`, or its EntityID:

    private let m_unlisted: array<wref<NPCPuppet>>;

One that must be strong says why in the comment above it:
`// held: <until when>`.

Reads redscript's decompile of the compiled bundle for the game's classes and
their bases, and our scripts for the fields (of a class, or @addField's).

Usage: scripts-held.py DECOMPILED.reds OUR_SCRIPTS_DIR...
"""

import re
import sys
from pathlib import Path

CLASS = re.compile(r"^(?:\w+ )*(?:class|struct) (\w+)(?: extends (\w+))?")
FIELD = re.compile(r"^(?:  )?(?:\w+ )*let (\w+)\s*:\s*([^;=]+?)\s*[;=]")
STRONG = re.compile(r"(?<!w)ref<(\w+)>")
HELD = re.compile(r"//\s*held:\s*\S.{7,}")


def main() -> int:
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    bases = {}
    sources = [Path(sys.argv[1])]
    ours = [p for d in sys.argv[2:] for p in sorted(Path(d).rglob("*.reds"))]
    for path in sources + ours:
        for line in path.read_text(errors="replace").splitlines():
            if m := CLASS.match(line):
                bases.setdefault(m[1], m[2])
    if "NPCPuppet" not in bases:
        sys.exit("scripts-held: no class NPCPuppet in the decompile: its form changed?")

    def entity(name):
        seen = set()
        while name and name not in seen:
            if name == "Entity":
                return True
            seen.add(name)
            name = bases.get(name)
        return False

    found, held = [], 0
    for path in ours:
        lines = path.read_text().splitlines()
        inside = False
        for n, line in enumerate(lines):
            if CLASS.match(line):
                inside = True
            elif line.startswith("}"):
                inside = False
            m = FIELD.match(line)
            if not m or not (inside or n and lines[n - 1].startswith("@addField")):
                continue
            if not any(entity(t) for t in STRONG.findall(m[2])):
                continue
            above = n - 1
            while above >= 0 and lines[above].lstrip().startswith(("//", "@")):
                above -= 1
            if any(HELD.search(c) for c in lines[above + 1 : n]):
                held += 1
            else:
                found.append(f"{path}:{n + 1}: {m[1]}: {m[2]}")
    for line in found:
        print(f"scripts-held: {line} keeps an entity alive past its world: a wref, or `// held: <until when>` above it")
    if not found:
        print(f"scripts-held: ok ({held} held, said why)")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
