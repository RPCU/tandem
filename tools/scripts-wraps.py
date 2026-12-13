#!/usr/bin/env python3
"""The vanilla methods our scripts wrap, each as it was read (task wraps:check).

A `@wrapMethod` or `@replaceMethod` is written against one body of the
game's method: what it calls, in which order, what it returns. A game patch
that changes that body compiles as before and may break the wrap's
assumption in silence. `tools/scripts-wraps.known` keeps, for every wrap in
scripts/tandem, a digest of the vanilla method's body (every overload of
that name in that class) at the game version it was read at.

Always (CI, no game data): every wrap has its row, no row is left without a
wrap. With the game's scripts as text (tools/scripts-decompile.sh:
~/.cache/tandem/ref/gamescripts/game/final.reds, or --game FILE): each
wrapped method exists there and its digest is the table's; one that differs
is listed: read it again beside our wrap, then `write`.

Usage: tools/scripts-wraps.py                 the check
       tools/scripts-wraps.py --list          each wrap, its file, its digest
       tools/scripts-wraps.py write           the table again, from the game's scripts
Options: --game FILE (the decompiled scripts), --scripts DIR (ours).
"""

import argparse
import hashlib
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
KNOWN = os.path.join(ROOT, "tools", "scripts-wraps.known")
GAME = os.path.join(
    os.environ.get("XDG_CACHE_HOME", os.path.expanduser("~/.cache")),
    "tandem/ref/gamescripts/game/final.reds",
)
WRAP = re.compile(r"^@(wrapMethod|replaceMethod)\((\w+)\)")
FUNC = re.compile(r"\bfunc (\w+)\(")
CLASS = re.compile(r"^(?:[a-z]+ )*(?:class|struct) (\w+)")
METHOD = re.compile(r"^  (?:[a-z]+ )*func (\w+)\(")


def wraps(scripts):
    """{Class.Method: [file:line, ...]} of every wrap in our scripts."""
    out = {}
    for name in sorted(os.listdir(scripts)):
        if not name.endswith(".reds"):
            continue
        lines = open(os.path.join(scripts, name), encoding="utf-8").read().split("\n")
        for i, line in enumerate(lines):
            m = WRAP.match(line)
            if not m:
                continue
            # The declaration is the next line that names a function.
            for j in range(i + 1, min(i + 6, len(lines))):
                f = FUNC.search(lines[j])
                if f:
                    out.setdefault(f"{m.group(2)}.{f.group(1)}", []).append(f"{name}:{i + 1}")
                    break
            else:
                sys.exit(f"wraps:check: {name}:{i + 1}: a wrap with no function under it")
    return out


def vanilla(path):
    """{Class.Method: digest} of every method of the game's scripts."""
    bodies = {}
    cls = None
    cur = None
    buf = []
    for line in open(path, encoding="utf-8", errors="replace"):
        if cur is None:
            m = CLASS.match(line)
            if m:
                cls = m.group(1)
                continue
            if line.startswith("}"):
                cls = None
                continue
            m = METHOD.match(line) if cls else None
            if m:
                cur = f"{cls}.{m.group(1)}"
                buf = [line]
                if line.rstrip().endswith(";"):  # a native: its declaration is all
                    bodies.setdefault(cur, []).append("".join(buf))
                    cur = None
        else:
            buf.append(line)
            if line.startswith("  }"):
                bodies.setdefault(cur, []).append("".join(buf))
                cur = None
    return {
        key: hashlib.sha1("\n".join(sorted(texts)).encode()).hexdigest()[:12]
        for key, texts in bodies.items()
    }


def version(path):
    """The game version the decompiled file is of: its name's, else unknown."""
    m = re.search(r"final-([0-9.]+)\.reds$", os.path.realpath(path))
    return m.group(1) if m else os.environ.get("TANDEM_GAME_VERSION", "?")


def read_known():
    rows = {}
    if not os.path.exists(KNOWN):
        return rows
    for line in open(KNOWN, encoding="utf-8"):
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        key, digest, ver = line.split()
        rows[key] = (digest, ver)
    return rows


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("command", nargs="?", default="check", choices=["check", "write"])
    parser.add_argument("--game", default=GAME)
    parser.add_argument("--scripts", default=os.path.join(ROOT, "scripts", "tandem"))
    parser.add_argument("--list", action="store_true")
    parser.add_argument("--version", help="the game version written beside new digests")
    args = parser.parse_args()

    ours = wraps(args.scripts)
    known = read_known()
    game = vanilla(args.game) if os.path.exists(args.game) else None

    if args.command == "write":
        if game is None:
            sys.exit(f"wraps:check: no game scripts at {args.game} (tools/scripts-decompile.sh)")
        ver = args.version or version(args.game)
        missing = [key for key in ours if key not in game]
        if missing:
            sys.exit("wraps:check: not in the game's scripts: " + ", ".join(sorted(missing)))
        with open(KNOWN, "w", encoding="utf-8") as out:
            out.write(
                "# The vanilla methods scripts/tandem wraps, each with the digest of its body as\n"
                "# it was read and the game version (tools/scripts-wraps.py; task wraps:check).\n"
                "# A row that changes: read the game's method again beside our wrap first.\n"
            )
            for key in sorted(ours):
                # A digest that did not change keeps the version it was read at.
                kept = known.get(key)
                at = kept[1] if kept and kept[0] == game[key] else ver
                out.write(f"{key} {game[key]} {at}\n")
        print(f"wraps:check: wrote {len(ours)} wrapped methods ({ver})")
        return 0

    problems = []
    for key in sorted(ours):
        if key not in known:
            problems.append(f"{ours[key][0]}: {key} is wrapped and not in scripts-wraps.known: "
                            "read the game's method, then tools/scripts-wraps.py write")
    for key in sorted(known):
        if key not in ours:
            problems.append(f"scripts-wraps.known: {key} is no longer wrapped: "
                            "tools/scripts-wraps.py write")
    changed = 0
    if game is not None:
        for key in sorted(ours):
            if key not in known:
                continue
            if key not in game:
                problems.append(f"{ours[key][0]}: {key} is not in the game's scripts any more")
            elif game[key] != known[key][0]:
                changed += 1
                problems.append(
                    f"{ours[key][0]}: the game's {key} changed since {known[key][1]} "
                    f"({known[key][0]} -> {game[key]}): read it beside our wrap, then "
                    "tools/scripts-wraps.py write"
                )
    if args.list:
        for key in sorted(ours):
            digest, ver = known.get(key, ("?", "?"))
            print(f"{key} {digest} {ver} {' '.join(ours[key])}")
    for problem in problems:
        print(f"wraps:check: {problem}", file=sys.stderr)
    if problems:
        return 1
    how = "compared with the game's scripts" if game is not None else "the game's scripts not here: rows only"
    print(f"wraps:check: ok, {len(ours)} wrapped methods ({how})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
