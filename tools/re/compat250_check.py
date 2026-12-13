"""What the 2.50 functions game patch 2.51 inlined did, run in the 2.50 exe.

    tools/re/run tools/re/compat250_check.py     # .cache/re/v2.50: the exe, its address list

Patch 2.51 removed 25 address-library hashes RED4ext.SDK names: five moved
(another hash names the same function) and twenty were inlined into their
callers. Two places of ours do in C++ what those twenty did: the SDK series
(plugin/sdk-patches, the inline bodies tandem.dll is built with) and
RED4ext's Compat250 (deps/red4ext/patches, for plugins built for 2.50). This
runs each 2.50 original on crafted memory in a CPU emulator (emu.py) and
states what it writes, what it calls (by the hash that exists on 2.51) with
which arguments, and what it returns: the contract both replacements keep.
A line that fails here names a behaviour of the original a replacement must
be compared with again.

Not run (their originals allocate or need live objects): JobHandle_Join,
JobInternalHandle_Acquire, JobQueue_ctor_FromGroup,
CRTTIScriptReferenceType_ctor/_Set; Memory_Vault_Free's dispatch is compared
with 2.51's own inlined copy by engine_check's sibling below (vault_dispatch).
"""

import json
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CACHE = ROOT / ".cache" / "re"

# 2.51's hashes the replacements call (all present on 2.50 too).
H = {
    "CString_Assign": 0xD30B0AF4,
    "CStackFrame_DestructUnk68": 0x1DE42CBA,
    "Function_ctor": 0xD6550B7D,
    "Function_RegIndex": 0xF4D5130C,
    "OpcodeHandlers": 0x39532858,
    "GlobalFunction_vtbl": 0xD8D00C4E,
    "ClassFunction_vtbl": 0xD9550C55,
    "AllocatorPimpl_CreateResource": 0xD8522AB9,
    "ISerializable_Registry": 0x988210D1,
    "SpinLock_Lock": 0xF1C20CB2,
    "ISerializable_RegistryErase": 0x97774BC7,
    "JobHandle_dtor": 0x5C900795,
    "OOMHandler_Report": 0x3EEA17F9,
    "ObjectPackageReader_vtbl": 0xB5AE0B26,
    "ResourceLoader_IssueLoadingRequest": 0x8CF73CC3,
    "ResourceReference_EnsureLoaded": 0x78401037,
    "Handle_Empty": 0xB1D6110D,
    "Handle_dtor": 0xAAF11989,
    "TokenArray_dtor": 0xFCC8261A,
    "ResourceToken_DestructUnk38": 0xE4551DBE,
    "Handle_DecWeakRef": 0xE6CF17E4,
    "IO_Flags": 0x50E00F6D,
    "TweakDB_Instance": 0xBD95158F,
    "TweakDB_Create": 0x9BCF0A2E,
    "Vault_FreeSmall": 0xA525152F,
    "Vault_FreeMedium": 0x29601732,
    "Vault_FreeLarge": 0x2F12131A,
}
# The hashes 2.51 removed: old -> the 2.51 hash of the same function.
MOVED = {
    "CClass_sub_80": (0x11D11B0C, 0x4F59184B),
    "CClass_sub_88": (0x4BDF1BB2, 0x83DD18F1),
    "Handle_DecWeakRef": (0x333B1404, 0xE6CF17E4),
    "JobHandle_dtor": (0x9E480A2E, 0x5C900795),
    "JobQueue_SyncWait": (0xD9AD0C00, 0x8A38109C),
}
OLD = {
    "CString_ctor_span": 0x7B210877,
    "CStackFrame_dtor": 0x952E09D3,
    "CGlobalFunction_ctor": 0xFA6B24D0,
    "CClassStaticFunction_ctor": 0xAE122A97,
    "CommandListContext_FlushPendingBarriers": 0xA61D15E0,
    "Allocator_CreateResource": 0x958134E8,
    "ISerializable_Unregister": 0x705514DC,
    "Memory_PoolStorage_OOM": 0xD54F163A,
    "ObjectPackageReader_ctor": 0xD84A0C12,
    "ResourceLoader_IssueLoadingRequestByPath": 0x4A863580,
    "ResourceReference_Fetch": 0xB69D158E,
    "ResourceToken_dtor": 0x9A5F0A0D,
    "ResourceToken_CancelUnk38": 0xF6E20CE6,
    "TweakDB_Get": 0x36800DE4,
}


def library(path: Path, sections) -> dict[int, int]:
    out = {}
    for a in json.loads(path.read_text())["Addresses"]:
        sec, off = a["offset"].split(":")
        out[int(a["hash"])] = sections[int(sec, 16) - 1][0] + int(off, 16)
    return out


