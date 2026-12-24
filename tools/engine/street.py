"""A V on real ground, in the game's own PhysX, without the game
(docs/architecture/testing.md, "The engine outside the game").

    tools/engine.sh fall [--late MS] [--height M] [--fps N]
        a flat floor that comes MS after V: does it stand or fall through?
    tools/engine.sh fall --test
        where that turns, at 30, 60 and 120 fps (the known fault: a V put
        somewhere before its ground is streamed in)
    tools/engine.sh street X Y Z [--late MS] [--fps N]
        the world's own collision there (tools/archive/ground.py): where V
        ends up, and how far it walks each way
"""

import argparse
import math
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE.parent / "archive"))

from game import game_files  # noqa: E402
from physx import World  # noqa: E402

SIZE = 20.0
FLOOR = ([(-SIZE, -SIZE, 0), (SIZE, -SIZE, 0), (SIZE, SIZE, 0), (-SIZE, SIZE, 0)], [(0, 1, 2), (0, 2, 3)])


def drop(world: World, solids, at, late: float, fps: float, seconds: float = 3.0):
    """V at `at`, the solids there `late` seconds after. (feet, how far it had
    fallen when they came, whether it stands)."""
    walker, actors, t, fell = world.walker(*at), [], 0.0, 0.0
    stands = False
    while t < seconds:
        if not actors and t >= late:
            fell = at[2] - walker.feet()[2]
            actors = [world.ground(*solid) for solid in solids]
        stands = walker.fall(1 / fps)
        t += 1 / fps
        if stands and actors:
            break
    return walker, actors, fell, stands


def clear(world: World, walker, actors):
    for actor in actors:
        world.method(world.scene, 13, actor, 1)
    world.method(walker.at, 1)


def turning(world: World, fps: float) -> tuple[float, float]:
    """The latest floor that still holds V, and the first that does not, in
    seconds: every one before stands, every one after falls through."""
    held = lost = None
    for frame in range(int(fps)):
        walker, actors, _, stands = drop(world, [FLOOR], (0, 0, 0), frame / fps, fps)
        clear(world, walker, actors)
        if stands and lost is None:
            held = frame / fps
        elif stands:
            raise ValueError(f"{fps} fps: holds again at {frame / fps:.3f} s")
        elif lost is None:
            lost = frame / fps
    return held, lost


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--library", required=True, help=argparse.SUPPRESS)
    parser.add_argument("what", choices=["fall", "street"])
    parser.add_argument("at", nargs="*", type=float)
    parser.add_argument("--late", type=float, default=0.0)
    parser.add_argument("--height", type=float, default=0.0)
    parser.add_argument("--fps", type=float, default=60.0)
    parser.add_argument("--host", default=None)
    parser.add_argument("--test", action="store_true")
    args = parser.parse_args()
    folder = game_files() / "dll"
    if not (folder / "PhysX3_x64.dll").exists():
        print(f"engine: skipped: no local copy of the game's PhysX ({folder})", file=sys.stderr)
        return 3
    world = World(args.library, folder)

    if args.what == "fall" and args.test:
        failed = 0
        for fps in (30.0, 60.0, 120.0):
            held, lost = turning(world, fps)
            ok = 0.3 < held < lost < 0.45
            failed += not ok
            print(f"{'PASS' if ok else 'FAIL'} {fps:.0f} fps: a floor {1000 * held:.0f} ms late holds V "
                  f"({50 * 9.81 * held * held:.0f} cm fallen), one {1000 * lost:.0f} ms late does not")  # fmt: skip
        return 1 if failed else 0

    late = args.late / 1000
    if args.what == "fall":
        _, _, fell, stands = drop(world, [FLOOR], (0, 0, args.height), late, args.fps)
        print(f"the floor came after {100 * fell:.0f} cm of falling: V {'stands on it' if stands else 'fell through'}")
        return 0

    import ground
    import rdar

    if len(args.at) != 3:
        parser.error("street X Y Z")
    x, y, z = args.at
    collision = ground.Collision(args.host or rdar.HOST)
    solids = [(s.points, s.triangles) for s in collision.near(x, y, 8.0) if s.triangles and s.preset in ground.HOLDING]
    print(f"{len(solids)} pieces of the world, {sum(len(t) for _, t in solids)} triangles")
    walker, _, fell, stands = drop(world, solids, (x, y, z), late, args.fps)
    feet = walker.feet()
    print(f"V {'stands' if stands else 'fell through'} at {feet[0]:.3f} {feet[1]:.3f} {feet[2]:.3f}"
          + (f", the ground {args.late:.0f} ms late ({100 * fell:.0f} cm fallen)" if late else ""))  # fmt: skip
    if not stands:
        return 1
    for way in range(0, 360, 45):  # 0: north (+Y), 90: west, as the game's yaw
        walker.put(*feet)
        dx, dy = -math.sin(math.radians(way)) * 1.5 / 60, math.cos(math.radians(way)) * 1.5 / 60
        for _ in range(160):  # 4 m at a walk
            walker.speed -= 9.81 / 60
            if walker.move(dx, dy, walker.speed / 60, 1 / 60) & 4:
                walker.speed = 0.0
        end = walker.feet()
        print(f"  yaw {way:3}: {math.hypot(end[0] - feet[0], end[1] - feet[1]):.2f} m of 4, to {end[2] - feet[2]:+.2f} m")
    return 0


if __name__ == "__main__":
    sys.exit(main())
