#!/usr/bin/env python3
"""Alone, the game is the game's own: what our scripts and our plugin do to
the world while nobody plays with us (docs/architecture/script-bench.md,
"Alone").

Each place where the game runs a script of ours runs outside the game on the
plugin's own natives (bench/), with no session, some hundred times, the game's
functions answering made-up things. What it does then must be in
tools/scripts-solo.known, a line each with its reason:

  KIND<TAB>PLACE<TAB>WHAT<TAB>why
    game    a function of the game that does not only read
    field   a field of an object of the game's, written
    engine  an engine function the plugin asked for
    hands   a native of ours given an object of the game's, or its id, by a name
            that does not only ask: the plugin may act on its next frame
    unseen  the place never ran to its end: nothing of it is known
    wrap    a wrap that does not run the game's own once, with the arguments
            it was given, and hand its answer on
    session it begins a session
    PLACE   Class.Method, or a pattern (*)
A line of a place that is no more fails too; one not seen this time is said.
Beside the real places run those of tests/solo/Faults.reds, each a fault on
purpose: one the machine does not see fails the check.

Usage: tools/scripts-solo.py [--places] [--raw] [PLACE-PART]
  --places  the list given to the script machine
  --raw     all that was done, not only what is not known
Env: as tools/scripts-test.sh; TANDEM_SOLO_RUNS (200), VM_SEED (1).
"""

import collections
import fnmatch
import hashlib
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SCRIPTS = ROOT / "scripts/tandem"
KNOWN = ROOT / "tools/scripts-solo.known"
ANSWERS = ROOT / "tools/scripts-solo.answers"
FAULTS = ROOT / "tests/solo"
# What each planted fault must be seen as; the last does nothing.
PLANTED = {
    "OnOrder": ("game", "VehicleObject.ToggleHorn"),
    "OnPanel": ("game", "inkWidget.Reparent"),
    "OnDispose": ("hands", "TandemWheels.Dispose"),
    "OnField": ("field", "StimuliEvent.radius"),
    "OnNever": ("unseen", "it never ran to its end"),
    "OnDies": ("unseen", "it never ran to its end"),
    "OnQuiet": None,
}
# What the game calls of our own classes, beside `cb func`: the methods of its
# bases it knows by name, and a system's handler of a request (REQUEST).
CALLED = r"On(Attach|Detach|Restored|PlayerAttach|PlayerDetach|Apply|Load|Reload|Initialize|Uninitialize)|Call|IsSavingLocked"
REQUEST = r"\s*request\s*:\s*ref<\w+>\s*"


def code(text):
    """The text without comments and strings, as long as before."""
    blank = lambda m: re.sub(r"[^\n]", " ", m.group(0))
    return re.sub(r'//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\\n])*"', blank, text, flags=re.S)


LASTS = ("ScriptableSystem", "ScriptableService", "ScriptableTweak")


class Places:
    """Where the game runs a script of ours."""

    def __init__(self):
        self.wraps, self.added = [], []
        # A class of ours: the methods the game calls, each with the classes of
        # its parameters (a request: handled only once somebody sent one).
        self.own = collections.defaultdict(list)
        self.base = {}
        for path in sorted(SCRIPTS.glob("*.reds")):
            self.read(path.name, code(path.read_text(encoding="utf-8")))
        self.answers = [x for x in ANSWERS.read_text().splitlines() if x and not x.startswith("#")] if ANSWERS.exists() else []

    def read(self, file, text):
        for m in re.finditer(r"@(wrapMethod|replaceMethod|addMethod|addField)\((\w+)\)(.*?)[({;]", text, re.S):
            name = re.search(r"\b(?:func|let)\s+(\w+)", m[3])
            if not name:
                sys.exit(f"{file}: what does {m[0][:60]!r} name?")
            (self.added if m[1].startswith("add") else self.wraps).append(f"{m[2]}.{name[1]}")
        for m in re.finditer(r"\bclass\s+(\w+)(?:\s+extends\s+(\w+))?\s*\{", text):
            self.base[m[1]] = m[2] or ""
            depth, at = 1, m.end()
            while depth and at < len(text):
                depth += {"{": 1, "}": -1}.get(text[at], 0)
                at += 1
            for f in re.finditer(r"([^;{}]*)\bfunc\s+(\w+)\s*\(([^)]*)\)", text[m.end() : at]):
                if re.search(r"\bnative\b|\bstatic\b", f[1]):
                    continue
                if re.search(r"\bcb\b", f[1]) or (m[2] and (re.fullmatch(CALLED, f[2]) or re.fullmatch(REQUEST, f[3]))):
                    self.own[m[1]].append((f[2], re.findall(r"\bref<(\w+)>", f[3])))

    def lasts(self, name):
        while name in self.base:
            name = self.base[name]
        return name in LASTS

    def of(self, classes, given=()):
        """The places of these classes of ours, their bases' of ours too:
        what takes an object of ours only once the game was given one."""
        out = []
        for name in classes:
            base = name
            while base in self.base:
                out += [f"own {base}.{m}" for m, takes in self.own[base] if all(t in given for t in takes if t in self.base)]
                base = self.base[base]
        return list(dict.fromkeys(out))

    def lines(self, own, wraps):
        unique = lambda items: list(dict.fromkeys(items))
        return [f"added {a}" for a in unique(self.added)] + [f"known {x}" for x in self.answers] + own + [f"{'wrap' if wraps else 'mix wrap'} {w}" for w in unique(self.wraps)]


