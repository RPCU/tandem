#!/usr/bin/env python3
"""Our own TweakDB record names, and the rules around them
(docs/architecture/mod-compat.md, "Record names").

A record's name is not in the game's TweakDB, only its id (the name's CRC-32
and length): TDBID.ToStringDEBUG returns one only when another mod supplies
the names (Cyber Engine Tweaks), an empty string on a clean install. So the
logs name records from our own table, core/src/record_names.inc: every
record our scripts, tweaks, natives, core, the mock player, the pilot and
the scenarios name, hash to name, generated here from the sources.

  write       regenerate the table
  check       (default) the table is current; ToStringDEBUG only in
              TandemNames (scripts/tandem/Names.reds); a name from
              TandemNames.Of (or a helper returning one) never compared;
              every record a scenario names is in the table; the 2.51
              checks below
  scenarios   that last part alone (task scenarios:check)
  tweakdb [FILE]  regenerate tools/records-2.51.txt from the game's
              TweakDB (r6/cache/tweakdb_ep1.bin; default TANDEM_TWEAKDB or
              ~/.cache/tandem/tweakdb/tweakdb_ep1.bin): refused while the
              sources name a record 2.51 lacks

2.51's records, without the game's files (tools/records-2.51.txt, written
by `tweakdb`): every record the mock player, the simulator (peer/) and the
scenarios name is one of 2.51's TweakDB (the simulated guest's camo,
BaseStatusEffect.OpticalCamoPlayerBuff, and a car of 2.50's mods' were
none: soak-host, soak-guest, b32), and a scenario's `name:PART` finds a
boss record of our table (`boss spawn`'s search: Woodman's record is
rarity Normal, b32). A record is fit for its use too (problems_fit): a boss
has a name, an item goes in the hand it is given to, a hack is a program's. With the TweakDB cached, the list is checked current.

A line that must compare a name (a test command's search by name) says why
in a comment starting `// names:` on it or the line above.

Usage: tools/record-names.py [write|check|scenarios|tweakdb [FILE]]   (exit 1 on a finding)
"""

import functools
import os
import re
import sys
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tools/archive"))

import tweakdb  # noqa: E402

TABLE = ROOT / "core/src/record_names.inc"
RECORDS = ROOT / "tools/records-2.51.txt"
TWEAKDB = Path(os.environ.get("TANDEM_TWEAKDB", Path.home() / ".cache/tandem/tweakdb/tweakdb_ep1.bin"))
SCRIPTS = ROOT / "scripts/tandem"
NAMES_REDS = SCRIPTS / "Names.reds"
SCENARIOS = ROOT / "tools/scenarios"

# TweakDB's top-level namespaces the game's own scripts name (final.reds
# 2.50, `t"NS.…"`); our sources add theirs (their t"" literals, our tweaks).
VANILLA_NS = set(
    """Ability AccelerateTowardsParameters AdamSmasher AIActionTarget
AIExposureMethodType AIGeneralSettings AimAssist AIQuickHack
AIQuickHackStatusEffect AIRingType AIRole AIThreatPersistenceSource Ammo
AttachmentSlots Attacks Attitudes BaseStatPools BaseStats BaseStatusEffect
Channels Character CharacterRandomization Chimera ChoiceCaptionParts
ChoiceIcons Codex Constants CPGOGRewards Crafting cyberware CyberwareAction
DeviceAction DeviceContentAssignment device_descriptions DeviceFXPackage
DeviceIcons DevicesUIDefinitions DevicesUIStyles DynamicSpawnSystem Effectors
EquipmentArea EquipmentGLP Factions FastTravel GameplayRestriction GlobalStats
HitReactionThresholdModifiers HudEnhancer IdleActions Interactions
ItemCategory items Items Keycards LifePaths LootPrereqs MantisBladesAttacks
MapMappinUIProfile MappinIcons Mappins MappinUIRuntimeProfile
MappinUISpawnProfile MechanicalLightPreset MiniGame MinigameAction
MinigameTraps minigame_v2 MinimapMappinUIProfile Minotaur Network NewPerks
NPCAttacks Oda Payment Perks PhoneAvatars photo_mode player
playerStateMachineFinisher playerStateMachineLocomotion
playerStateMachineMelee playerStateMachineStamina PreventionData
PreventionStatusEffect PreventionSystem Price Proficiencies ProgressionBuilds
projectile Query QuestRewards QuickHack RadioStation ReactionPresets Royce
RPGActionRewards RTDB rumble Sasquatch scanning scanning_devices
screen_messages Senses ShootingPatterns SmartGun StatusEffect stims
StrongArmsAttacks Takedown TargetTracking timeSystem UIAttributePresets
UICharacterCreationGeneral UIIcon UIJournalIcons UIMaps Upgrading Vehicle
vehicles Vendors weapons WeaponsTooltip WorkspotStatus WorldMap
WorldMappinUIProfile""".split()
)

