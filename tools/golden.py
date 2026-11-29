#!/usr/bin/env python3
"""Golden traces of in-game scenario passes (docs/architecture/recordings.md,
"Golden traces"; docs/architecture/testing.md, "Replay-proven").

A pass run with TANDEM_GOLDEN=1 (tools/scenario.sh) leaves its traces: each
mock player's endpoint (peer-N.ttrace), the game's (game-*.ttrace) and what
the engine answered our scripts (game-*.tbound, when the plugin writes them).
They are kept, one pass a scenario, in ~/.cache/tandem/golden/NAME/
(TANDEM_GOLDEN_DIR) with pass.txt: the commit, whether the tree had changes,
the scenario's fingerprint (tools/scenario-inputs.py) and core's.

A scenario is replay-proven on this tree when its last golden pass stands for
what changed since:
- its fingerprint is the pass's (only core changed, or nothing): its wire
  traces replay clean through this build's core (tandem-peer trace-replay:
  each endpoint's decisions, the referee, the pair checks);
- else the pass was on a commit, every input changed since is a script of
  ours that calls no new engine function (scripts/tandem/*.reds, not a
  *Natives.reds: what the VM re-runs), the wire traces replay clean, and the
  engine-boundary traces replay in the redscript VM with the same calls from
  the pass's scripts and this tree's (tools/scripts-test.sh --golden).
Anything else (the plugin, tweaks, the harness, the scenario's own files, a
native's declaration) is engine-facing: the game runs it again.

Usage:
  tools/golden.py keep NAME DIR          DIR's traces as NAME's golden pass
  tools/golden.py proven NAME...         NAME<TAB>yes|no<TAB>why
  tools/golden.py collect NAME [--keep SECONDS] [--out DIR]
                                         NAME's pass scrubbed (names, mods) and
                                         cut, into DIR/NAME (tests/data/traces)
  tools/golden.py estimate DATE[..REV] [--weights RESULTS] [NAME...]
                                         each commit since DATE: the scenarios it
                                         re-runs and those a golden pass could
                                         prove (their changed inputs all
                                         replayable scripts)
"""

import difflib
import importlib.util
import os
import re
import shutil
import subprocess
import sys
from datetime import date
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
STORE = Path(os.environ.get("TANDEM_GOLDEN_DIR", Path.home() / ".cache/tandem/golden"))
PEER = ROOT / "build/linux/peer/tandem-peer"


def git(*args):
    return subprocess.run(["git", *args], cwd=ROOT, check=True, capture_output=True, text=True).stdout


