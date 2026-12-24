#!/usr/bin/env python3
"""Which changes to a rule does no test notice?

  tools/mutate.py build SOURCE.cpp DIR -- COMPILE...   the source with every mutant in it
  tools/mutate.py run DIR -- TESTS...                  each mutant alone, against TESTS

`build` writes SOURCE with all its mutants, each behind a number, and compiles
it once (COMPILE is run with SRC and OUT in its words replaced); link
DIR/mutant.o into the tests in SOURCE's place. `run` runs TESTS once per
mutant (TANDEM_MUTANT=N; JOBS at once, 2; MUTANT_SECONDS each at most, 20, MUTANT_MB, 1024;
MUTANT_EVERY=N tries one in N, MUTANT_AGAIN=1 the last run's survivors); a mutant the tests pass with is a survivor: what it
changed is a rule nothing checks, or a change that means nothing. Mutants:
comparisons moved by one or turned round, + and -, a condition forced true or
false, a number a half more, a call left out, `return true` and `false`
swapped. The mutants that do not compile are left out.

docs/architecture/testing.md, "Do the tests notice?".
"""

import concurrent.futures
import json
import os
import pathlib
import re
import resource
import subprocess
import sys

PRELUDE = """
#include <cstdlib>
#include <utility>
namespace mut {
inline const int g_on = [] { const char *t = std::getenv("TANDEM_MUTANT"); return t ? std::atoi(t) : 0; }();
constexpr bool On(int n) { if consteval { return false; } else { return g_on == n; } }
enum Op { LT, LE, GT, GE, EQ, NE, ADD, SUB };
struct Tag { int n; Op was, now; int turn = 0; Op turned = EQ; };
template <class A> struct Left { const A &a; Tag t; };
template <class A, class B> constexpr bool Rel(const Left<A> &l, const B &b) {
  switch (On(l.t.n) ? l.t.now : l.t.turn && On(l.t.turn) ? l.t.turned : l.t.was) {
  case LT: return l.a < b;
  case LE: return l.a <= b;
  case GT: return l.a > b;
  default: return l.a >= b;
  }
}
template <class A, class B> constexpr bool Eq(const Left<A> &l, const B &b) {
  return bool(l.a == b) == ((On(l.t.n) ? l.t.now : l.t.was) == EQ);
}
template <class A> constexpr Left<A> operator<(const A &a, Tag t) { return {a, t}; }
template <class A, class B> constexpr bool operator>(const Left<A> &l, const B &b) { return Rel(l, b); }
template <class A> constexpr Left<A> operator==(const A &a, Tag t) { return {a, t}; }
template <class A, class B> constexpr bool operator==(const Left<A> &l, const B &b) { return Eq(l, b); }
template <class A> constexpr Left<A> operator+(const A &a, Tag t) { return {a, t}; }
template <class A, class B> constexpr auto operator+(const Left<A> &l, const B &b) -> decltype(l.a - b) {
  return (On(l.t.n) ? l.t.now : l.t.was) == ADD ? static_cast<decltype(l.a - b)>(l.a + b) : l.a - b;
}
template <class T> constexpr T Num(int n, T v) { return On(n) ? static_cast<T>(v + v / 2 + (v < 2 ? 1 : 0)) : v; }
constexpr bool Cond(int yes, int no, bool c) { return On(yes) ? true : On(no) ? false : c; }
} // namespace mut
"""

REL = {"<": ("LT", "LE", "GE"), "<=": ("LE", "LT", "GT"), ">": ("GT", "GE", "LE"), ">=": ("GE", "GT", "LT")}
NUMBER = re.compile(r"(?<![\w.'\"])(\d[\d']*\.?\d*(?:e-?\d+)?f?(?:ull|u)?)(?![\w.'\"])")


