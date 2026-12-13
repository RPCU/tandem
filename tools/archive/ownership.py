"""Whose content a quest phase or a side character's conversation is, read
from the game's own data alone (the journal and the quest graphs), against
the verdicts tandem uses on 2.50 (the phase lines of dist/exceptions.txt,
core/src/conversations.inc): a research aid for removing them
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
            out.setdefault(path, [e.cls] + (quest or [None, None]))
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
        phases[path.lower()] = {"writes": writes, "refs": refs, "reads": sorted(reads), "top": top}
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
    # The exception file's phase lines (dist/exceptions.txt).
    out = {"World": set(), "Activity": set(), "Gig": set()}
    for line in (REPO / "dist/exceptions.txt").read_text().splitlines():
        words = line.partition("#")[0].split()
        if len(words) == 3 and words[0] == "phase":
            out[words[2].capitalize()].add(words[1].lower())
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


def walk(rule) -> dict[str, str]:
    phases = data()["phases"]
    out: dict[str, str] = {}
    todo = [(root, None) for root in ROOTS]
    while todo:
        phase, inherited = todo.pop()
        if phase in out or phase not in phases:
            continue
        out[phase], down = rule(phase, inherited)
        todo += [(child, down) for child in phases[phase]["refs"] if child not in out]
    return out


def report_phases(depth: int):
    sys.setrecursionlimit(20000)
    a, b = walk(today(today_lists())), walk(generic)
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

    for name, rule in (("journal by its quest, facts by name", journal_by_quest), ("journal by its quest, facts by their readers", facts_by_readers)):
        C.story_write = rule
        differ = 0
        for path in C.scenes():
            kind, _, _, closed = C.Scene(path).classify()
            was, _, _, was_closed = before[path]
            if (kind, closed) != (was, was_closed):
                differ += 1
                print(f"  {was:10} -> {kind:10} {path.split(chr(92))[-1]}")
        print(f"{name}: {differ} of {len(before)} scenes differ")
    C.story_write = by_name


if __name__ == "__main__":
    what = sys.argv[1] if len(sys.argv) > 1 else ""
    if what == "scan":
        scan()
    elif what == "phases":
        report_phases(int(sys.argv[2]) if len(sys.argv) > 2 else 4)
    elif what == "conversations":
        report_conversations()
    else:
        raise SystemExit(__doc__)
