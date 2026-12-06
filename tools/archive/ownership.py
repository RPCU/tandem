"""Whose content a quest phase or a side character's conversation is, read
from the game's own data alone (the journal and the quest graphs), against
the verdicts tandem uses on 2.50 (core openworld::kWorldPhases and its
lists, core/src/conversations.inc): a research aid for removing them
(research docs/research/engine/story.md §13.250).

The generic rule tried for phases: a phase file's own kind is that of the
journal entries its own graph writes (questJournal*_NodeType), by the
gameJournalQuest each belongs to and that quest's type (Main, Side and
Minor: the story; StreetStory: a gig; Contract, CyberPsycho and the
couriers: an activity; Vehicle and Apartment: the world), the majority of
its distinct quests; a point-of-interest pin set to CompletedPhase with no
quest: an activity. From the root down, the outermost phase whose subtree
has no story kind takes its subtree's first kind (gig, activity, world;
none: world) and passes it down; a subtree of story (and world) only is the
story; a mixed one is the story when its own file writes the story, else a
router (its own nodes run, each child by itself).

For conversations: conversations.py's verdicts with a journal write
counted by its entry's quest (any point-of-interest pin none), and with a
fact counted by its readers (a phase whose own kind is the story reads it)
instead of by its name.

    python3 -I tools/archive/ownership.py scan            read every quest phase (cached)
    python3 -I tools/archive/ownership.py phases [DEPTH]  generic vs today's, by folder
    python3 -I tools/archive/ownership.py conversations   generic vs conversations.inc
"""

from __future__ import annotations

import json
import re
import sys
from collections import Counter
from functools import lru_cache
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import cr2w  # noqa: E402
import rdar  # noqa: E402

REPO = Path(__file__).resolve().parents[2]
SCAN = rdar.CACHE / "ownership.json"
JOURNALS = (r"base\journal\cooked_journal.journal", r"ep1\journal\cooked_journal.journal")
ROOTS = (r"base\quest\cyberpunk2077.questphase", r"ep1\quest\ep1.questphase")
CHARACTERS = r"base\quest\default_dialogs.questphase"
KIND = {
    "MainQuest": "Story",
    "SideQuest": "Story",
    "MinorQuest": "Story",
    "StreetStory": "Gig",
    "Contract": "Activity",
    "CyberPsycho": "Activity",
    "CourierQuest": "Activity",
    "CourierSideQuest": "Activity",
    "VehicleQuest": "World",
    "ApartmentQuest": "World",
}
ORDER = ("Story", "Gig", "Activity", "World")
_depot = None


def load(path: str) -> cr2w.Cr2w | None:
    name = f"{rdar.fnv1a64(path):016x}.0"
    cached = rdar.CACHE / "files" / name[:2] / name
    if cached.exists():
        return cr2w.Cr2w(cached.read_bytes())
    global _depot
    if _depot is None:
        _depot = rdar.Depot()
    entry = _depot.find(path)
    return cr2w.Cr2w(_depot.segment(entry)) if entry else None


def journal() -> dict[str, list]:
    """Every journal entry's path -> [class, its quest's path, the quest's type]."""
    out: dict[str, list] = {}
    for resource in JOURNALS:
        c = load(resource)
        X = c.exports

        def walk(handle, prefix, quest):
            e = X[handle]
            path = f"{prefix}/{e.props.get('id', '')}" if prefix else e.props.get("id", "")
            if e.cls == "gameJournalQuest":
                quest = [path, e.props.get("type", "MainQuest")]
            # A point of interest pin: whether its variant has a phase (it
            # can be done) and whether it names a quest.
            variant = (e.props.get("mappinData") or {}).get("typedVariant") if e.cls == "gameJournalPointOfInterestMappin" else None
            phased = isinstance(variant, int) and X[variant].cls == "gamemappinsPhaseVariant"
            out.setdefault(path, [e.cls] + (quest or [None, None]) + [phased, bool(e.props.get("questPath"))])
            for child in e.props.get("entries", []) or []:
                if isinstance(child, int):
                    walk(child, path, quest)

        root = X[c.root().props["entry"]]
        for child in root.props.get("entries", []) or []:
            walk(child, root.props.get("id", "") or "", None)
    return out


