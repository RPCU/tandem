#!/usr/bin/env python3
"""A psiberx mod's redscript bundles, as its tools/dist/steps/compose-redscripts.ps1
makes them for a release.

    bundle_reds.py SCRIPTS NAME VERSION OUT

Every *.reds under SCRIPTS goes into the bundle of its module (its first
`module` line), or NAME.Global without one: OUT/<module>.reds holds a header
`// NAME VERSION`, the module line, each file's first `import` line, then each
file's lines that are neither blank nor a `//` comment, a `module` nor an
`import` line, every file after an empty line. As the PowerShell does:
patterns match without case, every line ends in CRLF but the empty line
before each file (LF), and each character outside ASCII becomes '?' (Out-File
-Encoding ascii). Files in the order Get-ChildItem -Recurse lists them: a
directory's files, then each subdirectory, by name without case and '_'
before any other character (the order of the official Codeware 1.21.6
bundle). The script's imports come from hash tables, in no fixed order;
here, first seen first.
"""

import os
import re
import sys

MODULE = re.compile(r"^module\s+(.+)", re.I)
IMPORT = re.compile(r"^import\s+(.+)", re.I)
DROPPED = re.compile(r"^\s*(//|module\s|import\s)", re.I)
BLANK = re.compile(r"^\s*$")


def listing(top):
    """Get-ChildItem -Recurse -Filter *.reds: files first, then directories."""
    entries = sorted(os.listdir(top), key=lambda n: n.lower().replace("_", "\x01"))
    for name in entries:
        path = os.path.join(top, name)
        if os.path.isfile(path) and name.lower().endswith(".reds"):
            yield path
    for name in entries:
        path = os.path.join(top, name)
        if os.path.isdir(path):
            yield from listing(path)


def ascii_only(text):
    """Out-File -Encoding ascii: each UTF-16 unit outside ASCII becomes '?'."""
    return "".join(c if ord(c) < 128 else "?" * (2 if ord(c) > 0xFFFF else 1) for c in text)


def main(scripts, name, version, out):
    bundles = {}
    for file in listing(scripts):
        with open(file, encoding="utf-8-sig", errors="replace") as f:
            lines = re.split(r"\r\n|\r|\n", f.read())
        if lines and lines[-1] == "":
            lines.pop()
        module = next((m.group(1) for line in lines if (m := MODULE.match(line))), None)
        first_import = next((m.group(1) for line in lines if (m := IMPORT.match(line))), None)
        body = [l for l in lines if not DROPPED.match(l) and not BLANK.match(l)]
        source = "\r\n".join(body).strip()
        bundle = bundles.setdefault(
            module or f"{name}.Global", {"module": module, "imports": [], "sources": []}
        )
        bundle["sources"].append(source)
        if first_import is not None and first_import not in bundle["imports"]:
            bundle["imports"].append(first_import)

    os.makedirs(out, exist_ok=True)
    for old in os.listdir(out):
        os.remove(os.path.join(out, old))
    for scope, bundle in bundles.items():
        text = f"// {name} {version}\r\n"
        if bundle["module"]:
            text += f"module {bundle['module']}\r\n"
        for imp in bundle["imports"]:
            text += f"import {imp}\r\n"
        for source in bundle["sources"]:
            if source:
                text += f"\n{source}\r\n"
        with open(os.path.join(out, f"{scope}.reds"), "w", encoding="ascii", newline="") as f:
            f.write(ascii_only(text))


if __name__ == "__main__":
    main(*sys.argv[1:])
