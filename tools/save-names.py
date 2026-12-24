#!/usr/bin/env python3
"""How often a name is in a save of the game: that something of ours is not.

    tools/save-names.py SAV.DAT [SAV.DAT…] --name seat_back_left [--name …]

A save (sav.dat) keeps its data in LZ4 blocks, each behind `4ZLX` and its
unpacked size. Every block is unpacked and searched for each name as text
and as the 8 bytes of its hash (FNV-1a 64, as the game keeps a CName).
Counts are for comparing two saves of one place, with and without the thing
asked about: the game's own data may hold the same name (a car's back seat).
Refused (exit 2): a file with no block, or a block that does not unpack to
its size, for a count of a part would read as proof. It only reads.

--mounts: a slot's name apart by who sits there. The game keeps every mount
of the moment (`MountingStorage`: child, vehicle, slot), the street's
passengers too, whose bodies are in no save. At a load it drops each whose
child or vehicle is a throw-away id (kTransient and up) that the save does
not list as kept (`DynamicEntityIDSystem`): research vehicles.md §13.495. Those
dropped are said on a line of their own (`#`), the rest compared.

    tools/save-names.py --self-test
"""

import argparse
import struct
import sys
from pathlib import Path


def fnv1a64(text: str) -> int:
    h = 0xCBF29CE484222325
    for byte in text.encode():
        h = ((h ^ byte) * 0x100000001B3) & 0xFFFFFFFFFFFFFFFF
    return h


def unpack(data: bytes, at: int, size: int) -> bytes:
    """One LZ4 block of `size` bytes unpacked, from `at`."""
    out = bytearray()

    def length(first: int, at: int) -> tuple[int, int]:
        if first == 15:
            while True:
                more = data[at]
                at += 1
                first += more
                if more != 255:
                    break
        return first, at

    while len(out) < size:
        token = data[at]
        literals, at = length(token >> 4, at + 1)
        out += data[at : at + literals]
        at += literals
        if len(out) >= size:
            break
        (back,) = struct.unpack_from("<H", data, at)
        copied, at = length(token & 15, at + 2)
        copied += 4
        start = len(out) - back
        if back == 0 or start < 0:
            raise ValueError("a copy from before its block")
        if back >= copied:
            out += out[start : start + copied]
        else:
            for i in range(copied):
                out.append(out[start + i])
    if len(out) != size:
        raise ValueError(f"{len(out)} bytes for {size}")
    return bytes(out)


def blocks(data: bytes) -> list[bytes]:
    found, at = [], data.find(b"4ZLX")
    while at >= 0:
        (size,) = struct.unpack_from("<I", data, at + 4)
        if not 0 < size <= 1 << 24:
            raise ValueError(f"a block of {size} bytes at {at}")
        found.append(unpack(data, at + 8, size))
        at = data.find(b"4ZLX", at + 8)
    if not found:
        raise ValueError("no block (4ZLX): not a save this reads")
    return found


# Ids of bodies that live as long as their world; under it, the save's own.
kTransient = 10_000_000


def nodes(data: bytes) -> tuple[bytes, dict[str, bytes]]:
    """The save unpacked, and its named nodes' own bytes."""
    whole = b"".join(blocks(data))
    table, end = struct.unpack("<I4s", data[-8:])
    if end != b"ENOD" or data[table : table + 4] != b"EDON":
        raise ValueError("no table of nodes")
    (base,) = struct.unpack_from("<I", data, data.index(b"FZLC") + 8)

    def number(at: int) -> tuple[int, int]:
        first = data[at]
        value, shift, more, at = first & 0x3F, 6, first & 0x40, at + 1
        while more:
            value |= (data[at] & 0x7F) << shift
            shift, more, at = shift + 7, data[at] & 0x80, at + 1
        return value, at

    found: dict[str, bytes] = {}
    many, at = number(table + 4)
    for _ in range(many):
        size, at = number(at)
        name = data[at : at + size].decode()
        _, _, offset, length = struct.unpack_from("<iiII", data, at + size)
        found[name] = whole[offset - base : offset - base + length]
        at += size + 16
    return whole, found


