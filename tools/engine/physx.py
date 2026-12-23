"""PhysX as the game ships it (its PhysX3*.dll and PxFoundation, 3.4), without
the game: static triangles that may arrive late, and a character's capsule moved
as an engine moves one. docs/architecture/testing.md, "The engine outside the
game"; layouts: PhysX 3.4's public headers."""

import ctypes as C
import struct
from pathlib import Path

from engine import Host

LIBRARIES = ("PxFoundation_x64", "PhysX3Common_x64", "PhysX3_x64", "PhysX3Cooking_x64",
             "PhysX3CharacterKinematic_x64")
VERSION, FOUNDATION = 0x03040300, 0x01000000


def f32(*values) -> bytes:
    return struct.pack(f"<{len(values)}f", *values)


class World(Host):
    def __init__(self, library, folder: Path, log=print):
        super().__init__(library)
        self.log = log
        libc = C.CDLL(None)
        libc.aligned_alloc.restype, libc.aligned_alloc.argtypes = C.c_void_p, [C.c_size_t, C.c_size_t]
        libc.free.argtypes = [C.c_void_p]
        base = {}
        for name in LIBRARIES:
            base[name] = self.map(folder / f"{name}.dll")
            entry = base[name] + self.u32(base[name] + self.u32(base[name] + 0x3C) + 24 + 16)
            if not self.call(entry, base[name], 1, 0) & 0xFF:
                raise OSError(f"{name} did not start")
        make = lambda lib, fn, *a: self.call(self.export(base[lib], fn), *a)  # noqa: E731
        allocator = self.object(
            lambda r: 0,
            lambda r: libc.aligned_alloc(16, ((r[1] or 1) + 15) & ~15),
            lambda r: libc.free(r[1]) or 0,
        )
        errors = self.object(lambda r: 0, lambda r: self.log(f"physx: {self.cstr(r[2])}"))
        self.foundation = make("PxFoundation_x64", "PxCreateFoundation", FOUNDATION, allocator, errors)
        scale = self.bytes(f32(1.0, 1000.0, 10.0))
        self.physics = make("PhysX3_x64", "PxCreateBasePhysics", VERSION, self.foundation, scale, 0, 0)
        self.layouts(scale)
        self.cooking = make("PhysX3Cooking_x64", "PxCreateCooking", VERSION, self.foundation, self.cook)
        self.scene = self.method(self.physics, 18, self.scene_desc)
        self.material = self.method(self.physics, 32, 0.6, 0.6, 0.0)
        self.controllers = make("PhysX3CharacterKinematic_x64", "PxCreateControllerManager", self.scene, 0)
        if not all((self.foundation, self.physics, self.cooking, self.scene, self.controllers)):
            raise OSError("PhysX did not start")

    def object(self, *methods) -> int:
        """An object of ours the library calls: its virtual methods in order."""
        table = self.buffer(8 * len(methods))
        for i, fn in enumerate(methods):
            self.write(table + 8 * i, struct.pack("<Q", self.callback(fn)))
        return self.bytes(struct.pack("<QQ", table, 0))

    def bytes(self, data: bytes) -> int:
        at = self.buffer(len(data))
        self.write(at, data)
        return at

    def method(self, obj: int, slot: int, *args) -> int:
        return self.call(self.u64(self.u64(obj) + 8 * slot), obj, *args)
