"""What the world places, read from the game's streaming sectors: each node
with its class (for an entity, the class its template builds:
ExplosiveTriggerDevice, SniperNest…), its position, yaw, template and node
ref. Run through tools/archive/with-oodle.sh (task re:sectors): sectors and
their buffers are Kraken.

    task re:sectors -- nodes --near X Y R [--block ep1] [--class C]... [--grep TEXT] [--json]
    task re:sectors -- nodes --sector PATH... [--class C]...
    task re:sectors -- stand --near X Y R --class C --range MIN MAX [--count N]
    task re:sectors -- props --near X Y R [--sim Dynamic] [--grep TEXT]

`nodes` lists the nodes of every sector whose streaming box comes within R
m (on the ground plane) of X Y, then within R of it; `--class` keeps a node
whose node class (worldEntityNode, worldInstancedDestructibleMeshNode…) or
entity class is C. `stand` names, for each such node, a place to stand MIN
to MAX m from it: a spot the game's own NPCs stand on (an AI spot node of
the same sectors, within 2 m of its height), the one nearest the middle of
the range: "X Y Z" for a scenario's spot list. `props` lists each body of
the world node props (instanced destructible meshes, the street's
physics clutter, research §13.171; physical destruction and dynamic mesh
nodes, §13.213): its prop name in every game (ID/PART: the node's
prop_id, the body's index in its instanceTransforms), where it stands, its
simulation type, its mesh.

A sector (CR2W, root worldStreamingSector) keeps its nodes after its
properties: a u32 (0x44), the size of the rest, the node data buffer's
reference, a packed count and that many u32 handles to the node exports, a
packed count of node refs (packed-length strings), the variant ranges. The
node data buffer is the in-memory array of worldCompiledNodeInstanceSetupInfo
(144 bytes each, RTTI size): position (Vector4) at 0, orientation
(Quaternion i j k r) at 0x10, scale at 0x20, the node's pointer at 0x50 (a
stale one, as cooked), its global node id at 0x58 (the FNV-1a 64 of its
node ref; 0 for a node with none, most of them), the node's index at 0x70
(u16). A node instance copies the position and orientation verbatim
(worldINodeInstance +0x30, +0x40) and the global id (+0x80).
An entity template's class is its compiled package's first chunk (the
package: header, CRUIDs, name pool, chunk table). Read from 2.50's files
(2026-12-05); research §13.210.
"""

from __future__ import annotations

import argparse
import json
import math
import struct
import sys
from dataclasses import dataclass
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import cr2w  # noqa: E402
import rdar  # noqa: E402

BLOCKS = [
    r"base\worlds\03_night_city\_compiled\default\blocks\all.streamingblock",
    r"base\worlds\03_night_city\_compiled\default\ep1\blocks\all.streamingblock",
]
SETUP_SIZE = 144  # worldCompiledNodeInstanceSetupInfo
CLASSES = rdar.CACHE / "entity-classes.json"


def fnv1a64_exact(text: str) -> int:
    """A node ref's hash: as written (case and slashes kept)."""
    h = 0xCBF29CE484222325
    for byte in text.encode():
        h = ((h ^ byte) * 0x100000001B3) & 0xFFFFFFFFFFFFFFFF
    return h


def packed(data: bytes, at: int) -> tuple[int, int]:
    """A packed count or length: 6 bits, then 7 per byte while flagged."""
    b = data[at]
    at += 1
    value, shift, more = b & 0x3F, 6, b & 0x40
    while more:
        b = data[at]
        at += 1
        value |= (b & 0x7F) << shift
        shift += 7
        more = b & 0x80
    return value, at


@dataclass
class Node:
    cls: str  # the node's class, or its entity's when it has a template
    node_cls: str
    x: float
    y: float
    z: float
    yaw: float
    name: str
    template: str  # an entity's template, or a mesh node's mesh
    ref: str
    id: int  # prop_id: the same in every game (a node with no ref has no global id)
    sector: str
    pose: tuple = ()  # x y z, i j k r: as the setup has them
    props: dict | None = None  # the node's own properties

    def row(self) -> str:
        return "\t".join(
            [
                self.cls,
                f"{self.x:.2f} {self.y:.2f} {self.z:.2f}",
                f"{self.yaw:.0f}",
                self.name,
                self.template,
                self.ref,
                self.sector.rsplit("\\", 1)[-1],
            ]
        )


