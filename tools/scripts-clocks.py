#!/usr/bin/env python3
"""No script time read on one clock and compared with the other.

The scripts read two clocks (TandemClock, System.reds): real time
(GetEngineTime: runs on through menus and loading screens) and world time
(GetSimTime: stands still behind them). A time taken on one and compared
with, or subtracted from, one taken on the other is off by every menu and
loading screen since the game started: StoryWorld armed its stranded check
on engine time while its tick was given Story.reds' Now (sim time), and the
check came minutes late or never (strand-dogtown, 2026-12-05).

Each Float the scripts keep is given the clock of what it is set from,
followed through:
- the clock reads (GetEngineTime, GetSimTime, TandemClock.Real/World) and
  every function that returns one (a class's Now(), WorldNow()...);
- fields (`this.m_at = ...`, ArrayPush, an element set), locals (`let`),
  parameters (what every call gives them, a call resolved by `this.`, by
  class, or by a method name only one class declares);
- a difference of two times is a duration (no clock).
Found: a field or parameter set from both clocks, and an operator (< > <=
>= == != + -) between a real time and a world time. A line that means it
says why in a `// clocks: WHY` comment on it or the line above.

Usage: tools/scripts-clocks.py [DIR]   (exit 1 on a finding)
"""

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
REAL, WORLD = "real", "world"
READS = {"GetEngineTime": REAL, "GetSimTime": WORLD}
CLOCK_CALLS = {("TandemClock", "Real"): REAL, ("TandemClock", "World"): WORLD}
TOKEN = re.compile(r'\s*(?:(//[^\n]*)|("(?:\\.|[^"\\])*")|([A-Za-z_]\w*)|(\d+(?:\.\d*)?(?:[eE][-+]?\d+)?)|(<=|>=|==|!=|->|&&|\|\||\+=|-=|\*=|/=|.))', re.S)
CLASS = re.compile(r"^\s*(?:(?:public|private|protected|abstract|final|native|importonly)\s+)*(?:class|struct)\s+(\w+)")
ANNOTATED = re.compile(r"^\s*@(?:wrapMethod|addMethod|replaceMethod)\(\s*(\w+)\s*\)")
FUNC = re.compile(r"^\s*(?:(?:public|private|protected|static|final|native|cb|exec|quest|const)\s+)*func\s+(\w+)\s*\(([^)]*)\)\s*(?:->\s*([\w<>]+))?")
FIELD = re.compile(r"^\s*(?:(?:public|private|protected|persistent|const|native)\s+)*let\s+(\w+)\s*:\s*(Float|array<Float>)\s*;")
COMPARE = {"<", ">", "<=", ">=", "==", "!=", "-", "+"}


def tokens(text):
    """(kind, value, line): word, num, str, op; comments kept as 'comment'."""
    out, i, line = [], 0, 1
    while i < len(text):
        m = TOKEN.match(text, i)
        if not m or m.end() == i:
            break
        line += text.count("\n", i, m.start(m.lastindex))
        kinds = ("comment", "str", "word", "num", "op")
        kind = kinds[m.lastindex - 1]
        value = m.group(m.lastindex)
        if value.strip():
            out.append((kind, value, line))
        line += value.count("\n")
        i = m.end()
    return out


def rel(path):
    try:
        return path.relative_to(ROOT)
    except ValueError:
        return path.name


class Func:
    def __init__(self, cls, name, params, returns, path, body, start):
        self.cls, self.name, self.path, self.body, self.start = cls, name, path, body, start
        self.params = []  # (name, is Float)
        for p in [p.strip() for p in params.split(",") if p.strip()]:
            m = re.match(r"(?:out\s+|opt\s+)*(\w+)\s*:\s*([\w<>]+)", p)
            if m:
                self.params.append((m.group(1), m.group(2) == "Float"))
        self.returns_float = returns == "Float"
        self.locals = {}


