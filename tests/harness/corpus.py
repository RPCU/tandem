#!/usr/bin/env python3
"""Real log lines, for the fake game's stories (tests/harness/learn.py).

  corpus.py build OUT LOG...   every kind of line these game logs hold (four
                               examples each at most), what each test query
                               answered and what each command brought, scrubbed

A story keeps the lines it needs: the corpus itself stays out of git.
"""

import collections
import pickle
import re
import sys

STAMP = re.compile(r"^\[[-0-9]+ ([0-9]+):([0-9]+):([0-9.]+)\] \[[a-z ]+\] \[ *[0-9]+\] \[tandem\] ")
NUMBER = re.compile(r"0x[0-9a-f]+|[0-9a-f]{16}|-?[0-9]+(?:\.[0-9]+)?")
ADDRESS = re.compile(r"\b(?!(?:127\.0\.0\.1|192\.0\.2\.)\b)(?:[0-9]{1,3}\.){3}[0-9]{1,3}(?=:[0-9]|\b)")
PRIVATE = re.compile(r"/home/[a-z0-9_.-]+|[\w.+-]+@[\w-]+\.[\w.]+", re.I)
# A game that goes wrong: never part of a healthy story by itself.
BAD = re.compile(
    r"watchdog: game thread|ran beside the script tick|hooks beside the script tick|restore mismatch"
    r"|stays locked|not as before|test reset: failed|redscript|referee:|test query: unknown|death screen"
)


def scrub(line):
    """No address and nothing personal: the repository is public (AGENTS.md)."""
    def address(m):
        # (A version, 3.0.88.6518, is no address: four numbers under 256 are.)
        return "192.0.2.7" if all(int(n) < 256 for n in m.group(0).split(".")) else m.group(0)

    return PRIVATE.sub("~", ADDRESS.sub(address, line))


def build(out, paths):
    lines = collections.defaultdict(list)
    queries = collections.defaultdict(lambda: collections.defaultdict(list))
    answers = collections.defaultdict(list)
    for path in paths:
        parts = path.split("/")
        name = re.sub(r"-[0-9]{6}(-on-\w+)?$", "", parts[-2]) if "scenarios" in parts else ""
        block, begun = None, 0.0
        with open(path, errors="replace") as f:
            for raw in f:
                m = STAMP.match(raw)
                if not m:
                    continue
                text = scrub(raw[m.end():].rstrip("\r\n"))
                at = int(m.group(1)) * 3600 + int(m.group(2)) * 60 + float(m.group(3))
                if text.startswith("command: "):
                    block, begun = [], at
                    answers[text[9:]].append((name, block))
                    if len(answers[text[9:]]) > 6:
                        del answers[text[9:]][0]
                    continue
                q = re.match(r"\[script\] test query: (.+?) = (.*)$", text)
                if q:
                    values = queries[q.group(1)][name]
                    if len(values) < 20:
                        values.append(q.group(2))
                if BAD.search(text):
                    continue
                if block is not None:
                    if at - begun < 0.05 and len(block) < 400:
                        block.append(text)
                    else:
                        block = None
                kept = lines[NUMBER.sub("#", text)[:200]]
                if len(kept) < 4 and (name, text) not in kept:
                    kept.append((name, text))
    flat = [item for kept in lines.values() for item in kept]
    with open(out, "wb") as f:
        pickle.dump({"lines": flat, "queries": {k: dict(v) for k, v in queries.items()}, "answers": dict(answers)}, f)
    print(f"{len(paths)} logs: {len(lines)} kinds of line, {len(flat)} kept, {len(queries)} queries, {len(answers)} commands")


if __name__ == "__main__":
    if len(sys.argv) < 4 or sys.argv[1] != "build":
        sys.exit(__doc__)
    build(sys.argv[2], sys.argv[3:])
