"""The game's rigs (.rig) and animation sets (.anims), read into bones and
poses: what a body can be drawn as, without the game
(docs/research/engine/animation.md §13.471).

    tools/archive/with-oodle.sh tools/archive/anims.py list ANIMS…
    tools/archive/with-oodle.sh tools/archive/anims.py pose ANIMS NAME [TIME]
    tools/archive/with-oodle.sh tools/archive/anims.py rest
    tools/archive/with-oodle.sh tools/archive/anims.py clips OUT ANIMS:NAME…

`list` names a set's rig and animations (type, seconds, frames, buffer);
`pose` prints a pose's main joints in model space (metres: X right, Y
forward, Z up). `rest` writes the body rigs at rest, `clips` the poses of
clips for the body rules (tests/pose_body_test.cpp).

A rig (animRig) keeps after its properties its bones' parents (int16 each)
and its reference pose (local space, 48 bytes a bone: translation, rotation
i j k r, scale). An animation's animAnimationBufferCompressed is, in its
set's data chunk (dataAddress: chunk, offset, size; or a buffer of its own,
inplaceCompressedBuffer, itself Kraken): numAnimKeys keys of 10 bytes (time u16 over the
duration, bone, three u16), numAnimKeysRaw of 16 (time, bone, three
floats), numConstAnimKeys of 16 (bone, pad, three floats), then
numTrackKeys and numConstTrackKeys of 8. `bone`: the index in 13 bits, the channel in 2 (0
translation, 1 rotation, 2 scale), the sign of a rotation's w on top. A
rotation's three numbers v stand for (v sqrt(2 - v.v), 1 - v.v); a channel
with no key keeps the rig's reference.
"""

from __future__ import annotations

import argparse
import math
import re
import struct
import sys
from dataclasses import dataclass, field
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import cr2w  # noqa: E402
import rdar  # noqa: E402

Quat = tuple[float, float, float, float]  # i j k r
Vec = tuple[float, float, float]


def mul(a: Quat, b: Quat) -> Quat:
    ax, ay, az, aw = a
    bx, by, bz, bw = b
    return (
        aw * bx + ax * bw + ay * bz - az * by,
        aw * by - ax * bz + ay * bw + az * bx,
        aw * bz + ax * by - ay * bx + az * bw,
        aw * bw - ax * bx - ay * by - az * bz,
    )


def turn(q: Quat, v: Vec) -> Vec:
    x, y, z, _ = mul(mul(q, (*v, 0.0)), (-q[0], -q[1], -q[2], q[3]))
    return x, y, z


def unit(q: Quat) -> Quat:
    n = math.sqrt(sum(c * c for c in q)) or 1.0
    return tuple(c / n for c in q)


def slerp(a: Quat, b: Quat, t: float) -> Quat:
    d = sum(x * y for x, y in zip(a, b))
    if d < 0:
        b, d = tuple(-c for c in b), -d
    if d > 0.9995:
        return unit(tuple(x + (y - x) * t for x, y in zip(a, b)))
    angle = math.acos(d)
    s = math.sin(angle)
    wa, wb = math.sin((1 - t) * angle) / s, math.sin(t * angle) / s
    return tuple(wa * x + wb * y for x, y in zip(a, b))


class File(cr2w.Cr2w):
    """A CR2W whose data buffers' references are read: the buffer's number,
    from 1 (the entry's segment of that number)."""

    def _value(self, t: str, at: int, end: int):
        if t == "serializationDeferredDataBuffer":
            return struct.unpack_from("<H", self.data, at)[0], at + 2
        if t in ("DataBuffer", "SharedDataBuffer"):
            return struct.unpack_from("<I", self.data, at)[0] & 0x7FFFFFFF, at + 4
        return super()._value(t, at, end)


@dataclass
class Rig:
    names: list[str]
    parents: list[int]
    local: list[tuple[Vec, Quat]]  # the reference pose
    props: dict = field(default_factory=dict)

    def index(self, name: str) -> int:
        return self.names.index(name)

    def model(self, local: list[tuple[Vec, Quat]] | None = None) -> list[tuple[Vec, Quat]]:
        """Model space: each bone's position and rotation, parents first."""
        out: list = []
        for (t, q), parent in zip(local or self.local, self.parents):
            if parent < 0:
                out.append((t, unit(q)))
                continue
            at, rotation = out[parent]
            x, y, z = turn(rotation, t)
            out.append(((at[0] + x, at[1] + y, at[2] + z), unit(mul(rotation, q))))
        return out


