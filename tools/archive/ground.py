"""Where a body can stand, read from the game's own collision: the ground
under a spot, what is over it, what is in its way. Run through
tools/archive/with-oodle.sh (task re:ground): opt-in, like task re:sectors.

    task re:ground -- at X Y Z [X Y Z…]      each spot's verdict
    task re:ground -- column X Y             every surface over X Y
    task re:ground -- sight X Y Z X Y Z      do two bodies standing there see each other

What it reads (research docs/research/engine/re.md §13.470): each
streaming sector's collision nodes, their shapes in the world's geometry
cache (PhysX triangle meshes and hulls), the terrain's height fields. What
it cannot see: collision that belongs to an entity (a door, a lift's floor,
a parked car, a market stall that can break), and whether the ground is
streamed in when V arrives.
"""

from __future__ import annotations

import argparse
import math
import pickle
import struct
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import cr2w  # noqa: E402
import rdar  # noqa: E402
import sectors  # noqa: E402

GEOMETRY = r"base\worlds\03_night_city\sectors\_generated\collisions\03_night_city.geometry_cache"
INDEX = rdar.CACHE / "collision-index-2.pickle"  # (2: its layout, _groups)

# A standing V: its capsule's radius, its height, the step it takes up.
RADIUS, HEIGHT, STEP = 0.35, 1.80, 0.35
WALKABLE = 0.60  # an up-facing surface's least normal z (53 degrees: V stood on 0.63)
BOX, SPHERE, CAPSULE, CONVEX, MESH = range(5)
TERRAIN = 1  # the preset a height field is given here
# The collision presets that hold a standing V (a node names its own by the
# name's FNV-1a 64). The others do not: "Complex Environment Collision" is
# for shots, "Vehicle Blocker", "NPC Collision", "Sight Blocker", "Shooting",
# "Foliage Crown", "Debris", "No Collision" say so themselves.
HOLDING = {
    sectors.fnv1a64_exact(name): name
    for name in (
        "World Static",
        "World Dynamic",
        "Simple Environment Collision",
        "Player Blocker",
        "Player Collision",
        "Block Player and Vehicles",
        "Destructible",
        "Foliage Trunk",
        "Foliage Low Trunk",
        "Road Barrier Simple Collision",
        "Vehicle Part",
        "Device solid visible",
        "Device transparent",
        "Environment transparent",
    )
} | {TERRAIN: "Terrain"}


def turn(q, v):
    i, j, k, r = q
    x, y, z = v
    tx, ty, tz = 2 * (j * z - k * y), 2 * (k * x - i * z), 2 * (i * y - j * x)
    return (x + r * tx + j * tz - k * ty, y + r * ty + k * tx - i * tz, z + r * tz + i * ty - j * tx)


class File(cr2w.Cr2w):
    """A CR2W whose data buffers' references are read: the buffer's number,
    from 1 (the entry's segment of that number)."""

    def _value(self, t: str, at: int, end: int):
        if t == "serializationDeferredDataBuffer":
            return struct.unpack_from("<H", self.data, at)[0], at + 2
        if t in ("DataBuffer", "SharedDataBuffer"):
            return struct.unpack_from("<I", self.data, at)[0] & 0x7FFFFFFF, at + 4
        return super()._value(t, at, end)


class Sector(File):
    """A sector of which only the collision nodes' properties are read: a
    spot has thousands of sectors around it, most with no collision."""

    _others: set | None = None

    def _props(self, at: int, end: int):
        if self._others is None:
            self._others = {e.offset + 1 for e in self.exports if "CollisionNode" not in e.cls}
        return ({}, end) if at in self._others else super()._props(at, end)


def read_mesh(b: bytes):
    """A cooked PhysX triangle mesh (NXS MESH): its corners, its triangles."""
    if b[:8] != b"NXS\x01MESH":
        raise ValueError("not a cooked mesh")
    _version, _midphase, flags, nv, nt = struct.unpack_from("<5I", b, 8)
    points = [struct.unpack_from("<3f", b, 28 + 12 * i) for i in range(nv)]
    at = 28 + 12 * nv
    code = "B" if flags & 4 else "H" if flags & 8 else "I"
    flat = struct.unpack_from(f"<{3 * nt}{code}", b, at)
    return points, [flat[i : i + 3] for i in range(0, 3 * nt, 3)]