def prop_id(setup: bytes, at: int = 0) -> int:
    """A placed node's name in every game: the FNV-1a 64 of its setup's
    position (x y z) and orientation (i j k r) as stored, 28 bytes: what a
    node instance copies at +0x30 and +0x40 (core's props::NodeId)."""
    h = 0xCBF29CE484222325
    for byte in setup[at : at + 12] + setup[at + 0x10 : at + 0x20]:
        h = ((h ^ byte) * 0x100000001B3) & 0xFFFFFFFFFFFFFFFF
    return h


def rotate(q: tuple, v: tuple) -> tuple:
    """v turned by the quaternion q (i j k r)."""
    i, j, k, r = q
    x, y, z = v
    tx, ty, tz = 2 * (j * z - k * y), 2 * (k * x - i * z), 2 * (i * y - j * x)
    return (x + r * tx + (j * tz - k * ty), y + r * ty + (k * tx - i * tz), z + r * tz + (i * ty - j * tx))


def yaw_of(i: float, j: float, k: float, r: float) -> float:
    return math.degrees(math.atan2(2 * (r * k + i * j), 1 - 2 * (j * j + k * k)))


def package_class(package: bytes) -> str:
    """The class of a compiled entity package's first chunk (the entity)."""
    _version, _flags, sections, _count = struct.unpack_from("<BBHI", package, 0)
    offsets = struct.unpack_from(f"<{6 if sections == 7 else 4}I", package, 8)
    at = 8 + 4 * len(offsets)
    (cruids,) = struct.unpack_from("<H", package, at + 2)
    base = at + 4 + 8 * cruids
    names_at, _names_data, chunks_at, _chunks_data = offsets[-4:]
    (kind, _offset) = struct.unpack_from("<II", package, base + chunks_at)
    (desc,) = struct.unpack_from("<I", package, base + names_at + 4 * kind)
    start, length = desc & 0xFFFFFF, desc >> 24
    return package[base + start : base + start + length - 1].decode()


