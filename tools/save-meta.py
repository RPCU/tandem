#!/usr/bin/env python3
"""V's level and the game's version of a save, from its metadata.*.json:

    python3 -I tools/save-meta.py SAVE-FOLDER

prints "LEVEL VERSION" ("?" for what it does not say) and nothing else of the
file: a manifest carries no more. A file that is not that JSON says "? ?".
"""
import json
import pathlib
import re
import sys


def values(node, key):
    if isinstance(node, dict):
        for name, value in node.items():
            if name == key:
                yield value
            yield from values(value, key)
    elif isinstance(node, list):
        for value in node:
            yield from values(value, key)


def meta(folder):
    level = version = "?"
    for path in sorted(pathlib.Path(folder).glob("metadata.*.json")):
        try:
            data = json.loads(path.read_text(encoding="utf-8", errors="replace"))
        except (ValueError, RecursionError):
            continue
        for value in values(data, "level"):
            if isinstance(value, (int, float)) and not isinstance(value, bool):
                level = str(int(value))
        for value in values(data, "gameVersion"):
            if re.fullmatch(r"[0-9][0-9A-Za-z._]{0,15}", str(value)):
                version = str(value)
    return level, version


if __name__ == "__main__":
    print(*meta(sys.argv[1]))