# A file's name, not a record's.
EXTENSIONS = {"reds", "sh", "md", "ini", "log", "cpp", "hpp", "txt", "py", "go", "tweak", "yaml", "json", "ent", "exe", "dll"}

LITERAL = re.compile(r't"([A-Za-z][A-Za-z0-9_]*\.[A-Za-z0-9_.]+)"')
CREATE = re.compile(r'TDBID\.Create\("([A-Za-z][A-Za-z0-9_]*\.[A-Za-z0-9_.]+)"\)')
TWEAK_KEY = re.compile(r"^([A-Za-z][A-Za-z0-9_]*\.[A-Za-z0-9_.]+)\s*[:{]", re.M)
TOKEN = re.compile(r"(?<![A-Za-z0-9_.\\])([A-Za-z][A-Za-z0-9_]*(?:\\?\.[A-Za-z0-9_]+)+)")


def record_id(name):
    data = name.encode()
    return zlib.crc32(data) | (len(data) << 32)


def files(*patterns):
    for pattern in patterns:
        yield from sorted(ROOT.glob(pattern))


def tokens(text, spaces):
    """Record names in free text: NS.rest with NS a namespace, not a file."""
    out = set()
    for match in TOKEN.finditer(text):
        name = match.group(1).replace("\\.", ".").rstrip(".")
        end = match.end()
        if end < len(text) and text[end] == "(":
            continue  # a call (Vehicle.Foo(...))
        parts = name.split(".")
        # (A lowercase namespace, player.x, is a field in free text: only a
        # t"" literal names one.)
        if len(parts) < 2 or not parts[0][0].isupper() or parts[0] not in spaces or parts[-1] in EXTENSIONS:
            continue
        out.add(name)
    return out


# A record name with a group in a scenario's pattern:
# Attacks\.Reflexes_Right_Milestone_2_(Parry)?Deflect names two records (the
# group read as a call hid both: pair-blade-deflect, 2026-12-05).
GROUP = re.compile(r"([A-Za-z][A-Za-z0-9_]*\\?\.[A-Za-z0-9_]*)\(([A-Za-z0-9_|]+)\)(\?)?([A-Za-z0-9_]*)")


def expand_groups(text):
    """The record names a group inside one spells."""
    out = []
    for m in GROUP.finditer(text):
        head, alts, optional, tail = m.groups()
        out += [head + alt + tail for alt in alts.split("|")] + ([head + tail] if optional else [])
    return out


def scenario_names(spaces):
    out = {}
    for path in files("tools/scenarios/*.sh", "tools/scenarios/**/*.sh"):
        text = path.read_text(errors="replace")
        for name in tokens(text + "\n" + " ".join(expand_groups(text)), spaces):
            out.setdefault(name, path.relative_to(ROOT))
    return out


@functools.lru_cache(maxsize=1)
def collect():
    spaces = set(VANILLA_NS)
    names = set()
    reds = list(files("scripts/tandem/*.reds"))
    for path in reds:
        text = path.read_text(errors="replace")
        for name in LITERAL.findall(text) + CREATE.findall(text):
            names.add(name)
            spaces.add(name.split(".")[0])
    tweaks = list(files("tweaks/**/*.tweak", "tweaks/**/*.yaml"))
    for path in tweaks:
        for name in TWEAK_KEY.findall(path.read_text(errors="replace")):
            names.add(name)
            spaces.add(name.split(".")[0])
    for path in reds + tweaks + list(
        files(
            "core/**/*.cpp",
            "core/**/*.hpp",
            "plugin/src/**/*.cpp",
            "plugin/src/**/*.hpp",
            "peer/**/*.cpp",
            "peer/**/*.hpp",
            "tools/pilot/**/*.go",
        )
    ):
        if path == TABLE:
            continue
        names |= tokens(path.read_text(errors="replace"), spaces)
    names |= set(scenario_names(spaces))
    return names, spaces


