#!/usr/bin/env python3
"""What a busy street costs our scripts, counted (docs/architecture/script-bench.md).

tests/scripts/Cost.reds plays rounds of a street of 150 NPCs and 100 cars in
redscript-vm, which counts what runs: bytecode instructions, array elements
copied and scanned, calls into the engine or the plugin, each by section of
the tick (TandemNative.PerfMark). The four become one number, the weight (an
instruction or an element 1, a call CALL): the same on every machine, unlike
a time. tests/scripts/cost.tsv keeps each test's weight a round, mean and
worst, and by section; a change that makes one grow by more than SHARE fails
here and says where.

Usage: tools/scripts-cost.py                 run, compare with cost.tsv
       tools/scripts-cost.py write           run, write cost.tsv again
       tools/scripts-cost.py show [N]        run, the N heaviest functions and calls
       tools/scripts-cost.py callers [FILE]  run (or read FILE), who makes each engine call, and
                                             which script function is asked by whom, by section
       tools/scripts-cost.py read FILE...    counts kept by VM_COST_OUT, side by side
"""

import os
import re
import subprocess
import sys
import tempfile
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TABLE = ROOT / "tests/scripts/cost.tsv"
SHARE = 0.10
# An engine call against an instruction: a guess, not measured in game.
CALL = 12
# Rounds that settle the scene (everyone admitted, looks said), not judged.
SETTLE = 10


def sections() -> dict[int, str]:
    text = (ROOT / "plugin/src/perf.hpp").read_text(encoding="utf-8")
    names = text.split("kTickSections[] = {", 1)[1].split("};", 1)[0]
    return dict(enumerate(re.findall(r'^\s*"([^"]+)"', names, re.M)))


def weight(w: list[int]) -> int:
    return w[0] + w[1] + w[2] + CALL * w[3]


def load(path: str) -> dict[str, list[dict]]:
    tests: dict[str, list[dict]] = {}
    steps: list[dict] = []
    for line in Path(path).read_text(encoding="utf-8").splitlines():
        kind, *f = line.split("\t")
        if kind == "t":
            steps = tests.setdefault(f[0].split(".")[-1], [])
        elif kind == "-":
            steps.append({"s": {}, "f": {}, "n": {}, "c": {}})
        elif kind in "sf":
            steps[-1][kind][f[0]] = [int(x) for x in f[1:]]
        elif kind == "n":
            steps[-1]["n"][f[0]] = int(f[1])
        elif kind == "c":
            steps[-1]["c"][(int(f[0]), f[1], f[2])] = int(f[3])
    return tests


