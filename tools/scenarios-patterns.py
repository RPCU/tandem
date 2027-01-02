#!/usr/bin/env python3
"""Check that every log pattern a scenario waits for can match a line the
game (or the mock player) can write, without the game.

A scenario (tools/scenarios/*.sh) reads the game's log with `expect 'RE'`,
`reject`, `at_most N`, `since | grep` (or `has`) and `query` (which waits for `test
query: WHAT ARGS = `), and the mock player's with
`expect_peer`, `expect_peer2` and `reject_peer`; a partner game's (two-game
scenarios) with `expect_partner`, `reject_partner` and `pquery`. A log line reworded in the
scripts or the plugin leaves its scenarios waiting for a line that never
comes, found only minutes into an in-game run.

The lines each side can write are collected as formats: literal text around
wildcards.
- Game: scripts/tandem/*.reds, behind "[script] ": every string expression
  (s"..." interpolations, "a" + x chains) and what Log*/Once calls are given;
  plugin/src and core/ C++: every std::format-style call (Log, log::Info...,
  std::format) and every other literal; the co-op notices, "coop notice:
  <English text of each Text.reds key> [<key>]", as TandemText.Say logs them.
- Mock player: peer/ (with its simulator) and core/ C++, the same way.
A value is followed where it is plain to see: a ternary between texts is one
of them; a local or field one of the texts assigned to it in its file (`+=`
and ArrayPush repeated); a parameter one of what its callers give it (in a
call followed, what that call gives it); a call to one of our functions one
of the texts it returns (Class.Func: that class's), to a native the texts
its C++ returns; an index into a list of texts one of them; TandemText's
text of a key the English text of that key (of any, the key not plain); a
C++ struct's text field, declared by one struct alone, what its brace inits
and assignments give it; a {} of std::format its argument (a format
passed in, a lambda's too: each text it can be). The scripts
print a Float as 60.000000, an Int as digits, a Bool as true or false
(types from the declarations); C++'s {:.1f} is digits with one decimal, {:x}
hexadecimal.
Any other value is a wildcard of at most three words, none ending with a
colon (a name, a number, a record, not a sentence of the pattern); a line's
last one any number of words (a reason, a text). A long value is written
once and named where it is held (SHARED), so none is ever cut, however many
texts there are. A match only by a line whose values can make any text, its
own text without the words the pattern's topic begins with, is unproven,
reported as such.

A pattern passes when some format can produce a line in which it finds a
match: both become automata (the pattern through Python's regex parser, read
as grep -E reads it) and their product is searched. The match starts in the
format's own text, or, for a pattern with no ": ", at a wildcard that then
gives it one word ("tandem-peer left the session"): a value does not hold
the words a pattern begins with. Only formats with a quarter of the
pattern's literal trigrams, or whose own text the pattern holds all of,
are tried. A shell variable in a pattern ($x)
matches anything. A pattern that matches no format is reported with the
formats nearest to it; one that grep -E reads otherwise (a \\d) is too.

Value shapes and roles: a script local typed by its own values (`c ? 0.0 :
f()` is a Float), an Int a ternary's condition says is not 0, and
FloatToStringPrec (no trailing zeros) print as they do; a number matched
only inside another topic's notice texts is no match; `expect_value V '~'
RE` holds no number the line building that value prints otherwise; a
variable set to one word (`$(… | cut -d' ' -fN)`) holds no space, and its
pattern must match with each Class.Func(...) read as that class's own; an
awaited line said once per game run (`if !this.m_x { this.m_x = true; …`,
never false again) may be behind the mark (testing.md, "What the game runs
caught").

What was read is kept in ~/.cache/tandem/patterns, under a hash of this file,
Python's version and every source file: the formats, and the scenarios that
passed against them (a hash of each). A run looks only at the scenarios that
have not (none: a second); a change to any of these files starts afresh.
TANDEM_CHECKS=always, or -v, looks at every scenario.

Usage: tools/scenarios-patterns.py [-v] [SCENARIO.sh...]   (exit 1 on a finding)
"""

import gc
import hashlib
import marshal
import os
import re
import sys
from functools import lru_cache
from pathlib import Path

try:
    import re._constants as C
    import re._parser as P
except ImportError:  # Python < 3.11
    import sre_constants as C
    import sre_parse as P

ROOT = Path(__file__).resolve().parent.parent
VAR = "\ue000"  # a shell expansion inside a pattern
WORD_VARS = {}  # a character standing for a variable that holds one word -> its class


def word_var(regex):
    """The character a one-word variable of that class stands as in a pattern."""
    for c, r in WORD_VARS.items():
        if r == regex:
            return c
    c = chr(0xE010 + len(WORD_VARS))
    WORD_VARS[c] = regex
    return c
OTHER = "\uffff"  # every character no format or pattern names

# Wildcards, as regexes. A value: up to three words, none ending with a
# colon (so no ": " inside).
WORD = r"[^ \n]*[^ \n:]"  # a word that does not end with a colon
# (The only capturing group of a format: its automaton knows the wildcard.)
GENERIC = r"((?:" + WORD + r"(?: " + WORD + r"){0,2})?)"
# A line's last value may be a sentence (a reason, a text): any number of words.
TAIL = r"((?:" + WORD + r"(?: " + WORD + r")*)?)"
INT = r"-?[0-9]+"
FLOAT = r"-?[0-9]+\.[0-9]{6}"
BOOL = r"(?:true|false)"
HEX = r"(?:0x)?[0-9a-fA-F]+"
# An Int a ternary's condition says is not 0 (`n != 0u ? s", n \(n)" : ""`:
# pair-remote-own-car waited for ", shared vehicle 0", b29).
NONZERO = r"-?[1-9][0-9]*"
# FloatToStringPrec(x, N): no trailing zeros (2.0 at 2 digits is "2":
# hostworld-leave waited for "upgraded 2.00", 2026-11-30).
PREC = r"-?[0-9]+(?:\.[0-9]*[1-9])?"
NUMBERS = {INT: "an Int", FLOAT: "a Float (six decimals)", NONZERO: "an Int, not 0", PREC: "FloatToStringPrec's (no trailing zeros)"}
# A value whose regex passes LONG is written here once: a character of its own
# stands for it in the regex of whatever holds it, itself shared or not. So a
# value holds every text it can be, whatever their number (a limit on its
# length dropped the longest ones: raised four times as Text.reds grew, each
# time after scenarios had failed on texts that were there).
LONG = 1500
SHARED = []  # the regexes
NAMES = {}  # a regex -> its character
FIRST_NAME = 0xF0000  # (private use: in no source)


def share(regex):
    """A regex, or the character that stands for it."""
    if len(regex) <= LONG:
        return regex
    if regex not in NAMES:
        NAMES[regex] = chr(FIRST_NAME + len(SHARED))
        SHARED.append(regex)
    return NAMES[regex]


def shared(c):
    """The regex a character stands for."""
    return SHARED[ord(c) - FIRST_NAME]


NAME = re.compile("[\U000F0000-\U0010FFFD]")


def spelt(regex):
    """A regex with nothing shared (for Python's re)."""
    while NAME.search(regex):
        regex = NAME.sub(lambda m: shared(m.group()), regex)
    return regex


def rewritten(regex, change, done=None):
    """change(regex), and of all that it shares."""
    done = {} if done is None else done

    def of(m):
        c = m.group()
        if c not in done:
            done[c] = share(rewritten(shared(c), change, done))
        return done[c]

    return NAME.sub(of, change(regex))


_holds = {}  # a text -> {a shared regex's character: does it hold it?}


def holds(regex, what):
    """Is the text in a regex, or in one it shares?"""
    done = _holds.setdefault(what, {})
    if what in regex:
        return True
    for c in set(NAME.findall(regex)):
        if c not in done:
            done[c] = holds(shared(c), what)
        if done[c]:
            return True
    return False


# Words no line holds, for a format whose values can be any text (Checker).
UNIVERSAL = ("qzxjv", "kqwzx", "zvqjk", "wqzkx", "jvqzx", "xkzqw")
INT_TYPES = {"Int8", "Int16", "Int32", "Int64", "Uint8", "Uint16", "Uint32", "Uint64"}
# Vanilla and Codeware functions whose result is a number.
NUMERIC = {
    "ArraySize": INT, "EnumInt": INT, "StrLen": INT, "RoundF": INT, "FloorF": INT, "CeilF": INT,
    "RandRange": INT, "Clamp": INT, "Min": INT, "Max": INT, "StringToInt": INT,
    "RandRangeF": FLOAT, "AbsF": FLOAT, "MinF": FLOAT, "MaxF": FLOAT, "ClampF": FLOAT, "SqrtF": FLOAT,
    "Distance": FLOAT, "Distance2D": FLOAT, "Length": FLOAT, "ToFloat": FLOAT, "GetFloat": FLOAT,
    "StringToFloat": FLOAT, "FloatToStringPrec": PREC,
}
TEXT_CALLS = {"English", "Get", "F", "FE", "T"}  # TandemText's: a key's text
CPP_INTS = {"int", "unsigned", "uint8_t", "uint16_t", "uint32_t", "uint64_t", "int8_t", "int16_t",
            "int32_t", "int64_t", "size_t", "long"}
C_FORMATS = {"Log", "Info", "Warn", "Debug", "Always", "Error", "format", "println"}
R_LOGS = re.compile(r"Log\w*|Once")
TEXTS = ""  # the regex of every TandemText text (collect)
NOT_FUNCS = {"if", "for", "while", "switch", "catch", "return", "sizeof", "decltype", "else", "do"}


class Val:
    """A string value: its regex and how it reads (… for what varies)."""

    __slots__ = ("regex", "text", "plain", "letters", "alts", "options", "last")

    def __init__(self, regex, text, plain=False, letters=0, alts=None, options=None, last=None):
        self.regex, self.text, self.plain = regex, text, plain
        self.letters = letters  # of its own text, whatever it is
        self.alts = alts  # the texts it can be, when each is plain
        self.options = options  # the values it is one of (either)
        self.last = last  # the value it ends with (concat)

    @staticmethod
    def lit(text):
        return Val(re.escape(text), text, True, sum(c.isalpha() for c in text), (text,))


WILD = Val(GENERIC, "…")


def typed(regex):
    return Val(regex, "…")


def concat(vals):
    vals = list(vals)
    plain = all(v.plain for v in vals)
    ends = [v.last or v for v in vals if v.regex]
    return Val("".join(v.regex for v in vals), "".join(v.text for v in vals), plain,
               sum(v.letters for v in vals), ("".join(v.text for v in vals),) if plain else None,
               last=ends[-1] if ends else None)


def within_wild(v):
    """Does a plain wildcard give all v can be, v holding no text of its
    own? (A number, a Bool, another wildcard; a text stays, its words are
    the format's, 2026-12-06.)"""
    if v.regex in (GENERIC, INT, FLOAT, BOOL, NONZERO, PREC, HEX):
        return True
    return bool(v.options) and all(within_wild(o) for o in v.options)


def either(vals):
    seen, out = set(), []
    for v in vals:
        for one in v.options or (v,):  # (one of one of: one of)
            if one.regex not in seen:
                seen.add(one.regex)
                out.append(one)
    # Beside a wildcard, a number or another wildcard is said by it (once,
    # values nested ten deep were each "… or a number", 35000 characters).
    if GENERIC in seen and len(out) > 1:
        out = [WILD] + [v for v in out if not within_wild(v)]
    if len(out) <= 1:
        return out[0] if out else WILD
    regex = "(?:" + "|".join(v.regex for v in out) + ")"
    short = all(v.plain and len(v.text) <= 30 for v in out) and len(out) <= 4
    alts = tuple(a for v in out for a in v.alts) if all(v.alts for v in out) else None
    return Val(share(regex), "(" + "|".join(v.text for v in out) + ")" if short else "…", False, min(v.letters for v in out), alts,
               tuple(out))


# ---------------------------------------------------------------- sources
OPS = r"\+=|<<|==|!=|&&|\|\||->|::|<=|>=|-="
# The next token: blanks, a comment, a string without escapes, the start of
# another string, a number, a word, an operator.
TOKEN = {
    True: re.compile(r"(\s+)|//[^\n]*|(/\*)|([sntr]?)\"(?:([^\"\\\n]*)\")?|([0-9][\w.]*)|(\w+)|(" + OPS + r"|.)", re.S),
    False: re.compile(r"(\s+)|//[^\n]*|(/\*|R\"|')|()\"(?:([^\"\\\n]*)\")?|([0-9][\w.']*)|(\w+)|(" + OPS + r"|.)", re.S),
}


def tokens(text, reds):
    """(kind, value, line): strings, names, words, numbers, operators."""
    out, i, n, line, match = [], 0, len(text), 1, TOKEN[reds].match
    while i < n:
        m = match(text, i)
        kind, start, i = m.lastindex, i, m.end()
        if kind == 6:
            out.append(("word", m.group(6), line))
        elif kind == 7:
            out.append(("op", m.group(7), line))
        elif kind == 1:
            line += m.group(1).count("\n")
        elif kind == 5:
            out.append(("num", m.group(5), line))
        elif kind == 4:
            out.append(("str" if m.group(3) in ("", "s") else "name", [m.group(4)], line))
        elif kind == 3:  # escapes, interpolations, no end on its line
            prefix = m.group(3)
            parts, i = string(text, start + len(prefix), reds and prefix == "s")
            out.append(("str" if prefix in ("", "s") else "name", parts, line))
            line += text.count("\n", start, i)
        elif kind == 2 and m.group(2) == "/*":
            j = text.find("*/", start + 2)
            i = n if j < 0 else j + 2
            line += text.count("\n", start, i)
        elif kind == 2 and m.group(2) == "'":
            j = start + 1
            while j < n and text[j] != "'":
                j += 2 if text[j] == "\\" else 1
            out.append(("num", text[start:j + 1], line))
            i = j + 1
        elif kind == 2:  # R"delim( ... )delim"
            end = text.find("(", start)
            delim = ")" + text[start + 2:end] + '"'
            close = text.find(delim, end)
            out.append(("str", [text[end + 1:close]], line))
            line += text.count("\n", start, close)
            i = close + len(delim)
    return out


_interpolated = {}


