"""What the game's VM does where a stand-in has to guess (tools/engine.sh vm
test): the known fault of research §13.453 first, then values measured here,
then the open questions, printed. Exit 1 when a known one comes out otherwise."""

import argparse
import sys

from stubs import Stubbed


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--library", required=True)
    parser.add_argument("--bundle", required=True)
    args = parser.parse_args()
    game = Stubbed(args.library)
    same = lambda _, args: args[0].ljust(8, b"\0")  # what the argument read, as RedLib takes it  # noqa: E731
    game.answers = {"ProbeRef": same, "ProbeValue": same, "ProbeId": same, "EntityID.ProbeHash": same,
                    "ProbeNative.Id": same,
                    "ProbeNative.IdOf": lambda *_: (10299167).to_bytes(8, "little")}  # fmt: skip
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
    known("a script method's answer given to a script_ref is read", ask("ProbeRefTemporary", "Uint32:10299167"), "10299167")
    known("a native method's answer given to a script_ref is read", ask("ProbeRefNativeBare"), "10299167")
    known("the same in a loop", ask("ProbeRefNativeLoop"), "10299167")
    known("a local given to a struct's own method is read", ask("ProbeHashLocal"), "10299167")
    known("a call's answer given to it is not (§13.453)", ask("ProbeHashTemporary"), lambda got: got not in ("10299167", "0"))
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
    print(f"engine: the VM is {'as noted (research/engine/re.md §13.480)' if not failed else f'not as noted, {failed} time(s)'}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
