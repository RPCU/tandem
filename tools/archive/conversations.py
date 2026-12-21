"""The side characters' conversations with a frozen guest's V, classed by
what they write (docs/architecture/story.md, "A guest's own story waits";
research docs/research/engine/story.md §13.249). Every scene
base\\quest\\default_dialogs.questphase starts (its questSceneNodeDefinitions)
is read from the archive cache (~/.cache/tandem/archive/files, cr2w.py):

- its scene-level writes: from its entry points up to its first choice node,
  and from every choice node's non-option sockets (its exits) up to the next;
- each talk choice option's writes: from its socket up to the next choice
  node (an option leading only to choice nodes whose every live option is
  closed is closed too, so no hub is left empty);
- a story topic's way in: an option the story opened (its condition reads a
  fact of a main, side or minor quest, q###_, sq###_, mq###_…) that leads
  to a hub of its own (not the scene's first hubs) with a closed option is
  closed too (Viktor's "Let's talk Johnny and the chip.", behind q101's
  q101_ask_victor_ab_chip, leads to hub 9 and its q101 write; Misty's
  "Think I found all the Minor Arcana." to mq033's reward);

a write being a quest node the scene runs itself (scnQuestNode: they never
reach the freeze's hook, §13.240). A write is the story's (the host's
campaign owns it) when it is a journal entry (but a vendor's service point),
a phone call or status (not a contact added: a V that talks to someone gets
their number), a map pin, a reward, an item given to or taken from V, or a
fact of a main, side or minor quest or of a romance (by name: q###_, sq###_,
sq_, mq###_, dlc#_, ep1_, or romance, slept_with, debt_paid, codex_,
_discount, _expert, _refused) that is no scene control flag (_dd_, _holo,
_active, _talking, _pose, _default, _dialogue_off…). A checkpoint is no
write: a guest in a session never saves.

A scene whose scene-level writes all wait behind its own pauses for a quest's
fact (the melee trainer's mq025 tease, behind mq025_fist_fight_quest_start)
has those pauses closed instead (kGate: never ending, their branch never
runs) and is mixed.

Three shops are opened narrowly by hand (OPENED, research story.md §13.436):
their scene's fact writes are muted on a guest (kMute: written to a fact of
ours instead, the scene running on), a condition node whose true branch
writes the story is closed (kGate: never true, its false branch runs). Such
a scene is mixed. A fact no other file reads could simply be let through,
but the archive cache lacks 363 of the index's quest, phase and scene files
(q004.quest, q105_main.quest, mq030.quest among them): not proven, muted.

A scene is a quest's (refused whole) with a scene-level story write; mixed
(it runs with its closed options' conditions set to never) when only some
options write the story; repeatable otherwise. A scene the table lacks is a
quest's (core conversations::KindOf).

    python3 -I tools/archive/conversations.py report [PATTERN]   the verdicts (and why, for PATTERN)
    python3 -I tools/archive/conversations.py write              core/src/conversations.inc
"""

from __future__ import annotations

import os
import re
import sys
import zlib
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import cr2w  # noqa: E402
import rdar  # noqa: E402