def interpolated(text):
    """The tokens of an interpolation's expression, kept (\\(name) is in
    hundreds of lines)."""
    if text not in _interpolated:
        _interpolated[text] = tokens(text, True)
    return _interpolated[text]


def string(text, i, interpolated):
    """The parts of the string literal at text[i] == '"' (interpolations as
    ("expr", text)), and the index after it."""
    parts, buf, i = [], [], i + 1
    while i < len(text) and text[i] != '"':
        if text[i] == "\\" and i + 1 < len(text):
            nxt = text[i + 1]
            if interpolated and nxt == "(":
                depth, j = 1, i + 2
                while depth and j < len(text):
                    if text[j] == '"':
                        _, j = string(text, j, True)
                        continue
                    depth += {"(": 1, ")": -1}.get(text[j], 0)
                    j += 1
                parts.append("".join(buf))
                buf = []
                parts.append(("expr", text[i + 2:j - 1]))
                i = j
                continue
            buf.append({"n": "\n", "t": "\t"}.get(nxt, nxt))
            i += 2
            continue
        if text[i] == "\n":
            break
        buf.append(text[i])
        i += 1
    parts.append("".join(buf))
    return parts, i + 1


def matching(toks, i):
    """The index of the bracket closing the one at toks[i]."""
    pairs = {"(": ")", "[": "]", "{": "}"}
    opening, closing, depth = toks[i][1], pairs[toks[i][1]], 0
    for j in range(i, len(toks)):
        if toks[j][0] == "op":
            if toks[j][1] == opening:
                depth += 1
            elif toks[j][1] == closing:
                depth -= 1
                if not depth:
                    return j
    return len(toks) - 1


def opening(toks, close):
    """The index of the bracket opening the one at toks[close]."""
    pairs = {")": "(", "]": "[", "}": "{"}
    depth = 0
    for j in range(close, -1, -1):
        if toks[j][0] != "op":
            continue
        if toks[j][1] == toks[close][1]:
            depth += 1
        elif toks[j][1] == pairs[toks[close][1]]:
            depth -= 1
            if not depth:
                return j
    return -1


def split_top(toks, seps):
    """toks split at the top level on the operators seps."""
    out, depth, start = [], 0, 0
    for k, (kind, value, _) in enumerate(toks):
        if kind != "op":
            continue
        if value in "([{":
            depth += 1
        elif value in ")]}":
            depth -= 1
        elif depth == 0 and value in seps:
            out.append(toks[start:k])
            start = k + 1
    out.append(toks[start:])
    return out


COMPARED = ("==", "!=", "<=", ">=", "&&", "||")
COMPUTED = ("-", "*", "/", "%")


def comparisons(toks):
    """toks with the brackets of Cast<T> and array<T> out of the way."""
    out, k = [], 0
    while k < len(toks):
        if toks[k][1] == "<" and k + 2 < len(toks) and toks[k + 1][0] == "word" and toks[k + 2][1] == ">":
            out.append(("word", toks[k + 1][1], toks[k][2]))
            k += 3
            continue
        out.append(toks[k])
        k += 1
    return out


def expression_end(toks, i, stops=(";",)):
    """The end of the expression starting at toks[i]."""
    depth = 0
    for j in range(i, len(toks)):
        kind, value, _ = toks[j]
        if kind != "op":
            continue
        if value in "([{":
            depth += 1
        elif value in ")]}":
            if depth == 0:
                return j
            depth -= 1
        elif depth == 0 and value in stops:
            return j
    return len(toks)


class World:
    """What all the sources say: types, the texts our functions return."""

    def __init__(self):
        self.names, self.funcs, self.fields = {}, {}, {}
        self.returns = {}  # (scripts?, function name) -> [(source, tokens)]
        self.calls = {}  # (scripts?, function name) -> [(source, arguments)]
        self.natives = set()  # the scripts' native functions that give a String
        self.texts = WILD  # any TandemText text
        self.keyed = {}  # a Text.reds key -> its English text
        # C++ structs: name -> [its fields, (name, holds text?)] per
        # definition; their brace inits (source, struct, arguments); what
        # x.field = ... gives a field (source, expression); per field, the
        # values it is given (member).
        self.structs, self.inits, self.assigned, self.members = {}, [], {}, {}
        self.set = {}  # a script object's field -> what x.field = ... gives it
        self.owners = self.given = None  # a field -> the structs that declare it; a struct -> its inits
        self.busy = set()  # the fields being followed

    def member(self, field):
        """What a C++ struct's text field is given (`events::JoinRefused{
        hello.name, compat::RefusalForHost(...)}` read in `e.notice`), when
        a single struct of one definition declares a field of that name."""
        if field in self.members:
            return self.members[field]
        self.members[field] = None  # (while it is being found)
        if self.owners is None:  # (every source read)
            self.owners = {}
            for name, defs in self.structs.items():
                for f in {f for d in defs for f, _ in d}:
                    self.owners.setdefault(f, []).append((name, defs[0]))
            self.given = {}
            for source, name, args in self.inits:
                self.given.setdefault(name, []).append((source, args))
        owners = self.owners.get(field, ())
        found = None
        if len(owners) == 1 and len(self.structs[owners[0][0]]) == 1:
            struct, fields = owners[0]
            index = [f for f, _ in fields].index(field)
            if fields[index][1]:
                found = list(self.assigned.get(field, ()))
                for source, args in self.given.get(struct, ()):
                    if index < len(args) and not any(a and a[0][1] == "." for a in args):
                        found.append((source, args[index]))
        self.members[field] = found
        return found

    def declare(self, text, names=None):
        """The types text declares (into names, else the world's)."""
        names = self.names if names is None else names
        text = re.sub(r"//[^\n]*|/\*.*?\*/", "", text, flags=re.S)
        for name, kind, inner in re.findall(r"\b(\w+)\s*:\s*(array<\s*(\w+)\s*>|\w+)", text):
            names.setdefault(name, set()).add(("[]" + inner) if inner else kind)
        for name, kind in re.findall(r"\blet\s+(\w+)\s*=\s*(-?[0-9]+\.[0-9]+|-?[0-9]+)\s*;", text):
            names.setdefault(name, set()).add("Float" if "." in kind else "Int32")
        if names is not self.names:
            return
        for name, kind in re.findall(r"\blet\s+(\w+)\s*:\s*(\w+)\s*;", text):
            self.fields.setdefault(name, set()).add(kind)
        for name, kind in re.findall(r"\bfunc\s+(\w+)\s*\([^)]*\)\s*->\s*(\w+)", text, re.S):
            self.funcs.setdefault(name, set()).add(kind)
        self.natives.update(re.findall(r"\bnative\s+func\s+(\w+)\s*\([^)]*\)\s*->\s*String\b", text, re.S))

    @staticmethod
    def regex(kind):
        if kind in ("Float", "Double"):
            return FLOAT
        if kind in INT_TYPES:
            return INT
        if kind == "Bool":
            return BOOL
        return None

    def typed_name(self, name, indexed=False, local=None, field=False):
        kinds = (field and self.fields.get(name)) or (local or {}).get(name) or self.names.get(name, set())
        if len(kinds) != 1:
            return None
        kind = next(iter(kinds))
        if indexed:
            kind = kind[2:] if kind.startswith("[]") else ""
        return self.regex(kind)


