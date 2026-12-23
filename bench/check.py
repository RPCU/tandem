#!/usr/bin/env python3
"""The bench's natives against their script declarations (CI, bench.yaml).

Each native of the library (bench/src/check.cpp's list) must have the types
scripts/tandem/*Natives.reds declares; those the library lacks are what the
script tests still stub, counted by class.

Usage: bench/check.py NATIVES.txt [--missing]   (exit 1 on a mismatch)
"""

import re
import sys
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def normal(reds: str) -> str:
    reds = re.sub(r"\s+", "", reds)
    reds = re.sub(r"w?ref<\w+>", "ref", reds)
    return reds


def declared(paths: list[Path] | None = None) -> dict[str, str]:
    """"Class.Method": "(types)->type" of every one-line native func (ours by default)."""
    out = {}
    for path in paths or sorted((ROOT / "scripts/tandem").glob("*Natives.reds")):
        owner = ""
        for line in path.read_text(encoding="utf-8").splitlines():
            if m := re.search(r"\bnative (?:abstract )?class (\w+)", line):
                owner = m.group(1)
            m = re.search(r"\bnative func (\w+)\((.*?)\)(?:\s*->\s*([\w<>, ]+))?\s*;?\s*(?://.*)?$", line)
            if not m or not owner:
                continue
            types = [p.split(":", 1)[1] for p in split(m.group(2))]
            out[f"{owner}.{m.group(1)}"] = f"({','.join(map(normal, types))})->{normal(m.group(3) or 'Void')}"
    return out


def split(params: str) -> list[str]:
    parts, depth, word = [], 0, ""
    for c in params:
        depth += (c == "<") - (c == ">")
        if c == "," and depth == 0:
            parts.append(word)
            word = ""
        else:
            word += c
    return [p for p in [*parts, word] if ":" in p]


def main() -> int:
    has = dict(l.split("\t") for l in Path(sys.argv[1]).read_text().splitlines() if "\t" in l)
    said = declared()
    bad = [f"{n}: the library {has[n]}, the script {said[n]}" for n in said if n in has and has[n] != said[n]]
    for line in bad:
        print(line)
    missing = [n for n in said if n not in has]
    if "--missing" in sys.argv:
        print("\n".join(missing))
    by = Counter(n.split(".")[0] for n in missing)
    print(f"bench: {len(said) - len(missing)} of {len(said)} natives are the plugin's own; "
          f"{len(missing)} stay stubs ({', '.join(f'{c} {n}' for c, n in by.most_common())})")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
