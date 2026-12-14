"""The open-world content a guest may finish in its own world apart from the
host (NCPD activities, Dogtown's, gigs), read from the game's quest phases:
for each, the facts its own phases set when it is done that the rest of the
game reads (a district's bugfixing and community phases, a fixer's loop).
The trip home sets them, with its pin and its journal quest, to make the
guest's own completion stand in its own save
(docs/architecture/quest-carryover.md, "A guest's own content at home").

    python3 -I tools/archive/owncontent.py [--host anya] [--table FILE]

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
"""

from __future__ import annotations

import argparse
import sys
from collections import defaultdict
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import cr2w  # noqa: E402
import rdar  # noqa: E402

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
        "// Generated by tools/archive/owncontent.py from the 2.50 game data (base game",
        "// and Phantom Liberty): do not edit. docs/architecture/quest-carryover.md,",
        '// "A guest\'s own content at home".',
        "// {pin id, gig, pin journal path, journal quest path (\"\": none), its facts}.",
    ]
    for name, kind, pin, quest, facts in rows:
        gig = "true" if kind == "gig" else "false"
        out.append(f'TANDEM_OWN_CONTENT("{name}", {gig}, "{pin}", "{quest}", "{"|".join(facts)}")')
    return "\n".join(out) + "\n"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--host", default=rdar.HOST)
    parser.add_argument("--table", default="core/src/own_catalog.inc")
    args = parser.parse_args()
    rows = catalogue(rdar.Depot(args.host))
    Path(args.table).write_text(table(rows))


if __name__ == "__main__":
    main()