class Source:
    """One source file: its tokens, what its names are given, its lines."""

    def __init__(self, path, text, reds, world):
        self.path, self.reds, self.world = path, reds, world
        self.toks = tokens(text, reds)
        self.vars = {}  # name -> [(op, tokens)]
        self.params = {}  # name -> {(function, index)}
        self.memo, self.busy = {}, set()
        self.frames = []  # per call followed: its parameters' values there
        self.names = {}
        self.nonzero = None  # an Int a ternary's condition says is not 0
        self.latched = {}  # token index -> the field a once-only block is latched by
        if reds:
            self.latches()
        if reds:
            world.declare(text, self.names)
        else:
            self.structs()
        self.scan()

    def structs(self):
        """The C++ structs this file defines: their fields in order."""
        toks = self.toks
        for k in range(len(toks) - 2):
            if toks[k][1] not in ("struct", "class") or toks[k + 1][0] != "word":
                continue
            j = k + 2
            while j < len(toks) and toks[j][1] not in ("{", ";", "(", ")"):
                j += 1  # (final, : base)
            if j >= len(toks) or toks[j][1] != "{":
                continue
            close = matching(toks, j)
            fields, decl, depth = [], [], 0
            for tok in toks[j + 1:close]:
                if tok[1] in ("{", "(", "["):
                    depth += 1
                elif tok[1] in ("}", ")", "]"):
                    depth -= 1
                    if depth == 0 and tok[1] == "}" and any(t[1] == "(" for t in decl):
                        decl = []  # a function's body
                        continue
                if depth == 0 and tok[1] == ";":
                    head = decl[:next((n for n, t in enumerate(decl) if t[1] in ("=", "{")), len(decl))]
                    words = [t[1] for t in head if t[0] == "word"]
                    if words and not any(t[1] in ("(", ":") for t in head) and words[0] not in ("using", "static", "friend", "typedef", "enum", "struct", "class"):
                        texts = {"string", "string_view"} & set(words) or ("char" in words and any(t[1] == "*" for t in head))
                        fields.append((words[-1], bool(texts)))
                    decl = []
                    continue
                decl.append(tok)
            self.world.structs.setdefault(toks[k + 1][1], []).append(fields)

    def where(self, line):
        return f"{self.path}:{line}"

    def scan(self):
        toks, stack, classes = self.toks, [], []
        for k, (kind, value, _) in enumerate(toks):
            if kind == "op" and value == "{":
                stack.append(self.function_at(k))
                classes.append(self.class_at(k))
            elif kind == "op" and value == "}" and stack:
                stack.pop()
                classes.pop()
            elif kind == "word" and value == "return":
                owner = next((name for name in reversed(stack) if name), None)
                end = expression_end(toks, k + 1)
                if owner and end > k + 1:
                    self.world.returns.setdefault((self.reds, owner), []).append((self, toks[k + 1:end]))
                    cls = next((name for name in reversed(classes) if name), None)
                    if self.reds and cls:
                        self.world.returns.setdefault((True, cls + "." + owner), []).append((self, toks[k + 1:end]))
            elif kind == "word" and k + 1 < len(toks):
                if toks[k + 1][1] == "(" and value not in NOT_FUNCS and not (self.reds and k and toks[k - 1][1] == "func"):
                    close = matching(toks, k + 1)
                    args = split_top(toks[k + 2:close], [","])
                    self.world.calls.setdefault((self.reds, value), []).append((self, args))
                    if self.reds and value == "ArrayPush" and len(args) == 2 and len(args[0]) == 1:
                        self.vars.setdefault(args[0][0][1], []).append(("push", args[1]))
                if not self.reds and toks[k + 1][1] == "{" and not (k and toks[k - 1][1] in ("struct", "class", "enum", "namespace", "union")):
                    close = matching(toks, k + 1)
                    self.world.inits.append((self, value, split_top(toks[k + 2:close], [","])))
                if self.reds and k and toks[k - 1][1] == "." and toks[k + 1][1] == "=":
                    self.world.set.setdefault(value, []).append((self, toks[k + 2:expression_end(toks, k + 2)]))
                if not self.reds and k and toks[k - 1][1] in (".", "->"):
                    # A member (x.f = v), or a designated initializer ({.f = v, ...})
                    if toks[k + 1][1] == "=":
                        designated = k >= 2 and toks[k - 1][1] == "." and toks[k - 2][1] in ("{", ",")
                        end = expression_end(toks, k + 2, (";", ",") if designated else (";",))
                        self.world.assigned.setdefault(value, []).append((self, toks[k + 2:end]))
                    continue
                self.assignment(k)

    def class_at(self, k):
        """The name of the class whose body opens at toks[k], if one does."""
        toks, j = self.toks, k - 1
        while j >= 1 and toks[j][0] == "word" and toks[j - 1][1] != "class":
            j -= 1
        return toks[j][1] if self.reds and j >= 1 and toks[j][0] == "word" and toks[j - 1][1] == "class" else None

    def function_at(self, k):
        """The name of the function whose body opens at toks[k], if one does."""
        toks, j = self.toks, k - 1
        while j >= 0 and (toks[j][0] == "word" or toks[j][1] in ("->", "::", "<", ">", "&", "*", ",")) and toks[j][1] not in NOT_FUNCS:
            j -= 1
        if j < 0 or toks[j][1] != ")":
            if j >= 0 and toks[j][1] == "]" and not self.reds:  # [&] { ... }
                return self.lambda_name(j)
            return None
        j = opening(toks, j)
        if j <= 0:
            return None
        start = j
        before = j - 1
        if toks[before][1] == ">" and not self.reds:  # [n]<typename... A>(A... a) {
            depth = 0
            while before >= max(j - 40, 0) and not (toks[before][1] == "<" and depth == 1):
                if toks[before][0] == "op":
                    depth += {">": 1, "<": -1}.get(toks[before][1], 0)
                before -= 1
            before = before - 1 if before >= 1 and toks[before - 1][1] == "]" else j - 1
        if toks[before][1] == "]" and not self.reds:
            name = self.lambda_name(before)
            if name:  # (its parameters: what its calls give them, config.cpp's Bad)
                self.parameters(name, start)
            return name
        if self.reds and not (j >= 2 and toks[j - 2][1] == "func"):
            return None  # if Equals(a, b) {
        if toks[before][0] == "word" and toks[before][1] not in NOT_FUNCS:
            self.parameters(toks[before][1], start)
            return toks[before][1]
        return None

    def parameters(self, function, start):
        """The parameters of the function whose list opens at toks[start]."""
        toks = self.toks
        follows = (":",) if self.reds else (",", ")", "=")
        close = matching(toks, start)
        header = [a for a in split_top(toks[start + 1:close], [","]) if a]
        for index, arg in enumerate(header):
            names = [t[1] for t, nxt in zip(arg, arg[1:] + [("op", ")", 0)]) if t[0] == "word" and nxt[1] in follows]
            if names:
                self.params.setdefault(names[0], set()).add((function, index))

    def lambda_name(self, j):
        toks = self.toks
        j = opening(toks, j)
        if j >= 2 and toks[j - 1][1] == "=" and toks[j - 2][0] == "word":
            return toks[j - 2][1]
        return None

    def assignment(self, k):
        toks = self.toks
        name, j = toks[k][1], k + 1
        if self.reds and toks[j][1] == ":" and k and toks[k - 1][1] == "let":
            while j < len(toks) and toks[j][1] not in ("=", ";"):
                j += 1
        elif not self.reds and toks[j][1] == "[" and k and toks[k - 1][0] in ("word", "op"):
            j = matching(toks, j) + 1
        if j >= len(toks):
            return
        op = toks[j][1]
        if toks[j][0] == "op" and op in ("=", "+="):
            start = j + 1
            if start < len(toks) and toks[start][1] == "[" and not self.reds:
                return  # a lambda: its returns are seen
            end = expression_end(toks, start)
            self.vars.setdefault(name, []).append((op, toks[start:end]))
        elif self.reds and k and toks[k - 1][1] == "for" and op == "in":
            end = expression_end(toks, j + 1, ("{",))
            self.vars.setdefault(name, []).append(("in", toks[j + 1:end]))

    # ---- values
    def value(self, toks, depth=0):
        """What the expression toks can be, as text."""
        while len(toks) >= 2 and toks[0][1] == "(" and matching(toks, 0) == len(toks) - 1:
            toks = toks[1:-1]
        if not toks or depth > 8:
            return WILD
        ops = {t[1] for t in toks if t[0] == "op"}  # (split only on what is there)
        if "?" in ops and len(split_top(toks, ["?"])) > 1:
            branches = self.ternary(toks)
            if branches:
                # (cond ? then : else: then sees what cond says of a number)
                cond = toks[:len(toks) - len(branches[0]) - len(branches[1]) - 2]
                said = self.nonzero
                m = re.fullmatch(r"(\w+(?:\.\w+)*)(?:!=0u?|>0u?)", "".join(t[1] if isinstance(t[1], str) else "\0" for t in cond))
                self.nonzero = m.group(1) if m and self.reds else None
                vals = [self.value(branches[0], depth + 1)]
                self.nonzero = said
                vals.append(self.value(branches[1], depth + 1))
                return self.one_type(vals) or either(vals)
        if toks[0][1] == "!" or not ops.isdisjoint(COMPARED) and len(split_top(toks, COMPARED)) > 1:
            return typed(BOOL)
        if self.reds and ("<" in ops or ">" in ops) and len(split_top(comparisons(toks), ["<", ">"])) > 1:
            return typed(BOOL)
        pieces = split_top(toks, ["+"]) if "+" in ops else ()
        if len(pieces) > 1 and all(pieces):
            vals = [self.value(p, depth + 1) for p in pieces]
            if any(any(t[0] == "str" for t in p) or " " in v.text or v.plain for p, v in zip(pieces, vals)):
                return concat(vals)
            return self.numeric(vals)
        pieces = split_top(toks, COMPUTED) if not ops.isdisjoint(COMPUTED) else ()
        if len(pieces) > 1 and all(pieces):
            return self.numeric([self.value(p, depth + 1) for p in pieces])
        if all(t[0] == "str" for t in toks):
            return concat(self.literal(t[1], depth) for t in toks)
        if len(toks) == 1 and toks[0][0] == "num":
            return typed(FLOAT if "." in toks[0][1] and self.reds else INT)
        last = toks[-1]
        if last[1] == ")":
            at = opening(toks, len(toks) - 1)
            if at > 0:
                return self.call(toks, at, depth)
            return WILD
        if last[1] == "]":
            at = opening(toks, len(toks) - 1)
            if at > 0 and toks[at - 1][0] == "word":
                name = toks[at - 1][1]
                if name in self.vars or name in self.params:
                    return self.var(name, depth)
                if self.reds and (r := self.world.typed_name(name, indexed=True, local=self.names)):
                    return typed(r)
                return WILD
            if at == 0 and self.reds:  # a list of texts
                return either([self.value(p, depth + 1) for p in split_top(toks[1:-1], [","]) if p])
            return WILD
        if last[1] == "}" and toks[0][1] == "{" and not self.reds:
            return either([self.value(p, depth + 1) for p in split_top(toks[1:-1], [","]) if p])
        if last[0] == "word" and all(t[0] == "word" or t[1] in (".", "->", "::", "&", "*") for t in toks):
            name = last[1]
            # A local, a parameter or this.field; another object's field: by type.
            plain = len(toks) == 1 or (self.reds and toks[0][1] == "this" and len(toks) == 3)
            if len(toks) == 1 and self.frames and name in self.frames[-1]:
                return self.frames[-1][name]
            if plain and (name in self.vars or name in self.params):
                return self.var(name, depth)
            if self.reds and (r := self.world.typed_name(name, local=self.names, field=len(toks) > 1)):
                return typed(r)
            # A field of another object: of a script's (a String), what any
            # script gives a field of that name (item.label, a settings row's
            # "Friendly fire: off", read in the page's items: settings-page).
            if len(toks) >= 3 and toks[-2][1] in (".", "->") and name not in self.world.busy \
                    and (given := self.world.set.get(name) if self.reds and self.world.fields.get(name) == {"String"}
                         else None if self.reds else self.world.member(name)):
                # (a field is a step of no depth, said once on the way)
                vals = [WILD]  # (and what the collector does not see: a copy)
                self.world.busy.add(name)
                for source, expr in given[:60]:
                    source.frames.append({})
                    vals.append(source.value(expr, depth))
                    source.frames.pop()
                self.world.busy.discard(name)
                return either(vals)
        return WILD

    def ternary(self, toks):
        """(then, else) of the ternary toks is, if it is one."""
        depth, seen, nested = 0, False, 0
        for k, (kind, value, _) in enumerate(toks):
            if kind != "op":
                continue
            if value in "([{":
                depth += 1
            elif value in ")]}":
                depth -= 1
            elif depth == 0 and value == "?":
                if not seen:
                    seen, cond = True, k
                else:
                    nested += 1
            elif depth == 0 and value == ":" and seen:
                if nested:
                    nested -= 1
                else:
                    return toks[cond + 1:k], toks[k + 1:]
        return None

    def one_type(self, vals, name=None, declared_only=False):
        """A script value has one type: a number's (or Bool's), when one of
        the texts it can be is typed that way and the rest are unknown
        (`let seconds = c ? 0.0 : ps.GetDistractionDuration(a)`: a Float,
        printed 0.000000; pair-device-steam waited for "0 s", b29). A name
        declared in the file with another type is left alone; one with no
        value of its own takes its one declared type (a parameter)."""
        if not self.reds:
            return None
        declared = {self.world.regex(k) for k in self.names.get(name, ())} if name is not None else set()
        if declared_only:
            kinds = declared if declared in ({INT}, {FLOAT}, {BOOL}) else set()
        else:
            kinds = {v.regex for v in vals if v.regex in (INT, FLOAT, BOOL)}
            if len(kinds) != 1 or not all(v.regex in kinds or v is WILD for v in vals):
                return None
            if declared and declared != kinds:
                return None
        return typed(next(iter(kinds))) if len(kinds) == 1 else None

    @staticmethod
    def numeric(vals):
        if any(v.regex == FLOAT for v in vals):
            return typed(FLOAT)
        if all(v.regex == INT for v in vals):
            return typed(INT)
        return WILD

    def literal(self, parts, depth):
        if not self.reds:
            return Val.lit(parts[0])
        vals = []
        for p in parts:
            if isinstance(p, tuple) and self.nonzero and re.sub(r"\s", "", p[1]) == self.nonzero:
                vals.append(typed(NONZERO))
            elif isinstance(p, tuple):
                vals.append(self.value(interpolated(p[1]), depth + 1))
            elif p:
                vals.append(Val.lit(p))
        return concat(vals) if vals else Val.lit("")

    def call(self, toks, at, depth):
        said, self.nonzero = self.nonzero, None  # (a condition of here, not of there)
        try:
            return self.call_of(toks, at, depth)
        finally:
            self.nonzero = said

    def call_of(self, toks, at, depth):
        name = toks[at - 1][1]
        args = [a for a in split_top(toks[at + 1:-1], [","]) if a]
        if self.reds:
            if name in TEXT_CALLS and at >= 3 and toks[at - 3][1] == "TandemText":
                return self.text_of(name, args, depth)
            if name == ">" and at >= 2:  # Cast<Float>(x)
                return typed(self.world.regex(toks[at - 2][1]) or GENERIC)
            if name in NUMERIC:
                return typed(NUMERIC[name])
            if name == "StrSplit" and args:  # its lines, read as one
                return self.value(args[0], depth + 1)
        else:
            if name == "format" and args:
                return self.format_call(args, depth)
            if name in ("string", "string_view", "CString") and len(args) == 1:
                return self.value(args[0], depth + 1)
            if name in ("c_str", "data") and not args and at >= 3 and toks[at - 2][1] == ".":
                return self.value(toks[:at - 2], depth + 1)
            if name in ("to_string", "size", "count", "ssize"):
                return typed(INT)
            if name == ">" and at >= 2 and toks[at - 2][1] in CPP_INTS:  # static_cast<int>(x)
                return typed(INT)
        returns = self.world.returns.get((self.reds, name))
        # Class.Func(...): that class's function, not every class's of that
        # name (TandemDevices.Name gave the devices' lines every notice's
        # text: pair-remote-camera's "at camera $camera: " matched, b29;
        # TandemLights.Name, every Name's texts: too long to follow,
        # 2026-12-06).
        if self.reds and at >= 3 and toks[at - 2][1] == "." and toks[at - 3][0] == "word":
            returns = self.world.returns.get((True, toks[at - 3][1] + "." + name), returns)
        # A native that gives a String: what its C++ returns
        # (TandemWorldOverlay.StateReport(): "world state: … world nodes set
        # by quests, …", pair-hostworld-nodes).
        if self.reds and not returns and name in self.world.natives:
            returns = self.world.returns.get((False, name))
        if returns and depth < 6:
            vals = []
            for source, ret in returns[:24]:
                key = (name, id(ret))
                if key in source.busy:
                    vals.append(WILD)
                    continue
                source.busy.add(key)
                # Its parameters, what this call gives them (Text(x)'s text: x).
                given = {}
                for param, uses in source.params.items():
                    for function, index in uses:
                        if function == name and index < len(args):
                            given[param] = self.value(args[index], depth + 1)
                source.frames.append(given)
                vals.append(source.value(ret, depth + 2))
                source.frames.pop()
                source.busy.discard(key)
            if len(returns) > 24:
                vals.append(WILD)
            return either(vals)
        kinds = self.world.funcs.get(name, set())
        if self.reds and len(kinds) == 1 and (r := self.world.regex(next(iter(kinds)))):
            return typed(r)
        return WILD

    def text_of(self, name, args, depth):
        """TandemText's text of a key: that key's, when the key is one of
        texts the collector sees ("Phone-Invite": "Ask … to join you",
        pair-phone-choices), else any key's."""
        index = 1 if name in ("T", "FE") else 0
        if index >= len(args):
            return self.world.texts
        key = self.value(args[index], depth + 1)
        keys = key.alts or ()
        if not keys or any(k not in self.world.keyed for k in keys):
            return self.world.texts
        return either([self.world.keyed[k] for k in keys])

    def var(self, name, depth):
        """What a local or field can be: one of its texts, then its += ones."""
        if name in self.memo:
            return self.memo[name]
        if name in self.busy or depth > 6:
            return WILD
        self.busy.add(name)
        self.frames.append({})  # (any call's: its value is kept)
        said, self.nonzero = self.nonzero, None
        first, more = [], []
        for op, expr in self.vars.get(name, ()):
            (more if op == "+=" else first).append(self.value(expr, depth + 1))
        # (its own assignments, a parameter's declared type: callers are
        # found by the function's name only, any class's)
        if first and not more and (one := self.one_type(first, name)) and one.regex == FLOAT:
            self.nonzero = said
            self.busy.discard(name)
            self.frames.pop()
            return self.memo.setdefault(name, one)
        for function, index in sorted(self.params.get(name, ())):
            calls = self.world.calls.get((self.reds, function), [])
            for source, args in calls[:30]:
                if index < len(args) and args[index]:
                    source.frames.append({})  # (a caller's own names)
                    first.append(source.value(args[index], depth + 2))
                    source.frames.pop()
        self.nonzero = said
        self.busy.discard(name)
        self.frames.pop()
        numbers = {INT, FLOAT}
        if first + more and all(v.regex in numbers for v in first + more):
            return self.memo.setdefault(name, self.numeric(first + more))
        # Texts are repeated, and so is a value (a list built in a loop: the
        # phone's actions, one label too long to follow, 2026-11-28).
        texts = [v for v in more if v.letters >= 2]
        values = [v for v in more if v not in texts]
        # (A C++ name's declarations without "=": a parameter, a binding.)
        if name in self.params or not first or not self.reds:
            first.append(WILD)
        pieces = [either(first)] + [either(repeated) for repeated in (texts, values) if repeated]
        val = pieces[0]
        for repeated in pieces[1:]:
            val = Val(share(val.regex + "(?:" + repeated.regex + ")*"), val.text + "…")
        self.memo[name] = val
        return val

    def format_call(self, args, depth):
        """std::format(...)'s line: its {} filled with what it is given (a
        format given to us, each of the texts it can be: config.cpp's
        Bad("last_address is host or host:port, not {}", value) logs
        "setting: " and std::format(what, args...))."""
        if not all(t[0] == "str" for t in args[0]):
            given = self.value(args[0], depth + 1)
            options = given.options or (given,)
            texts = [text for o in options for text in o.alts or ()]
            if not texts or len(texts) > 64:
                return WILD
            return either([self.format_text(text, args, depth) for text in texts]
                          + [WILD for o in options if not o.alts][:1])
        return self.format_text("".join(t[1][0] for t in args[0]), args, depth)

    def format_text(self, text, args, depth):
        vals, last, n = [], 0, 1
        for m in re.finditer(r"\{\{|\}\}|\{([0-9]*)(?::([^{}]*))?\}", text):
            vals.append(Val.lit(text[last:m.start()]))
            last = m.end()
            if m.group(0) in ("{{", "}}"):
                vals.append(Val.lit(m.group(0)[0]))
                continue
            index = int(m.group(1)) + 1 if m.group(1) else n
            n += 1
            arg = self.value(args[index], depth + 1) if index < len(args) else WILD
            vals.append(placeholder(m.group(2) or "", arg))
        vals.append(Val.lit(text[last:]))
        return concat(vals)

    # ---- formats
    def formats(self, out):
        """(value, where) of every line this file can log."""
        toks, used = self.toks, set()
        for k, (kind, value, line) in enumerate(toks):
            if kind == "op" and value == "(" and k and toks[k - 1][0] == "word" and k not in used:
                name = toks[k - 1][1]
                close = matching(toks, k)
                args = [a for a in split_top(toks[k + 1:close], [","]) if a]
                if args and not self.reds and name in C_FORMATS and all(t[0] == "str" for t in args[0]):
                    out.append((self.format_call(args, 0), self.where(line), self.latched.get(k)))
                    used.update(range(k, close + 1))
                elif args and self.reds and R_LOGS.fullmatch(name):
                    for arg in args:
                        if not any(t[0] == "str" for t in arg):
                            out.append((self.value(arg), self.where(line), self.latched.get(k)))
            if kind != "str" or k in used:
                continue
            # A string expression: the whole sum it is in.
            start = k
            while start >= 2 and toks[start - 1][1] == "+":
                start = self.operand_start(start - 2)
            end = k + 1
            while end < len(toks):
                if toks[end][1] == "+":
                    end = expression_end(toks, end + 1, (",", ";", "?", ":", "+", "==", "!=", "&&", "||", "+="))
                elif toks[end][0] == "str" and not self.reds:
                    end += 1
                else:
                    break
            used.update(range(start, end))
            val = self.value(toks[start:end])
            if start and toks[start - 1][1] == "+=":
                val = concat([WILD, val])
            out.append((val, self.where(line), self.latched.get(k)))

    def latches(self):
        """The tokens of each block a field latches once per game run:
        `if !this.m_said { this.m_said = true; ... }`, the field set false
        nowhere in the file (pair-hostworld-nodes awaited the host's keys
        line after its mark: said once, at its start, b32)."""
        toks, text = self.toks, None
        for k in range(len(toks) - 5):
            if [t[1] for t in toks[k:k + 4]] != ["if", "!", "this", "."] or toks[k + 5][1] != "{":
                continue
            field = toks[k + 4][1]
            close = matching(toks, k + 5)
            body = [t[1] for t in toks[k + 5:close]]
            if not any(body[i:i + 5] == ["this", ".", field, "=", "true"] for i in range(len(body))):
                continue
            if text is None:
                text = "".join(t[1] for t in toks if t[0] in ("word", "op"))
            if re.search(r"\b" + re.escape(field) + r"=false", text):
                continue
            for j in range(k + 5, close):
                self.latched[j] = field

    def operand_start(self, j):
        """The first token of the operand that ends at toks[j]."""
        toks = self.toks
        if toks[j][1] in (")", "]"):
            j = max(opening(toks, j), 0)
        while j > 0 and (toks[j - 1][0] == "word" or toks[j - 1][1] in (".", "::", "->")):
            j -= 1
            if toks[j][1] in (")", "]"):
                j = max(opening(toks, j), 0)
        return j