def render(names):
    by_id = {}
    for name in sorted(names):
        by_id.setdefault(record_id(name), name)
    lines = [
        "// Generated by tools/record-names.py (task names:check): every TweakDB",
        "// record our sources name, by id (CRC-32 of the name, its length above",
        "// it), for the logs (records::NameOf). Do not edit: run",
        "// `python3 tools/record-names.py write`.",
    ]
    for key in sorted(by_id):
        lines.append(f'{{0x{key:010x}ull, "{by_id[key]}"}},')
    return "\n".join(lines) + "\n"


def table_names():
    if not TABLE.exists():
        return set()
    return set(re.findall(r'"([^"]+)"\}', TABLE.read_text()))


FUNC = re.compile(r"^\s*(?:(?:public|private|protected|final|static|cb|native|const)\s+)*func\s+(\w+)")
CLASS = re.compile(r"^(?:(?:public|private|abstract|final|native|importonly)\s+)*class\s+(\w+)")
COMPARE = re.compile(r"\b(StrContains|StrBeginsWith|StrEndsWith|StrFindFirst|StrFindLast|Equals|NotEquals|ArrayContains)\(")


def args_of(line, start):
    """The text inside the parentheses opened at line[start - 1]."""
    depth = 1
    i = start
    while i < len(line) and depth:
        depth += {"(": 1, ")": -1}.get(line[i], 0)
        i += 1
    return line[start : i - 1]


def lint():
    problems = []
    reds = sorted(SCRIPTS.glob("*.reds"))
    # Helpers whose answer is a name (a return of TandemNames.Of): called as
    # Class.Method( anywhere, this.Method( in their own file.
    helpers = {}
    for path in reds:
        func = cls = None
        for line in path.read_text(errors="replace").splitlines():
            c = CLASS.match(line)
            if c:
                cls = c.group(1)
            m = FUNC.match(line)
            if m:
                func = m.group(1)
            if func and cls and "return" in line and "TandemNames.Of(" in line and path != NAMES_REDS:
                helpers.setdefault(path, set()).add((cls, func))
    qualified = [rf"{c}\.{f}" for found in helpers.values() for c, f in sorted(found)]
    for path in reds:
        own = [rf"this\.{f}" for _, f in sorted(helpers.get(path, ()))]
        name_call = re.compile(r"(?<![\w.])(?:TandemNames\.Of|" + "|".join(qualified + own) + r")\(")
        rel = path.relative_to(ROOT)
        lines = path.read_text(errors="replace").splitlines()
        named = set()
        for i, line in enumerate(lines):
            code = line.split("//", 1)[0]
            if FUNC.match(line):
                named = set()
            # A `// names:` comment on the line or in the comment block above it.
            j = i - 1
            while j >= 0 and lines[j].strip().startswith("//") and not lines[j].strip().startswith("// names:"):
                j -= 1
            allowed = "// names:" in line or (j >= 0 and lines[j].strip().startswith("// names:"))
            if "ToStringDEBUG" in code and path != NAMES_REDS:
                problems.append(f"{rel}:{i + 1}: TDBID.ToStringDEBUG outside TandemNames (empty without CET): TandemNames.Of for a log, an id or the record's data for a decision")
            m = re.match(r"\s*let\s+(\w+)\s*(?::[^=]+)?=\s*(.*)", code)
            if m and name_call.search(m.group(2)):
                named.add(m.group(1))
            if allowed:
                continue
            for c in COMPARE.finditer(code):
                inner = args_of(code, c.end())
                if name_call.search(inner) or any(re.search(rf"\b{v}\b", inner) for v in named):
                    problems.append(f"{rel}:{i + 1}: a record's name compared ({c.group(1)}): compare ids or read the record")
            equal = any(re.search(rf"\b{v}\b\s*[!=]=(?!=)|[!=]=\s*\b{v}\b", code) for v in named)
            for call in name_call.finditer(code):
                after = code[call.end() :]
                inner = args_of(code, call.end())
                if re.match(r"\s*[!=]=", after[len(inner) + 1 :]) or re.search(r"[!=]=\s*$", code[: call.start()]):
                    equal = True
            if equal:
                problems.append(f"{rel}:{i + 1}: a record's name compared (==): compare ids or read the record")
    return problems


