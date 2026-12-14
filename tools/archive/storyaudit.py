"""Every quest of the game played on paper: tandem's story rules evaluated on
every quest phase and scene of the base game and Phantom Liberty, from the
game's own data (docs/architecture/story-audit.md).

    python3 -I tools/archive/storyaudit.py            the summary, and the verdicts against the baseline
    python3 -I tools/archive/storyaudit.py write      the baseline and docs/architecture/story-audit-quests.md
    python3 -I tools/archive/storyaudit.py quest Q    one quest's moments and flags (q101, sq021, mq033...)
    python3 -I tools/archive/storyaudit.py flag CODE  every instance of one flag
    python3 -I tools/archive/storyaudit.py rules      the rules as read from the sources (no game data)

What is read: the archive cache (~/.cache/tandem/archive, tools/archive/rdar.py
fills it from the game machine) and the TweakDB (~/.cache/tandem/tweakdb).
Without them (CI) the tool says so and checks only that every rule it mirrors
is still where it reads it. The rules are read from the sources, not copied:
the exception file (dist/exceptions.txt: the phase lists, the private
actors and scenes), the router's node
classes (story.hpp kGatingNodes), the record kinds (core/src/records.cpp),
the conversations table
(core/src/conversations.inc), the host's world catalogue
(core/src/host_world_catalog.inc). What they decide is evaluated here as the
code does at run time: see RULES below, each with the code it mirrors.
"""

from __future__ import annotations

import hashlib
import json
import pickle
import re
import sys
from collections import Counter, defaultdict
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import cr2w  # noqa: E402
import rdar  # noqa: E402
import tweakdb  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
BASELINE = Path(__file__).resolve().parent / "storyaudit.baseline.json"
DOC = ROOT / "docs/architecture/story-audit-quests.md"
CACHE = rdar.CACHE / "storyaudit.pickle"
EXTRACT_VERSION = 7


# ---------------------------------------------------------------- the rules, from the sources
def _array(text: str, name: str) -> list[str]:
    m = re.search(name + r"\s*\{(.*?)\n\};", text, re.S)
    if not m:
        raise SystemExit(f"storyaudit: {name} not found in the sources: the rule moved, update tools/archive/storyaudit.py")
    body = re.sub(r"//[^\n]*", "", m.group(1))
    return re.findall(r'R"\((.*?)\)"', body) or re.findall(r'"([^"]+)"', body)


class Rules:
    """tandem's story rules, as the sources state them now."""

    def __init__(self):
        # The exception file (dist/exceptions.txt, core tandem/exceptions.hpp):
        # KIND KEY VERDICT  # why; date; section.
        self.exceptions = []
        for line in (ROOT / "dist/exceptions.txt").read_text().splitlines():
            parts = line.split("#", 1)[0].split()
            if len(parts) == 3:
                self.exceptions.append((parts[0], parts[1].lower().replace("/", "\\"), parts[2].lower()))
        phases = lambda verdict: {k for kind, k, v in self.exceptions if kind == "phase" and v == verdict}  # noqa: E731
        self.world, self.activity, self.gig = phases("world"), phases("activity"), phases("gig")
        # A quest's phase an open-world phase starts: the story's with all under it.
        self.quest_phases = phases("story")
        if not self.world or not self.gig:
            raise SystemExit("storyaudit: no phase lines in dist/exceptions.txt: the rule moved, update tools/archive/storyaudit.py")
        self.scene_verdicts = {k: v for kind, k, v in self.exceptions if kind == "scene"}
        story = (ROOT / "core/include/tandem/story.hpp").read_text()
        self.gating = set(_array(story, "kGatingNodes"))
        quests = (ROOT / "plugin/src/engine/quests.cpp").read_text()
        self.characters = {p.lower() for p in _array(quests, "kCharacters\\[\\] =")}
        self.story_writers = set(_array(quests, "kStoryWriters\\[\\] ="))
        rec = (ROOT / "core/src/records.cpp").read_text()
        hpp = (ROOT / "core/include/tandem/records.hpp").read_text()
        self.kind_bits = {m.group(1): int(m.group(2)) for m in re.finditer(r"\b(k[A-Z]\w+) = (\d+),", hpp)}
        self.parts = [(w, self.kind_bits[k]) for w, k in re.findall(r'Part\{"([^"]+)", (k\w+)\}', rec)]
        self.record_kinds = {tweakdb.tdbid(n): self.kinds_of_name(n) for n in _array(rec, "kRecords =")}
        self.tag_kinds = {n: self.kinds_of_name(n) for n in _array(rec, "kTags =")}
        self.private_actors = [k for kind, k, v in self.exceptions if kind == "actor" and v == "private"]
        if not self.private_actors:
            raise SystemExit("storyaudit: no actor lines in dist/exceptions.txt")
        conv = (ROOT / "core/src/conversations.inc").read_text()
        self.conversations = {int(h, 16): k for h, k in re.findall(r"\{0x([0-9a-f]+)ull, Kind::(\w+),", conv)}
        cat = (ROOT / "core/src/host_world_catalog.inc").read_text()
        self.world_facts = set(re.findall(r'TANDEM_WORLD_FACT\("([^"]+)"\)', cat))
        self.world_entries = {(r, e) for r, e in re.findall(r'TANDEM_WORLD_ENTRY\("([^"]+)", "([^"]+)"', cat)}
        self.world_nodes = set(re.findall(r'TANDEM_WORLD_NODE\("([^"]+)"\)', cat))
        self.world_variants = set(re.findall(r'TANDEM_WORLD_VARIANT\("([^"]+)", "([^"]+)"\)', cat))

    def kinds_of_name(self, name: str) -> int:
        """records.cpp KindsOfName."""
        kinds = 0
        for word, kind in self.parts:
            if word in name:
                kinds |= kind
        return kinds

    def kinds(self, record: int, tags: list[str]) -> int:
        """records.cpp KindsOf: the record by id, then its gameplay tags."""
        kinds = self.record_kinds.get(record, 0)
        for tag in tags:
            kinds |= self.tag_kinds.get(tag, 0)
        return kinds

    def restriction(self, record: int, tags: list[str]) -> str:
        """What a status effect on the host's V is to the story (Restrictions.reds
        IsRestriction, IsShared, PhoneOnly, KeepsWeaponsAway; Spectate.reds
        Restricts, IsMode, IsCamera): `worn` a guest in the moment wears it and
        it makes a moment; `ride` the host's own seat in a ride (kRide: a
        moment, never worn); `weapons`, `phone` worn, no moment alone; `mode`,
        `camera` the host's own, a moment; `own` the host's own activity,
        nothing; `none` no gameplay restriction."""
        if "GameplayRestriction" not in tags:
            return "none"
        kinds = self.kinds(record, tags)
        k = self.kind_bits
        hold = k["kMode"] | k["kActivity"] | k.get("kRide", 0)
        shared = "CameraAnimation" not in tags and "Breathing" not in tags and kinds & hold == 0
        if shared:
            if kinds & k["kWeaponsAway"]:
                return "weapons"
            return "phone" if kinds & k["kPhone"] else "worn"
        if "CameraAnimation" in tags:
            return "camera"
        if kinds & k.get("kRide", 0) and not kinds & (k["kMode"] | k["kActivity"]):
            return "ride"
        if kinds & k["kActivity"]:
            return "own"
        return "mode" if kinds & k["kMode"] else "own"

    def listed(self, resource: str) -> str:
        """openworld::ClassOf, and the side characters' phase (quests.cpp)."""
        if resource in self.world:
            return "World"
        if resource in self.activity:
            return "Activity"
        if resource in self.gig:
            return "Gig"
        return "Characters" if resource in self.characters else "Story"

    CATEGORIES = [
        "voiceset", "mainQuests", "sideQuests", "minorQuests", "otherQuests", "dialoguesQuests",
        "streetOpenWorld", "vendorsOpenWorld", "dancefloorsOpenWorld", "cityOpenWorld", "chatsOpenWorld",
        "otherOpenWorld", "holocalls", "other",
    ]  # fmt: skip

    def scene_class(self, category: str, actors: list[str], path: str = "") -> str:
        """plugin/src/engine/scenes.cpp ClassOf: a `scene` line of the exception
        file first (public: Important; private: Marked), then Classify."""
        listed = self.scene_verdicts.get(path)
        if listed:
            return "Marked" if listed == "private" else "Important"
        partner = any(self.names(a, w) for a in actors[:32] for w in self.private_actors)
        npcs = len(actors)
        if category in ("mainQuests", "holocalls", "other"):
            return "Important"
        if partner and npcs <= 2:
            return "Romance"
        if category in ("sideQuests", "otherQuests"):
            return "Important"
        if category == "minorQuests":
            return "Minor" if npcs <= 1 else "Important"
        return "Minor"

    @staticmethod
    def names(actor: str, wanted: str) -> bool:
        """listen::NamesActor: a word of the actor's name, never inside one."""
        return bool(wanted) and wanted.lower() in re.findall(r"[a-z0-9]+", actor.lower())

    def story_scene(self, category: str) -> bool:
        """story::StoryScene: its talk choices are closed on a frozen guest."""
        return category in ("mainQuests", "sideQuests", "minorQuests", "otherQuests", "holocalls")


