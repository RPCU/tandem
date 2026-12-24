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

Also found: a step taken from a difference of two Float times. Both clocks
are floats: past 65 536 s (a save's world time soon is) one moves by 1/128
s, past 262 144 s by 1/32 s, as much as a frame, so a frame's step read
from them is 0 or twice its own and a velocity made from it as wrong
(time.md, "Timers"). A difference of two times is refused when it divides
or multiplies (a speed, a step), when it is compared with a timer under
SHORT, or when the time subtracted is set to the time it is subtracted
from in the same block (`dt = now - m_last; m_last = now`: a frame's
step). The exact clocks are doubles (TandemClock.WorldSeconds,
RealSeconds; a step TandemClock.Between): not followed, not found. A line
that means it says why in a `// steps: WHY` comment on it or the line
above.

Usage: tools/scripts-clocks.py [DIR]   (exit 1 on a finding)
"""

import functools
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
TYPED = re.compile(r"^\s*(?:(?:public|private|protected|persistent|const|native)\s+)*let\s+(\w+)\s*:\s*(?:array<)?(?:w?ref<)?(\w+)>?>?\s*;")
FIELD = re.compile(r"^\s*(?:(?:public|private|protected|persistent|const|native)\s+)*let\s+(\w+)\s*:\s*(Float|array<Float>)\s*;")
SHORT = 0.1  # a timer shorter than this (s) is a frame's business
TYPES = {}  # (class, field) -> the field's class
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


@functools.lru_cache(maxsize=None)
def rel(path):
    try:
        return path.relative_to(ROOT)
    except ValueError:
        return path.name


class Func:
    def __init__(self, cls, name, params, returns, path, body, start):
        self.cls, self.name, self.path, self.body, self.start = cls, name, path, body, start
        self.params = []  # (name, is Float)
        self.types = {}  # parameter -> its class, a ref<…> unwrapped
        for p in [p.strip() for p in params.split(",") if p.strip()]:
            m = re.match(r"(?:out\s+|opt\s+)*(\w+)\s*:\s*([\w<>]+)", p)
            if m:
                self.params.append((m.group(1), m.group(2) == "Float"))
                self.types[m.group(1)] = re.sub(r"^w?ref<(\w+)>$", r"\1", m.group(2))
        self.returns_float = returns == "Float"
        self.returns = re.sub(r"^w?ref<(\w+)>$", r"\1", returns or "")
        self.statements = self.prepared = None  # (Clocks.statements, prepared)
        self.locals = {}
        self.ltypes = {}  # local -> its class


# A body's braces, its comments and strings taken whole.
BODY = re.compile(r"""[{}]|//[^\n]*|"(?:\\.|[^"\\])*"?""", re.S)


def parse(root):
    """Classes' Float fields and every function with its body's tokens;
    each field's class (TYPES) to resolve `this.m_x.Call(…)`."""
    fields, funcs = {}, []
    TYPES.clear()
    for path in sorted(root.rglob("*.reds")):
        lines = path.read_text(errors="replace").splitlines()
        whole = "\n".join(lines)
        starts = [0]  # where each line starts in it
        for line in lines:
            starts.append(starts[-1] + len(line) + 1)
        cls, depth, pending_cls = None, 0, None
        i = 0
        while i < len(lines):
            line = lines[i]
            code = line.split("//", 1)[0]
            if m := ANNOTATED.match(code):
                pending_cls = m.group(1)
            if depth == 0 and (m := CLASS.match(code)):
                cls = m.group(1)
            if depth == 1 and cls and (m := TYPED.match(code)):
                TYPES[(cls, m.group(1))] = m.group(2)
            if depth == 1 and cls and (m := FIELD.match(code)):
                fields.setdefault(cls, {})[m.group(1)] = m.group(2) != "Float"
            if (m := FUNC.match(code)) and "{" in code[m.end():] + "".join(lines[i + 1:i + 2]) and not re.search(r"\bnative\b", code[:m.start(1)]):
                owner = pending_cls or (cls if depth >= 1 else None)
                pending_cls = None
                # The body: from its brace to the matching one.
                open_at = whole.index("{", starts[i] + (m.end() if "{" in code[m.end():] else 0))
                d, j = 0, len(whole)
                for b in BODY.finditer(whole, open_at):
                    if b.group() == "{":
                        d += 1
                    elif b.group() == "}":
                        d -= 1
                        if d == 0:
                            j = b.start()
                            break
                body = whole[open_at + 1:j]
                funcs.append(Func(owner, m.group(1), m.group(2), m.group(3), path, tokens(body), i + 1))
                i += body.count("\n") + whole.count("\n", starts[i], open_at) + 1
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
            owner = self.owner(f, toks, k - 2)
            if owner:
                return [g for g in self.by_name.get(name, []) if g.cls == owner]
            owners = {g.cls for g in self.by_name.get(name, [])}
            return self.by_name.get(name, []) if len(owners) == 1 else []
        return [g for g in self.by_name.get(name, []) if g.cls == f.cls or g.cls is None]

    def owner(self, f, toks, k):
        """The class of the receiver ending at toks[k]: `this.m_x` (its
        field's) or a parameter of a class type; None if unknown."""
        if toks[k][0] != "word":
            return None
        if k >= 2 and toks[k - 1][1] == "." and toks[k - 2][1] == "this" and (k < 3 or toks[k - 3][1] != "."):
            return TYPES.get((f.cls, toks[k][1]))
        if k < 1 or toks[k - 1][1] != ".":
            name = toks[k][1]
            if name.startswith("m_") and name not in f.types:
                return TYPES.get((f.cls, name))
            if name in f.ltypes:
                return f.ltypes[name]
            return f.types.get(name) if name not in f.locals else None
        return None

    def type_of(self, f, st):
        """The class of a local's initializer: `new T()`, `this.m_f[i]`, a
        call that returns one; None if unknown."""
        words = [t[1] for t in st]
        if words[:1] == ["new"] and len(words) >= 2:
            return words[1]
        if words[-1:] == ["]"]:
            st = st[:opening(st, len(st) - 1)]
            words = [t[1] for t in st]
        if words[-1:] == [")"]:
            o = opening(st, len(st) - 1)
            if o >= 1 and st[o - 1][0] == "word":
                rets = {g.returns for g in self.targets(f, st, o - 1)}
                return rets.pop() if len(rets) == 1 and rets != {""} else None
            return None
        if st and chain_end(st, 0) == len(st) and st[-1][0] == "word":
            return self.owner(f, st, len(st) - 1)
        return None

    def note_local(self, f, st):
        """A `let` or `for … in` statement: its local's class."""
        words = [t[1] for t in st]
        if words[0] == "let" and len(words) >= 4 and words[2] == ":":
            f.ltypes[words[1]] = re.sub(r"^(?:array<)?w?ref<(\w+)>>?$", r"\1", "".join(words[3:words.index("=")] if "=" in words else words[3:]))
        elif words[0] == "let" and "=" in words:
            t = self.type_of(f, st[words.index("=") + 1:])
            if t:
                f.ltypes[words[1]] = t
        elif words[0] == "for" and len(words) >= 4 and words[2] == "in":
            t = self.type_of(f, st[3:])
            if t:
                f.ltypes[words[1]] = t

    def member(self, f, toks, a, b):
        """(class, field) of `x.field` or `this.m_x.field` at toks[a:b]: the
        receiver's class, else the one class that has such a Float field."""
        names = [t[1] for t in toks[a:b]]
        if len(names) < 3 or names[-2] != "." or toks[b - 1][0] != "word" or names[0] == "this" and len(names) == 3:
            return None
        if len(names) not in (3, 5):
            return None
        field = names[-1]
        cls = self.owner(f, toks, b - 3)
        if cls:
            return (cls, field) if field in self.fields.get(cls, {}) else None
        having = [c for c, fs in self.fields.items() if field in fs]
        return (having[0], field) if len(having) == 1 else None

    def var_clock(self, f, toks, a, b):
        """The clock of the variable the chain toks[a:b] names, if one."""
        names = [t[1] for t in toks[a:b]]
        if names and names[-1] == "]":  # an element: the array's
            b = opening(toks, b - 1)
            names = [t[1] for t in toks[a:b]]
        if len(names) == 3 and names[0] == "this" and names[1] == ".":
            return self.single(self.field_clock.get((f.cls, names[2])))
        if (key := self.member(f, toks, a, b)):
            return self.single(self.field_clock.get(key))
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
        """Token lists of f's statements (split at ; and braces), split once."""
        if f.statements is None:
            f.statements = list(self.split(f))
        return f.statements

    def prepared(self, f):
        """f's statements, each with its words, its place and its calls (where
        in it, their arguments): the same on every pass of run()."""
        if f.prepared is None:
            f.prepared = [(st, [t[1] for t in st], f"{rel(f.path)}:{f.start + st[0][2] - 1}",
                           [(k, args(st, k + 1)) for k, t in enumerate(st[:-1]) if t[0] == "word" and st[k + 1][1] == "("])
                          for st in self.statements(f)]
        return f.prepared

    def split(self, f):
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
                f.locals, f.ltypes = {}, {}
                for st, words, where, calls in self.prepared(f):
                    if words[0] in ("let", "for"):
                        self.note_local(f, st)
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
                        key = self.member(f, lhs, 0, len(lhs)) if lhs[-1:] and lhs[-1][1] != "]" else None
                        if field and field in self.fields.get(f.cls, {}):
                            changed |= self.add(self.field_clock, (f.cls, field), c, where)
                        elif key:
                            changed |= self.add(self.field_clock, key, c, where)
                        elif len(names) == 1 and c:
                            f.locals[names[0]] = c
                    if words[0] == "return" and f.returns_float:
                        c = self.expr(f, st[1:])
                        if c and self.func_clock.get(f) != c:
                            self.func_clock[f] = c if f not in self.func_clock else self.func_clock[f]
                            changed = True
                    for k, call_args in calls:
                        t = st[k]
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
            f.locals, f.ltypes = {}, {}
            comments = {t[2] for t in f.body if t[0] == "comment" and "clocks:" in t[1]}
            for st in self.statements(f):
                self.note_local(f, st)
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


    def sides(self, f, st, k):
        """The clocks of the operands on each side of the operator st[k]."""
        a = chain_start(st, k - 1)
        if st[a][1] == "(":  # a parenthesized expression
            left = self.expr(f, st[a + 1:k - 1])
        else:
            left = self.operand(f, st, a, k)
        j = k + 1
        if j < len(st) and st[j][1] == "(":
            right, end = self.expr(f, st[j + 1:close(st, j)]), close(st, j) + 1
        else:
            end = chain_end(st, j)
            right = self.operand(f, st, j, end)
        return left, right, end

    def restarted(self, f, st, k, end):
        """True if the function sets the time subtracted at st[k] (`now - X`)
        to the one it is subtracted from (`X = now`): a step since the
        last tick, not a timer."""
        a = chain_start(st, k - 1)
        left = [t[1] for t in st[a:k]]
        right = [t[1] for t in st[k + 1:end]]
        blocks = list(self.blocks(f))
        at = next((i for i, (_, other) in enumerate(blocks) if other is st or other == st), None)
        if at is None:
            return False
        for block, other in blocks[at + 1:]:
            words = [t[1] for t in other]
            if block == blocks[at][0] and "=" in words:
                e = words.index("=")
                if words[:e] == right and words[e + 1:] == left:
                    return True
        return False

    def blocks(self, f):
        """(block, statement) of f's statements: the block a number, the
        same for statements of one {} at the same level (not inside an if's
        or a loop's own braces)."""
        cur, stack, count = [], [0], 0
        for t in f.body:
            if t[0] == "comment":
                continue
            if t[1] in (";", "{", "}"):
                if cur:
                    yield stack[-1], cur
                cur = []
                if t[1] == "{":
                    count += 1
                    stack.append(count)
                elif t[1] == "}" and len(stack) > 1:
                    stack.pop()
            else:
                cur.append(t)
        if cur:
            yield stack[-1], cur

    def steps(self):
        """(where, text) of every frame's step, speed or short timer taken
        from a difference of two Float times: a Float clock past 65 536 s
        moves by 1/128 s (1/32 s past 262 144 s), as much as a frame."""
        out = []
        for f in self.funcs:
            f.locals = {}
            durations = set()
            comments = {t[2] for t in f.body if t[0] == "comment" and "steps:" in t[1]}
            for st in self.statements(f):
                self.note_local(f, st)
                words = [t[1] for t in st]
                if words[0] == "let" and "=" in words:
                    c = self.expr(f, st[words.index("=") + 1:])
                    if c:
                        f.locals[words[1]] = c
                found = []
                diffs = []
                for k, t in enumerate(st):
                    if t[1] != "-" or k == 0 or (st[k - 1][0] == "op" and st[k - 1][1] not in (")", "]")):
                        continue
                    left, right, end = self.sides(f, st, k)
                    if left and left == right:
                        diffs.append((k, end, left))
                if diffs and "=" in words:
                    e = words.index("=")
                    target = words[1] if words[0] == "let" else (words[0] if e == 1 else None)
                    if target and any(k > e for k, _, _ in diffs):
                        durations.add(target)
                for k, end, clock in diffs:
                    # (now - last) beside * or /, or inside a clamp that is
                    a = chain_start(st, k - 1)
                    group = a - 1
                    while group >= 1 and st[group][1] == "(" and st[group - 1][1] in ("MaxF", "MinF", "ClampF", "AbsF", "("):
                        group -= 2 if st[group - 1][1] != "(" else 1
                    before = st[group][1] if group >= 0 and st[group][1] != "(" else (st[group - 1][1] if group >= 1 else "")
                    if group >= 0 and st[group][1] == "(" and close(st, group) >= end and (close(st, group) == end or st[group - 1][1] in ("MaxF", "MinF", "ClampF", "AbsF")):
                        after_k = close(st, group) + 1
                    else:
                        after_k = end
                    after = st[after_k][1] if after_k < len(st) else ""
                    if before in ("*", "/") or after in ("*", "/"):
                        found.append((st[k][2], f"{clock} time difference in a step or a speed"))
                    elif after not in ("<", "<=", ">", ">=") and self.restarted(f, st, k, end):
                        found.append((st[k][2], f"{clock} time difference since the last tick: a frame's step"))
                    elif after in ("<", "<=", ">", ">=") and after_k + 1 < len(st) and st[after_k + 1][0] == "num" and 0.0 < float(st[after_k + 1][1]) < SHORT:
                        found.append((st[k][2], f"{clock} time difference against {st[after_k + 1][1]} s"))
                for k, t in enumerate(st):
                    if t[0] != "word" or t[1] not in durations or (k >= 1 and st[k - 1][1] == "."):
                        continue
                    if words[0] == "let" and k == 1:
                        continue
                    near = {st[k - 1][1] if k else "", st[k + 1][1] if k + 1 < len(st) else ""}
                    if near & {"*", "/", "*=", "/="}:
                        found.append((t[2], f"{t[1]} (a Float time difference) in a step or a speed"))
                    elif k + 2 < len(st) and st[k + 1][1] in ("<", "<=", ">", ">=") and st[k + 2][0] == "num" and 0.0 < float(st[k + 2][1]) < SHORT:
                        found.append((t[2], f"{t[1]} (a Float time difference) against {st[k + 2][1]} s"))
                for line, text in found:
                    if line in comments or line - 1 in comments:
                        continue
                    out.append((f"{rel(f.path)}:{f.start + line - 1}", f"{' '.join(words)[:120]}: {text}"))
        return sorted(set(out))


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
    for where, text in clocks.steps():
        out.append(f"{where}: {text} (TandemClock.Between of WorldSeconds or RealSeconds, or `// steps: WHY`)")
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
public class TandemWalk {
  private let m_game: GameInstance;
  private let m_last: Float;
  private let m_lastAt: Vector4;
  private let m_throttle: Float;
  private let m_exact: Double;
  public func Tick(at: Vector4) -> Void {
    let now = EngineTime.ToFloat(GameInstance.GetSimTime(this.m_game));
    let dt = now - this.m_last;
    this.m_last = now;
    let speed = Vector4.Distance(at, this.m_lastAt) / dt;
    if now - this.m_throttle < 0.0333 {
      return;
    }
    if now - this.m_throttle >= 5.0 {
      this.m_throttle = now;
    }
    let exact = TandemClock.WorldSeconds(this.m_game);
    let step = TandemClock.Between(this.m_exact, exact);
    this.m_exact = exact;
    let fine = Vector4.Distance(at, this.m_lastAt) / step;
  }
}
"""


def self_test(scratch):
    """StoryWorld's mix of 2026-12-05 is found, an excused line is not;
    a frame's step, a speed and a short timer from a Float clock are, an
    exact step and a timer of seconds are not."""
    folder = scratch / "scripts-clocks-self-test"
    folder.mkdir(parents=True, exist_ok=True)
    (folder / "Story.reds").write_text(SELF_TEST)
    found = findings(folder)
    ok = any("now < this . m_strandAt" in f and "world time < real time" in f for f in found) and not any("let since" in f for f in found)
    steps = [f for f in found if "time difference" in f]
    want = ["let dt = now - this . m_last: world time difference since the last tick", "/ dt: dt (a Float time difference) in a step", "against 0.0333 s"]
    ok = ok and all(any(w in f for f in steps) for w in want) and len(steps) == len(want)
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
