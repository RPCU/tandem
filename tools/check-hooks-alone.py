#!/usr/bin/env python3
"""Every hook of the plugin in the engine says what it does while nobody plays
with us: the player's own game is the game's own (docs/architecture/session.md,
"Solo is vanilla"). tools/scripts-solo.py watches our scripts and natives;
a hook runs by itself, so its author says it, in the comment above the function
the engine calls (or above the Attach, where that takes one from a list):

  // alone: nothing: WHY it passes through without a session
  // alone: guards: WHICH crash of the game's it leaves out
  // alone: acts: WHAT differs, and why it must
  // alone: as NAME

Usage: tools/check-hooks-alone.py [--list]
"""

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SOURCES = ROOT / "plugin/src"
KINDS = r"(nothing|guards|acts|as)\b"


def comment_above(lines, at):
    """The comment that ends right above line `at`, as one text."""
    out = []
    while at > 0 and lines[at - 1].lstrip().startswith("//"):
        at -= 1
        out.insert(0, lines[at].strip()[2:].strip())
    return " ".join(out)


def word(comment):
    m = re.search(r"\balone: (.*)", comment)
    return m[1] if m and re.match(KINDS, m[1]) else ""


def hooks(path):
    """(line, what is hooked, its word) of each hook set in a file."""
    text = path.read_text(encoding="utf-8")
    lines = text.splitlines()
    for m in re.finditer(r"(?:hooking|gameStates)\s*->\s*(?:Attach|Add)\s*\(", text):
        depth, end = 1, m.end()
        while depth and end < len(text):
            depth += {"(": 1, ")": -1}.get(text[end], 0)
            end += 1
        call = text[m.end() : end]
        line = text[: m.start()].count("\n")
        named = [n for n in re.findall(r"&(\w+)", call.split("reinterpret_cast<void **>")[0]) if not n.startswith("g_")]
        if named:
            name = named[-1]
            at = next((i for i, l in enumerate(lines) if re.match(rf"(?!\s)(?!.*;\s*$)[^/]*\b{name}\(", l)), None)
            if at is None:
                yield line + 1, name, ""
                continue
            # (A definition may begin a line above its name: its return type.)
            while at > 0 and lines[at - 1].strip() and not re.match(r"\s*(//|\}|#)", lines[at - 1]) and not lines[at - 1].rstrip().endswith((";", "{")):
                at -= 1
            yield at + 1, name, word(comment_above(lines, at))
        else:
            # From a list: the comment above the statement, or above its loop.
            at, found = line, ""
            for back in range(0, 4):
                found = word(comment_above(lines, line - back))
                if found:
                    break
            yield at + 1, re.sub(r"\s+", " ", call.split(",")[2] if call.count(",") > 1 else call).strip(), found


def main(argv):
    missing = count = 0
    for path in sorted(SOURCES.rglob("*.cpp")):
        for line, name, said in hooks(path):
            count += 1
            where = f"{path.relative_to(ROOT)}:{line}: {name}"
            if not said:
                missing += 1
                print(f"hooks alone: {where}: no `// alone: nothing|guards|acts|as ...` above it")
            elif "--list" in argv:
                print(f"{where}: {said}")
    if missing:
        return 1
    print(f"hooks alone: ok: each of {count} hooks says what it does without a session")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
