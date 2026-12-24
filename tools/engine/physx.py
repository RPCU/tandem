"""PhysX as the game ships it (its PhysX3*.dll and PxFoundation, 3.4), without
the game: static triangles that may arrive late, and a character's capsule moved
as an engine moves one. docs/architecture/testing.md, "The engine outside the
game"; layouts: PhysX 3.4's public headers."""

import ctypes as C
import math
import struct
from pathlib import Path

from engine import Host

LIBRARIES = ("PxFoundation_x64", "PhysX3Common_x64", "PhysX3_x64", "PhysX3Cooking_x64",
             "PhysX3CharacterKinematic_x64")
VERSION, FOUNDATION = 0x03040300, 0x01000000
GRAVITY, CONTACT = 9.81, 0.02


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

    # layouts: PhysX 3.4's public headers, defaults and all, as MSVC lays them out

    def layouts(self, scale: int):
        self.cook = self.bytes(
            bytes.fromhex(
                "00000000cdcccc3c8fc2753d3480373a01000000000000000000803f00007a4400002041"
                "0000000000000000cdcc0c3f0000000000000000000000000200000020000000"
            )
        )

        def run(regs):  # a task runs as it is given: no thread of PhysX's here
            self.method(regs[1], 1)
            self.method(regs[1], 6)
            return 0

        scene = bytearray.fromhex(SCENE_DEFAULTS)
        struct.pack_into("<3f", scene, 0, 0, 0, -GRAVITY)
        struct.pack_into("<Q", scene, 56, self.callback(lambda r: self.write(r[0], b"\0\0") or r[0]))  # pairs
        struct.pack_into("<Q", scene, 160, self.object(run, lambda r: 0, lambda r: 0))
        self.scene_desc = self.bytes(scene)

    def object(self, *methods) -> int:
        """An object of ours the library calls: its virtual methods in order."""
        table = self.buffer(8 * len(methods))
        for i, fn in enumerate(methods):
            self.write(table + 8 * i, struct.pack("<Q", self.callback(fn)))
        return self.bytes(struct.pack("<QQ", table, 0))

    def bytes(self, data) -> int:
        at = self.buffer(len(data))
        self.write(at, bytes(data))
        return at

    def method(self, obj: int, slot: int, *args) -> int:
        return self.call(self.u64(self.u64(obj) + 8 * slot), obj, *args)

    # a world

    def ground(self, vertices, triangles) -> int:
        """Static triangles, cooked as the game's libraries do; in the world at
        once (a sector that has just been streamed in). Its actor."""
        points = self.bytes(b"".join(f32(*v) for v in vertices))
        faces = self.bytes(b"".join(struct.pack("<3I", *t) for t in triangles))
        desc = self.bytes(struct.pack("<IIQIIIIQIIIIIIQ", 12, 0, points, len(vertices), 0, 12, 0, faces,
                                      len(triangles), 0, 0, 0, 0, 0, 0))  # fmt: skip
        mesh = self.method(self.cooking, 5, desc, self.method(self.physics, 39), 0)
        if not mesh:
            raise OSError("PhysX did not cook the ground")
        geometry = self.bytes(struct.pack("<I3f4fIIQ", 5, 1, 1, 1, 0, 0, 0, 1, 0, 0, mesh))
        actor = self.method(self.physics, 21, self.pose(0, 0, 0))
        materials = self.bytes(struct.pack("<Q", self.material))
        if not self.method(actor, 22, geometry, materials, 1, self.bytes(b"\x0b")):
            raise OSError("PhysX made no shape of the ground")
        self.method(self.scene, 10, actor)
        return actor

    def pose(self, x, y, z) -> int:
        return self.bytes(f32(0, 0, 0, 1, x, y, z))

    def walker(self, x, y, z, radius=0.35, height=1.80, step=0.35, slope=53.0) -> "Walker":
        return Walker(self, (x, y, z), radius, height, step, slope)


class Walker:
    """A V as PhysX moves one: a capsule, feet at a height, moved step by step."""

    def __init__(self, world: World, feet, radius, height, step, slope):
        self.world, self.speed = world, 0.0
        x, y, z = feet
        desc = bytearray(152)
        valid = lambda r: 1  # noqa: E731
        struct.pack_into("<Q", desc, 0, world.u64(world.object(valid, valid, valid)))
        struct.pack_into("<3d", desc, 8, x, y, z + height / 2 + CONTACT)
        struct.pack_into("<8f", desc, 32, 0, 0, 1, math.cos(math.radians(slope)), 0, 0, CONTACT, step)
        struct.pack_into("<3f", desc, 64, 10, 0.8, 1.5)
        struct.pack_into("<Q", desc, 104, world.material)
        struct.pack_into("<I", desc, 128, 1)
        struct.pack_into("<2fI", desc, 136, radius, height - 2 * radius, 0)
        self.at = world.method(world.controllers, 4, world.bytes(desc))
        if not self.at:
            raise OSError("PhysX made no controller")
        self.filters = world.bytes(struct.pack("<QQHxxxxxxQ", 0, 0, 7, 0))
        self.out = world.buffer(32)

    def feet(self) -> tuple[float, float, float]:
        self.world.method(self.at, 6, self.out)
        return struct.unpack("<3d", self.world.read(self.out, 24))

    def put(self, x, y, z):
        """A teleport: nothing is swept."""
        self.world.method(self.at, 5, self.world.bytes(struct.pack("<3d", x, y, z)))

    def move(self, x, y, z, seconds) -> int:
        """As far as the way is clear; what was hit: 1 a side, 2 above, 4 below."""
        self.world.method(self.at, 2, self.out, self.world.bytes(f32(x, y, z)), 0.0, seconds, self.filters, 0)
        return self.world.u8(self.out)

    def fall(self, seconds) -> bool:
        """A frame of falling; whether it stands at its end."""
        self.speed -= GRAVITY * seconds
        stands = bool(self.move(0, 0, self.speed * seconds, seconds) & 4)
        if stands:
            self.speed = 0.0
        return stands


# PxSceneDesc(PxTolerancesScale()), from the public headers.
SCENE_DEFAULTS = (
    "000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000"
    "000000000000000000000000000000000000000000000000030000000300000000000000000000000000000000000000"
    "00000000000000000000000000000000000000000000000000000000000000000000000000000000000000400ad7233d"
    "0ad7233d0000000000020000000000000000000000000000000000000000000001000000010000006400000000000000"
    "0000000000000000800000000000000000000100ffff7f7f0020000001000000cccccc3effff7ffeffff7ffeffff7ffe"
    "ffff7f7effff7f7effff7f7e000000020000800100000001000008000040010000001000000000040000040008000000"
    "000000000000803f00007a4400002041"
)