def read_hull(b: bytes):
    """A cooked PhysX convex hull (NXS CVXM), as triangles."""
    at = b.find(b"CVHL")
    if b[:8] != b"NXS\x01CVXM" or at < 0:
        raise ValueError("not a cooked hull")
    nv, _edges, np, nd = struct.unpack_from("<4I", b, at + 8)
    at += 24
    points = [struct.unpack_from("<3f", b, at + 12 * i) for i in range(nv)]
    at += 12 * nv
    faces = [struct.unpack_from("<4fHBB", b, at + 20 * i) for i in range(np)]
    corners = b[at + 20 * np : at + 20 * np + nd]
    triangles = []
    for face in faces:
        loop = corners[face[4] : face[4] + face[5]]
        triangles += [(loop[0], loop[i], loop[i + 1]) for i in range(1, len(loop) - 1)]
    return points, triangles


BOX_FACES = [(0, 1, 3), (0, 3, 2), (4, 6, 7), (4, 7, 5), (0, 4, 5), (0, 5, 1), (2, 3, 7), (2, 7, 6), (0, 2, 6), (0, 6, 4), (1, 5, 7), (1, 7, 3)]


def box(x: float, y: float, z: float):
    return [(i * x, j * y, k * z) for i in (-1, 1) for j in (-1, 1) for k in (-1, 1)], BOX_FACES


class Geometry:
    """The world's geometry cache: a shape by its sector and key."""

    def __init__(self, depot):
        self.depot = depot
        self.entry = depot.find(GEOMETRY)
        root = File(depot.segment(self.entry)).root().props
        self.sectors = {s["sectorHash"]: (i, s) for i, s in enumerate(root["sectorEntries"])}
        self.always = root["alwaysLoadedSector"]
        self.always_buffer = root["alwaysLoadedSectorDDB"]
        self.buffers = root["bufferTableSectors"]
        self.keys = [k["ta"][4:16] for k in root["sectorGeometries"]]
        self.entries = root["sectorCacheEntries"]
        self.tables: dict[int, dict] = {}
        self.shapes: dict[bytes, tuple] = {}

    def table(self, sector: int) -> dict:
        if sector not in self.tables:
            if sector in self.sectors:
                i, s = self.sectors[sector]
                buffer = self.buffers[i]
            else:
                s, buffer = self.always, self.always_buffer
            first = s.get("entryOffset", 0)
            self.tables[sector] = {
                self.keys[n]: (buffer, self.entries[n].get("entryOffset", 0), self.entries[n]["entrySize"])
                for n in range(first, first + s.get("entrySize", 0))
            }
        return self.tables[sector]

    def shape(self, sector: int, key: bytes):
        """(corners, triangles), or None when the cache has no such shape."""
        if key not in self.shapes:
            found = self.table(sector).get(key) or self.table(0).get(key)
            if not found:
                return None
            buffer, at, size = found
            data = self.depot.segment(self.entry, buffer)[at : at + size]
            self.shapes[key] = read_mesh(data) if data[4:8] == b"MESH" else read_hull(data)
        return self.shapes[key]


class Solid:
    """A shape in the world: its triangles, its box, its preset and material."""

    __slots__ = ("points", "triangles", "lo", "hi", "preset", "material", "sector")

    def __init__(self, points, triangles, preset, material, sector):
        self.points, self.triangles = points, triangles
        self.lo = tuple(min(p[i] for p in points) for i in range(3))
        self.hi = tuple(max(p[i] for p in points) for i in range(3))
        self.preset, self.material, self.sector = preset, material, sector