PHASE = r"base\quest\default_dialogs.questphase"
# A closed "option" that is a scene's pause waiting for a quest's fact (core
# conversations::kGate): its condition set to never, its branch never runs.
GATE = 0xFFFF
# A quest node of the scene writing a fact, muted (core conversations::kMute):
# written to a fact of ours on a guest, the scene runs on.
MUTE = 0xFFFE
# Shops opened narrowly by hand (research story.md §13.436), by scene:
# `mute`, facts whose writes are muted; `shut`, condition nodes closed (their
# true branch writes the story). `write` checks each against the scene.
OPENED: dict[str, dict[str, frozenset]] = {
    # The Japantown junk shop: q105_04c_shop_visited as V leaves his hub 5
    # (no cached file reads it; q105's dealer scene writes it too).
    "wbr_jpn_junk_01": {"mute": frozenset({"q105_04c_shop_visited"})},
    # Zane: mq030_zane_met as V leaves his hub 6 (mq030's pause 12 waits for
    # it: meeting him moves mq030); mq030_zane_discount, his discount given
    # once (only his node 162 reads it), to a V whose mq030 made him grateful.
    "cct_dtn_cloth_01": {"mute": frozenset({"mq030_zane_met", "mq030_zane_discount"})},
    # The Kabuki bar's barman: q004's facts the scene keeps (q004_start set
    # to 0 as V sits, q004_barman_question_available, q004_judy_prop_setup
    # _done; only this scene reads them among the cached files) muted;
    # conditions 244 and 248, which move q004's find_evelyn map pin
    # (barstool, bartender), closed.
    "wat_kab_foodshop_02": {
        "mute": frozenset({"q004_start", "q004_barman_question_available", "q004_judy_prop_setup_done"}),
        "shut": frozenset({244, 248}),
    },
}
OUT = Path(__file__).resolve().parents[2] / "core" / "src" / "conversations.inc"

QUEST_FACT = re.compile(r"^(q\d{3}|sq\d{3}|sq_|mq\d{3}|dlc\d|ep1_)", re.I)
STORY_FACT = re.compile(r"(romance|slept_with|debt_paid|codex_|_discount$|_expert$|_refused)", re.I)
CONTROL = re.compile(
    r"(_dialogue_off|_dialogue_block|_dd_|_is_call|_in_call|_holo|_active|_talking|"
    r"_spawned_fact|_pose|_sitting|_drinking|_in_use|_sit$|_default)",
    re.I,
)


def load(path: str) -> cr2w.Cr2w | None:
    name = f"{rdar.fnv1a64(path):016x}.0"
    file = rdar.CACHE / "files" / name[:2] / name
    return cr2w.Cr2w(file.read_bytes()) if file.exists() else None


def props(c: cr2w.Cr2w, handle) -> tuple[str, dict]:
    if isinstance(handle, int) and 0 <= handle < len(c.exports):
        return c.exports[handle].cls, c.exports[handle].props
    return "", {}


def story_write(c: cr2w.Cr2w, node: int) -> str | None:
    """What a scene's quest node writes of the story (None: nothing)."""
    cls, p = props(c, node)
    kind, t = props(c, p.get("type"))
    if cls == "questFactsDBManagerNodeDefinition":
        fact = str(t.get("factName", ""))
        if STORY_FACT.search(fact) or (QUEST_FACT.match(fact) and not CONTROL.search(fact)):
            return f"fact {fact}"
        return None
    if cls == "questJournalNodeDefinition":
        _, path = props(c, t.get("path"))
        real = str(path.get("realPath", ""))
        return None if real.startswith("points_of_interest/service_points/") else f"journal {real}"
    if cls == "questPhoneManagerNodeDefinition":
        return None if kind == "questAddRemoveContact_NodeType" else f"phone {kind}"
    if cls == "questItemManagerNodeDefinition":
        return f"item {kind}" if kind == "questAddRemoveItem_NodeType" else None
    if cls in ("questMappinManagerNodeDefinition", "questRewardManagerNodeDefinition"):
        return cls[5:-14]
    return None