def split_strings(line):
    """The line's pieces, each with whether it is code (not text or comment)."""
    out, at = [], 0
    for m in re.finditer(r'"(?:[^"\\]|\\.)*"|\'(?:[^\'\\]|\\.)\'|//.*$', line):
        out += [(line[at : m.start()], True), (m.group(), False)]
        at = m.end()
    return out + [(line[at:], True)]


def closing(text, at):
    depth = 0
    for i in range(at, len(text)):
        depth += {"(": 1, ")": -1}.get(text[i], 0)
        if depth == 0:
            return i
    return -1


class Mutator:
    def __init__(self, text, dropped):
        self.lines = text.split("\n")
        self.dropped = dropped  # line numbers left as they are
        self.mutants = []

    def new(self, line, what, near=False):
        self.mutants.append({"n": len(self.mutants) + 1, "line": line + 1, "what": what, "near": near})
        return len(self.mutants)

    def operators(self, no, code):
        def relation(m):
            op = m.group(1)
            was, near, far = REL[op]
            # Two mutants: the bound itself, and the other way round.
            a, b = self.new(no, f"{op} bound", near=True), self.new(no, f"{op} turned")
            return f" < mut::Tag{{{a}, mut::{was}, mut::{near}, {b}, mut::{far}}} > "

        def equality(m):
            op = m.group(1)
            was, now = ("EQ", "NE") if op == "==" else ("NE", "EQ")
            return f" == mut::Tag{{{self.new(no, op + ' turned')}, mut::{was}, mut::{now}}} == "

        def sum_(m):
            op = m.group(1)
            was, now = ("ADD", "SUB") if op == "+" else ("SUB", "ADD")
            return f" + mut::Tag{{{self.new(no, op + ' turned')}, mut::{was}, mut::{now}}} + "

        def number(m):
            return f"mut::Num({self.new(no, 'number ' + m.group(1))}, {m.group(1)})"

        if not re.match(r"\s*(case|template|static_assert|#)", code) and "constexpr" not in code:
            code = NUMBER.sub(number, code)
        code = re.sub(r" (<=|>=|<|>) (?!mut::Tag)", relation, code)
        code = re.sub(r" (==|!=) (?!mut::Tag)", equality, code)
        return re.sub(r" (\+|-) (?!mut::Tag)", sum_, code)

    def run(self):
        out, skip = [], False
        previous = ""
        for no, line in enumerate(self.lines):
            bare = line.strip()
            if no in self.dropped or bare.startswith(("//", "#", "*")) or not line.startswith(" "):
                out.append(line)
            else:
                new = "".join(self.operators(no, p) if code else p for p, code in split_strings(line))
                m = re.match(r"(\s*(?:\} else )?if )\(", new)
                if m and "constexpr" not in new:
                    end = closing(new, m.end() - 1)
                    inside = new[m.end() : end] if end > 0 else ""
                    if end > 0 and not re.search(r"(?<![=!<>]) = |;", inside):
                        a, b = self.new(no, "condition always true"), self.new(no, "condition always false")
                        new = f"{m.group(1)}(mut::Cond({a}, {b}, bool({inside}))){new[end + 1:]}"
                if m := re.fullmatch(r"(\s*(?:.*\) )?)return (true|false);(.*)", new):
                    n = self.new(no, f"return {m.group(2)} turned")
                    new = f"{m.group(1)}return mut::On({n}) != {m.group(2)};{m.group(3)}"
                elif (
                    re.fullmatch(r"\s+(\+\+)?\w[\w.\[\]>-]+(\(.*\)| [+|-]?= .*|\+\+)?;", line)
                    and re.search(r"([;{}:)]|else|\*/)$", previous)
                    and not re.match(r"\s*(return|break|continue|using|goto|co_|delete)\b", line)
                    and not previous.startswith("for")
                ):
                    n = self.new(no, "left out: " + bare)
                    pad = line[: len(line) - len(line.lstrip())]
                    new = f"{pad}{{ if (!mut::On({n})) {new.strip()} }}"
                out.append(new)
            if bare and not bare.startswith("//"):
                previous = re.sub(r"\s*//.*", "", bare)
        return "\n".join(out)


