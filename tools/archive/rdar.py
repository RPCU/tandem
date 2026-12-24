"""The game's .archive files (RDAR v12), read without writing anything there.

An archive is a header, the files' data, and an index at the end: per file
the FNV-1a 64 hash of its depot path (lower case, backslashes), its
segments (offset, compressed and raw size: the first is the CR2W file, the
others its buffers) and the hashes of the paths it depends on.

Archives are read where they are: a local directory, or the game machine
over one ssh session (`--host`, default anya), by byte ranges, so nothing is
copied but what is read. Indexes and decompressed files are cached under
~/.cache/tandem/archive (a cache of the game's own data: never committed).

A compressed segment starts with "KARK" and its raw size; the rest is
Kraken, decompressed by the game's own Oodle library (oo2ext_7_win64.dll,
copied once from the game machine) through tools/archive/oodle.c under Wine
(both from nixpkgs: tools/archive/with-oodle.sh). Nothing of Oodle is in
this repository.
"""

from __future__ import annotations

import hashlib
import os
import shutil
import struct
import subprocess
import sys
import threading
from dataclasses import dataclass, field
from pathlib import Path

CACHE = Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache")) / "tandem" / "archive"
# The game's directory (TANDEM_ARCHIVE_ROOT), on --host (empty: this machine).
GAME = os.environ.get("TANDEM_ARCHIVE_ROOT", "/data/Steam/steamapps/common/Cyberpunk 2077")
# The game machine when a tool is given no --host (GAME_HOST, as the Taskfile's).
HOST = os.environ.get("GAME_HOST", "anya")
TOOLS = Path(__file__).resolve().parent

# The archives that hold resources a scene or a workspot can name, base game
# then Phantom Liberty (the later one wins, as in the game).
ARCHIVES = [
    "archive/pc/content/basegame_1_engine.archive",
    "archive/pc/content/basegame_3_nightcity.archive",
    "archive/pc/content/basegame_4_animation.archive",
    "archive/pc/content/basegame_4_appearance.archive",
    "archive/pc/content/basegame_4_gamedata.archive",
    "archive/pc/ep1/ep1_1_nightcity.archive",
    "archive/pc/ep1/ep1_2_gamedata.archive",
    # Lipsync sets are per language, beside the voices.
    "archive/pc/content/lang_en_voice.archive",
    "archive/pc/ep1/lang_en_voice.archive",
]


def stamp(path: Path) -> list[int] | None:
    """A file's size and time (None: not there)."""
    try:
        s = path.stat()
    except FileNotFoundError:
        return None
    return [s.st_size, s.st_mtime_ns]


def fnv1a64(text: str) -> int:
    h = 0xCBF29CE484222325
    for byte in text.lower().replace("/", "\\").encode():
        h = ((h ^ byte) * 0x100000001B3) & 0xFFFFFFFFFFFFFFFF
    return h


class Source:
    """Byte ranges of the game's files: local, or one ssh session."""

    def __init__(self, host: str | None, root: str):
        self.host = host
        self.root = root
        self.lock = threading.Lock()
        self.proc = None

    def _start(self):
        # One remote shell reads "PATH\tOFFSET\tLENGTH" lines and answers each
        # with exactly LENGTH bytes (dd, read only).
        loop = (
            'while IFS="\t" read -r p o n; do '
            'dd if="$p" bs=1M iflag=skip_bytes,count_bytes skip="$o" count="$n" status=none; '
            "done"
        )
        self.proc = subprocess.Popen(
            ["ssh", "-o", "BatchMode=yes", self.host, loop],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
        )

    def copy(self, relative: str, to: Path):
        """A whole file of the game's, copied (read only there)."""
        if self.host is None:
            shutil.copyfile(os.path.join(self.root, relative), to)
            return
        with open(to, "wb") as out:
            subprocess.run(
                ["ssh", "-o", "BatchMode=yes", self.host, f'cat "{self.root}/{relative}"'],
                stdout=out,
                check=True,
            )

    def read(self, relative: str, offset: int, length: int) -> bytes:
        if self.host is None:
            with open(os.path.join(self.root, relative), "rb") as f:
                f.seek(offset)
                return f.read(length)
        with self.lock:
            if self.proc is None:
                self._start()
            path = f"{self.root}/{relative}"
            self.proc.stdin.write(f"{path}\t{offset}\t{length}\n".encode())
            self.proc.stdin.flush()
            data = bytearray()
            while len(data) < length:
                chunk = self.proc.stdout.read(length - len(data))
                if not chunk:
                    raise IOError(f"{relative}: short read at {offset}")
                data += chunk
            return bytes(data)


class Oodle:
    """The game's Kraken decompressor, one Wine process for the session."""

    def __init__(self, source: Source):
        self.source = source
        self.proc = None
        self.lock = threading.Lock()

    def _start(self):
        # The game's library: TANDEM_OODLE_DLL (a local copy of an installed
        # game's bin/x64/oo2ext_7_win64.dll), else copied once from the game.
        dll = CACHE / "oo2ext_7_win64.dll"
        if os.environ.get("TANDEM_OODLE_DLL"):
            CACHE.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(os.environ["TANDEM_OODLE_DLL"], dll)
        elif not dll.exists():
            CACHE.mkdir(parents=True, exist_ok=True)
            self.source.copy("bin/x64/oo2ext_7_win64.dll", dll)
        exe = os.environ.get("TANDEM_OODLE_EXE", "")
        wine = os.environ.get("TANDEM_WINE", "")
        if not exe or not wine:
            sys.exit("tools/archive: Kraken needs Wine: run through tools/archive/with-oodle.sh (task re:archive)")
        env = dict(os.environ)
        env.setdefault("WINEPREFIX", str(CACHE / "wine64"))
        env["WINEDEBUG"] = "-all"
        env["WINEDLLOVERRIDES"] = "mscoree=;mshtml="  # no Mono or Gecko install prompt
        self.proc = subprocess.Popen(
            [wine, exe, str(dll)],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            env=env,
        )

    def decompress(self, data: bytes, size: int) -> bytes:
        with self.lock:
            if self.proc is None:
                self._start()
            self.proc.stdin.write(struct.pack("<II", len(data), size) + data)
            self.proc.stdin.flush()
            (written,) = struct.unpack("<i", self.proc.stdout.read(4))
            if written != size:
                raise IOError(f"oodle: {written} bytes of {size}")
            out = bytearray()
            while len(out) < written:
                out += self.proc.stdout.read(written - len(out))
            return bytes(out)


