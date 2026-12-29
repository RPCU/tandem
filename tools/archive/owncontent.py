"""The open-world content a guest may finish in its own world apart from the
host (NCPD activities, Dogtown's, gigs), read from the game's quest phases:
for each, the facts its own phases set when it is done that the rest of the
game reads (a district's bugfixing and community phases, a fixer's loop).
The trip home sets them, with its pin and its journal quest, to make the
guest's own completion stand in its own save
(docs/architecture/quest-carryover.md, "A guest's own content at home").

    python3 -I tools/archive/owncontent.py [--host anya | --offline] [--table FILE]
        [--gig-table FILE] [--people-table FILE]
    python3 -I tools/archive/owncontent.py --offline --check-people

Content is found by its pin: a phase that sets a point-of-interest pin of
minor_activities, sandbox_activities or street_stories to CompletedPhase;
its phases are those that complete that pin alone, and every phase of their
folder when the folder completes no other pin (a district's or a fixer's
phase completing many is no one's). Its facts: those its phases add to
(questSetVar, never a set to 0) whose name ends in `_finished` or `_done`,
that no phase of other content sets, and that a phase outside the content
reads (a district's bugfixing and community phases, a fixer's loop); never
an achievement's guard (`*_achievement_finished`: the district achievement's
count is the game's own bugfixing's, from the journal). Its journal quest:
the one gameJournalQuest entry named as its pin. Keyed at run time by the
last segment of the pin's journal path (JournalEntry.GetId); a name met
twice is left out, said.

A gig's own phases (--gig-table, core/src/own_gig_phases.inc): under each
gig root of dist/exceptions.txt (its `phase … gig` lines, the street
stories), the phase nodes starting a phase of the gig's folder (its pin's
id) that hold the gig's scenes, each by its node path under that root (the
phase node ids, root first) and the resource it starts. Its bugfixing,
cleanup and prestate phases hold none of its scenes and are not among them.
A gig done apart has these refused at home (its scene never set again:
docs/architecture/progression.md, "The graph position").

An NCPD activity's people (--people-table, core/src/own_people.inc): its own
phase, the one phase node under the NCPD activities' root that starts the
phase completing its pin, activates its communities and spawners as it starts
(long before a V comes by) and sends them away at its end. Each it does both
to is listed: made to stand at home, the activity has them sent away too, or
its fight stood there again (quest-carryover.md).
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from collections import defaultdict
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import cr2w  # noqa: E402
import rdar  # noqa: E402

ACTIVITY_ROOT = "base\\open_world\\minor_activities\\open_world_minor_activities.questphase"
BLOCK = r"base\worlds\03_night_city\_compiled\default\blocks\all.streamingblock"
PIN_FOLDERS = ("minor_activities/", "sandbox_activities/", "street_stories/")
SUFFIXES = ("_finished", "_done")


def phases(depot):
    for line in (rdar.CACHE / "paths.txt").read_text().splitlines():
        if not line.endswith(".questphase"):
            continue
        entry = depot.find(line)
        if not entry:
            continue
        try:
            yield line, cr2w.Cr2w(depot.segment(entry))
        except Exception:  # noqa: BLE001 - a file we cannot read is skipped
            continue


def read(file):
    """A phase's completed pins, the journal quests it changes, the facts it
    adds to and the facts it reads."""
    X = file.exports
    pins, quests, sets, reads = set(), set(), set(), set()

    def path_of(handle):
        if isinstance(handle, int) and 0 <= handle < len(X):
            p = X[handle].props
            return p.get("realPath"), p.get("className")
        return None, None

    for x in X:
        p = x.props
        if x.cls == "questJournalChangeMappinPhase_NodeType" and p.get("phase") == "CompletedPhase":
            path, cls = path_of(p.get("path"))
            if path and cls == "gameJournalPointOfInterestMappin" and any(f in path for f in PIN_FOLDERS):
                pins.add(path)
        elif x.cls == "questJournalQuestEntry_NodeType":
            path, cls = path_of(p.get("path"))
            if path and cls == "gameJournalQuest":
                quests.add(path)
        elif x.cls == "questSetVar_NodeType":
            name = p.get("factName")
            exact = bool(p.get("setExactValue", False))
            value = p.get("value", 1)
            if isinstance(name, str) and name and not (exact and value == 0):
                sets.add(name)
        elif x.cls == "questVarComparison_ConditionType":
            name = p.get("factName")
            if isinstance(name, str) and name:
                reads.add(name)
    return pins, quests, sets, reads


def paired(file):
    """The game's own pairing of a pin with its fact: a condition on a fact
    whose branch sets that pin's phase next (a bugfixing phase putting a pin
    back to discovered while its fact is 0). (pin, fact) pairs."""
    X = file.exports
    owner = {}
    for i, x in enumerate(X):
        for s in x.props.get("sockets", []) or []:
            owner[s] = i
    out = set()
    for i, x in enumerate(X):
        if x.cls != "questConditionNodeDefinition":
            continue
        cond = x.props.get("condition")
        if not isinstance(cond, int) or X[cond].cls != "questFactsDBCondition":
            continue
        kind = X[cond].props.get("type")
        if not isinstance(kind, int) or X[kind].cls != "questVarComparison_ConditionType":
            continue
        fact = X[kind].props.get("factName")
        for s in x.props.get("sockets", []) or []:
            for c in X[s].props.get("connections", []) or []:
                j = owner.get(X[c].props.get("destination"))
                if j is None or j == i or X[j].cls != "questJournalNodeDefinition":
                    continue
                t = X[j].props.get("type")
                if isinstance(t, int) and X[t].cls == "questJournalChangeMappinPhase_NodeType":
                    p = X[t].props.get("path")
                    if isinstance(p, int) and isinstance(fact, str) and fact:
                        out.add((X[p].props.get("realPath"), fact))
    return out


def catalogue(depot, log=print):
    info = {}
    pairs = defaultdict(set)
    for path, file in phases(depot):
        info[path.lower()] = read(file)
        for pin, fact in paired(file):
            pairs[pin].add(fact)
    folder = lambda p: p.rsplit("\\", 1)[0]  # noqa: E731
    # Content: a completed pin → the phases completing it, and the other
    # phases of their folder when that folder completes no other pin (a
    # fixer's folder completes many: only its completing phases count).
    content = defaultdict(set)
    folder_pins = defaultdict(set)
    for path, (pins, _, _, _) in info.items():
        for pin in pins:
            content[pin].add(path)
            folder_pins[folder(path)].add(pin)
    # A phase completing several pins (a district's street stories, a
    # fixer's) is no content's own: what it sets says nothing of one.
    members = {}
    for pin, completing in content.items():
        own = {folder(p) for p in completing if folder_pins[folder(p)] == {pin}}
        members[pin] = {p for p in completing if info[p][0] == {pin}} | {
            p for p in info if folder(p) in own
        }
    # Every journal quest by the last segment of its path (a gig's is its
    # pin's name).
    quests_by_name = defaultdict(set)
    for _, (_, quests, _, _) in info.items():
        for q in quests:
            quests_by_name[q.rsplit("/", 1)[-1]].add(q)
    setters = defaultdict(set)  # fact → pins whose phases set it
    for pin, paths in members.items():
        for p in paths:
            for fact in info[p][2]:
                setters[fact].add(pin)
    readers = defaultdict(set)  # fact → phases reading it
    for p, (_, _, _, reads) in info.items():
        for fact in reads:
            readers[fact].add(p)
    rows, ids = [], defaultdict(list)
    for pin, paths in sorted(members.items()):
        facts = sorted(
            f
            for p in paths
            for f in info[p][2]
            if f.endswith(SUFFIXES)
            and "achievement" not in f
            and setters[f] == {pin}
            and readers[f] - paths
        )
        # And whatever fact the game itself pairs with this pin.
        facts += [f for f in pairs.get(pin, ()) if f.endswith(SUFFIXES) and "achievement" not in f]
        # The content's own quest: the one journal quest named as its pin.
        name = pin.rsplit("/", 1)[-1]
        named = quests_by_name.get(name, set())
        quest = next(iter(named)) if len(named) == 1 else ""
        gig = "street_stories/" in pin
        rows.append((name, "gig" if gig else "activity", pin, quest, sorted(set(facts))))
        ids[name].append(pin)
    twice = {n for n, pins in ids.items() if len(pins) > 1}
    for n in sorted(twice):
        log(f"owncontent: {n} names {len(ids[n])} pins, left out")
    rows = [r for r in rows if r[0] not in twice]
    log(
        f"owncontent: {len(rows)} pieces of content ({sum(r[1] == 'gig' for r in rows)} gigs),"
        f" {sum(1 for r in rows if not r[4])} with no fact of their own,"
        f" {sum(1 for r in rows if r[1] == 'gig' and not r[3])} gigs with no quest found"
    )
    return rows


def table(rows) -> str:
    out = [
        "// Generated by tools/archive/owncontent.py from the 2.51 game data (base game",
        "// and Phantom Liberty): do not edit. docs/architecture/quest-carryover.md,",
        '// "A guest\'s own content at home".',
        "// {pin id, gig, pin journal path, journal quest path (\"\": none), its facts}.",
    ]
    for name, kind, pin, quest, facts in rows:
        gig = "true" if kind == "gig" else "false"
        out.append(f'TANDEM_OWN_CONTENT("{name}", {gig}, "{pin}", "{quest}", "{"|".join(facts)}")')
    return "\n".join(out) + "\n"


def gig_roots(exceptions: Path) -> list[str]:
    """The gig roots: the exception file's `phase PATH gig` lines."""
    roots = []
    for line in exceptions.read_text().splitlines():
        words = line.split("#", 1)[0].split()
        if len(words) == 3 and words[0] == "phase" and words[2] == "gig":
            roots.append(words[1])
    return roots


