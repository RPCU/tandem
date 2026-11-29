#!/usr/bin/env python3
"""Where the scripts' decision logic lives, and the rule that keeps new logic in core.

Redscript runs only inside the game: a rule written there (who owns, when to
hide or show, which phase, which target, what to send) is tested only by a
scenario on one or two full games. A rule in core/ is a doctest on Linux
(docs/architecture/testing.md, "Testing without the game"). This tool reads
every function of scripts/tandem (tools/scripts-threads.py's parser) and
counts, in each:

- decisions: the branch points of its body (if, else if, case, ?:, &&, ||,
  while), less the guards (an `if` whose condition is only IsDefined,
  TandemNative.IsStarted or their negations) and what only shapes a log line
  (the arguments of TandemNative.Log*, Fallback and State calls);
- engine calls: a call into the game (a method of a game class, a game
  function, a static of a game class) that is not a pure helper (Array*,
  Str*, math, TDBID.*, Vector4.*...);
- native calls: a call into our plugin (a `native class` of scripts/tandem:
  a core rule, the session, or the engine through the plugin).

A function is then:

- rule: decisions and no engine call (its callees' included): logic that
  could be a core function as is;
- mixed: decisions and engine calls (3 decisions or more): a rule tangled
  with the reads and writes it decides on (split it: the reads gathered into
  plain values, the rule in core, the writes after);
- adapter: engine calls and fewer than 3 decisions;
- test: a test command, a query, a report (Command, Query, Report...), the
  test files (Test*.reds, *Test.reds, Probe.reds, Fixtures.reds, Pilot.reds);
- text: Text.reds (the strings).

The rule (AGENTS.md, "Decision logic in core"): a function that is not in
tools/scripts-logic.known and is a rule of KNOWN_RULE decisions or more, or
a mixed function of KNOWN_MIXED or more, fails, unless the comment above it
says why it stays: `// script logic: <why>` (UI layout, what only the game's
own data can decide...). The known list holds the functions older than the
check; it only shrinks (a listed function under the bar, gone, or saying
why, fails until its line is removed: --write rewrites it).

Usage: tools/scripts-logic.py              the check (exit 1 on a finding)
       tools/scripts-logic.py --report     the measurement: by file, then totals
       tools/scripts-logic.py --list FILE  each function of FILE (a name like Bosses.reds)
       tools/scripts-logic.py --write      rewrite the known list from the tree
"""

import importlib.util
import re
import sys
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
KNOWN = Path(__file__).with_suffix(".known")
_spec = importlib.util.spec_from_file_location("scripts_threads", Path(__file__).with_name("scripts-threads.py"))
st = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(st)

# The bars above which a new function fails.
KNOWN_RULE = 6
KNOWN_MIXED = 10
MIXED_FLOOR = 3
OPT_OUT = re.compile(r"//\s*script logic:\s*(\S.{9,})")

# Game functions and statics that compute and change nothing: no game state.
PURE_CALLS = re.compile(
    r"^(Array\w+|Str\w+|Equals|NotEquals|IsDefined|Cast|IntEnum|EnumInt|EnumValueToString|EnumValueToName|"
    r"Min|Max|MinF|MaxF|Abs|AbsF|Clamp|ClampF|SqrtF|PowF|CeilF|FloorF|RoundF|RoundMath|RoundTo|LerpF|SinF|CosF|"
    r"TanF|AsinF|AcosF|AtanF|Atan2F|ExpF|LogF|ModF|SgnF|Deg2Rad|Rad2Deg|RandRange|RandRangeF|RandF|Rand|"
    r"IntToString|FloatToString|FloatToStringPrec|BoolToString|StringToInt|StringToFloat|StringToBool|"
    r"StringToName|NameToString|ToString|NameToString|FromVariant|ToVariant|IsNameValid|"
    r"Vector4|Vector3|EulerAngles|Quaternion|Cast)$"
)
PURE_STATICS = re.compile(
    r"^(TDBID|EntityID|Vector4|Vector3|Vector2|Quaternion|EulerAngles|Transform|WorldPosition|"
    r"CName|StatsObjectID|Cast|NameToString|ItemID|EngineTime|SimpleScreenMessage)\.")
LOGS = re.compile(r"\b(TandemNative\s*\.\s*(?:Log|LogDebug|LogWarn|LogError)|TandemDegraded\s*\.\s*"
                  r"(?:Fallback|State|Over|Chosen))\s*\(")
GUARD_ATOMS = re.compile(r"^(!?\s*IsDefined\s*\(.*\)|!?\s*TandemNative\s*\.\s*IsStarted\s*\(\s*\)|!?\s*EntityID\s*\."
                         r"IsDefined\s*\(.*\))$", re.S)