WILDCARD = re.compile(r"(?<![A-Za-z0-9_])([A-Z][A-Za-z0-9_]*)\\\.[\[(]")
PEER = re.compile(r"\s*(?:expect_peer2?|reject_peer)\b")
ANY_RECORD = re.compile(r"\[[^]]*[A-Za-z]-[A-Za-z][^]]*\][+*]\\{0,2}\.\[[^]]*\][+*]|\[(?=[^]]*[A-Za-z]-[A-Za-z])(?=[^]]*\.)[^]]*\][+*]")


def self_check():
    """The two scenario mistakes of 2026-12-05 are still found."""
    assert set(expand_groups(r"strike \(Attacks\.Reflexes_Right_Milestone_2_(Parry)?Deflect\)")) == {
        r"Attacks\.Reflexes_Right_Milestone_2_ParryDeflect", r"Attacks\.Reflexes_Right_Milestone_2_Deflect"}
    assert ANY_RECORD.search(r'type (7|12), attack [A-Za-z_]+\.[A-Za-z_0-9]+" 45')
    assert ANY_RECORD.search(r"expect 'street: [A-Za-z0-9_.]+ put out of seat_front_left' 5")
    assert not ANY_RECORD.search(r"at [0-9]+\.[0-9]+ m") and not ANY_RECORD.search(r"($RECORD)")


def check_scenarios(have):
    self_check()
    _, spaces = collect()
    problems = []
    for name, path in sorted(scenario_names(spaces).items()):
        if name not in have:
            problems.append(f"{path}: names {name}, not in core/src/record_names.inc: run python3 tools/record-names.py write")
    # A wildcard record in the game's log: the table holds only the names
    # our sources give, another logs as its id (the mock player's log
    # writes its own names).
    for path in files("tools/scenarios/*.sh"):
        for i, line in enumerate(path.read_text(errors="replace").splitlines()):
            if line.lstrip().startswith("#") or PEER.match(line):
                continue
            for m in WILDCARD.finditer(line):
                if m.group(1) in spaces:
                    problems.append(f"{path.relative_to(ROOT)}:{i + 1}: a {m.group(1)} record by wildcard: one our sources do not name logs as <TDBID:...> without CET: $VEHICLE (tools/scenario.sh) or the record's name")
            # Any record by wildcard, its namespace too ([A-Za-z_]+\.[A-Za-z_0-9]+):
            # the same (pair-arms' attack, logged <TDBID:6205A15F:2C>, 2026-12-05).
            for m in ANY_RECORD.finditer(line):
                problems.append(f"{path.relative_to(ROOT)}:{i + 1}: a record by wildcard ({m.group(0)}): one our sources do not name logs as <TDBID:...> without CET: $RECORD (tools/scenario.sh)")
    return problems


