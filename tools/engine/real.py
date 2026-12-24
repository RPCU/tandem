"""Our plugin's real natives beside the scripts in the game's VM: the bench
library (bench/, libtandem_bench.so: plugin/src on Linux) called with what a
script passed. tools/engine.sh scripts --real LIBRARY: each rule of ours a test
answers with a stub (VmStubs*) is asked of core too, with the same arguments;
where the two differ, the stub is wrong or core changed."""

from __future__ import annotations

import ctypes as C
import struct

from vm import NUMBERS


class Real:
    def __init__(self, game, library):
        self.game, self.path, self.lib = game, str(library), None

    def open(self):
        """In the test's own process: the library starts a thread."""
        if self.lib:
            return
        L = self.lib = C.CDLL(self.path)
        L.bench_name.restype = L.bench_signature.restype = C.c_char_p
        L.bench_call.argtypes = [C.c_int, C.c_char_p, C.c_size_t, C.POINTER(C.c_void_p), C.POINTER(C.c_size_t)]
        self.names = {L.bench_name(i).decode(): i for i in range(L.bench_open())}

    def ask(self, name: str, kinds: list[int], args: list[bytes]) -> bytes | None:
        """What the native answers, in the library's own bytes; None: it has none."""
        self.open()
        if name not in self.names:
            return None
        data = b"".join(self.encode(k, a) for k, a in zip(kinds, args))
        out, size = C.c_void_p(), C.c_size_t()
        if self.lib.bench_call(self.names[name], data, len(data), C.byref(out), C.byref(size)):
            return None
        return C.string_at(out, size.value) if size.value else b""

    def encode(self, kind: int, raw: bytes) -> bytes:
        game = self.game
        if game.virtual(kind, 0x20) & 0xFF == 15:  # a script_ref: what it points at was read
            kind = game.u64(kind + 0x10)
        name = game.name_of(kind)
        if name in NUMBERS:
            return raw[: struct.calcsize(NUMBERS[name])]
        text = lambda words: struct.pack("<I", len(words.encode())) + words.encode()  # noqa: E731
        if name == "String":
            return text(game.text(game.keep_raw(raw[:0x20])))
        if name == "CName":
            return text(game.words(struct.unpack_from("<Q", raw)[0]))
        if name == "TweakDBID":
            value = struct.unpack_from("<Q", raw)[0] & 0xFFFFFFFFFF
            return text(game.records.get(value, f"<TDBID:{value:x}>" if value else ""))
        if name in ("EntityID", "entEntityID", "NodeRef", "CRUID"):
            return raw[:8]
        if name in ("Vector4", "Quaternion"):
            return raw[:16]
        what = game.virtual(kind, 0x20) & 0xFF
        if what == 3:
            inner, data, count = game.u64(kind + 0x10), *struct.unpack_from("<QxxxxI", raw)
            step = game.virtual(inner, 0x10) & 0xFFFFFFFF
            return struct.pack("<I", count) + b"".join(
                self.encode(inner, game.read(data + step * i, step)) for i in range(count)
            )
        if what in (9, 10):
            at = struct.unpack_from("<Q", raw)[0]
            entity = game.things.get(at, {}).get("id", bytes(8))
            return struct.pack("<Q", at) + entity[:8] + text("")
        if what == 5:
            return raw[:4]
        fields = b""
        for p in game.entries(kind + 0x28):
            inner, offset = game.u64(p), game.u32(p + 0x20)
            fields += self.encode(inner, raw[offset : offset + (game.virtual(inner, 0x10) & 0xFFFFFFFF)])
        return fields

    def show(self, kind: int, raw: bytes) -> str:
        game = self.game
        at = game.buffer(max(len(raw), 64))
        game.write(at, raw)
        if game.virtual(kind, 0x20) & 0xFF == 15:
            kind = game.u64(kind + 0x10)
        return game.show(kind, at)
