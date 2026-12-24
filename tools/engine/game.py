"""Boots the engine as far as a running script: constructors, type system,
script bundle; then calls script functions with values."""

import ctypes as C
import json
import re
import struct
from pathlib import Path

from engine import CACHE, Fault, Host, fnv1a64

ROOT = Path(__file__).resolve().parents[2]


def game_files() -> Path:
    """The 2.51 exe and address library, in this checkout or the main one."""
    import subprocess

    here = [ROOT]
    try:
        common = subprocess.run(["git", "-C", str(ROOT), "rev-parse", "--git-common-dir"],
                                capture_output=True, text=True, check=True).stdout.strip()
        here.append((ROOT / common).resolve().parent)
    except (OSError, subprocess.CalledProcessError):
        pass
    for root in here:
        at = root / ".cache" / "re" / "v2.51"
        if (at / "Cyberpunk2077.exe").exists() and (at / "cyberpunk2077_addresses.json").exists():
            return at
    raise FileNotFoundError("no .cache/re/v2.51/Cyberpunk2077.exe")


# By address-library hash (2.51's own value beside each).
HASH = {
    "RegisterModules": 2953513765,  # each module's simple types, pools, factories (wWinMain)
    "ClassType.CreateObject": 1518341917,
    "ITypeSystem.GetInstance": 1321733838,
    "String.String": 1924270126,
    "Function.InternalCall": 3791200470,
    "Function.CallNative": 3778157291,
    "FileManager.vtable": 1256392395,
    "FileManager": 3788966949,
    "LoadScripts": 4032175385,  # the loader's own load, said to a console
    "ScriptLoader": 1811291992,
    "ScriptLoader.Load": 488317325,
    "CStack.vtable": 882511585,
    "Allocator": 1610876887,  # what an empty array points at
    "Opcodes": 961751128,  # the VM's handler of each opcode
    "CName.Add": 10488987,
    "Natives": 1518151849,  # the VM's table of native handlers
    "Natives.next": 4107604748,  # and its next free place, less 0xff
    "class IScriptable": 3622441509,
}


BUILD = 0x6B0DCF48  # 2.51's link time
SCRIPT_REF = 15  # rtti::ERTTIType::ScriptReference


class Addresses:
    """hash -> address, from RED4ext's list, the few we ask for kept aside."""

    def __init__(self, files: Path, exe: "Host", base: int):
        self.files, self.base = files, base
        self.stamp = exe.u32(base + exe.u32(base + 0x3C) + 8)
        self.at = CACHE / "engine" / f"addresses-{self.stamp:08x}.json"
        self.known = json.loads(self.at.read_text()) if self.at.exists() else {}
        n = exe.u16(base + exe.u32(base + 0x3C) + 6)
        table = base + exe.u32(base + 0x3C) + 24 + exe.u16(base + exe.u32(base + 0x3C) + 20)
        self.sections = [exe.u32(table + 40 * i + 12) for i in range(n)]

    def __getitem__(self, h: int) -> int:
        if str(h) not in self.known:
            text = (self.files / "cyberpunk2077_addresses.json").read_text()
            for want in {h, *HASH.values()}:
                m = re.search(rf'"hash": ?"{want}".*?"offset": ?"(\d+):([0-9a-f]+)"', text)
                if m:
                    self.known[str(want)] = self.sections[int(m[1]) - 1] + int(m[2], 16)
            self.at.parent.mkdir(parents=True, exist_ok=True)
            self.at.write_text(json.dumps(self.known))
        if str(h) not in self.known:
            raise KeyError(f"hash {h} is not in the address library")
        return self.base + self.known[str(h)]