def scan():
    phases = {}
    for path in (rdar.CACHE / "paths.txt").read_text().splitlines():
        if not path.endswith(".questphase"):
            continue
        try:
            c = load(path)
        except Exception:  # noqa: BLE001 - a file we cannot read is skipped
            c = None
        if c is None:
            continue
        X = c.exports
        writes, refs, reads = [], [], set()
        for x in X:
            p = x.props
            if x.cls == "questPhaseNodeDefinition" and p.get("phaseResource"):
                refs.append(str(p["phaseResource"]).lower())
            if x.cls == "questVarComparison_ConditionType" and isinstance(p.get("factName"), str):
                reads.add(p["factName"])
            if not x.cls.endswith("_NodeType"):
                continue
            for value in p.values():
                if isinstance(value, int) and 0 <= value < len(X) and X[value].cls == "gameJournalPath":
                    j = X[value].props
                    writes.append([x.cls, j.get("realPath"), j.get("className"), p.get("phase")])
        # The root graph's nodes (story::Router reads them): class, and the
        # phase resource a phase node starts ("" an inline phase).
        graph = X[c.root().props["graph"]].props.get("nodes", []) if "graph" in c.root().props else []
        top = [[X[n].cls, str(X[n].props.get("phaseResource", "") or "").lower()] for n in graph if isinstance(n, int)]
        nodes = Counter(x.cls for x in X if x.cls.endswith(("NodeDefinition", "_NodeType")))
        sets = sorted({x.props["factName"] for x in X if x.cls == "questSetVar_NodeType" and isinstance(x.props.get("factName"), str)})
        phases[path.lower()] = {"writes": writes, "refs": refs, "reads": sorted(reads), "top": top, "nodes": nodes, "sets": sets}
    SCAN.write_text(json.dumps({"journal": journal(), "phases": phases}))
    print(f"{SCAN}: {len(phases)} phases")


DATA = None


def data():
    global DATA
    if DATA is None:
        if not SCAN.exists():
            raise SystemExit(f"{SCAN}: run `scan` first")
        DATA = json.loads(SCAN.read_text())
    return DATA


def quest_of(path: str):
    J = data()["journal"]
    entry = J.get(path or "")
    return (entry[1], entry[2]) if entry and entry[1] else (None, None)


@lru_cache(None)
def own_kind(phase: str) -> str | None:
    info = data()["phases"].get(phase)
    if not info:
        return None
    quests, pin = {}, False
    for cls, path, _, phase_ in info["writes"]:
        quest, kind = quest_of(path)
        if quest:
            quests[quest] = KIND.get(kind, "Story")
        elif cls == "questJournalChangeMappinPhase_NodeType" and phase_ == "CompletedPhase":
            pin = True
    if quests:
        count = Counter(quests.values())
        best = max(count.values())
        return next(k for k in ORDER if count.get(k) == best)
    return "Activity" if pin else None


@lru_cache(None)
def sub_kinds(phase: str, stack: tuple = ()) -> frozenset:
    info = data()["phases"].get(phase)
    if not info or phase in stack:
        return frozenset()
    kinds = {own_kind(phase)} - {None}
    for child in info["refs"]:
        kinds |= sub_kinds(child, stack + (phase,))
    return frozenset(kinds)


def today_lists():
    text = (REPO / "core/include/tandem/openworld.hpp").read_text()
    out = {}
    for kind, name in (("World", "kWorldPhases"), ("Activity", "kActivityPhases"), ("Gig", "kGigPhases")):
        body = text.split(f"std::array {name}{{")[1].split("};")[0]
        out[kind] = {p.lower() for p in re.findall(r'R"\((.*?)\)"', body)}
    story = (REPO / "core/include/tandem/story.hpp").read_text()
    body = story.split("kGatingNodes{")[1].split("};")[0]
    out["Gating"] = set(re.findall(r'"(\w+)"', body))
    return out


