#!/usr/bin/env python3
"""The files each in-game scenario proves something about, and their
fingerprint: tools/sweep.sh's regression run skips a scenario that passed
on the same fingerprint (docs/architecture/coverage.md, "The regression
set").

A scenario re-runs in game only when something it proves in game could
have changed: the game's code it runs and the checks it makes. Its inputs:

- its own files (tools/scenarios/NAME.*) and the harness's checks: the
  parts of tools/scenario.sh it runs (its top level, `run` and what that
  calls, the helpers the scenario calls and theirs: each function a
  pseudo-file `tools/scenario.sh#NAME`), game.sh, instance.sh, the
  fixtures and placed devices; the pilot (tools/pilot) when it pilots;
- the build's shared game-facing code (BASE below): the plugin's frame, net
  thread, most called natives and engine access, and the engine files those
  include; System.reds, the test reset and queries; tweaks, the SDK
  (vendor), the build files;
- what it checks: every file that writes a line its checks read (expect,
  reject, at_most, since | grep, query, the partner's, in the helpers it
  calls too), found as tools/scenarios-patterns.py finds the formats;
- what it asks: the script files that take its commands (`cmd`, `pcmd`,
  `moved`: Inputs.takes, the command or a start of it tested, or a string
  literal starting with its first two words);
- for each of those script files, the plugin natives it calls (the classes
  each *_natives.cpp registers); for each plugin file, the engine files it
  includes (plugin/src/engine/X.hpp, X.cpp);
- what it declares: `# touches: PATH|GLOB...` lines (repo-relative), for
  what its checks do not name; `# touches: all` for every game-facing file
  (the canaries: smoke, solo, front).

Not inputs: core/ (its logic is proven by its doctests, the referee and the
simulated games in CI, the scripts' glue by the VM tests; tools/sweep.sh
re-runs a scenario after a core change unless CI passed on the commit: the
--core fingerprint) and the mock player (peer/: the instrument, not the
game; a change to it shows at a scenario's next run, the weekly full run at
the latest).

Usage:
  tools/scenario-inputs.py [NAME...]        NAME<TAB>FINGERPRINT lines
  tools/scenario-inputs.py --core           core's fingerprint
  tools/scenario-inputs.py --why NAME...    their inputs, each with why
  tools/scenario-inputs.py --list [NAME...] NAME<TAB>its inputs
  tools/scenario-inputs.py --since REV [NAME...]
                                            those whose inputs changed
                                            since REV (the work tree)
  tools/scenario-inputs.py --replay DATE[..REV] [NAME...]
                                            each commit since DATE, the
                                            scenarios it re-runs on this
                                            tree's inputs, and the share
                                            that re-run them all
"""

import fnmatch
import hashlib
import importlib.util
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SCENARIOS = ROOT / "tools/scenarios"
SCENARIO_SH = "tools/scenario.sh"

HARNESS = ["tools/game.sh", "tools/instance.sh", "tools/scenarios/fixtures.txt", "tools/scenarios/placed.txt"]
# What every scenario runs through: the plugin's own frame, its net thread
# and its most called natives; the script system that ticks, dispatches the
# commands and owns the session; the test state; the build.
BASE = [
    "plugin/CMakeLists.txt", "cmake/*", "vendor/*", "tweaks/*", "nix/redscript.nix",
    "plugin/src/main.cpp", "plugin/src/runtime.*", "plugin/src/net_thread.*", "plugin/src/threads.*",
    "plugin/src/stall.*", "plugin/src/log.*", "plugin/src/config.*", "plugin/src/natives.cpp",
    "plugin/src/degradations.*", "plugin/src/degraded_natives.cpp", "plugin/src/installed.*",
    "plugin/src/addresses.*", "plugin/src/perf.*", "plugin/src/observer.*", "plugin/src/observing.hpp",
    "plugin/src/recording.*", "plugin/src/sync_natives.cpp", "plugin/src/streaming_natives.cpp",
    "plugin/src/engine/access.*", "plugin/src/engine/hooks.*", "plugin/src/engine/guards.*",
    "plugin/src/engine/casts.*", "plugin/src/engine/controller.*",
    "scripts/tandem/System.reds", "scripts/tandem/Natives.reds", "scripts/tandem/SyncNatives.reds",
    "scripts/tandem/StreamingNatives.reds", "scripts/tandem/Degraded.reds",
    "scripts/tandem/DegradedNatives.reds", "scripts/tandem/TestReset.reds", "scripts/tandem/TestQuery.reds",
    "scripts/tandem/Entities.reds",
]
# Every game-facing file (a canary's inputs).
ALL = ["plugin/*", "scripts/tandem/*", "tweaks/*", "vendor/*"]


