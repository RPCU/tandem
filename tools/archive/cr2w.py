"""CR2W resources (the game's serialized files, version 195 on 2.50), read
into plain Python values: names, imports (the depot paths a file names),
and each export's properties by the game's own RTTI names and types.

Written from the file's own tables; a type it does not know is kept as raw
bytes (every property says its size), so a field it misreads cannot shift
the rest.
"""

from __future__ import annotations

import json
import os
import struct
from dataclasses import dataclass, field
from pathlib import Path


def rtti_dump() -> str | None:
    """Where the live RTTI dump is (rtti_enums)."""
    candidates = [os.environ.get("TANDEM_RTTI", "")]
    here = Path(__file__).resolve()
    for parent in here.parents:
        candidates.append(str(parent / ".cache" / "re" / "rtti.json"))
    return next((path for path in candidates if path and os.path.exists(path)), None)


def rtti_enums() -> set[str]:
    """Enum and bitfield names from the live RTTI dump (tools/re/rtti_dump.py,
    .cache/re/rtti.json in this checkout or the main one; TANDEM_RTTI names
    another): an enum's value is a name index, a struct's a property list."""
    if path := rtti_dump():
        with open(path) as f:
            return set(json.load(f)["enums"])
    # Without it every enum reads as an empty struct: on the game machine's
    # copy of the tree (no .cache), owncontent.py found no content at all
    # and wrote an empty own_catalog.inc (2026-12-14).
    import sys  # noqa: PLC0415

    print("cr2w: no RTTI dump (.cache/re/rtti.json, TANDEM_RTTI): every enum reads as {}", file=sys.stderr)
    return set()


ENUMS = rtti_enums()


@dataclass
class Import:
    path: str
    cls: str
    flags: int  # bit 0: soft (an async reference)


@dataclass
class Export:
    cls: str
    parent: int
    offset: int
    size: int
    props: dict = field(default_factory=dict)


class Handle(int):
    """A handle: the export it points at (0-based), -1 for none."""


class Ref(str):
    """An rRef or raRef: the depot path it names ('' for none)."""


PRIMITIVES = {
    "Bool": "<?",
    "Int8": "<b",
    "Uint8": "<B",
    "Int16": "<h",
    "Uint16": "<H",
    "Int32": "<i",
    "Uint32": "<I",
    "Int64": "<q",
    "Uint64": "<Q",
    "Float": "<f",
    "Double": "<d",
    "TweakDBID": "<Q",
    "CRUID": "<Q",
    "gameEntityReference": None,
}