def parse(root):
    """Classes' Float fields and every function with its body's tokens."""
    fields, funcs = {}, []
    for path in sorted(root.rglob("*.reds")):
        lines = path.read_text(errors="replace").splitlines()
        cls, depth, pending_cls = None, 0, None
        i = 0
        while i < len(lines):
            line = lines[i]
            code = line.split("//", 1)[0]
            if m := ANNOTATED.match(code):
                pending_cls = m.group(1)
            if depth == 0 and (m := CLASS.match(code)):
                cls = m.group(1)
            if depth == 1 and cls and (m := FIELD.match(code)):
                fields.setdefault(cls, {})[m.group(1)] = m.group(2) != "Float"
            if (m := FUNC.match(code)) and "{" in code[m.end():] + "".join(lines[i + 1:i + 2]) and not re.search(r"\bnative\b", code[:m.start(1)]):
                owner = pending_cls or (cls if depth >= 1 else None)
                pending_cls = None
                # The body: from its brace to the matching one.
                text = "\n".join(lines[i:])
                open_at = text.index("{", m.end() if "{" in code[m.end():] else 0)
                d, j = 0, open_at
                while j < len(text):
                    if text[j] == "{":
                        d += 1
                    elif text[j] == "}":
                        d -= 1
                        if d == 0:
                            break
                    elif text.startswith("//", j):
                        j = text.find("\n", j)
                        if j < 0:
                            break
                        continue
                    elif text[j] == '"':
                        j += 1
                        while j < len(text) and text[j] != '"':
                            j += 2 if text[j] == "\\" else 1
                    j += 1
                body = text[open_at + 1:j]
                funcs.append(Func(owner, m.group(1), m.group(2), m.group(3), path, tokens(body), i + 1))
                i += body.count("\n") + text[:open_at].count("\n") + 1
                continue
            depth += code.count("{") - code.count("}")
            if depth <= 0:
                depth, cls = 0, None
            i += 1
    return fields, funcs


def chain_end(toks, k):
    """The index after the operand (a name chain, calls and indexes) at k."""
    n = len(toks)
    while k < n:
        kind, value, _ = toks[k]
        if kind in ("word", "num", "str"):
            k += 1
        else:
            return k
        while k < n and toks[k][1] in ("(", "["):
            k = close(toks, k) + 1
        if k < n and toks[k][1] == ".":
            k += 1
            continue
        return k
    return k


def chain_start(toks, k):
    """The index where the operand ending at toks[k] (inclusive) begins."""
    while k >= 0:
        if toks[k][1] in (")", "]"):
            k = opening(toks, k) - 1
            continue
        if toks[k][0] in ("word", "num", "str"):
            if k >= 1 and toks[k - 1][1] == ".":
                k -= 2
                continue
            return k
        return k + 1
    return 0


def close(toks, k):
    pairs = {"(": ")", "[": "]", "{": "}"}
    o, c, d = toks[k][1], pairs[toks[k][1]], 0
    for j in range(k, len(toks)):
        if toks[j][1] == o:
            d += 1
        elif toks[j][1] == c:
            d -= 1
            if d == 0:
                return j
    return len(toks) - 1


def opening(toks, k):
    pairs = {")": "(", "]": "["}
    c, o, d = toks[k][1], pairs[toks[k][1]], 0
    for j in range(k, -1, -1):
        if toks[j][1] == c:
            d += 1
        elif toks[j][1] == o:
            d -= 1
            if d == 0:
                return j
    return 0


def args(toks, k):
    """The argument token lists of the call whose ( is at toks[k]."""
    end, out, cur, d = close(toks, k), [], [], 0
    for t in toks[k + 1:end]:
        if t[1] in "([{":
            d += 1
        elif t[1] in ")]}":
            d -= 1
        if t[1] == "," and d == 0:
            out.append(cur)
            cur = []
        else:
            cur.append(t)
    if cur:
        out.append(cur)
    return out


