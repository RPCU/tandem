"""The vehicle engine features' code checks against an executable: every
byte pattern, call target and digest that plugin/src/engine's vehiclemove,
guards (vehicle teleport, dispose gate), riders, crowd and physics check at
startup, read from their sources and compared with the cached exe
(.cache/re: tools/re/README.md). A line per check; exit 1 on a difference.
Run it after a change to those checks, and first thing on a new game patch
(what differs is what to measure again).

    tools/re/run tools/re/vehicle-code.py [--v250]
"""

import json
import re
import struct
import sys
from pathlib import Path

from mem import CACHE, Exe, ROOT

v250 = "--v250" in sys.argv
base = CACHE / "v2.50" if v250 else CACHE
exe = Exe(base / "Cyberpunk2077.exe")
raw = json.loads((base / "cyberpunk2077_addresses.json").read_text())
A = {}
for e in raw["Addresses"]:
    seg, off = e["offset"].split(":")
    A[int(e["hash"])] = exe.sections[int(seg) - 1][0] + int(off, 16)


FAILED = []


def code(what, a, pat):
    got = exe.read(a, len(pat))
    ok = got == pat
    FAILED.append(what) if not ok else None
    print(f"{'ok  ' if ok else 'DIFF'} {what}: {a:#x} len {len(pat)}" + ("" if ok else f"\n     want {pat.hex()}\n     got  {got.hex()}"))


def arrays(path):
    src = (ROOT / path).read_text()
    src = re.sub(r"//[^\n]*", "", src)
    out = {}
    for m in re.finditer(r"std::array<std::uint8_t,\s*(\w+)>\s*(\w+)\s*\{([^;]*?)\};", src, re.S):
        vals = [int(x, 16) for x in re.findall(r"0x([0-9A-Fa-f]{1,2})\b", m.group(3))]
        out[m.group(2)] = bytes(vals)
    for m in re.finditer(r"std::uint8_t\s+(\w+)\[\]\s*=?\s*\{([^;]*?)\};", src, re.S):
        vals = [int(x, 16) for x in re.findall(r"0x([0-9A-Fa-f]{1,2})\b", m.group(2))]
        out[m.group(1)] = bytes(vals)
    return out


def fn(h, follow=True):
    if h not in A:
        return None
    return exe.follow(A[h]) if follow else A[h]


def fnv(b):
    h = 0xCBF29CE484222325
    for c in b:
        h = ((h ^ c) * 0x100000001B3) & 0xFFFFFFFFFFFFFFFF
    return h


def same(what, h, off, pat, follow=True):
    a = fn(h, follow)
    if a is None:
        print(f"MISSING hash {h}: {what}")
        FAILED.append(what)
        return
    got = exe.read(a + off, len(pat))
    ok = got == pat
    stub = "" if A[h] == a else f" (stub {A[h]:#x})"
    FAILED.append(what) if not ok else None
    print(f"{'ok  ' if ok else 'DIFF'} {what}: hash {h} {a:#x}{stub} +{off:#x} len {len(pat)}" + ("" if ok else f"\n     want {pat.hex()}\n     got  {got.hex()}"))


def digest(what, h, off, size, want):
    a = fn(h)
    if a is None:
        print(f"MISSING hash {h}: {what}")
        FAILED.append(what)
        return
    got = fnv(exe.read(a + off, size))
    FAILED.append(what) if got != want else None
    print(f"{'ok  ' if got == want else 'DIFF'} {what}: hash {h} {a:#x} +{off:#x} size {size:#x} digest {got:016x}")


def calltarget(a):
    b = exe.read(a, 5)
    return exe.follow(a + 5 + struct.unpack_from("<i", b, 1)[0]), b[0]


print("== vehiclemove.cpp")
V = arrays("plugin/src/engine/vehiclemove.cpp")
same("setter read", 2592348558, 0xE, V["kSetterRead"], follow=False)
print("  move:", hex(fn(2933986803) or 0), "stub" if fn(2933986803) != A.get(2933986803) else "direct")

print("== guards.cpp")
G = arrays("plugin/src/engine/guards.cpp")
for k in G:
    pass
same("teleport start", 2250642713, 0, G["kTeleportStart"])
t = fn(2250642713)
for at in (0x23, 0x32):
    tg, op = calltarget(t + at)
    print(f"  teleport call +{at:#x}: op {op:#x} -> {tg:#x} (setter {fn(2592348558):#x})")
same("setter state", 2592348558, 0x0E, G["kSetterState"])
same("setter physics", 2592348558, 0x40, G["kSetterPhysics"])
same("setter part", 2592348558, 0x70, G["kSetterPart"])
# The wide guard: the teleport's reads after the setter, its callees by its own calls.
same("teleport reset", 2250642713, 0x39, G["kTeleportReset"])
place, op = calltarget(t + 0x7E)
code("teleport place call", t + 0x7E, b"\xe8")
code("place transform", place + 0x31, G["kPlaceTransform"])
code("place physics", place + 0x4E, G["kPlacePhysics"])
code("place body call", place + 0x61, b"\xe8")
rigid, op = calltarget(place + 0x61)
code("body vehicle", rigid + 0x12, G["kBodyVehicle"])
code("body rigid", rigid + 0x24, G["kBodyRigid"])
same("scene lock", 3800374702, 0x1B, G["kSceneLock"])
same("scene phase", 3800374702, 0x2A, G["kScenePhase"])
same("remove start", 46405381, 0, G["kRemoveStart"])
same("find start", 2978355632, 0, G["kFindStart"])
for name in ("kSlideStart", "kSlideBaseCode", "kNotifyStart", "kUpdateStart", "kZero", "kCall", "kAttachStart", "kControlHelper", "kControlSetterCall"):
    print("  (array", name, len(G.get(name, b"")), ")")