class Collision:
    def __init__(self, host: str | None, block: str = "all"):
        self.world = sectors.World(host)
        self.depot = self.world.depot
        self.geometry = Geometry(self.depot)
        self.block = block
        self.missing = 0
        self.fresh = 0  # sectors read since the start
        self.index = pickle.loads(INDEX.read_bytes()) if INDEX.exists() else {}
        self.loaded: dict[tuple, list] = {}

    # ---- a sector's collision, before its shapes ----

    def pieces(self, path: str) -> list:
        """A sector's groups of actors (at most 128 each) with the box of
        their places, and its height fields: kept in INDEX by the sector's
        own entry. Shapes are read only of the groups near a spot."""
        entry = self.depot.find(path)
        if not entry:
            return []
        stamp = (entry.archive.relative, entry.segments[0])
        kept = self.index.get(path)
        if kept and kept[0] == stamp:
            return kept[1]
        data = self.depot.segment(entry)
        out = []
        if b"worldCookedCollisionNode\0" in data or b"worldTerrainCollisionNode\0" in data:
            file = Sector(data)
            for export in file.exports:
                if export.cls == "worldCookedCollisionNode":
                    out += self._groups(file, entry, export)
                elif export.cls == "worldTerrainCollisionNode":
                    out.append(self._terrain(export))
        self.index[path] = (stamp, out)
        self.fresh += 1
        if self.fresh % 1000 == 0:
            self.save()  # a long first read, cut short, is not lost
        return out

    def _groups(self, file, entry, export) -> list:
        _, at = File._props(file, export.offset + 1, export.offset + export.size)
        size, at = sectors.packed(file.data, at)
        buffer = export.props.get("compiledData")
        if not isinstance(buffer, int) or size % 48:
            raise ValueError(f"a cooked collision node of {size} bytes")
        data = self.depot.segment(entry, buffer)
        out = []
        for n in range(size // 48):
            fields = struct.unpack_from("<4fQI9HBB", file.data, at + 48 * n)
            start, actors = fields[5], fields[6]
            places = [p[:2] for p in struct.iter_unpack("<2i40x", data[start : start + 48 * actors])]
            if not places:
                continue
            # The group's half size, twice over: a shape reaches past its actor.
            reach = 2 * max(fields[0], fields[1]) + 1
            xs, ys = [p[0] / 131072 for p in places], [p[1] / 131072 for p in places]
            box = (min(xs) - reach, min(ys) - reach, max(xs) + reach, max(ys) + reach)
            out.append(("group", box, buffer, fields[4:15]))
        return out

    def _shapes(self, path: str, buffer: int, fields: tuple) -> list:
        """A group's shapes: place, turn, scale, offset, spin, kind, key,
        geometry sector, preset, material."""
        key = (path, buffer, fields[1])
        if key in self.loaded:
            return self.loaded[key]
        data = self.depot.segment(self.depot.find(path), buffer)
        sector, start = fields[0], fields[1]
        actors, shapes, positions, rotations, scales, materials, presets, shape_ix, material_ix = fields[2:11]
        p = start
        actor_at, p = p, p + 48 * actors
        shape_at, p = p, p + 32 * shapes
        position_at, p = p, p + 12 * positions
        rotation_at, p = p, p + 16 * rotations
        scale_at, p = p, p + 12 * scales
        material_at, p = p, p + 8 * materials
        preset_at, p = p, p + 8 * presets
        shape_ix_at, p = p, p + 4 * shape_ix
        material_ix_at = p
        out = []
        for a in range(actors):
            x, y, z, _, *q = struct.unpack_from("<4i4f", data, actor_at + 48 * a)
            first, count, scale = struct.unpack_from("<3H", data, actor_at + 48 * a + 32)
            place = (x / 131072, y / 131072, z / 131072)
            size = struct.unpack_from("<3f", data, scale_at + 12 * scale) if scale < scales else (1.0, 1.0, 1.0)
            for s in range(first, first + count):
                (index,) = struct.unpack_from("<I", data, shape_ix_at + 4 * s)
                raw = data[shape_at + 32 * index : shape_at + 32 * index + 32]
                m0, _count, pos, rot = struct.unpack_from("<4H", raw, 16)
                offset = struct.unpack_from("<3f", data, position_at + 12 * pos) if pos < positions else (0, 0, 0)
                spin = struct.unpack_from("<4f", data, rotation_at + 16 * rot) if rot < rotations else (0, 0, 0, 1)
                material = 0
                if m0 < material_ix and data[material_ix_at + m0] < materials:
                    (material,) = struct.unpack_from("<Q", data, material_at + 8 * data[material_ix_at + m0])
                preset = struct.unpack_from("<Q", data, preset_at + 8 * raw[24])[0] if raw[24] < presets else 0
                out.append((place, tuple(q), size, offset, spin, raw[12], raw[:12], sector, preset, material))
        self.loaded[key] = out
        return out

    def _terrain(self, export) -> tuple:
        p = export.props
        at = p["actorTransform"]["Position"]
        place = tuple(at[a]["Bits"] / 131072 for a in "xyz")
        o = p["actorTransform"]["Orientation"]
        q = tuple(o.get(a, 0.0) for a in "ijkr")
        scale = (p.get("rowScale", 1.0), p.get("heightScale", 1.0), p.get("columnScale", 1.0))
        return (place, q, scale, p["heightfieldGeometry"])

    # ---- the solids near a spot ----

    def _solid(self, piece, path) -> Solid | None:
        place, q, scale, offset, spin, kind, key, sector, preset, material = piece
        if kind in (CONVEX, MESH):
            shape = self.geometry.shape(sector, key)
            if shape is None:
                self.missing += 1
                return None
            points, triangles = shape
        else:
            half = struct.unpack("<3f", key)
            if kind == SPHERE:
                half = (half[0],) * 3
            elif kind == CAPSULE:
                half = (half[0] + half[1], half[0], half[0])
            points, triangles = box(*half)
        out = []
        for p in points:
            v = turn(spin, (p[0] * scale[0], p[1] * scale[1], p[2] * scale[2]))
            v = turn(q, (v[0] + offset[0], v[1] + offset[1], v[2] + offset[2]))
            out.append((v[0] + place[0], v[1] + place[1], v[2] + place[2]))
        return Solid(out, triangles, preset, material, path)

    def _patch(self, piece, path, x: float, y: float, r: float) -> Solid | None:
        """The terrain's squares within r of X Y."""
        place, q, scale, buffer = piece
        back = (-q[0], -q[1], -q[2], q[3])
        u, _, w = turn(back, (x - place[0], y - place[1], 0.0))
        data = self.depot.segment(self.depot.find(path), buffer)
        rows, columns = struct.unpack_from("<2I", data, 12)
        start = len(data) - 4 * rows * columns
        r0, r1 = max(0, int((u - r) / scale[0])), min(rows - 1, int((u + r) / scale[0]) + 1)
        c0, c1 = max(0, int((w - r) / scale[2])), min(columns - 1, int((w + r) / scale[2]) + 1)
        if r1 <= r0 or c1 <= c0:
            return None
        points, triangles = [], []
        width = c1 - c0 + 1
        for i in range(r0, r1 + 1):
            for j in range(c0, c1 + 1):
                h, m0, _m1 = struct.unpack_from("<hBB", data, start + 4 * (i * columns + j))
                v = turn(q, (i * scale[0], h * scale[1], j * scale[2]))
                points.append((v[0] + place[0], v[1] + place[1], v[2] + place[2]))
                if i < r1 and j < c1 and m0 & 0x7F != 0x7F:
                    a = (i - r0) * width + j - c0
                    triangles += [(a, a + 1, a + width), (a + 1, a + width + 1, a + width)]
        return Solid(points, triangles, TERRAIN, 0, path) if triangles else None

    def near(self, x: float, y: float, r: float = 1.0) -> list[Solid]:
        out = []

        def add(solid):
            if solid and solid.lo[0] <= x + r and solid.hi[0] >= x - r and solid.lo[1] <= y + r and solid.hi[1] >= y - r:
                out.append(solid)

        for path in self.world.near(x, y, r, self.block):
            for piece in self.pieces(path):
                if piece[0] != "group":
                    add(self._patch(piece, path, x, y, r))
                    continue
                _, box, buffer, fields = piece
                if not (box[0] <= x <= box[2] and box[1] <= y <= box[3]):
                    continue
                for shape in self._shapes(path, buffer, fields):
                    if shape[8] in HOLDING:
                        add(self._solid(shape, path))
        return out

    def save(self):
        new = INDEX.with_suffix(".new")
        new.write_bytes(pickle.dumps(self.index))
        new.replace(INDEX)




def crossings(solids, x: float, y: float):
    """[(z, normal z, solid)] of the triangles over X Y, from below."""
    out = []
    for solid in solids:
        if not (solid.lo[0] <= x <= solid.hi[0] and solid.lo[1] <= y <= solid.hi[1]):
            continue
        for t in solid.triangles:
            a, b, c = (solid.points[i] for i in t)
            ux, uy, vx, vy = b[0] - a[0], b[1] - a[1], c[0] - a[0], c[1] - a[1]
            d = ux * vy - uy * vx
            if abs(d) < 1e-9:
                continue
            s = ((x - a[0]) * vy - (y - a[1]) * vx) / d
            w = (ux * (y - a[1]) - uy * (x - a[0])) / d
            if s < -1e-6 or w < -1e-6 or s + w > 1 + 1e-6:
                continue
            uz, vz = b[2] - a[2], c[2] - a[2]
            nx, ny = uy * vz - uz * vy, uz * vx - ux * vz
            n = math.sqrt(nx * nx + ny * ny + d * d)
            out.append((a[2] + s * uz + w * vz, abs(d) / n, solid))
    return sorted(out, key=lambda c: c[0])


def dot(a, b):
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


def less(a, b):
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])