def placeholder(spec, arg):
    """A std::format {:spec} given arg."""
    if arg is not WILD:
        return arg
    if f := re.search(r"\.([0-9]+)[fFeg]?$", spec):
        digits = int(f.group(1))
        return typed(r" *-?[0-9]+" + (r"\.[0-9]{%d}" % digits if digits else ""))
    if spec.endswith(("x", "X")):
        return typed(" *" + HEX)
    if spec.endswith("d"):
        return typed(" *" + INT)
    return arg


def worth(val):
    """A format with a few letters of its own (not "{}: {}")."""
    return len(re.findall(r"[A-Za-z]", val.text.replace("…", ""))) >= 3


class Format:
    __slots__ = ("regex", "text", "where", "tree", "once", "texts", "universal")

    @staticmethod
    def kept(fields):
        """A format as KEPT gives it (the cache)."""
        f = Format.__new__(Format)
        for name, value in zip(KEPT, fields):
            setattr(f, name, value)
        f.universal = f.tree = None
        return f

    def __init__(self, val, where, once=None):
        self.regex, self.text, self.where = val.regex, val.text, where
        self.once = once  # said once per game run: the field that latches it
        self.texts = bool(TEXTS) and holds(val.regex, TEXTS)  # holds TandemText's texts
        last = val.last or val
        if self.regex.endswith(GENERIC):
            self.regex = self.regex[: -len(GENERIC)] + TAIL
        elif last.options and last.options[0] is WILD and self.regex.endswith(last.regex):
            # (one of texts or a value: that value, the line's last, too)
            own = shared(last.regex) if NAME.fullmatch(last.regex) else last.regex
            self.regex = self.regex[: -len(last.regex)] + share(own.replace("(?:" + GENERIC + "|", "(?:" + TAIL + "|", 1))
        self.universal = None
        self.tree = None

    @property
    def pieces(self):
        """The runs of its literal text, its values' texts too."""
        return literal_pieces(self.regex)

    @property
    def grams(self):
        return set().union(*map(grams, self.pieces))

    @property
    def shown(self):
        """The trigrams of the text it shows."""
        return set().union(*map(grams, self.text.split("…")))

    def reads(self, pat, first_word):
        """Can it produce a line in which the pattern finds a match?"""
        if self.tree is None:
            self.tree = tree(self.regex, pat.a)
        return intersect(self.tree, pat, first_word)


NOT_LITERAL = re.compile(r"(?<!\\)\[(?:\\.|[^\]])*\]|(?<!\\)\{[0-9]*,?[0-9]*\}|\(\?:")
LITERALS = re.compile(r"(?:\\.|[^\\()|*+?.^$\x01])+")


KEPT = ("regex", "text", "where", "once", "texts")


_pieces = {}  # a shared regex's character -> its runs


def literal_pieces(regex):
    """The runs of literal text in one of our regexes (alternatives too),
    those of what it shares with them."""
    out = own_pieces(NAME.sub("\x01", regex))
    for c in dict.fromkeys(NAME.findall(regex)):
        if c not in _pieces:
            _pieces[c] = tuple(dict.fromkeys(literal_pieces(shared(c))))
        out += _pieces[c]
    return out


def own_pieces(regex):
    s = NOT_LITERAL.sub("\x01", regex)
    return [UNESCAPE.sub(r"\1", piece) if "\\" in piece else piece for piece in LITERALS.findall(s)]


def grams(text):
    return {text[i:i + 3] for i in range(len(text) - 2)}


class Index:
    """Formats by the trigrams of a text of theirs. Formats are bits of an
    int, a count per format is a list of such ints (its bits, the lowest
    first): thousands of formats counted at once."""

    def __init__(self, texts):
        """texts: each format's runs of text."""
        held, self.size = {}, 0  # a run -> the formats that hold it
        for n, pieces in enumerate(texts):
            self.size = n + 1
            for piece in pieces:
                if len(piece) >= 3:
                    held.setdefault(piece, []).append(n)
        self.held = list(held.values())
        self.runs = {}  # a trigram -> the runs it is in
        for k, piece in enumerate(held):
            for g in grams(piece):
                self.runs.setdefault(g, []).append(k)
        self.masks = {}

    def mask(self, gram):
        """The formats that hold a trigram."""
        if gram not in self.masks:
            self.masks[gram] = bits_of((n for k in self.runs.get(gram, ()) for n in self.held[k]), self.size)
        return self.masks[gram]

    def counts(self, wanted, only=-1):
        """How many of the trigrams each format holds (only: these formats)."""
        out = []
        for g in wanted:
            carry = self.mask(g) & only
            for i, had in enumerate(out):
                if not carry:
                    break
                out[i], carry = had ^ carry, had & carry
            if carry:
                out.append(carry)
        return out


