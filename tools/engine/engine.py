"""The game's own program in a small Linux process (docs/architecture/testing.md,
"The engine outside the game"): its type system, its script loader and its script
VM, called as they are. Needs the local copy of the 2.51 exe (.cache/re/v2.51)."""

import ctypes as C
import os
import struct
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
CACHE = Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache")) / "tandem"

Back = C.CFUNCTYPE(C.c_uint64, C.POINTER(C.c_uint64))


class Fault(Exception):
    """The engine faulted: where, and who called."""


def fnv1a64(text: str) -> int:
    h = 0xCBF29CE484222325
    for b in text.encode():
        h = ((h ^ b) * 0x100000001B3) & 0xFFFFFFFFFFFFFFFF
    return h if text and text != "None" else 0


class Host:
    def __init__(self, library: str | Path):
        L = self.lib = C.CDLL(str(library))
        L.host_map.restype = L.host_export.restype = L.host_callback.restype = C.c_uint64
        L.host_map.argtypes = [C.c_char_p]
        L.host_export.argtypes = [C.c_uint64, C.c_char_p]
        L.host_call.argtypes = [C.c_uint64, C.POINTER(C.c_uint64), C.c_int, C.POINTER(C.c_uint64)]
        L.host_callback.argtypes = [C.c_uint64]
        L.host_import.argtypes = [C.c_char_p, C.c_uint64]
        L.host_option.argtypes = [C.c_char_p, C.c_int]
        L.host_fault.restype = C.c_char_p
        self.keep = []
        self.broken: list[str] = []  # callbacks of ours that raised: their answer was 0

    def map(self, path) -> int:
        base = self.lib.host_map(str(path).encode())
        if not base:
            raise OSError(f"cannot map {path}")
        return base

    def export(self, base: int, name: str) -> int:
        return self.lib.host_export(base, name.encode())

    def call(self, va: int, *args) -> int:
        """rax; a float argument goes in as a single (f32) or a double (C.c_double)."""
        raw = (C.c_uint64 * max(1, len(args)))()
        for i, a in enumerate(args):
            if isinstance(a, float):
                raw[i] = struct.unpack("<I", struct.pack("<f", a))[0]
            elif isinstance(a, C.c_double):
                raw[i] = struct.unpack("<Q", struct.pack("<d", a.value))[0]
            elif isinstance(a, (C.Array, C.Structure)):
                raw[i] = C.addressof(a)
            else:
                raw[i] = a & 0xFFFFFFFFFFFFFFFF
        out = (C.c_uint64 * 2)()
        if self.lib.host_call(va, raw, len(args), out):
            raise Fault(self.lib.host_fault().decode())
        self.xmm0 = struct.unpack("<f", struct.pack("<I", out[1] & 0xFFFFFFFF))[0]
        return out[0]

    def callback(self, fn) -> int:
        """fn(regs) -> int, regs: rcx rdx r8 r9 stack xmm0..3."""

        def guarded(regs):
            try:
                return (fn(regs) or 0) & 0xFFFFFFFFFFFFFFFF
            except Exception as e:  # never through the engine's frames
                self.broken.append(repr(e)[:400])
                print(f"engine: a callback failed: {e!r}", file=sys.stderr)
                return 0

        back = Back(guarded)
        self.keep.append(back)
        return self.lib.host_callback(C.cast(back, C.c_void_p).value)

    # memory
    def read(self, va: int, n: int) -> bytes:
        return C.string_at(va, n)

    def write(self, va: int, data: bytes):
        C.memmove(va, data, len(data))

    def u64(self, va: int) -> int:
        return C.c_uint64.from_address(va).value

    def u32(self, va: int) -> int:
        return C.c_uint32.from_address(va).value

    def u16(self, va: int) -> int:
        return C.c_uint16.from_address(va).value

    def u8(self, va: int) -> int:
        return C.c_uint8.from_address(va).value

    def buffer(self, n: int) -> int:
        """Zeroed, 16-aligned, kept for the process's life."""
        b = C.create_string_buffer(n + 16)
        self.keep.append(b)
        return (C.addressof(b) + 15) & ~15

    def cstr(self, va: int, n: int = 400) -> str:
        raw = b""
        while len(raw) < n and (c := self.read(va + len(raw), 1)) != b"\0":
            raw += c
        return raw.decode("utf-8", "replace")