# ---------------------------------------------------------------- what the data says
def tier_of(name) -> int:
    m = re.match(r"Tier(\d)", str(name))
    return int(m.group(1)) if m else 1


def is_player(c, handle) -> bool:
    """A questUniversalRef names the local player unless it names an entity."""
    if not isinstance(handle, int) or not 0 <= handle < len(c.exports):
        return True
    p = c.exports[handle].props
    if p.get("mainPlayerObject"):
        return True
    ref = p.get("entityReference")
    if isinstance(ref, dict) and ref.get("reference") and ref.get("reference") != "#player":
        return False
    return p.get("refLocalPlayer", True) is not False or (isinstance(ref, dict) and ref.get("reference") == "#player")


def ref_of(value) -> str:
    if isinstance(value, dict):
        return str(value.get("reference", ""))
    return str(value or "")


def journal(c, handle) -> tuple[str, str]:
    if isinstance(handle, int) and 0 <= handle < len(c.exports):
        p = c.exports[handle].props
        return str(p.get("className", "")), str(p.get("realPath", ""))
    return "", ""


VSTATE = {
    "questLifePath_ConditionType": "lifepath", "LifePath_ScriptConditionType": "lifepath",
    "questCharacterLifePath_ConditionType": "lifepath", "questBuild_ConditionType": "build",
    "Build_ScriptConditionType": "build", "questStreetCredTier_ConditionType": "street cred",
    "questStat_ConditionType": "stat", "questCharacterGender_CondtionType": "gender",
    "questCharacterBodyType_CondtionType": "body type", "questPaymentBalanced_ConditionType": "money",
    "questPaymentFixedAmount_ConditionType": "money", "questCharacterEquippedItem_ConditionType": "equipped item",
    "questCharacterEquippedWeapon_ConditionType": "equipped item",
    "questCharacterCyberdeckProgram_ConditionType": "cyberdeck", "questDifficulty_ConditionType": "difficulty",
    "questPrereq_ConditionType": "prereq", "questGOGReward_ConditionType": "account reward",
}  # fmt: skip
ENDING = (
    "questFinalBoardsOpenSpeakerScreen_NodeType", "questFinalBoardsEnableSkipCredits_NodeType",
    "questFinalBoardsVideosFinished_NodeType", "questFinalBoardsLoadPonRSave_NodeType",
    "questShowPointOfNoReturnPrompt_NodeType", "questCreditsRolling_ConditionType",
)  # fmt: skip
TIME = ("questSetTime_NodeType", "questShiftTime_NodeType", "questPauseTime_NodeType")
SPAWN = ("questSpawnSet_NodeType", "questCommunityTemplate_NodeType", "questSpawner_NodeType")
STEALTH = ("questSensesCondition", "questStimuli_ConditionType", "questCharacterTriggeredCombatInSecuritySystem_ConditionType")
SKIP_KEYS = {"sockets", "outputSockets", "phaseGraph", "graph"}


