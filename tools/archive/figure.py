"""A pose drawn: the body of a clip as a figure of capsules, from the side, the
front and above, with what a player would notice measured beside it (the
weapon's bone against the hand that holds it, the feet's height).

    tools/archive/with-oodle.sh tools/archive/figure.py ANIMS CLIP [SECONDS] --out POSE.png
        [--rig RIG]   another rig than the set's own
        [--ground Z]  a floor line, the feet measured against it

Exit 1 when a measured weapon bone is further than --grip (0.15 m) from its
hand. It draws a clip as the file holds it (anims.py): not what the animation
graph makes of it (a blend, an additive, IK), nor the mesh.
"""

from __future__ import annotations

import argparse
import math
import struct
import sys
import zlib
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

WIDTH, HEIGHT = 1260, 640
INK, FAINT, WARN = (225, 226, 230), (70, 73, 82), (240, 100, 70)
BODY, LEFT, RIGHT, TOOL = (150, 160, 178), (96, 160, 226), (232, 168, 84), (240, 100, 70)

# What is drawn: chains of joints of the humanoid rigs, and each one's radius.
CHAINS = (
    (("Hips", "Spine", "Spine1", "Spine2", "Spine3", "Neck", "Neck1", "Head"), 0.075, BODY),
    (("Spine3", "LeftShoulder", "LeftArm", "LeftForeArm", "LeftHand"), 0.04, LEFT),
    (("Spine3", "RightShoulder", "RightArm", "RightForeArm", "RightHand"), 0.04, RIGHT),
    (("Hips", "LeftUpLeg", "LeftLeg", "LeftFoot", "LeftToeBase"), 0.055, LEFT),
    (("Hips", "RightUpLeg", "RightLeg", "RightFoot", "RightToeBase"), 0.055, RIGHT),
)
GRIPS = (("WeaponRight", "RightHand"), ("WeaponLeft", "LeftHand"))

# 3 by 5 letters, a row in 3 bits.
FONT = {
    "0": 0o75557, "1": 0o26227, "2": 0o71747, "3": 0o71717, "4": 0o55711, "5": 0o74717, "6": 0o74757,
    "7": 0o71122, "8": 0o75757, "9": 0o75717, "a": 0o75755, "b": 0o65656, "c": 0o74447, "d": 0o65556,
    "e": 0o74647, "f": 0o74644, "g": 0o74557, "h": 0o55755, "i": 0o72227, "j": 0o11157, "k": 0o55655,
    "l": 0o44447, "m": 0o57755, "n": 0o65555, "o": 0o75557, "p": 0o75744, "q": 0o75571, "r": 0o65655,
    "s": 0o74717, "t": 0o72222, "u": 0o55557, "v": 0o55552, "w": 0o55775, "x": 0o55255, "y": 0o55222,
    "z": 0o71247, ".": 0o00002, "-": 0o00700, "_": 0o00007, ":": 0o02020, "/": 0o11244, " ": 0,
}  # fmt: skip


class Picture:
    def __init__(self, width: int, height: int, ground=(24, 25, 30)):
        self.width, self.height = width, height
        self.pixels = bytearray(bytes(ground) * (width * height))
        self.near: dict[int, float] = {}

    def dot(self, x: int, y: int, colour, share: float = 1.0):
        if 0 <= x < self.width and 0 <= y < self.height and share > 0:
            at = 3 * (y * self.width + x)
            for i in range(3):
                old = self.pixels[at + i]
                self.pixels[at + i] = int(old + (colour[i] - old) * min(share, 1.0))

    def capsule(self, a, b, radius: float, colour, depth=None):
        """A line with round ends; with depths (a's, b's), nearest wins and it is shaded."""
        ax, ay = a
        dx, dy = b[0] - ax, b[1] - ay
        length = dx * dx + dy * dy
        for y in range(int(min(ay, b[1]) - radius - 1), int(max(ay, b[1]) + radius + 2)):
            for x in range(int(min(ax, b[0]) - radius - 1), int(max(ax, b[0]) + radius + 2)):
                t = ((x - ax) * dx + (y - ay) * dy) / length if length else 0.0
                t = min(max(t, 0.0), 1.0)
                off = math.hypot(x - ax - t * dx, y - ay - t * dy)
                share = radius + 0.5 - off
                if share <= 0:
                    continue
                shade = colour
                if depth:
                    at = y * self.width + x
                    height = math.sqrt(max(0.0, radius * radius - off * off))
                    d = depth[0] + t * (depth[1] - depth[0]) + height
                    if self.near.get(at, -1e9) > d:
                        continue
                    if share >= 1:
                        self.near[at] = d
                    light = 0.55 + 0.45 * height / radius
                    shade = tuple(int(c * light) for c in colour)
                self.dot(x, y, shade, share)

    def text(self, x: int, y: int, words: str, colour=INK, size: int = 3):
        for letter in words.lower():
            bits = FONT.get(letter, 0)
            for i in range(15):
                if bits >> (14 - i) & 1:
                    for ox in range(size):
                        for oy in range(size):
                            self.dot(x + (i % 3) * size + ox, y + (i // 3) * size + oy, colour)
            x += 4 * size

    def png(self) -> bytes:
        rows = b"".join(
            b"\0" + bytes(self.pixels[3 * self.width * y : 3 * self.width * (y + 1)]) for y in range(self.height)
        )

        def chunk(kind: bytes, data: bytes) -> bytes:
            return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))

        header = struct.pack(">IIBBBBB", self.width, self.height, 8, 2, 0, 0, 0)
        return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b"")


