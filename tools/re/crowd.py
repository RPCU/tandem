"""The crowd's managers and their agents, live (read-only; engine/vehicles.md §13.192).

    GAME_PID=1234 tools/re/run tools/re/crowd.py [-all]

Each crowd manager (gameCommunitySystem +0xD0, managers at +0x640) with its
update switch (+0x248) and its agents (+0xD8, 0x18 bytes each, count +0xE4):
an agent's stub (entry +0x10), the stub's state (+0x30) with its entity
(+0xA8, a raw pointer) and its drop flag (+0xD0). An agent whose entity
pointer is set but is no live entity is the dangling stub the crowd's walk
(0x140469BE8) crashes on once the memory is reused. -all lists every agent.
"""

import struct
import sys

from live import VT, cls, instances, m

COMMUNITY = "gameCommunitySystem"


def entity_of(state):
    entity = m.u64(state + 0xA8) or 0
    if not entity:
        return 0, "none"
    vt = m.u64(entity)
    if vt not in VT:
        return entity, f"NOT AN ENTITY (vtable {vt or 0:#x})"
    if m.u64(entity + 8) != entity:
        return entity, f"{VT[vt]} without its self reference (freed?)"
    status = (m.read(entity + 0x156, 1) or b"\0")[0]
    return entity, f"{cls(entity)} id {m.u64(entity + 0x48)} status {status}"


def main():
    show_all = "-all" in sys.argv
    found = instances(COMMUNITY)
    if not found:
        print("no community system")
        return
    crowd = m.u64(found[0] + 0xD0)
    count = m.u32(crowd + 0x650)
    print(f"community {found[0]:#x}, crowd {crowd:#x}, {count} managers, quests holding it off {m.u32(crowd + 0x6D4)}")
    parked = m.u64(crowd + 0x670)
    print(f"  parked spawner {parked:#x} on {(m.read(parked + 0x9C, 1) or b'?')[0]}")
    for i in range(min(count, 4)):
        manager = m.u64(crowd + 0x640 + 8 * i)
        on = (m.read(manager + 0x248, 1) or b"?")[0]
        vehicles = (m.read(manager + 0x180, 1) or b"?")[0]
        agents, n = m.u64(manager + 0xD8), m.u32(manager + 0xE4)
        target, inrange = struct.unpack("<fi", m.read(manager + 0x1D0, 8))
        idle = m.u32(manager + 0x1E8)
        print(
            f"manager {i} {manager:#x}: on {on}, vehicles {vehicles}, {n} agents, "
            f"target {target:g}, in range {inrange}, idle updates {idle}"
        )
        links = {o: m.u64(manager + o) or 0 for o in (0x108, 0x110, 0x118, 0x138, 0x158, 0x168)}
        print("  " + ", ".join(f"+{o:#x} {v:#x} {cls(v) if v else ''}" for o, v in links.items()))
        if links[0x138]:
            vt = m.u64(links[0x138])
            print(f"  +0x138 vtable {vt:#x}, slot +0x58 {m.u64(vt + 0x58):#x}")
        raw = m.read(agents, 0x18 * n) if n and n < 4096 else b""
        bad = 0
        for k in range(len(raw) // 0x18):
            stub = struct.unpack_from("<Q", raw, 0x18 * k + 0x10)[0]
            if not stub:
                continue
            state = m.u64(stub + 0x30) or 0
            drop = (m.read(state + 0xD0, 1) or b"?")[0] if state else "?"
            entity, what = entity_of(state) if state else (0, "no state")
            dangling = "NOT" in what or "freed" in what
            bad += dangling
            if show_all or dangling:
                mark = "DANGLING " if dangling else ""
                print(f"  {mark}agent {k}: stub {stub:#x} state {state:#x} drop {drop} entity {entity:#x} {what}")
        print(f"  {bad} agent(s) with a dangling entity")


if __name__ == "__main__":
    main()