class Scene:
    def __init__(self, path: str):
        self.path = path
        c = load(path)
        if c is None:
            raise SystemExit(f"{path}: not in the archive cache (tools/archive/rdar.py reads it)")
        self.c = c
        root = c.root().props
        graph = c.exports[root["sceneGraph"]].props["graph"]
        self.nodes = {c.exports[h].props["nodeId"]["id"]: c.exports[h] for h in graph}
        self.choices = {n for n, e in self.nodes.items() if e.cls == "scnChoiceNode"}
        self.entries = [e["nodeId"]["id"] for e in root.get("entryPoints", [])]
        self.root = root
        opened = OPENED.get(path.split("\\")[-1].removesuffix(".scene"), {})
        self.mute = opened.get("mute", frozenset())
        self.shut = opened.get("shut", frozenset())

    def write_of(self, n: int) -> str | None:
        """The story write of node `n` (None: none, or one opened by hand)."""
        w = story_write(self.c, self.nodes[n].props.get("questNode"))
        if w and w.startswith("fact ") and w[5:] in self.mute:
            return None
        return w

    def kind_of(self, n: int) -> str:
        """The class of node `n`'s quest node ("" for no quest node)."""
        e = self.nodes[n]
        return props(self.c, e.props.get("questNode"))[0] if e.cls == "scnQuestNode" else ""

    def muted(self) -> list[int]:
        """The quest nodes writing a fact of `mute`."""
        out = []
        for n, e in self.nodes.items():
            cls, p = props(self.c, e.props.get("questNode")) if e.cls == "scnQuestNode" else ("", {})
            if cls == "questFactsDBManagerNodeDefinition":
                if props(self.c, p.get("type"))[1].get("factName") in self.mute:
                    out.append(n)
        return sorted(out)

    def after(self, node, stamp=None) -> list[int]:
        out = []
        for socket in self.nodes[node].props.get("outputSockets", []):
            s = socket.get("stamp", {})
            if stamp is None or (s.get("name", 0), s.get("ordinal", 0)) == stamp:
                out += [d["nodeId"]["id"] for d in socket.get("destinations", [])]
        return out

    def walk(self, starts, hubs: set | None = None, shut: frozenset = frozenset()) -> list[str]:
        """The story writes from `starts` up to the next choice nodes (put in
        `hubs`), none past a gate in `shut` (a pause that never ends) and the
        scene's shut conditions (only their false branch)."""
        seen, writes, todo = set(), [], list(starts)
        while todo:
            n = todo.pop()
            if n in seen or n not in self.nodes or n in shut:
                continue
            seen.add(n)
            if n in self.choices:
                if hubs is not None:
                    hubs.add(n)
                continue
            if n in self.shut:
                todo += self.after(n, (0, 1))
                continue
            if self.nodes[n].cls == "scnQuestNode":
                w = self.write_of(n)
                if w:
                    writes.append(w)
            todo += self.after(n)
        return writes

    def never(self, option: dict) -> bool:
        """An option the game itself never shows (CDPR's FAKE_FACT_DONT_TOUCH_THIS condition)."""
        kind, p = props(self.c, option.get("questCondition"))
        if kind != "questFactsDBCondition":
            return False
        _, t = props(self.c, p.get("type"))
        return t.get("factName") == "FAKE_FACT_DONT_TOUCH_THIS"

    def facts(self, handle) -> list[str]:
        """The facts a condition reads (through logical conditions)."""
        kind, p = props(self.c, handle)
        if kind == "questLogicalCondition":
            return [f for h in p.get("conditions", []) for f in self.facts(h)]
        if kind == "questFactsDBCondition":
            return [str(props(self.c, p.get("type"))[1].get("factName", ""))]
        return []

    def opened_by_story(self, option: dict) -> bool:
        """An option behind a quest's fact: the story opened it."""
        return any(QUEST_FACT.match(f) for f in self.facts(option.get("questCondition")))

    def scene_writes(self, first: set | None = None, shut: frozenset = frozenset()) -> list[str]:
        """The scene-level story writes: from its entry points and from every
        choice node's exits, none past a gate in `shut`."""
        scene = self.walk(self.entries, first, shut)
        for c in self.choices:
            for socket in self.nodes[c].props.get("outputSockets", []):
                if socket.get("stamp", {}).get("name", 0) != 0:
                    scene += self.walk([d["nodeId"]["id"] for d in socket.get("destinations", [])], None, shut)
        return scene

    def story_pauses(self) -> list[int]:
        """The scene's pauses that wait for a quest's fact (a story beat it
        plays once that quest got there: the melee trainer's mq025 tease)."""
        out = []
        for n, e in self.nodes.items():
            if e.cls != "scnQuestNode":
                continue
            cls, p = props(self.c, e.props.get("questNode"))
            if cls == "questPauseConditionNodeDefinition" and any(
                QUEST_FACT.match(f) for f in self.facts(p.get("condition"))
            ):
                out.append(n)
        return sorted(out)

    def gates(self) -> list[int]:
        """The fewest of story_pauses that, never ending, leave the scene no
        story write of its own: [] when none do (a quest's, refused whole)."""
        shut = frozenset(self.story_pauses())
        if not shut or self.scene_writes(shut=shut):
            return []
        for n in sorted(shut):
            if not self.scene_writes(shut=shut - {n}):
                shut = shut - {n}
        return sorted(shut)

    def classify(self):
        first: set = set()
        scene = self.scene_writes(first)
        gates = self.gates() if scene else []
        options = []  # (choice, index, caption, never, writes, hubs)
        for c in sorted(self.choices):
            for k, option in enumerate(self.nodes[c].props.get("options", [])):
                hubs: set = set()
                writes = self.walk(self.after(c, (0, k)), hubs)
                options.append((c, k, self.caption(option), self.never(option), writes, hubs))
        closed = {(o[0], o[1]) for o in options if not o[3] and o[4]}
        # A story topic's way in: opened by the story, leading to a hub of its
        # own where an option writes the story.
        written = {o[0] for o in options if (o[0], o[1]) in closed}
        closed |= {
            (c, k)
            for c, k, _, never, _, hubs in options
            if not never
            and self.opened_by_story(self.nodes[c].props["options"][k])
            and (hubs - first - {c}) & written
        }
        while True:
            dead = set()
            for c in self.choices:
                live = [o for o in options if o[0] == c and not o[3]]
                if live and all((o[0], o[1]) in closed for o in live):
                    dead.add(c)
            more = {(o[0], o[1]) for o in options if not o[3] and o[5] and o[5] <= dead} - closed
            if not more:
                break
            closed |= more
        # A scene whose own story writes all wait for a quest's fact: those
        # pauses closed (never ending, GATE as the option), it is mixed.
        # The scene's own closings (OPENED): its shut conditions, its muted writes.
        gates = sorted(set(gates) | self.shut)
        muted = self.muted()
        kind = "Quest" if scene and not gates else "Mixed" if closed or gates or muted else "Repeatable"
        return kind, scene, options, sorted(closed) + [(n, GATE) for n in gates] + [(n, MUTE) for n in muted]

    def vendor(self) -> str:
        """The record of the shop its vendor panel opens ("": none)."""
        for n in sorted(self.nodes):
            if self.nodes[n].cls != "scnQuestNode":
                continue
            _, p = props(self.c, self.nodes[n].props.get("questNode"))
            kind, t = props(self.c, p.get("type"))
            if kind == "questVendorPanel_NodeType" and t.get("vendorId"):
                return str(t["vendorId"])
        return ""

    def caption(self, option: dict) -> str:
        """The option's English text (the screenplay's, through the scene's locstore)."""
        wanted = option.get("screenplayOptionId", {}).get("id")
        loc = self.root.get("locStore", {})
        for item in self.root.get("screenplayStore", {}).get("options", []):
            if item.get("itemId", {}).get("id") != wanted:
                continue
            ruid = item.get("locstringId", {}).get("ruid")
            for entry in loc.get("vdEntries", []):
                if entry.get("locstringId", {}).get("ruid") == ruid and entry.get("localeId") == "en_us":
                    for text in loc.get("vpEntries", []):
                        if text["variantId"]["ruid"] == entry["variantId"]["ruid"]:
                            return str(text.get("content", ""))
        return f"option {wanted}"


