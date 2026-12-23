"""The patterns a scenario looks for (grep, sed, awk), as Python's, and a
line each could find."""

import re
from re import _constants as C
from re import _parser as parser

CLASSES = {"space": r"\s", "digit": "0-9", "alpha": "A-Za-z", "alnum": "A-Za-z0-9", "xdigit": "0-9A-Fa-f",
           "upper": "A-Z", "lower": "a-z", "punct": r"!-/:-@\[-`{-~", "cntrl": r"\x00-\x1f"}
WITH_VALUE = set("mABCefd")


def extended(pattern, basic=False):
    """grep -E's pattern (or plain grep's) as Python reads it."""
    if basic:
        # In a basic pattern + ? | ( ) { } are themselves unless escaped.
        pattern = re.sub(r"\\?[+?|(){}]", lambda m: m.group(0)[1] if len(m.group(0)) == 2 else "\\" + m.group(0), pattern)
    pattern = re.sub(r"\[:(\w+):\]", lambda m: CLASSES.get(m.group(1), ""), pattern)
    return re.sub(r"\\[<>]", r"\\b", pattern)


def compiled(pattern):
    try:
        return re.compile(pattern)
    except re.error:
        return None


def of_grep(args):
    """(pattern, files) of a grep looking for a line, or None (grep -v, a -f)."""
    pattern, files, fixed, extended_, rest = None, [], False, False, list(args)
    while rest:
        arg = rest.pop(0)
        if arg == "--":
            files += rest
            break
        if arg.startswith("--") or not arg.startswith("-") or arg == "-":
            if not arg.startswith("--"):
                files.append(arg)
            continue
        for n, letter in enumerate(arg[1:], 1):
            if letter in "vfxL":
                return None
            fixed |= letter == "F"
            extended_ |= letter in "EP"
            if letter in WITH_VALUE:
                value = arg[n + 1:] or (rest.pop(0) if rest else "")
                if letter == "e":
                    pattern = value
                break
    if pattern is None:
        if not files:
            return None
        pattern = files.pop(0)
    return (re.escape(pattern) if fixed else extended(pattern, basic=not extended_)), files


def of_sed(args):
    """The pattern of sed -n 's/…/…/p', or None."""
    if not any(a.startswith("-n") for a in args):
        return None
    basic = not any(a in ("-E", "-nE", "-r") for a in args)
    for arg in args:
        m = re.match(r"s(.)((?:\\.|(?!\1).)+)\1.*\1[gI]*p", arg)
        if m:
            return extended(m.group(2), basic), []
    return None


def of_awk(args):
    """The first /…/ of an awk program that a rule begins with, or None."""
    for arg in args:
        m = re.search(r"(?:^|[;}\n{]|&&)\s*/((?:\\.|[^/\n\\])+)/\s*(?:\{|&&)", arg)
        if m:
            return extended(m.group(1)), []
    return None


def sample(pattern):
    """A short text the pattern finds: the first of its alternatives, one of
    each repetition."""
    out = []

    def char(items):
        negative, taken = False, []
        for op, value in items:
            if op is C.NEGATE:
                negative = True
            elif op is C.LITERAL:
                taken.append(chr(value))
            elif op is C.RANGE:
                taken += [chr(c) for c in range(value[0], value[1] + 1)]
            elif op is C.CATEGORY:
                taken += {C.CATEGORY_DIGIT: "0123456789", C.CATEGORY_SPACE: " \t", C.CATEGORY_WORD: "x1_"}.get(value, "x")
        if negative:
            return next((c for c in "x1 -a" if c not in taken), "~")
        return next((c for c in "1a" if c in taken), taken[0] if taken else "x")

    def walk(tree):
        for op, value in tree:
            if op is C.LITERAL:
                out.append(chr(value))
            elif op is C.NOT_LITERAL:
                out.append("y" if value == ord("x") else "x")
            elif op is C.ANY:
                out.append("x")
            elif op is C.IN:
                out.append(char(value))
            elif op is C.BRANCH:
                walk(value[1][0])
            elif op is C.SUBPATTERN:
                walk(value[-1])
            elif op in (C.MAX_REPEAT, C.MIN_REPEAT):
                low, _, body = value
                for _ in range(low if low else 0):
                    walk(body)

    walk(parser.parse(pattern))
    return "".join(out)