def read_rig(depot, path: str) -> Rig:
    data = depot.read(path)
    if data is None:
        raise FileNotFoundError(path)
    file = File(data)
    root = file.root()
    _, at = file._props(root.offset + 1, root.offset + root.size)
    names = root.props["boneNames"]
    n = len(names)
    if root.offset + root.size - at != 50 * n:
        raise ValueError(f"{path}: {root.offset + root.size - at} bytes after its properties, not {50 * n}")
    parents = list(struct.unpack_from(f"<{n}h", data, at))
    at += 2 * n
    raw = [struct.unpack_from("<3f4x4f", data, at + 48 * i) for i in range(n)]
    return Rig(names, parents, [(r[:3], r[3:]) for r in raw], root.props)


TRANSLATION, ROTATION, SCALE = 0, 1, 2


def rotation(x: float, y: float, z: float, negative: int) -> Quat:
    d = x * x + y * y + z * z
    s = math.sqrt(max(0.0, 2.0 - d))
    return unit((x * s, y * s, z * s, -(1.0 - d) if negative else 1.0 - d))


@dataclass
class Animation:
    name: str
    kind: str  # Normal, Additive…
    duration: float
    frames: int
    joints: int
    buffer: str  # Compressed, Simd
    # (bone, channel) -> [(time in 0..1, value)], by time
    keys: dict[tuple[int, int], list] = field(default_factory=dict)

    def local(self, rig: Rig, seconds: float) -> list[tuple[Vec, Quat]]:
        """The rig's bones, local space, `seconds` in."""
        at = min(max(seconds / self.duration, 0.0), 1.0) if self.duration > 0 else 0.0
        return [
            (self._sample(bone, TRANSLATION, at, t), self._sample(bone, ROTATION, at, q))
            for bone, (t, q) in enumerate(rig.local)
        ]

    def _sample(self, bone: int, channel: int, at: float, reference):
        keys = self.keys.get((bone, channel))
        if not keys:
            return reference
        before = keys[0]
        for key in keys:
            if key[0] >= at:
                if key[0] <= before[0]:
                    return key[1]
                t = (at - before[0]) / (key[0] - before[0])
                if channel == ROTATION:
                    return slerp(before[1], key[1], t)
                return tuple(a + (b - a) * t for a, b in zip(before[1], key[1]))
            before = key
        return keys[-1][1]


@dataclass
class AnimSet:
    path: str
    rig: str
    animations: list[Animation]

    def named(self, name: str) -> Animation | None:
        return next((a for a in self.animations if a.name == name), None)


def inplace(depot, data: bytes) -> bytes:
    """A buffer kept compressed inside the set: KARK, its size, Kraken."""
    if data[:4] != b"KARK":
        return data
    (size,) = struct.unpack_from("<I", data, 4)
    return depot.oodle.decompress(data[8:], size)


def decode(props: dict, raw: bytes) -> dict:
    keys: dict[tuple[int, int], list] = {}

    def add(at: float, bits: int, x: float, y: float, z: float):
        channel = bits >> 13 & 3
        value = rotation(x, y, z, bits >> 15) if channel == ROTATION else (x, y, z)
        keys.setdefault((bits & 0x1FFF, channel), []).append((at, value))

    at = 0
    for _ in range(props.get("numAnimKeys", 0)):
        time, bits, x, y, z = struct.unpack_from("<5H", raw, at)
        add(time / 65535, bits, *(2 * v / 65535 - 1 for v in (x, y, z)))
        at += 10
    for _ in range(props.get("numAnimKeysRaw", 0)):
        time, bits, x, y, z = struct.unpack_from("<2H3f", raw, at)
        add(time / 65535, bits, x, y, z)
        at += 16
    for _ in range(props.get("numConstAnimKeys", 0)):
        bits, _pad, x, y, z = struct.unpack_from("<2H3f", raw, at)
        add(0.0, bits, x, y, z)
        at += 16
    at += 8 * (props.get("numTrackKeys", 0) + props.get("numConstTrackKeys", 0))
    if at > len(raw):
        raise ValueError(f"{at} bytes of keys in {len(raw)}")
    for channel in keys.values():
        channel.sort(key=lambda k: k[0])
    return keys


def read_anims(depot, path: str, only: set[str] | None = None) -> AnimSet:
    """An animation set; the keys of those named in `only` (None: all)."""
    entry = depot.find(path)
    if entry is None:
        raise FileNotFoundError(path)
    file = File(depot.segment(entry))
    root = file.root().props
    chunks = [c["buffer"] for c in root.get("animationDataChunks", [])]
    out = AnimSet(path, root.get("rig") or "", [])
    for handle in root.get("animations", []):
        anim = file.resolve(file.resolve(handle)["animation"])
        buffer = file.resolve(anim["animBuffer"])
        kind = buffer["__class__"].removeprefix("animAnimationBuffer")
        a = Animation(
            anim["name"],
            anim.get("animationType", "Normal"),
            buffer.get("duration", 1.0),
            buffer.get("numFrames", 0),
            buffer.get("numJoints", 0),
            kind,
        )
        out.animations.append(a)
        if kind != "Compressed" or only is not None and a.name not in only:
            continue
        address = buffer.get("dataAddress")
        if address:
            start = address.get("fsetInBytes", 0)
            data = depot.segment(entry, chunks[address.get("unkIndex", 0)])
            data = data[start : start + address["zeInBytes"]]
        else:
            data = inplace(depot, depot.segment(entry, buffer["inplaceCompressedBuffer"]))
        a.keys = decode(buffer, data)
    return out