# ---------------------------------------------------------------- 2.51's TweakDB
class TweakDB(tweakdb.TweakDB):
    """2.51's records, and what the scenarios need of one (its kind and fit)."""

    def has(self, name):
        return record_id(name) in self.records

    def kind(self, name):
        """A Character record's kind as boss spawn's search reads it."""
        rarity = self.field(record_id(name), "rarity", "TweakDBID")
        npc = self.field(record_id(name), "characterType", "TweakDBID")
        for kind, wanted in (("chimera", npc == record_id("NPCType.Chimera")),
                             ("cerberus", npc == record_id("NPCType.Cerberus")),
                             ("boss", rarity == record_id("NPCRarity.Boss"))):
            if wanted:
                return kind
        return "-"

    def fit(self, name):
        """What the record can be used for, in words (problems_fit)."""
        record, space = record_id(name), name.split(".")[0]
        if space == "Character":
            keys = [self.field(record, f, "gamedataLocKeyWrapper") for f in ("displayName", "fullDisplayName")]
            return ["named" if any(keys) else "nameless"]
        if space == "Items":
            slots = self.field(record, "placementSlots", "array:TweakDBID") or []
            hands = (("right", "AttachmentSlots.WeaponRight"), ("left", "AttachmentSlots.WeaponLeft"))
            return [word for word, slot in hands if record_id(slot) in slots] or ["nohand"]
        if space == "QuickHack":
            lists = self.flats("array:TweakDBID").values()
            return ["listed" if any(record in values for values in lists) else "unlisted"]
        return []


# A record literal of C++ ("Ns.name", TweakDBID("Ns.name")).
CPP_RECORD = re.compile(r'"([A-Za-z][A-Za-z0-9_]*\.[A-Za-z0-9_.]+)"')
# A scenario's search by name: `boss spawn|find name:PART`.
NAME_LOOKUP = re.compile(r"(?<![\w:])name:([A-Za-z0-9_]+)")


def used_250(spaces):
    """{name: where} of every record the mock player, the simulator and the
    scenarios name (their code, not their comments). Ours and stand-ins for
    a mod's (Tandem…), a prefix (Character.LightCrowd_) and a prefix cut
    (${item#Items.Grenade}) are none of 2.51's on purpose."""
    out = {}
    for path in files("peer/**/*.cpp", "peer/**/*.hpp"):
        for number, line in enumerate(path.read_text(errors="replace").splitlines(), 1):
            for name in CPP_RECORD.findall(line.split("//", 1)[0]):
                if name.split(".")[0] in spaces and name.split(".")[-1] not in EXTENSIONS:
                    out.setdefault(name, f"{path.relative_to(ROOT)}:{number}")
    for path in files("tools/scenarios/*.sh", "tools/showcase/shots/*.sh"):
        for number, line in enumerate(path.read_text(errors="replace").splitlines(), 1):
            if "." not in line or line.lstrip().startswith("#"):
                continue
            for name in tokens(line + " " + " ".join(expand_groups(line)), spaces):
                if re.search(r"[#%]" + re.escape(name).replace(r"\.", r"\\?\."), line):
                    continue
                out.setdefault(name, f"{path.relative_to(ROOT)}:{number}")
    return {n: w for n, w in out.items() if "tandem" not in n.lower() and not n.endswith("_")}


def lookups():
    """{PART: where} of each scenario's `name:PART`."""
    out = {}
    for path in files("tools/scenarios/*.sh"):
        for number, line in enumerate(path.read_text(errors="replace").splitlines(), 1):
            if not line.lstrip().startswith("#"):
                for part in NAME_LOOKUP.findall(line):
                    out.setdefault(part.lower(), f"{path.relative_to(ROOT)}:{number}")
    return out


def found_by(part, have):
    """The Character records of our table a `name:PART` search holds."""
    return sorted(n for n in have if n.startswith("Character.") and part in n.lower())


def read_250():
    """{name: kind} of tools/records-2.51.txt."""
    return {name: words[0] if words else "" for name, words in read_fit().items()}


def read_fit():
    """{name: [kind, fit…]} of tools/records-2.51.txt."""
    out = {}
    if RECORDS.exists():
        for line in RECORDS.read_text().splitlines():
            if line and not line.startswith("#"):
                name, *words = line.split()
                out[name] = words
    return out


def render_250(used, have, db):
    """tools/records-2.51.txt from the TweakDB, and what 2.51 lacks."""
    names = {n for n in used if db.has(n)}
    for part in lookups():
        names |= {n for n in found_by(part, have) if db.has(n)}
    lines = [
        "# Generated by tools/record-names.py tweakdb (task names:check): the records",
        "# the mock player, the simulator and the scenarios name that 2.51's TweakDB",
        "# holds (r6/cache/tweakdb_ep1.bin), and each Character record a scenario's",
        "# name:PART finds, with its kind (boss, chimera, cerberus; - for none) and",
        "# what it fits: a character named or nameless, the hands an item goes in,",
        "# a hack listed by a program or a character or not.",
        "# Do not edit: run `python3 tools/record-names.py tweakdb [FILE]`.",
    ]
    for name in sorted(names):
        kind = [db.kind(name)] if name.startswith("Character.") else ["-"] if name.startswith(("Items.", "QuickHack.")) else []
        lines.append(" ".join([name, *kind, *db.fit(name)]))
    return "\n".join(lines) + "\n", sorted(n for n in used if not db.has(n))