TEST_NAMES = re.compile(r"^(Command|\w+Command|Query|\w+Query|Report|\w+Report|Catalogue|Test\w*|Dump\w*|"
                        r"Probe\w*|Debug\w*)$")
TEST_FILES = re.compile(r"^(Test\w*|\w*Test|Probe|VehicleProbe|Fixtures|Pilot|PilotNatives)\.reds$")


def split_conditions(cond: str) -> list:
    """`a && (b || c)` -> its atoms at the top level of && and ||."""
    parts, depth, current, i = [], 0, [], 0
    while i < len(cond):
        c = cond[i]
        if c in "([":
            depth += 1
        elif c in ")]":
            depth -= 1
        if depth == 0 and cond.startswith(("&&", "||"), i):
            parts.append("".join(current).strip())
            current = []
            i += 2
            continue
        current.append(c)
        i += 1
    parts.append("".join(current).strip())
    return [p for p in parts if p]


def strip_logs(body: str) -> str:
    """The body without the arguments of log and degradation calls."""
    out, last = [], 0
    for m in LOGS.finditer(body):
        if m.start() < last:
            continue
        end = st.matching(body, m.end() - 1, "(", ")")
        out.append(body[last:m.end()])
        out.append(" " * (end - m.end() - 1))
        last = end - 1
    out.append(body[last:])
    return "".join(out)


def decisions(body: str) -> int:
    code = strip_logs(body)
    count = 0
    # Each if: its condition, a guard only or not.
    for m in re.finditer(r"\bif\b", code):
        brace = code.find("{", m.end())
        cond = code[m.end():brace if brace >= 0 else len(code)]
        atoms = split_conditions(cond.strip())
        if atoms and all(GUARD_ATOMS.match(a) for a in atoms):
            continue
        count += 1 + len(atoms) - 1
    # && and || outside if conditions (assignments, returns, while).
    outside = re.sub(r"\bif\b[^{]*\{", "{", code)
    count += len(re.findall(r"&&|\|\|", outside))
    count += len(re.findall(r"\bcase\b", code))
    count += len(re.findall(r"\bwhile\b", code))
    count += len(re.findall(r"(?<![?:])\?(?![?:])", code))
    return count


class Counting(st.Scan):
    """A function's scan, that also notes its calls into the game and into our natives."""

    def __init__(self, analysis, f):
        super().__init__(analysis, f)
        f.engine, f.natives = [], []

    def call(self, i, kind, name, text, root, depth):
        before = len(self.f.calls)
        returns = super().call(i, kind, name, text, root, depth)
        if kind.startswith("="):
            targets = self.a.methods(kind[1:], name)
            if targets and all(g.native for g in targets) and not re.match(r"(Log\w*|HookRan)$", name):
                self.f.natives.append(text)
            return returns
        if len(self.f.calls) == before and not PURE_STATICS.match(text):
            self.f.engine.append(text)
        return returns


def bare_engine_calls(f, analysis) -> list:
    """Calls of game functions by name (GetPlayer(...), GameInstance's are statics)."""
    out = []
    tokens = [m.group(0) for m in st.TOKEN.finditer(strip_logs(f.body))]
    for k, t in enumerate(tokens[:-1]):
        if tokens[k + 1] != "(" or not re.match(r"[A-Za-z_]\w*$", t):
            continue
        if k > 0 and tokens[k - 1] in (".", "func", "new"):
            continue
        if t in st.STATEMENT_WORDS or t in ("wrappedMethod", "super", "this", "return", "not"):
            continue
        if PURE_CALLS.match(t):
            continue
        if any(not g.owner for g in analysis.by_name.get(t, [])):
            continue
        out.append(t)
    return out


def analyse(directory: Path):
    funcs, classes, enums = st.parse(directory)
    st.Scan = Counting
    analysis = st.Analysis(funcs, classes, enums, st.load_classes())
    for f in funcs:
        if not hasattr(f, "engine"):
            f.engine, f.natives = [], []
        if f.body:
            f.engine += bare_engine_calls(f, analysis)
        f.decisions = decisions(f.body) if f.body else 0
    # Pure: no engine call, its callees' neither (to a fixed point).
    impure = {id(f) for f in funcs if f.engine}
    changed = True
    while changed:
        changed = False
        for f in funcs:
            if id(f) in impure:
                continue
            if any(id(g) in impure for _, targets, _, _ in f.calls for g in targets if g is not f):
                impure.add(id(f))
                changed = True
    for f in funcs:
        if TEST_FILES.match(f.path.name) or TEST_NAMES.match(f.name):
            f.kind = "test"
        elif f.path.name == "Text.reds":
            f.kind = "text"
        elif not f.body:
            f.kind = "native"
        elif id(f) not in impure:
            f.kind = "rule" if f.decisions else "plain"
        elif f.decisions >= MIXED_FLOOR:
            f.kind = "mixed"
        else:
            f.kind = "adapter"
    return funcs