def summary(steps: list[dict]) -> dict[str, int]:
    """"mean", "worst" and each section's mean, by weight, a round."""
    judged = steps[SETTLE:] or steps
    rounds = [sum(weight(w) for w in s["s"].values()) for s in judged]
    names = sections()
    by: dict[str, int] = defaultdict(int)
    for s in judged:
        for section, w in s["s"].items():
            by[names.get(int(section), section)] += weight(w)
    out = {"mean": sum(rounds) // len(rounds), "worst": max(rounds)}
    out.update({k: v // len(judged) for k, v in sorted(by.items(), key=lambda x: -x[1])})
    return out


def run() -> dict[str, list[dict]]:
    out = tempfile.NamedTemporaryFile(prefix="tandem-cost-", suffix=".tsv", delete=False).name
    env = os.environ | {"VM_COST_OUT": out}
    done = subprocess.run([ROOT / "tools/scripts-test.sh", "TandemVmCost"], env=env, stdout=subprocess.PIPE, text=True)
    if done.returncode:
        sys.stdout.write(done.stdout)
        os.unlink(out)
        sys.exit("scripts-cost: the cost tests did not run")
    tests = load(out)
    os.unlink(out)
    return tests


def show(steps: list[dict], top: int) -> None:
    judged = steps[SETTLE:] or steps
    functions: dict[str, list[int]] = defaultdict(lambda: [0] * 4)
    calls: dict[str, int] = defaultdict(int)
    for s in judged:
        for name, w in s["f"].items():
            functions[name] = [a + b for a, b in zip(functions[name], w)]
        for name, n in s["n"].items():
            calls[name] += n
    # (The calls a function makes, not how often it is called: `callers`.)
    print("  weight  instr copied scanned  makes  function (a round)")
    for name, w in sorted(functions.items(), key=lambda x: -weight(x[1]))[:top]:
        a = [x // len(judged) for x in w]
        print(f"{weight(a):8} {a[0]:6} {a[1]:6} {a[2]:7} {a[3]:6}  {name}")
    print("   calls  engine or plugin (a round)")
    for name, n in sorted(calls.items(), key=lambda x: -x[1])[:top]:
        print(f"{n // len(judged):8}  {name}")


def callers(steps: list[dict]) -> None:
    judged = steps[SETTLE:] or steps
    names = sections()
    edges: dict[tuple[str, str, str], float] = defaultdict(float)
    for s in judged:
        for (section, caller, callee), n in s["c"].items():
            edges[(names.get(section, str(section)), caller, callee)] += n / len(judged)
    engine = {name for s in judged for name in s["n"]}
    made: dict[tuple[str, str], dict[str, float]] = defaultdict(dict)
    for (section, caller, callee), n in edges.items():
        if callee in engine:
            made[(section, caller)][callee] = n
    print("engine or plugin calls a round: section, caller, how many, which")
    for (section, caller), which in sorted(made.items(), key=lambda x: -sum(x[1].values())):
        if (total := sum(which.values())) >= 20:
            parts = ", ".join(f"{k} {n:.0f}" for k, n in sorted(which.items(), key=lambda x: -x[1]))
            print(f"  {section:14} {caller:40} {total:6.0f}  {parts}")
    print("script functions asked, a round: function, section, by whom, how often")
    for (section, caller, callee), n in sorted(edges.items(), key=lambda x: (x[0][2], -x[1])):
        if callee not in engine and n >= 20:
            print(f"  {callee:40} {section:14} {caller:40} {n:6.0f}")


def main() -> int:
    mode = sys.argv[1] if len(sys.argv) > 1 else "check"
    if mode == "read":
        got = [(p, {t: summary(s) for t, s in load(p).items()}) for p in sys.argv[2:]]
        for test in got[0][1]:
            print(test)
            keys = list(dict.fromkeys(k for _, g in got for k in g.get(test, {})))
            for key in keys:
                values = [g.get(test, {}).get(key, 0) for _, g in got]
                first = values[0] or 1
                print(f"  {key:16}" + "".join(f"{v:10} {100 * v // first:4}%" for v in values))
        return 0
    tests = load(sys.argv[2]) if mode == "callers" and len(sys.argv) > 2 else run()
    if mode == "callers":
        for name, steps in tests.items():
            print(name)
            callers(steps)
        return 0
    if mode == "show":
        for name, steps in tests.items():
            print(name, summary(steps))
            show(steps, int(sys.argv[2]) if len(sys.argv) > 2 else 20)
        return 0
    now = {t: summary(s) for t, s in tests.items()}
    if mode == "write":
        lines = ["# tools/scripts-cost.py write: each cost test's weight a round, by section."]
        lines += [f"{t}\t{k}\t{v}" for t, s in now.items() for k, v in s.items()]
        TABLE.write_text("\n".join(lines) + "\n", encoding="utf-8")
        print(f"scripts-cost: {TABLE.relative_to(ROOT)} written")
        return 0
    before: dict[str, dict[str, int]] = defaultdict(dict)
    for line in TABLE.read_text(encoding="utf-8").splitlines():
        if line and not line.startswith("#"):
            test, key, value = line.split("\t")
            before[test][key] = int(value)
    # (A section that costs nothing any more says so by its test's mean.)
    failed = 0
    for test in before.keys() - now.keys():
        failed += 1
        print(f"{test}: in {TABLE.name}, not run: its cost is no longer watched")
    for test, s in now.items():
        for key in before.get(test, {}).keys() - s.keys():
            print(f"{test}: {key} {before[test][key]} -> not there any more")
        total = before.get(test, {}).get("mean", 0)
        for key, value in s.items():
            was = before.get(test, {}).get(key, 0)
            # (A section too small to matter in the round is not judged alone.)
            if value > was * (1 + SHARE) and value - was > total * 0.02:
                failed += 1
                print(f"{test}: {key} {was} -> {value} ({100 * (value - was) // (was or 1):+}%)")
        print(f"scripts-cost: {test}: {s['mean']} a round, worst {s['worst']} (was {total}, {before.get(test, {}).get('worst', 0)})")
    if failed:
        print(f"scripts-cost: a round grew by more than {SHARE:.0%}, or a test is gone: make it cheaper, or `write` with the reason in the commit")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
