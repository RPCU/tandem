"""The game's TweakDB (r6/cache/tweakdb_ep1.bin, cached as
~/.cache/tandem/tweakdb/tweakdb_ep1.bin): its records and the flats the
story audit reads (a record's gameplay tags, the records it names).

A flat's key is the TweakDBID of "Record.field" (CRC-32 of the text, its
length above it). Written from the file's own tables (tools/record-names.py
reads the same header): a group per value type, its values, then its keys.
"""

from __future__ import annotations

import os
import struct
import zlib
from pathlib import Path

PATH = Path(os.environ.get("TANDEM_TWEAKDB", Path.home() / ".cache/tandem/tweakdb/tweakdb_ep1.bin"))


def fnv64(text: str) -> int:
    h = 0xCBF29CE484222325
    for c in text.encode():
        h = ((h ^ c) * 0x100000001B3) & 0xFFFFFFFFFFFFFFFF
    return h


def tdbid(name: str) -> int:
    return zlib.crc32(name.encode()) | (len(name) << 32)


class TweakDB:
    def __init__(self, path: Path = PATH):
        self.data = data = path.read_bytes()
        _, _, _, _, flats, records = struct.unpack_from("<6I", data, 0)
        count = struct.unpack_from("<I", data, records)[0]
        at = records + 4
        self.records = {key & 0xFFFFFFFFFF for key, _ in struct.iter_unpack("<QI", data[at : at + 12 * count])}
        self.groups = {}
        for g in range(struct.unpack_from("<I", data, flats)[0]):
            kind, _, _, at = struct.unpack_from("<QIII", data, flats + 4 + 20 * g)
            self.groups[kind] = at
        self._cache: dict[str, dict[int, object]] = {}

    def _packed(self, at: int) -> tuple[int, int]:
        """A packed count: 6 bits, then 7 at a time while the byte says more
        (0x40 on the first, 0x80 after); the first byte's 0x80 marks a text
        of one byte a character."""
        (b,) = struct.unpack_from("<B", self.data, at)
        at += 1
        value, shift, more = b & 0x3F, 6, b & 0x40
        while more:
            (b,) = struct.unpack_from("<B", self.data, at)
            at += 1
            value |= (b & 0x7F) << shift
            shift += 7
            more = b & 0x80
        return value, at

    def _name(self, at: int) -> tuple[str, int]:
        length, at = self._packed(at)
        return self.data[at : at + length].decode("latin-1"), at + length

    def flats(self, kind: str) -> dict[int, object]:
        """{flat id: value} of one type: TweakDBID, array:TweakDBID, CName,
        array:CName, gamedataLocKeyWrapper."""
        if kind in self._cache:
            return self._cache[kind]
        at = self.groups[fnv64(kind)]
        d = self.data
        (n,) = struct.unpack_from("<I", d, at)
        at += 4
        values = []
        if kind == "TweakDBID":  # (hundreds of thousands: read at once)
            values = [value & 0xFFFFFFFFFF for value in struct.unpack_from(f"<{n}Q", d, at)]
            at += 8 * n
            n = 0
        for _ in range(n):
            if kind == "gamedataLocKeyWrapper":  # a text's key, 0: none
                values.append(struct.unpack_from("<Q", d, at)[0])
                at += 8
            elif kind == "CName":
                value, at = self._name(at)
                values.append(value)
            elif kind in ("array:TweakDBID", "array:CName"):
                m, at = self._packed(at)
                items = []
                for _ in range(m):
                    if kind == "array:TweakDBID":
                        items.append(struct.unpack_from("<Q", d, at)[0] & 0xFFFFFFFFFF)
                        at += 8
                    else:
                        value, at = self._name(at)
                        items.append(value)
                values.append(items)
            else:
                raise ValueError(kind)
        (keys,) = struct.unpack_from("<I", d, at)
        out = {}
        for key, index in struct.iter_unpack("<QI", d[at + 4 : at + 4 + 12 * keys]):
            out[key & 0xFFFFFFFFFF] = values[index]
        self._cache[kind] = out
        return out

    def field(self, record: int, name: str, kind: str):
        """A record's field by the record's id: the flat id is CRC-32 continued
        over ".name", its length added."""
        crc, length = record & 0xFFFFFFFF, record >> 32
        key = zlib.crc32(("." + name).encode(), crc) | ((length + 1 + len(name)) << 32)
        return self.flats(kind).get(key)
