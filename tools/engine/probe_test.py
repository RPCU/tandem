"""What the game's VM does where a stand-in has to guess (tools/engine.sh vm
test): the known fault of research §13.453 first, then values measured here,
then the open questions, printed. Exit 1 when a known one comes out otherwise."""

import argparse
import sys

from vm import Typed


def natives(game: Typed):
    """The probe's own natives, taking their arguments as RedLib does."""

    def reference(regs):
        frame, out = regs[1], regs[2]
        value = game.take_ref(frame, "EntityID")
        game.taken(frame)
        if out:
            game.write(out, value.ljust(8, b"\0"))

    def value(size):
        def native(regs):
            frame, out = regs[1], regs[2]
            data = game.take(frame, size)
            game.taken(frame)
            if out:
                game.write(out, data.ljust(8, b"\0"))

        return native

    game.native("ProbeRef;script_ref<EntityID>", reference)
    game.native("ProbeValue;EntityID", value(8))
    game.native("ProbeId;Uint32", value(4))


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--library", required=True)
    parser.add_argument("--bundle", required=True)
    args = parser.parse_args()
    game = Typed(args.library)
    natives(game)
    if not game.load_scripts(args.bundle):
        print("FAIL the game's loader refused the probe")
        return 1

    def ask(name: str, *values: str) -> str:
        pairs = [(kind, game.bytes_of(kind, words)) for kind, words in (v.split(":", 1) for v in values)]
        try:
            return game.answer(game.function(name), pairs)
        except Exception as e:  # an answer too: what the engine does not survive
            return f"FAULT {str(e).splitlines()[0]}"

    failed = 0

    def known(what: str, got: str, right):
        nonlocal failed
        ok = right(got) if callable(right) else got == right
        failed += not ok
        print(f"{'PASS' if ok else 'FAIL'} {what}: {got}")

    known("a local given to a script_ref is read", ask("ProbeRefLocal", "Uint32:10299167"), "10299167")
    known("a temporary by value is read", ask("ProbeValueTemporary", "Uint32:10299167"), "10299167")
    known("a temporary given to a script_ref is not (§13.453)", ask("ProbeRefTemporary", "Uint32:10299167"),
          lambda got: got != "10299167")
    for v, right in (("2.6", "2"), ("-2.6", "-2"), ("3000000000", "-2147483648"), ("nan", "-2147483648")):
        known(f"RoundF({v})", ask("RoundF", f"Float:{v}"), right)
    print("-- open questions")
    for name in ("ProbeSizeOfCall", "ProbeIndexOfCall", "ProbeContainsOfCall", "ProbeFieldOfCall", "ProbeStringOfCall",
                 "ProbeNullInt", "ProbeNullStruct", "ProbeNullRef", "ProbeNullField", "ProbeStrings", "ProbeArrays"):
        print(f"{name}: {ask(name)}")
    print("ProbeRefTwo:", ask("ProbeRefTwo", "Uint32:42"))
    for turn in ("first", "after dirty slots"):
        for name in ("Int", "Float", "Bool", "Vector", "Record", "Id", "Name"):
            if turn != "first":
                ask("ProbeDirty", "Int32:3")
                ask("ProbeDirtyAll")
            print(f"bare {name}, {turn}: {ask('ProbeBare' + name)}")
    print("bare in a loop:", ask("ProbeBareLoop", "Int32:5"))
    for a, b in ((7, -2), (-7, 2), (7, 0)):
        print(f"{a} / {b}: {ask('ProbeDivide', f'Int32:{a}', f'Int32:{b}')}, "
              f"%: {ask('ProbeModulo', f'Int32:{a}', f'Int32:{b}')}")
    print("text:", ask("ProbeText", "Float:0.1", "Bool:true", "Double:0.1"))
    for angles in ((10, 20, 30), (0, 89.99, 30), (0, 90, 30), (0, 0, 90), (0, 45, 0), (45, 0, 0)):
        print(f"angles {angles}:", ask("ProbeAngles", *(f"Float:{a}" for a in angles)))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