def atom(c, e):
    """What one export says that a rule reads (None: nothing)."""
    cls, p = e.cls, e.props
    if cls == "questSceneNodeDefinition":
        return ("scene", str(p.get("sceneFile", "")).lower())
    if cls in ("questTriggerCondition", "questGatherTriggerCondition"):
        return ("trigger", str(p.get("type", "default")), p.get("isPlayerActivator", True) is not False, str(p.get("triggerAreaRef", "")), ref_of(p.get("activatorRef")))  # fmt: skip
    if cls == "questTeleportPuppetNodeDefinition":
        dest = p.get("params")
        to = c.exports[dest].props.get("destinationRef") if isinstance(dest, int) and 0 <= dest < len(c.exports) else None
        where = ref_of(c.exports[to].props.get("entityReference")) if isinstance(to, int) and 0 <= to < len(c.exports) else ""
        return ("teleport", is_player(c, p.get("entityReference")), where)
    if cls == "questSetTier_NodeType":
        return ("tier", tier_of(p.get("tier")))
    if cls in ("gameSceneTier3Data", "gameSceneTier4Data", "gameSceneTier5Data"):
        return ("animtier", int(cls[13]))
    if cls == "questGameplayRestrictions_NodeType":
        return ("restrict", str(p.get("action", "AddRestriction")), tuple(p.get("restrictionIDs", []) or []))
    if cls == "questCharacterManagerParameters_SetStatusEffect" and p.get("isPlayer"):
        return ("pstatus", p.get("statusEffectID", 0), p.get("set", True) is not False)
    if cls == "questCheckpointNodeDefinition":
        return ("checkpoint", tuple(k for k in ("pointOfNoReturn", "endGameSave", "saveLock") if p.get(k)))
    if cls in ("questJournalQuestEntry_NodeType", "questJournalEntry_NodeType"):
        return ("journal",) + journal(c, p.get("path"))
    if cls == "questGiveReward_NodeType":
        return ("reward", len(p.get("rewards", []) or []))
    if cls == "questAddRemoveItem_NodeTypeParams":
        mine = p.get("isPlayer", True) is not False and is_player(c, p.get("entityRef")) and not ref_of(p.get("objectRef")).strip("#player")
        return ("item", str(p.get("nodeType", "Add")), bool(mine), p.get("itemID", 0))
    if cls == "questCallContact_NodeType":
        return ("call", str(p.get("phase", "Undefined")), journal(c, p.get("caller"))[1], journal(c, p.get("addressee"))[1])
    if cls == "questSendMessage_NodeType":
        return ("message",)
    if cls == "questSetVar_NodeType":
        return ("factw", str(p.get("factName", "")))
    if cls == "questVarComparison_ConditionType":
        return ("factr", str(p.get("factName", "")))
    if cls == "questInventory_ConditionType":
        return ("inv", p.get("isPlayer", True) is not False and ref_of(p.get("objectRef")) in ("", "#player"), ref_of(p.get("objectRef")), p.get("itemID", 0), str(p.get("itemTag", "")))  # fmt: skip
    if cls in VSTATE:
        return ("vstate", VSTATE[cls])
    if cls == "questCharacterMount_ConditionType":
        return ("mount", bool(p.get("childIsPlayer")), bool(p.get("parentIsPlayer")), ref_of(p.get("parentRef")), str(p.get("role", "")), str(p.get("condition", "OnMount")))  # fmt: skip
    if cls == "questInteraction_ConditionType":
        return ("interact", str(p.get("objectRef", "")))
    if cls == "questDevice_ConditionType":
        return ("device", str(p.get("objectRef", "")), str(p.get("deviceConditionFunction", "")), str(p.get("deviceControllerClass", "")))
    if cls in SPAWN:
        return ("spawn", cls, str(p.get("spawnerReference") or p.get("reference") or ""), str(p.get("communityEntryName") or p.get("entryName") or "None"))  # fmt: skip
    if cls == "questShowWorldNode_NodeType":
        return ("wnode", str(p.get("objectRef", "")), bool(p.get("isPlayer")))
    if cls == "questTogglePrefabVariant_NodeType":
        out = []
        for item in p.get("params", []) or []:
            if isinstance(item, dict):
                out += [(str(item.get("prefabNodeRef", "")), str(s.get("name", "None"))) for s in item.get("variantStates", []) or [] if isinstance(s, dict)]  # fmt: skip
        return ("variant", tuple(out))
    if cls == "questReplacer_NodeType":
        return ("replacer", p.get("enable", True) is not False)
    if cls in ("questStartRecording_NodeType", "scnRewindableSectionNode", "scnBraindanceLayer_ConditionType"):
        return ("braindance", cls)
    if cls == "questSetCyberspacePostFX_NodeType":
        return ("cyberfx",)
    if cls == "questSetFadeInOut_NodeType":
        return ("fade",)
    if cls in TIME:
        return ("time", cls[5:-9])
    if cls in ENDING:
        return ("ending", cls)
    if cls == "questMinigameNodeDefinition":
        return ("minigame",)
    if cls in STEALTH:
        return ("stealth", cls)
    if cls == "questCharacterCombat_ConditionType" and p.get("isPlayer", True) is not False:
        return ("stealth", cls)
    if cls in ("UndressPlayer", "DressPlayer"):
        return ("undress", cls)
    if cls in ("questSpawnPlayerVehicle_NodeType", "questEnablePlayerVehicle_NodeType"):
        return ("pveh", cls)
    if cls == "scnPlayDefaultMountedSlotWorkspotEvent":
        return ("seat", ref_of(p.get("parentRef")), str(p.get("slotName", "")))
    if cls == "questMoveOnSpline_NodeType":
        return ("spline",)
    if cls == "questSetSaveDataLoadingScreen_NodeType":
        return ("loadscreen",)
    return None


def reach(c, start: int) -> list:
    """The atoms of a quest node: every export it holds through handles, its
    sockets and the graph it starts left out."""
    out, seen, todo = [], set(), [start]
    while todo:
        i = todo.pop()
        if i in seen or not 0 <= i < len(c.exports):
            continue
        seen.add(i)
        e = c.exports[i]
        a = atom(c, e)
        if a:
            out.append(a)
        stack = [v for k, v in e.props.items() if k not in SKIP_KEYS]
        while stack:
            v = stack.pop()
            if isinstance(v, cr2w.Handle):
                todo.append(int(v))
            elif isinstance(v, list):
                stack.extend(v)
            elif isinstance(v, dict):
                stack.extend(v.values())
    return out


def phase_features(c) -> dict:
    """A phase file's graphs: each node's class, atoms and the phase it starts."""
    X = c.exports
    graphs = {}
    root = X[0].props.get("graph") if X else None
    todo = [root] if isinstance(root, int) else []
    while todo:
        g = todo.pop()
        if g in graphs or not isinstance(g, int) or not 0 <= g < len(X):
            continue
        nodes = []
        for n in X[g].props.get("nodes", []) or []:
            if not isinstance(n, int) or not 0 <= n < len(X):
                continue
            e = X[n]
            child = None
            if e.cls == "questPhaseNodeDefinition":
                res = e.props.get("phaseResource")
                inner = e.props.get("phaseGraph")
                if res:
                    child = ("res", str(res).lower())
                elif isinstance(inner, int) and 0 <= inner < len(X):
                    child = ("inline", int(inner))
                    todo.append(int(inner))
            nodes.append((e.cls, tuple(reach(c, n)), child, e.props.get("id", 0)))
        graphs[int(g)] = nodes
    return {"root": int(root) if isinstance(root, int) else None, "graphs": graphs}