class Clocks:
    def __init__(self, fields, funcs):
        self.fields, self.funcs = fields, funcs
        self.field_clock = {}  # (cls, name) -> {clock: [where]}
        self.param_clock = {}  # (func, index) -> {clock: [where]}
        self.func_clock = {}  # func -> clock
        self.by_name = {}
        for f in funcs:
            self.by_name.setdefault(f.name, []).append(f)
        self.classes = set(fields) | {f.cls for f in funcs if f.cls}

    def targets(self, f, toks, k):
        """The functions a call whose name is toks[k] reaches."""
        name = toks[k][1]
        if k >= 2 and toks[k - 1][1] == ".":
            recv = toks[k - 2][1]
            if recv == "this" or recv == "super":
                return [g for g in self.by_name.get(name, []) if g.cls == f.cls]
            if recv in self.classes and toks[k - 2][0] == "word" and (k < 3 or toks[k - 3][1] != "."):
                return [g for g in self.by_name.get(name, []) if g.cls == recv]
            owners = {g.cls for g in self.by_name.get(name, [])}
            return self.by_name.get(name, []) if len(owners) == 1 else []
        return [g for g in self.by_name.get(name, []) if g.cls == f.cls or g.cls is None]

    def var_clock(self, f, toks, a, b):
        """The clock of the variable the chain toks[a:b] names, if one."""
        names = [t[1] for t in toks[a:b]]
        if names and names[-1] == "]":  # an element: the array's
            b = opening(toks, b - 1)
            names = [t[1] for t in toks[a:b]]
        if len(names) == 3 and names[0] == "this" and names[1] == ".":
            return self.single(self.field_clock.get((f.cls, names[2])))
        if len(names) == 1 and toks[a][0] == "word":
            n = names[0]
            if n in f.locals:
                return f.locals[n]
            for i, (p, is_float) in enumerate(f.params):
                if p == n and is_float:
                    return self.single(self.param_clock.get((f, i)))
            if n.startswith("m_"):
                return self.single(self.field_clock.get((f.cls, n)))
        return None

    @staticmethod
    def single(found):
        if found and len(found) == 1:
            return next(iter(found))
        return None

    def operand(self, f, toks, a, b):
        """The clock of the operand toks[a:b]."""
        if a >= b:
            return None
        if toks[b - 1][1] == ")":
            o = opening(toks, b - 1)
            name = toks[o - 1][1] if o >= 1 else ""
            if name in READS:
                return READS[name]
            if o >= 3 and toks[o - 2][1] == "." and (toks[o - 3][1], name) in CLOCK_CALLS:
                return CLOCK_CALLS[(toks[o - 3][1], name)]
            if name == "ToFloat" and o >= 3 and toks[o - 3][1] == "EngineTime":
                return self.expr(f, toks[o + 1:b - 1])
            if name in ("MaxF", "MinF", "ClampF"):
                return self.expr(f, args(toks, o)[0] if args(toks, o) else [])
            clocks = {self.func_clock.get(g) for g in self.targets(f, toks, o - 1)}
            return clocks.pop() if len(clocks) == 1 else None
        return self.var_clock(f, toks, a, b)

    def expr(self, f, toks):
        """The clock of an expression: its clocked operands', none for a
        difference of two (a duration) or for a mix."""
        found, k = [], 0
        while k < len(toks):
            if toks[k][0] in ("word", "num", "str"):
                e = chain_end(toks, k)
                c = self.operand(f, toks, k, e)
                if c:
                    found.append((k, c))
                k = e
            elif toks[k][1] == "(":
                c = self.expr(f, toks[k + 1:close(toks, k)])
                if c:
                    found.append((k, c))
                k = close(toks, k) + 1
            else:
                k += 1
        clocks = {c for _, c in found}
        if len(clocks) != 1:
            return None
        minus = [t for t in toks if t[1] == "-"]
        if len(found) >= 2 and minus:
            return None
        return clocks.pop()

    def statements(self, f):
        """Token lists of f's statements (split at ; and braces)."""
        cur = []
        for t in f.body:
            if t[0] == "comment":
                continue
            if t[1] in (";", "{", "}"):
                if cur:
                    yield cur
                cur = []
            else:
                cur.append(t)
        if cur:
            yield cur

    def add(self, table, key, clock, where):
        if clock:
            slot = table.setdefault(key, {})
            before = len(slot)
            if where not in slot.setdefault(clock, []):
                slot[clock].append(where)
            return len(slot) != before
        return False

    def run(self):
        for _ in range(8):
            changed = False
            for f in self.funcs:
                f.locals = {}
                for st in self.statements(f):
                    where = f"{rel(f.path)}:{f.start + st[0][2] - 1}"
                    words = [t[1] for t in st]
                    # let x[: Float] = expr
                    if words[0] == "let" and "=" in words:
                        e = words.index("=")
                        c = self.expr(f, st[e + 1:])
                        if c:
                            f.locals[words[1]] = c
                    elif "=" in words:
                        e = words.index("=")
                        lhs = st[:e]
                        c = self.expr(f, st[e + 1:])
                        names = [t[1] for t in lhs]
                        if names[-1:] == ["]"]:
                            names = [t[1] for t in lhs[:opening(lhs, len(lhs) - 1)]]
                        field = names[2] if len(names) == 3 and names[:2] == ["this", "."] else (names[0] if len(names) == 1 and names[0].startswith("m_") else None)
                        if field and field in self.fields.get(f.cls, {}):
                            changed |= self.add(self.field_clock, (f.cls, field), c, where)
                        elif len(names) == 1 and c:
                            f.locals[names[0]] = c
                    if words[0] == "return" and f.returns_float:
                        c = self.expr(f, st[1:])
                        if c and self.func_clock.get(f) != c:
                            self.func_clock[f] = c if f not in self.func_clock else self.func_clock[f]
                            changed = True
                    for k, t in enumerate(st):
                        if t[0] != "word" or k + 1 >= len(st) or st[k + 1][1] != "(":
                            continue
                        call_args = args(st, k + 1)
                        if t[1] == "ArrayPush" and len(call_args) == 2:
                            names = [x[1] for x in call_args[0]]
                            fld = names[2] if names[:2] == ["this", "."] and len(names) == 3 else None
                            if fld and self.fields.get(f.cls, {}).get(fld):
                                changed |= self.add(self.field_clock, (f.cls, fld), self.expr(f, call_args[1]), where)
                            continue
                        for g in self.targets(f, st, k):
                            for i, arg in enumerate(call_args[:len(g.params)]):
                                if g.params[i][1]:
                                    changed |= self.add(self.param_clock, (g, i), self.expr(f, arg), where)
            if not changed:
                break

    def mixes(self):
        """(where, text) of every operator between a real and a world time."""
        out = []
        for f in self.funcs:
            f.locals = {}
            comments = {t[2] for t in f.body if t[0] == "comment" and "clocks:" in t[1]}
            for st in self.statements(f):
                words = [t[1] for t in st]
                if words[0] == "let" and "=" in words:
                    c = self.expr(f, st[words.index("=") + 1:])
                    if c:
                        f.locals[words[1]] = c
                for k, t in enumerate(st):
                    if t[0] != "op" or t[1] not in COMPARE or k == 0:
                        continue
                    if t[1] in ("-", "+") and st[k - 1][0] == "op" and st[k - 1][1] not in (")", "]"):
                        continue  # a sign
                    a = chain_start(st, k - 1)
                    if st[a][1] == "(":  # a parenthesized expression
                        left = self.expr(f, st[a + 1:k - 1])
                    else:
                        left = self.operand(f, st, a, k)
                    j = k + 1
                    if j < len(st) and st[j][1] == "(":
                        right = self.expr(f, st[j + 1:close(st, j)])
                    else:
                        right = self.operand(f, st, j, chain_end(st, j))
                    if left and right and left != right:
                        line = f.start + t[2] - 1
                        if t[2] in comments or t[2] - 1 in comments:
                            continue
                        out.append((f"{rel(f.path)}:{line}", f"{' '.join(words)[:140]}: {left} time {t[1]} {right} time"))
        return out


