#!/usr/bin/env python3
"""Every spot the scenarios and the trailer's shots put a V at, and the
ground the game's own collision has there (docs/architecture/testing.md,
"Fixtures").

  check   (default; part of task scenarios:check) each spot is in
          tools/spots-ground.tsv with ground to stand on; needs no game
  list    the spots, one a line: NAME X Y Z WHERE

The table is written by `task re:ground -- spots` from the game's archives
(tools/archive/ground.py). It knows the world's own collision only: not a
door, a lift's floor or a parked car (an entity's), nor when the ground is
streamed in. "ground" there is a place to stand, not a promise that a V put
there never falls.

A spot is a line of tools/scenarios/fixtures.txt or placed.txt, three
numbers written out in a scenario or a shot (tools/showcase/shots), or an
`offset NAME AHEAD RIGHT` from a fixture: offset keeps the fixture's height,
so ground that drops or a street that ends leaves the V in the air (the
optics shot, 40 m behind kabuki-east-road, 2026-12-23). One that is meant to
have no ground says why on its line or the one above: `# no ground: <why>`.
One our table finds at fault but the game has settled a V at says so the
same way: `# stands: <the log that shows it>`.
"""

import math
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TABLE = ROOT / "tools/spots-ground.tsv"
FIXTURES = ROOT / "tools/scenarios/fixtures.txt"
NUMBER = r"(-?\d{1,5}(?:\.\d+)?)"
TRIPLE = re.compile(r"(?<![\d.\w])" + NUMBER + r"[ ,]+" + NUMBER + r"[ ,]+" + NUMBER + r"(?![\d.])")
OFFSET = re.compile(r'\boffset "?(\$\{?\w+\}?|[a-z][\w-]*)"? (-?[\d.]+) (-?[\d.]+)')
DEFAULT = re.compile(r"^\s*(\w+)=\"?\$\{\w+:-([a-z][\w-]*)\}", re.M)
GAP = re.compile(r"^\s*(\w+)=\"?\$\{\w+:-(-?[\d.]+)\}", re.M)  # gap=${CALL_GAP:-18}
SAID = re.compile(r"#\s*(no ground|stands): *(\S.*)")


def fixtures() -> dict:
    out = {}
    for number, line in enumerate(FIXTURES.read_text().splitlines(), 1):
        f = line.split("#")[0].split()
        if len(f) >= 4:
            out[f[0]] = (*map(float, f[1:4]), float(f[4]) if len(f) > 4 else 0.0, number)
    return out


def offset(spot, ahead: float, right: float) -> tuple:
    """As the shots' `offset`: the spot's own height kept."""
    x, y, z, yaw = spot[:4]
    r = math.radians(yaw)
    fx, fy = -math.sin(r), math.cos(r)
    return x + ahead * fx + right * fy, y + ahead * fy - right * fx, z


def key(x: float, y: float, z: float) -> str:
    return f"{x:.2f} {y:.2f} {z:.2f}"


def said(lines: list[str], index: int) -> tuple[str, str]:
    for line in (lines[index], lines[index - 1] if index and lines[index - 1].lstrip().startswith("#") else ""):
        if m := SAID.search(line):
            return m.group(1), m.group(2)
    return "", ""


def in_text(text: str, where: str, named: dict):
    """The spots of a script: (name, x, y, z, where, said)."""
    lines = text.splitlines()
    places, gaps = dict(DEFAULT.findall(text)), dict(GAP.findall(text))
    for i, line in enumerate(lines):
        if line.lstrip().startswith("#") or re.search(r"\bfor \w+ in -?\d", line):
            continue
        note = said(lines, i)
        for m in TRIPLE.finditer(line):
            x, y, z = map(float, m.groups())
            # The city: not a size, a time or a colour. "$x Y Z YAW" is no spot.
            if re.search(r"\$\w+ $", line[: m.start()]) or abs(x) + abs(y) < 150 or abs(z) > 600 or "." not in m.group(0):
                continue
            yield "", x, y, z, f"{where}:{i + 1}", note
        filled = re.sub(r'"?\$\{?(\w+)\}?"?', lambda v: gaps.get(v.group(1), v.group(0)), line)
        for m in OFFSET.finditer(filled):
            place = m.group(1).strip("${}") if m.group(1).startswith("$") else m.group(1)
            place = places.get(place, place)
            if place in named:
                at = offset(named[place], float(m.group(2)), float(m.group(3)))
                yield f"{place}{float(m.group(2)):+g}{float(m.group(3)):+g}", *at, f"{where}:{i + 1}", note