print("== riders.cpp")
Rr = arrays("plugin/src/engine/riders.cpp")
same("update start", 4031648472, 0, Rr["kUpdateStart"])
same("update clear", 4031648472, 0x7DB, Rr["kUpdateClear"])
same("update append", 4031648472, 0x9B4, Rr["kUpdateAppend"])
same("insphere shape", 2392069372, 0, Rr["kInSphereShape"])
same("insphere code", 2392069372, 0x7E, Rr["kInSphereCode"])
same("spawn spawned", 3339523767, 0x06, Rr["kSpawnSpawned"])
same("spawn rolled", 3339523767, 0x16, Rr["kSpawnRolled"])
same("handler status", 3542819803, 0x16, Rr["kHandlerAppearance"])
same("handler gate", 3542819803, 0x98, Rr["kHandlerRolled"])
h = fn(3542819803)
tg, op = calltarget(h + 0x98 + len(Rr["kHandlerRolled"]) - 1)
print(f"  handler gate jmp op {op:#x} -> {tg:#x} (spawn {fn(3339523767):#x})")
sites = [
    (4174257692, 0x9D, 5, 0x9D, 0x15C, 0x0437CA48279413A6, (0xA2, 0xF4, 0x158, 0xF4)),
    (3528596192, 0x1AE, 10, 0x1AE, 0x334, 0x796492073DC65603, (0x292, 0x1B8, 0x32F, 0x1B8)),
    (326636206, 0x940, 5, 0x940, 0x9C9, 0xD453E43CBCF5209C, (0x947, 0x947, 0x9C5, 0x9A6)),
    (2217678090, 0x15E, 5, 0x15E, 0x1D7, 0x64F4DE6D46C84942, (0x165, 0x165, 0x2E7, 0x1C8)),
    (770118628, 0x391, 10, 0x391, 0x558, 0x54AE8DD8A7880944, (0x4AB, 0x39B, 0x553, 0x39B)),
    (3044219385, 0xB7, 6, 0, 0x12A, 0x04C7DF0B7982D844, (0xBD, 0xBD, 0x127, 0x124)),
    (3044219385, 0x40, 6, 0, 0x12A, 0x04C7DF0B7982D844, (0x46, 0x46, 0x127, 0x124)),
]
for i, (hh, at, taken, frm, to, dg, tg) in enumerate(sites):
    digest(f"site {i}", hh, frm, to - frm, dg)

print("== crowd.cpp")
C = arrays("plugin/src/engine/crowd.cpp")
same("enable all", 2843676965, 0, C["kEnableAllCode"])
same("update count", 1426265232, 0x9D, C["kUpdateCount"])
same("mark head", 951721852, 0x60, C["kMarkHead"])
same("mark tail", 951721852, 0x60 + 15 + 5, C["kMarkTail"])
r = fn(951721852)
if r:
    tg, op = calltarget(r + 0x60 + 15)
    print(f"  mark call op {op:#x} -> {tg:#x} (lock {fn(4056026290):#x})")
digest("spawn", 3508214325, 0, 0x300, 0xE1580C80341E51D3)
digest("manager update", 2024542248, 0, 0x5CE, 0x9E97496D7654C64B)
digest("crowd update", 18551433, 0, 0x461, 0x2A8999D4E5972AD5)
digest("cleanup", 1160780740, 0, 0x4D8, 0x451F2DA8270793D2)
digest("lock", 4056026290, 0, 0x147, 0x0A542AA2026BD07B)
for hh, nm in ((3834778093, "disable req"), (2891845843, "enable req")):
    print(f"  {nm}: {fn(hh) and hex(fn(hh))}")

print("== physics.cpp")
for off, hx, what in (
    (0x15, "458b4e284d8d5e084181f900010000", "slots"),
    (0xD1, "430fb6443138", "slot generations"),
    (0x106, "488bf0bfffff0000896840488d988800000048c7808000000000000000", "queue entries"),
    (0x12B, "4883c3304883ef01", "queue entry size"),
    (0x149, "4b8b8ce640010000", "slot -> queue"),
    (0x175, "488d8e8800000033d241b8d0ff2f00", "queue size"),
):
    same("physics " + what, 2330137828, off, bytes.fromhex(hx), follow=False)
print("  physics system global:", 3885377886 in A and hex(A[3885377886]), exe.section(A.get(3885377886, 0)))

if FAILED:
    print(f"vehicle-code: {len(FAILED)} check(s) differ: {', '.join(FAILED)}")
    sys.exit(1)
print("vehicle-code: ok")
