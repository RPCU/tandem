#!/usr/bin/env python3
"""Every list and text of a message has its bound in proto::Decode.

A message's vectors and strings are sized from a count on the wire: one
with no bound in `Decode` (core/src/protocol.cpp) lets a peer make a game
keep and pass on as much as a packet holds. For every `std::vector` and
`std::string` field of a struct in core/include/tandem/protocol.hpp, the
check of its message (the `std::get_if<Struct>` statement or the
`Fits(const Struct &…)` function; for a struct held in another's list, the
holder's) must read `field.size()`, or `Fits` the struct that holds it.
A field bounded another way is listed in EXEMPT with why.
"""

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
HEADER = ROOT / "core" / "include" / "tandem" / "protocol.hpp"
SOURCE = ROOT / "core" / "src" / "protocol.cpp"

# (struct, field): why it needs no size() of its own.
EXEMPT = {
    ("PoseFrame", "rotations"): "sized by the frame's own reader from its codes (serialize)",
}


def structs(text: str) -> dict[str, list[tuple[str, str]]]:
    """Each struct's variable-length fields: (name, element type or '')."""
    out: dict[str, list[tuple[str, str]]] = {}
    name = None
    for line in text.splitlines():
        start = re.match(r"struct (\w+)\b[^;]*$", line)
        if start:
            name = start.group(1)
        elif line.startswith("};"):
            name = None
        field = re.match(r"\s+std::(vector<([\w:]+)>|string) (\w+)(\{\})?;", line)
        if field and name:
            out.setdefault(name, []).append((field.group(3), field.group(2) or ""))
    return out


def blocks(text: str) -> dict[str, str]:
    """The text that checks each struct: its get_if statements and its Fits."""
    out: dict[str, str] = {}
    for match in re.finditer(r"std::get_if<(\w+)>\(&message\)(.*?)return std::nullopt;", text, re.S):
        out[match.group(1)] = out.get(match.group(1), "") + match.group(2)
    for match in re.finditer(r"^bool Fits\(const (\w+) &\w+\) \{\n(.*?)^\}", text, re.S | re.M):
        out[match.group(1)] = out.get(match.group(1), "") + match.group(2)
    return out


def main() -> int:
    fields = structs(HEADER.read_text(encoding="utf-8"))
    checks = blocks(SOURCE.read_text(encoding="utf-8"))
    # Who holds a struct in a list (ChoiceOption: ChoiceHub), or whole (a
    # RigPose in a ListenRig: found by its Fits being called on a member).
    holders: dict[str, list[str]] = {}
    for holder, items in fields.items():
        for _, element in items:
            holders.setdefault(element.split("::")[-1], []).append(holder)
    for holder, block in checks.items():
        for held in fields:
            if held != holder and re.search(r"Fits\(\s*\*?\w+(->|\.)\w+\)", block) and held in block:
                holders.setdefault(held, []).append(holder)
    errors = []
    for name, items in sorted(fields.items()):
        where = checks.get(name, "")
        for holder in holders.get(name, []):
            where += checks.get(holder, "")
        for field, _ in items:
            if (name, field) in EXEMPT:
                continue
            if not re.search(rf"\b{field}\.size\(\)|\b{field}\.empty\(\)|\b{field}\)", where):
                errors.append(f"{name}.{field}: no bound in Decode (its get_if or Fits)")
    for error in errors:
        print(f"decode-bounds: {error}")
    if errors:
        return 1
    total = sum(len(items) for items in fields.values())
    print(f"decode-bounds: ok, {total} lists and texts of {len(fields)} structs bounded")
    return 0


if __name__ == "__main__":
    sys.exit(main())
