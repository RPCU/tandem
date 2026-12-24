#!/usr/bin/env python3
"""The DLL and the mock player of a commit, from CI, ready to run here: no
build on the game machine (each took 4 to 10 minutes there beside the games,
seven times on the night of 2026-12-23).

  tools/ci-build.py [COMMIT] [--into WORKTREE]...   default: HEAD, this one

CI's DLL goes to build/windows/plugin (its .pdb too: a deploy copies it and
tools/game.sh bt reads it), CI's tandem-peer to build/linux/peer, without its
debug information (7 MB for 1.5 GB) and with a loader NixOS has. A commit
whose job CI found proven already takes the build of one with the same
sources. Only artifacts of the repository's own CI runs on a push are taken,
never a fork's. Refused: a mock of another core or vendor than the DLL's. What was
fetched is kept in ~/.cache/tandem/ci-builds, the last 4;
the worktrees hold links to them, not copies.

Then: TANDEM_PREBUILT=1 tools/scenario.sh …
"""

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import zipfile
from pathlib import Path

REPO = os.environ.get("TANDEM_REPO", "RPCU/tandem")
CACHE = Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache")) / "tandem" / "ci-builds"
KEEP = 4
WORKFLOW = ".github/workflows/ci.yaml"
NAME = re.compile(rb"(?<![\w.])\d+\.\d+\.\d+\+([0-9a-f]{7,12})(?![\w.])")
# What each binary is built from: the same in two commits, the same binary.
SOURCES = {
    "dll": ["core", "plugin", "vendor", "cmake", "CMakeLists.txt", "CMakePresets.json"],
    "mock": ["core", "peer", "vendor", "cmake", "CMakeLists.txt", "CMakePresets.json"],
}
DLL_FILES = ["tandem.dll", "tandem.pdb"]


def die(text):
    sys.exit(f"ci-build: {text}")


def git(*args, check=True):
    done = subprocess.run(["git", *args], capture_output=True, text=True)
    if check and done.returncode:
        die(f"git {' '.join(args)}: {done.stderr.strip()}")
    return done


def same(one, other, paths):
    """Both commits known here, these paths alike in them?"""
    return git("diff", "--quiet", one, other, "--", *paths, check=False).returncode == 0


def foreign(artifact):
    """Why an artifact is not CI's build of the commit it names ('' if it is).
    A fork's pull request uploads into the same list, under any name it
    likes, and what is fetched here runs on our machines."""
    said = artifact["workflow_run"]
    if not said.get("repository_id") or said.get("head_repository_id") != said["repository_id"]:
        return "a fork's"
    if artifact["name"] not in ("core-build", f"tandem-{said['head_sha']}"):
        return f"built at another commit, {said['head_sha'][:9]}"
    done = subprocess.run(["gh", "api", f"repos/{REPO}/actions/runs/{said['id']}"], capture_output=True, text=True)
    if done.returncode:
        return f"its run {said['id']} is not known: {done.stderr.strip()}"
    run = json.loads(done.stdout)
    if run["path"] != WORKFLOW or run["event"] != "push" or run["head_sha"] != said["head_sha"]:
        return f"of a run by {run['path']} on {run['event']} at {run['head_sha'][:9]}"
    return ""


def first_ours(found):
    for artifact in found:
        why = foreign(artifact)
        if not why:
            return artifact
        print(f"  not taken: {artifact['name']} (artifact {artifact['id']}): {why}", flush=True)
    return None


def artifacts(name="", pages=1):
    found = []
    for page in range(1, pages + 1):
        done = subprocess.run(["gh", "api", f"repos/{REPO}/actions/artifacts?per_page=100&page={page}" + (f"&name={name}" if name else "")], capture_output=True, text=True)
        if done.returncode:
            die(f"gh: {done.stderr.strip()}")
        some = json.loads(done.stdout)["artifacts"]
        found += [a for a in some if not a["expired"]]
        if len(some) < 100:
            break
    return found


def fetch(artifact, into):
    path = Path(into) / f"{artifact['id']}.zip"
    print(f"  from CI: {artifact['name']} of {artifact['workflow_run']['head_sha'][:9]}, {artifact['size_in_bytes'] >> 20} MB", flush=True)
    with path.open("wb") as out:
        done = subprocess.run(["gh", "api", f"repos/{REPO}/actions/artifacts/{artifact['id']}/zip"], stdout=out)
    if done.returncode or not zipfile.is_zipfile(path):
        die(f"artifact {artifact['id']} did not arrive whole")
    return path


def build_name(path):
    """The commit a binary names itself after (0.4.0+2bd1f75)."""
    names = {m.group(1).decode() for m in NAME.finditer(path.read_bytes())}
    if len(names) != 1:
        die(f"{path.name} names {sorted(names) or 'no build'}")
    return names.pop()


def get_dll(sha, kept, tmp):
    one = first_ours(artifacts(f"tandem-{sha}"))
    if one is None:
        others = (a for a in artifacts(pages=5) if re.fullmatch(r"tandem-[0-9a-f]{40}", a["name"]))
        one = first_ours(a for a in others if same(a["name"][7:], sha, SOURCES["dll"]))
    if one is None:
        die(f"CI has no DLL of {sha[:9]} (not pushed, still building, or red: gh run list -c {sha})")
    with zipfile.ZipFile(fetch(one, tmp)) as z:
        for name in DLL_FILES:
            z.extract(name, kept)