def walk(depot, root, log=print):
    """Every phase node under a root phase (its node path, the resource it
    starts) and every scene node (the path of its phase, its scene file). A
    phase node's own graph (cooked inline) is walked when it holds more
    than its input and output, else the resource it names."""
    files = {}

    def load(path):
        if path not in files:
            entry = depot.find(path)
            try:
                files[path] = cr2w.Cr2w(depot.segment(entry)) if entry else None
            except Exception:  # noqa: BLE001 - unreadable: said, not walked
                files[path] = None
            if files[path] is None:
                log(f"owncontent: {path} not read")
        return files[path]

    phases, scenes = [], []

    def graph(X, handle, path):
        for node in X[handle].props.get("nodes", []) or []:
            x = X[node]
            p = x.props
            if x.cls == "questSceneNodeDefinition":
                scenes.append((path, str(p.get("sceneFile", ""))))
            if x.cls != "questPhaseNodeDefinition":
                continue
            child = path + (int(p.get("id", 0)),)
            res = str(p.get("phaseResource", "") or "")
            phases.append((child, res))
            inline = p.get("phaseGraph")
            if isinstance(inline, cr2w.Handle) and 0 <= inline < len(X):
                inner = X[inline].props.get("nodes", []) or []
                bare = all(
                    X[n].cls in ("questInputNodeDefinition", "questOutputNodeDefinition") for n in inner
                )
                if inner and (not bare or not res):
                    graph(X, inline, child)
                    continue
            if res:
                f = load(res)
                if f is not None:
                    graph(f.exports, f.exports[0].props["graph"], child)

    f = load(root)
    if f is not None:
        graph(f.exports, f.exports[0].props["graph"], ())
    return phases, scenes