def scene_features(c) -> dict:
    X = c.exports
    root = X[0].props
    atoms = Counter()
    hubs = []
    for e in X:
        a = atom(c, e)
        if a:
            atoms[a] += 1
        if e.cls == "scnChoiceNode":
            p = e.props
            flags, conds = 0, set()
            for o in p.get("options", []) or []:
                flags |= int((o.get("type") or {}).get("properties", 0) or 0)
                if o.get("blueline"):
                    flags |= 256
                for key in ("questCondition", "bluelineCondition"):
                    h = o.get(key)
                    if isinstance(h, int) and 0 <= h < len(X):
                        conds |= {x[1] if x[0] == "vstate" else x[0] for x in reach(c, h) if x[0] in ("vstate", "inv")}
            timed = p.get("timedParams")
            hubs.append((str(p.get("mode", "attachToActor")), isinstance(timed, int) and 0 <= timed < len(X), len(p.get("options", []) or []), flags, tuple(sorted(conds))))  # fmt: skip
    return {
        "category": str(root.get("sceneCategoryTag", "voiceset")),
        "actors": [str(a.get("actorName", "")) for a in root.get("actors", []) or [] if isinstance(a, dict)],
        "players": len(root.get("playerActors", []) or []),
        "atoms": dict(atoms),
        "hubs": hubs,
    }


def extract() -> dict:
    classes = json.loads((rdar.CACHE / "classes.json").read_text())
    stamp = (EXTRACT_VERSION, (rdar.CACHE / "classes.json").stat().st_mtime, Path(__file__).with_name("cr2w.py").stat().st_mtime)
    if CACHE.exists():
        with CACHE.open("rb") as f:
            data = pickle.load(f)
        if data.get("stamp") == stamp:
            return data
    names = {}
    for line in (rdar.CACHE / "paths.txt").read_text().splitlines():
        names[rdar.fnv1a64(line.lower())] = line.lower()
    data = {"stamp": stamp, "phases": {}, "scenes": {}, "quests": set()}
    for kind in ("questQuestPhaseResource", "questQuestResource", "scnSceneResource"):
        for h in classes.get(kind, []):
            name = f"{h:016x}.0"
            file = rdar.CACHE / "files" / name[:2] / name
            if not file.exists():
                continue
            c = cr2w.Cr2w(file.read_bytes())
            path = names.get(h, f"{h:016x}")
            if kind == "scnSceneResource":
                data["scenes"][path] = scene_features(c)
            else:
                data["phases"][path] = phase_features(c)
                if kind == "questQuestResource":
                    data["quests"].add(path)
    with CACHE.open("wb") as f:
        pickle.dump(data, f)
    return data


# ---------------------------------------------------------------- the model: who runs what
QUEST = re.compile(r"\\(q\d{3}|sq\d{3}|mq\d{3}|sts_[a-z0-9]+_[a-z0-9]+_\d+|sts_ep1_\d+|ma_[a-z0-9_]+?|sa_ep1_\d+|we_ep1_\d+)(?:\\|_[a-z0-9_]*\.|\.)")
ACTS = [
    ("Prologue and Act 1", r"q0\d\d$"), ("Act 2", r"q1\d\d$"), ("Act 3 and the endings", r"(q2\d\d|epilogue)$"),
    ("Phantom Liberty", r"q3\d\d$"), ("Side quests", r"sq\d+$"), ("Phantom Liberty's side quests", r"mq3\d\d$"),
    ("Minor quests", r"mq\d+$"), ("Gigs", r"sts_"), ("Open-world activities", r"(ma|sa|we)_"),
]  # fmt: skip


def quest_of(path: str) -> str:
    m = QUEST.search(path)
    if m:
        return m.group(1)
    if "\\epilogue\\" in path:
        return "epilogue"
    if "\\holocalls\\" in path:
        return "holocalls"
    if "\\open_world\\" in path or "\\openworld\\" in path:
        return "open world"
    return "other"


def act_of(quest: str) -> str:
    for name, pattern in ACTS:
        if re.match(pattern, quest):
            return name
    return "Open world and the rest"


PREC = ["World", "Activity", "Gig", "Characters", "Story"]
# The quests the game starts: the base game's and Phantom Liberty's. The 600
# other .quest files no phase starts are the developers' own starts (one per
# activity, the demos, the standalone and preorder variants).
ROOTS = ["base\\quest\\cyberpunk2077.quest", "ep1\\quest\\ep1.quest"]


class Model:
    """Every phase instance reachable from the game's roots, with what it is
    to a frozen guest (quests.cpp OwnerOf: its own resource or an ancestor's,
    the open world first; story::Router, RouterNode, StartedPhase)."""

    def __init__(self, data: dict, rules: Rules):
        self.data, self.rules = data, rules
        phases = data["phases"]
        self.roots = [r for r in ROOTS if r in phases]
        # (resource, graph) -> the owners it is met under, and whether as a router's own.
        self.owners = defaultdict(set)
        self.routers = set()
        self.nodes_on_guest = []  # (resource, node class, atoms, owner, how)
        self.scenes = defaultdict(set)  # scene path -> {(owner, resource)}
        self.host_nodes = defaultdict(list)  # resource -> [(cls, atoms)] the story's, on the host
        self.parents = defaultdict(set)
        seen = set()
        todo = [(r, None, "World", False, True) for r in self.roots]  # resource, graph, inherited, in router, root
        while todo:
            res, graph, inherited, in_router, is_root = todo.pop()
            f = phases.get(res)
            if not f or f["root"] is None:
                continue
            g = f["root"] if graph is None else graph
            key = (res, g, inherited, in_router, is_root)
            if key in seen:
                continue
            seen.add(key)
            nodes = f["graphs"].get(g, [])
            own = rules.listed(res)
            # story::OwnerBelow: a `phase … story` line forgets what is above it.
            if res in rules.quest_phases and graph is None:
                inherited = "Story"
            owner = "World" if is_root else min(inherited, own, key=PREC.index)
            self.owners[(res, g)].add(owner)
            router = False
            if owner == "Story" and nodes and all(n[0] in rules.gating for n in nodes):
                if graph is not None:
                    router = in_router  # an inline phase: its router's own when it only gates
                else:
                    router = any(n[2] and n[2][0] == "res" and rules.listed(n[2][1]) != "Story" for n in nodes)
            if router:
                self.routers.add((res, g))
            for cls, atoms, child, _id in nodes:
                runs = owner != "Story"
                how = owner
                if owner == "Story":
                    if router:
                        if child and child[0] == "res":
                            runs = rules.listed(child[1]) != "Story"
                        else:
                            runs = cls in rules.gating
                        how = "router"
                    elif child and child[0] == "res" and rules.listed(child[1]) != "Story":
                        runs, how = True, "starts"
                if owner == "Characters" and (cls in rules.story_writers or cls == "questSceneNodeDefinition"):
                    runs = cls == "questSceneNodeDefinition"  # by the conversations table, below
                if runs and not is_root:
                    self.nodes_on_guest.append((res, cls, atoms, owner, how))
                if owner in ("Story", "Gig", "Activity") and not is_root:
                    self.host_nodes[res].append((cls, atoms))
                for a in atoms:
                    if a[0] == "scene":
                        self.scenes[a[1]].add((owner if not is_root else "Root", res))
                if child:
                    pass_on = "Story" if is_root else owner
                    if child[0] == "res":
                        self.parents[child[1]].add(res)
                        todo.append((child[1], None, pass_on, False, False))
                    else:
                        todo.append((res, child[1], pass_on, router, False))
        self.reached = {k[0] for k in self.owners}