def ask(*command, **env):
    done = subprocess.run(command, cwd=ROOT, env={**os.environ, **env}, capture_output=True, text=True)
    if done.returncode:
        sys.exit(f"scripts:solo: {Path(command[0]).name}: {(done.stderr or done.stdout).strip()[-800:]}")
    return done.stdout.strip()


def machine():
    """The script machine, the plugin's Linux build, and our scripts over the
    game's, without the other mods: what they wrap is not ours to answer for."""
    cache = Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache")) / "tandem"
    env = dict(os.environ)
    if "TANDEM_BENCH_LIB" not in env:
        env["TANDEM_BENCH_LIB"] = ask("tools/bench-lib.sh", "fetch").splitlines()[-1]
    if "TANDEM_SOLO_VM" not in env:
        ask("tools/scripts-test.sh", "--vm")
        text = b"".join((ROOT / "nix" / f"redscript-vm.{e}").read_bytes() for e in ("nix", "patch"))
        env["TANDEM_SOLO_VM"] = str(cache / f"redscript/vm-{hashlib.sha256(text).hexdigest()[:12]}/bin/redscript-sh")
    if "TANDEM_SOLO_BUNDLE" not in env:
        base = Path(os.environ.get("TANDEM_REDSCRIPT_BASE", cache / "redscript-base"))
        with tempfile.TemporaryDirectory(dir=cache) as tmp:
            alone = Path(tmp) / "base"
            shutil.copytree(base / "r6/cache", alone / "r6/cache")
            (alone / "r6/scripts").mkdir(parents=True)
            for mod in ("ArchiveXL", "Codeware", "TweakXL"):
                if (base / "red4ext/plugins" / mod).exists():
                    shutil.copytree(base / "red4ext/plugins" / mod, alone / "red4ext/plugins" / mod)
            bundle = cache / "redscript-test" / f"solo-{hashlib.sha256(str(ROOT).encode()).hexdigest()[:12]}.redscripts"
            bundle.parent.mkdir(exist_ok=True)
            # (No game machine: the copy is made here, from the cached one.)
            ask("tools/scripts-check.sh", GAME_HOST="offline.invalid", TANDEM_REDSCRIPT_BASE=str(alone), TANDEM_REDSCRIPT_VERSIONS="0.5.32", TANDEM_BUNDLE_OUT=str(bundle))
        env["TANDEM_SOLO_BUNDLE"] = str(bundle)
    return env


def run(env, lines, only):
    """What the script machine saw, by lines: (kind, place, what, times, within)."""
    with tempfile.TemporaryDirectory() as tmp:
        (Path(tmp) / "places").write_text("\n".join(lines) + "\n")
        env = {**env, "VM_SOLO_RUNS": os.environ.get("TANDEM_SOLO_RUNS", "200"), "VM_SOLO_ONLY": only}
        done = subprocess.run([env["TANDEM_SOLO_VM"], env["TANDEM_SOLO_BUNDLE"], str(FAULTS), "--solo", f"{tmp}/places"], env=env, capture_output=True, text=True)
    if done.returncode:
        sys.exit(f"the script machine ended {done.returncode}: {done.stderr.strip()[-600:]}")
    rows = [line.split("\t") for line in done.stdout.splitlines() if line.count("\t") == 4]
    # A place whose process crashed or ran out of time has no row at all: it
    # never ran to its end.
    answered = {place for kind, place, _, _, _ in rows if kind in ("ran", "missing")}
    asked = dict.fromkeys(line.split()[1] for line in lines if line.startswith(("own ", "wrap ")) and only in line.split()[1])
    rows += [["ran", place, "", "0", ""] for place in asked if place not in answered]
    return rows, [line for line in done.stdout.splitlines() if line.count("\t") != 4]