class Game(Host):
    def __init__(self, library, log=print):
        super().__init__(library)
        self.log = log
        self.files = game_files()
        self.base = self.map(self.files / "Cyberpunk2077.exe")
        self.at = Addresses(self.files, self, self.base)
        if self.at.stamp != BUILD:
            raise OSError(f"the exe is another build ({self.at.stamp:#x}): the layouts here are 2.51's")
        self.start()

    def name(self, h: str) -> int:
        return self.at[HASH[h]]

    def start(self):
        """The C runtime's start, then the engine's constructors (its own list)."""
        entry = self.base + self.u32(self.base + self.u32(self.base + 0x3C) + 24 + 16)
        main = entry + 18 + struct.unpack("<i", self.read(entry + 14, 4))[0]
        code = self.read(main, 0x180)
        first = code.index(b"\xb9\x01\x00\x00\x00\xe8") + 5
        self.call(main + first + 5 + struct.unpack_from("<i", code, first + 1)[0], 1)
        tables = [m.start() for m in re.finditer(rb"\x48\x8d\x15.{4}\x48\x8d\x0d.{4}\xe8", code, re.S)]
        for n, at in enumerate(tables[:2]):
            end = main + at + 7 + struct.unpack_from("<i", code, at + 3)[0]
            begin = main + at + 14 + struct.unpack_from("<i", code, at + 10)[0]
            count = 0
            for p in range(begin, end, 8):
                if f := self.u64(p):
                    r = self.call(f) & 0xFFFFFFFF
                    count += 1
                    if n == 0 and r:
                        raise Fault(f"the C runtime's initializer {f:#x} answered {r}")
        self.constructors = count
        self.call(self.name("RegisterModules"), 0)
        self.rtti = self.call(self.name("ITypeSystem.GetInstance"))
        self.virtual(self.rtti, 0xD0)  # every native type and function registers

    def virtual(self, obj: int, slot: int, *args) -> int:
        return self.call(self.u64(self.u64(obj) + slot), obj, *args)

    def string(self, text: str) -> int:
        """A red::String."""
        raw = self.buffer(len(text.encode()) + 1)
        self.write(raw, text.encode())
        s = self.buffer(0x20)
        self.call(self.name("String.String"), s, raw)
        return s

    def text(self, s: int) -> str:
        size = self.u32(s + 0x14)
        return self.cstr(self.u64(s) if size & 0xC0000000 else s, (size & 0x3FFFFFFF) + 1)

    def cls(self, name: str) -> int:
        return self.virtual(self.rtti, 0x10, fnv1a64(name)) or self.virtual(self.rtti, 0x108, fnv1a64(name))

    def load_scripts(self, bundle) -> bool:
        """The engine's own loader on a compiled bundle; its words go to log."""
        files = self.buffer(0x88)
        self.write(files, struct.pack("<Q", self.name("FileManager.vtable")))
        self.write(self.name("FileManager"), struct.pack("<Q", files))
        console = self.buffer(0x100)
        self.call(self.name("LoadScripts"), self.string("/nonexistent"), self.string(""), 0, console)

        def said(which):
            def line(regs):
                view = regs[1] if which != 16 else regs[2]
                at = self.u64(view)
                self.log(f"scripts: {self.read(at, self.u32(view + 8)).decode('utf-8', 'replace').strip()}")

            return line

        table = self.buffer(64)
        for slot in (0, 8, 16, 24):
            self.write(table + slot, struct.pack("<Q", self.callback(said(slot))))
        report = self.buffer(64)
        self.write(report, struct.pack("<Q", table))
        return bool(self.call(self.name("ScriptLoader.Load"), self.name("ScriptLoader"),
                              self.string(str(bundle)), self.string(""), report) & 0xFF)

    # calling and answering

    def cname(self, text: str) -> int:
        """The name's hash, its text in the engine's own pool."""
        raw, out = self.buffer(len(text) + 1), self.buffer(8)
        self.write(raw, text.encode())
        self.call(self.name("CName.Add"), out, raw)
        return self.u64(out)

    def type(self, name: str) -> int:
        t = self.virtual(self.rtti, 0, fnv1a64(name))
        if not t:
            raise KeyError(f"the engine has no type {name}")
        return t

    def pairs(self, table: int) -> dict:
        """An engine map of names to pointers, by its chains (its nodes keep
        what was taken out)."""
        heads, capacity, nodes = self.u64(table), self.u32(table + 12), self.u64(table + 0x10)
        found = {}
        if not self.u32(table + 8):
            return found
        for head in struct.unpack(f"<{capacity}I", self.read(heads, 4 * capacity)):
            while head != 0xFFFFFFFF:
                at = nodes + 24 * head
                found[self.u64(at + 8)] = self.u64(at + 16)
                head = self.u32(at)
        return found

    def functions(self, owner: int | None = None) -> dict:
        """Full name's hash -> function: a class's, or the global ones."""
        found = {}
        if owner is None:
            return self.pairs(self.rtti + 0xA0)
        for at in (0x48, 0x58):
            entries = self.u64(owner + at)
            for i in range(self.u32(owner + at + 12)):
                f = self.u64(entries + 8 * i)
                found[self.u64(f + 8)] = f
        return found

    def function(self, name: str, owner: str | None = None) -> int:
        """By full name (`Name;Int32Bool`), or by short name when only one has it."""
        table = self.functions(self.cls(owner) if owner else None)
        if f := table.get(fnv1a64(name)):
            return f
        short = [f for f in table.values() if self.u64(f + 0x10) == fnv1a64(name)]
        if len(short) != 1:
            raise KeyError(f"{owner or 'global'}: {len(short)} functions named {name}")
        return short[0]

    def native(self, full: str, handler) -> int:
        """A global native of ours, before the bundle loads: handler(regs) is
        called as the VM calls one (rdx the frame, r8 where the answer goes)."""
        if not hasattr(self, "_native"):  # one of the engine's, before the bundle: its arrays are empty
            self._native = next(f for f in self.functions().values() if self.u32(f + 0xA8) & 1)
        f = self.buffer(0xF8)
        self.write(f, self.read(self._native, 0xF8))
        self.write(f + 8, struct.pack("<QQ", self.cname(full), self.cname(full.split(";")[0])))
        self.write(f + 0xF0, struct.pack("<I", self.static(handler)))
        self.virtual(self.rtti, 0xA0, f)
        return f

    def static(self, fn) -> int:
        """The same for a static or global one: they stand after the opcodes."""
        self._statics = getattr(self, "_statics", 20_000) + 1
        self.write(self.name("Opcodes") + 8 * self._statics, struct.pack("<Q", self.callback(fn)))
        return self._statics

    def handler(self, fn) -> int:
        """A place in the VM's table of natives for a function of ours."""
        at = self.name("Natives.next")
        index = self.u32(at) + 0xFF
        self.write(at, struct.pack("<I", self.u32(at) + 1))
        self.write(self.name("Natives") + 8 * index, struct.pack("<Q", self.callback(fn)))
        return index

    # a native's side of a call, as RedLib does it (Codeware's and our plugin's)

    def take(self, frame: int, size: int = 8) -> bytes:
        """The next argument by value."""
        out = self.buffer(max(size, 16))
        self._operand(frame, out, 0)
        return self.read(out, size)

    def take_place(self, frame: int, size: int) -> tuple[int, bytes]:
        """The next argument, an `out` one: where the caller's variable is, and
        what it holds."""
        self.write(frame + 0x63, b"\x01")  # the variable itself, no copy
        spare = self.buffer(max(size, 16))
        self._operand(frame, spare, 0)
        self.write(frame + 0x63, b"\0")
        at = self.u64(frame + 0x30) or spare
        return at, self.read(at, size)

    def take_ref(self, frame: int, kind: str, size: int = 8) -> bytes:
        """The next argument, a script_ref<kind>: what it points at."""
        ref = self.buffer(0x28)
        if (self.u16(frame + 0x60) >> self.u8(frame + 0x62)) & 1:  # a temporary: a place for it
            self.write(ref + 0x10, struct.pack("<QQ", self.type(kind), self.buffer(max(size, 16))))
        self._operand(frame, ref, ref)
        at = self.u64(ref + 0x18)
        self.ref_place = at  # what it points at: a script_ref's target may be written
        return self.read(at, size) if at else b""

    def _operand(self, frame: int, out: int, ref: int):
        self.write(frame + 0x30, bytes(16))
        code = self.u64(frame)
        self.write(frame, struct.pack("<Q", code + 1))
        self.call(self.u64(self.name("Opcodes") + 8 * self.u8(code)), self.u64(frame + 0x40), frame, out, ref)
        self.write(frame + 0x62, bytes([self.u8(frame + 0x62) + 1]))

    def taken(self, frame: int):
        """After the last argument."""
        self.write(frame + 0x62, b"\0")
        self.write(frame, struct.pack("<Q", self.u64(frame) + 1))

    def watched_stack(self, function: int) -> int:
        """A call object that keeps what a script function left in its `out`
        arguments (self.after): the engine drops them for a caller of its own."""
        self._watched = getattr(self, "_watched", {})
        if function in self._watched:
            return self._watched[function]
        base = self.name("CStack.vtable")
        kept = []  # one per call under way: a function may call itself

        def build(regs):
            kept.append(regs[3])  # the call's parameters and locals
            return self.call(self.u64(base + 0x20), regs[0], regs[1], regs[2], regs[3])

        def ended(regs):
            after, storage = [], kept.pop()
            for i in range(self.u32(function + 0x34)):
                p = self.u64(self.u64(function + 0x28) + 8 * i)
                kind, at = self.u64(p), storage + self.u32(p + 0x20)
                if not self.u64(p + 0x28) >> 9 & 1:
                    after.append(None)
                    continue
                size = self.virtual(kind, 0x10) & 0xFFFFFFFF
                after.append(self.read(at, size))
                self.write(at, bytes(size))  # ours now: the call's end releases an empty one
                self.virtual(kind, 0x38, at)
                if self.virtual(kind, 0x20) & 0xFF == 3:
                    self.write(at, struct.pack("<Q", self.name("Allocator")))
            self.after = after
            return 0

        table = self.buffer(8 * 8)
        self.write(table, self.read(base, 8 * 8))
        self.write(table + 0x18, struct.pack("<QQ", self.callback(ended), self.callback(build)))
        self._watched[function] = table
        return table

    def create(self, cls: int) -> int:
        """A new object of a class, as the engine makes one."""
        return self.call(self.name("ClassType.CreateObject"), cls, 0, 1)

    def caller(self) -> int:
        if not hasattr(self, "_caller"):
            self._caller = self.create(self.cls("IScriptable"))
        return self._caller

    def run(self, function: int, args=(), context: int = 0, out: int = 32) -> bytes:
        """Calls a script function through the engine's own door: args are
        (type, bytes) pairs, a type by its name or its address; what it
        returned, as bytes. The context: an object
        nobody else holds, as in the game there always is a caller (a native
        class's static called with none faults)."""
        context = context or self.caller()
        values = self.buffer(16 * max(1, len(args)))
        refs = {}
        for i, (kind, data) in enumerate(args):
            at = self.buffer(max(16, len(data)))
            self.write(at, data)
            t = kind if isinstance(kind, int) else self.type(kind)
            if i < self.u32(function + 0x34):
                wanted = self.u64(self.u64(self.u64(function + 0x28) + 8 * i))
                if wanted != t and self.virtual(wanted, 0x20) & 0xFF == SCRIPT_REF:
                    ref = self.buffer(0x28)
                    self.write(ref + 0x10, struct.pack("<QQ", t, at))
                    refs[i] = (at, len(data))
                    t, at = wanted, ref
            self.write(values + 16 * i, struct.pack("<QQ", t, at))
        result, slot = self.buffer(max(out, 16)), self.buffer(16)
        returns = self.u64(function + 0x18)
        self.write(slot, struct.pack("<QQ", self.u64(returns) if returns else 0, result))
        stack = self.buffer(0x58)
        self.after = None
        outs = [p for i in range(self.u32(function + 0x34)) if self.u64((p := self.u64(self.u64(function + 0x28) + 8 * i)) + 0x28) >> 9 & 1]  # fmt: skip
        table = self.watched_stack(function) if outs else self.name("CStack.vtable")
        self.write(stack, struct.pack("<QQQQQQQQQ", table, 0, 0, context, context,
                                      self.u64(self.name("class IScriptable")), values, len(args),
                                      slot if returns else 0))
        door = "Function.CallNative" if self.u32(function + 0xA8) & 1 else "Function.InternalCall"
        if not self.call(self.name(door), function, stack, 0) & 0xFF:
            raise Fault("the engine did not run the function")
        if refs:  # what a script_ref pointed at, as the function left it
            self.after = [None] * len(args) if self.after is None else list(self.after)
            for i, (at, size) in refs.items():
                self.after[i] = self.read(at, size)
        return self.read(result, out)