# ---------------------------------------------------------------- the verdicts
STORY_JOURNAL = ("quests/main_quest", "quests/side_quest", "quests/minor_quest", "quests/meta")
RIDE_TAGS = ("NoDriving", "VehicleBlockExit", "VehicleNoInteraction", "VehicleOnlyForward", "VehicleScene", "VehicleFPP", "VehicleNoSummoning", "MetroRide")  # fmt: skip


class Audit:
    def __init__(self, data: dict, rules: Rules, db: tweakdb.TweakDB | None):
        self.data, self.rules, self.db = data, rules, db
        self.model = Model(data, rules)
        self.moments = defaultdict(Counter)  # quest -> kind -> n
        self.flags = defaultdict(list)  # code -> [(quest, where, detail)]
        self.acts = {}
        self.restr = {}
        self.applied = Counter()
        self.world = Counter()  # what the story sets in the world, by the catalogue
        self.undressed = []  # the scenes the undress signal makes private for a while
        self.run()

    def tags(self, record: int) -> list[str]:
        if record not in self.restr:
            self.restr[record] = (self.db.field(record, "gameplayTags", "array:CName") if self.db else None) or []
        return self.restr[record]

    def shared_item(self, record: int, tag: str) -> bool:
        """An item every V gets for the session, the host's V first whoever
        looted it (Loot.reds TandemLoot.Important, loot.md: tagged Quest, or a
        keycard). The iconic stat is not read here: an iconic counts as not."""
        if tag:
            return tag == "Quest"
        if not record or not self.db:
            return False
        if "Quest" in (self.db.field(record, "tags", "array:CName") or []):
            return True
        return self.db.field(record, "itemType", "TweakDBID") == tweakdb.tdbid("ItemType.Gen_Keycard")

    @staticmethod
    def catalogued(ref: str, listed: bool) -> str:
        """Where the host's world catalogue (worldstate.py) puts what a story phase sets."""
        if listed:
            return "in the catalogue"
        return "relative to its phase" if ref.startswith("~") else "the open world sets it too"

    def flag(self, code: str, path: str, detail: str = ""):
        q = quest_of(path)
        self.acts.setdefault(q, act_of(q))
        self.flags[code].append((q, path.split("\\")[-1], detail))

    def count(self, path: str, kind: str, n: int = 1):
        q = quest_of(path)
        self.acts.setdefault(q, act_of(q))
        self.moments[q][kind] += n

    def name(self, record: int) -> str:
        tags = self.tags(record)
        for space in ("GameplayRestriction.", "BaseStatusEffect."):
            for tag in tags:
                if tweakdb.tdbid(space + tag) == record:
                    return space + tag
        return f"{record:#x}"

    def restrictions(self, path: str, atoms, in_scene: bool):
        """What the quest puts on the host's V, by the rule."""
        for a in atoms:
            ids = []
            if a[0] == "restrict" and a[1] == "AddRestriction":
                ids = list(a[2])
            elif a[0] == "pstatus" and a[2]:
                ids = [a[1]]
            for record in ids:
                tags = self.tags(record)
                verdict = self.rules.restriction(record, tags)
                if verdict != "none":
                    self.count(path, f"restriction: {verdict}")
                self.applied[(record, verdict)] += 1
                if verdict == "worn" and any(t in tags for t in RIDE_TAGS):
                    self.flag("worn-ride", path, "+".join(t for t in tags if t in RIDE_TAGS))
                if self.db and record and record not in self.db.records:
                    self.flag("restriction-unknown", path, f"{record:#x}")

    def run(self):
        rules, model, scenes = self.rules, self.model, self.data["scenes"]
        # --- the host's story: every node that waits on a guest and runs on the host
        for res, nodes in model.host_nodes.items():
            if res in model.roots:
                continue
            for cls, atoms in nodes:
                self.restrictions(res, atoms, False)
                for a in atoms:
                    k = a[0]
                    if k == "trigger":
                        self.count(res, "area trigger (the host's V)" if a[2] else "area trigger (an NPC or a vehicle)")
                        if a[1] in ("AllInsideMP", "AllOutsideMP"):
                            self.flag("trigger-mp", res, a[3])
                        if not a[2] and "veh" in (a[4] + a[3]).lower():
                            self.flag("trigger-vehicle", res, f"{a[4]} in {a[3]}")
                    elif k == "teleport" and a[1]:
                        self.count(res, "teleport of V (phase)")
                        self.flag("teleport", res, a[2])
                    elif k == "tier" and a[1] >= 2:
                        self.count(res, f"tier {a[1]} set by a phase")
                    elif k == "checkpoint" and a[1]:
                        for what in a[1]:
                            self.count(res, f"checkpoint: {what}")
                            if what != "saveLock":
                                self.flag("no-return", res, what)
                    elif k == "ending":
                        self.count(res, "ending: " + a[1][5:-9])
                        self.flag("ending", res, a[1][5:-9])
                    elif k == "reward":
                        self.count(res, "reward")
                    elif k == "item" and a[2]:
                        self.count(res, "item given to V" if a[1] == "Add" else "item taken from V")
                    elif k == "call":
                        if a[1] in ("IncomingCall", "StartCall", "Undefined"):
                            self.count(res, "call")
                    elif k == "message":
                        self.count(res, "message")
                    elif k == "inv" and a[1]:
                        self.count(res, "condition on V's inventory")
                        if self.shared_item(a[3], a[4]):
                            self.count(res, "condition on V's inventory (a session item: the host's V gets it)")
                        else:
                            self.flag("inventory-gate", res, a[4] or f"item {a[3]:#x}")
                    elif k == "vstate":
                        self.count(res, f"condition on V's {a[1]}")
                    elif k == "mount":
                        if a[1] and a[5] == "OnMount":
                            self.count(res, "V must mount (" + (a[4] or "any seat") + ")")
                            if a[4] == "Driver":
                                self.flag("mount-driver", res, a[3])
                    elif k in ("interact", "device"):
                        self.count(res, "interaction awaited")
                    elif k == "replacer" and a[1]:
                        self.count(res, "plays as another character")
                    elif k == "braindance":
                        self.count(res, "braindance (phase)")
                    elif k == "time":
                        self.count(res, "time set")
                    elif k == "fade":
                        self.count(res, "fade")
                    elif k == "minigame":
                        self.count(res, "minigame")
                    elif k == "stealth":
                        self.count(res, "condition on detection or combat")
                    elif k == "spawn":
                        self.world["spawn or community switch"] += 1
                    elif k == "wnode" and not a[2]:
                        self.world["world node: " + self.catalogued(a[1], a[1] in rules.world_nodes)] += 1
                    elif k == "variant":
                        for ref, name in a[1]:
                            self.world["prefab variant: " + self.catalogued(ref, (ref, name) in rules.world_variants)] += 1
        # --- its scenes
        for path, starts in model.scenes.items():
            s = scenes.get(path)
            host = [r for o, r in starts if o in ("Story", "Gig", "Activity")]
            if not host:
                continue
            where = sorted(host)[0]
            if s is None:
                self.flag("scene-missing", where, path)
                continue
            self.scene(path, s, where)
        # --- what a frozen guest's own game runs
        # A quest's journal written by a phase a guest always runs: a quest
        # played there (the flag), or a fixes phase's one or two nodes that
        # mend an entry's state in the guest's own save (counted, no flag).
        written = Counter()
        for res, cls, atoms, owner, how in model.nodes_on_guest:
            if how in ("World", "Characters"):
                written[res] += sum(1 for a in atoms if a[0] == "journal" and a[2].startswith(STORY_JOURNAL))
        for res, cls, atoms, owner, how in model.nodes_on_guest:
            for a in atoms:
                if a[0] == "journal" and a[2].startswith(STORY_JOURNAL) and how in ("World", "Characters"):
                    if written[res] > 2:
                        self.flag("guest-runs-quest", res, f"journal {'/'.join(a[2].split('/')[:3])}")
                    else:
                        self.world["journal entry of a quest mended by an open-world fixes phase"] += 1
                elif a[0] == "teleport" and a[1] and owner == "World":
                    self.flag("guest-teleport", res, a[2])
                elif a[0] == "tier" and a[1] >= 2 and owner == "World":
                    self.flag("guest-tier", res, f"tier {a[1]}")
                elif a[0] == "scene" and owner == "World":
                    s = scenes.get(a[1])
                    if s and rules.story_scene(s["category"]):
                        self.flag("guest-story-scene", res, f"{a[1].split(chr(92))[-1]} ({s['category']})")
        for res in model.roots:
            f = self.data["phases"][res]
            for cls, atoms, child, _id in f["graphs"].get(f["root"], []):
                if cls not in rules.gating and cls not in ("questStartNodeDefinition", "questEndNodeDefinition"):
                    self.flag("root-node", res, cls)
        for (res, g), owners in model.owners.items():
            if len(owners) > 1 and "Story" in owners and g == self.data["phases"][res]["root"]:
                self.flag("class-by-parent", res, "/".join(sorted(owners)))
        for res, g in sorted(model.routers):
            self.flag("router", res, "inline" if g != self.data["phases"][res]["root"] else "")

    def scene(self, path: str, s: dict, where: str):
        rules = self.rules
        atoms = s["atoms"]
        tiers = {a[1] for a in atoms if a[0] in ("tier", "animtier")}
        top = max(tiers, default=1)
        cls = rules.scene_class(s["category"], s["actors"], path)
        q = where if quest_of(path) in ("other", "open world") else path
        # The guest's stance (story::Posture's Stance: Free, InMoment, Watching),
        # by the host's scene tier (MomentReasons), a private scene aside.
        if cls in ("Romance", "Marked"):
            self.count(q, "scene: private")
            posture = "private"
        elif top >= 5:
            self.count(q, "scene: cutscene (watched)")
            posture = "watch"
        elif top >= 2:
            self.count(q, "scene: tier 2 to 4 (in the moment)")
            posture = "moment"
        else:
            self.count(q, "scene: tier 1 (free)")
            posture = "free"
        # V undressed by the quest in it: private while that lasts
        # (story::PrivateUndressed), whatever its class.
        if any(a[0] == "undress" for a in atoms) and posture != "private":
            self.count(q, "scene: private while V is undressed")
            self.undressed.append(f"{path.split(chr(92))[-1]} ({s['category']}, {len(s['actors'])} actors)")
        partner = [a for a in s["actors"] if any(rules.names(a, w) for w in rules.private_actors)]
        if partner and posture != "private" and s["category"] not in ("mainQuests", "holocalls", "other"):
            self.count(q, "scene: a partner among others (shared)")
        self.restrictions(q, list(atoms), True)
        for mode, timed, n, flags, conds in s["hubs"]:
            self.count(q, "hub")
            if timed:
                self.count(q, "hub: timed")
            if posture == "private":
                continue
            for c in conds:
                self.count(q, f"hub option on V's {c}")
        for a, n in atoms.items():
            k = a[0]
            if k == "teleport" and a[1]:
                self.count(q, "teleport of V (scene)", n)
                self.flag("teleport-scene" if top >= 2 else "teleport", q, f"{path.split(chr(92))[-1]} -> {a[2]}")
            elif k == "braindance" and a[1] == "scnRewindableSectionNode":
                self.count(q, "braindance", n)
            elif k == "cyberfx":
                self.count(q, "cyberspace effect", n)
            elif k == "replacer" and a[1]:
                self.count(q, "plays as another character", n)
            elif k == "seat":
                self.count(q, "scene seat in a vehicle", n)
            elif k == "reward":
                self.count(q, "reward", n)
            elif k == "item" and a[2]:
                self.count(q, "item given to V" if a[1] == "Add" else "item taken from V", n)
            elif k == "checkpoint" and a[1]:
                for what in a[1]:
                    self.count(q, f"checkpoint: {what}", n)
                    if what != "saveLock":
                        self.flag("no-return", q, f"{path.split(chr(92))[-1]}: {what}")
            elif k == "ending":
                self.count(q, "ending: " + a[1][5:-9], n)
                self.flag("ending", q, a[1][5:-9])
            elif k == "call" and a[1] in ("IncomingCall", "StartCall", "Undefined"):
                self.count(q, "call", n)
            elif k == "time":
                self.count(q, "time set", n)
            elif k == "fade":
                self.count(q, "fade", n)
            elif k == "trigger":
                self.count(q, "area trigger (the host's V)" if a[2] else "area trigger (an NPC or a vehicle)", n)
            elif k == "inv" and a[1]:
                self.count(q, "condition on V's inventory", n)
            elif k == "vstate":
                self.count(q, f"condition on V's {a[1]}", n)
            elif k == "mount" and a[1] and a[5] == "OnMount":
                self.count(q, "V must mount (" + (a[4] or "any seat") + ")", n)
        if s["category"] == "holocalls" and s["hubs"]:
            self.count(q, "call with a choice")
        if s["players"] == 0 and top >= 2:
            self.flag("scene-no-player", q, f"{path.split(chr(92))[-1]}: tier {top}")

    # ---- output
    def verdicts(self) -> dict:
        """Per quest: its moments by kind, its flags by code, a digest of every
        flagged instance (a change in one shows as that quest's)."""
        out = {}
        by_quest = defaultdict(lambda: defaultdict(list))
        for code, items in self.flags.items():
            for q, where, detail in items:
                by_quest[q][code].append(f"{where}|{detail}")
        for q in sorted(set(self.moments) | set(by_quest)):
            flags = {code: len(v) for code, v in sorted(by_quest[q].items())}
            digest = hashlib.sha1(json.dumps({c: sorted(v) for c, v in by_quest[q].items()}, sort_keys=True).encode()).hexdigest()[:12]
            out[q] = {"act": self.acts.get(q, ""), "moments": dict(sorted(self.moments[q].items())), "flags": flags, "digest": digest}
        return out


