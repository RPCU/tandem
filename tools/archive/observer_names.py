"""Names for the hashes of an observer trail (docs/architecture/observer.md),
from a dump of the game's data already read here.

    python3 -I tools/archive/observer_names.py [--out .cache/observer-names.tsv]

The trail names things by hash, as the protocol carries them: a scene by
its resource path's FNV-1a 64, a journal entry (journal rows, the tracked
quest, a pin) by the Murmur3 32 of its journal path (seed 0x5EEDBA5E, as
Codeware's `Red::Murmur3_32` of an entry's `realPath`), a reward or an
effect by its TweakDB id. This writes one `HASH<TAB>NAME` line per name it
can give, from:

- every depot path the archive crawl knows (~/.cache/tandem/archive/paths.txt):
  scenes, quest phases, every resource;
- every journal path (`realPath` of a gameJournalPath export) named in a
  quest phase, scene or quest file the crawl decompressed (~/.cache/tandem/archive/files): the entries
  quests change, which are what a trail's journal rows show;
- the TweakDB records tandem names (core/src/record_names.inc).

Nothing is fetched: a file the crawl never read is not named (run
tools/archive/crawl.py or owncontent.py with the game machine first).
tools/observer-report.py reads the file (`--names`) and writes each known
hash as `name (0x…)`.
"""

from __future__ import annotations

import argparse
import re
import struct
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import cr2w  # noqa: E402
import rdar  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
SEED = 0x5EEDBA5E


def murmur3_32(data: bytes, seed: int = SEED) -> int:
    """MurmurHash3 x86 32-bit (RED4ext.SDK's Murmur3_32, the journal's)."""
    c1, c2, h = 0xCC9E2D51, 0x1B873593, seed
    n = len(data) & ~3
    for i in range(0, n, 4):
        (k,) = struct.unpack_from("<I", data, i)
        k = (k * c1) & 0xFFFFFFFF
        k = ((k << 15) | (k >> 17)) & 0xFFFFFFFF
        k = (k * c2) & 0xFFFFFFFF
        h ^= k
        h = ((h << 13) | (h >> 19)) & 0xFFFFFFFF
        h = (h * 5 + 0xE6546B64) & 0xFFFFFFFF
    k = 0
    tail = data[n:]
    if len(tail) >= 3:
        k ^= tail[2] << 16
    if len(tail) >= 2:
        k ^= tail[1] << 8
    if tail:
        k ^= tail[0]
        k = (k * c1) & 0xFFFFFFFF
        k = ((k << 15) | (k >> 17)) & 0xFFFFFFFF
        k = (k * c2) & 0xFFFFFFFF
        h ^= k
    h ^= len(data)
    h ^= h >> 16
    h = (h * 0x85EBCA6B) & 0xFFFFFFFF
    h ^= h >> 13
    h = (h * 0xC2B2AE35) & 0xFFFFFFFF
    h ^= h >> 16
    return h


# The journal's top folders (gameJournalRootFolderEntry's children, base
# game and Phantom Liberty's): a path outside them is a node path or a
# prefab's, not a journal entry.
JOURNAL_ROOTS = ("quests/", "contacts/", "points_of_interest/", "codex/", "internet_sites/",
                 "onscreens/", "tarots/", "briefings/", "ep1/")


def journal_paths(data: bytes) -> set[str]:
    """Every journal path a CR2W file names: the `realPath` of each export
    (gameJournalPath and the like), as the CR2W parser reads it."""
    try:
        file = cr2w.Cr2w(data)
    except Exception:  # noqa: BLE001 - a file the parser cannot read names nothing
        return set()
    out = set()
    for export in file.exports:
        path = export.props.get("realPath") if isinstance(export.props, dict) else None
        if isinstance(path, str) and path.startswith(JOURNAL_ROOTS):
            out.add(path)
    return out


def records() -> dict[int, str]:
    out = {}
    path = ROOT / "core" / "src" / "record_names.inc"
    for m in re.finditer(r'\{0x([0-9a-f]+)ull, "([^"]+)"\}', path.read_text()):
        out[int(m.group(1), 16)] = m.group(2)
    return out


def build() -> tuple[dict[int, str], dict[str, int]]:
    names: dict[int, str] = {}
    counts = {"paths": 0, "journal": 0, "records": 0, "files read": 0}
    paths = (rdar.CACHE / "paths.txt").read_text(errors="replace").splitlines()
    for line in paths:
        names[rdar.fnv1a64(line)] = line
        counts["paths"] += 1
    journal: set[str] = set()
    for line in paths:
        if not line.endswith((".questphase", ".scene", ".journal", ".quest")):
            continue
        h = f"{rdar.fnv1a64(line):016x}"
        cached = rdar.CACHE / "files" / h[:2] / f"{h}.0"
        if not cached.exists():
            continue
        counts["files read"] += 1
        journal |= journal_paths(cached.read_bytes())
    for path in journal:
        names.setdefault(murmur3_32(path.encode()), path)
        counts["journal"] += 1
    for h, name in records().items():
        names.setdefault(h, name)
        counts["records"] += 1
    return names, counts


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--out", default=str(ROOT / ".cache" / "observer-names.tsv"))
    args = parser.parse_args()
    if not (rdar.CACHE / "paths.txt").exists():
        print(f"observer-names: no {rdar.CACHE / 'paths.txt'}: run the archive crawl first "
              "(tools/archive/crawl.py)")
        return 1
    names, counts = build()
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text("".join(f"{h:#x}\t{n}\n" for h, n in sorted(names.items())))
    print(f"observer-names: {len(names)} names in {out} ({', '.join(f'{v} {k}' for k, v in counts.items())})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
