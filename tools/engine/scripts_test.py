"""Our script tests (tests/scripts) in the game's own VM, a process of its own
for each: tools/engine.sh scripts [CLASS-PREFIX...]. The harness's natives
(TandemVm*) are answered here; a native with no body by the tests' own
VmStubs*.<Class>_<Method>, as in redscript-vm.

The scene is scene.py's and things.py's; a native they do not answer is the
engine's own, on objects no running game made: it may fault or find nothing.
scripts_test.known lists the tests that fail for that, none looked into yet;
it only shrinks. Exit 1 on a failed test that is not in it, or one in it that
passes."""

import argparse
import bisect
import os
import re
import signal
import struct
import sys
from pathlib import Path

from engine import Fault
from game import ROOT
from scene import Scene, record_id
from stubs import Stubbed


class Tested(Scene, Stubbed):
    def __init__(self, library, log):
        super().__init__(library, log)
        self.errors: list[str] = []
        self.ints: dict[str, int] = {}
        self.texts: dict[str, str] = {}
        self.objects: dict[str, bytes] = {}
        self.stands: dict[str, int] = {}  # "Class.Method" -> the test's static function

    def ready(self):
        say = self.errors.append
        text = lambda raw: self.text(self.keep_raw(raw))  # noqa: E731
        number = lambda raw: struct.unpack_from("<i", raw)[0]  # noqa: E731

        # The game writes 30.0 as "30.000000"; tests written against a stand-in
        # that wrote "30" are not wrong about anything else.
        plain = lambda w: re.sub(r"\d+\.\d{4,}", lambda m: f"{float(m[0]):.4g}", str(w))  # noqa: E731

        def equal(got, want, what):
            if got != want and plain(got) != plain(want):
                say(f"{what}: got {got!r}, expected {want!r}")

        def key(raw: bytes) -> str:  # a record named, as one known by its id
            word = text(raw)
            if word.startswith("record:") and not word.startswith("record:<"):
                return f"record:<TDBID:{record_id(word[7:]):x}>"
            return word

        self.answers |= {
            "TandemVmAssert": lambda g, a: None if a[0][0] else say(f"assert failed: {text(a[1])}"),
            "TandemVmEqualStr": lambda g, a: equal(text(a[0]), text(a[1]), text(a[2])),
            "TandemVmEqualInt": lambda g, a: equal(number(a[0]), number(a[1]), text(a[2])),
            "TandemVmSetInt": lambda g, a: self.ints.__setitem__(text(a[0]), number(a[1])),
            "TandemVmGetInt": lambda g, a: struct.pack("<i", self.ints.get(text(a[0]), 0)),
            "TandemVmSetStr": lambda g, a: self.texts.__setitem__(text(a[0]), text(a[1])),
            "TandemVmGetStr": lambda g, a: self.read(self.string(self.texts.get(text(a[0]), "")), 0x20),
            "TandemVmSet": lambda g, a: self.objects.__setitem__(key(a[0]), self.held(a[1])),
            "TandemVmGet": lambda g, a: self.named(key(a[0])),
        }
        for owner, name, f in self.statics("VmStubs"):
            if "_" in name:
                self.stands[name.replace("_", ".", 1)] = f
        # The records our scripts and tests name: what a log or a test compares.
        names = set()
        for folder in ("scripts/tandem", "tests/scripts"):
            for path in (ROOT / folder).glob("*.reds"):
                names |= set(re.findall(r'\bt"([^"]+)"', path.read_text()))
        self.records = {record_id(n): n for n in names}
        self.scene()
        for name, f in self.stands.items():
            self.answers[name] = self.stand(f)
            owner, _, short = name.partition(".")
            for native in self.natives_named(owner, short):
                if native not in self.stubbed:
                    self.replace(native, lambda this, a, stand=self.answers[name]: stand(self, a))

    def native_at(self, fault: str) -> str:
        """The game's native a fault was in: the last handler begun before one
        of its addresses, by name."""
        if not hasattr(self, "_handlers"):
            handlers = {}
            owners = [("", self.functions().values())]
            for key, t in self.pairs(self.rtti + 0x10).items():
                if t and self.virtual(t, 0x20) & 0xFF == 2:
                    owners.append((self.words(key) + ".", self.functions(t).values()))
            for owner, functions in owners:
                for f in functions:
                    flags = self.u32(f + 0xA8)
                    if not flags & 1:
                        continue
                    index = self.u32(f + (0xF0 if not owner else 0xF8))
                    table = self.name("Opcodes" if flags & 2 else "Natives")
                    if index < 0x8000:
                        handlers[self.u64(table + 8 * index)] = owner + self.words(self.u64(f + 0x10))
            self._handlers = sorted(handlers.items())
        addresses = [int(a, 16) for a in re.findall(r"\b14[0-9a-f]{7}\b", fault)]
        for a in addresses:
            i = bisect.bisect_right(self._handlers, (a, "\uffff")) - 1
            if i >= 0 and 0 <= a - self._handlers[i][0] < 0x600:
                return f"{self._handlers[i][1]}+{a - self._handlers[i][0]:#x}"
        return "?"

    def keep_raw(self, raw: bytes) -> int:
        at = self.buffer(0x20)
        self.write(at, raw)
        return at

    def stand(self, f: int):
        def answer(_, args):
            kinds = [self.u64(p) for p in self.entries(f + 0x28)]
            out = self.run_typed(f, list(zip(kinds, args)))
            return out if self.u64(f + 0x18) else None

        return answer

    def run_typed(self, f: int, pairs, this: int = 0) -> bytes:
        """run(), the arguments by their types' addresses."""
        self.type = lambda kind: kind
        try:
            return self.run(f, pairs, context=this, out=1024)
        finally:
            del self.type

    def classes(self, prefix: str) -> dict[str, int]:
        found = {}
        for key, t in self.pairs(self.rtti + 0x10).items():
            name = self.words(key)
            if t and name.startswith(prefix) and self.virtual(t, 0x20) & 0xFF == 2:
                found[name] = t
        return found

    def statics(self, prefix: str) -> list[tuple[str, str, int]]:
        """The static functions of the scripts' classes of that prefix: the
        engine keeps them among the global ones, as `Class::Name;Types`."""
        found = []
        for key, f in self.functions().items():
            owner, sign, name = self.words(key).partition("::")
            if sign and owner.startswith(prefix):
                found.append((owner, name.partition(";")[0], f))
        return sorted(found)