class Checks:
    def __init__(self, exe, lib):
        from emu import Emu

        self.exe, self.lib = exe, lib
        self.starts = sorted(set(lib.values()))
        self.Emu = Emu
        self.failed: list[str] = []
        self.done = 0
        self.at = {n: lib[h] for n, h in H.items()}
        self.name = {exe.follow(a): n for n, a in self.at.items()}

    def emu(self):
        return self.Emu(self.exe, self.starts)

    def old(self, name):
        return self.lib[OLD[name]]

    def expect(self, what: str, seen, wanted):
        self.done += 1
        if seen != wanted:
            show = lambda v: hex(v) if isinstance(v, int) else repr(v)  # noqa: E731
            self.failed.append(f"{what}: {show(seen)}, expected {show(wanted)}")

    def calls(self, what: str, result, wanted: list[tuple]):
        """The calls out of the function: (name, arguments…), in order."""
        seen = [(self.name.get(self.exe.follow(c.target), hex(c.target)), *c.args[: len(w) - 1])
                for c, w in zip(result.calls, wanted)]
        self.expect(f"{what}: calls", (len(result.calls), seen), (len(wanted), wanted))

    def changed(self, e, at: int, before: bytes) -> dict[int, int]:
        after = e.read(at, len(before))
        return {i: after[i] for i in range(len(before)) if after[i] != before[i]}

    # ---- the moved five
    def moved(self):
        for name, (old, new) in MOVED.items():
            a, b = self.exe.follow(self.lib[old]), self.exe.follow(self.lib[new])
            self.expect(f"{name}: the 2.51 hash {new:#x} names the 2.50 function of {old:#x}", b, a)

    # ---- the inlined ones
    def cstring(self):
        e = self.emu()
        this, text = e.alloc(0x40, 0xA5), e.alloc(16, b"hello")
        before = e.read(this, 0x40)
        r = e.call(self.old("CString_ctor_span"), [this, text, 5])
        # Text[0], length (0x14) and allocator (0x18) cleared, then the assign.
        self.expect("CString_ctor_span: clears", self.changed(e, this, before),
                    {0: 0, **{i: 0 for i in range(0x14, 0x20)}})
        self.calls("CString_ctor_span", r, [("CString_Assign", this, text, 5)])
        self.expect("CString_ctor_span: returns this", r.rax, this)

    def stack_frame(self):
        e = self.emu()
        this = e.alloc(0x200, 0xA5)
        r = e.call(self.old("CStackFrame_dtor"), [this])
        self.calls("CStackFrame_dtor", r, [("CStackFrame_DestructUnk68", this + 0x68)])

    def functions(self):
        for name, args, flags, vtbl, fields in (
            ("CGlobalFunction_ctor", [0x1111, 0x2222], 3, "GlobalFunction_vtbl", {}),
            ("CClassStaticFunction_ctor", [0x7777, 0x1111, 0x2222], 0x40 | 3, "ClassFunction_vtbl", {0xF0: 0x7777}),
        ):
            e = self.emu()
            this, handler = e.alloc(0x140, 0xA5), 0x60000100
            index = e.u(self.at["Function_RegIndex"], 4)
            extra = [0x40] if name == "CClassStaticFunction_ctor" else []
            r = e.call(self.old(name), [this, *args, handler, *extra])
            self.calls(name, r, [("Function_ctor", this, 0x1111, 0x2222, flags)])
            self.expect(f"{name}: vtable", e.u(this), self.at[vtbl])
            at = 0xF8 if fields else 0xF0
            self.expect(f"{name}: handler index at +{at:#x}", e.u(this + at, 4), index + 0xFF)
            for off, v in fields.items():
                self.expect(f"{name}: +{off:#x}", e.u(this + off), v)
            self.expect(f"{name}: the next index", e.u(self.at["Function_RegIndex"], 4), index + 1)
            self.expect(f"{name}: the handler's slot",
                        e.u(self.at["OpcodeHandlers"] + 8 * (index + 0xFF)), handler)
            self.expect(f"{name}: returns this", r.rax, this)

    def barriers(self):
        for count in (3, 0):
            e = self.emu()
            ctx = e.alloc(0x600, 0xA5)
            vt, fns = e.vtable(0x40)
            commands = e.alloc(16, struct.pack("<Q", vt))
            e.put(ctx + 0x30, commands)
            e.put(ctx + 0x534, count, 4)
            e.put(ctx + 0x528, 0x1234500)
            r = e.call(self.old("CommandListContext_FlushPendingBarriers"), [ctx])
            what = f"FlushPendingBarriers ({count} pending)"
            seen = [(c.target, *c.args[:3]) for c in r.calls]
            self.expect(f"{what}: ResourceBarrier (slot 0xD0)", seen,
                        [(fns[0xD0 // 8], commands, count, 0x1234500)] if count else [])
            self.expect(f"{what}: none pending after", e.u(ctx + 0x534, 4), 0)

    def create_resource(self):
        e = self.emu()
        this = e.alloc(0x40, 0xA5)
        e.put(this + 0x10, 0x7770000)
        seen = {}

        def answer(c, emu):
            seen["params"] = emu.read(c.args[2], 0x20)
            return 0x1234

        r = e.call(self.old("Allocator_CreateResource"),
                   [this, 0xA000, 0xB000, 0x33, 0xC000, 0xD000, 0xE000, 0xF000], answer=answer)
        # (pimpl, allocDesc, &params, allocation, [riid: not passed on 2.50], resource)
        self.expect("Allocator_CreateResource: calls", [(self.name.get(c.target), c.args[0], c.args[1], c.args[3],
                                                         c.args[5]) for c in r.calls],
                    [("AllocatorPimpl_CreateResource", 0x7770000, 0xA000, 0xD000, 0xF000)])
        p = seen.get("params", bytes(0x20))
        self.expect("Allocator_CreateResource: params {type 1, desc, state, clear value}",
                    (struct.unpack_from("<I", p, 0)[0], struct.unpack_from("<Q", p, 8)[0],
                     struct.unpack_from("<I", p, 0x10)[0], struct.unpack_from("<Q", p, 0x18)[0]),
                    (1, 0xB000, 0x33, 0xC000))
        self.expect("Allocator_CreateResource: returns the pimpl's result", r.rax & 0xFFFFFFFF, 0x1234)
        for missing in (1, 2, 5):
            args = [this, 0xA000, 0xB000, 0x33, 0xC000, 0xD000, 0xE000, 0xF000]
            args[missing] = 0
            r = self.emu().call(self.old("Allocator_CreateResource"), args)
            self.expect(f"Allocator_CreateResource: argument {missing} null is E_INVALIDARG",
                        (r.rax & 0xFFFFFFFF, len(r.calls)), (0x80070057, 0))

    def unregister(self):
        for enabled in (1, 0):
            e = self.emu()
            registry = e.alloc(0x40, 0)
            e.put(registry + 0x38, enabled, 1)
            e.put(self.at["ISerializable_Registry"], registry)
            keys = []

            def answer(c, emu):
                if self.name.get(c.target) == "ISerializable_RegistryErase":
                    keys.append(emu.u(c.args[2]))
                return 0

            r = e.call(self.old("ISerializable_Unregister"), [0x1234, 0xABCDEF0123], answer=answer)
            what = f"ISerializable_Unregister (registry {'on' if enabled else 'off'})"
            self.expect(f"{what}: calls", [(self.name.get(c.target), c.args[0]) for c in r.calls],
                        [("SpinLock_Lock", registry), ("ISerializable_RegistryErase", registry + 8)] if enabled else [])
            self.expect(f"{what}: the key erased", keys, [0xABCDEF0123] if enabled else [])
            self.expect(f"{what}: the lock's byte after", e.u(registry, 1), 0)

    def oom(self):
        e = self.emu()
        storage = e.alloc(0x40, 0xA5)
        e.put(storage + 0x18, 0x4440000)
        e.put(storage + 0x20, 0x12, 4)
        e.put(storage + 0x24, 0x34, 4)
        r = e.call(self.old("Memory_PoolStorage_OOM"), [storage, 0x1000, 0x10])
        self.calls("Memory_PoolStorage_OOM (its own handler)", r,
                   [("OOMHandler_Report", 0x4440000, 0x12, 0x34, 0x1000, 0x10)])

    def package_reader(self):
        e = self.emu()
        this = e.alloc(0x100, 0xA5)
        r = e.call(self.old("ObjectPackageReader_ctor"), [this])
        written = sorted({a - this + i for a, size, _ in r.writes if this <= a < this + 0x100 for i in range(size)})
        self.expect("ObjectPackageReader_ctor: vtable", e.u(this), self.at["ObjectPackageReader_vtbl"])
        self.expect("ObjectPackageReader_ctor: +0x18", e.u(this + 0x18, 2), 0xFFFF)
        self.expect("ObjectPackageReader_ctor: writes nothing past +0x84", max(written), 0x83)
        zero = [i for i in written if i >= 8 and i not in (0x18, 0x19)]
        self.expect("ObjectPackageReader_ctor: the rest it writes is zero",
                    all(e.u(this + i, 1) == 0 for i in zero), True)
        self.expect("ObjectPackageReader_ctor: returns this", r.rax, this)

    def by_path(self):
        e = self.emu()
        loader, token = e.alloc(0x40, 0xA5), e.alloc(0x20, 0xA5)
        seen = []
        r = e.call(self.old("ResourceLoader_IssueLoadingRequestByPath"), [loader, token, 0xDEADBEEFCAFE],
                   answer=lambda c, emu: seen.append(emu.read(c.args[2], 0x30)) or 0)
        self.calls("IssueLoadingRequestByPath", r, [("ResourceLoader_IssueLoadingRequest", loader, token)])
        request = seen[0] if seen else bytes(0x30)
        # RED4ext::ResourceRequest's defaults: path, unk19 true, archiveHandle -1.
        self.expect("IssueLoadingRequestByPath: the request (path, +0x08…+0x19, +0x20…+0x2F)",
                    (request[:0x1A], request[0x20:0x30]),
                    (struct.pack("<QQ", 0xDEADBEEFCAFE, 0) + bytes(9) + b"\x01", struct.pack("<iiQ", -1, 0, 0)))
        self.expect("IssueLoadingRequestByPath: returns the token", r.rax, token)

    def fetch(self):
        for has in (True, False):
            e = self.emu()
            ref = e.alloc(0x20, 0xA5)
            token = e.alloc(0x80, 0x55) if has else 0
            e.put(ref + 8, token)
            r = e.call(self.old("ResourceReference_Fetch"), [ref])
            what = f"ResourceReference_Fetch ({'a' if has else 'no'} token)"
            self.calls(what, r, [("ResourceReference_EnsureLoaded", ref)])
            self.expect(f"{what}: returns", r.rax, token + 0x28 if has else self.at["Handle_Empty"])

    def cancel(self):
        body = self.old("ResourceToken_CancelUnk38")
        for flags, ident, cancelled, request, acts in (
            (0, 5, 0, True, True), (8, 5, 0, True, False), (0, -1, 0, True, False), (0, 5, 1, True, False),
        ):
            e = self.emu()
            ctx = e.alloc(0x100, 0xA5)
            vt, fns = e.vtable(8)
            req = e.alloc(16, struct.pack("<Q", vt)) if request else 0
            e.put(ctx + 0x38, req)
            e.put(ctx + 0x88, ident)
            e.put(ctx + 0x96, cancelled, 1)
            e.put(self.at["IO_Flags"], flags, 4)
            before = e.read(ctx, 0x100)
            # Its tail (a shared stub: the request's vfunc 2, a fatal error without one) runs too.
            first = e.call(body, [ctx])
            tail = [c.target for c in first.calls]
            r = e.call(tail[0], [ctx]) if tail else first
            what = f"ResourceToken_CancelUnk38 (flags {flags}, id {ident}, cancelled {cancelled})"
            self.expect(f"{what}: marks +0x96", self.changed(e, ctx, before), {0x96: 1} if acts else {})
            self.expect(f"{what}: the request's vfunc 2", [(c.target, c.args[0]) for c in r.calls] if tail else [],
                        [(fns[2], req)] if acts else [])

    def token(self):
        for finished, error, cancels in ((0, 0, True), (1, 0, False), (0, 1, False), (1, 1, False)):
            e = self.emu()
            token, ctx = e.alloc(0x80, 0xA5), e.alloc(0x100, 0xA5)
            e.put(token + 0x38, ctx)
            e.put(token + 0x58, finished, 4)
            e.put(token + 0x5C, error, 1)
            e.put(ctx + 0x88, -1)  # the cancel itself does nothing
            e.put(self.at["IO_Flags"], 0, 4)
            is_finished = self.exe.follow(self.exe.read(self.old("ResourceToken_dtor"), 0x20).find(b"\xe8")
                                          + self.old("ResourceToken_dtor"))
            rel = struct.unpack("<i", self.exe.read(is_finished + 1, 4))[0]
            r = e.call(self.old("ResourceToken_dtor"), [token], inline=[is_finished + 5 + rel])
            seen = [(self.name.get(self.exe.follow(c.target), "cancel" if c.target == self.old(
                "ResourceToken_CancelUnk38") else hex(c.target)), c.args[0]) for c in r.calls]
            wanted = ([("cancel", ctx)] if cancels else []) + [
                ("JobHandle_dtor", token + 0x50), ("ResourceToken_DestructUnk38", token + 0x38),
                ("Handle_dtor", token + 0x28), ("TokenArray_dtor", token + 0x10), ("Handle_DecWeakRef", token)]
            self.expect(f"ResourceToken_dtor (finished {finished}, error {error})", seen, wanted)

    def tweakdb(self):
        e = self.emu()
        e.put(self.at["TweakDB_Instance"], 0)
        r = e.call(self.old("TweakDB_Get"), [], answer=lambda c, emu: emu.put(self.at["TweakDB_Instance"], 0x5550000))
        self.expect("TweakDB_Get (no instance): creates it", [self.name.get(c.target) for c in r.calls],
                    ["TweakDB_Create"])
        e = self.emu()
        e.put(self.at["TweakDB_Instance"], 0x5550000)
        r = e.call(self.old("TweakDB_Get"), [])
        self.expect("TweakDB_Get: the instance", (r.rax, len(r.calls)), (0x5550000, 0))


def vault_dispatch(exe251, lib251, checks: Checks):
    """2.51's own inlined Vault free, in any caller of FreeSmall: the small
    allocator for [vault+0xC900, +0xC908), the medium (vault+0xCD80) for
    [+0xCDA8, +0xCDB0), else the large (vault+0xCE40)."""
    import capstone

    small, medium, large = (lib251[H[n]] for n in ("Vault_FreeSmall", "Vault_FreeMedium", "Vault_FreeLarge"))
    base, _, raw, rawsize, _ = next(s for s in exe251.sections if s[4] == ".text")
    data = exe251.data[raw : raw + rawsize]
    md = capstone.Cs(capstone.CS_ARCH_X86, capstone.CS_MODE_64)
    i, found = -1, None
    while found is None:
        i = data.find(b"\xe8", i + 1)
        if i < 0:
            break
        if base + i + 5 + struct.unpack_from("<i", data, i + 1)[0] != small:
            continue
        text = " ; ".join(f"{x.mnemonic} {x.op_str}" for x in md.disasm(data[i + 5 : i + 0x80], base + i + 5))
        before = data[max(0, i - 0x40) : i]
        if f"call {medium:#x}" in text and f"call {large:#x}" in text and b"\x00\xc9\x00\x00" in before:
            found = (before, text)
    checks.done += 1
    if found is None:
        checks.failed.append("Vault free: no 2.51 caller dispatches small, medium and large in one place")
        return
    before, text = found
    for what, needle, where in (
        ("the small range's end +0xC908", b"\x08\xc9\x00\x00", before),
        ("the medium range +0xCDA8", "0xcda8]", text), ("its end +0xCDB0", "0xcdb0]", text),
        ("the medium allocator +0xCD80", "0xcd80", text), ("the large allocator +0xCE40", "0xce40]", text),
    ):
        checks.expect(f"Vault free on 2.51: {what}", needle in where, True)


def main():
    old = CACHE / "v2.50"
    if not (old / "Cyberpunk2077.exe").exists() or not (old / "cyberpunk2077_addresses.json").exists():
        print(f"compat250: no 2.50 executable in {old} (tools/re/README.md): not run")
        return 0
    sys.path.insert(0, str(Path(__file__).parent))
    from mem import Exe

    exe = Exe(old / "Cyberpunk2077.exe")
    checks = Checks(exe, library(old / "cyberpunk2077_addresses.json", exe.sections))
    for step in (checks.moved, checks.cstring, checks.stack_frame, checks.functions, checks.barriers,
                 checks.create_resource, checks.unregister, checks.oom, checks.package_reader, checks.by_path,
                 checks.fetch, checks.cancel, checks.token, checks.tweakdb):
        try:
            step()
        except Exception as error:  # an original that did not run to its end
            checks.failed.append(f"{step.__name__}: {error!r}")
    if (CACHE / "Cyberpunk2077.exe").exists():
        new = Exe(CACHE / "Cyberpunk2077.exe")
        lib251 = library(CACHE / "cyberpunk2077_addresses.json", new.sections)
        missing = [n for n, h in H.items() if h not in lib251]
        checks.expect("every hash the replacements call is in 2.51's list", missing, [])
        # ~CStackFrame: upstream's 2.51 hash and ours are one function.
        checks.expect("0x36C8238F and 0x1DE42CBA name one 2.51 function", lib251.get(0x36C8238F),
                      lib251.get(H["CStackFrame_DestructUnk68"]))
        vault_dispatch(new, lib251, checks)
    for line in checks.failed:
        print("compat250: " + line)
    print(f"compat250: {checks.done} facts of the 2.50 originals checked; {len(checks.failed)} failed")
    return 1 if checks.failed else 0


if __name__ == "__main__":
    sys.exit(main())
