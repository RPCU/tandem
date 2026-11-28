"""Names for path hashes, from the files already read: every CR2W file in
~/.cache/tandem/archive/files names the paths it imports. Adds them to
~/.cache/tandem/archive/paths.txt (the crawl's), the audit's names.

    python3 -I tools/archive/names.py
"""

from __future__ import annotations

import struct
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import rdar  # noqa: E402


def imports(data: bytes) -> list[str]:
    if data[:4] != b"CR2W":
        return []
    strings_at, strings_size, _ = struct.unpack_from("<III", data, 40)
    imports_at, count, _ = struct.unpack_from("<III", data, 64)
    strings = data[strings_at : strings_at + strings_size]
    out = []
    for i in range(count):
        off, _cls, _flags = struct.unpack_from("<IHH", data, imports_at + 8 * i)
        end = strings.find(b"\0", off)
        if end > off:
            out.append(strings[off:end].decode("utf-8", "replace"))
    return out


def main():
    paths_file = rdar.CACHE / "paths.txt"
    names = set(paths_file.read_text().splitlines()) if paths_file.exists() else set()
    before = len(names)
    for file in (rdar.CACHE / "files").glob("*/*.0"):
        try:
            names.update(imports(file.read_bytes()))
        except (struct.error, OSError):
            continue
    paths_file.write_text("\n".join(sorted(n for n in names if n)) + "\n")
    print(f"names: {len(names)} paths ({len(names) - before} new) -> {paths_file}")


if __name__ == "__main__":
    main()
