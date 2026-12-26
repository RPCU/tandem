#!/usr/bin/env python3
"""Is a CI job already proven for this commit? True when the same job passed
in an ancestor's CI run and nothing it reads has changed since: it would build
and test the same inputs again. (That job, not that whole run: a red check on
rc-* would else have every branch of it build everything.)

  tools/ci-proven.py JOB       go, kubernetes, core, plugin or harness: says why, and
                               writes proven=true|false to $GITHUB_OUTPUT, with
                               the ancestor's commit= and run=
  tools/ci-proven.py --test    (CI's checks job)

main, rc-* branches, tags, pull requests from forks and runs by hand always
run everything. So does any doubt: no answer from GitHub, no such ancestor,
a change under .github/ or to this file.

A job lists what it does NOT read: a path nobody thought of runs it. The
proof holds from run to run: one that skipped a job passed on inputs an
earlier run proved.
"""

import json
import os
import re
import subprocess
import sys
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

TEXTS = r"[^/]*\.md$|(LICENSE|NOTICE|Taskfile\.yml|default\.nix|devenv\.[a-z]+|\.envrc|\.gitignore)$"
UNREAD = {
    # `go vet`, `go test` and gofumpt in relay/ and tools/pilot/; nothing else.
    "go": r"(?!relay/|tools/pilot/)",
    # tests/tools_scenario.sh runs tools/ (it copies scripts, tweaks and dist
    # too, but only hashes them).
    "harness": r"(?!tools/|tests/tools_|tests/harness/)",
    # deploy/kubernetes, rendered and validated; nothing else.
    "kubernetes": r"(?!deploy/)",
    # The Linux build and its tests read core, peer, tests, vendor, relay
    # (relay-loopback) and, through TANDEM_SOURCE_DIR (checked by --test),
    # dist, docs/research/data and scripts/tandem/*Natives.reds.
    # Of tools/, the three that run its tests and count them.
    # tests/scripts is the scripts' suite, for redscript-vm (not in CI).
    "core": r"docs/.*\.md$|scripts/(?!.*Natives\.reds$)|(tweaks|plugin|deploy|nix|npins|deps)/|tools/(?!ci-(core-tests|unit-tests|verdicts)\.)|tests/(scripts/|tools_)|" + TEXTS,
    # The DLL: plugin, core, vendor, cmake (TANDEM_BUILD_PEER is off).
    "plugin": r"(docs|scripts|tweaks|peer|tests|relay|deploy|nix|npins|dist|tools|deps)/|" + TEXTS,
}
# What decides runs everything.
ALWAYS = r"\.github/|tools/ci-proven\.py$"


def reads(job, path):
    return bool(re.match(ALWAYS, path)) or not re.match(UNREAD[job], path)


def git(*args):
    return subprocess.run(["git", *args], cwd=ROOT, check=True, capture_output=True, text=True).stdout


def github(path):
    url = f"{os.environ['GITHUB_API_URL']}/repos/{os.environ['GITHUB_REPOSITORY']}/actions/{path}"
    request = urllib.request.Request(url, headers={"Authorization": f"Bearer {os.environ['GH_TOKEN']}", "Accept": "application/vnd.github+json"})
    with urllib.request.urlopen(request, timeout=20) as answer:
        return json.load(answer)


# What passed when a job did: the CI jobs whose names start so, or steps of
# one. The first must have succeeded; the others may also have been skipped,
# which they are only when the first found them proven already.
PASSES = {
    "core": ("", ("core build (Linux)", "core tests")),
    "plugin": ("", ("plugin (Windows, clang-cl)",)),
    "harness": ("", ("harness (stand-in games)",)),
    "go": ("docs, natives, strings", ("Go modules already proven?", "Relay (", "Test pilot (", "Go formatting")),
    "kubernetes": ("docs, natives, strings", ("Manifests already proven?", "Render and validate the manifests")),
}