def today(lists):
    listed = lists["World"] | lists["Activity"] | lists["Gig"]

    def router(phase):
        # story::Router on the root graph: gating nodes only, one starting
        # a listed phase.
        top = data()["phases"][phase].get("top", [])
        return bool(top) and all(cls in lists["Gating"] for cls, _ in top) and any(r in listed for _, r in top)

    def rule(phase, inherited):
        if inherited:
            return inherited, inherited
        for kind in ("World", "Activity", "Gig"):
            if phase in lists[kind]:
                return kind, kind
        if router(phase):
            return "Router", None
        if phase == CHARACTERS:
            return "Characters", "Characters"
        return "Story", None

    return rule


def generic(phase, inherited):
    if inherited:
        return inherited, inherited
    if phase == CHARACTERS:
        return "Characters", "Characters"
    kinds = sub_kinds(phase)
    if "Story" not in kinds:
        kind = next((k for k in ORDER if k in kinds), "World")
        return kind, kind
    if kinds <= {"Story", "World"}:
        return "Story", "Story"
    return ("Story", None) if own_kind(phase) == "Story" else ("Router", None)


KIND2 = dict(KIND, MinorQuest="Minor")
OPEN = ("Gig", "Activity", "World")


@lru_cache(None)
def signal(phase: str) -> str | None:
    """A file's own kind by its own nodes (the rule of story.md §13.250)."""
    info = data()["phases"].get(phase)
    if not info:
        return None
    quests, pin, other = {}, False, False
    for cls, path, _, phase_ in info["writes"]:
        quest, kind = quest_of(path)
        entry = data()["journal"].get(path or "")
        if quest:
            quests[quest] = KIND2.get(kind, "Story")
        elif cls == "questJournalChangeMappinPhase_NodeType" and phase_ == "CompletedPhase":
            pin = True
        elif entry and len(entry) > 3 and entry[3]:
            pin = True  # a pin that can be done, of no quest: an activity's
        else:
            other = True
    if quests:
        count = Counter(quests.values())
        best = max(count.values())
        return next(k for k in ("Story", "Minor") + OPEN if count.get(k) == best)
    return "Activity" if pin else None


@lru_cache(None)
def weak(phase: str) -> str | None:
    """A journal-less file's kind by its node classes: a call the story's
    (a quest's holocall), a fight an activity (an encounter)."""
    info = data()["phases"][phase]
    nodes = info["nodes"]
    calls = nodes.get("questPhoneManagerNodeDefinition", 0) - nodes.get("questAddRemoveContact_NodeType", 0)
    if calls > 0 and not info["writes"]:
        return "Story"
    if nodes.get("questCombatNodeDefinition", 0):
        return "Activity"
    return None


@lru_cache(None)
def kinds2(phase: str, stack: tuple = ()) -> Counter:
    """Kinds of the files under a phase (itself included), by count."""
    info = data()["phases"].get(phase)
    out = Counter()
    if not info or phase in stack:
        return out
    if signal(phase):
        out[signal(phase)] += 1
    for child in info["refs"]:
        out.update(kinds2(child, stack + (phase,)))
    return out


@lru_cache(None)
def fact_kinds() -> dict:
    """fact -> Counter of the signals of the files that set or read it."""
    out: dict = {}
    for phase, info in data()["phases"].items():
        s = signal(phase)
        if s:
            for fact in set(info["reads"]) | set(info.get("sets", [])):
                out.setdefault(fact, Counter())[s] += 1
    return out