def spots() -> list[tuple]:
    named = fixtures()
    lines = FIXTURES.read_text().splitlines()
    rel = FIXTURES.relative_to(ROOT)
    out = [(name, *f[:3], f"{rel}:{f[4]}", said(lines, f[4] - 1)) for name, f in named.items()]
    placed = ROOT / "tools/scenarios/placed.txt"
    placed_lines = placed.read_text().splitlines()
    for number, line in enumerate(placed_lines, 1):
        f = line.split()
        if len(f) == 6 and re.fullmatch(r"-?[\d.]+", f[1]):
            out.append((f[0], *map(float, f[3:6]), f"{placed.relative_to(ROOT)}:{number}", said(placed_lines, number - 1)))
    for folder in ("tools/scenarios", "tools/showcase/shots"):
        for path in sorted((ROOT / folder).glob("*.sh")):
            out += in_text(path.read_text(errors="replace"), str(path.relative_to(ROOT)), named)
    return out


def table() -> dict:
    """{X Y Z: (ground height or None, verdict, its line)} as last read."""
    out = {}
    if TABLE.exists():
        for line in TABLE.read_text().splitlines():
            if line and not line.startswith("#"):
                at, ground, verdict = line.split("\t")[:3]
                out[at] = (None if ground == "-" else float(ground), verdict, line)
    return out


def problems(found: list[tuple], have: dict) -> list[str]:
    out = []
    for name, x, y, z, where, (word, _why) in found:
        at = key(x, y, z)
        label = f"{where}: {name or 'the spot'} ({at})"
        if word == "no ground":
            continue
        if at not in have:
            out.append(f"{label} is not in tools/spots-ground.tsv: run task re:ground -- spots (the game's archives), or say '# no ground: <why>'")
        elif have[at][1] != "ok" and word != "stands":
            out.append(f"{label}: {have[at][1]}")
    return out


def self_check():
    """The faults this was written for are still found."""
    road = {"kabuki-east-road": (-1082.18, 2031.48, 13.18, 90.0, 1)}
    shot = 'place=${PLACE:-kabuki-east-road}\nat "$(offset "$place" -40 0 "$(spot "$place")")"\n'
    (optics,) = in_text(shot, "optics.sh", road)
    assert key(*optics[1:4]) == "-1042.18 2031.48 13.18", optics
    assert problems([optics], {}) and problems([optics], {key(*optics[1:4]): (None, "no ground", "")})
    assert not problems([optics], {key(*optics[1:4]): (13.17, "ok", "")})
    call = 'place=${PLACE:-kabuki-east-road}\ngap=${CALL_GAP:-30}\npat "$(offset "$place" "$gap" 0)"\n'
    assert [key(*c[1:4]) for c in in_text(call, "call.sh", road)] == ["-1112.18 2031.48 13.18"]
    (dive,) = in_text("# no ground: a dive\ncmd teleport -915 1879.5 336.3\n", "x", {})
    assert dive[5][0] == "no ground" and not problems([dive], {})
    assert not list(in_text('for x in -232.99 -230.49 -227.99; do\ncmd teleport "$x 301.01 29.55 0"\n', "x", {}))
    near = list(in_text('<<<"${HOST_NEAR:--1165.63 1596.72 23.10 -164;-1170.05 1556.18 23.12 8}"\n', "x", {}))
    assert [n[1] for n in near] == [-1165.63, -1170.05], near


def main() -> int:
    self_check()
    found = spots()
    if sys.argv[1:] == ["list"]:
        for name, x, y, z, where, note in found:
            print(f"{name or '-'}\t{key(x, y, z)}\t{where}\t{': '.join(note) if note[0] else ''}")
        return 0
    wrong = problems(found, table())
    for line in wrong:
        print(line, file=sys.stderr)
    if wrong:
        print(f"spots: {len(wrong)} of {len(found)} spots", file=sys.stderr)
        return 1
    print(f"spots: {len(found)} spots have ground to stand on")
    return 0


if __name__ == "__main__":
    sys.exit(main())
