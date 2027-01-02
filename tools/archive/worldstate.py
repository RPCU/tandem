"""What the quests set in the world, read from the game's quest phases: the
community entries and spawners they switch, the world nodes they show or
hide, the prefab variants they toggle, and the facts they read and write;
each by whether the phase is one a frozen guest keeps running (the open
world's, by the freeze's own list and every phase under one) or a story
phase (frozen on a guest). docs/architecture/story.md, "The host's world".

    python3 -I tools/archive/worldstate.py [--host anya] [--json FILE] [--table FILE]
    python3 -I tools/archive/worldstate.py --from-json [--json FILE] --table FILE

--json writes everything found (~/.cache/tandem/archive/worldstate.json);
--from-json reads it back instead of the archives (no game machine);
--table writes the classified catalogue core compiles in
(core/src/host_world_catalog.inc).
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

# The phases a frozen guest keeps running (world and activity phase lines of
# dist/exceptions.txt, which tools/exceptions.py holds these to; Dogtown's
# twins are under the prefixes below), and every phase they include.
RUNNING_ROOTS = [
    "base\\open_world\\city_scenes\\open_world_city_scenes.questphase",
    "base\\open_world\\community\\global_phase\\open_world_global_commuinity_phase.questphase",
    "base\\open_world\\fixers\\open_world_fixers.questphase",
    "base\\open_world\\phases\\city_entities\\city_entities.questphase",
    "base\\open_world\\vendors\\open_world_vendors.questphase",
    "base\\quest\\bugfixing\\open_world_bugfixing.questphase",
    "base\\open_world\\minor_activities\\open_world_minor_activities.questphase",
    "base\\quest\\minor_quests\\mq000\\phases\\mq000_vs_apartment_interactions.questphase",
    "base\\quest\\minor_quests\\mq000\\phases\\mq000_vs_apartment_decorations.questphase",
    "dlc\\dlc6_apart\\phases\\dlc6_apart_judy_apartment.questphase",
]
# Paths that are the open world's by their place in the depot: phases the
# freeze meets under an open-world one at run time. Counted as running so
# that nothing they read is ever overlaid.
RUNNING_PREFIXES = ("base\\open_world\\", "ep1\\openworld\\", "ep1\\open_world\\")


def fnv(path: str) -> int:
    return rdar.fnv1a64(path.lower().replace("/", "\\"))


def read_phases(depot):
    classes = json.loads((rdar.CACHE / "classes.json").read_text())
    names = {}
    paths = rdar.CACHE / "paths.txt"
    if paths.exists():
        for line in paths.read_text().splitlines():
            names[fnv(line)] = line
    for kind in ("questQuestPhaseResource", "questQuestResource"):
        for h in classes.get(kind, []):
            entry = depot.find(h)
            if not entry:
                continue
            try:
                file = cr2w.Cr2w(depot.segment(entry))
            except Exception:  # noqa: BLE001 - a file we cannot read is skipped
                continue
            yield names.get(h, f"{h:016x}"), file


# The node classes of a router's graph, mirrored from core story::kGatingNodes
# (story.hpp): a phase whose root graph holds only these runs its own nodes
# on a frozen guest (story::Router).
GATING_NODES = (
    "questInputNodeDefinition",
    "questOutputNodeDefinition",
    "questPhaseNodeDefinition",
    "questPauseConditionNodeDefinition",
    "questConditionNodeDefinition",
    "questLogicalHubNodeDefinition",
    "questLogicalAndNodeDefinition",
    "questLogicalXorNodeDefinition",
    "questDeletionMarkerNodeDefinition",
    "questWorldDataManagerNodeDefinition",
)


def router_of(file):
    """The phases a phase file starts from its root graph when that graph's
    nodes are all of GATING_NODES (None: not so; a router when one of them
    is the open world's: classify), and the facts its root graph's
    conditions read (its gates)."""
    X = file.exports
    if not X or X[0].cls != "questQuestPhaseResource":
        return None, set()
    graph = X[0].props.get("graph")
    if not isinstance(graph, int) or not 0 <= graph < len(X):
        return None, set()
    nodes = [n for n in X[graph].props.get("nodes", []) or [] if isinstance(n, int) and 0 <= n < len(X)]
    if not nodes or any(X[n].cls not in GATING_NODES for n in nodes):
        return None, set()
    starts = sorted(
        str(X[n].props["phaseResource"]).lower()
        for n in nodes
        if X[n].cls == "questPhaseNodeDefinition" and X[n].props.get("phaseResource")
    )
    gates, seen = set(), set()
    todo = [X[n].props.get("condition") for n in nodes]
    while todo:
        h = todo.pop()
        if isinstance(h, list):
            todo.extend(h)
            continue
        if isinstance(h, dict):
            todo.extend(h.values())
            continue
        if not isinstance(h, cr2w.Handle) or h in seen or not 0 <= h < len(X):
            continue
        seen.add(h)
        p = X[h].props
        for k in ("factName", "factName1", "factName2"):
            if X[h].cls.endswith("Comparison_ConditionType") and isinstance(p.get(k), str) and p[k]:
                gates.add(p[k])
        todo.extend(p.values())
    return starts, gates


def scan(depot):
    phases = {}
    for path, file in read_phases(depot):
        info = {
            "includes": set(),
            "reads": set(),
            "writes": set(),
            "communities": set(),
            "nodes": set(),
            "variants": set(),
            "prefabs": set(),
            "spawners": set(),
        }
        for imp in file.imports:
            if imp.path.lower().endswith(".questphase"):
                info["includes"].add(imp.path.lower())
        for e in file.exports:
            p = e.props
            for listed in ("phasePrefabs", "phaseInstancePrefabs"):
                for item in p.get(listed) or []:
                    if isinstance(item, dict) and isinstance(item.get("prefabNodeRef"), str):
                        info["prefabs"].add(item["prefabNodeRef"])
            if e.cls == "questVarComparison_ConditionType":
                if isinstance(p.get("factName"), str) and p["factName"]:
                    info["reads"].add(p["factName"])
            elif e.cls == "questVarVsVarComparison_ConditionType":
                for k in ("factName1", "factName2"):
                    if isinstance(p.get(k), str) and p[k]:
                        info["reads"].add(p[k])
            elif e.cls == "questSetVar_NodeType":
                if isinstance(p.get("factName"), str) and p["factName"]:
                    info["writes"].add(p["factName"])
            elif e.cls == "questCommunityTemplate_NodeType":
                ref = p.get("spawnerReference")
                if isinstance(ref, str) and ref:
                    info["communities"].add(
                        (
                            ref,
                            str(p.get("communityEntryName", "None")),
                            str(p.get("communityEntryPhaseName", "None")),
                            str(p.get("action", "Undefined")),
                        )
                    )
            elif e.cls == "questSpawner_NodeType":
                if isinstance(p.get("spawnerReference"), str) and p["spawnerReference"]:
                    info["spawners"].add(p["spawnerReference"])
            elif e.cls == "questShowWorldNode_NodeType":
                ref = p.get("objectRef")
                if isinstance(ref, str) and ref and not p.get("isPlayer"):
                    info["nodes"].add(ref)
            elif e.cls == "questTogglePrefabVariant_NodeType":
                for item in p.get("params", []) or []:
                    if not isinstance(item, dict):
                        continue
                    ref = item.get("prefabNodeRef")
                    for state in item.get("variantStates", []) or []:
                        if isinstance(state, dict) and isinstance(ref, str):
                            info["variants"].add((ref, str(state.get("name", "None"))))
        info["router"], info["gates"] = router_of(file)
        phases[path.lower()] = info
    return phases


def running_set(phases, quests=True, prefixes=True):
    """`quests` False: no .quest under the prefixes seeds it (a game start's
    root, whose imports are a whole story); `prefixes` False: the roots
    alone (the freeze's own open-world phases)."""
    todo = [p.lower() for p in RUNNING_ROOTS]
    if prefixes:
        todo += [p for p in phases if p.startswith(RUNNING_PREFIXES) and (quests or p.endswith(".questphase"))]
    seen = set()
    while todo:
        p = todo.pop()
        if p in seen:
            continue
        seen.add(p)
        todo.extend(phases.get(p, {}).get("includes", ()))
    return seen


# Facts that are one V's, one install's or one save's, never the host's
# world: lifepath and body, installs and tests, the phone's calls (a call
# set going would ring the guest's own phone), Johnny in V's head, the
# police, romance, the game's own fix-up flags.
NOT_WORLD = re.compile(
    r"^(CP77|CYB|CPEP1|CYBMETA|GOG)|tutorial|debug|^test|_test|testing|e3_20|"
    r"corpo|nomad|street_kid|_female|_male|gender|lifepath|"
    r"^ep1_(installed|preorder|standalone)$|^game_was_loaded$|"
    r"holo|^audio_|_calls_|phone|^sms_|_msg|johnny|wanted|police|prevention|"
    r"romance|sex|lover|kiss|^player_|codex|glossary|message|char_entry|_text|call",
    re.I,
)
CAMEL = re.compile(r"^[A-Z][a-z]+[A-Z]")  # the save's own migration flags (IconicReworkCompleted…)
# A phase that is a cheat or a test, not the game's: its writes do not count.
TEST_PHASE = re.compile(r"\\test\\|debug|cheat|profiling", re.I)


def world_facts(result) -> list[str]:
    return sorted(set(result["facts_world"]) | set(result.get("router_gates", [])))


def not_world(name: str) -> bool:
    return bool(NOT_WORLD.search(name) or CAMEL.search(name))


def classify(phases):
    running = running_set(phases)
    read_running, read_story, write_story, write_running = set(), set(), set(), set()
    write_running_phase = set()  # by a running .questphase (not a .quest's declaration)
    for path, info in phases.items():
        if path in running and path.endswith(".questphase") and not TEST_PHASE.search(path):
            write_running_phase |= info["writes"]
    comm = defaultdict(lambda: {"story": set(), "running": set(), "phases": set()})
    nodes = defaultdict(set)
    variants = defaultdict(set)
    prefabs = defaultdict(set)
    spawners = defaultdict(set)
    for path, info in phases.items():
        side = "running" if path in running else "story"
        (read_running if side == "running" else read_story).update(info["reads"])
        (write_running if side == "running" else write_story).update(info["writes"])
        for ref, entry, phase, _action in info["communities"]:
            comm[(ref, entry)][side].add(path)
            if phase not in ("", "None"):
                comm[(ref, entry)]["phases"].add(phase)
        for ref in info["nodes"]:
            nodes[ref].add(side)
        for key in info["variants"]:
            variants[key].add(side)
        for ref in info["prefabs"]:
            prefabs[ref].add(side)
        for ref in info["spawners"]:
            spawners[ref].add(side)
    # The world-visible facts: the host's story writes them and the open
    # world a frozen guest keeps running reads them (the gates, the city's
    # communities, the vendors, the street stories' unlocks): set on the
    # guest, its own open-world phases build the host's world. Not one a
    # running phase also writes (two writers would fight), nor one that is
    # a V's, an install's or a save's (NOT_WORLD).
    world = sorted(f for f in (write_story & read_running) - write_running_phase if not not_world(f))
    # A router's gates (a phase whose root graph only gates, GATING_NODES,
    # and starts an open-world phase; the facts its own conditions read)
    # that the story writes are the host's world's too, unless an open-world
    # phase writes them: a phase of the running set but those it holds only
    # through a .quest's imports (a game start's root, as
    # ep1\openworld\ep1_open_world.quest, imports a whole story: its phases
    # wait on a guest). So ep1_open_world's ep1_active, which mq303 also
    # writes, a minor quest reached only that way.
    strict = running_set(phases, quests=False)
    story_writes, open_writes = set(), set()
    for path, info in phases.items():
        if TEST_PHASE.search(path):
            continue
        if path not in running:
            story_writes |= info["writes"]
        if path in strict and path.endswith(".questphase"):
            open_writes |= info["writes"]
    # (A phase of the freeze's own open world runs whole: no router.)
    listed = running_set(phases, prefixes=False)
    gates = set()
    for path, info in phases.items():
        if path not in listed and any(s in strict for s in info.get("router") or ()):
            gates |= info.get("gates", set())
    router_gates = sorted(f for f in (gates & story_writes) - open_writes if not not_world(f))
    return {
        "router_gates": router_gates,
        "running": sorted(running),
        "facts_world": world,
        "facts_story_only": sorted((write_story | read_story) - read_running - write_running),
        "communities": {
            f"{ref}#{entry}": {
                "story": len(v["story"]),
                "running": len(v["running"]),
                "phases": sorted(v["phases"]),
            }
            for (ref, entry), v in comm.items()
        },
        "nodes": {ref: sorted(s) for ref, s in nodes.items()},
        "variants": {f"{r}#{n}": sorted(s) for (r, n), s in variants.items()},
        "spawners": {ref: sorted(s) for ref, s in spawners.items()},
        "prefabs": {ref: sorted(s) for ref, s in prefabs.items()},
    }


def story_entries(result):
    """The community entries only story phases switch (entry None: the
    whole community), with the phases they set."""
    out = []
    for key, v in sorted(result["communities"].items()):
        if v["story"] and not v["running"]:
            ref, entry = key.rsplit("#", 1)
            out.append((ref, entry, v["phases"]))
    return out


def story_spawners(result):
    """The population spawners only story phases switch (one NPC or car each),
    but those a community node names too (story_entries has them)."""
    communities = {key.rsplit("#", 1)[0] for key in result["communities"]}
    return sorted(
        r
        for r, s in result.get("spawners", {}).items()
        if s == ["story"] and not r.startswith("~") and r not in communities
    )


def story_nodes(result):
    """The world nodes only story phases show or hide, and the (prefab,
    variant) pairs only they toggle. A relative ref (`~/`) names a node
    from its phase's own prefab: outside that phase it names nothing, so it
    is left out."""
    nodes = sorted(r for r, s in result["nodes"].items() if s == ["story"] and not r.startswith("~"))
    variants = sorted(
        tuple(k.rsplit("#", 1)) for k, s in result["variants"].items() if s == ["story"] and not k.startswith("~")
    )
    return nodes, variants


def story_prefabs(result):
    """The quest prefabs only story phases stream in (phasePrefabs)."""
    return sorted(r for r, s in result.get("prefabs", {}).items() if s == ["story"] and not r.startswith("~"))


def table(result) -> str:
    """The catalogue core compiles in (core/src/host_world_catalog.inc):
    the world-visible facts, the community entries only the story
    switches, with the phases it sets them to, and the world nodes and
    prefab variants only the story shows, hides or toggles."""
    out = [
        "// Generated by tools/archive/worldstate.py from the 2.51 game data (base game",
        "// and Phantom Liberty): do not edit. docs/architecture/story.md, \"The host's world\".",
        "// Facts: the host's story writes them, the open world a frozen guest runs reads them",
        "// (and a router's gates: story::Router).",
    ]
    for name in world_facts(result):
        out.append(f'TANDEM_WORLD_FACT("{name}")')
    out.append("// Community entries only story phases switch: {node ref, entry, its phases}.")
    for ref, entry, phases in story_entries(result):
        names = "|".join(phases)
        out.append(f'TANDEM_WORLD_ENTRY("{ref}", "{entry}", "{names}")')
    out.append("// Population spawners only story phases switch: {node ref}.")
    for ref in story_spawners(result):
        out.append(f'TANDEM_WORLD_SPAWNER("{ref}")')
    nodes, variants = story_nodes(result)
    out.append("// World nodes only story phases show or hide: {node ref}.")
    for ref in nodes:
        out.append(f'TANDEM_WORLD_NODE("{ref}")')
    out.append("// Prefab variants only story phases toggle: {prefab ref, variant}.")
    for ref, name in variants:
        out.append(f'TANDEM_WORLD_VARIANT("{ref}", "{name}")')
    out.append("// Quest prefabs only story phases stream in: {prefab ref}.")
    for ref in story_prefabs(result):
        out.append(f'TANDEM_WORLD_QUEST_PREFAB("{ref}")')
    return "\n".join(out) + "\n"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--host", default=rdar.HOST)
    parser.add_argument("--json", default=str(rdar.CACHE / "worldstate.json"))
    parser.add_argument("--table", default="")
    parser.add_argument("--from-json", action="store_true")
    args = parser.parse_args()
    if args.from_json:
        result = json.loads(Path(args.json).read_text())
    else:
        depot = rdar.Depot(args.host)
        result = classify(scan(depot))
        Path(args.json).write_text(json.dumps(result, indent=1))
    c = result["communities"]
    print(
        f"worldstate: {len(result['running'])} running phases;"
        f" facts: {len(world_facts(result))} world-visible, {len(result['facts_story_only'])} story-only;"
        f" community entries: {sum(1 for v in c.values() if v['story'] and not v['running'])} story-only,"
        f" {sum(1 for v in c.values() if v['story'] and v['running'])} both,"
        f" {sum(1 for v in c.values() if not v['story'])} running-only;"
        f" nodes: {sum(1 for s in result['nodes'].values() if s == ['story'])} story-only of {len(result['nodes'])};"
        f" variants: {sum(1 for s in result['variants'].values() if s == ['story'])} story-only of {len(result['variants'])};"
        f" spawners: {len(story_spawners(result))} story-only of {len(result.get('spawners', {}))};"
        f" quest prefabs: {len(story_prefabs(result))} story-only of {len(result.get('prefabs', {}))}"
    )
    if args.table:
        Path(args.table).write_text(table(result))


if __name__ == "__main__":
    main()