class Cr2w:
    def __init__(self, data: bytes, enums: set[str] | None = None):
        if data[:4] != b"CR2W":
            raise ValueError("not a CR2W file")
        self.data = data
        (self.version,) = struct.unpack_from("<I", data, 4)
        tables = [struct.unpack_from("<III", data, 40 + 12 * i) for i in range(10)]
        strings_at, strings_size, _ = tables[0]
        self.strings = data[strings_at : strings_at + strings_size]
        self.names = []
        at, count, _ = tables[1]
        for i in range(count):
            off, _h = struct.unpack_from("<II", data, at + 8 * i)
            self.names.append(self._string(off))
        self.imports = []
        at, count, _ = tables[2]
        for i in range(count):
            off, cls, flags = struct.unpack_from("<IHH", data, at + 8 * i)
            self.imports.append(Import(self._string(off), self.names[cls], flags))
        self.exports = []
        at, count, _ = tables[4]
        for i in range(count):
            cls, _flags, parent, size, offset, _t, _crc = struct.unpack_from("<HHIIIII", data, at + 24 * i)
            self.exports.append(Export(self.names[cls], parent, offset, size))
        self.enums = enums if enums is not None else ENUMS
        for export in self.exports:
            try:
                export.props = self._props(export.offset + 1, export.offset + export.size)[0]
            except (struct.error, IndexError, ValueError, UnicodeDecodeError):
                export.props = {"__error__": True}

    def _string(self, off: int) -> str:
        end = self.strings.index(b"\0", off)
        return self.strings[off:end].decode("utf-8", "replace")

    # A property list: (name u16, type u16, size u32 counting itself, value)
    # until a name of 0.
    def _props(self, at: int, end: int) -> tuple[dict, int]:
        props = {}
        while at + 2 <= end:
            (name,) = struct.unpack_from("<H", self.data, at)
            if name == 0:
                return props, at + 2
            ctype, size = struct.unpack_from("<HI", self.data, at + 2)
            value_at = at + 8
            value_end = at + 4 + size
            tname = self.names[ctype]
            try:
                value, _ = self._value(tname, value_at, value_end)
            except (struct.error, IndexError, ValueError, KeyError, UnicodeDecodeError):
                value = self.data[value_at:value_end]
            props[self.names[name]] = value
            at = value_end
        return props, at

    def _value(self, t: str, at: int, end: int):
        d = self.data
        if t in PRIMITIVES and PRIMITIVES[t]:
            fmt = PRIMITIVES[t]
            return struct.unpack_from(fmt, d, at)[0], at + struct.calcsize(fmt)
        if t == "CName":
            (i,) = struct.unpack_from("<H", d, at)
            return self.names[i], at + 2
        if t.startswith("handle:") or t.startswith("whandle:"):
            (i,) = struct.unpack_from("<i", d, at)
            return Handle(i - 1), at + 4
        if t.startswith("rRef:") or t.startswith("raRef:"):
            (i,) = struct.unpack_from("<H", d, at)
            return Ref(self.imports[i - 1].path if i else ""), at + 2
        if t.startswith("array:"):
            inner = t[6:]
            (count,) = struct.unpack_from("<I", d, at)
            at += 4
            items = []
            for _ in range(count):
                if inner in self.enums:  # one name each
                    (i,) = struct.unpack_from("<H", d, at)
                    item, at = self.names[i], at + 2
                else:
                    item, at = self._value(inner, at, end)
                items.append(item)
            return items, at
        if t.startswith("static:"):
            _n, inner = t[7:].split(",", 1)
            (count,) = struct.unpack_from("<I", d, at)
            at += 4
            items = []
            for _ in range(count):
                item, at = self._value(inner, at, end)
                items.append(item)
            return items, at
        if t in self.enums:
            # One name, or (a bitfield) names until a 0, within the value.
            names = []
            while at + 2 <= end:
                (i,) = struct.unpack_from("<H", d, at)
                at += 2
                if i == 0:
                    break
                names.append(self.names[i])
                if end - at < 2 or len(names) == 1 and end - (at - 2) == 2:
                    break
            return (names[0] if len(names) == 1 else names), at
        if t in ("String", "NodeRef"):
            # A packed length (low 6 bits, 0x40: more bytes follow; 0x80: one
            # byte a character), then the text.
            (b,) = struct.unpack_from("<B", d, at)
            at += 1
            length, shift = b & 0x3F, 6
            more = b & 0x40
            while more:
                (b,) = struct.unpack_from("<B", d, at)
                at += 1
                length |= (b & 0x7F) << shift
                shift += 7
                more = b & 0x80
            width = 1 if d[at - 1 if False else at - 1] is not None and (d[at - 1] & 0x80 or True) else 2
            text = d[at : at + length * width].decode("latin-1")
            return text, at + length * width
        if t in ("LocalizationString", "DataBuffer", "SharedDataBuffer"):
            raise ValueError(t)  # kept raw by the caller (sized)
        if t[:1].islower() or t[:1].isupper():
            # A struct: a 0 byte, then its own property list, ended by a 0 name.
            return self._props(at + 1, end)
        raise ValueError(t)

    def root(self) -> Export:
        return self.exports[0]

    def resolve(self, value):
        """A handle's export's properties (with its class), else the value."""
        if isinstance(value, Handle):
            if 0 <= value < len(self.exports):
                export = self.exports[value]
                return {"__class__": export.cls, **export.props}
            return None
        return value