def by_facts(phase: str) -> str | None:
    info = data()["phases"][phase]
    count = Counter()
    for fact in set(info["reads"]) | set(info.get("sets", [])):
        count.update(fact_kinds().get(fact, {}))
    if not count:
        return None
    best = max(count.values())
    return next(k for k in ("Story", "Minor") + OPEN if count.get(k) == best)


def pure(kinds: Counter) -> str | None:
    """A subtree's kind when it holds no story: Minor absorbed by an open-world kind."""
    if kinds.get("Story"):
        return None
    # A minor quest under the activities alone is theirs (Regina's
    # cyberpsychos, a hustle's vehicle quest); among others, the story's.
    if kinds.get("Minor") and [k for k in OPEN if kinds.get(k)] != ["Activity"]:
        return None
    return next((k for k in OPEN if kinds.get(k)), None)


@lru_cache(None)
def weak_count(phase: str, stack: tuple = ()) -> Counter:
    """Its files by their weak kind ("" none)."""
    info = data()["phases"].get(phase)
    if not info or phase in stack:
        return Counter()
    out = Counter([weak(phase) or ""])
    for child in info["refs"]:
        out.update(weak_count(child, stack + (phase,)))
    return out


def weak_kind(phase: str) -> str:
    """A journal-less subtree's kind: the story's when one of its files
    calls, an activity's when at least half of them fight, else the world's."""
    count = weak_count(phase)
    if count.get("Story"):
        return "Story"
    return "Activity" if 2 * count.get("Activity", 0) >= sum(count.values()) else "World"


def generic2(phase, inherited, flavor):
    """(its class, what it passes down) under the nearest router's flavor."""
    if inherited:
        return inherited, inherited
    if phase == CHARACTERS:
        return "Characters", "Characters"
    kinds = kinds2(phase)
    own = signal(phase)
    if not kinds:
        # No journal under it: in the open world, a call the story's, a
        # fight an activity, else the world; elsewhere the story's.
        if flavor != "open":
            return "Story", "Story"
        kind = weak_kind(phase)
        return kind, kind
    p = pure(kinds)
    if p:
        kind = own if own in OPEN else p
        return kind, kind
    if not any(kinds.get(k) for k in OPEN):
        return "Story", "Story"
    return ("Story", None) if own in ("Story", "Minor") else ("Router", None)


@lru_cache(None)
def quests_under(phase: str, stack: tuple = ()) -> frozenset:
    info = data()["phases"].get(phase)
    if not info or phase in stack:
        return frozenset()
    out = {q for q in (quest_of(path) for _, path, _, _ in info["writes"]) if q[0]}
    for child in info["refs"]:
        out |= quests_under(child, stack + (phase,))
    return frozenset(out)


def flavor_of(phase: str) -> str:
    """A router's: the open world's when most quests under it are."""
    kinds = Counter(KIND2.get(t, "Story") for _, t in quests_under(phase))
    story = kinds.get("Story", 0) + kinds.get("Minor", 0)
    return "open" if sum(kinds.get(k, 0) for k in OPEN) > story else "story"


def walk2() -> dict[str, str]:
    phases = data()["phases"]
    out: dict[str, str] = {}
    todo = [(root, None, "story") for root in ROOTS]
    while todo:
        phase, inherited, flavor = todo.pop(0)
        if phase in out or phase not in phases:
            continue
        out[phase], down = generic2(phase, inherited, flavor)
        if out[phase] == "Router":
            flavor = flavor_of(phase)
        todo += [(child, down, flavor) for child in phases[phase]["refs"] if child not in out]
    return out


def walk(rule) -> dict[str, str]:
    phases = data()["phases"]
    out: dict[str, str] = {}
    todo = [(root, None) for root in ROOTS]
    while todo:
        phase, inherited = todo.pop(0)
        if phase in out or phase not in phases:
            continue
        out[phase], down = rule(phase, inherited)
        todo += [(child, down) for child in phases[phase]["refs"] if child not in out]
    return out