def one(game: Tested, function: int) -> str:
    """A test in a child process: its verdict in words."""
    read, write = os.pipe()
    words = os.memfd_create("words")  # what a process that dies says last
    child = os.fork()
    if child == 0:
        os.close(read)
        os.dup2(words, 2)
        signal.alarm(20)  # a script that never ends: its process does
        try:
            game.run(function)
            said = "; ".join(game.errors[:3]) or "ok"
        except Fault as e:
            said = f"FAULT in {game.native_at(str(e))}: " + str(e).replace("\n", " ")[:300]
        except BaseException as e:
            said = f"RUNNER {e!r}"[:400]
        missing = [n for n in game.asked if n not in game.answers]
        os.write(write, (said + ("\t" + ",".join(missing[:6]) if missing else "")).encode())
        os._exit(0)
    os.close(write)
    data = b""
    while chunk := os.read(read, 65536):
        data += chunk
    os.close(read)
    _, status = os.waitpid(child, 0)
    os.lseek(words, 0, os.SEEK_SET)
    last = os.read(words, 1 << 20).decode("utf-8", "replace").replace("\n", " ")[-900:]
    os.close(words)
    if not data and "signal" in last:
        return f"FAULT in an answer, {game.native_at(last)}: {last[last.rfind('signal') :][:300]}"
    return data.decode("utf-8", "replace") or ("LOOPS over 20 s" if status == signal.SIGALRM else f"DIED {status}")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--library", required=True)
    parser.add_argument("--bundle", required=True)
    parser.add_argument("prefix", nargs="*")
    args = parser.parse_args()
    game = Tested(args.library, print)
    if not game.load_scripts(args.bundle):
        print("FAIL the game's loader refused the bundle")
        return 1
    game.ready()
    game.native_at("")
    known = set((Path(__file__).parent / "scripts_test.known").read_text().split())
    passed = failed = expected = 0
    done = []
    for name, short, f in game.statics("TandemVmTest"):
        if args.prefix and not any(name.startswith(p) or name[12:].startswith(p) for p in args.prefix):
            continue
        if short.startswith("Test"):
            said, _, missing = one(game, f).partition("\t")
            test = f"{name}.{short}"
            if said != "ok" and test in known:
                expected += 1
                print(f"KNOWN {test}: {said}", flush=True)
                continue
            if said == "ok" and test in known:
                done.append(test)
            passed += said == "ok"
            failed += said != "ok"
            tail = f"  (no answer for {missing})" if missing and said != "ok" else ""
            print(f"{'PASS' if said == 'ok' else 'FAIL'} {name}.{short}" + ("" if said == "ok" else f": {said}{tail}"),
                  flush=True)  # fmt: skip
    for test in done:
        print(f"FAIL {test} passes now: take it out of tools/engine/scripts_test.known")
    failed += len(done)
    print(f"{'ok' if not failed else 'FAILED'}: {passed} passed, {failed} failed, {expected} known to fail here")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
