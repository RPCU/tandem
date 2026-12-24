#!/usr/bin/env python3
"""Fail on a value read through a temporary in scripts/tandem.

The game's scc compiles them without a word, but the script VM reads such
an operand by address, and a call's result has none: it reads some other
variable. redscript's own diagnostic for this (INVALID_TEMP_USE,
compiler/src/diagnostics/invalid_temp_use.rs) is not among the passes the
game's scc runs. Seen in game: `ArrayContains(system.PuppetPlayers(), p)`
was false for a player in the list, so the police forgot every remote V's
level on the tick they learnt it (2026-11-21); `Labels()[i]` read an empty
String (2026-11-20, tools/menu-check.py). The vanilla scripts never do
either. Refused here:

- an array intrinsic (ArraySize, ArrayContains, ArrayCount, ArrayFindFirst,
  ArrayFindLast, ArrayLast, ArrayPop) on anything but a variable, a field
  or an element of one: `ArraySize(f())`, `ArrayContains(a.GetTags(), t)`;
- a field of a struct a call returned: `GetWorldPosition().X`,
  `TandemNative.SessionStatus().role` (the callee's declared return type is
  looked up in our scripts, the vanilla dump when it is there, and the
  math structs);
- a call's result, a cast or any other expression passed to a
  `script_ref<>` parameter of a struct, an array or a handle:
  `EntityID.ToHash(npc.GetEntityID())` hashed some other EntityID, so the
  NPC share's look-up found none of the NPCs it knew and admitted every one
  as new on every round (share-even, 2026-12-23). redscript 1.0 refuses
  exactly these (a temporary String, CName, TweakDBID or number is copied
  and passes). Declarations: our scripts, the vanilla dump and Codeware's
  scripts when they are cached, and REFS for CI.

Put the value in a local first: `let tags = record.GameplayTags();`.
A field of a class a call returned (`GetAllBlackboardDefs().UIGameData`)
is fine: the handle is the address.

Usage: tools/scripts-temporaries.py [DIR]   (exit 1 on a temporary read)
"""

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
VANILLA = Path.home() / ".cache/tandem/ref/gamescripts/vanilla/final.reds"
CODEWARE = Path.home() / ".cache/tandem/ref/codeware/scripts"
# Codeware's natives with a struct script_ref we call, for CI (no cache):
# (name, arity) -> the positions of such parameters.
REFS = {("ToHash", 1): {0}}
# A temporary of these types passes a script_ref (redscript 1.0 copies it).
PLAIN = {"Bool", "Int8", "Int16", "Int32", "Int64", "Uint8", "Uint16", "Uint32", "Uint64",
         "Float", "Double", "String", "CName", "TweakDBID", "ResRef", "redResourceReferenceScriptToken",
         "LocalizationString"}
REF = re.compile(r"script_ref\s*<\s*(.+)>\s*$")
CALLED = re.compile(r"(?<![\w.]func )(?<!func )\b(\w+)\s*\(")
INTRINSICS = ("ArraySize", "ArrayContains", "ArrayCount", "ArrayFindFirst",
              "ArrayFindLast", "ArrayLast", "ArrayPop")
MATH = {"Vector2", "Vector3", "Vector4", "Quaternion", "EulerAngles", "WorldPosition",
        "WorldTransform", "Transform", "EntityID", "ItemID", "Color", "HDRColor"}
CALL = re.compile(r"\b(" + "|".join(INTRINSICS) + r")\s*\(")
FIELD = re.compile(r"\b(\w+)\s*(\((?:[^()]|\((?:[^()]|\([^()]*\))*\))*\))\s*\.\s*(\w+)\b(?!\s*\()")
VARIABLE = re.compile(r"^(?:this|\w+)(?:\s*\.\s*\w+|\s*\[[^\[\]]*\])*$")


# What needs no look: code up to a comment or a string, a string's text up to
# its end, an escape or a line's end.
CODE_RUN = re.compile(r'[^/"]+')
TEXT_RUN = re.compile(r'[^"\\\n]+')


def strip(text: str) -> str:
    """The code without comments and string literals, same offsets and lines."""
    out, i, n = [], 0, len(text)
    while i < n:
        if m := CODE_RUN.match(text, i):
            out.append(m.group())
            i = m.end()
        elif text.startswith("//", i):
            j = text.find("\n", i)
            j = n if j < 0 else j
            out.append(" " * (j - i))
            i = j
        elif text.startswith("/*", i):
            j = text.find("*/", i + 2)
            j = n if j < 0 else j + 2
            out.append(re.sub(r"[^\n]", " ", text[i:j]))
            i = j
        elif text[i] == '"':
            # Blanked, but for the interpolations of s"...\(expr)...": code.
            out.append(" ")
            j = i + 1
            while j < n and text[j] != '"':
                if m := TEXT_RUN.match(text, j):
                    out.append(" " * len(m.group()))
                    j = m.end()
                elif text.startswith("\\(", j):
                    depth, k = 1, j + 2
                    while k < n and depth:
                        depth += {"(": 1, ")": -1}.get(text[k], 0)
                        k += 1
                    out.append("  " + text[j + 2:k - 1] + " ")
                    j = k
                elif text[j] == "\\":
                    out.append("  ")
                    j += 2
                else:
                    out.append("\n" if text[j] == "\n" else " ")
                    j += 1
            out.append(" ")
            i = j + 1
        else:
            out.append(text[i])
            i += 1
    return "".join(out)