def segments_apart(p, d, a, e) -> float:
    """The distance between two segments: p + s d and a + t e, s and t in 0..1."""
    r = less(p, a)
    dd, ee, f = dot(d, d), dot(e, e), dot(e, r)
    if ee < 1e-12:
        s, t = min(max(-dot(d, r) / dd, 0), 1), 0.0
    else:
        c, b = dot(d, r), dot(d, e)
        den = dd * ee - b * b
        s = min(max((b * f - c * ee) / den, 0), 1) if den > 1e-12 else 0.0
        t = (b * s + f) / ee
        if not 0 <= t <= 1:
            t = min(max(t, 0), 1)
            s = min(max((b * t - c) / dd, 0), 1)
    q = [r[i] + d[i] * s - e[i] * t for i in range(3)]
    return math.sqrt(dot(q, q))


def body_apart(x: float, y: float, lo: float, hi: float, a, b, c) -> float:
    """How far a triangle is from the upright segment X Y, lo to hi."""
    p, d = (x, y, lo), (0.0, 0.0, hi - lo)
    best = min(segments_apart(p, d, u, less(v, u)) for u, v in ((a, b), (b, c), (c, a)))
    # Through the triangle, or nearest to its inside.
    n = (
        (b[1] - a[1]) * (c[2] - a[2]) - (b[2] - a[2]) * (c[1] - a[1]),
        (b[2] - a[2]) * (c[0] - a[0]) - (b[0] - a[0]) * (c[2] - a[2]),
        (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0]),
    )
    size = math.sqrt(dot(n, n))
    if size < 1e-12:
        return best
    n = (n[0] / size, n[1] / size, n[2] / size)
    ends = [dot(n, less((x, y, z), a)) for z in (lo, hi)]
    if ends[0] * ends[1] <= 0 and ends[0] != ends[1]:
        candidates = [(lo + (hi - lo) * ends[0] / (ends[0] - ends[1]), 0.0)]
    else:
        candidates = [(lo, ends[0]), (hi, ends[1])]
    for z, h in candidates:
        q = (x - n[0] * h, y - n[1] * h, z - n[2] * h)
        inside = all(dot(n, cross(less(v, u), less(q, u))) >= -1e-9 for u, v in ((a, b), (b, c), (c, a)))
        if inside:
            best = min(best, abs(h))
    return best


