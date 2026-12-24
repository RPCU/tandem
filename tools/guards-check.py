#!/usr/bin/env python3
"""The plugin's guards against a fault really guard (task guards:check).

  tools/guards-check.py                 the sources: no __try in plugin/ outside
                                        engine/guarded.hpp
  tools/guards-check.py DLL PDB         that, and the built DLL: every function
                                        that holds a __try has its handler
                                        ($TANDEM_LLVM_BIN: llvm-readobj,
                                        llvm-pdbutil)
  ... --sources DIR                     another tree's plugin/

Built without /EHa, clang guards only the calls inside a __try and drops the
handler of one that holds none (a plain read, a memcpy): 13 of 51 were so in
the DLL of 189e31ac1 (2026-12-24). engine/guarded.hpp has the shape it keeps.
"""

import argparse
import os
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
HOME = "src/engine/guarded.hpp"
HEAD = re.compile(r"(?!namespace|using|struct|class|static_assert)[A-Za-z_].*?(\w+)\(")


def holders(plugin):
    """(file, function, line) of every __try block."""
    found = []
    for path in sorted([*plugin.rglob("*.cpp"), *plugin.rglob("*.hpp")]):
        lines = path.read_text().split("\n")
        for n, line in enumerate(lines):
            if not re.search(r"\b__try\b", line.split("//")[0]):
                continue
            heads = (HEAD.match(lines[at].replace("__declspec(noinline) ", "")) for at in range(n, -1, -1))
            name = next((head.group(1) for head in heads if head), "?")
            found.append((path.relative_to(plugin).as_posix(), name, n + 1))
    return found


def run(tool, *args):
    path = Path(os.environ.get("TANDEM_LLVM_BIN", "")) / tool
    with subprocess.Popen([str(path), *args], stdout=subprocess.PIPE, text=True, errors="replace") as process:
        yield from process.stdout
    if process.returncode:
        sys.exit(f"{tool} {' '.join(args)}: exit {process.returncode}")


def handlers(dll):
    """The functions' addresses in the image, and whether each has a handler
    for a fault (a function without unwind data is not there: it has none)."""
    has, base, at = {}, 0, None
    for line in run("llvm-readobj", "--file-headers", "--unwind", dll):
        if match := re.search(r"ImageBase: 0x([0-9A-Fa-f]+)", line):
            base = int(match.group(1), 16)
        elif match := re.search(r"StartAddress: .*\(0x([0-9A-Fa-f]+)\)", line):
            at = int(match.group(1), 16) - base
            has.setdefault(at, False)
        elif "ExceptionHandler (0x1)" in line:
            has[at] = True
    return has


def sections(dll):
    return [
        int(match.group(1), 16)
        for line in run("llvm-readobj", "--sections", dll)
        if (match := re.search(r"VirtualAddress: 0x([0-9A-Fa-f]+)", line))
    ]


def functions(pdb, starts):
    """(source's stem, full name, address) of the plugin's own functions."""
    module, name = "", None
    for line in run("llvm-pdbutil", "dump", "-symbols", pdb):
        if match := re.match(r"\s*Mod \d+ \| `(.*?)`", line):
            module = re.split(r"[\\/]", match.group(1))[-1].split(".")[0]
        elif match := re.search(r"S_[GL]PROC32 \[size = \d+\] `(.*)`", line):
            name = match.group(1)
        elif name and (match := re.search(r"addr = (\d+):(\d+)", line)):
            yield module, name, starts[int(match.group(1)) - 1] + int(match.group(2))
            name = None


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("dll", nargs="?")
    parser.add_argument("pdb", nargs="?")
    parser.add_argument("--sources", type=Path, default=ROOT)
    options = parser.parse_args()
    held = holders(options.sources / "plugin")
    faults = [
        f"plugin/{file}:{line}: {name}: a __try of its own: use Guarded, CopyOut or ReadAt ({HOME})"
        for file, name, line in held
        if file != HOME
    ]
    if not any(file == HOME for file, _, _ in held):
        faults.append(f"plugin/{HOME}: no __try found there: this check reads nothing")
    if options.dll:
        if not options.pdb:
            parser.error("the DLL's .pdb too")
        has = handlers(options.dll)
        # (a header's function is in any object that uses it, a template's
        # name with its arguments)
        wanted = {(Path(file).stem if file.endswith(".cpp") else None, name): f"{file}:{line}" for file, name, line in held}
        seen = {key: [] for key in wanted}
        for module, full, at in functions(options.pdb, sections(options.dll)):
            for stem, name in wanted:
                if (stem is None or stem == module) and re.search(rf"(^|::){name}(<|$)", full):
                    seen[stem, name].append((full, at))
        guarded = 0
        for key, where in wanted.items():
            bare = sorted({full for full, at in seen[key] if not has.get(at)})
            guarded += len({at for _, at in seen[key] if has.get(at)})
            if not seen[key]:
                faults.append(f"plugin/{where}: {key[1]}: not in the DLL under that name")
            elif bare:
                faults.append(f"plugin/{where}: {key[1]}: no handler in the DLL, a fault in it kills the game ({len(bare)}: {bare[0][:120]})")
        print(f"guards: {guarded} guarded functions in the DLL")
    for fault in faults:
        print(fault)
    print(f"guards: {len(faults)} fault(s)" if faults else "guards: ok")
    return 1 if faults else 0


if __name__ == "__main__":
    sys.exit(main())
