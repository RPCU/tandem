#!/usr/bin/env python3
"""Refuses a script function too long for the script VM.

A function grown past a size the VM takes dies at run time, not at compile
time: TandemSystem.RunCommand crashed every game at the next command that
ran through it, an access violation inside the VM (2026-11-22, eight
branches more than the day before; 2026-11-29 at 103 else-if branches and
875 lines, Cyberpunk2077.exe+0x27aa6f right after "test choice"). 98
branches and 838 lines ran (2026-11-28). The limits below keep every
function well under that; split one that passes them (a command function of
its own, as TandemRideCommands.MoreCommand). Run by `task scripts:check` and
CI. Usage: tools/scripts-size.py [DIR] [--list]
"""
import re
import sys
from pathlib import Path

MAX_BRANCHES = 85
MAX_LINES = 800

FUNC = re.compile(r"^\s*(?:public |private |protected |final |static |native |cb |@\w+\s+)*func\s+(\w+)\s*\(")


def functions(path):
    lines = path.read_text(encoding="utf-8", errors="replace").split("\n")
    cls = ""
    i = 0
    while i < len(lines):
        line = lines[i]
        m = re.match(r"^(?:public |private |abstract |final |native )*class\s+(\w+)", line)
        if m:
            cls = m.group(1)
        f = FUNC.match(line)
        if f and "{" in line:
            depth = 0
            start = i
            branches = 0
            while i < len(lines):
                text = re.sub(r'"(?:\\.|[^"\\])*"', '""', lines[i])
                text = text.split("//", 1)[0]
                if "else if" in text:
                    branches += 1
                depth += text.count("{") - text.count("}")
                if depth <= 0 and i > start:
                    break
                i += 1
            yield f"{cls}.{f.group(1)}" if cls else f.group(1), path.name, start + 1, i - start + 1, branches
        i += 1


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    root = Path(args[0]) if args else Path(__file__).resolve().parent.parent / "scripts" / "tandem"
    found = []
    for path in sorted(root.glob("*.reds")):
        found.extend(functions(path))
    if "--list" in sys.argv:
        for name, file, line, length, branches in sorted(found, key=lambda f: -f[3])[:15]:
            print(f"{length:5d} lines {branches:4d} branches  {name} ({file}:{line})")
    bad = [f for f in found if f[3] > MAX_LINES or f[4] > MAX_BRANCHES]
    for name, file, line, length, branches in bad:
        print(f"scripts: {name} ({file}:{line}) is {length} lines, {branches} else-if branches: over "
              f"{MAX_LINES} lines or {MAX_BRANCHES} branches the script VM dies at run time; split it "
              f"(a command function of its own)", file=sys.stderr)
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