def gig_phases(depot, gigs, roots, log=print):
    """(gig id, root, node path, resource) of each gig's own phases."""
    out = []
    walked = [(root,) + walk(depot, root, log) for root in roots]
    for gid in gigs:
        folder = "\\" + gid.lower() + "\\"
        found = []
        for root, phases, scenes in walked:
            mine = [(path, res) for path, res in phases if folder in res.lower()]
            tops = [
                (path, res)
                for path, res in mine
                if not any(len(q) < len(path) and path[: len(q)] == q for q, _ in mine)
            ]
            held = [s for s, f in scenes if folder in f.lower()]
            for path, res in tops:
                if any(s[: len(path)] == path for s in held):
                    found.append((gid, root, path, res))
        if not found:
            log(f"owncontent: gig {gid}: no phase of its folder holds its scenes")
        out += found
    log(f"owncontent: {len(out)} gig phases for {len({r[0] for r in out})} of {len(gigs)} gigs")
    return out


def gig_table(rows) -> str:
    out = [
        "// Generated by tools/archive/owncontent.py from the 2.51 game data (base game",
        "// and Phantom Liberty): do not edit. docs/architecture/progression.md, \"The",
        '// graph position". {gig id, its root\'s resource path hash, node path under',
        "// that root, the resource the phase node starts (its hash, its path)}.",
    ]
    for gid, root, path, res in rows:
        dotted = ".".join(str(i) for i in path)
        escaped = res.replace("\\", "\\\\")
        out.append(
            f'TANDEM_OWN_GIG_PHASE("{gid}", 0x{rdar.fnv1a64(root):016x}ull, "{dotted}",'
            f' 0x{rdar.fnv1a64(res):016x}ull, "{escaped}")'
        )
    return "\n".join(out) + "\n"