def cross(a, b):
    return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])


class Verdict:
    """What a spot offers a V put there at `z`: the ground's height (None: a
    hole), the free height over it, the nearest thing in its way."""

    def __init__(self, z: float):
        self.z = z
        self.ground = None
        self.what = ""
        self.over = None  # the nearest surface over the ground, metres above it
        self.wall = None  # a solid's distance from the body's axis, under RADIUS
        self.wall_what = ""
        self.edge = False  # a side of the body has no ground within a step
        self.next = []  # the walkable heights over X Y, for a spot with none near

    @property
    def ok(self) -> bool:
        return not self.faults()

    def faults(self) -> list[str]:
        if self.ground is None:
            near = ", ".join(f"{z:.2f}" for z in self.next[:4]) or "none at all"
            return [f"no ground within {DROP:g} m under it (walkable heights here: {near})"]
        off = self.z - self.ground
        return [f"{off:.2f} m over the ground"] if off > LAND else []

    def remarks(self) -> list[str]:
        """What is close to a body there. Not a fault: a counter to lean on,
        a wall behind, a shape the game has open at that hour all read so
        (vik-garage does, where V settled 15 times)."""
        out = []
        if self.ground is None:
            return out
        if self.over is not None and self.over < HEIGHT:
            out.append(f"a surface {self.over:.2f} m over the ground")
        if self.wall is not None:
            out.append(f"{self.wall_what} {self.wall:.2f} m from the body's axis")
        if self.edge:
            out.append("on an edge")
        return out