def scenes() -> list[str]:
    phase = load(PHASE)
    if phase is None:
        raise SystemExit(f"{PHASE}: not in the archive cache")
    out: list[str] = []
    for e in phase.exports:
        if e.cls == "questSceneNodeDefinition" and e.props["sceneFile"] not in out:
            out.append(str(e.props["sceneFile"]))
    return out


def check_opened():
    """OPENED as the scene says: each muted fact written by a fact node of
    it, each shut node a condition node, and the scene no quest's any more."""
    for path in scenes():
        name = path.split("\\")[-1].removesuffix(".scene")
        if name not in OPENED:
            continue
        scene = Scene(path)
        written = set()
        for n in scene.muted():
            node = props(scene.c, scene.nodes[n].props.get("questNode"))[1]
            written.add(props(scene.c, node.get("type"))[1].get("factName"))
        if written != set(scene.mute):
            raise SystemExit(f"{name}: no fact node writes {sorted(scene.mute - written)}")
        for n in sorted(scene.shut):
            if n not in scene.nodes or scene.kind_of(n) != "questConditionNodeDefinition":
                raise SystemExit(f"{name}: node {n} is no condition node")
        if scene.classify()[0] == "Quest":
            raise SystemExit(f"{name}: still a quest's with OPENED: {sorted(set(scene.classify()[1]))}")