def loader():
    """This system's own dynamic loader, as its shell names it."""
    shell = shutil.which("bash")
    out = subprocess.run(["patchelf", "--print-interpreter", os.path.realpath(shell)], capture_output=True, text=True).stdout.strip()
    return out if out and Path(out).exists() else die("no loader found (patchelf --print-interpreter bash)")


def get_mock(sha, dll, kept, tmp):
    def fits(artifact):
        return same(artifact["workflow_run"]["head_sha"], sha, SOURCES["mock"])

    # The DLL's own commit first: both then carry one name.
    found = sorted(artifacts("core-build", pages=3), key=lambda a: not a["workflow_run"]["head_sha"].startswith(dll))
    one = first_ours(a for a in found if fits(a))
    if one is None:
        die(f"CI has no mock player built from {sha[:9]}'s core and peer (kept 1 day: `gh run list -c {sha}`, then `gh run rerun RUN`)")
    path = fetch(one, tmp)
    wanted = {"build/linux/peer/tandem-peer": "tandem-peer", "build/linux/runtime/libstdc++.so.6": "libstdc++.so.6", "build/linux/runtime/libgcc_s.so.1": "libgcc_s.so.1"}
    # Read as it comes, 3 GB unpacked: only these three reach the disk.
    with zipfile.ZipFile(path) as z, z.open("core-build.tar") as packed, tarfile.open(fileobj=packed, mode="r|") as tar:
        for member in tar:
            name = wanted.pop(member.name, None)
            if name:
                with tar.extractfile(member) as source, (kept / name).open("wb") as out:
                    shutil.copyfileobj(source, out, 1 << 20)
            if not wanted:
                break
    if wanted:
        die(f"core-build has no {', '.join(wanted)}")
    mock = kept / "tandem-peer"
    mock.chmod(0o755)
    subprocess.run(["strip", mock], check=True)
    if Path("/etc/NIXOS").exists():
        subprocess.run(["patchelf", "--set-interpreter", loader(), "--set-rpath", "$ORIGIN", mock], check=True)
    else:
        subprocess.run(["patchelf", "--set-rpath", "$ORIGIN", mock], check=True)


def runs(mock):
    try:
        done = subprocess.run([mock, "--help"], capture_output=True, text=True, timeout=20)
    except (OSError, subprocess.TimeoutExpired) as error:
        return str(error)
    said = done.stdout + done.stderr
    return "" if "--mode" in said else f"exit {done.returncode}: {said.strip()[:200]}"


def checked(kept):
    """The two builds' names, once they fit each other and the mock runs."""
    dll, mock = build_name(kept / "tandem.dll"), build_name(kept / "tandem-peer")
    if dll != mock and not same(dll, mock, ["core", "vendor"]):
        die(f"the mock ({mock}) has another core than the DLL ({dll})")
    why = runs(kept / "tandem-peer")
    if why:
        die(f"the mock player does not run here: {why}")
    return dll, mock


def put(source, target):
    target.parent.mkdir(parents=True, exist_ok=True)
    fresh = target.with_name(target.name + ".new")
    fresh.unlink(missing_ok=True)
    try:
        os.link(source, fresh)
    except OSError:  # another file system
        shutil.copy2(source, fresh)
    os.utime(fresh)  # newer than the sources: nothing takes it for a stale build
    fresh.replace(target)  # a mock player that still runs keeps its file


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("commit", nargs="?", default="HEAD")
    parser.add_argument("--into", action="append", type=Path)
    options = parser.parse_args()
    sha = git("rev-parse", "--verify", f"{options.commit}^{{commit}}").stdout.strip()
    trees = options.into or [Path(git("rev-parse", "--show-toplevel").stdout.strip())]
    for tree in trees:
        if not (tree / "tools/scenario.sh").exists():
            die(f"{tree}: no worktree of tandem")
    for tool in ("gh", "patchelf", "strip"):
        shutil.which(tool) or die(f"no {tool} here")

    kept = CACHE / sha
    if not (kept / "whole").exists():
        CACHE.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=CACHE) as tmp:
            fresh = Path(tmp) / "kept"
            fresh.mkdir()
            get_dll(sha, fresh, tmp)
            get_mock(sha, build_name(fresh / "tandem.dll"), fresh, tmp)
            checked(fresh)
            (fresh / "whole").touch()
            shutil.rmtree(kept, ignore_errors=True)
            fresh.rename(kept)
    os.utime(kept)
    for old in sorted((d for d in CACHE.iterdir() if (d / "whole").exists()), key=lambda d: -d.stat().st_mtime)[KEEP:]:
        shutil.rmtree(old)

    dll, mock = checked(kept)
    for tree in trees:
        for name in DLL_FILES:
            put(kept / name, tree / "build/windows/plugin" / name)
        for name in ("libstdc++.so.6", "libgcc_s.so.1", "tandem-peer"):
            put(kept / name, tree / "build/linux/peer" / name)
        head = subprocess.run(["git", "-C", tree, "rev-parse", "HEAD"], capture_output=True, text=True).stdout.strip()
        note = "" if same(head, sha, SOURCES["dll"]) else f" (NOT the plugin sources of its HEAD {head[:9]})"
        print(f"ci-build: {tree}: DLL {dll}, mock {mock}{note}")


if __name__ == "__main__":
    main()