def draw(joints: dict[str, tuple[float, float, float]], title: str, words: list[tuple[str, bool]], ground=None) -> bytes:
    """joints by name in metres (X right, Y forward, Z up); words: (line, is it wrong)."""
    picture = Picture(WIDTH, HEIGHT)
    used = [joints[n] for names, _, _ in CHAINS for n in names if n in joints]
    used += [joints[n] for pair in GRIPS for n in pair if n in joints]
    low, high = min(p[2] for p in used), max(p[2] for p in used)
    middle = [(min(p[i] for p in used) + max(p[i] for p in used)) / 2 for i in range(3)]
    reach = max(high - low, *(max(p[i] for p in used) - min(p[i] for p in used) for i in (0, 1)), 1.0) + 0.3
    scale = min(WIDTH / 3, HEIGHT - 190) / reach
    # side (forward to the right), front (its right on our left), above (forward up)
    views = (
        ("side", lambda p: (p[1] - middle[1], p[2] - middle[2], p[0])),
        ("front", lambda p: (middle[0] - p[0], p[2] - middle[2], p[1])),
        ("above", lambda p: (p[0] - middle[0], p[1] - middle[1], p[2])),
    )
    for i, (name, view) in enumerate(views):
        cx, cy = WIDTH / 6 + i * WIDTH / 3, 60 + (HEIGHT - 190) / 2

        def place(p):
            u, v, depth = view(p)
            return (cx + u * scale, cy - v * scale), depth * scale

        picture.near.clear()
        if ground is not None and name != "above":
            y = int(place((middle[0], middle[1], ground))[0][1])
            for x in range(int(cx - WIDTH / 6 + 12), int(cx + WIDTH / 6 - 12)):
                picture.dot(x, y, FAINT)
        picture.text(int(cx - 6 * len(name)), 40, name, FAINT)
        for names, radius, colour in CHAINS:
            chain = [n for n in names if n in joints]
            for a, b in zip(chain, chain[1:]):
                (pa, da), (pb, db) = place(joints[a]), place(joints[b])
                picture.capsule(pa, pb, radius * scale, colour, (da, db))
        if "Head" in joints:
            x, y, z = joints["Head"]
            p, d = place((x, y, z + 0.08))
            picture.capsule(p, p, 0.105 * scale, BODY, (d, d))
        for bone, hand in GRIPS:
            if bone in joints and hand in joints:
                a, b = place(joints[hand])[0], place(joints[bone])[0]
                picture.capsule(a, b, 1.5, TOOL)
                picture.capsule(b, b, 6, TOOL)
                picture.capsule(a, a, 4, INK)
    picture.text(16, 12, title)
    for i, (line, wrong) in enumerate(words):
        picture.text(16, HEIGHT - 110 + 24 * i, line, WARN if wrong else INK)
    return picture.png()


def measure(joints: dict, grip: float, ground=None) -> list[tuple[str, bool]]:
    words = []
    for bone, hand in GRIPS:
        if bone in joints and hand in joints:
            d = math.dist(joints[bone], joints[hand])
            words.append((f"{bone} {100 * d:.0f} cm from {hand}", d > grip))
    if ground is not None:
        for foot in ("LeftToeBase", "RightToeBase"):
            if foot in joints:
                words.append((f"{foot} {100 * (joints[foot][2] - ground):.0f} cm over the ground", False))
    return words


def main() -> int:
    import anims
    import rdar

    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("anims")
    parser.add_argument("clip")
    parser.add_argument("seconds", nargs="?", type=float, default=0.0)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--rig")
    parser.add_argument("--ground", type=float)
    parser.add_argument("--grip", type=float, default=0.15)
    parser.add_argument("--host", default=rdar.HOST)
    args = parser.parse_args()
    depot = rdar.Depot(args.host or None)
    animations = anims.read_anims(depot, args.anims, {args.clip})
    clip = animations.named(args.clip)
    if clip is None or not clip.keys:
        sys.exit(f"{args.anims}: no {args.clip} it can read")
    rig = anims.read_rig(depot, args.rig or animations.rig)
    model = rig.model(clip.local(rig, args.seconds))
    joints = {name: model[i][0] for i, name in enumerate(rig.names)}
    words = measure(joints, args.grip, args.ground)
    title = f"{Path(args.anims.replace(chr(92), '/')).stem} {args.clip} {args.seconds:.2f} s"
    args.out.write_bytes(draw(joints, title, words, args.ground))
    for line, wrong in words:
        print(line + ("  <- further than a grip" if wrong else ""))
    return 1 if any(wrong for _, wrong in words) else 0


if __name__ == "__main__":
    sys.exit(main())