DROP = 3.0  # how far under the stated height a ground still counts
LAND = 1.0  # a drop at arrival V takes without being off its spot
LIFT = 0.6  # how far over the stated height: the game puts V on it (0.51 m, trespass-host)


def verdict(collision: Collision, x: float, y: float, z: float) -> Verdict:
    solids = [s for s in collision.near(x, y, 1.0) if s.preset in HOLDING]
    out = Verdict(z)
    over = crossings(solids, x, y)
    floors = [c for c in over if c[1] >= WALKABLE]
    out.next = sorted({round(c[0], 2) for c in floors}, key=lambda h: abs(h - z))
    under = [c for c in floors if z - DROP <= c[0] <= z + LIFT]
    if not under:
        return out
    out.ground = under[-1][0]
    out.what = HOLDING[under[-1][2].preset]
    above = [c[0] for c in over if c[0] > out.ground + STEP]
    out.over = above[0] - out.ground if above else None
    lo, hi = out.ground + STEP + RADIUS, out.ground + HEIGHT - RADIUS
    for solid in solids:
        if solid.lo[2] > hi + RADIUS or solid.hi[2] < lo - RADIUS:
            continue
        for t in solid.triangles:
            a, b, c = (solid.points[i] for i in t)
            if min(a[0], b[0], c[0]) > x + RADIUS or max(a[0], b[0], c[0]) < x - RADIUS:
                continue
            if min(a[1], b[1], c[1]) > y + RADIUS or max(a[1], b[1], c[1]) < y - RADIUS:
                continue
            d = body_apart(x, y, lo, hi, a, b, c)
            if d < RADIUS and (out.wall is None or d < out.wall):
                out.wall, out.wall_what = d, HOLDING[solid.preset]
    for dx, dy in ((0.5, 0), (-0.5, 0), (0, 0.5), (0, -0.5)):
        side = [c for c in crossings(solids, x + dx, y + dy) if abs(c[0] - out.ground) <= 0.6]
        out.edge = out.edge or not side
    return out


EYE = 1.65  # a standing body's eyes over its feet


def sight(collision: Collision, a: tuple, b: tuple) -> list:
    """What stands between two points: [(metres from a, preset, height of
    its top)], nearest first, each solid once. Of the solids that hold
    a body (HOLDING): an invisible blocker counts too, glass is not told
    from a wall, and an entity's own collision is not in it."""
    d = less(b, a)
    length = math.sqrt(dot(d, d))
    middle = [(p + q) / 2 for p, q in zip(a, b)]
    out = []
    for solid in collision.near(middle[0], middle[1], length / 2 + 0.5):
        if any(solid.hi[i] < min(a[i], b[i]) or solid.lo[i] > max(a[i], b[i]) for i in range(3)):
            continue
        best = None
        for t in solid.triangles:
            p, q, r = (solid.points[i] for i in t)
            e1, e2 = less(q, p), less(r, p)
            h = cross(d, e2)
            k = dot(e1, h)
            if abs(k) < 1e-9:
                continue
            w = less(a, p)
            u = dot(w, h) / k
            m = cross(w, e1)
            v = dot(d, m) / k
            at = dot(e2, m) / k
            if u >= 0 and v >= 0 and u + v <= 1 and 0 < at < 1 and (best is None or at < best):
                best = at
        if best is not None:
            out.append((best * length, HOLDING[solid.preset], solid.hi[2]))
    return sorted(out)


