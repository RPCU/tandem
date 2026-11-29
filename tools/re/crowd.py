"""The crowd's managers and their agents, live (read-only; engine/vehicles.md §13.192).

    GAME_PID=1234 tools/re/run tools/re/crowd.py [-all]
    GAME_PID=1234 tools/re/run tools/re/crowd.py -watch SECONDS

Each crowd manager (gameCommunitySystem +0xD0, managers at +0x640) with its
update switch (+0x248) and its agents (+0xD8, 0x18 bytes each, count +0xE4):
an agent's stub (entry +0x10), the stub's state (+0x30) with its entity
(+0xA8, a raw pointer) and its drop flag (+0xD0). An agent whose entity
pointer is set but is no live entity is the dangling stub the crowd's walk
(0x140469BE8) crashes on once the memory is reused. -all lists every agent.

-watch polls the agents for SECONDS (one line a second, and one per event):
each agent's entity as last seen alive (class, id, status), so an agent that
turns dangling is named by what its entity was and when it was last alive;
an agent that leaves a manager's list is said too (dropped, with its entity
alive or gone). Its verdict line: `crowd watch: N dangling`.
"""

import struct
import sys
import time

from live import TYPE, VT, cls, instances, m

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


def alive_head(entity, head):
    """(class, id, status) of a live entity from its first 0x160 bytes, else None."""
    if not head:
        return None
    vt, self_ref = struct.unpack_from("<QQ", head)
    if vt not in VT or self_ref != entity:
        return None
    kind = TYPE.get(struct.unpack_from("<Q", head, 0x30)[0]) or VT[vt]
    return kind, struct.unpack_from("<Q", head, 0x48)[0], head[0x156]


def alive(entity):
    return alive_head(entity, m.read(entity, 0x160) if entity else None)


def poll(crowd):
    """Every manager's agents: [(manager, k, stub, state, entity, drop, info)], read in
    three pipelined rounds (stubs, states, entities)."""
    out = []
    count = min(m.u32(crowd + 0x650) or 0, 4)
    managers = [m.u64(crowd + 0x640 + 8 * i) or 0 for i in range(count)]
    heads = m.reads([(mg + 0xD8, 0x10) for mg in managers])
    arrays = []
    for h in heads:
        # +0xD8 the array, +0xE4 its count
        agents, n = (struct.unpack_from("<Q", h)[0], struct.unpack_from("<I", h, 0xC)[0]) if h else (0, 0)
        arrays.append((agents, n if n < 4096 else 0))
    raws = m.reads([(a, 0x18 * n) for a, n in arrays])
    stubs = []
    for i, raw in enumerate(raws):
        for k in range(len(raw or b"") // 0x18):
            stubs.append((i, k, struct.unpack_from("<Q", raw, 0x18 * k + 0x10)[0]))
    states = m.reads([(s + 0x30, 8) for _, _, s in stubs])
    states = [struct.unpack("<Q", b)[0] if b else 0 for b in states]
    tails = m.reads([(st + 0xA8, 0x30) for st in states])
    ents = [struct.unpack_from("<Q", t)[0] if t else 0 for t in tails]
    bodies = m.reads([(e, 0x160) for e in ents])
    for (i, k, stub), state, tail, entity, body in zip(stubs, states, tails, ents, bodies):
        if not tail:
            continue
        out.append((i, k, stub, state, entity, tail[0x28], alive_head(entity, body)))
    return count, out


def watch(crowd, seconds):
    """Poll every manager's agents; say each agent that turns dangling or leaves."""
    seen = {}  # (manager, stub) -> [entity, (class, id, status) last alive, when]
    suspect = {}  # (manager, stub) -> entity seen dangling once (a torn read until twice)
    dangling = set()
    start = time.time()
    last_line = 0.0
    first = True
    polls = 0
    while time.time() - start < seconds:
        now = time.time() - start
        count, agents = poll(crowd)
        polls += 1
        here = set()
        totals = [[0, 0, 0] for _ in range(count)]  # agents, detached, dangling
        for i, k, stub, state, entity, drop, info in agents:
            key = (i, stub)
            here.add(key)
            totals[i][0] += 1
            old = seen.get(key)
            if info:
                suspect.pop(key, None)
                totals[i][1] += info[2] != 4
                seen[key] = [entity, info, now]
                if old is None and not first:
                    print(f"{now:7.2f} manager {i} new agent {k}: {info[0]} id {info[1]} status {info[2]}")
                elif old and old[1][2] != info[2] and i == 0:
                    print(f"{now:7.2f} manager {i} agent {k} {info[0]} id {info[1]} status {old[1][2]} -> {info[2]}")
                continue
            if not entity:
                continue
            if suspect.get(key) != entity:
                suspect[key] = entity
                continue
            totals[i][2] += 1
            if key not in dangling:
                dangling.add(key)
                was = (
                    f"was {old[1][0]} id {old[1][1]} status {old[1][2]}, alive {now - old[2]:.2f} s ago"
                    if old and old[0] == entity
                    else "never seen alive"
                )
                print(
                    f"{now:7.2f} DANGLING manager {i} agent {k}: stub {stub:#x} state {state:#x} "
                    f"entity {entity:#x} drop {drop}: {was}",
                    flush=True,
                )
        for key in [k for k in seen if k not in here]:
            entity, info, when = seen.pop(key)
            suspect.pop(key, None)
            gone = "alive" if alive(entity) else "gone"
            print(f"{now:7.2f} manager {key[0]} dropped {info[0]} id {info[1]} status {info[2]} (its entity {gone})")
        if now - last_line >= 1.0:
            last_line = now
            line = "; ".join(f"{i}: {a} agents, {d} detached, {b} dangling" for i, (a, d, b) in enumerate(totals))
            print(f"{now:7.2f} {line} ({polls} polls)", flush=True)
        first = False
    print(f"crowd watch: {len(dangling)} dangling")


def main():
    show_all = "-all" in sys.argv
    found = instances(COMMUNITY)
    if not found:
        print("no community system")
        return
    crowd = m.u64(found[0] + 0xD0)
    if "-watch" in sys.argv:
        watch(crowd, float(sys.argv[sys.argv.index("-watch") + 1]))
        return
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