def succeeded(job, jobs):
    """Did the job pass in a run of these jobs (GitHub's answer)?"""
    within, names = PASSES[job]
    things = jobs
    if within:
        holder = next((j for j in jobs if j["name"].startswith(within)), None)
        # (a job cut short skips its last steps too)
        if not holder or holder["conclusion"] not in ("success", "failure"):
            return False
        things = holder["steps"]
    for n, name in enumerate(names):
        said = [t["conclusion"] for t in things if t["name"].startswith(name)]
        if not said or any(c != "success" and not (n and c == "skipped") for c in said):
            return False
    return True


def has_dll(run):
    """Is the run's DLL still there to hand on (else this commit builds)?"""
    kept = github(f"runs/{run['id']}/artifacts?name=tandem-{run['head_sha']}")["artifacts"]
    return any(not a["expired"] for a in kept)


def proven_by(job):
    """The nearest ancestor in whose run the job passed: (commit, run)."""
    runs = {}
    for run in github("workflows/ci.yaml/runs?event=push&per_page=100")["workflow_runs"]:
        if run["status"] == "completed" and run["conclusion"] in ("success", "failure"):
            runs.setdefault(run["head_sha"], run)
    near = [runs[c] for c in git("rev-list", "-n", "2000", "HEAD^@").split() if c in runs]
    for run in near[:8]:
        if succeeded(job, github(f"runs/{run['id']}/jobs?per_page=100")["jobs"]) and (job != "plugin" or has_dll(run)):
            return run["head_sha"], run
    return None, None


def proof(job):
    """(proven?, why, {the ancestor's commit and run})."""
    ref, event = os.environ.get("GITHUB_REF", ""), os.environ.get("GITHUB_EVENT_NAME", "")
    if event != "push" or not ref.startswith("refs/heads/"):
        return False, f"{event} of {ref} runs everything", {}
    if re.match(r"refs/heads/(main$|rc-)", ref):
        return False, f"{ref} runs everything", {}
    try:
        ancestor, run = proven_by(job)
        if not ancestor:
            return False, "it passed in no near ancestor's run", {}
        changed = git("diff", "--name-only", "--no-renames", "-z", ancestor, "HEAD").split("\0")[:-1]
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError) as error:
        return False, f"no proof could be looked up ({error!r})", {}
    read = [path for path in changed if reads(job, path)]
    if read:
        return False, f"{len(read)} file(s) it reads changed since {ancestor[:8]}: {', '.join(read[:5])}", {}
    return True, f"nothing it reads changed since {ancestor[:8]}, where it passed: {run['html_url']}", {"commit": ancestor, "run": run["id"]}


