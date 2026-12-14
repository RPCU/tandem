"""Every file of the game data archives by its root class, names or not:
the scenes, workspots and quest phases are found by what they are, not by a
path list.

    python3 -I tools/archive/scan.py [--host anya] [--classes A,B]

Writes ~/.cache/tandem/archive/classes.json: {class: [path hash, ...]}.
Files over --max-mb (compressed) are skipped (videos, baked data) and
counted.
"""

from __future__ import annotations

import argparse
import json
import struct
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import rdar  # noqa: E402

GAMEDATA = ("basegame_4_gamedata.archive", "ep1_2_gamedata.archive")
WANTED = (
    "scnSceneResource",
    "workWorkspotResource",
    "questQuestPhaseResource",
    "questQuestResource",
    "scnRidResource",
)


def root_class(data: bytes) -> str | None:
    if data[:4] != b"CR2W":
        return None
    strings_at, _size, _ = struct.unpack_from("<III", data, 40)
    names_at, _count, _ = struct.unpack_from("<III", data, 52)
    exports_at, count, _ = struct.unpack_from("<III", data, 88)
    if not count:
        return None
    (cls,) = struct.unpack_from("<H", data, exports_at)
    (off,) = struct.unpack_from("<I", data, names_at + 8 * cls)
    end = data.index(b"\0", strings_at + off)
    return data[strings_at + off : end].decode()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--host", default=rdar.HOST)
    parser.add_argument("--max-mb", type=float, default=8.0)
    parser.add_argument("--out", default=str(rdar.CACHE / "classes.json"))
    args = parser.parse_args()
    depot = rdar.Depot(args.host)
    out: dict[str, list[int]] = {c: [] for c in WANTED}
    skipped = 0
    for archive in depot.archives:
        if not archive.relative.endswith(GAMEDATA):
            continue
        entries = sorted(archive.entries.values(), key=lambda e: e.segments[0][0] if e.segments else 0)
        for i, entry in enumerate(entries):
            if not entry.segments:
                continue
            if depot.entries.get(entry.hash) is not entry:
                continue  # a later archive has its own
            if entry.segments[0][1] > args.max_mb * 2**20:
                skipped += 1
                continue
            try:
                cls = root_class(depot.segment(entry))
            except (IOError, ValueError, struct.error):
                cls = None
            if cls in out:
                out[cls].append(entry.hash)
            if i % 5000 == 0:
                counts = {k: len(v) for k, v in out.items()}
                print(f"scan: {archive.relative} {i}/{len(entries)} {counts}", flush=True)
    Path(args.out).write_text(json.dumps(out))
    print(f"scan: {({k: len(v) for k, v in out.items()})}, {skipped} skipped (over {args.max_mb} MB)")


if __name__ == "__main__":
    main()