FLAGS = {
    "worn-ride": ("A restriction on the host's own seat in a ride is worn by a guest beside it", "a guest following in a car of its own cannot drive it (NoDriving), leave it (VehicleBlockExit) or enter one (VehicleNoInteraction)"),
    "teleport": ("The quest teleports the host's V outside a scene of tier 2+", "a guest within 40 m in the last 8 s goes along (Travel.reds TakenAlong); a farther one gets one offer, Join NAME"),
    "teleport-scene": ("The scene teleports the host's V", "a guest in the moment watches once the host is over 150 m away (Spectator, reason c); nearer, it stays where it stood"),
    "inventory-gate": ("The quest waits on an item in the host's V's inventory that is no session item (not tagged Quest, no keycard)", "the condition reads the host's V's inventory alone (questInventory_ConditionType, §13.347): a guest's pickup of it never satisfies it, unless the pickup was a quest interaction done by the host's V (Interact.reds); a Quest-tagged item or a keycard goes to the host's V whoever looted it (loot.md)"),
    "mount-driver": ("The quest waits for the host's V at the wheel", "the condition reads the host's own V only (questCharacterMount_ConditionType, §13.347): a guest in that driver's seat blocks it until it leaves; the host's scene vehicle refuses a guest the wheel (transit.md), any other car does not (a limit)"),
    "trigger-vehicle": ("An area fires for a vehicle, not for V", "it fires for the host's own body of that vehicle crossing it, whoever drives (§13.347): a host's car a guest drives by hand-over counts; a guest's own car is a copy on the host and never does (a limit)"),
    "trigger-mp": ("An area of the cut multiplayer's kind (all players inside)", "not read by the rule"),
    "no-return": ("A point of no return or an end-game save", "the host's own warning; a guest is told nothing (plan 7)"),
    "ending": ("The credits or the load of the save before the point of no return", "the host's game loads a save under the session (plan 11: to measure)"),
    "scene-no-player": ("A scene of tier 2+ with no player actor", "the tier is set on the host's V all the same"),
    "scene-missing": ("A scene the quest starts that the archives lack", ""),
    "restriction-unknown": ("A restriction the quest applies that the TweakDB lacks", ""),
    "guest-runs-quest": ("A phase a frozen guest always runs (the open world's, by an ancestor) writes a quest's journal", "the guest's own copy of that quest runs beside the host's: two games play it"),
    "guest-story-scene": ("An open-world phase starts a scene filed as a quest's", "it starts on a guest from its own facts, its talk choices closed (story::StoryScene)"),
    "guest-teleport": ("An open-world phase teleports V", "a guest's own game moves its V"),
    "guest-tier": ("An open-world phase sets V's tier", "a guest's own game holds its V"),
    "root-node": ("A node of the root graph that is no flow node", "the root runs on a guest (quests.cpp OwnerOf)"),
    "class-by-parent": ("A phase met both under the open world and under the story", "its class on a guest depends on which parent started it"),
    "router": ("A story phase the router rule runs on a guest", "its gating nodes run; each phase it starts is classed by itself"),
}  # fmt: skip


