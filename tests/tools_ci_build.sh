#!/usr/bin/env bash
# tools/ci-build.py on a GitHub that answers from files: the DLL and the mock
# player of a commit put in a worktree; refused when CI has none, when the
# two have different cores, and when the mock does not run.
set -euo pipefail
cd "$(dirname "$0")/.."
tool=$PWD/tools/ci-build.py
box=$(mktemp -d)
trap 'rm -rf "$box"' EXIT
export XDG_CACHE_HOME=$box/cache PATH=$box/bin:$PATH
fail() {
  echo "tools_ci_build: $1"
  exit 1
}

mkdir -p "$box"/{bin,github,repo/tools,repo/core,repo/peer,repo/plugin}
# strip and patchelf leave these shell scripts as they are.
printf '#!/bin/sh\ntrue\n' >"$box/bin/strip"
cat >"$box/bin/patchelf" <<'P'
#!/bin/sh
[ "$1" != --print-interpreter ] || echo /bin/sh
P
cat >"$box/bin/gh" <<'P'
#!/usr/bin/env bash
case $2 in
*/zip) cat "$GITHUB_BOX/$(basename "$(dirname "$2")").zip" ;;
*/runs/*) jq --arg i "${2##*/}" '.artifacts[] | select(.id == ($i | tonumber)) | {path: (.path // ".github/workflows/ci.yaml"), event: (.event // "push"), head_sha: .workflow_run.head_sha}' "$GITHUB_BOX/list.json" ;;
*name=*) jq --arg n "${2##*name=}" '{artifacts: [.artifacts[] | select(.name == $n)]}' "$GITHUB_BOX/list.json" ;;
*) cat "$GITHUB_BOX/list.json" ;;
esac
P
chmod +x "$box"/bin/*
export GITHUB_BOX=$box/github

cd "$box/repo"
git init -q .
export GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
commit() { # FILE: a commit that changes it
  echo "$RANDOM$RANDOM" >>"$1"
  git add -A
  git commit -qm "$1"
  git rev-parse HEAD
}
touch tools/scenario.sh
first=$(commit core/a)
scripts=$(commit tools/only) # nothing the binaries read
second=$(commit core/a)

entries=()
artifact() { # ID NAME COMMIT: from the repository named in $from (7: ours)
  entries+=("$(jq -nc --argjson i "$1" --arg n "$2" --arg c "$3" --argjson f "${from:-7}" '{id: $i, name: $n, expired: false, size_in_bytes: 1048576, workflow_run: {id: $i, head_sha: $c, repository_id: 7, head_repository_id: $f}}')")
  printf '%s\n' "${entries[@]}" | jq -s '{artifacts: .}' >"$GITHUB_BOX/list.json"
}
dll() { # ID COMMIT
  python3 - "$GITHUB_BOX/$1.zip" "0.5.0+${2:0:7}" <<'P'
import sys, zipfile
with zipfile.ZipFile(sys.argv[1], "w") as z:
    z.writestr("tandem.dll", f"x\0{sys.argv[2]}\0y")
    z.writestr("tandem.pdb", "symbols")
P
  artifact "$1" "tandem-$2" "$2"
}
mock() { # ID COMMIT NAMED [ANSWER]
  python3 - "$GITHUB_BOX/$1.zip" "#!/bin/sh
# 0.5.0+${3:0:7}
echo '${4---mode MODE}'
" <<'P'
import io, sys, tarfile, zipfile
packed = io.BytesIO()
with tarfile.open(fileobj=packed, mode="w") as tar:
    for name, text in (("peer/tandem-peer", sys.argv[2]), ("tests/big", "z" * 9000), ("runtime/libstdc++.so.6", "a"), ("runtime/libgcc_s.so.1", "b")):
        member = tarfile.TarInfo(f"build/linux/{name}")
        member.size = len(text)
        tar.addfile(member, io.BytesIO(text.encode()))
with zipfile.ZipFile(sys.argv[1], "w") as z:
    z.writestr("core-build.tar", packed.getvalue())
P
  artifact "$1" core-build "$2"
}

dll 1 "$first"
mock 2 "$first" "$first"
said=$("$tool" "$first") || fail "a commit CI built was refused: $said"
grep -q "DLL ${first:0:7}, mock ${first:0:7}" <<<"$said" || fail "said: $said"
[ -x build/linux/peer/tandem-peer ] && [ -s build/windows/plugin/tandem.pdb ] || fail 'the files are not in the worktree'
[ ! -e build/linux/tests ] || fail 'the tests were unpacked too'

# Only tools changed: the same sources, the same build.
rm -rf build
said=$("$tool" "$scripts") || fail "a commit with the same sources was refused: $said"
grep -q "DLL ${first:0:7}, mock ${first:0:7}" <<<"$said" || fail "same sources, said: $said"

refused() { # COMMIT WORDS
  if said=$("$tool" "$1" 2>&1); then fail "not refused ($2): $said"; fi
  grep -q "$2" <<<"$said" || fail "refused for another reason than '$2': $said"
}
refused "$second" 'CI has no DLL'
# A fork's pull request, with the names and the commit of ours.
from=8 dll 6 "$second"
refused "$second" "not taken: .*: a fork's"
refused "$second" 'CI has no DLL'
# One of ours that carries another commit's name.
last() { # JQ: the newest artifact changed so
  jq ".artifacts[-1] |= ($1)" "$GITHUB_BOX/list.json" >"$box/list.new"
  mv "$box/list.new" "$GITHUB_BOX/list.json"
}
last ".workflow_run.head_repository_id = 7 | .workflow_run.head_sha = \"$first\""
refused "$second" 'not taken: .*: built at another commit'
# Another workflow's, or a pull request's run.
last ".workflow_run.head_sha = \"$second\" | .event = \"pull_request\""
refused "$second" 'not taken: .* on pull_request'
last '.event = "push" | .path = ".github/workflows/other.yaml"'
refused "$second" 'not taken: .* by .github/workflows/other.yaml'
dll 3 "$second"
refused "$second" 'CI has no mock player'
from=8 mock 7 "$second" "$second"
refused "$second" 'CI has no mock player'
# A mock that carries another core's name, as a stale file would.
mock 4 "$second" "$first"
refused "$second" 'has another core than the DLL'
entries=()
dll 3 "$second"
mock 5 "$second" "$second" 'no such loader'
refused "$second" 'does not run here'
echo 'tools_ci_build: passed'