def problems_250(used, listed, parts, have):
    """Every record used is one of 2.51's (as last read); each name:PART
    finds a boss record of our table."""
    problems = []
    for name, where in sorted(used.items(), key=lambda kv: kv[1]):
        if name not in listed:
            problems.append(f"{where}: {name} is no record of 2.51's TweakDB as tools/records-2.51.txt last read it: name one of 2.51's, or, the game's TweakDB cached, run python3 tools/record-names.py tweakdb")
    for part, where in sorted(parts.items(), key=lambda kv: kv[1]):
        found = found_by(part, have)
        if not found:
            problems.append(f"{where}: name:{part} finds no Character record of our names table (core/src/record_names.inc): name its record in a scenario, or use it")
        elif not any(listed.get(n, "-") not in ("-", "") for n in found):
            unread = [n for n in found if n not in listed]
            why = f"{', '.join(unread)} not read yet: run python3 tools/record-names.py tweakdb" if unread else f"{', '.join(found)}: no boss in 2.50 (rarity, type)"
            problems.append(f"{where}: name:{part} finds no boss record ({why}); boss spawn's search then takes any Character record")
    return problems


# What a scenario or a shot does with a record: (its words, the record must
# be, what goes wrong otherwise).
RECORD = r"[\"']?((?:Items|QuickHack)\.[A-Za-z0-9_]+)"
USES = (
    (re.compile(r"(?:\btest give|\bstory scene prop|--hold) " + RECORD), "right", "it does not go in the right hand"),
    (re.compile(r"--hold-left " + RECORD), "left", "it does not go in the left hand"),
    (re.compile(r"\b(?:hack npc|optics hack) " + RECORD), "listed", "no program holds it: no deck can run it"),
)


def problems_fit(lines, fits):
    """Each record named is fit for its use: `lines` are (where, text)."""
    problems = []
    for where, text in lines:
        for name in sorted(set(re.findall(r"\bCharacter\.[A-Za-z0-9_]+", text))):
            words = fits.get(name, [])
            if "nameless" in words and words[0] != "-":
                problems.append(f"{where}: {name} is a boss with no name in 2.51's TweakDB: its bar shows the entity's (NC RESIDENT); name the record the quest spawns")
        for pattern, wanted, why in USES:
            for name in pattern.findall(text):
                if name in fits and len(fits[name]) < 2:
                    problems.append(f"{where}: {name}: tools/records-2.51.txt does not say what it fits (a row of before): run python3 tools/record-names.py tweakdb")
                elif name in fits and wanted not in fits[name]:
                    problems.append(f"{where}: {name}: {why} (2.51's TweakDB)")
    return problems


def used_lines():
    for path in files("tools/scenarios/*.sh", "tools/showcase/shots/*.sh"):
        for number, line in enumerate(path.read_text(errors="replace").splitlines(), 1):
            if not line.lstrip().startswith("#"):
                yield f"{path.relative_to(ROOT)}:{number}", line


def self_check_fit():
    """The unfit records of 12-20 and 12-23 are found: a boss the bar called
    NC RESIDENT, a scene prop for the left hand alone, a hack of no deck."""
    fits = {"Character.main_boss_sasquatch": ["boss", "nameless"], "Character.q110_animals_boss": ["boss", "named"],
            "Character.kab_ganger": ["-", "nameless"], "Items.FirstAidWhiffV0": ["-", "left"], "QuickHack.Gone": ["-", "unlisted"]}
    for text in ("${BOSS_RECORD:-Character.main_boss_sasquatch}", "cmd story scene prop Items.FirstAidWhiffV0", "cmd hack npc QuickHack.Gone"):
        assert problems_fit([("x.sh:1", text)], fits), text
    assert "record-names.py tweakdb" in problems_fit([("x.sh:1", "cmd test give Items.Old")], {"Items.Old": []})[0]
    for text in ("${BOSS_RECORD:-Character.q110_animals_boss}", "cmd npc hostile Character.kab_ganger", "--hold-left Items.FirstAidWhiffV0"):
        assert not problems_fit([("x.sh:1", text)], fits), text