def summary(audit: Audit) -> list[str]:
    m = audit.model
    total = Counter()
    for kinds in audit.moments.values():
        total.update(kinds)
    lines = [
        f"storyaudit: {len(m.roots)} root(s), {len(m.reached)} phase files reached of {len(audit.data['phases'])},"
        f" {sum(1 for p, st in m.scenes.items() if any(o in ('Story', 'Root') for o, _ in st))} story scenes of {len(audit.data['scenes'])},"
        f" {len(m.nodes_on_guest)} nodes a frozen guest runs, {len(m.routers)} router graph(s)"
    ]
    for kind, n in sorted(total.items()) + sorted(audit.world.items()):
        lines.append(f"  {n:6} {kind}")
    for code in FLAGS:
        if audit.flags.get(code):
            quests = {q for q, _, _ in audit.flags[code]}
            lines.append(f"  flag {code}: {len(audit.flags[code])} in {len(quests)} quest(s)")
    return lines


def order(verdicts: dict) -> list[tuple[str, list[str]]]:
    names = [a for a, _ in ACTS] + ["Open world and the rest"]
    out = []
    for act in names:
        quests = sorted(q for q, v in verdicts.items() if v["act"] == act)
        if quests:
            out.append((act, quests))
    return out


def document(audit: Audit, verdicts: dict) -> str:
    out = [
        "# Story audit: every quest, by the rules",
        "",
        "Generated by `tools/archive/storyaudit.py write` (`task story:audit`) from the game's",
        "quest phases and scenes: do not edit. What it is, how to read it and what it found:",
        "[`story-audit.md`](story-audit.md). A quest's row counts its moments by kind as the rules",
        "class them; its flags are the instances where a rule's answer is to check in game.",
        "",
        "## Flags",
        "",
        "<!-- prettier-ignore -->",
        "| Flag | What | What happens | Instances | Quests |",
        "| --- | --- | --- | --- | --- |",
    ]
    for code, (what, then) in FLAGS.items():
        items = audit.flags.get(code, [])
        if items:
            out.append(f"| `{code}` | {what} | {then} | {len(items)} | {len({q for q, _, _ in items})} |")
    out += [
        "",
        "## Restrictions",
        "",
        "Every gameplay restriction a quest or a scene puts on V (`questGameplayRestrictions_NodeType`, a status",
        "effect set on the player), with its gameplay tags from the TweakDB and what the rule makes of it",
        "(`Restrictions.reds` `IsShared`, `IsRide`, `Spectate.reds` `IsMode`, `IsCamera`; core `records::KindsOf`):",
        "**worn** a guest in the moment wears it, and it makes a moment; **ride** the host's seat in its ride, a",
        "moment, never worn; **weapons**, **phone** worn, no moment alone; **mode**, **camera** the host's own, a",
        "moment; **own** the host's own activity.",
        "",
        "<!-- prettier-ignore -->",
        "| Record | Tags | Rule | Times |",
        "| --- | --- | --- | --- |",
    ]
    for (record, verdict), n in sorted(audit.applied.items(), key=lambda kv: (-kv[1], kv[0][0])):
        if verdict != "none":
            tags = [t for t in audit.tags(record) if t != "GameplayRestriction"]
            out.append(f"| `{audit.name(record)}` | {', '.join(tags) or '-'} | {verdict} | {n} |")
    for act, quests in order(verdicts):
        out += ["", f"## {act}", ""]
        if act in ("Gigs", "Open-world activities", "Open world and the rest"):
            total, flags = Counter(), Counter()
            for q in quests:
                total.update(verdicts[q]["moments"])
                flags.update(verdicts[q]["flags"])
            out.append(f"{len(quests)} entries, together: " + "; ".join(f"{k} {n}" for k, n in sorted(total.items())) + ".")
            if flags:
                out += ["", "Flags: " + ", ".join(f"`{c}` {n}" for c, n in sorted(flags.items())) + "."]
            continue
        for q in quests:
            v = verdicts[q]
            out += [f"### {q}", ""]
            out.append("; ".join(f"{k} {n}" for k, n in v["moments"].items()) + "." if v["moments"] else "No moment of its own.")
            for code in v["flags"]:
                items = sorted({(w, d) for qq, w, d in audit.flags[code] if qq == q})
                shown = "; ".join(f"`{w}`" + (f" ({d})" if d else "") for w, d in items[:6])
                more = f"; and {len(items) - 6} more" if len(items) > 6 else ""
                out += ["", f"- `{code}` ({v['flags'][code]}): {shown}{more}"]
            out.append("")
    return re.sub(r"\n{3,}", "\n\n", "\n".join(out)).rstrip() + "\n"


