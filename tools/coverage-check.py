#!/usr/bin/env python3
"""Check docs/architecture/coverage.md against tools/scenarios/, without the game.

The coverage map has one row per feature: the scenarios that cover it, their
kind, their last in-game result and those in the regression set. Checked here:

- every scenario a row names exists (tools/scenarios/NAME.sh);
- every scenario covers at least one row;
- a row's Kind is its scenarios' kinds: `pair` (`# needs two games`),
  `mock` (a mock player: peer, peer2, play or host_world), `solo` (neither);
- a row's Regression names exactly those of its scenarios marked
  `# regression` (the line tools/sweep.sh's regression group reads), and a
  marked scenario is in some row's Regression;
- a row's Desk (the offline desk-check's verdict) is `ok[: …]`, `fixed (#N…)[: …]`,
  `risk: …` or `–`;
- a row's Game-only (what only the game proves) is set, `–` exactly when
  the row is uncovered.

Pure text, a fraction of a second: task coverage:check, task check and CI.

Usage: tools/coverage-check.py   (exit 1 on a finding)
"""

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MAP = ROOT / "docs/architecture/coverage.md"
NAME = re.compile(r"`([a-z0-9][a-z0-9-]*)`")
KINDS = ("mock", "pair", "solo")
DESK = re.compile(r"^(ok(: .+)?|–|fixed \(#[0-9]+(, #[0-9]+)*\)(: .+)?|risk: .+)$")


def kind(text: str) -> str:
    if re.search(r"^# needs two games", text, re.M):
        return "pair"
    # (A scenario it sources plays its mock for it.)
    for name in re.findall(r"^source (tools/scenarios/[\w-]+\.sh)", text, re.M):
        text += (ROOT / name).read_text()
    if re.search(r"^\s*(peer|peer2|play|host_world)\b", text, re.M):
        return "mock"
    return "solo"


def main() -> int:
    scenarios = {p.stem: p.read_text() for p in sorted((ROOT / "tools/scenarios").glob("*.sh"))}
    marked = {n for n, t in scenarios.items() if re.search(r"^# regression", t, re.M)}
    problems = 0

    def say(line: int, text: str) -> None:
        nonlocal problems
        problems += 1
        print(f"{MAP.relative_to(ROOT)}:{line}: {text}", file=sys.stderr)

    header, rows = None, []
    for number, line in enumerate(MAP.read_text().splitlines(), 1):
        if not line.startswith("|"):
            header = None
            continue
        cells = [c.strip() for c in line.strip().strip("|").split("|")]
        if cells[:2] == ["Subsystem", "Feature"]:
            header = cells
            continue
        if header is None or set(cells[0]) <= {"-", " "}:
            continue
        if len(cells) != len(header):
            say(number, f"{len(cells)} cells, the table has {len(header)}")
            continue
        rows.append((number, dict(zip(header, cells))))
    if not rows:
        say(0, "no feature table (a header row starting | Subsystem | Feature |)")
        return 1

    covered, in_regression = set(), set()
    for number, row in rows:
        names = NAME.findall(row["Scenarios"])
        if not names and row["Scenarios"] != "uncovered":
            say(number, f"Scenarios is neither scenario names nor 'uncovered': {row['Scenarios']}")
        missing = [n for n in names if n not in scenarios]
        for n in missing:
            say(number, f"no scenario {n} (tools/scenarios/{n}.sh)")
        names = [n for n in names if n in scenarios]
        covered.update(names)
        want = sorted({kind(scenarios[n]) for n in names}, key=KINDS.index)
        have = [k.strip() for k in row["Kind"].split(",")] if names else []
        if names and have != want:
            say(number, f"Kind '{row['Kind']}', its scenarios are {', '.join(want)}")
        regression = NAME.findall(row["Regression"])
        for n in regression:
            if n not in names:
                say(number, f"Regression names {n}, not one of the row's scenarios")
        expected = [n for n in names if n in marked]
        if sorted(regression) != sorted(expected):
            say(number, f"Regression should be {', '.join(expected) or '–'} (the row's scenarios marked # regression)")
        in_regression.update(regression)
        if "Desk" in row and not DESK.match(row["Desk"]):
            say(number, f"Desk '{row['Desk']}' is none of ok, fixed (#N): …, risk: …, –")
        if "Game-only" in row:
            only = row["Game-only"]
            if not only or (only == "–") != (not names):
                say(number, f"Game-only '{only}': what only the game proves for a covered row, – for an uncovered one")
    for n in sorted(set(scenarios) - covered):
        say(0, f"scenario {n} covers no row")
    for n in sorted(marked - in_regression):
        say(0, f"scenario {n} is marked # regression but in no row's Regression")
    if problems:
        print(f"coverage: {problems} finding(s)", file=sys.stderr)
        return 1
    print(f"coverage: {len(rows)} features, {sum(1 for _, r in rows if NAME.search(r['Scenarios']))} covered, "
          f"{len(scenarios)} scenarios, {len(marked)} in the regression set")
    return 0


if __name__ == "__main__":
    sys.exit(main())
