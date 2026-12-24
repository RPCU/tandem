#!/usr/bin/env python3
"""A call that drops the `ref` its function makes from a `wref` (scripts:check).

A function that returns a ref but gives a wref (`return this.m_car;`, a cast
of one, the answer of another such function) compiles to WeakRefToRef under
the Return. Called as a plain statement, the VM gives it nowhere to put the
answer, and WeakRefToRef writes to it all the same: a write to address 8, the
game gone (research re.md §13.481; asked of the 2.51 exe outside the game).
A function that returns a real ref may be dropped. Put the answer in a local:

    let slots = TandemPartyHud.CarSlots(entry, car, now);

Reads redscript's own decompile of the compiled bundle (`redscript-cli
decompile -m code -v`) for the functions, the game's and other mods' too, and
our scripts for the calls. A call through `this`, `super` or a class's name is
matched to that class and its bases; through anything else, by name alone.

Usage: scripts-droppedref.py DECOMPILED.reds OUR_SCRIPTS_DIR...
"""

import re
import sys
from pathlib import Path

CLASS = re.compile(r"^(?:\w+ )*(?:class|struct) (\w+)(?: extends (\w+))?")
FUNC = re.compile(r"^\s*(?:\w+ )*func (?:(\w+)::)?([\w$]+)\(.*\)\s*->\s*ref<")
WORDS = re.compile(r"\s*(?:let|return|if|else|while|for|switch|case|break|continue|default|public|private|protected|func|@)\b")
CONVERTED = re.compile(r"^\s*return\s+\(*\s*WeakRefToRef\(")
HANDED_ON = re.compile(r"^\s*return\s+(?:(\w+)\.)?(\w+)\([^;]*\);\s*$")


def returned(lines):
    """({(class or "", function)} whose answer is a converted wref, bases)."""
    direct, handed, bases = set(), {}, {}
    cls, func = "", None
    for line in lines:
        if m := CLASS.match(line):
            cls = m[1]
            if m[2]:
                bases[cls] = m[2]
            func = None
            continue
        if line.startswith("}"):
            cls, func = "", None
            continue
        if re.match(r"^\s*(?:\w+ )*func ", line):
            m = FUNC.match(line)
            func = (m[1] or cls, m[2]) if m else None
            continue
        if not func:
            continue
        if CONVERTED.match(line):
            direct.add(func)
        elif m := HANDED_ON.match(line):
            owner = func[0] if m[1] in (None, "this") else m[1]
            handed.setdefault(func, set()).add((owner, m[2]))
    grown = True
    while grown:
        grown = False
        for f, to in handed.items():
            if f not in direct and any(t in direct for t in to):
                direct.add(f)
                grown = True
    return direct, bases


def strip(text: str) -> str:
    """The code without comments and literals, same offsets and lines."""
    pattern = r'//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\\n])*"'
    return re.sub(pattern, lambda m: re.sub(r"[^\n]", " ", m[0]), text, flags=re.S)


def dropped(code: str):
    """(offset, receiver or "", name) of each call that stands as a statement."""
    depth = start = 0
    for i, ch in enumerate(code):
        if ch in "([":
            depth += 1
        elif ch in ")]":
            depth -= 1
        elif ch in "{};" and depth == 0:
            words, at = code[start:i], start
            start = i + 1
            if ch != ";" or not words.rstrip().endswith(")") or WORDS.match(words):
                continue
            nested = opened = 0
            assigns = False
            for k, c in enumerate(words):
                if c in "([":
                    if nested == 0:
                        opened = k
                    nested += 1
                elif c in ")]":
                    nested -= 1
                elif c == "=" and nested == 0:
                    assigns = True
            if assigns:
                continue
            if m := re.search(r"(?:([\w)\]]+)\s*\.\s*)?(\w+)\s*$", words[:opened]):
                yield at + len(words) - len(words.lstrip()), m[1] or "", m[2]


def main() -> int:
    if len(sys.argv) < 3:
        sys.exit(__doc__.split("Usage: ")[1])
    with open(sys.argv[1], encoding="utf-8", errors="replace") as f:
        direct, bases = returned(f)
    if not direct:
        sys.exit("scripts-droppedref: no function read from the decompile: its form changed?")
    names = {}
    for owner, name in direct:
        names.setdefault(name, set()).add(owner)
    failed = 0
    for path in sorted(p for d in sys.argv[2:] for p in Path(d).glob("*.reds")):
        code = strip(path.read_text())
        classes = [(m.start(), m[1]) for m in re.finditer(r"^(?:\w+ )*class (\w+)", code, re.M)]
        classes += [(m.start(), m[1]) for m in re.finditer(r"^@(?:add|wrap|replace)Method\((\w+)\)", code, re.M)]
        classes.sort()
        for at, receiver, name in dropped(code):
            if name not in names:
                continue
            own = next((c for s, c in reversed(classes) if s <= at), "")
            owner = own if receiver in ("this", "super") else receiver
            if receiver in ("this", "super") or receiver[:1].isupper():
                chain = []
                while owner and owner not in chain:
                    chain.append(owner)
                    owner = bases.get(owner, "")
                if not names[name] & set(chain):
                    continue
            line = code.count("\n", 0, at) + 1
            who = ", ".join(sorted(o or "a global function" for o in names[name]))
            print(f"{path}:{line}: {name} ({who}) returns a wref as a ref: its answer dropped crashes the game; "
                  "put it in a local", file=sys.stderr)  # fmt: skip
            failed += 1
    if not failed:
        print(f"scripts-droppedref: ok ({len(direct)} functions return a wref as a ref, none dropped)")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