def report_phases(depth: int):
    sys.setrecursionlimit(20000)
    a, b = walk(today(today_lists())), walk2()
    same = sum(a[p] == b.get(p) for p in a)
    print(f"{len(a)} phases reached: {same} agree, {len(a) - same} differ")
    for pair, n in sorted(Counter((a[p], b.get(p)) for p in a if a[p] != b.get(p)).items(), key=lambda x: -x[1]):
        print(f"  {n:4} {pair[0]} -> {pair[1]}")
    folders = Counter((a[p], b.get(p), "\\".join(p.split("\\")[:depth])) for p in a if a[p] != b.get(p))
    for (was, now, folder), n in sorted(folders.items(), key=lambda x: -x[1])[:40]:
        print(f"  {n:4} {was:>10} -> {now:10} {folder}")


def report_conversations():
    import conversations as C  # noqa: PLC0415

    phases = data()["phases"]
    readers: dict[str, set] = {}
    for phase, info in phases.items():
        for fact in info["reads"]:
            readers.setdefault(fact, set()).add(phase)
    before = {path: C.Scene(path).classify() for path in C.scenes()}
    by_name = C.story_write

    def journal_by_quest(c, node):
        cls, p = C.props(c, node)
        if cls == "questJournalNodeDefinition":
            _, t = C.props(c, p.get("type"))
            _, path = C.props(c, t.get("path"))
            real = str(path.get("realPath", ""))
            if quest_of(real)[0]:
                return f"journal {real}"
            return None if path.get("className") == "gameJournalPointOfInterestMappin" else f"journal {real}"
        return by_name(c, node)

    def facts_by_readers(c, node):
        cls, p = C.props(c, node)
        if cls == "questFactsDBManagerNodeDefinition":
            _, t = C.props(c, p.get("type"))
            fact = str(t.get("factName", ""))
            story = any(own_kind(r) == "Story" for r in readers.get(fact, set()) - {CHARACTERS.lower()})
            return f"fact {fact}" if story else None
        return journal_by_quest(c, node)

    never = C.Scene.never
    for name, rule in (
        ("journal by its quest, facts by name", journal_by_quest),
        ("journal by its quest, facts by their readers", facts_by_readers),
        ("the run-time rule (journal by its quest, facts by a story quest's first word)", runtime_write),
    ):
        C.story_write = rule
        if rule is runtime_write:
            C.Scene.never = lambda self, option: False
        differ = 0
        for path in C.scenes():
            kind, _, _, closed = C.Scene(path).classify()
            was, _, _, was_closed = before[path]
            if (kind, closed) != (was, was_closed):
                differ += 1
                print(f"  {was:10} -> {kind:10} {path.split(chr(92))[-1]} closed {was_closed} -> {closed}")
        print(f"{name}: {differ} of {len(before)} scenes differ")
    C.story_write = by_name
    C.Scene.never = never


@lru_cache(None)
def story_words() -> frozenset:
    """The first word of every main, side and minor quest's id (core
    conversations::Journal::StoryFact)."""
    out = set()
    for _, quest, kind, *_ in data()["journal"].values():
        if quest and KIND2.get(kind) in ("Story", "Minor"):
            out.add(quest.rsplit("/", 1)[-1].split("_")[0].lower())
    return frozenset(out)


def quest_node(c, node):
    """(core conversations::QuestNode code, its fact or journal path, its journal class)."""
    import conversations as C  # noqa: PLC0415

    cls, p = C.props(c, node)
    kind, t = C.props(c, p.get("type"))
    if cls == "questFactsDBManagerNodeDefinition":
        # A set to an exact 0 (a flag cleared) and the value, as "exact,value".
        return 1, str(t.get("factName", "")), f"{int(bool(t.get('setExactValue', False)))},{t.get('value', 1)}"
    if cls == "questJournalNodeDefinition":
        _, path = C.props(c, t.get("path"))
        return 2, str(path.get("realPath", "")), str(path.get("className", ""))
    if cls == "questPhoneManagerNodeDefinition":
        return (4 if kind == "questAddRemoveContact_NodeType" else 3), "", ""
    if cls == "questItemManagerNodeDefinition":
        return (5 if kind == "questAddRemoveItem_NodeType" else 6), "", ""
    if cls == "questMappinManagerNodeDefinition":
        return 7, "", ""
    if cls == "questRewardManagerNodeDefinition":
        return 8, "", ""
    return 0, "", ""