class World:
    def __init__(self, host: str | None):
        self.depot = rdar.Depot(host)
        self.classes: dict[str, str] = json.loads(CLASSES.read_text()) if CLASSES.exists() else {}
        self._descriptors = None

    def descriptors(self):
        """(sector path, (min x, min y, max x, max y)) of every sector."""
        if self._descriptors is None:
            self._descriptors = []
            for block, name in zip(BLOCKS, ("base", "ep1")):
                root = cr2w.Cr2w(self.depot.read(block)).root().props
                for d in root.get("descriptors", []):
                    box = d["streamingBox"]
                    lo, hi = box["Min"], box["Max"]
                    self._descriptors.append((d["data"], name, (lo["X"], lo["Y"], hi["X"], hi["Y"])))
        return self._descriptors

    def near(self, x: float, y: float, r: float, block: str = "all") -> list[str]:
        out = []
        for path, name, (x0, y0, x1, y1) in self.descriptors():
            if block not in ("all", name):
                continue
            dx = max(x0 - x, 0, x - x1)
            dy = max(y0 - y, 0, y - y1)
            if dx * dx + dy * dy <= r * r:
                out.append(path)
        return out

    def entity_class(self, template: str) -> str:
        if not template:
            return ""
        if template not in self.classes:
            entry = self.depot.find(template)
            cls = ""
            if entry and len(entry.segments) > 1:
                try:
                    root = cr2w.Cr2w(self.depot.segment(entry)).root().props
                    ref = root.get("compiledData")
                    # A DataBuffer: its buffer's index (1-based, flag 0x80000000).
                    if isinstance(ref, bytes) and len(ref) >= 4:
                        index = struct.unpack_from("<I", ref)[0] & 0x7FFFFFFF
                        cls = package_class(self.depot.segment(entry, index))
                except (ValueError, IndexError, struct.error, UnicodeDecodeError):
                    cls = ""
            self.classes[template] = cls
        return self.classes[template]

    def save(self):
        CLASSES.parent.mkdir(parents=True, exist_ok=True)
        CLASSES.write_text(json.dumps(self.classes, indent=0, sort_keys=True))

    def nodes(self, path: str, resolve: bool = True) -> list[Node]:
        entry = self.depot.find(path)
        if not entry:
            return []
        data = self.depot.segment(entry)
        file = cr2w.Cr2w(data)
        root = file.root()
        if root.cls != "worldStreamingSector":
            raise ValueError(f"{path}: a {root.cls}, not a sector")
        _props, at = file._props(root.offset + 1, root.offset + root.size)
        _magic, _size, buffer = struct.unpack_from("<III", data, at)
        at += 12
        count, at = packed(data, at)
        handles = struct.unpack_from(f"<{count}I", data, at)
        at += 4 * count
        count, at = packed(data, at)
        refs = {}
        for _ in range(count):
            length, at = packed(data, at)
            ref = data[at : at + length].decode("latin-1")
            refs[fnv1a64_exact(ref)] = ref
            at += length
        setup = self.depot.segment(entry, buffer & 0x7FFFFFFF)
        out = []
        for k in range(len(setup) // SETUP_SIZE):
            at = k * SETUP_SIZE
            x, y, z = struct.unpack_from("<3f", setup, at)
            i, j, kk, r = struct.unpack_from("<4f", setup, at + 0x10)
            (ref_hash,) = struct.unpack_from("<Q", setup, at + 0x58)
            (index,) = struct.unpack_from("<H", setup, at + 0x70)
            if index >= len(handles) or not 0 < handles[index] <= len(file.exports):
                continue
            node = file.exports[handles[index] - 1]
            # An entity's template, else a mesh node's mesh.
            template = node.props.get("entityTemplate") or node.props.get("mesh") or ""
            template = template if isinstance(template, str) else ""
            entity = template.endswith(".ent") and resolve
            cls = (self.entity_class(template) if entity else "") or node.cls
            name = node.props.get("debugName", "")
            out.append(
                Node(
                    cls,
                    node.cls,
                    x,
                    y,
                    z,
                    yaw_of(i, j, kk, r),
                    name if isinstance(name, str) else "",
                    template,
                    refs.get(ref_hash, ""),
                    prop_id(setup, at),
                    path,
                    (x, y, z, i, j, kk, r),
                    node.props,
                )
            )
        return out


def gather(world: World, args) -> list[Node]:
    paths = list(args.sector or [])
    if args.near:
        x, y, r = args.near
        paths += world.near(x, y, r, args.block)
    wanted = set(args.cls or [])
    found = []
    for n, path in enumerate(paths):
        if n % 100 == 99:
            print(f"sectors: {n + 1}/{len(paths)}", file=sys.stderr, flush=True)
        for node in world.nodes(path):
            if wanted and node.cls not in wanted and node.node_cls not in wanted:
                continue
            if args.grep and args.grep.lower() not in f"{node.name} {node.template} {node.ref}".lower():
                continue
            if args.near:
                x, y, r = args.near
                if (node.x - x) ** 2 + (node.y - y) ** 2 > r * r:
                    continue
            found.append(node)
    world.save()
    # One line per node: the same node met in two sectors (its levels) once.
    unique = {}
    for node in found:
        unique.setdefault((node.id, round(node.x, 1), round(node.y, 1)), node)
    return list(unique.values())


def stands(world: World, args, targets: list[Node]) -> list[tuple[Node, Node | None, float]]:
    lo, hi = args.range
    middle = (lo + hi) / 2
    spots: dict[str, list[Node]] = {}
    out = []
    for target in targets:
        best, best_cost, best_d = None, None, 0.0
        for path in world.near(target.x, target.y, hi, args.block):
            if path not in spots:
                spots[path] = [n for n in world.nodes(path, resolve=False) if n.node_cls == "worldAISpotNode"]
            for spot in spots[path]:
                d = math.hypot(spot.x - target.x, spot.y - target.y)
                if not lo <= d <= hi or abs(spot.z - target.z) > 2.0:
                    continue
                cost = abs(d - middle)
                if best_cost is None or cost < best_cost:
                    best, best_cost, best_d = spot, cost, d
        out.append((target, best, best_d))
    return out


PROP_NODES = ["worldInstancedDestructibleMeshNode", "worldPhysicalDestructionNode", "worldDynamicMeshNode"]


def props(nodes: list[Node], args):
    """Each body of each world node prop: ID/PART, where it stands, its
    simulation type (and turnDynamicOnImpulse), its mesh. An instanced
    destructible node's bodies are its instances; a dynamic mesh node has
    one; a physical destruction node's are its pieces (how many is known
    only in game: part 0 is listed, at the node)."""
    shown = 0
    for node in nodes:
        p = node.props or {}
        if node.node_cls == "worldPhysicalDestructionNode":
            p = dict(p.get("destructionParams") or {}, instanceTransforms=[{}])
        elif node.node_cls == "worldDynamicMeshNode":
            p = dict(p, simulationType="Dynamic", instanceTransforms=[{}])
        sim = p.get("simulationType", "") or "default"
        if args.sim and sim != args.sim:
            continue
        x, y, z, *q = node.pose
        kind = {"worldPhysicalDestructionNode": " pieces", "worldDynamicMeshNode": " dynamic mesh"}.get(node.node_cls, "")
        for part, body in enumerate((p.get("instanceTransforms") or [])[:256]):
            at = body.get("position", {})
            dx, dy, dz = rotate(tuple(q), (at.get("X", 0.0), at.get("Y", 0.0), at.get("Z", 0.0)))
            if args.near:
                cx, cy, r = args.near
                if (x + dx - cx) ** 2 + (y + dy - cy) ** 2 > r * r:
                    continue
            flags = (" impulse" if p.get("turnDynamicOnImpulse") else "") + (" destructible" if p.get("isDestructible") else "")
            print(f"{node.id:016x}/{part}\t{x + dx:.2f} {y + dy:.2f} {z + dz:.2f}\t{sim}{flags}{kind}\t{node.template}")
            shown += 1
    print(f"sectors: {shown} body(ies)", file=sys.stderr)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("what", choices=["nodes", "stand", "props"])
    parser.add_argument("--host", default=rdar.HOST, help="the game machine ('' reads TANDEM_ARCHIVE_ROOT here)")
    parser.add_argument("--near", nargs=3, type=float, metavar=("X", "Y", "R"))
    parser.add_argument("--sector", action="append", help="a sector's depot path")
    parser.add_argument("--block", choices=["all", "base", "ep1"], default="all", help="--near: the base game's sectors, Phantom Liberty's (Dogtown), or both")
    parser.add_argument("--class", dest="cls", action="append", help="node or entity class")
    parser.add_argument("--grep", default="", help="text in the name, template or node ref")
    parser.add_argument("--range", nargs=2, type=float, metavar=("MIN", "MAX"), default=(10.0, 40.0))
    parser.add_argument("--count", type=int, default=0, help="stand: at most N places")
    parser.add_argument("--sim", default="", help="props: only this simulationType (Dynamic, Kinematic, Static; 'default': unset)")
    parser.add_argument("--json", action="store_true")
    args = parser.parse_args()
    if not args.near and not args.sector:
        parser.error("--near X Y R or --sector PATH")
    world = World(args.host or None)
    if args.what == "props":
        args.cls = PROP_NODES
    nodes = sorted(gather(world, args), key=lambda n: (n.cls, n.x, n.y))
    if args.what == "props":
        props(nodes, args)
        return
    if args.what == "nodes":
        if args.json:
            print(json.dumps([{k: v for k, v in n.__dict__.items() if k != "props"} for n in nodes], indent=1))
        else:
            for node in nodes:
                print(node.row())
        print(f"sectors: {len(nodes)} node(s)", file=sys.stderr)
        return
    shown = 0
    for target, spot, d in stands(world, args, nodes):
        if spot is None:
            print(f"# {target.cls} at {target.x:.2f} {target.y:.2f} {target.z:.2f}: no AI spot {args.range[0]:g}-{args.range[1]:g} m from it")
            continue
        print(
            f"{spot.x:.2f} {spot.y:.2f} {spot.z:.2f}\t{d:.1f} m from {target.cls} at"
            f" {target.x:.2f} {target.y:.2f} {target.z:.2f} ({target.name}; {target.ref or target.sector.rsplit(chr(92), 1)[-1]})"
        )
        shown += 1
        if args.count and shown >= args.count:
            break


if __name__ == "__main__":
    main()