def mounts(found: dict[str, bytes]) -> list[tuple[int, int, int, bool]]:
    """Each mount: child, vehicle, slot's hash, whether it outlives a load."""
    ids, kept = found["DynamicEntityIDSystem"], found["MountingStorage"]
    (many,) = struct.unpack_from("<I", ids, 12)
    listed = set(struct.unpack_from(f"<{many}I", ids, 16))
    (many,) = struct.unpack_from("<I", kept, 4)
    if len(kept) != 8 + 24 * many:
        raise ValueError(f"{many} mounts in {len(kept)} bytes")
    all_ = struct.unpack_from(f"<{3 * many}Q", kept, 8)
    lasts = [i < kTransient or i in listed for i in all_[: 2 * many]]
    return [
        (all_[i], all_[many + i], all_[2 * many + i], lasts[i] and lasts[many + i])
        for i in range(many)
    ]


def count(whole: bytes, name: str) -> tuple[int, int]:
    return whole.count(name.encode()), whole.count(struct.pack("<Q", fnv1a64(name)))


def self_test() -> None:
    assert fnv1a64("") == 0xCBF29CE484222325 and fnv1a64("a") == 0xAF63DC4C8601EC8C
    # 5 literals, then 9 bytes copied from 5 back (over itself), then 3 more.
    block = bytes([0x55]) + b"seat_" + struct.pack("<H", 5) + bytes([0x30]) + b"end"
    want = b"seat_seat_seatend"
    assert unpack(block, 0, len(want)) == want
    save = b"head" + b"4ZLX" + struct.pack("<I", len(want)) + block
    assert count(b"".join(blocks(save)), "seat_") == (2, 0)
    # A save of two nodes: a kept passenger, one of the street's, one on the
    # kept vehicle whose body the save does not have, one it lists as kept.
    seat = fnv1a64("seat")
    child, parent = (9_000_002, 10_000_005, 10_000_006, 10_000_007), (9_000_001, 10_000_004)
    vehicle = (parent[0], parent[1], parent[0], parent[0])
    ids = struct.pack("<5I", 0, 10_000_009, 9_000_003, 1, child[3])
    sat = struct.pack("<II12Q", 1, 4, *child, *vehicle, *(seat,) * 4)
    whole = ids + sat
    packed = bytes([0xF0, *[255] * ((len(whole) - 15) // 255), (len(whole) - 15) % 255]) + whole
    head = b"FZLC" + struct.pack("<IIII", 1, 1000, len(packed), len(whole))
    body = head + b"4ZLX" + struct.pack("<I", len(whole)) + packed
    table = b"EDON" + bytes([2])
    for name, offset, size in (("DynamicEntityIDSystem", 0, len(ids)), ("MountingStorage", len(ids), len(sat))):
        table += bytes([len(name)]) + name.encode() + struct.pack("<iiII", 0, -1, 1000 + offset, size)
    unpacked, found = nodes(body + table + struct.pack("<I4s", len(body), b"ENOD"))
    assert unpacked == whole and [m[3] for m in mounts(found)] == [True, False, False, True]
    for bad in (b"no block here", save[:-6] + b"\0" * 2):
        try:
            blocks(bad)
        except (ValueError, IndexError, struct.error):
            continue
        raise AssertionError(bad)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("saves", nargs="*", type=Path)
    parser.add_argument("--name", action="append", default=[])
    parser.add_argument("--mounts", action="store_true")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    self_test()
    if args.self_test:
        print("save-names: ok")
        return 0
    if not args.saves or not args.name:
        parser.error("a save and a --name")
    for path in args.saves:
        try:
            data = path.read_bytes()
            parts = blocks(data)
            sat = mounts(nodes(data)[1]) if args.mounts else []
        except (ValueError, IndexError, KeyError, struct.error) as why:
            print(f"{path}: not read whole: {why}")
            return 2
        whole = b"".join(parts)
        print(f"{path}: {len(parts)} blocks, {len(whole)} bytes")
        for name in args.name:
            text, hashed = count(whole, name)
            if not args.mounts:
                print(f"  {name}: {text} as text, {hashed} as its hash")
                continue
            here = [m for m in sat if m[2] == fnv1a64(name)]
            last = sum(m[3] for m in here)
            print(
                f"  {name}: {text} as text, {hashed - len(here)} as its hash outside the mounts, "
                f"{last} mount(s) that outlive a load"
            )
            print(f"# {name}: {len(here) - last} mount(s) the game drops at a load")
    return 0


if __name__ == "__main__":
    sys.exit(main())