def build(source, folder, command):
    source, folder = pathlib.Path(source), pathlib.Path(folder)
    folder.mkdir(parents=True, exist_ok=True)
    text, dropped = source.read_text(), set()
    target = folder / "mutant.cpp"
    for _ in range(12):
        mutator = Mutator(text, dropped)
        body = mutator.run()
        target.write_text(f'{PRELUDE}\n#line 1 "mutated"\n{body}')
        words = [w.replace("SRC", str(target)).replace("OUT", str(folder / "mutant.o")) for w in command]
        words.append(f"-I{source.parent}")
        done = subprocess.run(words, capture_output=True, text=True)
        if done.returncode == 0:
            for m in mutator.mutants:
                m["text"] = mutator.lines[m["line"] - 1].strip()
            (folder / "mutants.json").write_text(json.dumps({"source": str(source), "mutants": mutator.mutants}))
            print(f"{source}: {len(mutator.mutants)} mutants, {len(dropped)} lines left as they are")
            return 0
        bad = {int(n) - 1 for n in re.findall(r"^mutated:(\d+):\d+: (?:error|.*required from here)", done.stderr, re.M)}
        if not bad - dropped:
            # A statement over several lines: its neighbours too.
            near = {n + d for n in bad for d in (-2, -1, 1, 2)}
            if not near - dropped:
                print(done.stderr[-6000:])
                return 1
            bad = near
        dropped |= bad
    print("gave up: too many lines do not compile")
    return 1


def run(folder, command):
    folder = pathlib.Path(folder)
    data = json.loads((folder / "mutants.json").read_text())
    limit = float(os.environ.get("MUTANT_SECONDS", "20"))
    lines = {int(n) for n in os.environ.get("MUTANT_LINES", "").split(",") if n}

    # A mutant may fill a list for ever: it ends alone, not with the machine.
    most = int(os.environ.get("MUTANT_MB", "1024")) << 20

    def bounded():
        resource.setrlimit(resource.RLIMIT_AS, (most, most))

    def one(n):
        env = dict(os.environ, TANDEM_MUTANT=str(n))
        try:
            done = subprocess.run(command, env=env, capture_output=True, timeout=limit, preexec_fn=bounded)
            return done.returncode == 0
        except subprocess.TimeoutExpired:
            return False

    if not one(0):
        print("the tests fail with no mutant at all")
        return 1
    todo = [m for m in data["mutants"] if not lines or m["line"] in lines]
    todo = todo[:: int(os.environ.get("MUTANT_EVERY", "1"))]
    if os.environ.get("MUTANT_AGAIN"):  # those the last run's tests passed with, against other tests
        again = set(json.loads((folder / "lived.json").read_text()))
        todo = [m for m in todo if m["n"] in again]
    with concurrent.futures.ThreadPoolExecutor(int(os.environ.get("JOBS", "2"))) as pool:
        lived = [m for m, ok in zip(todo, pool.map(lambda m: one(m["n"]), todo)) if ok]
    near = [m for m in lived if m["near"]]
    for m in lived:
        if not m["near"] or os.environ.get("MUTANT_BOUNDS"):
            print(f"{data['source']}:{m['line']}: {m['what']}\n    {m['text']}")
    print(
        f"{data['source']}: {len(todo) - len(lived)} of {len(todo)} mutants noticed, {len(lived) - len(near)} not, "
        f"and {len(near)} at the exact bound of a comparison (MUTANT_BOUNDS=1 lists them)"
    )
    (folder / "lived.json").write_text(json.dumps([m["n"] for m in lived]))
    return 0


if __name__ == "__main__":
    args = sys.argv[1:]
    if "--" not in args or args[0] not in ("build", "run"):
        sys.exit(__doc__)
    cut = args.index("--")
    head, tail = args[1:cut], args[cut + 1 :]
    sys.exit(build(*head, tail) if args[0] == "build" else run(*head, tail))
