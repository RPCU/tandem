#!/usr/bin/env python3
"""No workspot our code puts a body in carries a status effect.

A workspot can put one on who enters it (`statusEffectID`, research
13.492): 27 of the game's lay down the dead with WorkspotStatus.Death, and a
downed partner's puppet lost its clothes, head and arms in one (2026-12-24).
docs/research/data/workspot-effects-2.51.tsv lists every such workspot, and those
whose file nobody has read. This refuses one named in core/, plugin/src/ or
scripts/: by its path's hash (a 64-bit number, hex or decimal) or by a path
in a string.

Usage: tools/check-workspots.py [DIR...] (exit 1 on one)
"""

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
TABLE = ROOT / "docs/research/data/workspot-effects-2.51.tsv"
NUMBER = re.compile(r"\b(0x[0-9a-fA-F]{9,16}|\d{10,20})(?=u?l{0,2}\b)", re.I)
PATH = re.compile(r'"([^"]*\.workspot)"')


def path_hash(path: str) -> int:
    value = 0xCBF29CE484222325
    for byte in path.replace("\\\\", "\\").replace("/", "\\").lower().encode():
        value = ((value ^ byte) * 0x100000001B3) & 0xFFFFFFFFFFFFFFFF
    return value


def table() -> dict[int, tuple[str, str]]:
    rows = {}
    for line in TABLE.read_text().splitlines():
        if line and not line.startswith("#"):
            key, effect, path = line.split("\t")
            rows[int(key, 16)] = (effect, path)
            assert path_hash(path) == int(key, 16), path
    return rows


def main() -> int:
    bad = table()
    dirs = [pathlib.Path(d) for d in sys.argv[1:]] or [ROOT / d for d in ("core", "plugin/src", "scripts")]
    found = 0
    for top in dirs:
        for file in sorted(top.rglob("*")):
            if file.suffix not in (".hpp", ".cpp", ".inc", ".reds"):
                continue
            for number, line in enumerate(file.read_text(errors="replace").splitlines(), 1):
                code = line.split("//")[0]
                named = [int(n, 16 if n[:2].lower() == "0x" else 10) for n in NUMBER.findall(code)]
                named += [path_hash(p) for p in PATH.findall(code)]
                for key in named:
                    if key in bad:
                        effect, path = bad[key]
                        what = "nobody has read its file yet" if effect == "unread" else f"it puts {effect} on who enters it"
                        print(f"{file}:{number}: {path}: {what} (docs/research/engine/npcs.md 13.492)")
                        found += 1
    print(f"workspots:check: {'ok' if not found else f'{found} problem(s)'}, {len(bad)} workspots refused")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