def have_data() -> bool:
    return (rdar.CACHE / "classes.json").exists() and (rdar.CACHE / "files").is_dir()


def main(argv: list[str]) -> int:
    what = argv[1] if len(argv) > 1 else "check"
    rules = Rules()
    if what == "rules" or not have_data():
        print(
            f"storyaudit: rules read: {len(rules.world)} world, {len(rules.activity)} activity, {len(rules.gig)} gig phases;"
            f" {len(rules.gating)} gating node classes; {len(rules.record_kinds)} records and {len(rules.tag_kinds)} tags of a kind;"
            f" private actors {', '.join(rules.private_actors)}; {len(rules.conversations)} conversations;"
            f" catalogue {len(rules.world_facts)} facts, {len(rules.world_entries)} entries, {len(rules.world_nodes)} nodes,"
            f" {len(rules.world_variants)} variants"
        )
        if what != "rules":
            print("storyaudit: no archive cache here (~/.cache/tandem/archive): the quests are not walked")
        return 0
    db = tweakdb.TweakDB() if tweakdb.PATH.exists() else None
    audit = Audit(extract(), rules, db)
    verdicts = audit.verdicts()
    if what == "quest":
        for q in argv[2:]:
            v = verdicts.get(q)
            print(q, json.dumps(v, indent=1) if v else "not a quest of the audit")
            for code, items in audit.flags.items():
                for qq, where, detail in sorted(set(items)):
                    if qq == q:
                        print(f"  {code}: {where} {detail}")
        return 0
    if what == "flag":
        for qq, where, detail in sorted(set(audit.flags.get(argv[2], []))):
            print(f"{qq}: {where} {detail}")
        return 0
    for line in summary(audit):
        print(line)
    if what == "write":
        BASELINE.write_text(json.dumps(verdicts, indent=2, sort_keys=True) + "\n")
        DOC.write_text(document(audit, verdicts))
        print(f"storyaudit: wrote {BASELINE.relative_to(ROOT)} and {DOC.relative_to(ROOT)}")
        return 0
    if not BASELINE.exists():
        print("storyaudit: no baseline: run `python3 -I tools/archive/storyaudit.py write`")
        return 1
    before = json.loads(BASELINE.read_text())
    changed = sorted(q for q in set(before) | set(verdicts) if before.get(q) != verdicts.get(q))
    for q in changed:
        b, a = before.get(q), verdicts.get(q)
        if b is None or a is None:
            print(f"storyaudit: {q}: {'new' if b is None else 'gone'}")
            continue
        for part in ("moments", "flags"):
            for k in sorted(set(b[part]) | set(a[part])):
                if b[part].get(k, 0) != a[part].get(k, 0):
                    print(f"storyaudit: {q}: {k}: {b[part].get(k, 0)} -> {a[part].get(k, 0)}")
        if b["moments"] == a["moments"] and b["flags"] == a["flags"]:
            print(f"storyaudit: {q}: the same counts, other instances flagged (storyaudit.py quest {q})")
    if changed:
        print(f"storyaudit: {len(changed)} quest(s) differ from the baseline: a rule or the game's data changed."
              " Read each, then `python3 -I tools/archive/storyaudit.py write` and review docs/architecture/story-audit-quests.md")  # fmt: skip
        return 1
    print(f"storyaudit: {len(verdicts)} quests, the verdicts of the baseline")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
