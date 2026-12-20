"""Which of V's scene poses and workspots have a third-person animation:
the audit of research §13.183, read from the game's own data.

    python3 -I tools/archive/poses.py [--host anya] [--tsv FILE] [--summary]

For every workspot (found by class, tools/archive/scan.py) its final anim
sets name the rig each is for (`workWorkspotTree.finalAnimsets[].rig`); for
every scene, its player actor's body sets (`playerActors[].
bodyCinematicAnimSets` into `resouresReferences.cinematicAnimSets`), the
animations the scene plays on that actor (`scnPlaySkAnimEvent` with the
player's performer id, actor id << 8 | 1, and the tier the event sets),
the workspots it puts the player in (`questUseWorkspotNodeDefinition`
inside the scene with `isPlayer`), and the recorded (.scenerid) clips.

A set is first person when its rig is the player's first-person skeleton
(player_*_skeleton.rig, what player_{wa,ma}_fpp.ent animate), third person
when it is the humanoid base rig a puppet uses (woman_base, man_base: what
player_{wa,ma}_tpp.ent animate). The plugin decides at run time against the
puppet's own rig (docs/architecture/fpp-poses.md); these names are the
audit's, read from the templates.

The TSV (docs/research/data/v-poses-2.50.tsv) is the tests' input for the
run-time rule (tests/fpp_poses_test.cpp).
"""

from __future__ import annotations

import argparse
import collections
import json
import re
import struct
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import cr2w  # noqa: E402
import rdar  # noqa: E402

FPP = {
    "base\\characters\\entities\\player\\player_woman_skeleton.rig": "fpp_wa",
    "base\\characters\\entities\\player\\player_man_skeleton.rig": "fpp_ma",
}
TPP = {
    "base\\characters\\base_entities\\woman_base\\woman_base.rig": "tpp_wa",
    "base\\characters\\base_entities\\man_base\\man_base.rig": "tpp_ma",
}
GENDER = {"wa": ("fpp_wa", "tpp_wa"), "ma": ("fpp_ma", "tpp_ma")}

# The audit's cases (the brief's list), by words in a path or an animation
# name. Research only: the plugin never reads names.
CASES = [
    ("wheelchair", r"wheelchair"),
    ("ripperdoc chair", r"ripper|ripdoc|cyberware_chair|ripperdoc"),
    ("Viktor's chair", r"vik(tor)?_?(clinic|chair)|q001_.*chair|chair_ripper"),
    ("bed", r"bed\b|_bed_|bed__|sleep|lie_bed|lying_on_bed"),
    ("bathtub", r"bath|tub\b|_tub_|bathtub"),
    ("shower", r"shower"),
    ("braindance chair", r"braindance|_bd_|bd_chair|bd__"),
    ("carried", r"carr(y|ied)|carrying|_carried|pick_?up_player|player_carried"),
    ("dragged", r"drag(ged)?\b|_drag"),
    ("tied up", r"tied|tie_up|bound|cuffed|restrain|hang(ing|ed)_"),
    ("car seat", r"vehicle|car_|_car\b|seat|driver|passenger|sit_car"),
    ("elevator", r"elevator|lift_"),
    ("table", r"table"),
    ("bar", r"bar_|_bar\b|bar__|counter|stool"),
    ("sitting", r"sit_|_sit|sitting|chair|bench|couch|sofa"),
    ("lying down", r"lie_|lying|_lie|on_ground|laying"),
    ("kneeling", r"kneel|on_knees"),
    ("crawling", r"crawl"),
    ("grab", r"grab|choke|grapple|chokehold|pinned"),
    ("Mikoshi", r"mikoshi|q204|q203_.*mik"),
    ("surgery (PL)", r"surgery|q306|operation|operating"),
    ("mirror", r"mirror"),
    ("smoke, drink", r"smok|drink|cig"),
    ("phone, computer", r"phone|computer|terminal|laptop"),
]


def classify_rig(path: str) -> str:
    p = path.lower()
    if p in FPP:
        return FPP[p]
    if p in TPP:
        return TPP[p]
    return "other"


