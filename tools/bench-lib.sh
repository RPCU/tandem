#!/usr/bin/env bash
# The plugin on Linux for the script tests, built by CI (bench.yaml).
#
# Usage: tools/bench-lib.sh key     what this tree's library depends on, as a digest
#        tools/bench-lib.sh fetch   the library of the newest CI run whose tree has that
#                                   digest, into ~/.cache/tandem/bench/KEY/ (gh)
# Without a run for it (local changes to core/, plugin/src, bench/ or
# peer/sim): push the branch, `gh workflow run bench --ref BRANCH`, fetch again.
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cache=${XDG_CACHE_HOME:-$HOME/.cache}/tandem/bench
repo=${TANDEM_REPO:-RPCU/tandem}
paths=(bench core plugin/src peer/sim CMakeLists.txt)

# The digest of those paths at a commit; of the work tree (its changes
# included) with none.
key_of() { # [COMMIT]
  if [ $# -gt 0 ]; then
    git -C "$root" ls-tree "$1" "${paths[@]}" | sha256sum | cut -c1-12
  elif [ -z "$(git -C "$root" status --porcelain -- "${paths[@]}")" ]; then
    key_of HEAD
  else
    { git -C "$root" ls-tree HEAD "${paths[@]}" && git -C "$root" diff HEAD -- "${paths[@]}"; } | sha256sum | cut -c1-12
  fi
}

case "${1:-}" in
key) key_of ;;
fetch)
  key=$(key_of)
  if [ -f "$cache/$key/libtandem_bench.so" ]; then
    echo "$cache/$key/libtandem_bench.so"
    exit 0
  fi
  while read -r id sha; do
    git -C "$root" cat-file -e "$sha^{commit}" 2>/dev/null || continue
    [ "$(key_of "$sha")" = "$key" ] || continue
    mkdir -p "$cache/$key"
    gh run download "$id" --repo "$repo" --name script-bench --dir "$cache/$key"
    echo "$cache/$key/libtandem_bench.so"
    exit 0
  done < <(gh run list --repo "$repo" --workflow bench --status success --limit 40 \
    --json databaseId,headSha -q '.[] | "\(.databaseId) \(.headSha)"')
  echo "bench-lib: no CI run built this tree's library ($key): push the branch, then fetch again" >&2
  exit 1
  ;;
*)
  sed -n '2,10p' "$0" >&2
  exit 2
  ;;
esac
