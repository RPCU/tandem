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
            parts = blocks(path.read_bytes())
        except (ValueError, IndexError, struct.error) as why:
            print(f"{path}: not read whole: {why}")
            return 2
        whole = b"".join(parts)
        print(f"{path}: {len(parts)} blocks, {len(whole)} bytes")
        for name in args.name:
            text, hashed = count(whole, name)
            print(f"  {name}: {text} as text, {hashed} as its hash")
    return 0


if __name__ == "__main__":
    sys.exit(main())