def first_argument(code: str, start: int) -> str:
    """The text of the first argument of the call whose '(' is at start."""
    depth, i = 0, start
    while i < len(code):
        c = code[i]
        if c in "([":
            depth += 1
        elif c in ")]":
            depth -= 1
            if depth == 0:
                return code[start + 1:i]
        elif c == "," and depth == 1:
            return code[start + 1:i]
        i += 1
    return code[start + 1:]


def arguments(code: str, start: int) -> list:
    """The texts of the arguments of the call whose '(' is at start."""
    depth, i, begin, found = 0, start, start + 1, []
    while i < len(code):
        c = code[i]
        if c in "([":
            depth += 1
        elif c in ")]":
            depth -= 1
            if depth == 0:
                found.append(code[begin:i])
                break
        elif c == "," and depth == 1:
            found.append(code[begin:i])
            begin = i + 1
        i += 1
    return [a for a in found if a.strip()]


# The declarations looked for by their own word first (`\bfunc`, `^\s*…enum`
# try every place of the 20 MB of vanilla scripts): (the word, the rest).
MODIFIERS = {
    "enum": re.compile(r"\s*(?:(?:public|private|protected|importonly|native)\s+)*"),
    "struct": re.compile(r"\s*(?:(?:public|private|protected|final|importonly|native|abstract)\s+)*"),
}
NAMED = {"enum": re.compile(r"enum\s+(\w+)"), "struct": re.compile(r"struct\s+(\w+)")}
FUNCS = {
    "params": re.compile(r"func\s+(\w+)\s*\(([^()]*)\)"),
    "returns": re.compile(r"func\s+(\w+)\s*\([^()]*\)\s*->\s*([\w<>]+)"),
}


def types(text: str, word: str) -> list:
    """The enums or structs a text declares ."""
    return [m.group(1) for m in NAMED[word].finditer(text)
            if MODIFIERS[word].fullmatch(text, text.rfind("\n", 0, m.start()) + 1, m.start())]


def functions(text: str, what: str) -> list:
    """(name, parameters or type returned) of the functions a text declares."""
    return [m.groups() for m in FUNCS[what].finditer(text)
            if not (m.start() and (text[m.start() - 1].isalnum() or text[m.start() - 1] == "_"))]


def struct_refs(texts: list) -> dict:
    """(name, arity) -> positions where every declaration takes a script_ref
    of a type a temporary cannot pass (not PLAIN, not an enum)."""
    enums = set()
    for text in texts:
        enums.update(types(text, "enum"))
    refs = {}
    for text in texts:
        for name, params in functions(text, "params"):
            kinds = [p.split(":", 1)[-1].strip() for p in re.split(r",(?![^<]*>)", params)
                     if p.strip()]
            positions = set()
            for i, kind in enumerate(kinds):
                m = REF.match(kind)
                if m and m.group(1).strip() not in PLAIN | enums:
                    positions.add(i)
            key = (name, len(kinds))
            refs[key] = positions if key not in refs else refs[key] & positions
    for key, positions in REFS.items():
        refs.setdefault(key, positions)
    return refs


def main() -> int:
    directory = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "scripts/tandem"
    files = sorted(directory.rglob("*.reds"))
    sources = {path: strip(path.read_text()) for path in files}
    structs = set(MATH)
    returns = {}
    texts = list(sources.values())
    if VANILLA.exists():
        texts.append(VANILLA.read_text(errors="replace"))
    declared = list(texts)
    if CODEWARE.exists():
        declared += [path.read_text(errors="replace") for path in CODEWARE.rglob("*.reds")]
    refs = struct_refs(declared)
    for text in texts:
        structs.update(types(text, "struct"))
        for name, kind in functions(text, "returns"):
            returns.setdefault(name, set()).add(kind)
    asked = {name for (name, _), positions in refs.items() if positions}
    found = 0
    for path, code in sources.items():
        def line_of(offset: int) -> int:
            return code.count("\n", 0, offset) + 1

        for m in CALL.finditer(code):
            argument = first_argument(code, m.end() - 1).strip()
            if argument and not VARIABLE.match(argument):
                print(f"{path}:{line_of(m.start())}: {m.group(1)}({argument}...) reads a "
                      f"temporary: put it in a local first", file=sys.stderr)
                found += 1
        for m in FIELD.finditer(code):
            name, field = m.group(1), m.group(3)
            if name in INTRINSICS or name in ("if", "while", "for", "switch", "return"):
                continue
            kinds = returns.get(name, set()) - {"Void"}
            if kinds and all(k in structs for k in kinds):
                print(f"{path}:{line_of(m.start())}: {name}(...).{field} reads a field of a "
                      f"returned struct: put it in a local first", file=sys.stderr)
                found += 1
        for m in CALLED.finditer(code):
            if m.group(1) not in asked:
                continue
            given = arguments(code, m.end() - 1)
            for i in sorted(refs.get((m.group(1), len(given)), ())):
                argument = given[i].strip()
                if not VARIABLE.match(argument):
                    print(f"{path}:{line_of(m.start())}: {m.group(1)}({argument}) passes a "
                          f"temporary to a script_ref: put it in a local first", file=sys.stderr)
                    found += 1
    if found:
        print(f"scripts-temporaries: {found} temporary read(s)", file=sys.stderr)
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
