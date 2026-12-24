#!/usr/bin/env python3
"""The core tests' verdicts on two clocks, case by case.

  tools/ci-verdicts.py SIMULATED.log REAL.log...
  tools/ci-verdicts.py --failed LOG...    each red case, a line: where it is,
                                          its name, how many checks failed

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


def failed(paths):
    out = []
    for path in paths:
        where = before = name = None
        errors = 0

        def end(how=""):
            if name is not None and (errors or how):
                out.append(f"FAILED {where} {name}: {errors} check(s) or errors{how}")

        for line in open(path, errors="replace"):
            if line.startswith("TEST CASE:"):
                if before != where or name != line[10:].strip():
                    end(", it did not end")
                    errors = 0
                where, name = before, line[10:].strip()
            elif "ERROR: " in line or "CRASHED" in line:
                errors += 1
            elif name is not None and re.match(r"[0-9.]+ s: ", line):
                end()
                name, errors = None, 0
            elif re.match(r"\S+\.cpp:\d+:$", line.strip()):
                before = re.sub(r"^(\.\./)+", "", line.strip()[:-1])
        end(", it did not end")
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
        log = os.path.join(folder, "log")
        head = "=====\n../../tests/a_test.cpp:7:\nTEST CASE:  "
        again = head + "two\n  a part\n\n"  # doctest says a case's head again for each part that fails
        open(log, "w").write(f"{head}one\n\n0.1 s: one\n{again}a.cpp:8: ERROR: CHECK( x )\n{again}a.cpp:9: ERROR: CHECK( y )\n0.1 s: two\n{head}three\n")
        assert failed([log]) == ["FAILED tests/a_test.cpp:7 two: 2 check(s) or errors", "FAILED tests/a_test.cpp:7 three: 0 check(s) or errors, it did not end"], failed([log])
    print("ci-verdicts: ok")


def main():
    if sys.argv[1:] == ["--test"]:
        return test()
    if sys.argv[1:2] == ["--failed"]:
        print("\n".join(failed(sys.argv[2:])))
        return 0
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