def inputs_module():
    spec = importlib.util.spec_from_file_location("scenario_inputs", ROOT / "tools/scenario-inputs.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def replayable(path):
    """A changed input the redscript VM re-runs against a golden pass: a
    script of ours that is not a native's declaration."""
    return (path.startswith("scripts/tandem/") and path.endswith(".reds")
            and not path.endswith("Natives.reds"))


def contexts(text):
    """Each line's place: the class it is in ("Tandem…" is ours), or
    "foreign" inside a method a vanilla class gets from us (@wrapMethod,
    @addMethod, @replaceMethod): a VM replay never runs those (their
    class is the game's), so a change there is engine-facing."""
    out, depth, owner, pending = [], 0, "", False
    for line in text.split("\n"):
        stripped = line.strip()
        if depth == 0:
            if re.match(r"@(wrapMethod|addMethod|replaceMethod|addField)\(", stripped):
                pending = True
            m = re.match(r"(?:public |private |abstract |final |native |importonly )*(?:class|struct)\s+(\w+)", stripped)
            if m:
                owner = m.group(1)
            elif pending and "{" in stripped:
                owner, pending = "foreign", False
            elif not stripped.startswith(("@", "//")) and "func " in stripped and "{" in stripped:
                owner = "global"
        out.append(owner if depth > 0 or "{" in stripped else "")
        depth += line.count("{") - line.count("}")
        if depth <= 0:
            depth, owner = 0, ("" if not pending else owner)
    return out


def script_facing(path, old_text, new_text):
    """Whether a script's change touches what the VM's golden replay cannot
    re-run: a line changed outside our classes (a vanilla class's method
    from us, a global function) or at the top level."""
    old_lines, new_lines = old_text.split("\n"), new_text.split("\n")
    old_ctx, new_ctx = contexts(old_text), contexts(new_text)
    matcher = difflib.SequenceMatcher(None, old_lines, new_lines, autojunk=False)
    for tag, i1, i2, j1, j2 in matcher.get_opcodes():
        if tag == "equal":
            continue
        changed = list(zip(old_lines[i1:i2], old_ctx[i1:i2])) + list(zip(new_lines[j1:j2], new_ctx[j1:j2]))
        for line, ctx in changed:
            code = line.strip()
            if not code or code.startswith("//"):
                continue  # a comment or a blank line runs nowhere
            if not ctx.startswith("Tandem") or ctx.startswith("TandemVm"):
                return True
    return False


def read_pass(name):
    info = {}
    path = STORE / name / "pass.txt"
    if not path.exists():
        return None
    for line in path.read_text().splitlines():
        key, _, value = line.partition(" ")
        info[key] = value
    return info


def keep(name, folder):
    folder = Path(folder)
    traces = sorted(p for p in folder.iterdir() if p.suffix in (".ttrace", ".tbound"))
    if not traces:
        print("golden: no trace from %s's pass" % name)
        return 0
    si = inputs_module()
    inputs = si.Inputs()
    dirty = bool(git("status", "--porcelain", "--untracked-files=no").strip())
    new = STORE / (name + ".new")
    shutil.rmtree(new, ignore_errors=True)
    new.mkdir(parents=True)
    for p in traces:
        shutil.copy2(p, new / p.name)
    (new / "pass.txt").write_text(
        "rev %s\ndirty %s\nfingerprint %s\ncore %s\ndate %s\n"
        % (git("rev-parse", "HEAD").strip(), "yes" if dirty else "no", inputs.fingerprint(name),
           si.core_print(), date.today().isoformat()))
    old = STORE / name
    shutil.rmtree(old, ignore_errors=True)
    new.rename(old)
    print("golden: %s kept (%d trace(s)) in %s" % (name, len(traces), old))
    return 0


def wire_clean(name):
    """(clean, why): NAME's wire traces through this build's core."""
    traces = sorted(str(p) for p in (STORE / name).glob("*.ttrace"))
    if not traces:
        return False, "no wire trace"
    if not PEER.exists():
        return False, "no tandem-peer built (task build:linux)"
    # One session per game: the game's traces with the mock players' (each
    # mock player hears one game).
    run = subprocess.run([str(PEER), "trace-replay", *traces], cwd=ROOT, capture_output=True, text=True)
    last = (run.stdout.strip().splitlines() or ["?"])[-1]
    return run.returncode == 0, last


def scripts_clean(name, rev):
    bounds = sorted(str(p) for p in (STORE / name).glob("*.tbound"))
    if not bounds:
        return False, "no engine-boundary trace (the plugin's golden recorder: game-*.tbound)"
    run = subprocess.run([str(ROOT / "tools/scripts-test.sh"), "--golden", rev, *bounds], cwd=ROOT,
                         capture_output=True, text=True)
    last = (run.stdout.strip().splitlines() or run.stderr.strip().splitlines() or ["?"])[-1]
    return run.returncode == 0, last


def proven(names):
    si = inputs_module()
    inputs = si.Inputs()
    for name in names:
        info = read_pass(name)
        if info is None:
            print("%s\tno\tno golden pass" % name)
            continue
        if info.get("fingerprint") == inputs.fingerprint(name):
            ok, why = wire_clean(name)
            print("%s\t%s\t%s" % (name, "yes" if ok else "no",
                                  "core's change replays clean: " + why if ok else why))
            continue
        if info.get("dirty") != "no":
            print("%s\tno\tits golden pass was not on a commit" % name)
            continue
        old = si.files_at(info["rev"])
        changed = sorted(p for p in inputs.of(name) if inputs.files.get(p) != old.get(p))
        facing = [p for p in changed if not replayable(p)]
        for p in changed:
            if replayable(p) and p not in facing:
                then = git("show", "%s:%s" % (info["rev"], p)) if old.get(p) else ""
                now = (ROOT / p).read_text() if (ROOT / p).exists() else ""
                if script_facing(p, then, now):
                    facing.append(p + " (outside our classes)")
        if facing:
            print("%s\tno\tengine-facing inputs changed: %s" % (name, " ".join(facing[:4])))
            continue
        ok, why = wire_clean(name)
        if not ok:
            print("%s\tno\twire: %s" % (name, why))
            continue
        ok, why = scripts_clean(name, info["rev"])
        print("%s\t%s\t%s" % (name, "yes" if ok else "no",
                              ("scripts %s replay the same: " % " ".join(changed)) + why if ok else why))
    return 0


def collect(name, keep_s, out):
    if read_pass(name) is None:
        sys.exit("golden: no golden pass of %s" % name)
    target = Path(out) / name
    shutil.rmtree(target, ignore_errors=True)
    traces = sorted(str(p) for p in (STORE / name).glob("*.ttrace"))
    args = [str(PEER), "trace-scrub", str(target)]
    if keep_s:
        args += ["--keep", str(keep_s)]
    subprocess.run(args + traces, cwd=ROOT, check=True)
    total = sum(p.stat().st_size for p in target.iterdir())
    print("golden: %s scrubbed into %s (%d KB)" % (name, target, total >> 10))
    return 0


def estimate(since, names, weights):
    """What a golden pass of every scenario would have saved over the commits
    since SINCE: per commit, the scenarios it re-runs, and those whose
    changed inputs are all replayable scripts (an upper bound: each must
    also replay the same)."""
    si = inputs_module()
    inputs = si.Inputs()
    names = names or sorted(p.stem for p in (ROOT / "tools/scenarios").glob("*.sh")
                            if "# regression" in p.read_text())
    seconds = {}
    if weights:
        for line in Path(weights).read_text().splitlines():
            f = line.split("\t")
            if len(f) > 2 and f[2].isdigit():
                seconds[f[0]] = int(f[2])
    default = sorted(seconds.values())[len(seconds) // 2] if seconds else 60
    of = {n: set(inputs.of(n)) for n in names}
    index = si.line_index(inputs.reds)
    since, _, upto = since.partition("..")
    commits = git("log", "--no-merges", "--first-parent", "--format=%H %s", "--since=" + since,
                  upto or "HEAD").splitlines()
    reruns = provable = 0
    t_reruns = t_provable = 0
    for line in commits:
        rev, subject = line.split(" ", 1)
        touched = set()
        for path in git("diff", "--no-ext-diff", "--name-only", rev + "^", rev).splitlines():
            if path == si.SCENARIO_SH:
                old = si.shell_ids(git("show", "%s^:%s" % (rev, path))) if path in si.files_at_names(rev + "^") else {}
                new = si.shell_ids(git("show", "%s:%s" % (rev, path))) if path in si.files_at_names(rev) else {}
                touched |= {k for k in set(old) | set(new) if old.get(k) != new.get(k)}
            elif path.startswith("scripts/tandem/") and path.endswith(".reds"):
                touched |= si.places(rev, path, index)
            else:
                touched.add(path)
        # A script change outside our classes (a vanilla class's method from
        # us): engine-facing, wherever its lines are now.
        facing = set()
        for path in git("diff", "--no-ext-diff", "--name-only", rev + "^", rev).splitlines():
            if replayable(path):
                then = git("show", "%s^:%s" % (rev, path)) if path in si.files_at_names(rev + "^") else ""
                now = git("show", "%s:%s" % (rev, path)) if path in si.files_at_names(rev) else ""
                if script_facing(path, then, now):
                    facing |= si.places(rev, path, index)
        here = [n for n in names if of[n] & touched]
        ok = [n for n in here if all(replayable(p) and p not in facing for p in of[n] & touched)]
        reruns += len(here)
        provable += len(ok)
        t_reruns += sum(seconds.get(n, default) for n in here)
        t_provable += sum(seconds.get(n, default) for n in ok)
        print("%s\t%d\t%d\t%s" % (rev[:8], len(here), len(ok), subject[:60]))
    n = max(1, len(commits))
    print("estimate: %d commits since %s, %d scenarios: %d re-runs, %d (%.0f%%) only for replayable "
          "scripts; %.1f min of scenarios a commit, %.1f min of it replay-provable"
          % (len(commits), since, len(names), reruns, provable, 100.0 * provable / max(1, reruns),
             t_reruns / 60.0 / n, t_provable / 60.0 / n))
    return 0


def main(argv):
    if argv[:1] == ["keep"] and len(argv) == 3:
        return keep(argv[1], argv[2])
    if argv[:1] == ["proven"] and len(argv) > 1:
        return proven(argv[1:])
    if argv[:1] == ["collect"] and len(argv) > 1:
        keep_s, out, rest = 0, ROOT / "tests/data/traces", argv[2:]
        while rest:
            if rest[0] == "--keep" and len(rest) > 1:
                keep_s, rest = float(rest[1]), rest[2:]
            elif rest[0] == "--out" and len(rest) > 1:
                out, rest = rest[1], rest[2:]
            else:
                sys.exit(__doc__)
        return collect(argv[1], keep_s, out)
    if argv[:1] == ["estimate"] and len(argv) > 1:
        weights, names, rest = None, [], argv[2:]
        while rest:
            if rest[0] == "--weights" and len(rest) > 1:
                weights, rest = rest[1], rest[2:]
            else:
                names.append(rest[0])
                rest = rest[1:]
        return estimate(argv[1], names, weights)
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
