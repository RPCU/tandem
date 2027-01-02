#!/usr/bin/env python3
"""Run a check of tools/, or say what it said when it last passed on the very
same files.

  tools/check-kept.py CHECK.py [ARGS...]     (from anywhere: the check beside it)

`task strings:check`, `threads:check`… and scripts:check run the same checks,
and every work tree has mostly the same files: a check that passed is not run
again until something it read changes. What it read is not listed by hand: it
is seen as the check runs (each file opened, each folder listed, each path
looked for and not found, each module of ours imported), so a check that
starts reading another file needs nothing here.

Not kept: a failure; a check that wrote a file (`--write`), ran a program or
had a file change under it. TANDEM_CHECKS=always runs it whatever is kept.
Kept in ~/.cache/tandem/checks-kept, by the check, its arguments, Python's
version and the TANDEM_*, HOME and XDG_* variables: the files of the tree by
content, those outside it (the decompiled game scripts) by size and time.
"""

import contextlib
import hashlib
import io
import json
import os
import runpy
import sys
import tempfile
from pathlib import Path

ROOT = str(Path(__file__).resolve().parent.parent)
KEPT = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "tandem/checks-kept"
VARIANTS = 24  # passes kept of one check: some work trees' worth
real_stat, real_lstat, real_access, real_scandir = os.stat, os.lstat, os.access, os.scandir
_seen = {}


def state(path, kind):
    """What a path is now: a file's content, a folder's names, there or not."""
    key = (path, kind)
    if key not in _seen:
        _seen[key] = state_of(path, kind)
    return _seen[key]


def state_of(path, kind):
    try:
        if kind == "names":
            with real_scandir(path) as entries:
                return hashlib.sha256("\0".join(sorted(e.name for e in entries if e.name != "__pycache__")).encode()).hexdigest()
        s = real_stat(path)
        if kind == "there":
            return True
        if path.startswith(ROOT + os.sep):
            with open(path, "rb") as file:
                return hashlib.sha256(file.read()).hexdigest()
        return [s.st_size, s.st_mtime_ns]
    except OSError:
        return None


class Watch:
    """What a check reads, by Python's audit events (they cannot be taken off
    again: `on` says whether they count) and the paths it looks for."""

    def __init__(self):
        self.on, self.inside = False, False
        self.read = {}  # (path, kind) -> its state when first met
        self.why_not = None  # why it cannot be kept
        self.scratch = os.path.realpath(tempfile.gettempdir()) + os.sep
        self.own = set()  # the scratch folders and files it made

    def note(self, path, kind):
        if not self.on or self.inside:
            return
        try:
            path = os.path.abspath(os.fsdecode(path))
        except TypeError:
            return  # (a file descriptor)
        # (Its own scratch files, Python's library, compiled modules: seen
        # through their sources.)
        if self.made(path) or path.startswith((sys.base_prefix, "/proc", "/dev")) or "__pycache__" in path:
            return
        if (path, kind) not in self.read:
            self.inside = True
            try:
                self.read[(path, kind)] = state(path, kind)
            finally:
                self.inside = False

    def made(self, path):
        return any(path == own or path.startswith(own + os.sep) for own in self.own)

    def makes(self, path):
        """It makes this file or folder: scratch of its own, or no pass is kept."""
        path = os.path.abspath(os.fsdecode(path))
        if path.startswith(self.scratch) and not path.startswith(ROOT + os.sep) and ((path, "there") not in self.read or not self.read[(path, "there")]):
            self.own.add(path)
        elif not self.made(path) and "__pycache__" not in path:
            self.why_not = f"it writes {path}"

    def hook(self, event, args):
        if not self.on or self.inside:
            return
        if event == "open":
            path, mode, flags = args
            if isinstance(path, int):
                return
            if (mode and set(mode) & set("wax+")) or (not mode and flags & (os.O_WRONLY | os.O_RDWR)):
                self.makes(path)
                return
            self.note(path, "content")
        elif event == "os.mkdir":
            self.makes(args[0])
        elif event in ("os.remove", "os.rmdir", "os.rename", "os.truncate", "shutil.move"):
            if isinstance(args[0], int) or args[-1] != -1 and event != "os.truncate":
                return  # (by a descriptor: a scratch folder's removal)
            path = os.path.abspath(os.fsdecode(args[0]))
            if not self.made(path) and "__pycache__" not in path:
                self.why_not = f"it changes {path}"
        elif event in ("os.scandir", "os.listdir"):
            self.note(args[0] if args[0] is not None else ".", "names")
        elif event in ("subprocess.Popen", "os.system", "os.posix_spawn", "os.exec", "os.fork", "socket.connect"):
            self.why_not = f"it runs a program ({event})"

    def stat(self, path, *args, **kwargs):
        if not isinstance(path, int) and not kwargs.get("dir_fd"):
            self.note(path, "there")
        return real_stat(path, *args, **kwargs)

    def lstat(self, path, *args, **kwargs):
        if not kwargs.get("dir_fd"):
            self.note(path, "there")
        return real_lstat(path, *args, **kwargs)

    def access(self, path, *args, **kwargs):
        if not isinstance(path, int) and not kwargs.get("dir_fd"):
            self.note(path, "there")
        return real_access(path, *args, **kwargs)


