"""What a game patch changed for tandem: two games' files compared.

    tools/re/run tools/re/patch_diff.py OLD NEW            # each a folder like .cache/re
    tools/re/run tools/re/patch_diff.py .cache/re/v2.50 .cache/re
    tools/re/run tools/re/patch_diff.py OLD NEW --all      # every class and enum that changed

Each folder holds a game's `Cyberpunk2077.exe` and RED4ext's
`cyberpunk2077_addresses.json` for it, and may hold its `rtti.json`
(`tools/re/rtti_dump.py`; else `FOLDER-rtti.json` beside the folder, as
`.cache/re/v2.50-rtti.json`). Milestone 12 (update resistance): a patch
should cost a check, not a port. This says, in one report:

1. the two executables' file versions and build stamps;
2. every startup check of plugin/src/engine (`engine_check.py`) on each
   game: the ones that pass on OLD and fail on NEW, by feature, each with
   what to write instead where it can be found (a property's new offset,
   a class's new size, the same bytes a little further in the function, a
   digest's code moved by a few bytes);
3. the address library: hashes in each, kept, gone, new; tandem's own
   hashes gone from NEW;
4. RTTI: the classes and enums tandem names (plugin, core, scripts) whose
   size, properties or values changed, and the totals; with `--all`,
   every one. An enum whose values moved is data on the wire or in a save
   (2.51's `gamedataStatType`, `release.md`).

Exit 0 when NEW passes every check OLD passed and nothing tandem names
changed; 1 otherwise (the list is the port's work).
"""

import json
import re
import sys
from pathlib import Path

import engine_check as ec

ROOT = ec.ROOT
WINDOW = 0x400  # how far from a check's address its bytes are looked for


def version_of(exe: Path) -> str:
    import pefile

    pe = pefile.PE(str(exe), fast_load=True)
    pe.parse_data_directories(directories=[pefile.DIRECTORY_ENTRY["IMAGE_DIRECTORY_ENTRY_RESOURCE"]])
    for info in getattr(pe, "VS_FIXEDFILEINFO", []) or []:
        ms, ls = info.FileVersionMS, info.FileVersionLS
        return f"{ms >> 16}.{ms & 0xFFFF}.{ls >> 16}.{ls & 0xFFFF}"
    return "?"


def rtti_path(folder: Path) -> Path | None:
    for p in (folder / "rtti.json", folder.parent / f"{folder.name}-rtti.json"):
        if p.exists():
            return p
    return None


class Finder(ec.Run):
    """A check run that, where bytes differ, looks for them nearby."""

    def same(self, src, pos, what, at, expected, mask=()):
        before = len(self.failures)
        super().same(src, pos, what, at, expected, mask)
        if len(self.failures) > before and at is not None and self.game is not None:
            near = self.nearby(at, expected, mask)
            if near is not None:
                self.failures[-1] += f" [the same bytes at {near:+#x}]"

    def digest(self, src, pos, what, at, size, expected):
        before = len(self.failures)
        super().digest(src, pos, what, at, size, expected)
        if len(self.failures) > before and at and self.game is not None:
            for d in range(-0x80, 0x81):
                if d and self.game.digest(at + d, size) == expected:
                    self.failures[-1] += f" [the same code at {d:+#x}]"
                    break

    def nearby(self, at, expected, mask):
        data = self.game.read(at - WINDOW, 2 * WINDOW + len(expected))
        if not data:
            return None
        keep = [i for i in range(len(expected)) if i not in mask]
        best = None
        for o in range(len(data) - len(expected) + 1):
            if all(data[o + i] == expected[i] for i in keep):
                d = o - WINDOW
                if d and (best is None or abs(d) < abs(best)):
                    best = d
        return best


def features() -> dict[str, str]:
    """feature::kName -> "puppet movement"."""
    text = (ec.ENGINE / "access.hpp").read_text()
    return dict(re.findall(r'(k\w+) = "([^"]+)"', text))


def feature_at(where: str, names: dict[str, str]) -> str:
    """The feature a failure's file:line belongs to: the nearest `feature::k…`
    above it in its function, else in its file."""
    m = re.match(r"(.+?):(\d+)", where)
    if not m:
        return where.split(":")[0]
    path, line = ROOT / m.group(1), int(m.group(2))
    try:
        lines = path.read_text().splitlines()[:line]
    except OSError:
        return m.group(1)
    for text in reversed(lines):
        for k in re.findall(r"feature::(k\w+)", text):
            if k in names:
                return names[k]
    whole = re.findall(r"feature::(k\w+)", path.read_text())
    return names.get(whole[0], path.name) if whole else path.name


def run_on(folder: Path) -> tuple[ec.Run, "ec.Game"]:
    ec.CACHE = folder
    game = ec.Game(rtti_path(folder))
    run, _ = ec.check_all(game, run_class=Finder)
    return run, game


def strip_line(failure: str) -> str:
    """A failure without its source line or addresses: the same check on two games."""
    where, _, text = failure.partition(": ")
    text = re.sub(r"0x[0-9a-f]{6,}", "@", text.split(" [the same")[0])
    return where.split(":")[0] + ": " + re.sub(r"(differs at @ \+0x[0-9a-f]+): .*", r"\1", text)


def our_words() -> set[str]:
    """Every identifier in tandem's plugin, core and scripts: what RTTI names we use."""
    words: set[str] = set()
    for pattern in ("plugin/src/**/*.cpp", "plugin/src/**/*.hpp", "core/src/*.cpp",
                    "core/include/tandem/*.hpp", "scripts/tandem/**/*.reds"):
        for p in ROOT.glob(pattern):
            words |= set(re.findall(r"[A-Za-z_]\w{3,}", p.read_text(errors="replace")))
    return words


