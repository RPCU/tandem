#!/usr/bin/env python3
"""A conditional with a `null` branch that writes into a wref (scripts:check).

redscript 0.5.32 compiles `c ? w : null`, where `w` is a wref, without the
RefToWeakRef it puts around a plain `null` assigned to a wref: the VM's Null
opcode then writes into the wref's slot as into a strong handle and releases
the slot's old value as a strong reference. The object it pointed to loses a
strong reference it never had: once its count reaches 0 it is destroyed while
its owner still holds it, and the owner's next use calls through freed memory
(JournalManager.GetEntry on a dead journal entry, the DEP at 0x300000004 of
2026-12-20: research re.md §13.406). Harmless only when the slot was empty;
in a loop, a field or a returned value it never is for long.

Reads redscript's own decompile of the compiled bundle (`redscript-cli
decompile -m code -v`, which shows every implicit conversion) and refuses,
in our code, such a conditional assigned to a wref local, field or returned
from a function that returns a wref. Write the if instead:

    let entry: wref<JournalEntry> = null;
    if marker != 0u {
      entry = journal.GetEntry(marker);
    }

Usage: scripts-wrefnull.py DECOMPILED.reds [OUR_SCRIPTS_DIR]
"""

import re
import sys
from pathlib import Path


def ours(src: Path):
    """Our classes are Tandem*; our methods of the game's classes are the
    ones our scripts add, wrap or replace."""
    methods = set()
    for path in sorted(src.glob("*.reds")):
        text = path.read_text()
        for m in re.finditer(r"@(?:add|wrap|replace)Method\((\w+)\)\s*(?:\w+\s+)*func\s+(\w+)", text):
            methods.add((m.group(1), m.group(2)))
    return methods


def check(decompiled: Path, methods):
    hits = []
    cls = func = None
    ret = ""
    fields: dict[str, dict[str, str]] = {}
    local: dict[str, str] = {}
    for number, line in enumerate(decompiled.read_text().split("\n"), 1):
        m = re.match(r"^(?:\w+ )*(?:class|struct) (\w+)", line)
        if m:
            cls = m.group(1)
            fields.setdefault(cls, {})
            continue
        if re.match(r"^(?:\w+ )*func ", line):
            cls = None  # a global function
        m = re.match(r"^  (?:\w+ )*let (\w+): (.+);$", line)
        if m and cls:
            fields[cls][m.group(1)] = m.group(2)
            continue
        m = re.match(r"^(?:  )?(?:\w+ )*func (\w+)\((.*)\)(?: -> (.+?))? \{$", line)
        if m:
            func, ret, local = m.group(1), m.group(3) or "", {}
            for name, kind in re.findall(r"(\w+): ([^,]+)", m.group(2)):
                local[name] = kind
            continue
        m = re.match(r"^\s+let (\S+): ([^=]+);$", line)
        if m and func:
            local[m.group(1)] = m.group(2)
            continue
        s = line.strip()
        m = re.match(r"^let (\S+): ([^=]+?) = (.*)$", s)
        if m:
            local[m.group(1)] = m.group(2)
            s = f"{m.group(1)} = {m.group(3)}"
        if " ? " not in s or not (s.endswith(": null;") or " ? null : " in s):
            continue
        mine = (cls or "").startswith("Tandem") or (not cls and (func or "").startswith("Tandem"))
        if not mine and (cls, func) not in methods:
            continue
        if s.startswith("return "):
            dest, rhs, kind = "return", s[len("return ") : -1], ret
        else:
            m = re.match(r"^([\w$.]+) = (.*);$", s)
            if not m:
                continue
            dest, rhs = m.group(1), m.group(2)
            if dest.startswith("this."):
                kind = fields.get(cls or "", {}).get(dest[len("this.") :], "")
            else:
                kind = local.get(dest, "")
        if rhs.startswith("RefToWeakRef(") or not kind.startswith("wref<"):
            continue
        name = re.sub(r"\$local\$\d+$", "", dest)
        hits.append(f"{cls + '.' if cls else ''}{func}: {name} ({kind}) = {rhs}")
    return hits


def main() -> int:
    decompiled = Path(sys.argv[1])
    src = Path(sys.argv[2] if len(sys.argv) > 2 else Path(__file__).parent.parent / "scripts/tandem")
    hits = check(decompiled, ours(src))
    for hit in hits:
        print(f"scripts-wrefnull: {hit}", file=sys.stderr)
    if hits:
        print(
            f"scripts-wrefnull: {len(hits)} conditional(s) with a null branch written into a wref: "
            "the VM releases the wref's old object as a strong reference (re.md §13.406); "
            "write the if (`let x: wref<T> = null; if c { x = ...; }`)",
            file=sys.stderr,
        )
        return 1
    print("scripts-wrefnull: ok")
    return 0


if __name__ == "__main__":
    sys.exit(main())