def switched(file):
    """The communities ("c REF") and spawners ("s REF") a phase activates, and
    those it deactivates."""
    on, off = set(), set()
    kinds = {"questCommunityTemplate_NodeType": "c", "questSpawner_NodeType": "s"}
    for x in file.exports:
        ref = str(x.props.get("spawnerReference", "") or "")
        # (one entry of a community alone says nothing of the rest)
        if x.cls not in kinds or not ref or x.props.get("communityEntryName"):
            continue
        action = x.props.get("action")
        if action in ("Activate", "Reactivate"):
            on.add(f"{kinds[x.cls]} {ref}")
        elif action == "Deactivate":
            off.add(f"{kinds[x.cls]} {ref}")
    return on, off


def people(depot, rows, root=ACTIVITY_ROOT, log=print):
    """(activity id, its communities and spawners), those it switches on and
    off, in its own phase and the phases that names."""
    under = {res.lower() for _, res in walk(depot, root, log)[0] if res}
    completes = defaultdict(set)
    for path, file in phases(depot):
        if path.lower() in under:
            pins = read(file)[0]
            if len(pins) == 1:
                completes[next(iter(pins))].add(path)
    out, owners = [], defaultdict(set)
    for name, kind, pin, _, _ in rows:
        own = completes.get(pin, set())
        if kind == "gig" or not own:
            continue
        on, off, todo, seen = set(), set(), sorted(own), set()
        while todo:
            path = todo.pop()
            if path.lower() in seen:
                continue
            seen.add(path.lower())
            entry = depot.find(path)
            if not entry:
                continue
            file = cr2w.Cr2w(depot.segment(entry))
            a, b = switched(file)
            on |= a
            off |= b
            todo += [
                str(x.props.get("phaseResource"))
                for x in file.exports
                if x.cls == "questPhaseNodeDefinition" and str(x.props.get("phaseResource", "") or "")
            ]
        for ref in on & off:
            owners[ref].add(name)
        out.append((name, on & off))
    out = [(name, sorted(r for r in refs if len(owners[r]) == 1)) for name, refs in out]
    out = [row for row in out if row[1]]
    log(f"owncontent: {sum(len(r) for _, r in out)} communities and spawners of {len(out)} activities")
    return out


def people_table(rows) -> str:
    out = [
        "// Generated by tools/archive/owncontent.py from the 2.51 game data (base game):",
        "// do not edit. docs/architecture/quest-carryover.md, \"A guest's own content at",
        '// home". {activity id, "c COMMUNITY|s SPAWNER|..." its own phase switches}.',
    ]
    out += [f'TANDEM_OWN_PEOPLE("{name}", "{"|".join(refs)}")' for name, refs in rows]
    return "\n".join(out) + "\n"


