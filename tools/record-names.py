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
              every record a scenario names is in the table
  scenarios   that last part alone (task scenarios:check)

A line that must compare a name (a test command's search by name) says why
in a comment starting `// names:` on it or the line above.

Usage: tools/record-names.py [write|check|scenarios]   (exit 1 on a finding)
"""

import re
import sys
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TABLE = ROOT / "core/src/record_names.inc"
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


def main(argv):
    mode = argv[1] if len(argv) > 1 else "check"
    if mode == "write":
        names, _ = collect()
        TABLE.write_text(render(names))
        print(f"record-names: {len(names)} names written to {TABLE.relative_to(ROOT)}")
        return 0
    have = table_names()
    if mode == "scenarios":
        problems = check_scenarios(have)
    elif mode == "check":
        names, _ = collect()
        problems = []
        if not TABLE.exists() or TABLE.read_text() != render(names):
            missing = sorted(names - have)[:5]
            problems.append(f"core/src/record_names.inc is not current ({len(names - have)} name(s) missing{': ' + ', '.join(missing) if missing else ''}; {len(have - names)} gone): run python3 tools/record-names.py write")
        problems += check_scenarios(have) + lint()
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