def findings(root):
    fields, funcs = parse(root)
    clocks = Clocks(fields, funcs)
    clocks.run()
    out = []
    for (cls, name), found in sorted(clocks.field_clock.items(), key=lambda kv: str(kv[0])):
        if len(found) > 1:
            sites = "; ".join(f"{c} at {', '.join(w[:2])}" for c, w in sorted(found.items()))
            out.append(f"{cls}.{name}: set from both clocks ({sites})")
    for (g, i), found in clocks.param_clock.items():
        if len(found) > 1:
            sites = "; ".join(f"{c} at {', '.join(w[:2])}" for c, w in sorted(found.items()))
            out.append(f"{rel(g.path)}:{g.start}: {g.cls}.{g.name}'s {g.params[i][0]} given both clocks ({sites})")
    for where, text in clocks.mixes():
        out.append(f"{where}: {text}")
    return out


SELF_TEST = """
public class TandemStorySystem extends ScriptableSystem {
  private let m_world: ref<TandemStoryWorld>;
  private func Now() -> Float {
    return EngineTime.ToFloat(GameInstance.GetSimTime(this.GetGameInstance()));
  }
  public func Tick() -> Void {
    this.m_world.StrandTick(this.Now());
  }
}
public class TandemStoryWorld {
  private let m_strandAt: Float;
  public func StrandTick(now: Float) -> Void {
    if this.m_strandAt <= 0.0 || now < this.m_strandAt {
      return;
    }
  }
  public func Leave(isGuest: Bool) -> Void {
    this.m_strandAt = EngineTime.ToFloat(GameInstance.GetEngineTime(this.m_game)) + 1.0;
  }
  public func Fine(now: Float) -> Float {
    let since = now - this.m_strandAt; // clocks: the self-test's excused line
    return since;
  }
}
"""


def self_test(scratch):
    """StoryWorld's mix of 2026-12-05 is found, an excused line is not."""
    folder = scratch / "scripts-clocks-self-test"
    folder.mkdir(parents=True, exist_ok=True)
    (folder / "Story.reds").write_text(SELF_TEST)
    found = findings(folder)
    ok = any("now < this . m_strandAt" in f and "world time < real time" in f for f in found) and not any("since" in f for f in found)
    if not ok:
        print("scripts-clocks: the self-test's mix is not found:", *found, sep="\n  ", file=sys.stderr)
    return ok


def main(argv):
    import tempfile
    root = Path(argv[1]).resolve() if len(argv) > 1 else ROOT / "scripts/tandem"
    with tempfile.TemporaryDirectory() as scratch:
        ok = self_test(Path(scratch))
    if not ok:
        return 1
    out = findings(root)
    for line in out:
        print(line, file=sys.stderr)
    if out:
        print(f"scripts-clocks: {len(out)} real time(s) and world time(s) mixed (a `// clocks: WHY` comment on the line excuses one)", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
