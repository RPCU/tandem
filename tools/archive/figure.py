"""A pose drawn: the body of a clip as a figure of capsules, from the side, the
front and above, with what a player would notice measured beside it (the
weapon's bone against the hand that holds it, the feet's height).

    tools/archive/with-oodle.sh tools/archive/figure.py ANIMS CLIP [SECONDS] --out POSE.png
        [--rig RIG]   another rig than the set's own
        [--ground Z]  a floor line, the feet measured against it
        [--behind X,Y,Z]  a second body playing the same clip, that far right,
                      forward and up of the first: a passenger one seat back
        [--upright DEGREES]  its trunk turned up until its head is at most
                      that far ahead of its hips
        [--eyes X,Y,Z]  its eyes, from its head bone (right, forward, up); with
                      its view drawn, and what of the first body stands in it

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


def upright(joints: dict, degrees: float) -> dict:
    """All above the hips turned about them, back, until the head is at most
    `degrees` ahead (the legs stay): what pillion's rule does to the trunk."""
    hips, head = joints["Hips"], joints["Head"]
    turn = math.atan2(head[1] - hips[1], head[2] - hips[2]) - math.radians(degrees)
    if turn <= 0:
        return joints
    legs = {n for names, _, _ in CHAINS[3:] for n in names}
    c, s = math.cos(turn), math.sin(turn)
    out = {}
    for name, (x, y, z) in joints.items():
        y1, z1 = y - hips[1], z - hips[2]
        out[name] = (x, y, z) if name in legs else (x, hips[1] + c * y1 - s * z1, hips[2] + s * y1 + c * z1)
    return out


def hidden(eyes, ahead: dict, half: float) -> tuple[float, float]:
    """How much of the view (a round one, `half` radians each side, level and
    forward) the body ahead covers, and how near its nearest part is."""
    spheres = []
    for names, radius, _ in CHAINS:
        chain = [ahead[n] for n in names if n in ahead]
        for a, b in zip(chain, chain[1:]):
            spheres += [(tuple(p + (q - p) * i / 6 for p, q in zip(a, b)), radius) for i in range(7)]
    x, y, z = ahead["Head"]
    spheres.append(((x, y, z + 0.08), 0.12))
    nearest = min(math.dist(eyes, p) - r for p, r in spheres)
    seen = covered = 0
    for i in range(-20, 21):
        for j in range(-20, 21):
            a, b = i / 20 * half, j / 20 * half
            if math.hypot(a, b) > half:
                continue
            seen += 1
            way = (math.sin(a) * math.cos(b), math.cos(a) * math.cos(b), math.sin(b))
            for p, r in spheres:
                d = tuple(p[k] - eyes[k] for k in range(3))
                along = sum(d[k] * way[k] for k in range(3))
                if along > 0 and sum(d[k] ** 2 for k in range(3)) - along**2 < r * r:
                    covered += 1
                    break
    return covered / seen, nearest


def draw(
    joints: dict[str, tuple[float, float, float]],
    title: str,
    words: list[tuple[str, bool]],
    ground=None,
    second: dict | None = None,
    eyes=None,
    half: float = 0.7,
) -> bytes:
    """joints by name in metres (X right, Y forward, Z up); words: (line, is it
    wrong); second: another body, eyes: its view, `half` radians each side."""
    picture = Picture(WIDTH, HEIGHT)
    bodies = [joints] + ([second] if second else [])
    used = [body[n] for body in bodies for names, _, _ in CHAINS for n in names if n in body]
    used += [joints[n] for pair in GRIPS for n in pair if n in joints and not second]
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
        for body in bodies:
            for names, radius, colour in CHAINS:
                tint = tuple(c * 3 // 5 for c in colour) if second and body is joints else colour
                chain = [n for n in names if n in body]
                for a, b in zip(chain, chain[1:]):
                    (pa, da), (pb, db) = place(body[a]), place(body[b])
                    picture.capsule(pa, pb, radius * scale, tint, (da, db))
            if "Head" in body:
                x, y, z = body["Head"]
                p, d = place((x, y, z + 0.08))
                tint = tuple(c * 3 // 5 for c in BODY) if second and body is joints else BODY
                picture.capsule(p, p, 0.105 * scale, tint, (d, d))
        if eyes:
            at = place(eyes)[0]
            picture.capsule(at, at, 5, TOOL)
            for a, b in ((-half, 0), (half, 0), (0, -half), (0, half)):
                if (name == "side") == (b != 0) and name != "front":
                    way = (math.sin(a) * math.cos(b), math.cos(a) * math.cos(b), math.sin(b))
                    far = place(tuple(e + 1.2 * w for e, w in zip(eyes, way)))[0]
                    picture.capsule(at, far, 1, TOOL)
        if second:
            continue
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
    parser.add_argument("--behind", type=lambda t: tuple(map(float, t.split(","))))
    parser.add_argument("--upright", type=float)
    parser.add_argument("--eyes", type=lambda t: tuple(map(float, t.split(","))), default=(0.0, 0.10, 0.08))
    parser.add_argument("--view", type=float, default=80.0, help="the view's whole angle, degrees")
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
    if args.behind:
        second = {n: tuple(p + d for p, d in zip(at, args.behind)) for n, at in joints.items()}
        if args.upright is not None:
            second = upright(second, args.upright)
        eyes, half = tuple(h + e for h, e in zip(second["Head"], args.eyes)), math.radians(args.view / 2)
        share, near = hidden(eyes, joints, half)
        words = [
            (f"eyes {eyes[1] - joints['Hips'][1]:.2f} m ahead of the first hips, {eyes[2] - joints['Hips'][2]:.2f} m over them", False),
            (f"the body ahead hides {100 * share:.0f} of 100 parts of the view", share > 0.5),
            (f"its nearest part {100 * near:.0f} cm from the eyes", near < 0.1),
        ]
        args.out.write_bytes(draw(joints, title, words, args.ground, second, eyes, half))
    else:
        args.out.write_bytes(draw(joints, title, words, args.ground))
    for line, wrong in words:
        print(line + ("  <- further than a grip" if wrong else ""))
    return 1 if any(wrong for _, wrong in words) else 0


if __name__ == "__main__":
    sys.exit(main())
