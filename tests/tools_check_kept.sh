#!/usr/bin/env bash
# tools/check-kept.py: a check that passed is not run again until something
# it read, listed or looked for changes; it says the same either way.
set -euo pipefail
cd "$(dirname "$0")/.."
box=$(mktemp -d)
trap 'rm -rf "$box"' EXIT
mkdir -p "$box/tree/tools" "$box/tree/scripts/tandem/sub" "$box/tree/notes"
cp tools/check-kept.py "$box/tree/tools/"
export HOME=$box/home XDG_CACHE_HOME=$box/cache COUNT=$box/count TANDEM_VANILLA=$box/vanilla.reds
unset TANDEM_CHECKS
cd "$box/tree"
echo a >scripts/tandem/A.reds
echo b >scripts/tandem/sub/B.reds
echo other >notes/other.txt
echo 'WORD = "one"' >tools/helper.py
cat >tools/check.py <<'EOF'
import os, sys, tempfile
from pathlib import Path
import helper
ROOT = Path(__file__).resolve().parent.parent
fd = os.open(os.environ["COUNT"], os.O_WRONLY | os.O_APPEND | os.O_CREAT) if False else None
os.utime(os.environ["COUNT"] + "/" + str(len(os.listdir(os.environ["COUNT"]))), None) if False else None
texts = [p.read_text() for p in sorted((Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "scripts/tandem").rglob("*.reds"))]
with tempfile.TemporaryDirectory() as d:
    (Path(d) / "own.txt").write_text("scratch")
extra = ROOT / "notes/extra.txt"
vanilla = Path(os.environ["TANDEM_VANILLA"])
print(helper.WORD, len(texts), extra.exists(), os.access(ROOT / "notes/access.txt", os.R_OK), os.path.lexists(ROOT / "notes/link.txt"), vanilla.read_text().strip() if vanilla.exists() else "no vanilla", ROOT / "x")
print("a warning", file=sys.stderr)
if "write" in sys.argv:
    (ROOT / "notes/written.txt").write_text("x")
if "program" in sys.argv:
    import subprocess
    subprocess.run(["true"], check=True)
sys.exit("bad" if any("bad" in t for t in texts) else 0)
EOF
sed -i '/ if False else None$/d' tools/check.py

# How often it ran: seen from the check's own process, by strace-free means:
# the kept passes' times would do, but a run is told by its helper's import.
cat >>tools/helper.py <<'EOF'
import sys
sys.stderr.write("")
EOF
runs=0
run() { # RUNS-MORE CODE WHAT [ARGS...]: does it run the check, how does it end
  local more=$1 want=$2 what=$3 code=0 ran
  shift 3
  python3 -X importtime tools/check-kept.py check.py "$@" >"$box/out" 2>"$box/err" || code=$?
  ran=$(grep -c '| *helper$' "$box/err" || true)
  grep -v '^import time:' "$box/err" >"$box/said" || true
  [ "$ran" = "$more" ] && [ "$code" = "$want" ] || {
    echo "tools_check_kept: $what: ran $ran times, exit $code; want $more, $want"
    cat "$box/out" "$box/said"
    exit 1
  }
  runs=$((runs + ran))
  # What it says, kept or not, is what the check alone says.
  code=0
  if [ $# = 0 ]; then
    python3 tools/check.py >"$box/out2" 2>"$box/said2" || code=$?
    cmp "$box/out" "$box/out2" && cmp "$box/said" "$box/said2" && [ "$code" = "$want" ]
  fi
  echo "ok: $what"
}
run 1 0 "the first time"
run 0 0 "nothing changed"
run 0 0 "our own folder named" "$PWD/scripts/tandem"
echo more >>notes/other.txt
run 0 0 "a file it does not read"
echo a2 >scripts/tandem/A.reds
run 1 0 "a file it read"
echo a >scripts/tandem/A.reds
run 0 0 "and back"
echo c >scripts/tandem/sub/C.reds
run 1 0 "a new file in a folder it lists"
rm scripts/tandem/sub/C.reds
run 0 0 "gone again"
echo there >notes/extra.txt
run 1 0 "a file it looked for is there"
echo there >notes/access.txt
run 1 0 "the same by os.access"
echo there >notes/link.txt
run 1 0 "the same by os.lstat"
echo vanilla >"$TANDEM_VANILLA"
run 1 0 "one outside the tree too"
sleep 0.01
echo vanilla2 >"$TANDEM_VANILLA"
run 1 0 "which changed"
sed -i 's/"one"/"two"/' tools/helper.py
run 1 0 "a module it imports"
echo '# another' >>tools/check.py
run 1 0 "the check itself"
echo '# another' >>tools/check-kept.py
run 1 0 "this tool"
echo bad >scripts/tandem/A.reds
run 1 1 "it fails"
run 1 1 "a failure is not kept"
echo a >scripts/tandem/A.reds
run 0 0 "mended: the pass before"
TANDEM_CHECKS=always run 1 0 "asked to run it"
run 1 0 "it writes a file" write
run 1 0 "so it is not kept" write
run 1 0 "it runs a program" program
run 1 0 "nor then" program
cp -r "$box/tree" "$box/tree2"
cd "$box/tree2"
run 0 0 "another tree with the same files"
echo z >scripts/tandem/Z.reds
run 1 0 "until they differ"