UNSEEN = "not seen here: an entity's own collision (doors, lifts, cars), when the ground is streamed in"


def line(where: str, v: Verdict) -> str:
    ground = "-" if v.ground is None else f"{v.ground:.2f}"
    return f"{where}\t{ground}\t{'; '.join(v.faults()) or 'ok'}\t{'; '.join(v.remarks()) or '-'}"


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("what", choices=["at", "column", "sight", "spots"])
    parser.add_argument("numbers", nargs="*", type=float)
    parser.add_argument("--host", default=rdar.HOST, help="ssh host of the game's archives ('' for this machine)")
    parser.add_argument("--block", choices=["all", "base", "ep1"], default="all")
    parser.add_argument("--all", action="store_true", help="spots: read the ones the table has too")
    args = parser.parse_args()
    collision = Collision(args.host or None, args.block)
    if args.what == "column":
        x, y = args.numbers
        for z, slope, solid in crossings(collision.near(x, y), x, y):
            print(f"{z:9.3f}  {'floor' if slope >= WALKABLE else 'steep'}  {HOLDING[solid.preset]}  {solid.sector.rsplit(chr(92), 1)[-1]}")
    elif args.what == "sight":
        if len(args.numbers) != 6:
            parser.error("sight X Y Z X Y Z")
        eyes = []
        for x, y, z in (args.numbers[:3], args.numbers[3:]):
            ground = verdict(collision, x, y, z).ground
            eyes.append((x, y, (z if ground is None else ground) + EYE))
        between = sight(collision, *eyes)
        for metres, what, top in between:
            print(f"{metres:.1f} m from the first: {what}, its top {top - eyes[0][2] + EYE:.2f} m over the first one's feet")
        print("blocked" if between else "clear", f"over {math.dist(*eyes):.1f} m at eye height")
        print(f"ground: {UNSEEN}", file=sys.stderr)
    elif args.what == "at":
        if not args.numbers or len(args.numbers) % 3:
            parser.error("at X Y Z [X Y Z…]")
        for i in range(0, len(args.numbers), 3):
            x, y, z = args.numbers[i : i + 3]
            print(line(f"{x:.2f} {y:.2f} {z:.2f}", verdict(collision, x, y, z)), flush=True)
        print(f"ground: {UNSEEN}", file=sys.stderr)
    else:
        sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
        import spots

        have = {} if args.all else spots.table()
        wanted = {spots.key(*s[1:4]): s for s in spots.spots() if s[5][0] != "no ground"}
        # A row nobody names here stays: a shot's, on a branch of its own
        # (--all: read again, and only what is named).
        rows = {at: row[2] for at, row in have.items()}
        for at, spot in sorted(wanted.items()):
            if at not in rows:
                rows[at] = line(at, verdict(collision, *spot[1:4]))
                print(f"{spot[4]}\t{rows[at]}", flush=True)
        spots.TABLE.write_text(
            "# The ground under each spot the scenarios name, from the game's own\n"
            "# collision: written by `task re:ground -- spots` (tools/archive/ground.py),\n"
            "# read by tools/spots.py. X Y Z as named, the ground's height, the verdict, what is close;\n"
            f"# {UNSEEN}.\n" + "\n".join(rows[at] for at in sorted(rows)) + "\n"
        )
        print(f"ground: {len(rows)} spots written to {spots.TABLE.relative_to(spots.ROOT)}", file=sys.stderr)
    collision.save()


if __name__ == "__main__":
    main()