@dataclass
class Entry:
    archive: "Archive"
    hash: int
    segments: list[tuple[int, int, int]]  # offset, compressed size, raw size
    dependencies: list[int] = field(default_factory=list)

    @property
    def size(self) -> int:
        return self.segments[0][2] if self.segments else 0


class Archive:
    def __init__(self, source: Source, relative: str):
        self.source = source
        self.relative = relative
        self.entries: dict[int, Entry] = {}
        self._load()

    def _index_bytes(self) -> bytes:
        cached = CACHE / "index" / (Path(self.relative).name + ".idx")
        header = self.source.read(self.relative, 0, 40)
        magic, version, position, size = struct.unpack_from("<IIQI", header)
        if magic != 0x52414452 or version != 12:
            raise IOError(f"{self.relative}: not an RDAR v12 archive")
        stamp = hashlib.sha1(header).hexdigest()[:12]
        if cached.exists() and cached.read_bytes()[:12] == stamp.encode():
            return cached.read_bytes()[12:]
        data = self.source.read(self.relative, position, size)
        cached.parent.mkdir(parents=True, exist_ok=True)
        cached.write_bytes(stamp.encode() + data)
        return data

    def _load(self):
        data = self._index_bytes()
        _table, _size, _crc, files, segments, dependencies = struct.unpack_from("<IIQIII", data)
        at = 28
        records = []
        for _ in range(files):
            h, _stamp, _inline, s0, s1, d0, d1 = struct.unpack_from("<QqIIIII", data, at)
            records.append((h, s0, s1, d0, d1))
            at += 56
        segs = [struct.unpack_from("<QII", data, at + 16 * i) for i in range(segments)]
        at += 16 * segments
        deps = struct.unpack_from(f"<{dependencies}Q", data, at)
        for h, s0, s1, d0, d1 in records:
            self.entries[h] = Entry(self, h, segs[s0:s1], list(deps[d0:d1]))


class Depot:
    """Every archive in ARCHIVES, by path hash; the later archive wins."""

    def __init__(self, host: str | None = HOST, root: str = GAME):
        self.source = Source(host or None, root)
        self.oodle = Oodle(self.source)
        self.archives = [Archive(self.source, a) for a in ARCHIVES]
        self.entries: dict[int, Entry] = {}
        for archive in self.archives:
            self.entries.update(archive.entries)

    def find(self, path_or_hash) -> Entry | None:
        h = path_or_hash if isinstance(path_or_hash, int) else fnv1a64(path_or_hash)
        return self.entries.get(h)

    def segment(self, entry: Entry, index: int = 0) -> bytes:
        offset, zsize, size = entry.segments[index]
        name = f"{entry.hash:016x}.{index}"
        cached = CACHE / "files" / name[:2] / name
        if cached.exists():
            return cached.read_bytes()
        raw = entry.archive.source.read(entry.archive.relative, offset, zsize)
        if zsize != size and raw[:4] == b"KARK":
            (want,) = struct.unpack_from("<I", raw, 4)
            raw = self.oodle.decompress(raw[8:], want)
        cached.parent.mkdir(parents=True, exist_ok=True)
        cached.write_bytes(raw)
        return raw

    def read(self, path_or_hash) -> bytes | None:
        entry = self.find(path_or_hash)
        return self.segment(entry) if entry else None


class CachedDepot(Depot):
    """The same, from the cache alone (no game machine): the indexes and the
    files an earlier run read. A file not in the cache raises
    FileNotFoundError. `asked` says what was read: {name: [size, time]}, None
    for a file that is not there (tools/exceptions.py keeps a result with it)."""

    def __init__(self):
        self.asked = {}
        self.source = None
        self.oodle = None
        self.archives = []
        self.entries = {}
        for relative in ARCHIVES:
            archive = Archive.__new__(Archive)
            archive.source, archive.relative, archive.entries = None, relative, {}
            cached = CACHE / "index" / (Path(relative).name + ".idx")
            if not cached.exists():
                continue
            archive._index_bytes = lambda cached=cached: cached.read_bytes()[12:]
            archive._load()
            self.archives.append(archive)
            self.entries.update(archive.entries)

    def segment(self, entry: Entry, index: int = 0) -> bytes:
        name = f"{entry.hash:016x}.{index}"
        cached = CACHE / "files" / name[:2] / name
        self.asked[name] = stamp(cached)
        if self.asked[name] is None:
            raise FileNotFoundError(f"{name}: not in the cache (run once with --host)")
        return cached.read_bytes()


if __name__ == "__main__":
    depot = Depot()
    for archive in depot.archives:
        n = len(archive.entries)
        deps = sum(len(e.dependencies) for e in archive.entries.values())
        print(f"{archive.relative}: {n} files, {deps} dependencies")
    for path in sys.argv[1:]:
        entry = depot.find(path)
        print(path, entry and (entry.archive.relative, entry.segments, len(entry.dependencies)))