def main(argv):
    flags = [a for a in argv if a.startswith("--")]
    only = next((a for a in argv if not a.startswith("--")), "")
    places = Places()
    first = [name for name in places.own if places.lasts(name)]
    if "--places" in flags:
        print("\n".join(places.lines(places.of(first), True)))
        return 0
    env = machine()
    seen, givers, asked = [], collections.defaultdict(list), places.of(first)
    asked += [f"own TandemSoloFaults.{name}" for name in PLANTED if not only]
    wraps = True
    while asked or wraps:
        some, odd = run(env, places.lines(asked, wraps), only)
        for line in odd:
            print(line, file=sys.stderr)
        seen += some
        wraps = False
        # What our code gave the game while alone, the game may call.
        new = []
        for kind, place, what, _, _ in some:
            if kind == "gives" and not places.lasts(what):
                if what not in givers:
                    new.append(what)
                givers[what].append(place)
        new = list(dict.fromkeys(new))
        asked = [f"{line} {','.join(givers[name][:3])}" for name in new for line in places.of([name], givers)]
        # (A system's request handler, now that one was sent.)
        asked += [line for line in places.of(first, givers) if new and line.split()[1] not in {p for _, p, _, _, _ in seen}]
    if "--raw" in flags:
        for row in seen:
            print("\t".join(row))
        return 0
    return judge(seen, only)


def known():
    rules = []
    for number, line in enumerate(KNOWN.read_text().splitlines() if KNOWN.exists() else [], 1):
        if not line or line.startswith("#"):
            continue
        parts = line.split("\t")
        if len(parts) != 4 or not parts[3].strip():
            sys.exit(f"{KNOWN.name}:{number}: KIND, PLACE, WHAT and why, by tabs")
        rules.append(parts)
    return rules


def missed(seen):
    """The planted faults the machine did not see, or the quiet one it did."""
    out = []
    for name, fault in PLANTED.items():
        rows = {(kind, what) for kind, place, what, _, _ in seen if place == f"TandemSoloFaults.{name}"}
        if any(kind == "ran" and place == f"TandemSoloFaults.{name}" and times == "0" for kind, place, _, times, _ in seen):
            rows.add(("unseen", "it never ran to its end"))
        done = {r for r in rows if r[0] in ("game", "field", "engine", "hands", "wrap", "session", "unseen")}
        if done != ({fault} if fault else set()):
            out.append(name)
    return out


def judge(seen, only):
    blind = missed(seen) if not only else []
    seen = [row for row in seen if not row[1].startswith("TandemSoloFaults.")]
    rules, used = known(), set()
    bad = collections.defaultdict(list)
    ran, dead = 0, []
    for kind, place, what, times, within in seen:
        if kind == "ran":
            ran += times != "0"
            if times == "0":
                dead.append(place)
                rule = next((i for i, r in enumerate(rules) if r[0] == "unseen" and fnmatch.fnmatchcase(place, r[1])), None)
                if rule is None:
                    bad[("unseen", "it never ran to its end")].append((place, ""))
                else:
                    used.add(rule)
        elif kind == "missing":
            bad[(kind, "no such method: renamed?")].append((place, ""))
        elif kind in ("game", "field", "engine", "hands", "wrap", "session"):
            rule = next((i for i, r in enumerate(rules) if r[0] == kind and fnmatch.fnmatchcase(place, r[1]) and fnmatch.fnmatchcase(what, r[2])), None)
            if rule is None:
                bad[(kind, what)].append((place, within))
            else:
                used.add(rule)
    for (kind, what), where in sorted(bad.items()):
        shown = ", ".join(f"{p}" + (f" (in {w})" if w and w != p else "") for p, w in where[:4])
        print(f"scripts:solo: {kind}: {what}: {shown}" + (f" and {len(where) - 4} more" if len(where) > 4 else ""))
    # (A part of the places alone cannot say what is no longer needed.)
    idle = [] if only else [r for i, r in enumerate(rules) if i not in used]
    # Not seen in these runs: said, since a rare one may just not have come up.
    # Of a place that is no more: wrong.
    everywhere = {place for _, place, _, _, _ in seen}
    gone = [r for r in idle if not any(fnmatch.fnmatchcase(p, r[1]) for p in everywhere)]
    for r in idle:
        print(f"scripts:solo: {KNOWN.name}: {'no such place any more' if r in gone else 'not seen this time, still needed?'}: {r[0]} {r[1]} {r[2]}")
    # The holes: what no run, or not every run, went through.
    if dead:
        print(f"scripts:solo: {len(dead)} place(s) never ran to the end, so not seen: {', '.join(dead)}")
    halves = {p: f"{p} ({n}: {why[:60]})" for kind, p, why, n, _ in seen if kind == "left" and p not in dead}
    if halves:
        print(f"scripts:solo: {len(halves)} place(s) with runs left halfway: {', '.join(halves.values())}")
    for name in blind:
        print(f"scripts:solo: BLIND: the fault planted in TandemSoloFaults.{name} was not seen as {PLANTED[name]}")
    if bad or gone or blind:
        print(f"scripts:solo: {len(bad)} thing(s) done to the world with nobody to play with, {ran} places run", file=sys.stderr)
        return 1
    print(f"scripts:solo: alone, {ran} places of ours leave the game to itself but for {len(rules)} known lines")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
