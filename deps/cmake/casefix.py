#!/usr/bin/env python3
"""Make a Windows-written source tree's includes resolve on Linux.

    casefix.py OUT ROOT... [--sources DIR...]

The mods are written on Windows, where paths ignore case: an include may say
RED4ext/rtti/IType.hpp for RED4ext/RTTI/IType.hpp. For every #include in the
files under the --sources directories (default: the ROOTs) that names no file
under any ROOT (the include directories) nor next to the including file, but
does name one when case is ignored, this makes OUT/<path as written> a link to
the real file. OUT goes last on the include path: nothing that resolves today
changes. Prints the links it made; leaves OUT as it was when nothing changed.
"""

import os
import re
import sys

INCLUDE = re.compile(rb'^\s*#\s*include\s*[<"]([^>"]+)[>"]', re.M)
EXTENSIONS = (".h", ".hpp", ".hh", ".hxx", ".inl", ".ipp", ".c", ".cc", ".cpp", ".cxx", ".rc")


def resolve(base, rel):
    """rel under base, each component matched without case; None if absent."""
    path = base
    for part in rel.replace("\\", "/").split("/"):
        if part in ("", "."):
            continue
        if part == "..":
            path = os.path.dirname(path)
            continue
        try:
            names = os.listdir(path)
        except OSError:
            return None
        if part in names:
            path = os.path.join(path, part)
            continue
        folded = [n for n in names if n.lower() == part.lower()]
        if not folded:
            return None
        path = os.path.join(path, sorted(folded)[0])
    return path if os.path.isfile(path) else None


def main(argv):
    if "--sources" in argv:
        i = argv.index("--sources")
        argv, sources = argv[:i], argv[i + 1 :]
    else:
        sources = None
    out, roots = argv[0], argv[1:]
    sources = sources or roots
    wanted = {}
    for top in sources:
        for dirpath, _, files in os.walk(top, followlinks=True):
            for name in files:
                if not name.lower().endswith(EXTENSIONS):
                    continue
                file = os.path.join(dirpath, name)
                with open(file, "rb") as f:
                    text = f.read()
                for m in INCLUDE.finditer(text):
                    rel = m.group(1).decode("utf-8", "replace").replace("\\", "/")
                    if os.path.isabs(rel) or rel in wanted:
                        continue
                    here = [dirpath] + roots
                    if any(os.path.isfile(os.path.join(b, rel)) for b in here):
                        continue
                    for base in roots:
                        real = resolve(os.path.abspath(base), rel)
                        if real:
                            wanted[rel] = real
                            break
    made = []
    for rel, real in sorted(wanted.items()):
        link = os.path.join(out, rel)
        if os.path.islink(link) and os.readlink(link) == real:
            continue
        os.makedirs(os.path.dirname(link), exist_ok=True)
        if os.path.lexists(link):
            os.remove(link)
        os.symlink(real, link)
        made.append(rel)
    for rel in made:
        print(f"casefix: {rel} -> {os.path.relpath(wanted[rel], out)}")


if __name__ == "__main__":
    main(sys.argv[1:])
