#!/usr/bin/env python3
"""Fail on an item looked up by an id made again from its record and seed.

A unique item's id (a weapon, a garment, a mod) gets the next value of a
running number each time ItemID.CreateFromSeedWithOffset makes one, and the
game's == and its inventory compare that number: an id made again is no item
anybody holds (docs/research/engine/loot.md §13.482). A trade settled at a
return never found the weapon it was to give (2026-12-24). Refused in
scripts/tandem: such an id (or one of a function of ours that returns one, or
a local holding one) in HasItem, GetItemQuantity, GetItemData, RemoveItem or
an ==, unless the same function gave that very id first (GiveItem). Look the
item up by its record and seed in GetItemList, and use its own id.

ItemID.FromTDBID is the same for a unique record (a random seed), and right
for a stack; which a record is, only TweakDB says: not judged here.

Usage: tools/scripts-madeid.py [DIR]   (exit 1 on such a look-up)
"""

import importlib.util
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location("temporaries", ROOT / "tools/scripts-temporaries.py")
temporaries = importlib.util.module_from_spec(spec)
spec.loader.exec_module(temporaries)

FUNC = re.compile(r"\bfunc\s+(\w+)\s*\([^{;]*?\{")
BRACE = re.compile(r"[{}]")
MAKER = "CreateFromSeedWithOffset"
LOOKUP = re.compile(r"\b(HasItem|GetItemQuantity|GetItemData|RemoveItem|GiveItem)\s*\(")
ASSIGNED = re.compile(r"\b(\w+)\s*=(?!=)\s*([^;]+);")


def bodies(code: str):
    """(name, where its body starts, the body) of each function."""
    for match in FUNC.finditer(code):
        depth = 1
        for brace in BRACE.finditer(code, match.end()):
            depth += 1 if brace.group() == "{" else -1
            if not depth:
                yield match.group(1), match.end(), code[match.end() : brace.start()]
                break


def makers(functions: list[tuple]) -> set[str]:
    """CreateFromSeedWithOffset, and each function that returns what one made."""
    found = {MAKER}
    while True:
        calls = re.compile(r"\b(?:" + "|".join(found) + r")\s*\(")
        more = set()
        for name, _, body in functions:
            if not calls.search(body):
                continue
            held = {m.group(1) for m in ASSIGNED.finditer(body) if called(m.group(2), calls)}
            for said in re.findall(r"\breturn\s+([^;]+);", body):
                if called(said, calls) or said.strip() in held:
                    more.add(name)
        if more <= found:
            return found
        found |= more


def called(text: str, calls: re.Pattern) -> str:
    """`text` from its maker's call on, when the call's result is its value
    (`a ? Make(b) : c` too, not `GetRngSeed(Make(b))`)."""
    for match in calls.finditer(text):
        before = text[: match.start()]
        if before.count("(") == before.count(")"):
            return text[match.start() :]
    return ""


def judge(functions: list[tuple], made: set[str]):
    calls = re.compile(r"\b(?:" + "|".join(made) + r")\s*\(")
    for name, start, body in functions:
        if name in made or not calls.search(body):
            continue
        events = [(m.end(), "set", m.group(1), bool(called(m.group(2), calls))) for m in ASSIGNED.finditer(body)]
        for match in LOOKUP.finditer(body):
            for text in temporaries.arguments(body, match.end() - 1):
                events.append((match.start(), match.group(1), text.strip(), bool(called(text, calls))))
        for match in re.finditer(r"(?<![\w.])(\w+)\s*==\s*(\w+)(?![\w.(])", body):
            events += [(match.start(), "==", side, False) for side in match.groups()]
        held, given = set(), set()
        for at, what, text, makes in sorted(events, key=lambda e: e[0]):
            if what == "set":
                (held.add if makes else held.discard)(text)
                given.discard(text)
            elif what == "GiveItem":
                given.add(text)
            elif makes or (text in held and text not in given):
                yield start + at, name, what


def main() -> int:
    folder = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "scripts/tandem"
    codes = {path: temporaries.strip(path.read_text()) for path in sorted(folder.glob("*.reds"))}
    functions = {path: list(bodies(code)) for path, code in codes.items()}
    made = makers([one for all_ in functions.values() for one in all_])
    found = 0
    for path, code in codes.items():
        for at, name, what in judge(functions[path], made):
            found += 1
            print(f"{path.name}:{code.count(chr(10), 0, at) + 1}: {name}: {what} asks with an item id made again from "
                  "its record and seed: no item held has it (look it up in GetItemList)", file=sys.stderr)  # fmt: skip
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