def named(path):
    """A path as it is kept: the tree's from its root."""
    return path[len(ROOT):] if path.startswith(ROOT + os.sep) or path == ROOT else "!" + path


def there(name):
    return name[1:] if name.startswith("!") else ROOT + name


def main(argv):
    if not argv:
        sys.exit(__doc__)
    check = Path(__file__).resolve().parent / argv[0]
    # Our own scripts are every check's default folder: named or not, one pass.
    argv = argv[:1] + [a for a in argv[1:] if os.path.realpath(a) != os.path.join(ROOT, "scripts/tandem")]
    environment = sorted((k, v) for k, v in os.environ.items() if k.startswith(("TANDEM_", "XDG_CACHE", "HOME")) and k not in ("TANDEM_CHECKS", "TANDEM_HEAVY"))
    # (The tree's own path in an argument, scripts:check's, is any tree's.)
    asked = [a.replace(ROOT, "") for a in argv]
    folder = KEPT / hashlib.sha256(repr((asked, sys.version, environment, Path(__file__).read_bytes())).encode()).hexdigest()[:24]
    if os.environ.get("TANDEM_CHECKS") != "always":
        for file in sorted(folder.glob("*.json"), key=lambda p: -p.stat().st_mtime):
            try:
                kept = json.loads(file.read_text())
            except (OSError, ValueError):
                continue
            # (A pass that saw no file read would be any tree's: 2027-01-02.)
            if kept["read"] and all(state(there(name), kind) == was for name, kind, was in kept["read"]):
                file.touch()
                sys.stdout.write(kept["out"].replace("\0ROOT", ROOT))
                sys.stderr.write(kept["err"].replace("\0ROOT", ROOT))
                return 0

    watch = Watch()
    sys.addaudithook(watch.hook)
    os.stat, os.lstat, os.access = watch.stat, watch.lstat, watch.access
    out, err = Tee(sys.stdout), Tee(sys.stderr)
    sys.argv = [str(check), *argv[1:]]
    sys.path[0] = str(check.parent)
    _seen.clear()
    before = set(sys.modules)
    code = 0
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
        watch.on = True
        try:
            runpy.run_path(str(check), run_name="__main__")
        except SystemExit as end:
            code = end.code
            if isinstance(code, str):
                print(code, file=sys.stderr)
                code = 1
            code = code or 0
        finally:
            watch.on = False
    os.stat, os.lstat, os.access = real_stat, real_lstat, real_access
    for name in set(sys.modules) - before:
        source = getattr(sys.modules[name], "__file__", None)
        if source and source.startswith(ROOT + os.sep):
            watch.read.setdefault((source, "content"), state(source, "content"))
    _seen.clear()
    if code == 0 and not watch.why_not and watch.read and all(state(path, kind) == was for (path, kind), was in watch.read.items()):
        keep(folder, watch.read, out.said(), err.said())
    return code


class Tee(io.TextIOBase):
    def __init__(self, to):
        self.to, self.parts = to, []

    def write(self, text):
        self.parts.append(text)
        return self.to.write(text)

    def flush(self):
        self.to.flush()

    def said(self):
        return "".join(self.parts).replace(ROOT, "\0ROOT")


def keep(folder, read, out, err):
    # The files first: they change more often than the paths looked for.
    rows = sorted(([named(path), kind, was] for (path, kind), was in read.items()), key=lambda r: (r[1] != "content", r[0]))
    try:
        folder.mkdir(parents=True, exist_ok=True)
        part = folder / f"{os.getpid()}.part"
        part.write_text(json.dumps({"read": rows, "out": out, "err": err}))
        part.replace(folder / (hashlib.sha256(repr(rows).encode()).hexdigest()[:24] + ".json"))
        for old in sorted(folder.glob("*.json"), key=lambda p: -p.stat().st_mtime)[VARIANTS:]:
            old.unlink(missing_ok=True)
    except OSError:
        pass  # (run again the next time)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
