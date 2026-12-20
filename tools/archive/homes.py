"""V's homes' interaction scenes: does any signal of a scene tell them from
every other scene of the game? (research docs/research/engine/apartments.md
§13.392; the `scene … home` lines of dist/exceptions.txt). Reads the scenes'
category, actors and the facts their conditions read from storyaudit.py's
cache (~/.cache/tandem/archive/storyaudit.pickle; storyaudit.py fills it).

    python3 -I tools/archive/homes.py      each signal: hits, homes found, extras, misses
"""

from __future__ import annotations

import pickle
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CACHE = Path.home() / ".cache" / "tandem" / "archive" / "storyaudit.pickle"


def homes() -> set[str]:
    out = set()
    for line in (ROOT / "dist" / "exceptions.txt").read_text(encoding="utf-8").splitlines():
        words = line.split("#", 1)[0].split()
        if len(words) == 3 and words[0] == "scene" and words[2] == "home":
            out.add(words[1].lower())
    return out


def main() -> int:
    if not CACHE.exists():
        print(f"homes: no {CACHE} (run tools/archive/storyaudit.py first)", file=sys.stderr)
        return 2
    scenes = pickle.loads(CACHE.read_bytes())["scenes"]
    listed = homes()

    def facts(v):
        return {a[1] for a in v["atoms"] if a[0] == "factr"}

    def mirror(v):
        return any(a.startswith("v_tpp_mirror") for a in v["actors"])

    signals = {
        "category minorQuests or voiceset": lambda v: v["category"] in ("minorQuests", "voiceset"),
        "V the only player actor, no NPC but Johnny's mirror": lambda v: v["players"] == 1
        and all(a.startswith("v_") or a == "johnny_mirror" for a in v["actors"]),
        "actor johnny_mirror": lambda v: "johnny_mirror" in v["actors"],
        "actor v_tpp_mirror_*": mirror,
        "actor johnny_mirror or v_tpp_mirror_*": lambda v: "johnny_mirror" in v["actors"] or mirror(v),
        "reads fact apartment_on": lambda v: "apartment_on" in facts(v),
        "reads fact censorship_nudity": lambda v: "censorship_nudity" in facts(v),
        "reads fact mirror_interactions_facials": lambda v: "mirror_interactions_facials" in facts(v),
    }
    print(f"homes: {len(scenes)} scenes, {len(listed)} homes' listed")
    for name, test in signals.items():
        hit = {k for k, v in scenes.items() if test(v)}
        print(f"{name}: {len(hit)} hit, {len(hit & listed)} of {len(listed)} homes, {len(hit - listed)} other(s), {len(listed - hit)} missed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