def self_check_250():
    """The 2.50 mistakes of b32 are still found: the simulated camo, a
    street car 2.51 lacks, and name:woodman (rarity Normal)."""
    used = used_250({"BaseStatusEffect", "Vehicle", "Character"} | VANILLA_NS)
    assert all(not n.lower().startswith("tandem") for n in used)
    listed = read_250()
    for name in ("BaseStatusEffect.OpticalCamoPlayerBuff", "Vehicle.v_standard25_mizutani_hozuki"):
        assert name not in listed and problems_250({name: "peer/sim/src/player.cpp:571"}, listed, {}, set())
    assert CPP_RECORD.findall('.camo = TweakDBID("BaseStatusEffect.OpticalCamoPlayerBuff")}')
    have = {"Character.sq026_woodman"}
    assert problems_250({}, {"Character.sq026_woodman": "-"}, {"woodman": "x.sh:1"}, have)
    assert problems_250({}, {}, {"woodman": "x.sh:1"}, set())
    assert not problems_250({}, {"Character.sq026_woodman": "boss"}, {"woodman": "x.sh:1"}, have)


def check_250(have, spaces):
    self_check_250()
    self_check_fit()
    used, listed = used_250(spaces), read_250()
    problems = problems_250(used, listed, lookups(), have) + problems_fit(used_lines(), read_fit())
    if TWEAKDB.exists():
        text, lacking = render_250(used, have, TweakDB(TWEAKDB))
        if text != (RECORDS.read_text() if RECORDS.exists() else "") and not lacking:
            problems.append(f"tools/records-2.51.txt is not current with {TWEAKDB}: run python3 tools/record-names.py tweakdb")
    return problems


def main(argv):
    mode = argv[1] if len(argv) > 1 else "check"
    if mode == "tweakdb":
        path = Path(argv[2]) if len(argv) > 2 else TWEAKDB
        if not path.exists():
            print(f"record-names: no TweakDB at {path} (the game's r6/cache/tweakdb_ep1.bin; TANDEM_TWEAKDB)", file=sys.stderr)
            return 2
        _, spaces = collect()
        used = used_250(spaces)
        text, lacking = render_250(used, table_names(), TweakDB(path))
        for name in lacking:
            print(f"{used[name]}: {name} is no record of 2.51's TweakDB ({path})")
        if lacking:
            print(f"record-names: {len(lacking)} record(s) 2.51 lacks: tools/records-2.51.txt not written")
            return 1
        RECORDS.write_text(text)
        print(f"record-names: {sum(not line.startswith('#') for line in text.splitlines())} records written to {RECORDS.relative_to(ROOT)}")
        return 0
    if mode == "write":
        names, _ = collect()
        TABLE.write_text(render(names))
        print(f"record-names: {len(names)} names written to {TABLE.relative_to(ROOT)}")
        return 0
    have = table_names()
    if mode == "scenarios":
        problems = check_scenarios(have) + check_250(have, collect()[1])
    elif mode == "check":
        names, spaces = collect()
        problems = []
        if not TABLE.exists() or TABLE.read_text() != render(names):
            missing = sorted(names - have)[:5]
            problems.append(f"core/src/record_names.inc is not current ({len(names - have)} name(s) missing{': ' + ', '.join(missing) if missing else ''}; {len(have - names)} gone): run python3 tools/record-names.py write")
        problems += check_scenarios(have) + lint() + check_250(have, spaces)
    else:
        print(__doc__, file=sys.stderr)
        return 2
    for problem in problems:
        print(problem)
    if problems:
        print(f"record-names: {len(problems)} problem(s)")
        return 1
    print(f"record-names: ok, {len(have)} names")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