def report(pattern: str | None):
    for path in scenes():
        kind, scene, options, closed = Scene(path).classify()
        name = path.split("\\")[-1]
        print(f"{kind:10} {rdar.fnv1a64(path):016x} {name} ({len(options)} options, {len(closed)} closed)")
        if pattern and re.search(pattern, path):
            for w in sorted(set(scene)):
                print(f"    scene: {w}")
            for c, k in closed:
                if k == GATE:
                    print(f"    gate   {c}: closed (a pause that never ends, a condition never true)")
                elif k == MUTE:
                    print(f"    muted  {c}: its fact written to one of ours")
            for c, k, caption, never, writes, hubs in options:
                mark = "closed" if (c, k) in closed else "never " if never else "      "
                print(f"    {mark} {c}.{k} {caption!r} -> {sorted(hubs)} {sorted(set(writes))[:3]}")


def write(out: Path = None):
    out = out or OUT
    lines = [
        "// Generated by tools/archive/conversations.py write from 2.51's",
        "// base\\quest\\default_dialogs.questphase and its scenes: do not edit.",
        "// {scene path hash, kind, file name, its closed options (choice node, option;",
        "// a pause or condition node, kGate; a quest node's fact write, kMute),",
        "// its shop's vendor record as a TweakDBID (0: none)}",
    ]
    check_opened()
    rows = []
    for path in scenes():
        scene = Scene(path)
        kind, _, options, closed = scene.classify()
        name = path.split("\\")[-1].removesuffix(".scene")
        vendor = scene.vendor()
        record = zlib.crc32(vendor.encode()) | len(vendor) << 32 if vendor else 0
        array = "{}"
        if kind == "Mixed":
            ident = "k" + "".join(part.capitalize() for part in re.split(r"[^a-z0-9]+", name.lower()))
            names = {GATE: "kGate", MUTE: "kMute"}
            pairs = ", ".join(f"{{{c}, {names.get(k, k)}}}" for c, k in closed)
            lines.append(f"constexpr Option {ident}[] = {{{pairs}}};")
            array = ident
        rows.append(f'    {{0x{rdar.fnv1a64(path):016x}ull, Kind::{kind}, "{name}", {array}, 0x{record:010x}ull}},')
    lines.append("constexpr Scene kScenes[] = {")
    lines += rows
    lines.append("};")
    out.write_text("\n".join(lines) + "\n")
    print(f"{out}: {len(rows)} scenes")


if __name__ == "__main__":
    what = sys.argv[1] if len(sys.argv) > 1 else "report"
    if what == "write":
        write(Path(sys.argv[2]) if len(sys.argv) > 2 else None)
    elif what == "report":
        report(sys.argv[2] if len(sys.argv) > 2 else None)
    else:
        raise SystemExit(__doc__)
