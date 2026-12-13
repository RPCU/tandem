"""Run a function of the exe on a CPU emulator (Unicorn), on memory we craft.

    from emu import Emu
    e = Emu(exe)                      # mem.Exe: its sections mapped where the game loads them
    obj = e.alloc(0x40, fill=0xA5)    # crafted memory
    r = e.call(0x140435A44, [obj, text, 5])
    r.rax, r.calls, e.read(obj, 0x40)

Only the function asked runs (up to the next function of the address list):
every call or jump out of it is recorded (target, rcx, rdx, r8, r9, the
stack arguments) and answered by `answer(target, emu, args)` (0 by default),
so a near-leaf function is compared by what it writes and what it calls with
which arguments. `inline` names callees to run for real. A function pointer
we hand it (a vtable of ours) comes from `fake()`: calls through it are
recorded the same way.
"""

import bisect
import struct
from dataclasses import dataclass, field

import unicorn
from unicorn import x86_const as X

PAGE = 0x1000
STACK, STACK_SIZE = 0x7F0000000000, 0x100000
HEAP, HEAP_SIZE = 0x1000000000, 0x1000000
FAKE, FAKE_SIZE = 0x60000000, 0x10000  # function pointers of ours
RET = FAKE + FAKE_SIZE - 0x10  # where the function under test returns


@dataclass
class Call:
    target: int
    args: list[int]  # rcx, rdx, r8, r9, then the stack's
    kind: str  # call | jmp

    def __repr__(self):
        return f"{self.kind} {self.target:#x}({', '.join(f'{a:#x}' for a in self.args[:6])})"


@dataclass
class Result:
    rax: int
    calls: list[Call] = field(default_factory=list)
    writes: list[tuple[int, int, int]] = field(default_factory=list)  # address, size, value
    steps: int = 0
    xmm0: bytes = b""


