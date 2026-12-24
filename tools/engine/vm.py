"""Runs script functions in the game's own VM, outside the game
(docs/architecture/testing.md, "The engine outside the game").

    tools/engine.sh vm list [WORD]              global functions with WORD in their name
    tools/engine.sh vm call NAME [TYPE:VALUE…]  e.g. call RoundF Float:2.6
        [--scripts DIR]  our own .reds compiled over the game's bundle first
        [--in CLASS]     a static function of that class

NAME: the full name (`Cast;Float;Int32`) or a short one only one function has.
Exit 3: the local copies of the game's files are absent."""

import argparse
import struct
import sys

from engine import Fault
from game import Game

NUMBERS = {"Int8": "b", "Uint8": "B", "Int16": "h", "Uint16": "H", "Int32": "i", "Uint32": "I", "Int64": "q",
           "Uint64": "Q", "Float": "f", "Double": "d", "Bool": "?"}  # fmt: skip


class Typed(Game):
    """Values by their type: words in, words out."""

    def bytes_of(self, kind: str, words: str) -> bytes:
        if kind in NUMBERS:
            value = words == "true" if kind == "Bool" else float(words) if kind in ("Float", "Double") else int(words, 0)
            return struct.pack("<" + NUMBERS[kind], value)
        if kind == "CName":
            return struct.pack("<Q", self.cname(words))
        if kind in ("EntityID", "TweakDBID"):
            return struct.pack("<Q", int(words, 0))
        if kind == "String":
            return self.read(self.string(words), 0x20)
        raise KeyError(f"no way to write a {kind} here")

    def name_of(self, t: int) -> str:
        return self.words(self.type_name(t))

    def type_name(self, t: int) -> int:
        out = self.buffer(16)
        self.virtual(t, 8, out)
        return self.u64(out)

    def words(self, name: int) -> str:
        """A name's text, from the engine's pool."""
        at = self.buffer(8)
        self.write(at, struct.pack("<Q", name))
        text = self.call(self.at[1759447004], at)
        return self.cstr(text) if text else f"#{name:016x}"

    def show(self, t: int, at: int) -> str:
        kind = self.name_of(t)
        if kind in NUMBERS:
            letter = NUMBERS[kind]
            value = struct.unpack("<" + letter, self.read(at, struct.calcsize(letter)))[0]
            return f"{value:.9g}" if letter in "fd" else str(value).lower() if letter == "?" else str(value)
        if kind == "CName":
            return f'n"{self.words(self.u64(at))}"'
        if kind == "String":
            return repr(self.text(at))
        if kind.startswith("array:"):
            inner, size = self.u64(t + 0x10), self.u32(at + 12)
            step = self.virtual(inner, 0x10) & 0xFFFFFFFF
            return "[" + ", ".join(self.show(inner, self.u64(at) + step * i) for i in range(min(size, 40))) + "]"
        if self.virtual(t, 0x20) & 0xFF == 2:  # a class
            fields = []
            for table in (0x28,):
                for i in range(self.u32(t + table + 12)):
                    p = self.u64(self.u64(t + table) + 8 * i)
                    fields.append(f"{self.words(self.u64(p + 8))} {self.show(self.u64(p), at + self.u32(p + 0x20))}")
            if fields:
                return f"{kind} {{{', '.join(fields)}}}"
        size = self.virtual(t, 0x10) & 0xFFFFFFFF
        return f"{kind} {self.read(at, min(size, 64)).hex()}"

    def answer(self, function: int, args=()) -> str:
        """Runs it: what it returned, in words."""
        returns = self.u64(function + 0x18)
        data = self.run(function, args, out=4096)
        if not returns:
            return "nothing"
        at = self.buffer(4096)
        self.write(at, data)
        return self.show(self.u64(returns), at)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--library", required=True, help=argparse.SUPPRESS)
    parser.add_argument("--bundle", required=True, help=argparse.SUPPRESS)
    parser.add_argument("what", choices=["list", "call"])
    parser.add_argument("name", nargs="?", default="")
    parser.add_argument("args", nargs="*")
    parser.add_argument("--in", dest="owner")
    args = parser.parse_args()
    game = Typed(args.library)
    if not game.load_scripts(args.bundle):
        print("engine: the game's loader refused the bundle (its words above)", file=sys.stderr)
        return 1
    if args.what == "list":
        names = sorted(game.words(name) for name in game.functions(game.cls(args.owner) if args.owner else None))
        print("\n".join(n for n in names if args.name.lower() in n.lower()))
        return 0
    try:
        values = [(kind, game.bytes_of(kind, words)) for kind, words in (a.split(":", 1) for a in args.args)]
        print(game.answer(game.function(args.name, args.owner), values))
    except (Fault, KeyError, ValueError) as e:
        print(f"engine: {e}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