def node_id(ref) -> int:
    """A node ref's global id: FNV-1a 64 as written, without the '#' of an
    alias (RED4ext.SDK NodeRef::Hash)."""
    h = 0xCBF29CE484222325
    for byte in ref.replace("#", "").encode():
        h = ((h ^ byte) * 0x100000001B3) & 0xFFFFFFFFFFFFFFFF
    return h


# Named by a phase, placed in no sector that is always loaded or a quest's:
# never found at run time, so never waited for in vain but every 5 s.
UNPLACED = {"#ma_jpn_08_after_ncpd_com", "#nid_07_car"}


def check_people(depot, table):
    """Every reference of own_people.inc against the world: a "$/" one is a
    node's path, a "#" one the alias a placed node's path ends in; a
    community's id is in the world's community registry
    (worldCommunityRegistryNode, an always loaded sector's). One the registry
    lacks is a spawner's node, which the scripts look for next
    (OwnContent.reds IsSpawner). Returns what does not resolve."""
    refs = [r.split(" ", 1) for row in re.findall(r'^TANDEM_OWN_PEOPLE\("[^"]+", "([^"]+)"\)', table, re.M) for r in row.split("|")]
    aliases = {ref for _, ref in refs if ref.startswith("#")}
    paths, communities = defaultdict(set), set()
    for sector in cr2w.Cr2w(depot.read(BLOCK)).root().props["descriptors"]:
        if sector.get("category") not in ("AlwaysLoaded", "Quest"):
            continue
        data = depot.read(sector["data"])
        for found in re.findall(rb"\$/[\x21-\x7e]+", data or b""):
            path = found.decode()
            last = path.rsplit("/", 1)[-1]
            if last in aliases:
                paths[last].add(path)
            paths[path].add(path)
        if data and b"worldCommunityRegistryNode" in data:
            for x in cr2w.Cr2w(data).exports:
                if x.cls == "worldCommunityRegistryNode":
                    communities |= {c["communityId"]["entityId"]["hash"] for c in x.props["communitiesData"]}
    bad, spawners = [], 0
    for kind, ref in refs:
        placed = paths.get(ref, set())
        known = any(node_id(path) in communities for path in placed | {ref})
        if ref in UNPLACED:
            continue
        if not placed and not known:
            bad.append(f"{kind} {ref}")
        elif kind == "c" and not known:
            spawners += 1
    print(
        f"owncontent: {len(refs)} references, {len(bad)} unresolved, {len(UNPLACED)} known unplaced, "
        f"{spawners} community node(s) of a spawner; {len(communities)} communities in the registry"
    )
    return bad


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--host", default=rdar.HOST)
    parser.add_argument("--offline", action="store_true", help="the archive cache alone")
    parser.add_argument("--table", default="core/src/own_catalog.inc")
    parser.add_argument("--gig-table", default="core/src/own_gig_phases.inc")
    parser.add_argument("--people-table", default="core/src/own_people.inc")
    parser.add_argument("--exceptions", default="dist/exceptions.txt")
    parser.add_argument("--asked", help="(--offline) where to write what was read of the cache")
    parser.add_argument("--check-people", action="store_true", help="that table's references against the world's nodes")
    args = parser.parse_args()
    depot = rdar.CachedDepot() if args.offline else rdar.Depot(args.host)
    if args.check_people:
        bad = check_people(depot, Path(args.people_table).read_text())
        sys.exit("\n".join(f"unresolved: {ref}" for ref in bad) if bad else 0)
    rows = catalogue(depot)
    Path(args.table).write_text(table(rows))
    gigs = [r[0] for r in rows if r[1] == "gig"]
    Path(args.gig_table).write_text(gig_table(gig_phases(depot, gigs, gig_roots(Path(args.exceptions)))))
    if args.asked:
        Path(args.asked).write_text(json.dumps(depot.asked))
    Path(args.people_table).write_text(people_table(people(depot, rows)))


if __name__ == "__main__":
    main()