def test():
    for job, path, want in (
            ("go", "relay/go.mod", True), ("go", "tools/pilot/main.go", True), ("go", "core/src/relay.cpp", False),
            ("harness", "tools/scenario.sh", True), ("harness", "tools/scenarios/smoke.sh", True), ("harness", "tests/tools_scenario.sh", True),
            ("harness", "scripts/tandem/System.reds", False), ("harness", "core/src/npcs.cpp", False), ("harness", "docs/ARCHITECTURE.md", False),
            ("kubernetes", "deploy/kubernetes/base/relay.yaml", True), ("kubernetes", "relay/Dockerfile", False),
            ("core", "core/src/npcs.cpp", True), ("core", "relay/internal/relay/wire.go", True), ("core", "dist/exceptions.txt", True),
            ("core", "scripts/tandem/Natives.reds", True), ("core", "scripts/tandem/System.reds", False), ("core", "tests/npcs_test.cpp", True),
            ("core", "tests/scripts/Rides.reds", False), ("core", "vendor/enet", True), ("core", "CMakePresets.json", True),
            ("core", "docs/research/data/v-poses-2.50.tsv", True), ("core", "docs/ARCHITECTURE.md", False), ("core", "a/new/place", True),
            ("core", "tools/ci-core-tests.sh", True), ("core", "tools/ci-unit-tests.sh", True), ("core", "tools/ci-verdicts.py", True), ("core", "tools/scenario.sh", False),
            ("plugin", "plugin/src/main.cpp", True), ("plugin", "core/include/tandem/protocol.hpp", True), ("plugin", "vendor/RED4ext.SDK", True),
            ("plugin", "cmake/windows.cmake", True), ("plugin", "tests/npcs_test.cpp", False), ("plugin", "tools/scenarios/smoke.sh", False)):
        assert reads(job, path) == want, (job, path)
    # A pass is the job's own, whole: not a run cut short, nor its tests' failure.
    def run(*parts):
        return [{"name": n, "conclusion": c} for n, c in parts]
    build, unit = "core build (Linux)", "core tests (unit)"
    assert succeeded("core", run((build, "success"), (unit, "success"), ("docs, natives, strings", "failure")))
    assert succeeded("core", run((build, "success"), (unit, "skipped")))
    assert not succeeded("core", run((build, "success"), (unit, "failure")))
    assert not succeeded("core", run((build, "success"), (unit, "cancelled")))
    assert not succeeded("core", run((build, "failure"), (unit, "skipped")))
    assert not succeeded("core", run((build, "success")))
    steps = run(("Go modules already proven?", "success"), ("Relay (vet)", "success"), ("Test pilot (vet)", "success"), ("Go formatting", "success"))
    assert succeeded("go", [{"name": "docs, natives, strings, go", "conclusion": "failure", "steps": steps}])
    assert not succeeded("go", [{"name": "docs, natives, strings, go", "conclusion": "cancelled", "steps": steps}])
    assert not succeeded("go", [{"name": "docs, natives, strings, go", "conclusion": "failure", "steps": steps[:2]}])
    # Its names are the workflow's.
    workflow = (ROOT / ".github/workflows/ci.yaml").read_text()
    for within, names in PASSES.values():
        for name in filter(None, (within, *names)):
            assert f"name: {name}" in workflow, f"no job or step of ci.yaml is named {name}…"
    for job in UNREAD:
        assert reads(job, ".github/workflows/ci.yaml") and reads(job, "tools/ci-proven.py")
    # Every file or folder of the tree a core test opens is one it reads.
    for source in sorted((ROOT / "tests").glob("*.cpp")):
        for path in re.findall(r'TANDEM_SOURCE_DIR\s*"/([^"]+)"', source.read_text()):
            probe = path + "/XNatives.reds" if path == "scripts/tandem" else path + "/x" if (ROOT / path).is_dir() else path
            assert reads("core", probe), f"{source.name} opens {path}, which UNREAD['core'] says it does not read"
    # The scripts' folder is opened for its *Natives.reds alone.
    opened = [s.name for s in sorted((ROOT / "tests").glob("*.cpp")) if 'TANDEM_SOURCE_DIR "/scripts' in s.read_text()]
    assert opened == ["natives_contract_test.cpp"], f"{opened} open scripts/: which files? (UNREAD['core'])"
    # Nor does the DLL's build name a folder it is said not to read.
    for lists in (ROOT / "CMakeLists.txt", ROOT / "plugin/CMakeLists.txt", ROOT / "core/CMakeLists.txt"):
        for path in re.findall(r"\$\{CMAKE_SOURCE_DIR\}/([\w./-]+)", lists.read_text()):
            assert reads("plugin", path + "/x") and reads("core", path + "/x"), (lists, path)
    print("ci-proven: ok")


def main(argv):
    if argv == ["--test"]:
        return test()
    job, = argv
    if job not in UNREAD:
        sys.exit(f"ci-proven: no job {job}")
    proven, why, by = proof(job)
    line = f"{job}: {'skipped' if proven else 'runs'}: {why}"
    print(line)
    answer = "\n".join(f"{key}={value}" for key, value in {"proven": str(proven).lower(), **by}.items())
    for variable, text in (("GITHUB_OUTPUT", answer), ("GITHUB_STEP_SUMMARY", line + "\n")):
        if os.environ.get(variable):
            with open(os.environ[variable], "a") as out:
                out.write(text + "\n")


if __name__ == "__main__":
    main(sys.argv[1:])
