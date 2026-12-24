#!/usr/bin/env python3
"""The core tests' verdicts on two clocks, case by case.

  tools/ci-verdicts.py SIMULATED.log REAL.log...

The logs are tandem-tests' own (--duration=true), the second clock's in any
number of slices. Prints one line per case whose verdict differs or that ran
on one clock only, and fails when there is any, or a red one, or two cases of
one name (they would count as one).
"""

import re
import sys


def verdicts(paths, twice=None):
    out = {}
    for path in paths:
        case, red = None, False
        for line in open(path, errors="replace"):
            if line.startswith("TEST CASE:"):
                case, red = line[10:].strip(), False
            elif "ERROR: " in line or "CRASHED" in line:
                red = True
            elif case and re.match(r"[0-9.]+ s: ", line):
                if case in out and twice is not None:
                    twice.add(case)
                out[case] = "red" if red or out.get(case) == "red" else "green"
                case = None
    return out


def test():
    import os
    import tempfile

    with tempfile.TemporaryDirectory() as folder:
        paths = []
        for n, text in enumerate(("TEST CASE:  a\n\n0.1 s: a\nTEST CASE:  b\nx.cpp:1: ERROR: CHECK( x )\n0.1 s: b\n", "TEST CASE:  b\n0.1 s: b\nTEST CASE:  c\n0.1 s: c\n")):
            paths.append(os.path.join(folder, str(n)))
            open(paths[-1], "w").write(text)
        assert verdicts(paths[:1]) == {"a": "green", "b": "red"}
        assert verdicts(paths[1:]) == {"b": "green", "c": "green"}
        twice = set()
        assert verdicts(paths, twice)["b"] == "red" and twice == {"b"}
    print("ci-verdicts: ok")


def main():
    if sys.argv[1:] == ["--test"]:
        return test()
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    twice = set()
    simulated, real = verdicts(sys.argv[1:2], twice), verdicts(sys.argv[2:], twice)
    both = simulated.keys() & real.keys()
    news = [case for case in sorted(simulated.keys() | real.keys()) if simulated.get(case) != real.get(case)]
    print(f"{len(simulated)} cases on simulated time ({sum(v == 'red' for v in simulated.values())} red), {len(real)} on the machine's clock ({sum(v == 'red' for v in real.values())} red), {len(both)} on both, {len(news)} differ")
    for case in news:
        print(f"DIFFERS: simulated {simulated.get(case, 'not run')}, real {real.get(case, 'not run')}: {case}")
    for case in sorted(twice):
        print(f"TWO CASES OF ONE NAME, counted as one: {case}")
    return 1 if news or twice or not both or "red" in (*simulated.values(), *real.values()) else 0


if __name__ == "__main__":
    sys.exit(main())