JOINTS = (
    "Hips", "Spine3", "Head", "LeftArm", "RightArm", "LeftForeArm", "RightForeArm", "LeftHand", "RightHand",
    "WeaponLeft", "WeaponRight", "LeftLeg", "RightLeg", "LeftFoot", "RightFoot",
)  # fmt: skip


BODIES = {
    "man": "base\\characters\\base_entities\\man_base\\man_base.rig",
    "woman": "base\\characters\\base_entities\\woman_base\\woman_base.rig",
}


def bone_table() -> list[str]:
    """The pose stream's bones, in core/src/pose.cpp's order."""
    text = (Path(__file__).resolve().parents[2] / "core/src/pose.cpp").read_text()
    start = text.index("kBoneNames = {")
    return re.findall(r'"([^"]+)"', text[start : text.index("};", start)])


def rest(depot):
    """docs/research/data/body-rest-2.51.tsv: where each body rig's bones sit
    on their parents at rest."""
    print("# The two third-person body rigs at rest, 2.51 (tools/archive/anims.py rest;")
    print("# research animation.md 13.471): each bone on its parent, metres and a unit")
    print("# quaternion. body, bone, parent, x y z, i j k r")
    for body, path in BODIES.items():
        rig = read_rig(depot, path)
        for name in bone_table():
            i = rig.index(name)
            parent = rig.names[rig.parents[i]] if rig.parents[i] >= 0 else "-"
            numbers = [f"{v + 0.0:.5f}" for v in (*rig.local[i][0], *unit(rig.local[i][1]))]
            print(body, name, parent, " ".join(numbers[:3]), " ".join(numbers[3:]), sep="\t")


def tpose(depot, out: Path, clips: list[str]):
    """Clips as poses for tests/pose_body_test.cpp (TANDEM_CLIPS=FILE), 10 a
    second: a clip is ANIMS:NAME (NAME may be a pattern). A line each: the
    clip, the time, the hips' place, then the bones' model-space rotations
    and WeaponLeft's and WeaponRight's distance from their hands."""
    table = bone_table()
    with open(out, "w") as f:
        for clip in clips:
            path, _, pattern = clip.rpartition(":")
            s = read_anims(depot, path)
            rig = read_rig(depot, s.rig)
            if any(name not in rig.names for name in table):
                print(f"{path}: rig {s.rig} is no body", file=sys.stderr)
                continue
            index = [rig.index(name) for name in table]
            for a in s.animations:
                if a.kind != "Normal" or not a.keys or not re.fullmatch(pattern, a.name):
                    continue
                for k in range(int(a.duration * 10) + 1):
                    local = a.local(rig, k / 10)
                    model = rig.model(local)
                    row = [*model[rig.index("Hips")][0]]
                    for i in index:
                        row += model[i][1]
                    row += [math.dist((0, 0, 0), local[rig.index(w)][0]) for w in ("WeaponLeft", "WeaponRight")]
                    name = path.rsplit("\\", 1)[-1].removesuffix(".anims")
                    print(f"{name}:{a.name}", f"{k / 10:.1f}", " ".join(f"{v:.5f}" for v in row), sep="\t", file=f)


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("what", choices=["list", "pose", "rest", "clips"])
    parser.add_argument("args", nargs="*")
    parser.add_argument("--host", default=rdar.HOST)
    args = parser.parse_args()
    depot = rdar.Depot(args.host or None)
    if args.what == "list":
        for path in args.args:
            s = read_anims(depot, path, set())
            print(f"{path}: rig {s.rig}")
            for a in s.animations:
                print(f"  {a.name}\t{a.kind}\t{a.duration:.2f} s\t{a.frames} frames\t{a.buffer}")
        return
    if args.what == "rest":
        rest(depot)
        return
    if args.what == "clips":
        tpose(depot, Path(args.args[0]), args.args[1:])
        return
    path, name, *time = args.args
    s = read_anims(depot, path, {name})
    animation = s.named(name)
    if animation is None or not animation.keys:
        sys.exit(f"{path}: no {name} it can read")
    rig = read_rig(depot, s.rig)
    model = rig.model(animation.local(rig, float(time[0]) if time else 0.0))
    for joint in JOINTS:
        if joint in rig.names:
            x, y, z = model[rig.index(joint)][0]
            print(f"  {joint:13} {x:7.3f} {y:7.3f} {z:7.3f}")


if __name__ == "__main__":
    main()