def key(f) -> str:
    return f"{f.path.name} {f.owner}.{f.name}"


def over_bar(f) -> bool:
    return (f.kind == "rule" and f.decisions >= KNOWN_RULE) or (f.kind == "mixed" and f.decisions >= KNOWN_MIXED)


def load_known() -> dict:
    out = {}
    if KNOWN.exists():
        for line in KNOWN.read_text().splitlines():
            line = line.split("#", 1)[0].rstrip()
            if line.strip():
                out[line.strip()] = False
    return out


def report(funcs) -> int:
    by_file = defaultdict(lambda: defaultdict(int))
    for f in funcs:
        row = by_file[f.path.name]
        row[f.kind + "_d"] += f.decisions
        row[f.kind] += 1
        row["natives"] += len(f.natives)
        row["engine"] += len(f.engine)
    print(f"{'file':24} {'decisions':>9} {'rule':>6} {'mixed':>6} {'adapter':>7} {'test':>6} {'natives':>7} "
          f"{'in rules':>8}")
    total = defaultdict(int)
    rows = []
    for name, row in by_file.items():
        live = row["rule_d"] + row["mixed_d"] + row["adapter_d"]
        rows.append((live, name, row))
        for k, v in row.items():
            total[k] += v
    for live, name, row in sorted(rows, reverse=True):
        if live == 0 and row["test_d"] == 0:
            continue
        share = f"{100 * row['rule_d'] / live:.0f}%" if live else "-"
        print(f"{name:24} {live:9} {row['rule_d']:6} {row['mixed_d']:6} {row['adapter_d']:7} {row['test_d']:6} "
              f"{row['natives']:7} {share:>8}")
    live = total["rule_d"] + total["mixed_d"] + total["adapter_d"]
    print(f"{'total':24} {live:9} {total['rule_d']:6} {total['mixed_d']:6} {total['adapter_d']:7} "
          f"{total['test_d']:6} {total['natives']:7} {100 * total['rule_d'] / max(live, 1):.0f}%")
    print(f"functions: {total['rule']} rules, {total['mixed']} mixed, {total['adapter']} adapters, "
          f"{total['plain']} plain, {total['test']} test, {total['native']} natives")
    return 0


def main() -> int:
    args = sys.argv[1:]
    directory = ROOT / "scripts/tandem"
    funcs = analyse(directory)
    if "--report" in args:
        return report(funcs)
    if "--list" in args:
        wanted = args[args.index("--list") + 1]
        for f in funcs:
            if f.path.name == wanted and f.body:
                print(f"{f.line:5} {f.kind:7} d={f.decisions:3} e={len(f.engine):3} n={len(f.natives):2} "
                      f"{f.owner}.{f.name}" + (f"  [{', '.join(sorted(set(f.engine))[:6])}]" if f.engine else ""))
        return 0
    if "--write" in args:
        rows = sorted(f"{key(f)}" for f in funcs if over_bar(f) and not OPT_OUT.search(f.comment))
        header = (
            "# Script functions older than tools/scripts-logic.py whose decision logic is over its bars\n"
            "# (a rule of 6 decisions or more, a mixed function of 10 or more): to move into core/\n"
            "# (AGENTS.md, \"Decision logic in core\"). This list only shrinks.\n"
        )
        KNOWN.write_text(header + "\n".join(rows) + "\n")
        print(f"scripts-logic: {len(rows)} functions in {KNOWN.relative_to(ROOT)}")
        return 0
    known = load_known()
    problems = 0
    for f in funcs:
        if not over_bar(f):
            continue
        if OPT_OUT.search(f.comment):
            if key(f) in known:
                known[key(f)] = "said"
            continue
        if key(f) in known:
            known[key(f)] = True
            continue
        problems += 1
        where = f"{f.path.relative_to(ROOT)}:{f.line}"
        print(f"{where}: {f.owner + '.' if f.owner else ''}{f.name} is a {f.kind} function of {f.decisions} "
              f"decisions in a script: decision logic goes in core/, with its doctest, the script calling it "
              f"(AGENTS.md, \"Decision logic in core\"); or say why it stays, above it: "
              f"'// script logic: <why>'", file=sys.stderr)
    for k, used in known.items():
        if used is not True:
            print(f"{KNOWN.relative_to(ROOT)}: '{k}' no longer needs to be listed "
                  f"({'it says why' if used == 'said' else 'gone, or under the bars'}): remove the line "
                  f"(tools/scripts-logic.py --write)", file=sys.stderr)
            problems += 1
    if problems:
        print(f"scripts-logic: {problems} problem(s)", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