class Emu:
    def __init__(self, exe, starts: list[int] | None = None):
        self.exe = exe
        self.uc = unicorn.Uc(unicorn.UC_ARCH_X86, unicorn.UC_MODE_64)
        for base, vsize, raw, rawsize, _ in exe.sections:
            size = (vsize + PAGE - 1) & ~(PAGE - 1)
            self.uc.mem_map(base, size)
            self.uc.mem_write(base, exe.data[raw : raw + min(rawsize, vsize)])
        self.text = next((b, b + v) for b, v, _, _, n in exe.sections if n == ".text")
        self.uc.mem_map(STACK, STACK_SIZE)
        self.uc.mem_map(HEAP, HEAP_SIZE)
        self.uc.mem_map(FAKE, FAKE_SIZE)
        self.uc.mem_write(FAKE, b"\xf4" * FAKE_SIZE)
        # A TEB for gs:[…] reads (stack cookies, TLS): zeros.
        self.uc.mem_map(0x7E0000000000, 0x10000)
        self.uc.reg_write(X.UC_X86_REG_GS_BASE, 0x7E0000000000)
        self._heap = HEAP
        self._fake = FAKE
        self.starts = sorted(starts or [])

    # ---- memory
    def alloc(self, size: int, fill: int | bytes = 0, align: int = 16) -> int:
        self._heap = (self._heap + align - 1) & ~(align - 1)
        at = self._heap
        self._heap += size + 16
        data = fill if isinstance(fill, bytes) else bytes([fill]) * size
        self.uc.mem_write(at, data.ljust(size, b"\0"))
        return at

    def fake(self) -> int:
        """An address to hand out as a function pointer."""
        self._fake += 0x10
        return self._fake

    def vtable(self, slots: int) -> tuple[int, list[int]]:
        fns = [self.fake() for _ in range(slots)]
        at = self.alloc(8 * slots, struct.pack(f"<{slots}Q", *fns))
        return at, fns

    def read(self, at: int, size: int) -> bytes:
        return bytes(self.uc.mem_read(at, size))

    def write(self, at: int, data: bytes):
        self.uc.mem_write(at, data)

    def u(self, at: int, size: int = 8) -> int:
        return int.from_bytes(self.read(at, size), "little")

    def put(self, at: int, value: int, size: int = 8):
        self.write(at, (value & ((1 << (8 * size)) - 1)).to_bytes(size, "little"))

    # ---- running
    def end_of(self, fn: int) -> int:
        i = bisect.bisect_right(self.starts, fn)
        return self.starts[i] if i < len(self.starts) else fn + 0x1000

    def call(self, fn: int, args: list[int], *, answer=None, inline=(), limit: int = 200000,
             home: tuple[int, int] | None = None, xmm: dict[int, bytes] | None = None) -> Result:
        uc = self.uc
        lo, hi = home or (fn, self.end_of(fn))
        ranges = [(lo, hi)] + [(a, self.end_of(a)) for a in inline]
        sp = STACK + STACK_SIZE - 0x1000
        stack_args = args[4:]
        sp -= 0x20 + 8 * len(stack_args)
        sp &= ~0xF
        for i, a in enumerate(stack_args):
            uc.mem_write(sp + 0x20 + 8 * i, struct.pack("<Q", a & (2**64 - 1)))
        sp -= 8
        uc.mem_write(sp, struct.pack("<Q", RET))
        uc.reg_write(X.UC_X86_REG_RSP, sp)
        for reg, a in zip((X.UC_X86_REG_RCX, X.UC_X86_REG_RDX, X.UC_X86_REG_R8, X.UC_X86_REG_R9), args):
            uc.reg_write(reg, a & (2**64 - 1))
        for i, v in (xmm or {}).items():
            uc.reg_write(X.UC_X86_REG_XMM0 + i, int.from_bytes(v.ljust(16, b"\0"), "little"))
        result = Result(0)
        state = {"prev": None, "prev_size": 0}

        def inside(pc):
            return any(a <= pc < b for a, b in ranges)

        def on_code(uc, pc, size, _):
            result.steps += 1
            if pc == RET:
                uc.emu_stop()
                return
            if inside(pc):
                state["prev"], state["prev_size"] = pc, size
                return
            # Out of the function: a call (its return address is on the
            # stack) or a tail jump (the caller's is).
            rsp = uc.reg_read(X.UC_X86_REG_RSP)
            ret = struct.unpack("<Q", uc.mem_read(rsp, 8))[0]
            prev = state["prev"]
            kind = "call" if prev is not None and ret == prev + state["prev_size"] else "jmp"
            regs = [uc.reg_read(r) for r in (X.UC_X86_REG_RCX, X.UC_X86_REG_RDX, X.UC_X86_REG_R8, X.UC_X86_REG_R9)]
            stack = list(struct.unpack("<6Q", uc.mem_read(rsp + 0x28, 48)))
            c = Call(pc, regs + stack, kind)
            result.calls.append(c)
            value = answer(c, self) if answer else 0
            uc.reg_write(X.UC_X86_REG_RAX, (value or 0) & (2**64 - 1))
            uc.reg_write(X.UC_X86_REG_RSP, rsp + 8)
            uc.reg_write(X.UC_X86_REG_RIP, ret)

        def on_write(uc, access, at, size, value, _):
            if HEAP <= at < HEAP + HEAP_SIZE or self.exe.section(at):
                result.writes.append((at, size, value & ((1 << (8 * size)) - 1)))

        hooks = [uc.hook_add(unicorn.UC_HOOK_CODE, on_code), uc.hook_add(unicorn.UC_HOOK_MEM_WRITE, on_write)]
        try:
            uc.emu_start(fn, RET + 1, count=limit)
        finally:
            for h in hooks:
                uc.hook_del(h)
        if uc.reg_read(X.UC_X86_REG_RIP) != RET and result.steps >= limit:
            raise RuntimeError(f"{fn:#x}: still running after {limit} instructions")
        result.rax = uc.reg_read(X.UC_X86_REG_RAX)
        result.xmm0 = uc.reg_read(X.UC_X86_REG_XMM0).to_bytes(16, "little")
        return result