def load_patterns():
    spec = importlib.util.spec_from_file_location("scenarios_patterns", ROOT / "tools/scenarios-patterns.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def git(*args):
    return subprocess.run(["git", *args], cwd=ROOT, check=True, capture_output=True, text=True).stdout


def blob(data):
    return hashlib.sha1(b"blob %d\0" % len(data) + data).hexdigest()


def split_shell(text):
    """({name: body} of a shell file's top-level functions, the rest)."""
    found, top, name, body = {}, [], None, []
    for line in text.splitlines():
        m = re.match(r"^([a-z_][a-z0-9_]*)\(\) \{(.*)$", line)
        if m and name is None:
            name, body = m.group(1), [m.group(2)]
            if m.group(2).rstrip().endswith("}"):
                found[name], name = "\n".join(body), None
            continue
        if name is not None:
            if line == "}":
                found[name], name = "\n".join(body), None
            else:
                body.append(line)
        else:
            top.append(line)
    return found, "\n".join(top)


def shell_ids(text):
    """tools/scenario.sh by function, {pseudo-path: id}: a change to one
    helper re-runs the scenarios that call it."""
    functions, top = split_shell(text)
    ids = {SCENARIO_SH + "#" + n: hashlib.sha1(b.encode()).hexdigest() for n, b in functions.items()}
    ids[SCENARIO_SH + "#"] = hashlib.sha1(top.encode()).hexdigest()
    return ids


def tree_files():
    """{path: content id} of the tracked files and the untracked ones not
    ignored, as the work tree holds them (committed or not): the index's
    blob id where the file is unchanged, else its content's."""
    ids = {}
    for line in git("ls-files", "-s").splitlines():
        meta, path = line.split("\t", 1)
        ids[path] = meta.split()[1]
    changed = set(git("diff", "--name-only").splitlines()) | set(git("ls-files", "-o", "--exclude-standard").splitlines())
    for path in changed:
        p = ROOT / path
        if p.is_file():
            ids[path] = blob(p.read_bytes())
        elif not p.exists():
            ids.pop(path, None)
    ids.update(shell_ids((ROOT / SCENARIO_SH).read_text()))
    return ids


def matches(globs, files):
    out = set()
    for g in globs:
        if g.endswith("/*"):
            prefix = g[:-1]
            out |= {f for f in files if f.startswith(prefix)}
        else:
            out |= {f for f in files if fnmatch.fnmatchcase(f, g)}
    return out


def calls(text, names):
    """The names called in a shell text (its comments left out)."""
    text = re.sub(r"^\s*#.*$", "", text, flags=re.M)
    return {n for n in names if re.search(r"(^|[\s;&|(`$])" + re.escape(n) + r"($|[\s;&|)`])", text, re.M)}


def commands(text):
    """The first two words of each command a scenario sends a game (`cmd`,
    `pcmd`, `moved`), as far as they are literal words."""
    out = set()
    for m in re.finditer(r"^\s*(?:cmd|pcmd|moved)\s+(.*)$", text, re.M):
        words = []
        for w in m.group(1).split():
            w = w.strip("'\"")
            if not re.fullmatch(r"[a-z][a-z-]*", w):
                break
            words.append(w)
            if len(words) == 2:
                break
        if words:
            out.add(" ".join(words))
    return out


class Inputs:
    def __init__(self):
        self.files = tree_files()
        self.sp = load_patterns()
        game, peer = self.sp.collect()
        self.game = game
        self.helpers, top = split_shell((ROOT / SCENARIO_SH).read_text())
        # A script class -> the native files that register it.
        self.registers = {}
        for cpp in sorted(ROOT.glob("plugin/src/*natives.cpp")):
            for cls in set(re.findall(r'"(Tandem[A-Za-z0-9_]*)"', cpp.read_text(errors="replace"))):
                self.registers.setdefault(cls, set()).add(str(cpp.relative_to(ROOT)))
        self.reds = {str(p.relative_to(ROOT)): p.read_text(errors="replace")
                     for p in sorted((ROOT / "scripts/tandem").glob("*.reds"))}
        # The commands a script dispatches by their start (`StrBeginsWith(
        # command, "revive")` takes "revive fresh").
        self.prefixes = {path: set(re.findall(r'StrBeginsWith\(command, "([a-z][^"]*)"\)', body))
                         for path, body in self.reds.items()}
        # The shared files, with the natives the shared scripts call and the
        # engine files the shared plugin files include.
        base = matches(HARNESS + BASE, self.files)
        for s in sorted(p for p in base if p.endswith(".reds")):
            base |= set(self.natives_of(s))
        for cpp in sorted(p for p in base if p.startswith("plugin/src/") and p.endswith(".cpp")):
            base |= set(self.engine_of(cpp))
        # The harness's own run: its top level, `run` and what they call.
        self.run_helpers = self.closure(calls(top, self.helpers) | {"run"})
        base |= {SCENARIO_SH + "#"} | {SCENARIO_SH + "#" + h for h in self.run_helpers}
        self.base = base
        self.cache = {}
        # Every scenario's and helper's patterns, once: one alphabet for all.
        self.tmp = tempfile.TemporaryDirectory()
        self.helper_paths = {}
        for h, body in self.helpers.items():
            path = Path(self.tmp.name) / (h + ".sh")
            path.write_text(body + "\n")
            self.helper_paths[h] = path
        chars = set()
        for f in game:
            chars.update(f.text)
        self.patterns = {}
        for path in list(SCENARIOS.glob("*.sh")) + list(self.helper_paths.values()):
            self.patterns[path] = [p for p in self.sp.patterns(path) if p[1] == "game"]
            for _, _, pattern in self.patterns[path]:
                chars.update(pattern)
        self.alphabet = self.sp.Alphabet(chars)
        self.index, self.own = {}, {}
        for n, f in enumerate(game):
            for g in f.grams:
                self.index.setdefault(g, []).append(n)

    def closure(self, names):
        used, todo = set(), set(names)
        while todo:
            h = todo.pop()
            if h in used or h not in self.helpers:
                continue
            used.add(h)
            todo |= calls(self.helpers[h], self.helpers) - used
        return used

    def takes(self, command, path, body):
        """Whether a script takes a command (its first two words): it tests
        it whole (`Equals(command, "teleport")`) or by a start
        (`StrBeginsWith(command, "revive")` takes "revive fresh"), or, two
        words, has a literal starting with them (a word alone in a literal is
        too common: "teleport" is a vehicle path too)."""
        if any(command.startswith(p) for p in self.prefixes[path]):
            return True
        if 'Equals(command, "%s")' % command in body:
            return True
        return " " in command and re.search('"' + re.escape(command) + '[" ]', body) is not None

    def natives_of(self, script):
        """The plugin files registering the native classes a script calls."""
        for cls in sorted(set(re.findall(r"\b(Tandem[A-Za-z0-9_]*)\.", self.reds.get(script, "")))):
            yield from sorted(self.registers.get(cls, ()))

    def engine_of(self, cpp):
        body = (ROOT / cpp).read_text(errors="replace") if (ROOT / cpp).exists() else ""
        for inc in re.findall(r'#include "(engine/[a-z_]+)\.hpp"', body):
            for p in (f"plugin/src/{inc}.hpp", f"plugin/src/{inc}.cpp"):
                if p in self.files:
                    yield p

    def writers(self, pats):
        """The files whose formats a scenario's game-log patterns match."""
        out = {}
        for _, _, pattern in pats:
            regex, why = self.sp.ere_to_python(pattern)
            if why:
                continue
            if regex not in self.cache:
                self.cache[regex] = self.search(regex)
            for where in self.cache[regex]:
                out.setdefault(where, pattern)
        return out

    def search(self, regex):
        sp, alphabet, formats = self.sp, self.alphabet, self.game
        runs = [r for r in sp.required_runs(regex) if len(r) >= 3 and sp.VAR not in r]
        if not runs:
            return set()
        trigrams = set().union(*(sp.grams(run) for run in runs))
        score = {}
        for g in trigrams:
            for n in self.index.get(g, ()):
                score[n] = score.get(n, 0) + 1
        pat = sp.compile_regex(regex, alphabet, True)
        first_word = 0 if any(": " in run for run in runs) else alphabet.all & ~alphabet.bit(" ")
        wanted = len(trigrams) / 4

        def answers(f):
            if f.nfa is None:
                f.nfa = sp.compile_regex(f.regex, alphabet, False)
            return sp.intersect(f.nfa, pat, first_word)

        def place(f):
            return re.split(r"[: ]", f.where, maxsplit=1)[0]

        # Every format that writes the pattern's words itself (each of its
        # literal runs in the format's own text, not made of its values).
        hits = set()
        for n, k in score.items():
            f = formats[n]
            if k < wanted or not all(run in f.text for run in runs):
                continue
            if place(f) not in hits and answers(f):
                hits.add(place(f))
        if hits:
            return hits
        # Else the one tools/scenarios-patterns.py takes (a value in the
        # pattern: a record's name, a number).
        candidates = []
        for n, k in score.items():
            if k < wanted and k >= 5 and n not in self.own:
                self.own[n] = sp.own_grams(formats[n])
            if k >= wanted or k >= 5 and self.own[n] <= trigrams:
                candidates.append(n)
        visible = {n: len(trigrams & formats[n].shown) for n in candidates}
        for n in sorted(candidates, key=lambda n: (-visible[n], -score[n], len(formats[n].regex))):
            if answers(formats[n]):
                return {place(formats[n])}
        return set()

    def of(self, name):
        """{path: why} of one scenario's inputs."""
        text = (SCENARIOS / (name + ".sh")).read_text()
        why = {p: "shared" for p in self.base}
        for p in SCENARIOS.glob(name + ".*"):
            why[str(p.relative_to(ROOT))] = "its own"
        used = self.closure(calls(text, self.helpers)) - self.run_helpers
        for h in sorted(used):
            why[SCENARIO_SH + "#" + h] = "the helper %s" % h
        if "pilot" in used:
            for p in matches(["tools/pilot/*"], self.files):
                why.setdefault(p, "the pilot")
        declared = []
        for line in text.splitlines():
            m = re.match(r"^# touches: (.*)$", line)
            if m:  # (words up to a parenthesis: a note)
                declared += m.group(1).split("(", 1)[0].split()
        for g in declared:
            for p in matches(ALL if g == "all" else [g], self.files):
                why.setdefault(p, "declared (# touches: %s)" % g)
        # The files that write the lines its checks read.
        paths = [SCENARIOS / (name + ".sh")] + [self.helper_paths[h] for h in sorted(used)]
        scripts = set()
        for where, pattern in self.writers(x for p in paths for x in self.patterns[p]).items():
            if where.startswith("core/") or where not in self.files:
                continue  # core's logic: proven offline
            why.setdefault(where, "writes '%s'" % pattern[:60])
            if where.endswith(".reds"):
                scripts.add(where)
        # The script files that take its commands.
        for command in sorted(commands("\n".join([text] + [self.helpers[h] for h in sorted(used)]))):
            for path, body in self.reds.items():
                if self.takes(command, path, body):
                    why.setdefault(path, "takes '%s'" % command)
                    scripts.add(path)
        # A script's natives; a plugin file's engine files.
        for s in sorted(scripts):
            for cls in sorted(set(re.findall(r"\b(Tandem[A-Za-z0-9_]*)\.", self.reds.get(s, "")))):
                for cpp in sorted(self.registers.get(cls, ())):
                    why.setdefault(cpp, "native %s, called by %s" % (cls, s))
        for cpp in sorted(p for p in why if p.startswith("plugin/src/") and p.endswith(".cpp")):
            for p in self.engine_of(cpp):
                why.setdefault(p, "engine, included by %s" % cpp)
        return why

    def fingerprint(self, name, files=None):
        files = self.files if files is None else files
        h = hashlib.sha256()
        for path in sorted(self.of(name)):
            h.update(("%s %s\n" % (path, files.get(path, "-"))).encode())
        return h.hexdigest()[:16]


def core_print():
    h = hashlib.sha256()
    files = tree_files()
    for path in sorted(p for p in files if p.startswith("core/")):
        h.update(("%s %s\n" % (path, files[path])).encode())
    return h.hexdigest()[:16]


def files_at(rev):
    """{path: id} as REV holds them."""
    ids = {}
    for line in git("ls-tree", "-r", rev).splitlines():
        meta, path = line.split("\t", 1)
        ids[path] = meta.split()[2]
    ids.update(shell_ids(git("show", "%s:%s" % (rev, SCENARIO_SH))))
    return ids


def normal(line):
    """A script line as compared across layouts: `this` and `system` (a
    method moved out of its class takes it as `system`) alike, spaces
    folded."""
    return re.sub(r"\s+", " ", re.sub(r"\b(this|system)\b", "@", line.strip()))


def line_index(reds):
    """{line: the one script that holds it} of the lines long enough to tell
    apart and found in one file only."""
    seen = {}
    for path, body in reds.items():
        for line in body.split("\n"):
            n = normal(line)
            if len(n) >= 16:
                seen.setdefault(n, set()).add(path)
    return {n: next(iter(paths)) for n, paths in seen.items() if len(paths) == 1}


def places(rev, path, index):
    """The scripts that hold now the code REV's change to PATH touched: for
    each hunk, the files of its changed lines (as INDEX finds them), else of
    its context lines, else PATH itself."""
    diff = git("diff", "--no-ext-diff", "--no-color", "-U3", rev + "^", rev, "--", path)
    out = set()
    for hunk in re.split(r"^@@[^\n]*\n", diff, flags=re.M)[1:]:
        changed, context = set(), set()
        for line in hunk.split("\n"):
            if line[:1] in ("+", "-"):
                changed.add(index.get(normal(line[1:])))
            elif line[:1] == " " and normal(line[1:]) in index:
                context.add(index[normal(line[1:])])
        out |= (changed - {None}) or context or {path}
    return out


_names = {}


def files_at_names(rev):
    if rev not in _names:
        _names[rev] = set(git("ls-tree", "-r", "--name-only", rev).splitlines())
    return _names[rev]


def replay(since, names):
    """Each commit since SINCE on HEAD (SINCE..REV: on REV) replayed on this tree's inputs: how
    many scenarios its change re-runs, and how many commits re-run them all.
    A change to a script counts for the files that hold its code now
    (places), so the commits before a file was split are measured on the
    split."""
    inputs = Inputs()
    of = {name: set(inputs.of(name)) for name in names}
    index = line_index(inputs.reds)
    since, _, upto = since.partition("..")
    commits = git("log", "--no-merges", "--first-parent", "--format=%H %s", "--since=" + since, upto or "HEAD").splitlines()
    every = 0
    for line in commits:
        rev, subject = line.split(" ", 1)
        touched = set()
        for path in git("diff", "--no-ext-diff", "--name-only", rev + "^", rev).splitlines():
            if path == SCENARIO_SH:
                old = shell_ids(git("show", "%s^:%s" % (rev, path))) if path in files_at_names(rev + "^") else {}
                new = shell_ids(git("show", "%s:%s" % (rev, path))) if path in files_at_names(rev) else {}
                touched |= {k for k in set(old) | set(new) if old.get(k) != new.get(k)}
            elif path.startswith("scripts/tandem/") and path.endswith(".reds"):
                touched |= places(rev, path, index)
            else:
                touched.add(path)
        rerun = [n for n in names if of[n] & touched]
        every += len(rerun) == len(names)
        print("%s\t%d\t%s" % (rev[:8], len(rerun), subject[:70]))
    print("replay: %d commits since %s, %d re-run all %d scenarios (%.0f%%)"
          % (len(commits), since, every, len(names), 100.0 * every / max(1, len(commits))))


def names_of(args):
    if args:
        for name in args:
            if not (SCENARIOS / (name + ".sh")).exists():
                sys.exit("scenario-inputs: no scenario %s" % name)
        return args
    return sorted(p.stem for p in SCENARIOS.glob("*.sh"))


def main(argv):
    if argv[:1] == ["--core"]:
        print(core_print())
        return 0
    if argv[:1] == ["--why"]:
        inputs = Inputs()
        for name in names_of(argv[1:]):
            why = inputs.of(name)
            shared = sum(1 for w in why.values() if w == "shared")
            print("%s: %d inputs (%d shared)" % (name, len(why), shared))
            for path, reason in sorted(why.items()):
                if reason != "shared":
                    print("  %-48s %s" % (path, reason))
        return 0
    if argv[:1] == ["--list"]:
        inputs = Inputs()
        for name in names_of(argv[1:]):
            print("%s\t%s" % (name, " ".join(sorted(inputs.of(name)))))
        return 0
    if argv[:1] == ["--replay"]:
        replay(argv[1], names_of(argv[2:]))
        return 0
    if argv[:1] == ["--since"]:
        inputs, old = Inputs(), files_at(argv[1])
        for name in names_of(argv[2:]):
            changed = sorted(p for p in inputs.of(name) if inputs.files.get(p) != old.get(p))
            if changed:
                print("%s\t%s" % (name, " ".join(changed)))
        return 0
    inputs = Inputs()
    for name in names_of(argv):
        print("%s\t%s" % (name, inputs.fingerprint(name)))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