class Reader:
    def __init__(self, depot: rdar.Depot, names: dict[int, str]):
        self.depot = depot
        self.names = names
        self.anims: dict[str, tuple[str, set[str], int]] = {}

    def parse(self, key) -> cr2w.Cr2w | None:
        try:
            data = self.depot.read(key)
        except (IOError, ValueError):
            return None
        if not data or data[:4] != b"CR2W":
            return None
        try:
            file = cr2w.Cr2w(data)
        except Exception:
            return None
        for imp in file.imports:
            self.names.setdefault(rdar.fnv1a64(imp.path), imp.path)
        return file

    def animset(self, path: str) -> tuple[str, set[str], int]:
        """An anim set's rig kind, its animations' names, its rig path hash."""
        if path in self.anims:
            return self.anims[path]
        result = ("missing", set(), 0)
        file = self.parse(path)
        if file:
            root = file.root().props
            rig = root.get("rig") or ""
            names = set()
            for h in root.get("animations", []) or []:
                entry = file.resolve(h)
                anim = file.resolve(entry.get("animation")) if isinstance(entry, dict) else None
                if isinstance(anim, dict) and isinstance(anim.get("name"), str):
                    names.add(anim["name"])
            result = (classify_rig(rig), names, rdar.fnv1a64(rig) if rig else 0)
        self.anims[path] = result
        return result


def workspot_tree(file: cr2w.Cr2w) -> dict | None:
    for e in file.exports:
        if e.cls == "workWorkspotTree":
            return e.props
    return None


def tree_anim_names(file: cr2w.Cr2w) -> set[str]:
    names = set()
    for e in file.exports:
        for key in ("animName", "idleAnim"):
            v = e.props.get(key)
            if isinstance(v, str) and v and v != "None":
                names.add(v)
    return names


def workspot_row(reader: Reader, tree: dict, used: set[str]) -> dict:
    """Per rig kind: does a set exist, and does it hold every animation the
    tree plays."""
    kinds: dict[str, set[str]] = collections.defaultdict(set)
    rigs = []
    for entry in tree.get("finalAnimsets", []) or []:
        rig = entry.get("rig") or ""
        kind = classify_rig(rig)
        setup = entry.get("animations") or {}
        paths = [x.get("animSet") for x in (setup.get("cinematics", []) or []) if isinstance(x, dict)]
        paths += [x.get("animSet") for x in (setup.get("gameplay", []) or []) if isinstance(x, dict)]
        paths += [p for p in (entry.get("loadingHandles", []) or []) if isinstance(p, str)]
        # A rig listed with no anim set holds no animation for it: every
        # boss grab's victim workspot lists the base rigs so, empty
        # (research combat.md §13.412; the run-time read skips them too).
        if not [p for p in paths if p]:
            continue
        rigs.append(rdar.fnv1a64(rig) if rig else 0)
        have = set()
        for p in paths:
            if p:
                have |= reader.animset(p)[1]
        kinds[kind] |= have or {"?"}
    out = {"rigs": rigs}
    for gender, (fpp, tpp) in GENDER.items():
        has_fpp = fpp in kinds
        has_tpp = tpp in kinds
        missing = sorted(n for n in used if has_tpp and kinds[tpp] != {"?"} and n not in kinds[tpp])
        if has_tpp and not missing:
            verdict = "tpp"
        elif has_tpp:
            verdict = "partial"
        elif has_fpp:
            verdict = "fpp-only"
        else:
            verdict = "not-v"
        out[gender] = verdict
        out[gender + "_missing"] = missing
    return out


def case_of(text: str) -> str:
    t = text.lower()
    for name, pattern in CASES:
        if re.search(pattern, t):
            return name
    return "other"


def tier_of(file: cr2w.Cr2w, handle) -> int:
    data = file.resolve(handle)
    if isinstance(data, dict):
        m = re.match(r"gameSceneTier(\d)Data", data.get("__class__", ""))
        if m:
            return int(m.group(1))
        if data.get("__class__") == "gameSceneTierDataMotionConstrained":
            return 3
    return 0


