"""Stand-ins for the natives a modded bundle asks of plugins that are not here
(Codeware's, ours): the bundle's own declarations, read in the engine's memory
as its loader is about to check them, become empty native classes and functions.
A stub reads its arguments as the VM gives them, then says what `answers` says,
else its type's empty value; `asked` counts what was called.

What Codeware does in the game at the same place is done here too: a native
class's abstractness and base are taken from the engine, and a resource, curve
or bit field declared as Codeware's wrapper is accepted (the loader's words on
those are TOLERATED). Layouts: Codeware's Red/ScriptBundle.hpp (MIT)."""

from __future__ import annotations

import collections
import ctypes as C
import re
import struct

from engine import fnv1a64
from vm import Typed

TOLERATED = re.compile(
    r"Imported property|has base class .* that was not declared|was not marked as abstract"
    r"|has to be declared in scripts as|has declared base class|Validation failed for"
)
VALIDATE = 898639042


class Stubbed(Typed):
    def __init__(self, library, log=print):
        self.asked: collections.Counter = collections.Counter()
        self.answers: dict = {}  # "Class.Method" or "Function" -> fn(game, args) -> bytes or None
        self.made: collections.Counter = collections.Counter()
        self.complaints: collections.Counter = collections.Counter()
        super().__init__(library, self.listen)
        self.say = log
        self.async_id = 900_000
        self.tracing = None  # a function: every native asked, in words
        self.stubbed: set[int] = set()  # the natives made here
        self.light: set[int] = set()  # what lighten() did
        self.classes_made: set[int] = set()  # and the classes, by name

    def listen(self, line: str):
        kind = re.sub(r"'[^']*'", "X", line)
        self.complaints[kind] += 1
        if not TOLERATED.search(line):
            self.say(line)

    # memory

    def patch(self, va: int, data: bytes) -> bytes:
        """Writes over code in this process's own copy; what was there."""
        page = va & ~0xFFF
        libc = C.CDLL(None)
        size = va + len(data) - page
        libc.mprotect(C.c_void_p(page), C.c_size_t(size), 7)
        before = self.read(va, len(data))
        self.write(va, data)
        libc.mprotect(C.c_void_p(page), C.c_size_t(size), 5)
        return before

    def entries(self, at: int) -> list[int]:
        data, size = self.u64(at), self.u32(at + 12)
        return [self.u64(data + 8 * i) for i in range(size)]

    def push(self, at: int, value: int):
        """Onto an engine array of pointers. Ours has room to spare and an
        allocator that never frees: the engine must not grow or release it."""
        data, capacity, size = self.u64(at), self.u32(at + 8), self.u32(at + 12)
        if capacity < 4096:
            room = self.buffer(8 * 4097)
            self.write(room, self.read(data, 8 * size) if size else b"")
            self.write(room + 8 * 4096, struct.pack("<Q", self.never_freed()))
            self.write(at, struct.pack("<QI", room, 4096))
            data = room
        self.write(data + 8 * size, struct.pack("<Q", value))
        self.write(at + 12, struct.pack("<I", size + 1))

    def never_freed(self) -> int:
        if not hasattr(self, "_allocator"):
            nothing = self.callback(lambda regs: 0)
            self._allocator = self.buffer(8 * 16)
            for i in range(16):
                self.write(self._allocator + 8 * i, struct.pack("<Q", nothing))
        return self._allocator

    # declaring

    def load_scripts(self, bundle) -> bool:
        validate = self.at[VALIDATE]
        jump = b"\x48\xb8" + struct.pack("<Q", self.callback(lambda r: self.validate(r))) + b"\xff\xe0"
        self._validate = (validate, self.patch(validate, jump), jump)
        return super().load_scripts(bundle)

    def validate(self, regs) -> int:
        checker, bundle, report = regs[0], regs[1], regs[2]
        self.declare(bundle)
        va, original, jump = self._validate
        self.patch(va, original)
        self.call(va, checker, bundle, report)  # its words, through listen
        self.patch(va, jump)
        return 1

    def declare(self, bundle: int):
        self._bodies: dict = {}
        self._construct_empty = self.u64(self.u64(self.empty_class()) + 0xD8)
        native = lambda f: self.u32(f + 0xF8) >> 4 & 1  # noqa: E731
        classes = [c for c in self.entries(bundle + 0xD8) if self.u8(c + 0xD1) & 1]
        self.definitions = {self.u64(c + 8): c for c in classes}
        for c in classes:
            fresh = not self.known(self.u64(c + 8))
            owner = self.native_class(self.u64(c + 8))
            if not fresh:
                have = {self.u64(p + 8) for p in self.entries(owner + 0x28)}
                for p in self.entries(c + 0x50):
                    if self.u16(p + 0x50) & 1 and self.u64(p + 8) not in have:
                        self.property(owner, p, 0x40)  # declared, not placed: no engine object is here
            have = {self.u64(f + 8) for at in (0x48, 0x58) for f in self.entries(owner + at)}
            for f in self.entries(c + 0x90):
                if native(f) and self.u64(f + 8) not in have:
                    self.method(owner, f, self.words(self.u64(c + 8)))
        have = self.functions()
        for f in self.entries(bundle + 0xA8):
            if native(f) and self.u64(f + 8) not in have:
                made = {}
                made["at"] = self.native(self.words(self.u64(f + 8)), self.stub(self.words(self.u64(f + 0x50)), made))
                self.made["function"] += 1
                self.stubbed.add(made["at"])

    def known(self, name: int) -> int:
        return self.virtual(self.rtti, 0x10, name) or self.virtual(self.rtti, 0x108, name)

    def native_class(self, name: int) -> int:
        """The engine's class of that name; an empty one of ours, its base first."""
        if found := self.known(name):
            return found
        definition = self.definitions[name]
        base = self.u64(definition + 0x48)
        parent = self.native_class(self.u64(base + 8)) if base else 0
        # An empty class of the engine's lends its maps, arrays and methods.
        like = self.empty_class()
        cls = self.buffer(0x2D0)
        self.write(cls, self.read(like, 0x2D0))
        self.write(cls + 0x10, struct.pack("<QQ", parent, name))
        flags = self.u8(definition + 0xD1)
        self.write(cls + 0x70, struct.pack("<I", 2 | (flags >> 2 & 1)))  # native, abstract as declared
        size = self.u32(parent + 0x68) if parent else 0
        fields = []
        self.async_id += 1
        self.virtual(self.rtti, 0x80, cls, self.async_id)  # known by name before its fields: they may name it
        for p in self.entries(definition + 0x50):
            if not self.u16(p + 0x50) & 1:
                continue  # a script's own field in a native class: the loader adds it
            kind = self.field_type(p)
            wide, align = self.virtual(kind, 0x10) & 0xFFFFFFFF, max(1, self.virtual(kind, 0x18) & 0xFFFFFFFF)
            size = (size + align - 1) // align * align
            self.property(cls, p, size)
            fields.append((kind, size))
            size += wide
        size = max(1, (size + 15) & ~15)
        self.write(cls + 0x68, struct.pack("<I", size))
        self.write(cls + 0x74, struct.pack("<I", 16))
        self.write(cls, struct.pack("<Q", self.life(like, cls, parent, fields, size)))
        self.made["class"] += 1
        self.classes_made.add(name)
        return cls

    def empty_class(self) -> int:
        if not hasattr(self, "_empty"):
            scriptable = self.cls("IScriptable")
            for t in self.pairs(self.rtti + 0x10).values():
                if t and self.virtual(t, 0x20) & 0xFF == 2 and self.u64(t + 0x10) == scriptable:
                    empty = not any(self.u32(t + at + 12) for at in (0x28, 0x38, 0x48, 0x58))
                    if empty and self.u32(t + 0x70) & 3 == 2:
                        self._empty = t
                        break
            else:
                raise KeyError("no empty class of the engine's to copy")
        return self._empty

    def life(self, like: int, cls: int, parent: int, fields: list, size: int) -> int:
        """The class's virtual table: made, unmade and allocated by its base and fields."""
        table = self.buffer(8 * 40)
        self.write(table, self.read(self.u64(like), 8 * 40))

        scriptable = self.scriptable(cls)

        def construct(regs):
            at = regs[1]
            self.write(at, bytes(size))
            if parent and self.u64(self.u64(parent) + 0xD8) != self.u64(self.u64(like) + 0xD8):
                self.virtual(parent, 0xD8, at)
            if scriptable:
                self.embody(at, cls)
            for kind, offset in fields:
                self.virtual(kind, 0x38, at + offset)
            return 0

        def destruct(regs):
            at = regs[1]
            for kind, offset in fields:
                self.virtual(kind, 0x40, at + offset)
            if parent:
                self.virtual(parent, 0xE0, at)
            return 0

        # A struct is copied and compared by its fields (the lent class has none).
        def assign(regs):
            if parent:
                self.virtual(parent, 0x50, regs[1], regs[2])
            for kind, offset in fields:
                self.virtual(kind, 0x50, regs[1] + offset, regs[2] + offset)
            return 0

        def equal(regs):
            return all(self.virtual(kind, 0x48, regs[1] + offset, regs[2] + offset, 0) & 0xFF for kind, offset in fields)

        copied = () if scriptable else ((0x48, equal), (0x50, assign), (0x58, assign))
        for slot, fn in ((0xD8, construct), (0xE0, destruct), *copied):
            self.write(table + slot, struct.pack("<Q", self.callback(fn)))
        return table

    def scriptable(self, cls: int) -> bool:
        base = self.cls("IScriptable")
        while cls and cls != base:
            cls = self.u64(cls + 0x10)
        return bool(cls)

    def embody(self, at: int, cls: int):
        """An object of a class of ours needs an engine object's methods: an
        empty class's when its base is abstract; the first of them, which says
        its native class, is ours."""
        if not self.u64(at):
            self.call(self._construct_empty, self.empty_class(), at)
        table = self.u64(at)
        if (table, cls) not in self._bodies:
            room = self.buffer(8 * 96)
            self.write(room, self.read(table, 8 * 96))
            self.write(room, struct.pack("<Q", self.callback(lambda regs: cls)))
            self._bodies[table, cls] = room
        self.write(at, struct.pack("<Q", self._bodies[table, cls]))

    def create(self, cls: int) -> int:
        """An object; of an abstract class too (a blackboard): zeros with an
        empty class's methods, kept for good."""
        if made := super().create(cls) if cls else 0:
            return made
        at = self.buffer((self.u32(cls + 0x68) if cls else 0) + 0x100)
        self.embody(at, cls or self.empty_class())
        self.write(at + 0x30, struct.pack("<Q", cls or self.empty_class()))
        return at

    def lighten(self, cls: int):
        """A native class whose own constructor wants the running game (an
        entity's components, a system's threads): its objects are zeros with an
        empty class's methods. For what a test's fake stands on."""
        table = self.u64(cls)
        size = self.u32(cls + 0x68)
        room = self.buffer(8 * 40)
        self.write(room, self.read(table, 8 * 40))

        def construct(regs):
            self.write(regs[1], bytes(size))
            self.embody(regs[1], cls)
            return 0

        for slot, fn in ((0xD8, construct), (0xE0, lambda regs: 0)):
            self.write(room + slot, struct.pack("<Q", self.callback(fn)))
        self.write(cls, struct.pack("<Q", room))
        self.light.add(cls)

    def field_type(self, p: int) -> int:
        name = self.u64(self.u64(p + 0xB8) + 8)
        if t := self.virtual(self.rtti, 0, name):
            return t
        inner = self.words(name).rsplit(":", 1)[-1]
        if fnv1a64(inner) in self.definitions:
            self.native_class(fnv1a64(inner))
        if t := self.virtual(self.rtti, 0, name) or self.known(name):
            return t
        return self.type("Uint64")  # an enumeration of the scripts', a wrapper: room for it

    def property(self, owner: int, p: int, offset: int):
        made = self.buffer(0x30)
        self.write(made, struct.pack("<QQQQQQ", self.field_type(p), self.u64(p + 8), 0, owner, offset, 1 << 18))
        self.push(owner + 0x28, made)
        self.made["property"] += 1

    def method(self, owner: int, f: int, named: str):
        static = self.u32(f + 0xF8) & 1
        short = self.words(self.u64(f + 0x50))
        at = self.buffer(0x100)
        made = {"at": at}
        # One of the engine's own, untouched before the bundle binds, lends its form.
        table = 0x58 if static else 0x48
        like = next(m for m in self.entries(self.cls("Vector4" if static else "IScriptable") + table)
                    if self.u32(m + 0xA8) & 1 and not self.u32(m + 0x34))  # fmt: skip
        self.write(at, self.read(like, 0x100))
        self.write(at + 8, struct.pack("<QQ", self.u64(f + 8), self.u64(f + 0x50)))
        name = f"{named}.{short}"  # as the scripts name the class, not the engine
        self.write(at + 0xF0, struct.pack("<QI", owner, self.static(self.stub(name, made)) if static else self.handler(self.stub(name, made))))
        self.push(owner + (0x58 if static else 0x48), made["at"])
        self.made["method"] += 1
        self.stubbed.add(at)

    def arguments(self, frame: int, function: int) -> tuple[list[bytes], list]:
        """A native's arguments, and where each `out` one is to be written."""
        args, places = [], []
        for i, p in enumerate(self.entries(function + 0x28)):
            kind = self.u64(p)
            size = self.virtual(kind, 0x10) & 0xFFFFFFFF
            place = 0
            if self.u64(p + 0x28) >> 9 & 1:
                place, value = self.take_place(frame, size)
            elif i == 0 and self.of_struct(function, kind):
                value = self.take_self(frame, self.u64(kind + 0x10))
            elif self.virtual(kind, 0x20) & 0xFF == 15:
                inner = self.u64(kind + 0x10)
                value = self.take_ref(frame, self.name_of(inner), self.virtual(inner, 0x10) & 0xFFFFFFFF)
                place = self.ref_place
            else:
                value = self.take(frame, size)
            args.append(value)
            places.append(place)
        return args, places

    def trace(self, name: str, function: int, args: list, answer, how: str = ""):
        """With self.tracing: what was asked and what it was told, in words."""
        if not self.tracing:
            return

        def words(kind, raw):
            if not isinstance(raw, bytes):
                return "-"
            if self.virtual(kind, 0x20) & 0xFF == 15:
                kind = self.u64(kind + 0x10)
            at = self.buffer(max(len(raw), 0x40) + 16)
            self.write(at, raw)
            return self.show(kind, at)[:160]

        kinds = [self.u64(p) for p in self.entries(function + 0x28)]
        said = ", ".join(words(k, a) for k, a in zip(kinds, args))
        returns = self.u64(function + 0x18)
        told = words(self.u64(returns), answer) if returns and answer is not None else "its empty value" if returns else ""
        outs = [words(k, a) for k, a in zip(kinds, self.after or []) if a is not None]
        self.tracing(f"{name}({said}){how} -> {told}" + (f" out {', '.join(outs)}" if outs else ""))

    def give_back(self, places: list):
        """What an answer left in its `out` arguments (self.after)."""
        for place, value in zip(places, self.after or ()):
            if place and value is not None:
                self.write(place, value)
        self.after = None

    def of_struct(self, function: int, kind: int) -> bool:
        """A struct's own method: a static native whose first argument is a
        script_ref to the struct it belongs to (`EntityID.ToHash`)."""
        return (
            self.u32(function + 0xA8) >> 1 & 1 == 1
            and self.virtual(kind, 0x20) & 0xFF == 15
            and self.u64(function + 0xF0) == self.u64(kind + 0x10)
        )

    def take_self(self, frame: int, kind: int) -> bytes:
        """RedLib's ExtractArg for such a self: a temporary's value stands in a
        place of the engine's allocator, given back before the method's body
        runs (its holder dies with ExtractArg); the body reads what is left."""
        size, align = self.virtual(kind, 0x10) & 0xFFFFFFFF, max(8, self.virtual(kind, 0x18) & 0xFFFFFFFF)
        ref = self.buffer(0x28)
        temporary = self.u16(frame + 0x60) >> self.u8(frame + 0x62) & 1
        allocator = self.virtual(kind, 0xB8)
        if temporary:
            place = self.buffer(16)
            self.virtual(allocator, 0x08, place, size, align)
            self.virtual(kind, 0x38, self.u64(place))
            self.write(ref + 0x10, struct.pack("<QQ", kind, self.u64(place)))
        self._operand(frame, ref, ref)
        at = self.u64(ref + 0x18)
        if temporary:
            self.virtual(kind, 0x40, at)
            self.virtual(allocator, 0x20, place)
        return self.read(at, size) if at else b""

    def stub(self, name: str, made: dict):
        """A native's body: every argument taken, then the answer."""

        def native(regs):
            frame, out = regs[1], regs[2]
            self.asked[name] += 1
            args, places = self.arguments(frame, made["at"])
            self.taken(frame)
            returns = self.u64(made["at"] + 0x18)
            self.after = None
            answer = self.answers[name](self, args) if name in self.answers else None
            self.trace(name, made["at"], args, answer)
            self.give_back(places)
            if out and returns and answer is not None:
                kind = self.u64(returns)
                size = self.virtual(kind, 0x10) & 0xFFFFFFFF
                self.write(out, answer[:size].ljust(size, b"\0"))
            return 0

        return native
