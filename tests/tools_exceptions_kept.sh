#!/usr/bin/env bash
# tools/exceptions.py: what it keeps of the archive cache is used only while
# everything it came from is as it was.
set -euo pipefail
cd "$(dirname "$0")/.."
box=$(mktemp -d)
trap 'rm -rf "$box"' EXIT
mkdir -p "$box/tree/tools/archive" "$box/tree/dist"
cp tools/exceptions.py "$box/tree/tools/"
cp tools/archive/rdar.py tools/archive/cr2w.py "$box/tree/tools/archive/"
# owncontent.py's part, played: reads aa01.0 and misses bb02.0, counts.
cat >"$box/tree/tools/archive/owncontent.py" <<'EOF'
import json, os, sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
import rdar
if __name__ == "__main__":
    open(os.environ["COUNT"], "a").write("x")
    files = rdar.CACHE / "files"
    out, asked = sys.argv[sys.argv.index("--gig-table") + 1], sys.argv[sys.argv.index("--asked") + 1]
    names = ["aa01.0", "bb02.0"]
    Path(asked).write_text(json.dumps({n: rdar.stamp(files / n[:2] / n) for n in names}))
    Path(out).write_text("".join((files / n[:2] / n).read_text() for n in names if (files / n[:2] / n).exists()))
EOF
cd "$box/tree"
XDG_CACHE_HOME=$box/cache COUNT=$box/count TANDEM_RTTI=$box/rtti.json python3 - <<'EOF'
import os, sys, tempfile
from pathlib import Path
sys.path.insert(0, "tools")
import exceptions as e
import rdar

box = Path(os.environ["COUNT"]).parent
files = rdar.CACHE / "files"
for name, text in (("aa/aa01.0", "one"), ("aa/aa09.0", "DispenseFreeItem\0"), ("cc/cc03.0", "nothing")):
    (files / name).parent.mkdir(parents=True, exist_ok=True)
    (files / name).write_text(text)
(rdar.CACHE / "paths.txt").write_text("a\n")
(box / "rtti.json").write_text('{"enums": []}')
e.FILE.write_text("phase a.questphase gig # x\n")
committed = e.ROOT / "gigs.inc"
count = Path(os.environ["COUNT"])
count.write_text("")
runs = 0

def gigs(what, again, want_error=False):
    """The gigs' phases, and whether the tool had to run."""
    global runs
    runs += again
    errors, skipped = [], []
    with tempfile.TemporaryDirectory() as d:
        out = Path(d) / "gigs.inc"
        e.offline_gigs("the tool", committed, ["tools/archive/owncontent.py", "--gig-table", str(out)], out, errors, skipped)
    assert not skipped, skipped
    assert len(count.read_text()) == runs, f"{what}: {len(count.read_text())} runs, want {runs}"
    assert bool(errors) == want_error, f"{what}: {errors}"
    print("ok:", what)

committed.write_text("one")
gigs("the first time", True)
gigs("nothing changed", False)
committed.write_text("other")
gigs("the committed file changed: compared, not read again", False, True)
committed.write_text("one")
(files / "cc/cc04.0").write_text("no phase")
gigs("a cached file it does not read", False)
(files / "bb").mkdir()
(files / "bb/bb02.0").write_text("two")
gigs("a file it missed is there", True, True)
(files / "aa/aa01.0").write_text("ONE!")
gigs("a file it read changed", True, True)
e.FILE.write_text("phase a.questphase gig # x\nphase b.questphase story # y\n")
gigs("another kind of line", False, True)
e.FILE.write_text("phase a.questphase gig # x\nphase b.questphase gig # y\n")
gigs("a gig line", True, True)
Path("tools/archive/cr2w.py").write_text(Path("tools/archive/cr2w.py").read_text() + "# another\n")
gigs("a tool changed", True, True)
(box / "rtti.json").write_text('{"enums": ["E"]}')
gigs("the RTTI dump changed", True, True)
(rdar.CACHE / "paths.txt").write_text("a\nb\n")
gigs("the game's paths changed", True, True)
os.environ["TANDEM_CHECKS"] = "always"
gigs("asked to read all again", True, True)
del os.environ["TANDEM_CHECKS"]

events = ("DispenseFreeItem", "DispenseFreeSpecificItem")
read = []
run = e.subprocess.run
e.subprocess.run = lambda args, **k: (read.append(sorted(filter(None, k["input"].split("\0")))), run(args, **k))[1]

def dispensing(what, want, looked):
    found = e.dispensing(files, events)
    assert found == want, f"{what}: {found}"
    assert read[-1] == looked, f"{what}: read {read[-1]}"
    print("ok:", what)

every = ["aa/aa01.0", "aa/aa09.0", "bb/bb02.0", "cc/cc03.0", "cc/cc04.0"]
dispensing("every file, once", {"aa09.0": ["DispenseFreeItem"]}, every)
dispensing("then none", {"aa09.0": ["DispenseFreeItem"]}, [])
(files / "cc/cc03.0").write_text("DispenseFreeSpecificItem\0")
dispensing("a file changed", {"aa09.0": ["DispenseFreeItem"], "cc03.0": ["DispenseFreeSpecificItem"]}, ["cc/cc03.0"])
(files / "aa/aa09.0").unlink()
(files / "bb/bb05.0").write_text("x DispenseFreeItem y")
dispensing("one gone, one new", {"cc03.0": ["DispenseFreeSpecificItem"], "bb05.0": ["DispenseFreeItem"]}, ["bb/bb05.0"])
(files / "cc/cc03.0").write_text("nothing any more")
dispensing("one that names none any more", {"bb05.0": ["DispenseFreeItem"]}, ["cc/cc03.0"])
events = ("DispenseFreeItem",)
dispensing("another list of events", {"bb05.0": ["DispenseFreeItem"]}, ["aa/aa01.0", "bb/bb02.0", "bb/bb05.0", "cc/cc03.0", "cc/cc04.0"])
EOF