def anim_name_of(file: cr2w.Cr2w, handle) -> str:
    if not isinstance(handle, cr2w.Handle) or not 0 <= handle < len(file.exports):
        return ""
    e = file.exports[handle]
    raw = file.data[e.offset : e.offset + e.size]
    # scnAnimName: an empty property list, its type, then the name (the
    # last u16).
    if len(raw) < 2:
        return ""
    (i,) = struct.unpack_from("<H", raw, len(raw) - 2)
    return file.names[i] if 0 < i < len(file.names) else ""


def scene_rows(reader: Reader, path: str, file: cr2w.Cr2w, workspots: dict) -> list[dict]:
    root = file.root().props
    refs = root.get("resouresReferences") or {}
    cinematic = refs.get("cinematicAnimSets", []) or []
    players = root.get("playerActors", []) or []
    if not players:
        return []
    performers = {}
    body_kinds: dict[str, set[str]] = collections.defaultdict(set)
    for actor in players:
        aid = (actor.get("actorId") or {}).get("id", 0)
        performers[(aid << 8) | 1] = actor
        for ref in actor.get("bodyCinematicAnimSets", []) or []:
            i = ref.get("id", -1) if isinstance(ref, dict) else -1
            if 0 <= i < len(cinematic):
                p = (cinematic[i] or {}).get("asyncAnimSet")
                if p:
                    kind, names, _ = reader.animset(p)
                    body_kinds[kind] |= names
    # TPP doubles: NPC actors on a humanoid base rig named for V.
    doubles = []
    for actor in root.get("actors", []) or []:
        name = str(actor.get("actorName", ""))
        if re.search(r"(^|_)v(_|$)|^v\b|player|v_tpp", name.lower()):
            kinds = set()
            for ref in actor.get("bodyCinematicAnimSets", []) or []:
                i = ref.get("id", -1) if isinstance(ref, dict) else -1
                if 0 <= i < len(cinematic):
                    p = (cinematic[i] or {}).get("asyncAnimSet")
                    if p:
                        kinds.add(reader.animset(p)[0])
            if kinds & {"tpp_wa", "tpp_ma"}:
                doubles.append(name)
    # The animations played on the player, by tier.
    played: dict[str, int] = {}
    rids = 0
    for e in file.exports:
        if e.cls in ("scnPlaySkAnimEvent", "scnPlayRidAnimEvent"):
            perf = (e.props.get("performer") or {}).get("id")
            if perf not in performers:
                continue
            tier = tier_of(file, (e.props.get("playerData") or {}).get("tierData"))
            if e.cls == "scnPlayRidAnimEvent":
                rids += 1
                played[f"rid#{rids}"] = tier
                continue
            name = anim_name_of(file, e.props.get("animName"))
            if name:
                played[name] = max(played.get(name, 0), tier)
    rows = []
    for gender, (fpp, tpp) in GENDER.items():
        anims = {n: t for n, t in played.items() if not n.startswith("rid#")}
        tpp_names = body_kinds.get(tpp, set())
        fpp_names = body_kinds.get(fpp, set())
        in_tpp = [n for n in anims if n in tpp_names]
        only_fpp = [n for n in anims if n not in tpp_names]
        if not played:
            verdict = "none"
        elif not only_fpp and not rids:
            verdict = "tpp"
        elif in_tpp:
            verdict = "partial"
        else:
            verdict = "fpp-only"
        rows.append(
            {
                "kind": "scene",
                "path": path,
                "gender": gender,
                "verdict": verdict,
                "anims": len(anims),
                "rids": rids,
                "tiers": sorted(set(played.values())),
                "fpp_sets": bool(fpp_names),
                "tpp_sets": bool(tpp_names),
                "doubles": doubles,
                "case": case_of(path + " " + " ".join(anims)),
                "sample": sorted(only_fpp)[:3],
            }
        )
    # The workspots the scene puts the player in.
    instances = {
        (w.get("workspotInstanceId") or {}).get("id"): (w.get("dataId") or {}).get("id")
        for w in root.get("workspotInstances", []) or []
    }
    data = {}
    for h in root.get("workspots", []) or []:
        w = file.resolve(h)
        if isinstance(w, dict):
            data[(w.get("dataId") or {}).get("id")] = w
    seen = set()
    for e in file.exports:
        if e.cls != "questUseWorkspotNodeDefinition":
            continue
        params = file.resolve(e.props.get("paramsV1"))
        if not isinstance(params, dict) or not params.get("isPlayer"):
            continue
        inst = (params.get("workspotInstanceId") or {}).get("id")
        w = data.get(instances.get(inst))
        if not w:
            continue
        tier = 4 if (params.get("playerParams") or {}).get("tier") == "Tier4" else 3
        if w.get("__class__") == "scnWorkspotData_ExternalWorkspotResource":
            wpath = w.get("workspotResource") or ""
            row = workspots.get(rdar.fnv1a64(wpath)) if wpath else None
            label = wpath
        else:
            tree = file.resolve(w.get("workspotTree"))
            row = workspot_row(reader, tree, tree_anim_names(file)) if isinstance(tree, dict) else None
            label = path + "#embedded"
        if not row or (label, tier) in seen:
            continue
        seen.add((label, tier))
        for gender in GENDER:
            rows.append(
                {
                    "kind": "scene-workspot",
                    "path": label,
                    "scene": path,
                    "gender": gender,
                    "verdict": row[gender],
                    "tiers": [tier],
                    "rigs": row["rigs"],
                    "case": case_of(label),
                    "sample": row.get(gender + "_missing", [])[:3],
                }
            )
    return rows


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--host", default=rdar.HOST)
    parser.add_argument("--tsv", default=str(rdar.CACHE / "v-poses.tsv"))
    parser.add_argument("--json", default=str(rdar.CACHE / "v-poses.json"))
    parser.add_argument("--limit", type=int, default=0)
    args = parser.parse_args()
    depot = rdar.Depot(args.host)
    classes = json.loads((rdar.CACHE / "classes.json").read_text())
    names: dict[int, str] = {}
    paths_file = rdar.CACHE / "paths.txt"
    if paths_file.exists():
        for line in paths_file.read_text().splitlines():
            names[rdar.fnv1a64(line)] = line
    reader = Reader(depot, names)
    # Scenes first: their imports name most workspots.
    scenes = classes.get("scnSceneResource", [])
    if args.limit:
        scenes = scenes[: args.limit]
    parsed = {}
    for i, h in enumerate(scenes):
        file = reader.parse(h)
        if file:
            parsed[h] = file
        if i % 1000 == 0:
            print(f"poses: scenes {i}/{len(scenes)}", flush=True)
    workspots = {}
    spots = classes.get("workWorkspotResource", [])
    for i, h in enumerate(spots):
        file = reader.parse(h)
        tree = workspot_tree(file) if file else None
        if tree is not None:
            row = workspot_row(reader, tree, tree_anim_names(file))
            row["path"] = names.get(h, f"0x{h:016x}")
            workspots[h] = row
        if i % 1000 == 0:
            print(f"poses: workspots {i}/{len(spots)}", flush=True)
    rows = []
    for h, row in workspots.items():
        if row["wa"] == "not-v" and row["ma"] == "not-v":
            continue
        for gender in GENDER:
            rows.append(
                {
                    "kind": "workspot",
                    "path": row["path"],
                    "gender": gender,
                    "verdict": row[gender],
                    "rigs": row["rigs"],
                    "case": case_of(row["path"]),
                    "sample": row.get(gender + "_missing", [])[:3],
                }
            )
    for h, file in parsed.items():
        rows += scene_rows(reader, names.get(h, f"0x{h:016x}"), file, workspots)
    Path(args.json).write_text(json.dumps(rows, indent=0))
    with open(args.tsv, "w") as out:
        out.write("# kind\tgender\tverdict\tcase\ttiers\trigs\tpath\n")
        for r in rows:
            rigs = ",".join(f"{x:016x}" for x in r.get("rigs", []))
            tiers = ",".join(map(str, r.get("tiers", [])))
            out.write(f"{r['kind']}\t{r['gender']}\t{r['verdict']}\t{r['case']}\t{tiers}\t{rigs}\t{r['path']}\n")
    counts = collections.Counter((r["kind"], r["gender"], r["verdict"]) for r in rows)
    for k, v in sorted(counts.items()):
        print("\t".join(k), v)


if __name__ == "__main__":
    main()