def runtime_write(c, node):
    code, arg, jcls = quest_node(c, node)
    if code == 1:
        # A story quest's fact (its first word a main, side or minor quest's
        # id's), but a flag cleared (set to exactly 0).
        word = arg.split("_")[0].lower()
        cleared = jcls == "1,0"
        return f"fact {arg}" if word and word in story_words() and not cleared else None
    if code == 2:
        quest = quest_of(arg)[0]
        return f"journal {arg}" if quest or jcls != "gameJournalPointOfInterestMappin" else None
    return f"node {code}" if code in (3, 5, 7, 8) else None


def write_fixture(out: Path):
    """tests/data/conversations-2.50.txt: the journal's quests and every
    scene default_dialogs starts, with the run-time rule's verdict (the
    golden of tests/story_rules_test.cpp)."""
    import conversations as C  # noqa: PLC0415

    lines = [
        "# Generated by tools/archive/ownership.py fixture from 2.50's journals and",
        "# base\\quest\\default_dialogs.questphase's scenes: do not edit.",
        "# J type path | S hash kind closed(node.index,…|-) name | E entries | N id c(hoice)|q(uest)|o options code arg|class | O id name ordinal to…",
    ]
    quests = sorted({(e[1], e[2]) for e in data()["journal"].values() if e[1]})
    types = {t: i for i, t in enumerate(("MainQuest", "SideQuest", "MinorQuest", "StreetStory", "CyberPsycho", "Contract", "VehicleQuest", "ApartmentQuest", "CourierQuest", "CourierSideQuest"))}
    lines += [f"J {types[t]} {q}" for q, t in quests]
    C.story_write = runtime_write
    C.Scene.never = lambda self, option: False
    for path in C.scenes():
        scene = C.Scene(path)
        kind, _, _, closed = scene.classify()
        text = ",".join(f"{n}.{k}" for n, k in closed) if kind == "Mixed" else "-"
        lines.append(f"S {rdar.fnv1a64(path):016x} {kind} {text} {path.split(chr(92))[-1]}")
        lines.append("E " + " ".join(str(e) for e in scene.entries))
        for nid, e in sorted(scene.nodes.items()):
            if e.cls == "scnChoiceNode":
                lines.append(f"N {nid} c {len(e.props.get('options', []))}")
            elif e.cls == "scnQuestNode":
                code, arg, jcls = quest_node(scene.c, e.props.get("questNode"))
                lines.append(f"N {nid} q {code} {arg or '-'}|{jcls or '-'}")
            else:
                lines.append(f"N {nid} o")
            for socket in e.props.get("outputSockets", []):
                s = socket.get("stamp", {})
                to = [str(d["nodeId"]["id"]) for d in socket.get("destinations", [])]
                if to:
                    lines.append(f"O {nid} {s.get('name', 0)} {s.get('ordinal', 0)} " + " ".join(to))
    out.write_text("\n".join(lines) + "\n")
    print(f"{out}: {len(quests)} quests, {len(C.scenes())} scenes")


if __name__ == "__main__":
    what = sys.argv[1] if len(sys.argv) > 1 else ""
    if what == "scan":
        scan()
    elif what == "phases":
        report_phases(int(sys.argv[2]) if len(sys.argv) > 2 else 4)
    elif what == "conversations":
        report_conversations()
    elif what == "fixture":
        write_fixture(REPO / "tests" / "data" / "conversations-2.50.txt")
    else:
        raise SystemExit(__doc__)
