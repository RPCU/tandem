#!/usr/bin/env python3
"""The plugin's reasons the scripts translate are the ones the plugin says.

`TandemText.Reason` (scripts/tandem/Text.reds) turns a reason the plugin
gives in English (why a session ended, why a join was refused) into the
player's language: by the exact sentence (`ReasonKey`'s table) or by how it
starts (`StrBeginsWith(reason, "...")`). A sentence reworded in C++ and not
there is shown in English with no error anywhere: the version refusal was
matched by "protocol version ", which no code said any more (2026-12-13).

Every sentence of the table and every start must be found in a string
literal of core/ or plugin/src (adjacent literals joined), and the table's
two lists must be as long as each other.
"""

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
TEXT = ROOT / "scripts" / "tandem" / "Text.reds"
SOURCES = ("core/src", "core/include/tandem", "plugin/src")
STRING = r'"((?:[^"\\]|\\.)*)"'


def literals() -> str:
    """Every C++ string literal, adjacent ones joined, one per line."""
    out = []
    for folder in SOURCES:
        for path in sorted((ROOT / folder).rglob("*")):
            if path.suffix not in (".cpp", ".hpp", ".inc"):
                continue
            text = path.read_text(encoding="utf-8", errors="replace")
            text = re.sub(r'"\s*\n\s*"', "", text)
            out.extend(m.group(1).replace('\\"', '"') for m in re.finditer(STRING, text))
    return "\n".join(out)


def main() -> int:
    text = TEXT.read_text(encoding="utf-8")
    body = re.search(r"func Reason\(.*?\n  }\n", text, re.S)
    table = re.search(r"func ReasonKey\(.*?\n  }\n", text, re.S)
    if not body or not table:
        print("reasons:check: TandemText.Reason or ReasonKey not found in Text.reds")
        return 1
    lists = re.findall(r"let (reasons|keys) = \[(.*?)\];", table.group(0), re.S)
    found = {name: re.findall(STRING, items) for name, items in lists}
    reasons, keys = found.get("reasons", []), found.get("keys", [])
    errors = []
    if not reasons or len(reasons) != len(keys):
        errors.append(f"ReasonKey: {len(reasons)} reasons for {len(keys)} keys")
    said = literals()
    for reason in reasons:
        if reason not in said.split("\n"):
            errors.append(f'ReasonKey: no C++ literal is "{reason}"')
    starts = re.findall(r"StrBeginsWith\(reason, " + STRING + r"\)", body.group(0))
    for start in starts:
        if not any(line.startswith(start) for line in said.split("\n")):
            errors.append(f'Reason: no C++ literal starts with "{start}"')
    for key in keys:
        if f'"Tandem-{key}"' not in text:
            errors.append(f"ReasonKey: {key} has no text in Text.reds")
    for error in errors:
        print(f"reasons:check: {error}")
    if errors:
        return 1
    print(f"reasons:check: ok, {len(reasons)} sentences, {len(starts)} starts")
    return 0


if __name__ == "__main__":
    sys.exit(main())