def rtti_diff(old: dict, new: dict, words: set[str], every: bool) -> tuple[list[str], int]:
    out, ours = [], 0
    oc, nc = old.get("classes", {}), new.get("classes", {})
    changed = gone = 0
    for name in sorted(oc):
        a, b = oc[name], nc.get(name)
        mine = name in words
        if b is None:
            gone += 1
            if mine or every:
                out.append(f"  class {name}: gone")
                ours += mine
            continue
        notes = []
        if a["size"] != b["size"]:
            notes.append(f"size {a['size']:#x} -> {b['size']:#x}")
        ap = {p["name"]: p for p in a["props"]}
        bp = {p["name"]: p for p in b["props"]}
        for p in ap:
            if p not in bp:
                notes.append(f"{p} gone")
            elif ap[p]["offset"] != bp[p]["offset"] or ap[p]["type"] != bp[p]["type"]:
                was, now = ap[p], bp[p]
                what = f"+{was['offset']:#x} -> +{now['offset']:#x}" if was["offset"] != now["offset"] else ""
                if was["type"] != now["type"]:
                    what += f" {was['type']} -> {now['type']}"
                notes.append(f"{p} {what.strip()}")
        added = [p for p in bp if p not in ap]
        if added:
            notes.append("new " + ", ".join(added[:6]) + (" …" if len(added) > 6 else ""))
        if notes:
            changed += 1
            if mine or every:
                out.append(f"  class {name}: " + "; ".join(notes))
                ours += mine
    oe, ne = old.get("enums", {}), new.get("enums", {})
    moved = 0
    for name in sorted(oe):
        a, b = oe[name], ne.get(name)
        mine = name in words
        if b is None:
            if mine or every:
                out.append(f"  enum {name}: gone")
                ours += mine
            continue
        shifted = [k for k in a if k in b and a[k] != b[k]]
        lost = [k for k in a if k not in b]
        added = [k for k in b if k not in a]
        if shifted or lost:
            moved += 1
        if (shifted or lost or added) and (mine or every):
            notes = []
            if shifted:
                notes.append(f"{len(shifted)} moved (" + ", ".join(
                    f"{k} {a[k]} -> {b[k]}" for k in shifted[:3]) + (" …" if len(shifted) > 3 else "") + ")")
            if lost:
                notes.append("gone " + ", ".join(lost[:4]))
            if added:
                notes.append("new " + ", ".join(f"{k} = {b[k]}" for k in added[:4]))
            out.append(f"  enum {name}: " + "; ".join(notes))
            ours += mine and bool(shifted or lost)
    out.append(f"  in all: {changed} classes changed, {gone} gone, "
               f"{len([n for n in nc if n not in oc])} new; {moved} enums with values moved or gone")
    return out, ours


def main() -> int:
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    every = "--all" in sys.argv
    if len(args) != 2:
        print(__doc__.strip().split("\n\n")[0])
        return 2
    old_dir, new_dir = (Path(a).absolute() for a in args)
    for d in (old_dir, new_dir):
        if not (d / "Cyberpunk2077.exe").exists() or not (d / "cyberpunk2077_addresses.json").exists():
            print(f"patch-diff: {d} needs Cyberpunk2077.exe and cyberpunk2077_addresses.json")
            return 2
    bad = 0
    print(f"old {version_of(old_dir / 'Cyberpunk2077.exe')} ({old_dir})")
    print(f"new {version_of(new_dir / 'Cyberpunk2077.exe')} ({new_dir})")

    old_run, old_game = run_on(old_dir)
    new_run, new_game = run_on(new_dir)
    names = features()
    passed_before = {strip_line(f) for f in old_run.failures}
    broke: dict[str, list[str]] = {}
    for f in new_run.failures:
        if strip_line(f) not in passed_before:
            broke.setdefault(feature_at(f, names), []).append(f)
    fixed = len(old_run.failures) - len({strip_line(f) for f in new_run.failures} & passed_before)
    c = new_run.count
    print(f"\nstartup checks: old fails {len(old_run.failures)}, new fails {len(new_run.failures)} "
          f"({c['code']} code, {c['layout']} layout passed on new); {sum(map(len, broke.values()))} "
          f"that old passed fail on new, in {len(broke)} feature(s); {fixed} that failed on old pass")
    for feature in sorted(broke):
        print(f"  {feature}:")
        for f in broke[feature]:
            print(f"    {f}")
    bad += bool(broke)

    oh, nh = old_game.hashes, new_game.hashes
    _, ours = ec.check_all(None)
    gone_ours = sorted(h for h in ours if h in oh and h not in nh)
    print(f"\naddress library: old {len(oh)}, new {len(nh)}; kept {len(oh.keys() & nh.keys())}, "
          f"gone {len(oh.keys() - nh.keys())}, new {len(nh.keys() - oh.keys())}; "
          f"tandem's {len(ours)}: {len(gone_ours)} gone from new"
          + (": " + ", ".join(map(str, gone_ours)) if gone_ours else ""))
    bad += bool(gone_ours)

    old_rtti, new_rtti = rtti_path(old_dir), rtti_path(new_dir)
    if old_rtti and new_rtti:
        lines, ours_changed = rtti_diff(json.loads(old_rtti.read_text()), json.loads(new_rtti.read_text()),
                                        our_words(), every)
        print(f"\nRTTI ({'every change' if every else 'what tandem names'}): {ours_changed} of tandem's changed")
        print("\n".join(lines))
        bad += bool(ours_changed)
    else:
        print(f"\nRTTI: not compared (no rtti.json for {'old' if not old_rtti else 'new'}: tools/re/rtti_dump.py)")
    print("\npatch-diff: " + ("nothing tandem uses changed" if not bad else
                              "the lists above are the port's work (engine-access.md, \"A new patch\")"))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