def bits_of(numbers, size):
    out = bytearray(size // 8 + 1)
    for n in numbers:
        out[n >> 3] |= 1 << (n & 7)
    return int.from_bytes(out, "little")


def numbers_of(bits):
    """The formats of an int, in order."""
    out, digits = [], bin(bits)[:1:-1]
    at = digits.find("1")
    while at >= 0:
        out.append(at)
        at = digits.find("1", at + 1)
    return out


def at_least(counts, k):
    """The formats counted k times or more (k >= 1)."""
    if k >> len(counts):
        return 0
    more, same = 0, -1
    for i in reversed(range(len(counts))):
        if k >> i & 1:
            same &= counts[i]
        else:
            more |= same & counts[i]
            same &= ~counts[i]
    return more | same


def by_count(counts, among):
    """(count, formats) of these formats, the highest count first."""
    todo = [(len(counts) - 1, among, 0)]
    while todo:
        i, bits, count = todo.pop()
        if not bits:
            continue
        if i < 0:
            yield count, bits
            continue
        todo.append((i - 1, bits & ~counts[i], count))
        todo.append((i - 1, bits & counts[i], count + (1 << i)))


_one_line = {}  # a shared regex's character -> the same with no newline


def lines_of(val):
    """A value split into log lines (a usage text, a report of several)."""
    if not holds(val.regex, "\\\n"):
        return [val]
    if "(?:" in val.regex or NAME.search(val.regex):  # a newline inside alternatives: read as a space
        return [Val(rewritten(val.regex, lambda r: r.replace("\\\n", " "), _one_line), val.text.replace("\n", " "))]
    texts, regexes = val.text.split("\n"), val.regex.split("\\\n")
    if len(texts) != len(regexes):
        return [Val(r, "…") for r in regexes]
    return [Val(r, t) for r, t in zip(regexes, texts)]


CACHE = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "tandem/patterns"
ALWAYS = os.environ.get("TANDEM_CHECKS") == "always"


def source_files():
    """({script: its text}, {C++ file: its text}): all that collect() reads."""
    reds = {p: p.read_text() for p in sorted((ROOT / "scripts/tandem").rglob("*.reds"))}
    cpp = {p: p.read_text(errors="replace") for folder in ("plugin/src", "core/src", "core/include", "peer")
           for p in sorted((ROOT / folder).rglob("*")) if p.suffix in (".cpp", ".hpp", ".h")}
    return reds, cpp


def content_key(files):
    """A hash of what the formats come from: this file, Python, the sources."""
    key = hashlib.sha256(Path(__file__).read_bytes() + sys.version.encode())
    for path, text in files.items():
        data = text.encode(errors="surrogateescape")
        key.update(f"\0{path.relative_to(ROOT)}\0{len(data)}\0".encode())
        key.update(data)
    return key.hexdigest()


def collect(kept=None):
    """(game formats, mock-player formats); kept: a list to be given the
    name of these sources' files in the cache."""
    reds, cpp = source_files()
    name = CACHE / content_key(reds | cpp)
    if kept is not None:
        kept.append(name)
    file = name.with_suffix(".formats")
    if not ALWAYS:
        try:
            sides, held = marshal.loads(file.read_bytes())
            file.touch()
            forget_shared()
            SHARED.extend(held)
            return tuple([Format.kept(fields) for fields in side] for side in sides)
        except (OSError, ValueError, EOFError, TypeError):
            pass
    forget_shared()
    sides = collected(reds, cpp)
    gc.collect()  # (the sources' tokens, which name each other)
    try:
        CACHE.mkdir(parents=True, exist_ok=True)
        part = name.with_suffix(f".{os.getpid()}")
        part.write_bytes(marshal.dumps((tuple([tuple(getattr(f, k) for k in KEPT) for f in side] for side in sides), SHARED)))
        part.replace(file)
        # (some 6 MB each: a dozen trees' worth, the last used)
        for old in sorted(CACHE.glob("*.formats"), key=lambda p: -p.stat().st_mtime)[12:]:
            old.unlink(missing_ok=True)
            old.with_suffix(".passed").unlink(missing_ok=True)
    except OSError:
        pass  # (no cache: read again the next time)
    return sides


def forget_shared():
    """(The self-check's: a name stands for one regex per collection.)"""
    for kept in (SHARED, NAMES, _pieces, _holds, _one_line, _own_grams):
        kept.clear()


def collected(reds, cpp_files):
    world = World()
    for text in reds.values():
        world.declare(text)
    sources = [Source(p.relative_to(ROOT), t, True, world) for p, t in reds.items()]
    cpp = [Source(p.relative_to(ROOT), t, False, world) for p, t in cpp_files.items()]
    # The English texts, for a key's text in a line.
    english = reds[ROOT / "scripts/tandem/Text.reds"].split("class TandemTextEnglish", 1)[1].split("\npublic class ", 1)[0]
    texts = []
    for m in re.finditer(r'this\.Text\("Tandem-([^"]+)",\s*"((?:[^"\\]|\\.)*)"\)', english):
        key, body = m.group(1), m.group(2).replace('\\"', '"')
        pieces = [WILD if piece in ("{1}", "{2}") else Val.lit(piece) for piece in re.split(r"(\{[12]\})", body) if piece]
        texts.append((key, concat(pieces)))
    world.texts = Val(share("(?:" + "|".join(v.regex for _, v in texts) + ")"), "…")
    world.keyed = dict(texts)
    global TEXTS
    TEXTS = world.texts.regex
    game, peer = [], []
    for source in sources:
        found = []
        source.formats(found)
        for val, where, once in found:
            for one in lines_of(val):
                if one.text.startswith("coop notice: …") or not worth(one):
                    continue  # TandemText.Say: one format per key below
                game.append(Format(concat([Val.lit("[script] "), one]), where, once))
    for key, val in texts:
        for shown in ("", " (log only)", " (not shown: notices)", " (said already)"):
            game.append(Format(concat([Val.lit("[script] coop notice: "), val, Val.lit(f" [{key}]{shown}")]), f"scripts/tandem/Text.reds ({key})"))
    game.append(Format(concat([Val.lit("[script] coop notice: "), WILD, Val.lit(" []")]), "scripts/tandem/Text.reds (no key)"))
    for source in cpp:
        found = []
        source.formats(found)
        top = source.path.parts[0]
        for val, where, _ in found:
            for one in lines_of(val):
                if one.text.startswith("[script] …") or not worth(one):
                    continue  # the scripts' own lines, collected above
                if top in ("plugin", "core"):
                    game.append(Format(one, where))
                if top in ("peer", "core"):
                    peer.append(Format(one, where))
    return game, peer


# ---------------------------------------------------------------- automata
class Alphabet:
    def __init__(self, chars):
        self.chars = sorted(set(chars) | {chr(c) for c in range(32, 127)} | {"\t", OTHER})
        self.index = {c: i for i, c in enumerate(self.chars)}
        self.all = (1 << len(self.chars)) - 1
        self.sets = {}  # charsets already made
        self.trees = {}  # a format's regex, or a class of one -> its tree
        self.groups = {}  # how a long group begins -> [(the group, its tree)]

    def bit(self, c):
        return 1 << self.index.get(c, self.index[OTHER])

    def where(self, test):
        mask = 0
        for i, c in enumerate(self.chars):
            if test(c):
                mask |= 1 << i
        return mask


class NFA:
    """Thompson's automaton of a pattern's parsed regex, over the
    alphabet's bits; read by intersect() through its steps."""

    def __init__(self, alphabet):
        self.a = alphabet
        self.edges, self.eps = [], []
        self.ignore_case = False
        self.first = self.accept = None

    def node(self):
        self.edges.append([])
        self.eps.append([])
        return len(self.edges) - 1

    def char(self, code):
        c = chr(code)
        if self.ignore_case:
            return self.a.bit(c.lower()) | self.a.bit(c.upper())
        return self.a.bit(c)

    def category(self, cat):
        name = str(cat)
        tests = {"DIGIT": str.isdigit, "SPACE": str.isspace, "WORD": lambda c: c.isalnum() or c == "_"}
        for key, test in tests.items():
            if name.endswith("CATEGORY_NOT_" + key):
                return self.a.all & ~self.a.where(test)
            if name.endswith("CATEGORY_" + key):
                return self.a.where(test)
        return self.a.all

    def charset(self, items):
        key = (tuple(items), self.ignore_case)
        if key not in self.a.sets:
            self.a.sets[key] = self.charset_of(items)
        return self.a.sets[key]

    def charset_of(self, items):
        mask, negate = 0, False
        for op, av in items:
            if op is C.NEGATE:
                negate = True
            elif op is C.LITERAL:
                mask |= self.char(av)
            elif op is C.RANGE:
                mask |= self.a.where(lambda c: av[0] <= ord(c) <= av[1] or (c == OTHER and av[1] > 127))
            elif op is C.CATEGORY:
                mask |= self.category(av)
            elif op is C.NOT_LITERAL:
                mask |= self.a.all & ~self.char(av)
        return self.a.all & ~mask if negate else mask

    def build(self, items, cur):
        for op, av in items:
            cur = self.one(op, av, cur)
        return cur

    def edge(self, cur, mask):
        nxt = self.node()
        self.edges[cur].append((mask, nxt))
        return nxt

    def one(self, op, av, cur):
        if op is C.LITERAL:
            return self.edge(cur, self.char(av))
        if op is C.NOT_LITERAL:
            return self.edge(cur, self.a.all & ~self.char(av))
        if op is C.ANY:
            return self.edge(cur, self.a.all)
        if op is C.IN:
            return self.edge(cur, self.charset(av))
        if op is C.BRANCH:
            end = self.node()
            for seq in av[1]:
                start = self.node()
                self.eps[cur].append(start)
                self.eps[self.build(seq, start)].append(end)
            return end
        if op is C.SUBPATTERN:
            return self.build(av[-1], cur)
        if op in (C.MAX_REPEAT, C.MIN_REPEAT) or str(op) == "POSSESSIVE_REPEAT":
            low, high, sub = av
            for _ in range(min(low, 40)):
                cur = self.build(sub, cur)
            if high == C.MAXREPEAT or high - low > 40:
                loop = self.node()
                self.eps[cur].append(loop)
                self.eps[self.build(sub, loop)].append(loop)
                return loop
            for _ in range(high - low):
                # A fresh end: skipping the copy must not land inside it.
                end = self.node()
                self.eps[self.build(sub, cur)].append(end)
                self.eps[cur].append(end)
                cur = end
            return cur
        if str(op) == "ATOMIC_GROUP":
            return self.build(av, cur)
        if op is C.GROUPREF:
            loop = self.node()
            self.eps[cur].append(loop)
            self.edges[loop].append((self.a.all, loop))
            return loop
        # Anchors, lookarounds: read loosely (never a reason to fail).
        return cur


class Found(Exception):
    """A match: the pattern's end is reached."""


class Reached(dict):
    """The pattern's states after some of a format's own text: {the next
    character: the Reached after it}, filled as asked. A match starts
    anywhere in that text, so its first states (begin) are always there."""

    __slots__ = ("pat", "on", "live")

    def __init__(self, pat, on, live):
        self.pat = pat
        self.on = on  # the states a match under way is in
        self.live = live  # these and the first ones

    def __missing__(self, c):
        pat = self.pat
        got = pat.step(self.live, pat.a.bit(c))
        if got & pat.accept:
            raise Found
        after = pat.reached.get(got)
        if after is None:
            after = pat.reached[got] = Reached(pat, got, got | pat.begin)
        self[c] = after
        return after


class Pattern:
    """A pattern, found anywhere in a line, as intersect() steps it: its
    automaton's states as bits, each set of them with what it reaches kept."""

    def __init__(self, regex, alphabet):
        items = parsed(regex)
        nfa = NFA(alphabet)
        nfa.ignore_case = bool(items.state.flags & re.IGNORECASE)
        first = nfa.node()
        last = nfa.build(items, first)
        self.a = alphabet
        self.accept = 1 << last
        closure = []
        for s in range(len(nfa.edges)):
            seen, stack = {s}, [s]
            while stack:
                for t in nfa.eps[stack.pop()]:
                    if t not in seen:
                        seen.add(t)
                        stack.append(t)
            closure.append(sum(1 << t for t in seen))
        # Per state, its edges as (mask, states reached).
        self.out = [[(mb, closure[tb]) for mb, tb in edges] for edges in nfa.edges]
        self.begin = closure[first]
        self.reached, self.entered, self.stepped = {}, {}, {}
        self.passed = {}  # (group or wildcard, states before) -> states after

    def forget(self):
        """Its Reached hold each other and it: let go by hand (no gc)."""
        for reached in (self.reached, self.entered):
            for at in reached.values():
                at.clear()
            reached.clear()

    def step(self, states, mask):
        key = (states, mask)
        got = self.stepped.get(key)
        if got is None:
            got, out = 0, self.out
            while states:
                low = states & -states
                states ^= low
                for mb, reach in out[low.bit_length() - 1]:
                    if mb & mask:
                        got |= reach
            self.stepped[key] = got
        return got


# A format's regex as a tree: a list of
#   (TEXT, text)   its own text
#   (CHAR, mask)   one character of a class
#   (ANYOF, [list, ...])   alternatives
#   (LOOP, list)   any number of times
#   (MAYBE, list)  once or not
#   (WILDCARD, list, open)   a value; open: it ends with a loop of its own,
#                            where a match may start too (the loose formats)
TEXT, CHAR, ANYOF, LOOP, MAYBE, WILDCARD = range(6)
# The regexes the collector writes: text with what re.escape escapes, classes,
# groups, repeats.
PIECES = re.compile(r"((?:\\[^A-Za-z0-9]|[^\\()|*+?{}\[\].^$\U000F0000-\U0010FFFD])+)|(\[\^?\]?(?:\\.|[^\]\\])*\])|(\(\?:|[()|.])|([*+?]|\{[0-9]+(?:,[0-9]*)?\})|([\U000F0000-\U0010FFFD])", re.S)
UNESCAPE = re.compile(r"\\(.)", re.S)


def tree(regex, alphabet):
    """The tree of a format's regex, kept on the alphabet: a group is parsed
    once, whatever the formats that hold it (Text.reds' texts are in
    hundreds)."""
    kept = alphabet.trees
    if regex in kept:
        return kept[regex]
    parser = NFA(alphabet)  # (its classes)
    stack, branches, seq, i, n = [], [], [], 0, len(regex)
    while i < n:
        m = PIECES.match(regex, i)
        if not m:
            raise ValueError(f"a format's regex the collector does not write: {regex[i:i + 40]!r} in {regex[:200]!r}")
        i = m.end()
        kind = m.lastindex
        if kind == 1:
            text = m.group(1)
            seq.append((TEXT, UNESCAPE.sub(r"\1", text) if "\\" in text else text))
        elif kind == 2:
            key = m.group(2)
            if key not in kept:
                op, av = P.parse(key)[0]
                kept[key] = (CHAR, parser.charset(av) if op is C.IN else parser.a.all & ~parser.char(av) if op is C.NOT_LITERAL else parser.char(av))
            seq.append(kept[key])
        elif kind == 5:  # shared: its tree too, one node for all that hold it
            c = m.group(5)
            if c not in kept:
                kept[c] = (ANYOF, [tree(shared(c), alphabet)])
            seq.append(kept[c])
        elif kind == 3:
            c = m.group(3)
            if c == ".":
                seq.append((CHAR, alphabet.all))
            elif c == "|":
                branches.append(seq)
                seq = []
            elif c == ")":
                branches.append(seq)
                wild, start, outer, seq = stack.pop()
                node = (ANYOF, branches) if len(branches) > 1 else None
                if wild:
                    body = [node] if node else branches[0]
                    node = (WILDCARD, body, bool(body) and body[-1][0] == LOOP)
                elif not node:
                    node = (ANYOF, branches)
                if i - start > 200:
                    # (the same group elsewhere: skipped to its end)
                    alphabet.groups.setdefault(regex[start:start + 60], []).append((regex[start:i], node))
                branches = outer
                seq.append(node)
            else:
                start = m.start()
                known = next(((g, node) for g, node in alphabet.groups.get(regex[start:start + 60], ())
                              if regex.startswith(g, start)), None)
                if known:
                    seq.append(known[1])
                    i = start + len(known[0])
                    continue
                stack.append((c == "(", start, branches, seq))
                branches, seq = [], []
        else:
            q = m.group(4)
            low, high = {"*": (0, None), "+": (1, None), "?": (0, 1)}.get(q) or (
                lambda a, comma, b: (int(a), int(a) if not comma else int(b) if b else None))(*q[1:-1].partition(","))
            node = seq.pop()
            if node[0] == TEXT and len(node[1]) > 1:  # (its last character)
                seq.append((TEXT, node[1][:-1]))
                node = (TEXT, node[1][-1])
            seq += [node] * min(low, 40)
            if high is None or high - low > 40:
                seq.append((LOOP, [node]))
            else:
                seq += [(MAYBE, [node])] * (high - low)
    if stack:
        raise ValueError(f"an open group in a format's regex: {regex[:200]!r}")
    if branches:
        seq = [(ANYOF, branches + [seq])]
    kept[regex] = seq
    return seq


def intersect(fmt, pat, first_word):
    """Can the format (its tree) produce a line in which the pattern finds a
    match?

    The match starts in the format's own text, or where a wildcard starts
    when the pattern has no ": " (a name: "tandem-peer left the session"),
    the wildcard then giving it one word (first_word: what that word may
    hold). A value does not hold the words that begin a pattern ("street
    count" before a format's ": ")."""
    if pat.begin & pat.accept:
        return True
    begin, accept, entered, passed, step = pat.begin, pat.accept, pat.entered, pat.passed, pat.step

    # The states before a part of the format -> those after it: `on`, a
    # match under way; `one`, one on its first word (begin with it wherever
    # a match may start).
    def outside(seq, on, one):
        for node in seq:
            kind = node[0]
            if kind == TEXT:
                live = on | one
                at = entered.get(live)
                if at is None:
                    at = entered[live] = Reached(pat, on, live)
                for c in node[1]:
                    at = at[c]
                on, one = at.on, begin
            elif kind == CHAR:
                on, one = step(on | one, node[1]), begin
                if on & accept:
                    raise Found
            else:
                key = (id(node), on, one, first_word)
                after = passed.get(key)
                if after is None:
                    after = passed[key] = group(node, kind, on, one, outside)
                on, one = after
        return on, one

    def inside(seq, on, one):
        for node in seq:
            kind = node[0]
            if kind == CHAR:
                on, one = step(on, node[1]), step(one, node[1] & first_word)
                if (on | one) & accept:
                    raise Found
            elif kind == TEXT:
                for c in node[1]:
                    bit = pat.a.bit(c)
                    on, one = step(on, bit), step(one, bit & first_word)
                    if (on | one) & accept:
                        raise Found
            else:
                on, one = group(node, kind, on, one, inside)
        return on, one

    def group(node, kind, on, one, run):
        if kind == ANYOF:
            all_on = all_one = 0
            for seq in node[1]:
                got, got_one = run(seq, on, one)
                all_on |= got
                all_one |= got_one
            return all_on, all_one
        if kind == MAYBE:
            got, got_one = run(node[1], on, one)
            return on | got, one | got_one
        if kind == LOOP:
            while True:
                got, got_one = run(node[1], on, one)
                if not (got & ~on or got_one & ~one):
                    return on, one
                on |= got
                one |= got_one
        # A wildcard: a match may start where it does and after it.
        if node[2]:
            on, one = inside(node[1][:-1], on, one)
            one |= begin
            on, one = group(node[1][-1], LOOP, on, one, inside)
        else:
            on, one = inside(node[1], on, one)
        return on, one | begin

    try:
        outside(fmt, 0, begin)
    except Found:
        return True
    return False


# ---------------------------------------------------------------- scenarios
# (The partner of a two-game scenario is a game too.)
GAME_CALLS = {"expect": 1, "reject": 1, "at_most": 2, "expect_partner": 1, "reject_partner": 1,
              "await_report": 2, "await_preport": 2, "loaded": 1}
# A query's WHAT after these many words: query VAR WHAT, await_value VAR OP
# WANT SECS WHAT, await_changed VAR BEFORE HOW SECS WHAT (tools/scenario.sh).
QUERY_CALLS = {"query": 2, "pquery": 2, "await_value": 5, "await_pvalue": 5, "await_changed": 5}
PEER_CALLS = {"expect_peer": 1, "expect_peer2": 1, "reject_peer": 1}
COMMAND_START = {";", "&&", "||", "then", "else", "do", "{", "!", "|", "(", "if", "while", "until"}


def shell_words(line, one_word=()):
    """The words of a shell line: (text with expansions as VAR, or WORD_VAR
    for a variable that holds one word, quoted)."""

    def var(i):
        m = re.match(r"\$\{?(\w+)\}?", line[i:])
        if m and m.group(1) in one_word and (line[i + 1] != "{" or m.group(0).endswith("}")):
            return word_var(one_word[m.group(1)])
        return VAR

    words, i, n = [], 0, len(line)
    while i < n:
        if line[i].isspace():
            i += 1
            continue
        if line[i] == "#":
            break
        if line[i] in ";|&()":
            j = i + 1
            while j < n and line[j] in ";|&" and line[i] not in "()":
                j += 1
            words.append((line[i:j], False))
            i = j
            continue
        buf, quoted = [], False
        while i < n and not line[i].isspace() and line[i] not in ";|&()":
            c = line[i]
            if c == "'":
                end = line.find("'", i + 1)
                end = n if end < 0 else end
                buf.append(line[i + 1:end])
                quoted, i = True, end + 1
            elif c == '"':
                quoted, i = True, i + 1
                while i < n and line[i] != '"':
                    if line[i] == "\\" and i + 1 < n and line[i + 1] in '$`"\\':
                        buf.append(line[i + 1])
                        i += 2
                    elif line[i] == "$" and i + 1 < n and (line[i + 1].isalnum() or line[i + 1] in "_{(?#@*!"):
                        buf.append(var(i))
                        i = expansion(line, i)
                    else:
                        buf.append(line[i])
                        i += 1
                i += 1
            elif c == "$" and i + 1 < n and (line[i + 1].isalnum() or line[i + 1] in "_{(?#@*!"):
                buf.append(var(i))
                i = expansion(line, i)
            elif c == "\\" and i + 1 < n:
                buf.append(line[i + 1])
                i += 2
            else:
                buf.append(c)
                i += 1
        words.append(("".join(buf), quoted))
    return words


def expansion(line, i):
    """The index after the $... expansion at line[i]."""
    if line.startswith("$(", i) or line.startswith("${", i):
        first = line[i + 1]
        close = {"(": ")", "{": "}"}[first]
        depth, j = 0, i + 1
        while j < len(line):
            if line[j] == first:
                depth += 1
            elif line[j] == close:
                depth -= 1
                if not depth:
                    return j + 1
            j += 1
        return j
    if line[i + 1] in "?#@*!" or line[i + 1].isdigit():
        return i + 2
    j = i + 1
    while j < len(line) and (line[j].isalnum() or line[j] == "_"):
        j += 1
    return j


def patterns(path):
    """(line, side, pattern) of every log pattern a scenario reads."""
    for line, side, pattern, _ in patterns_called(path):
        if side != "value":
            yield line, side, pattern


# A variable that holds one word: `x=$(… | cut -d' ' -fN)`, `x=$(… | grep -oE
# '[0-9]+$')`, `x=$(… | awk '{ print $N }')`: in a pattern, no spaces
# (pair-remote-camera's "at camera $camera: " held the camera's class name
# too, b29).
ONE_WORD = re.compile(r"""^\s*(\w+)=\$\(.*\|\s*(?:cut\s+-d\s*['"] ['"]\s+-f\s*[0-9]+|grep\s+-oE?\s+'\[[^]' ]*\][+*]\$?'|awk\s+'\{\s*print\s+\$[0-9]+\s*\}')\s*\)\s*$""")


def word_class(line):
    """The characters of the one word a ONE_WORD line keeps: the class its
    grep -oE gives that word ('nearest camera [0-9a-f]+' cut at -f3: hex),
    else no space."""
    grep = re.search(r"grep\s+-oE?\s+'([^']*)'", line)
    cut = re.search(r"cut\s+-d\s*['\"] ['\"]\s+-f\s*([0-9]+)", line)
    if grep:
        fields = grep.group(1).rstrip("$").split(" ")
        field = fields[int(cut.group(1)) - 1] if cut and int(cut.group(1)) <= len(fields) else fields[-1] if not cut else ""
        if re.fullmatch(r"\[[^]\[ ]*\][+*]", field):
            return field
    return "[^ ]*"


def one_word_vars(text):
    """{variable: its word's class} of the variables a scenario only ever
    sets to one word."""
    words, others = {}, set()
    for line in text.splitlines():
        if m := re.match(r"\s*(\w+)=", line):
            if ONE_WORD.match(line):
                words.setdefault(m.group(1), set()).add(word_class(line))
            else:
                others.add(m.group(1))
        others.update(re.findall(r"^\s*(?:p?query|await_p?value|await_changed|world_fact)\s+(\w+)", line))
        others.update(re.findall(r"\bfor\s+(\w+)\s+in\b", line))
        for names in re.findall(r"\bread\s+(?:-\w+\s+)*([\w ]+)", line):
            others.update(names.split())
    return {name: next(iter(kinds)) if len(kinds) == 1 else "[^ ]*" for name, kinds in words.items() if name not in others}


def patterns_called(path):
    """(line, side, pattern, call) of every log pattern a scenario reads."""
    text = path.read_text()
    one_word = one_word_vars(text)
    pending, start = "", 0
    for number, raw in enumerate(text.splitlines(), 1):
        if not pending:
            start = number
        if raw.endswith("\\"):
            pending += raw[:-1] + " "
            continue
        line, pending = pending + raw, ""
        if line.lstrip().startswith("#"):
            continue
        words = shell_words(line, one_word)
        calls = GAME_CALLS | PEER_CALLS
        for k, (word, quoted) in enumerate(words):
            if quoted:
                continue
            command = k == 0 or words[k - 1][0] in COMMAND_START
            if command and word in calls and k + calls[word] < len(words):
                side = "peer" if word in PEER_CALLS else "game"
                yield start, side, words[k + calls[word]][0], word
            # query VAR WHAT ARGS waits for "test query: WHAT ARGS = VALUE".
            if command and word in QUERY_CALLS and k + QUERY_CALLS[word] < len(words):
                asked = []
                for w, _ in words[k + QUERY_CALLS[word]:]:
                    if w in COMMAND_START or w in (";", "&&", "||", ")"):
                        break
                    asked.append(re.sub(r"([\\.\[\]()*+?{}|^$])", r"\\\1", w))
                yield start, "game", "test query: " + " ".join(asked) + " = ", word
            # expect_value VAR '~' 'RE': RE against a query's value.
            if command and word in ("expect_value", "await_value", "await_pvalue") and k + 3 < len(words):
                at = k + 2
                if words[at][0] == "~" and words[at + 1][1]:
                    yield start, "value", words[at + 1][0], word
            if word in ("grep", "has") and k >= 2 and words[k - 1][0] == "|" and words[k - 2][0] == "since":
                rest = [w for w, _ in words[k + 1:]]
                rest = rest[:next((n for n, w in enumerate(rest) if w in ("|", ";", ")", "&&", "||")), len(rest))]
                options = [w for w in rest if w.startswith("-")]
                values = [w for w in rest if not w.startswith("-")]
                letters = "".join(o.lstrip("-") for o in options if not o.startswith("--"))
                if values and not set(letters) & set("efv"):
                    yield start, "game", values[0], word


def ere_to_python(pattern):
    """grep -E's pattern as Python reads it, or why it cannot be read."""
    if re.search(r"(?<!\\)(?:\\\\)*\\d", pattern):
        return None, "has \\d, which grep -E reads as a d: use [0-9]"
    classes = {"digit": "0-9", "alpha": "A-Za-z", "alnum": "A-Za-z0-9", "space": " \\t", "upper": "A-Z",
               "lower": "a-z", "xdigit": "0-9A-Fa-f", "punct": "!-/:-@\\[-`{-~"}
    pattern = re.sub(r"\[:(\w+):\]", lambda m: classes.get(m.group(1), m.group(0)), pattern)
    pattern = re.sub(r"\\[<>]", "", pattern)
    pattern = pattern.replace(VAR, "(?:.*)")
    for c, r in WORD_VARS.items():
        pattern = pattern.replace(c, ONE_WORD_RE + "(?:" + r + ")")
    try:
        re.compile(pattern)
    except re.error as error:
        return None, f"does not parse ({error})"
    return pattern, None


@lru_cache(maxsize=256)
def parsed(regex):
    return P.parse(regex)


def required_runs(regex):
    """The literal runs every match of the regex contains."""
    runs, buf = [], []

    def flush():
        if buf:
            runs.append("".join(buf))
            buf.clear()

    def walk(items):
        for op, av in items:
            if op is C.LITERAL:
                buf.append(chr(av))
                continue
            if op is C.SUBPATTERN and not any(o is C.BRANCH for o, _ in av[-1]):
                walk(av[-1])
                continue
            flush()
            if op in (C.MAX_REPEAT, C.MIN_REPEAT) and av[0] >= 1:
                walk(av[2])
                flush()

    walk(parsed(regex))
    flush()
    return runs


def lead(regex):
    """The literal text the regex starts with."""
    out = []
    for op, av in parsed(regex):
        if op is not C.LITERAL:
            break
        out.append(chr(av))
    return "".join(out)


def nearest(regex, formats, counts):
    """The formats nearest to a pattern: longest common start, then trigrams."""
    shared = {n: count for count, bits in by_count(counts, at_least(counts, 1)) for n in numbers_of(bits)}
    head = lead(regex)
    scored = []
    for n, f in enumerate(formats):
        best = 0
        if len(head) >= 4:
            for m in re.finditer(re.escape(head[:4]), f.text):
                rest, k = f.text[m.start():], 0
                while k < len(head) and k < len(rest) and head[k] == rest[k]:
                    k += 1
                best = max(best, k)
        scored.append((best, shared.get(n, 0), n))
    scored.sort(key=lambda s: (-s[0], -s[1]))
    return [formats[n] for best, score, n in scored[:3] if best or score]


def unique(formats):
    """One format per regex (the first place that writes it)."""
    seen = {}
    for f in formats:
        if f.regex not in seen or seen[f.regex].once and not f.once:
            seen[f.regex] = f
    return list(seen.values())


SCRIPT = re.escape("[script] ")


_own_grams = {}


def own_grams(f):
    """The trigrams of a format's literal text, without the "[script] " a
    script line starts with, nor the texts its values may be (a value's
    "none" kept "story: … off", TandemNames.Of's, from ever being one)."""
    if f.regex not in _own_grams:
        _own_grams[f.regex] = frozenset().union(*map(grams, f.text.removeprefix("[script] ").split("…")))
    return _own_grams[f.regex]


class Finder:
    """The formats a pattern may be read by, the likeliest first."""

    def __init__(self, formats, alphabet):
        self.formats, self.alphabet = formats, alphabet
        self.index = Index(f.pieces for f in formats)
        self.shown = Index(f.text.split("…") for f in formats)
        topics = {}
        for n, f in enumerate(formats):
            topics.setdefault(topic_of(f.text), []).append(n)
        self.topics = {topic: bits_of(of, len(formats)) for topic, of in topics.items()}
        self.own = [own_grams(f) for f in formats]
        self.brief = {}  # trigrams -> the formats of no more trigrams of their own

    def candidates(self, trigrams):
        """(the formats to try, as bits; every format's count)."""
        score = self.index.counts(trigrams)
        # One with less than a quarter of the pattern's trigrams would have
        # to make the rest of the pattern out of its values.
        # Unless the pattern holds all of the format's own text (bar the
        # "[script] " every script line starts with): "story: … off" makes
        # "story: GameplayRestriction.NoJump off" of one value, a record's
        # name being most of the pattern's trigrams.
        likely = at_least(score, max(1, -(-len(trigrams) // 4)))
        many = len(trigrams)
        if many not in self.brief:
            self.brief[many] = bits_of((n for n, own in enumerate(self.own) if len(own) <= many), len(self.formats))
        rest = at_least(score, 5) & ~likely & self.brief[many]
        return likely | bits_of((n for n in numbers_of(rest) if self.own[n] <= trigrams), len(self.formats)), score

    def ordered(self, trigrams, topic=None):
        """The candidates, the likeliest first: a line of the pattern's
        topic (the one said to answer it), most of the pattern's trigrams
        shown, then the plainest."""
        found, score = self.candidates(trigrams)
        visible = self.shown.counts(trigrams, found)
        same = self.topics.get(topic, 0) if topic is not None else 0
        for part in (found & same, found & ~same):
            for _, alike in by_count(visible, part):
                for _, bits in by_count(score, alike):
                    yield from sorted(numbers_of(bits), key=lambda n: len(self.formats[n].regex))


class Checker(Finder):
    """Patterns against one side's formats."""

    def __init__(self, formats, alphabet):
        super().__init__(formats, alphabet)
        self.done, self.loosened, self.near, self.texts = {}, {}, {}, {}
        self.loose_shared = {}  # a shared regex's character -> the same, loose
        self.lost = {}  # pattern -> (the format it matches only unproven, how)
        self.canary = None
        self.read = None  # (the last pattern compiled, its Pattern)

    def pattern(self, regex):
        if not self.read or self.read[0] != regex:
            if self.read:
                self.read[1].forget()
            self.read = regex, Pattern(regex, self.alphabet)
        return self.read[1]

    def check(self, regex):
        """(the format that matches, or None and the nearest ones); None
        for a pattern with no literal to check."""
        if regex not in self.done:
            self.done[regex] = self.search(regex)
        return self.done[regex]

    def closest(self, regex, only=None):
        """[(letters in common, piece, format)], the most first: the longest
        piece of the pattern's literal text (records' names out) found whole
        in a format's own text (only: the formats to look at, as bits)."""
        key = (regex, only is None)  # (one `only` for a checker)
        if key not in self.near:
            self.near[key] = self.closest_of(regex, only)
        return self.near[key]

    def closest_of(self, regex, only):
        runs = words_of(regex)
        out = [common(runs, self.formats[n].text) + (self.formats[n],) for n in self.alike(runs, only)]
        return sorted(out, key=lambda c: -c[0])

    def holds(self, regex, length, only=None):
        """Does one of the closest formats hold a piece of this length of
        the pattern's text? (Most hold none: closest() is then not asked.)"""
        runs = [run for run in words_of(regex) if len(run) >= length]
        if not runs:
            return False
        key = (regex, only is None)
        if key not in self.texts:
            self.texts[key] = "\0".join(self.formats[n].text for n in self.alike(words_of(regex), only))
        text = self.texts[key]
        return any(run[i:i + length] in text for run in runs for i in range(len(run) - length + 1))

    def alike(self, runs, only):
        """The 60 formats that show the most of these runs' trigrams."""
        if not runs:
            return []
        score = self.shown.counts(set().union(*map(grams, runs)), -1 if only is None else only)
        likely = []
        for _, bits in by_count(score, at_least(score, 1)):
            likely += numbers_of(bits)
            if len(likely) >= 60:
                break
        return likely[:60]

    def search(self, regex, skip=None):
        """skip(format): a format not to try."""
        runs = [r for r in required_runs(regex) if len(r) >= 3 and VAR not in r]
        if not runs:
            return None
        formats, alphabet = self.formats, self.alphabet
        trigrams = set().union(*map(grams, runs))
        pat = self.pattern(regex)
        first_word = 0 if any(": " in run for run in runs) else alphabet.all & ~alphabet.bit(" ")
        head = lead(regex)
        topic = head[:head.index(": ") + 2] if ": " in head else None
        begins = topic[:-2] if topic else head.strip()  # the pattern's first words
        lost = None
        for n in self.ordered(trigrams, topic):
            f = formats[n]
            if skip and skip(f):
                continue
            if f.reads(pat, first_word):
                # A line whose values can be any text (words and ": " over
                # and over) gives every pattern: no proof unless its own
                # text has the words the pattern's topic begins with
                # ("stays shut: dead" in "vendor: … stays shut: …"; mods.cpp's
                # "mods: unknown … from …" gave "npcs: npc N's melee hit on
                # our V held N ms", 2026-12-06).
                if (not topic and len(begins) < 4 or begins not in f.text and other_topic(f, topic, regex)) and self.universal(f):
                    lost = lost or (f, "a line without the pattern's first words, through values that can be any text")
                    continue
                return f, []
        if lost and not skip:
            self.lost[regex] = lost
        return None, nearest(regex, formats, self.index.counts(trigrams))

    def universal(self, f):
        """Can f's values make any text: words no line holds, run on with
        ": " five times over?"""
        if f.universal is None:
            if self.canary is None:
                self.canary = Pattern(".*" + ": ".join(UNIVERSAL), self.alphabet)
            f.universal = f.reads(self.canary, self.alphabet.all & ~self.alphabet.bit(" "))
        return f.universal

    def loose(self, f):
        """f with each untyped value any words (colons too)."""
        if f.regex not in self.loosened:
            regex = rewritten(f.regex, lambda r: r.replace(GENERIC, "(.*)").replace(TAIL, "(.*)"), self.loose_shared)
            self.loosened[f.regex] = Format(Val(regex, f.text), f.where)
        return self.loosened[f.regex]

    def matches(self, regex, f):
        """Can format f produce a line the pattern finds a match in?"""
        runs = [r for r in required_runs(regex) if len(r) >= 3 and VAR not in r]
        alphabet = self.alphabet
        first_word = 0 if any(": " in run for run in runs) else alphabet.all & ~alphabet.bit(" ")
        return f.reads(self.pattern(regex), first_word)


_lines = {}


def excused(path, line):
    """A pattern under a `# patterns: WHY` comment (in the comments right
    above it): matched only through a value the collector cannot follow,
    said so (the plain match still holds)."""
    if path not in _lines:
        _lines[path] = path.read_text().splitlines()
    k = line - 2
    while k >= 0 and _lines[path][k].lstrip().startswith("#"):
        if _lines[path][k].lstrip().startswith("# patterns:"):
            return True
        k -= 1
    return False


def other_line(branch, hit, own, other, only):
    """The other log's line, when it reads much more like the pattern than
    any of ours: a mock's line awaited in the game's log, or the game's in
    the mock's (coop-host-id waited in the mock's log for the game's
    "joined (player", 2026-12-05). Its words, not a record's name; most of
    that line's own text; no raw text of Text.reds (its notices are formats
    of their own). Not when a line of ours with the pattern's topic gives
    it: what that line holds may be a value."""
    if not other.holds(branch, 12, only):
        return None
    closest = own.closest(branch)
    best = closest[0][0] if closest else 0
    theirs = [(c, f) for c, piece, f in other.closest(branch, only)
              if " " in piece.strip() and not f.where.startswith("scripts/tandem/Text.reds:")
              and 2 * c >= len(f.text.replace("…", "").replace("[script] ", ""))]
    if not theirs or theirs[0][0] < 12 or theirs[0][0] < best + 6:
        return None
    head = lead(branch)
    topic = head[:head.index(": ") + 2] if ": " in head else None
    if topic and any(f.text.replace("[script] ", "", 1).startswith(topic) and own.matches(branch, own.loose(f))
                     for f in ([hit] if hit else []) + [f for _, _, f in closest[:5]]):
        return None
    return theirs[0][1]


ONE_WORD_RE = "(?:)"  # before a one-word variable in a pattern (ere_to_python)


# What waits for a line to come (not what counts or refuses one).
AWAITED = {"expect", "loaded", "expect_partner", "expect_peer", "expect_peer2", "await_report", "await_preport"}
# A number of a pattern's own text, between words ("m: 0 s", "upgraded 2.00 ").
NUMBER = re.compile(r"(?<![\w.])-?[0-9]+(?:\.[0-9]+)?(?![\w.])")


def topic_of(text):
    text = text.replace("[script] ", "", 1)
    return text[:text.index(": ") + 2] if ": " in text else None


def other_topic(f, topic, branch):
    """Is the format a line of another topic than the pattern's? Not when it
    begins as the pattern does and a value says the rest (`street \\(m_traffic
    .Report())` for "street count: 5 (0 run by us": traffic-guest)."""
    if topic_of(f.text) == topic:
        return False
    start = f.text.removeprefix("[script] ").split("…", 1)[0]
    return len(start) < 3 or not lead(branch).startswith(start)


def own_line(branch, hit, topic, call, checker):
    """Why a pattern's match is not one: a line said once per game run
    awaited (it may be behind the mark: pair-hostworld-nodes, b32), or a
    number matched only inside another topic's notice texts (the phone's
    actions held "devices: … 0 s, by our V" and "shared vehicle 0": a Float
    and a guarded Int print otherwise, pair-device-steam and
    pair-remote-own-car, b29)."""
    if hit.once and call in AWAITED:
        other, _ = checker.search(branch, skip=lambda f: f.once or f.texts and other_topic(f, topic, branch))
        if other is None:
            return f"awaits a line said once per game run ({hit.where}: this.{hit.once} is never false again): it may be behind the mark; await what the run itself writes"
    if hit.texts and topic and other_topic(hit, topic, branch) and any(NUMBER.search(r) for r in required_runs(branch)):
        other, near = checker.search(branch, skip=lambda f: f.texts and other_topic(f, topic, branch))
        if other is None:
            nearest_line = f": {near[0].where}: {near[0].text[:120]}" if near else ""
            return f"matches only inside {hit.where}'s notice texts; no line of its own prints its number so{nearest_line}"
    return None


def literal_items(regex):
    """A regex's top-level text: its literal characters, \x01 for the rest."""
    out = []
    for op, av in P.parse(regex):
        out.append(chr(av) if op is C.LITERAL else "" if op in (C.AT,) else "\x01")
    return "".join(out)


def number_shapes(regex, checker):
    """A number written between a value pattern's words that the line
    building that value cannot print so (hostworld-leave waited for
    "upgraded 2.00": FloatToStringPrec prints 2, 2026-11-30)."""
    text = literal_items(regex)
    for m in NUMBER.finditer(text):
        left = text[:m.start()].rsplit("\x01", 1)[-1]
        right = text[m.end():].split("\x01", 1)[0]
        if not re.search(r"[A-Za-z]{3}", left) or (m.end() + len(right) < len(text) and not right):
            continue
        mini = re.escape(left[-24:]) + re.escape(m.group(0)) + re.escape(right[:12])
        word = re.findall(r"[A-Za-z]{3,}", left)[-1]
        alike = [f for f in checker.formats if word + " …" in f.text or word + ": …" in f.text]
        if alike and not any(checker.matches(mini, checker.loose(f)) for f in alike):
            return f"has {m.group(0)} after '{left.strip()}', which {alike[0].where} prints otherwise: {alike[0].text[:120]}"
    return None


def self_check():
    """The mistakes of 2026-12-05 these checks were written for are found:
    each alternative alone; the game's "joined (player" awaited in the
    mock's log (whose line is "+ player N (name)")."""
    assert alternatives(r"in the session|joined \(player") == ["in the session", r"joined \(player"]
    assert alternatives(r"(a|b)c") == [r"(a|b)c"] and alternatives(r"(?:a|b)") == ["a", "b"]
    game = [Format(concat([WILD, Val.lit(" joined (player "), WILD, Val.lit(", body "), WILD, Val.lit(")")]), "game")]
    peer = [Format(concat([Val.lit("+ player "), typed(INT), Val.lit(" ("), WILD, Val.lit(")")]), "peer"),
            Format(concat([Val.lit("sim: player "), WILD, Val.lit(" ("), WILD, Val.lit(") joined")]), "sim")]
    chars = set("".join(f.text for f in game + peer)) | set("joined (player")
    alphabet = Alphabet(chars)
    g, p = Checker(game, alphabet), Checker(peer, alphabet)
    for pattern, flagged in ((r"joined \(player", True), (r"\+ player [0-9]+ \(", False)):
        hit, _ = p.check(pattern)
        found = other_line(pattern, hit, p, g, None)
        assert bool(found) == flagged, (pattern, found)
    self_check_shapes()
    self_check_values()


def lines_of_source(text, cpp="", keyed=None):
    """{format's text: (regex, once)} of a script snippet (beside a C++
    one, and Text.reds texts {key: text})."""
    world = World()
    world.declare(text)
    for key, english in (keyed or {}).items():
        world.keyed[key] = Val.lit(english)
    script = Source(Path("t.reds"), text, True, world)
    found = []
    Source(Path("t.cpp"), cpp, False, world).formats([])
    script.formats(found)
    return {v.text: (spelt(v.regex), once) for v, _, once in found}


def self_check_values():
    """The values of 2026-12-06 are followed, and a match through a line
    whose values make any text is unproven: a long value keeps every
    alternative (a name beside every Name's texts); a TandemText key's own
    text (pair-phone-choices' "Ask … to join you"); a native's C++ report
    (pair-hostworld-nodes' "world state: "); a struct's text field
    (release-protocol-host's refusal in `e.notice`); a line whose values make
    any text, without the pattern's first words (mods.cpp's gave "npcs: npc
    N's melee hit"); a format a lambda is given (config.cpp's Bad)."""
    long = Val("(?:" + "|".join(re.escape(f"text{n} ") * 20 for n in range(400)) + ")", "…")
    kept = either([long, Val.lit("tandem-peer")])
    assert NAME.fullmatch(kept.regex) and holds(kept.regex, re.escape("tandem-peer")) and holds(kept.regex, re.escape("text399 "))
    phone = lines_of_source('func F() { TandemNative.Log(s"holocall: \\(TandemText.F("Phone-Invite", name)) chosen"); }',
                            keyed={"Phone-Invite": "Ask {1} to join you"})
    assert re.fullmatch(next(r for t, (r, _) in phone.items() if "holocall" in t), "holocall: Ask {1} to join you chosen")
    world = lines_of_source(
        'class O { public static native func StateReport() -> String }\n'
        'func F() { TandemNative.Log(s"world: \\(O.StateReport()); keys"); }',
        'struct R { static Red::CString StateReport() { return Text(Report()); } };\n'
        'Red::CString Text(std::string_view text) { return Red::CString(std::string(text).c_str()); }\n'
        'std::string Report() { return std::format("world state: {} nodes set", n); }\n')
    assert re.fullmatch(next(r for t, (r, _) in world.items() if "world:" in t), "world: world state: 5 nodes set; keys")
    world = World()
    cpp = Source(Path("t.cpp"), 'struct JoinRefused {\n  std::string name;\n  std::string notice;\n};\n'
                 'void A(std::vector<E> &out) { out.push_back(JoinRefused{who, std::format("{} could not join: x", who)}); }\n'
                 'void B(const JoinRefused &e) { log::Info("notice: {}", e.notice); }\n', False, world)
    found = []
    cpp.formats(found)
    notice = next(v for v, _, _ in found if v.text.startswith("notice: "))
    assert re.fullmatch(spelt(notice.regex), "notice: tandem-peer could not join: x")
    found = []
    Source(Path("t.cpp"), 'bool A(int number) {\n  const auto Bad = [number]<typename... Args>(std::format_string<Args...> what, '
           'Args &&...args) {\n    const auto text = std::format(what, std::forward<Args>(args)...);\n'
           '    log::Warn("setting: {}", text);\n    return false;\n  };\n'
           '  return Bad("last_address is host or host:port, not {}", value);\n}\n', False, World()).formats(found)
    setting = next(v for v, _, _ in found if v.text.startswith("setting: "))
    assert re.fullmatch(spelt(setting.regex), "setting: last_address is host or host:port, not x")
    # However many texts a value can be, each is found and no other: a table
    # of 4000 held by a value held by a value.
    table = either([Val.lit(f"Text {n} of the table") for n in range(4000)])
    menu = Format(concat([Val.lit("menu: row "), either([concat([Val.lit("shows "), table]), Val.lit("is hidden")])]), "menu")
    anything = Format(concat([Val.lit("mods: unknown "), WILD, Val("(?:" + GENERIC + "|: )*", "…")]), "anything")
    checker = Checker([menu, anything], Alphabet(set(menu.text + anything.text) | set("Text 0123456789 of the table npcs: 5 held")))
    for n in (0, 1789, 3999):
        assert checker.search(f"menu: row shows Text {n} of the table")[0] is menu
    assert checker.search("menu: row shows Text 4000 of the table")[0] is None
    assert checker.search("npcs: npc 5 held")[0] is None and checker.universal(anything)


def self_check_shapes():
    """The value shapes, marks and roles of b29 to b32 are still found:
    a Float local (pair-device-steam's "0 s"), an Int its ternary says is
    not 0 (pair-remote-own-car's "shared vehicle 0"), FloatToStringPrec
    (hostworld-leave's "2.00"), a one-word variable (pair-remote-camera), a
    number inside another topic's notice texts, a line said once per game
    run (pair-hostworld-nodes)."""
    steam = lines_of_source('func F(c: Int32) { let seconds = c == 3 ? 0.0 : ps.GetDistractionDuration(a);\n'
                            '  TandemNative.Log(s"devices: hack at \\(d) m: \\(seconds) s, by our V"); }')
    regex = next(r for t, (r, _) in steam.items() if "by our V" in t)
    assert re.search(regex, "devices: hack at 3 m: 0.000000 s, by our V") and not re.search(regex, "devices: hack at 3 m: 0 s, by our V")
    car = lines_of_source('func F() { TandemNative.Log(s"remote: our V drives \\(d) m from its body\\(ours.traffic != 0u ? s", shared vehicle \\(ours.traffic)" : "")"); }')
    regex = next(r for t, (r, _) in car.items() if "remote:" in t)
    assert re.fullmatch(regex, "remote: our V drives 4 m from its body, shared vehicle 7")
    assert not re.fullmatch(regex, "remote: our V drives 4 m from its body, shared vehicle 0")
    leave = Format(concat([Val.lit("[script] quality "), typed(PREC), Val.lit(" upgraded "), typed(PREC), Val.lit(" level")]), "VRecordTest")
    checker = Checker([leave], Alphabet(set(leave.text) | set("2.0")))
    assert number_shapes(r"upgraded 2\.00 .* parts", checker) and not number_shapes(r"upgraded 2 .* parts", checker)
    camera = "camera=$(since | grep -oE 'nearest camera [0-9a-f]+' | tail -1 | cut -d' ' -f3)\n"
    assert one_word_vars(camera) == {"camera": "[0-9a-f]+"} and not one_word_vars(camera + "query camera device\n")
    named = lines_of_source(
        'class TandemDevices { public static func Name(d: Int32) -> String { return s"\\(TandemNative.EntityHex(d)) \\(NameToString(c))"; } }\n'
        'class Other { public func Name() -> String { return "x"; } }\n'
        'class D { func F() { TandemNative.Log(s"devices: at camera \\(TandemDevices.Name(device)): here"); } }')
    regex = next(r for t, (r, _) in named.items() if t.startswith("devices:"))
    assert re.fullmatch(regex, "devices: at camera ab12 Cls: here") and not re.fullmatch(regex, "devices: at camera x: here")
    held = Format(Val(re.escape("[script] phone: actions: ") + "(?:Join|devices: hack at 1 m: 0 s, by our V)", "[script] phone: actions: …"), "phone")
    held.texts = True
    own = Format(concat([Val.lit("[script] devices: hack at "), typed(FLOAT), Val.lit(" m: "), typed(FLOAT), Val.lit(" s, by our V")]), "devices")
    checker = Checker([held, own], Alphabet(set(held.text + own.text) | set("0123456789.")))
    pattern = r"devices: hack at [0-9.]+ m: 0 s, by our V"
    hit, _ = checker.search(pattern)
    assert hit is held and own_line(pattern, hit, "devices: ", "expect", checker)
    once = 'class H { let m_said: Bool;\n func T() { if !this.m_said { this.m_said = true; TandemNative.Log("host world: keys said"); } } }'
    assert lines_of_source(once)["host world: keys said"][1] == "m_said"
    assert lines_of_source(once.replace("} } }", "} }\n func S() { this.m_said = false; } }"))["host world: keys said"][1] is None


def alternatives(regex):
    """A pattern's top-level alternatives, or the pattern alone; a pattern
    that is one group of alternatives is split inside it."""

    def split(s):
        out, depth, in_class, start, i = [], 0, False, 0, 0
        while i < len(s):
            c = s[i]
            if c == "\\":
                i += 2
                continue
            if in_class:
                in_class = c != "]"
            elif c == "[":
                in_class = True
                i += 1 + (s[i + 1:i + 2] == "^")
                continue  # (a ] right after [ or [^ is a character)
            elif c == "(":
                depth += 1
            elif c == ")":
                depth -= 1
            elif c == "|" and depth == 0:
                out.append(s[start:i])
                start = i + 1
            i += 1
        out.append(s[start:])
        return out

    parts = split(regex)
    if len(parts) == 1 and regex.startswith("(") and regex.endswith(")") and not regex.startswith("(?:.*)"):
        inner = regex[3:-1] if regex.startswith("(?:") else regex[1:-1]
        if split("(" + inner + ")") == ["(" + inner + ")"] and _balanced(inner):
            parts = split(inner)
    return parts


def _balanced(s):
    depth, i = 0, 0
    while i < len(s):
        if s[i] == "\\":
            i += 2
            continue
        depth += {"(": 1, ")": -1}.get(s[i], 0)
        if depth < 0:
            return False
        i += 1
    return depth == 0


def common(runs, text):
    """The longest piece of any run found whole in text: (length, piece)."""
    best, piece = 0, ""
    for run in runs:
        for i in range(len(run) - best):
            while i + best < len(run) and run[i:i + best + 1] in text:
                best += 1
                piece = run[i:i + best]
    return best, piece


# A record's name, which a value can hold whole (not the line's own words).
RECORDISH = re.compile(r"[A-Za-z_][A-Za-z0-9_]*\.[A-Za-z0-9_.]+")


@lru_cache(maxsize=256)
def words_of(regex):
    """The pattern's literal runs, records' names out."""
    regex = re.sub(r"[A-Za-z_][A-Za-z0-9_]*(?:\\?\.[A-Za-z0-9_]+)+", "(?:.*)", regex)
    return [p for r in required_runs(regex) for p in RECORDISH.split(r) if len(p) >= 3]


def scenario_print(path):
    return hashlib.sha256(f"{path}\0".removeprefix(str(ROOT)).encode() + path.read_bytes()).hexdigest()


def main(argv):
    gc.disable()  # (millions of small tuples, no cycles to speak of)
    self_check()
    verbose = "-v" in argv
    names = [a for a in argv if not a.startswith("-")]
    paths = [Path(a).resolve() for a in names] if names else sorted((ROOT / "tools/scenarios").glob("*.sh"))
    name = []
    sides = collect(name)
    passed = name[0].with_suffix(".passed")
    prints = {path: scenario_print(path) for path in paths}
    if not verbose and not ALWAYS:
        try:
            done = set(passed.read_text().split())
        except OSError:
            done = set()
        paths = [path for path in paths if prints[path] not in done]
        if not paths:
            return 0
    game, peer = (unique(side) for side in sides)
    called = [(path, line, side, pattern, call) for path in paths for line, side, pattern, call in patterns_called(path)]
    found = [(path, line, side, pattern) for path, line, side, pattern, _ in called if side != "value"]
    calls = {(path, line, pattern): call for path, line, side, pattern, call in called}
    values = [(path, line, pattern) for path, line, side, pattern, _ in called if side == "value"]
    chars = set()
    for f in game + peer:
        chars.update(f.text)
    for _, _, _, pattern, _ in called:
        chars.update(pattern)
    alphabet = Alphabet(chars)
    checkers = {"game": Checker(game, alphabet), "peer": Checker(peer, alphabet)}
    # The formats only the other side writes (core's lines are both sides').
    regexes = {side: {f.regex for f in c.formats} for side, c in checkers.items()}
    only = {side: bits_of((n for n, f in enumerate(c.formats) if f.regex not in regexes[other]), len(c.formats))
            for (side, c), other in zip(checkers.items(), ("peer", "game"))}
    logs = {"game": "the game's log", "peer": "the mock player's log"}
    problems = checked = skipped = 0
    wrong = set()  # the scenarios with a finding
    for path, line, side, pattern in found:
        where = f"{path.relative_to(ROOT)}:{line}"
        regex, why = ere_to_python(pattern)
        if why:
            print(f"{where}: '{pattern.replace(VAR, '$…')}' {why}", file=sys.stderr)
            problems += 1
            wrong.add(path)
            continue
        other = "peer" if side == "game" else "game"
        # Each alternative on its own: one that matches nothing is a wording
        # gone (or never there), even when another still matches.
        branches = alternatives(regex)
        for branch in branches:
            shown = (branch if len(branches) > 1 else pattern).replace("(?:.*)", "$…").replace(VAR, "$…")
            shown = re.sub(r"\(\?:\)\(\?:[^)]*\)|[\ue010-\ue0ff]", "$…", shown)
            what = f"'{shown}'" + (f" (an alternative of '{pattern.replace(VAR, '$…')}')" if len(branches) > 1 else "")
            result = checkers[side].check(branch)
            if result is None:
                skipped += 1
                continue
            checked += 1
            hit, near = result
            if excused(path, line):
                # (none matches: a line of the pattern's topic, its values
                # any words; the host's refusal, in a guest's lines, came
                # over the wire)
                head = lead(branch)
                topic = head[:head.index(": ") + 2] if ": " in head else None
                hit = hit or next((f for f in checkers[side].formats if topic and topic_of(f.text) == topic
                                   and checkers[side].matches(branch, checkers[side].loose(f))), None)
                if verbose and hit:
                    print(f"{where}: {what} <- {hit.where}: {hit.text[:160]} (excused)")
                if hit:
                    continue
            else:
                head = lead(branch)
                topic = head[:head.index(": ") + 2] if ": " in head else None
                theirs = other_line(branch, hit, checkers[side], checkers[other], only[other])
                if theirs:
                    problems += 1
                    wrong.add(path)
                    print(f"{where}: {what} reads as {logs[other]}'s line, not {logs[side]}'s: {theirs.where}: {theirs.text[:160]}", file=sys.stderr)
                    continue
                if hit and (why := own_line(branch, hit, topic, calls.get((path, line, pattern)), checkers[side])):
                    problems += 1
                    wrong.add(path)
                    print(f"{where}: {what} {why}", file=sys.stderr)
                    continue
                # A variable that holds one word (each Class.Func(...) is
                # that class's own: another class's function of that name
                # gave TandemDevices.Name every notice's text):
                # pair-remote-camera's "at camera $camera: " left the class
                # name out, b29.
                if hit and ONE_WORD_RE in branch:
                    other, near = checkers[side].search(branch)
                    # (and through the line it reads most like, when another
                    # gives it only through its values: "devices: … …: …")
                    close = checkers[side].closest(branch)
                    alike = [f for c, _, f in close if c == close[0][0] >= 12 and topic and topic_of(f.text) == topic] if close else []
                    words = set(re.findall(r"[A-Za-z]{2,}", " ".join(words_of(branch))))
                    lacking = other is not None and any(
                        w not in re.findall(r"[A-Za-z]{2,}", other.text) and all(w in re.findall(r"[A-Za-z]{2,}", f.text) for f in alike)
                        for w in words)
                    if lacking and alike and other not in alike and not any(
                            checkers[side].matches(branch, f) for f in alike):
                        other, near = None, alike
                    if other is None:
                        problems += 1
                        wrong.add(path)
                        nearest_line = f": {near[0].where}: {near[0].text[:120]}" if near else ""
                        print(f"{where}: {what} matches no line with its one-word variable one word (each Class.Func its own class's){nearest_line}", file=sys.stderr)
                        continue
                if hit:
                    # Matched only through another line's values, while the
                    # line it reads like cannot give it (pair-device-steam's
                    # "(activation, 0 s)": a Float reads 0.000000, 2026-12-01).
                    # Not when that line is a notice's (its text is a value of
                    # other lines too).
                    near_hit = common(words_of(branch), hit.text)[0]
                    off_topic = not hit.text.replace("[script] ", "", 1).startswith(topic or "\0")
                    closest = checkers[side].closest(branch) if off_topic and checkers[side].holds(branch, max(16, near_hit + 8)) else []
                    best = closest[0][0] if closest else 0
                    # The lines alike: of the pattern's topic ("devices: "),
                    # read with values of any words (what the collector does
                    # not follow); typed ones (a Float's digits) as typed.
                    alike = [f for c, _, f in closest if c >= best - 4
                             and f.text.replace("[script] ", "", 1).startswith(topic or "\0")]
                    # (A line of the pattern's own topic matched through its
                    # values is what the collector cannot follow: trusted.)
                    if best >= 16 and near_hit + 8 <= best and alike and off_topic and not any("Text.reds" in f.where for f in alike):
                        if not any(checkers[side].matches(branch, checkers[side].loose(f)) for f in alike):
                            problems += 1
                            wrong.add(path)
                            print(f"{where}: {what} matches {hit.where} only through its values ({hit.text[:100]}); the line it reads like does not give it: {alike[0].where}: {alike[0].text[:160]}", file=sys.stderr)
                            continue
                    if verbose:
                        print(f"{where}: {what} <- {hit.where}: {hit.text[:160]}")
                    continue
            problems += 1
            wrong.add(path)
            if lost := checkers[side].lost.get(branch):
                print(f"{where}: {what} is unproven: it matches only {lost[0].where} ({lost[0].text[:120]}) {lost[1]}: "
                      f"name what that value can be in a form the collector reads", file=sys.stderr)
                continue
            print(f"{where}: no line of {logs[side]} matches {what}", file=sys.stderr)
            for f in near:
                print(f"    nearest: {f.where}: {f.text[:200]}", file=sys.stderr)
    for path, line, pattern in values:
        regex, why = ere_to_python(pattern)
        if regex and (why := number_shapes(regex, checkers["game"])):
            problems += 1
            wrong.add(path)
            print(f"{path.relative_to(ROOT)}:{line}: the value '{pattern.replace(VAR, '$…')}' {why}", file=sys.stderr)
    if verbose:
        print(f"{len(game)} game formats, {len(peer)} mock-player formats; {checked} patterns checked, {skipped} with no literal to check")
    try:
        with passed.open("a") as out:
            out.write("".join(f"{prints[path]}\n" for path in paths
                              if path not in wrong and scenario_print(path) == prints[path]))
    except OSError:
        pass
    if problems:
        print(f"scenarios-patterns: {problems} pattern(s) match no log line", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
