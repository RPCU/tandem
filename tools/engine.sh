#!/usr/bin/env bash
# The game's own code in a small Linux process, without the game
# (docs/architecture/testing.md, "The engine outside the game").
#
#   tools/engine.sh vm list [WORD] [--in CLASS]
#   tools/engine.sh vm call NAME [TYPE:VALUE...] [--in CLASS]
#   tools/engine.sh vm test                 what the VM does where a stand-in guesses
#   tools/engine.sh ... --scripts DIR       DIR's .reds compiled over the game's bundle
#
# Reads the local copies only: .cache/re/v2.51 (the exe and its address list)
# and ~/.cache/tandem/redscript-base. Exit 3, saying so, when they are absent.
# Env: TANDEM_HEAVY_RUN, a command put before each compile (a queue).
set -euo pipefail
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cache=${XDG_CACHE_HOME:-$HOME/.cache}/tandem
here=$root/tools/engine
read -ra run <<<"${TANDEM_HEAVY_RUN:-}"

skip() {
  echo "engine: skipped: $*" >&2
  exit 3
}

scripts=
args=()
while [ $# -gt 0 ]; do
  case $1 in
  --scripts)
    scripts=$(cd "$2" && pwd)
    shift 2
    ;;
  *)
    args+=("$1")
    shift
    ;;
  esac
done
[ "${args[0]:-}" = vm ] || {
  sed -n '2,14s/^# \{0,1\}//p' "$0" >&2
  exit 2
}
args=("${args[@]:1}")

python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import game; game.game_files()' "$here" 2>/dev/null ||
  skip "no local copy of the 2.51 exe (.cache/re/v2.51, tools/re/README.md)"
base=$cache/redscript-base/r6/cache/final.redscripts
[ -f "$base.bk" ] && base=$base.bk
[ -f "$base" ] || skip "no local copy of the game's script bundle (task scripts:check copies it)"

mkdir -p "$cache/engine"
key=$(cat "$here"/*.cpp "$here"/*.hpp | sha256sum | cut -c1-12)
library=$cache/engine/libengine-$key.so
if [ ! -f "$library" ]; then
  "${run[@]}" g++ -std=c++20 -O1 -g -shared -fPIC -mno-red-zone -o "$library.$$" \
    "$here/host.cpp" "$here/win32.cpp" -lpthread
  mv "$library.$$" "$library"
fi

[ "${args[0]:-}" = test ] && scripts=$here/scripts
bundle=$base
if [ -n "$scripts" ]; then
  key=$({ cat "$scripts"/*.reds && stat -L -c %Y%s "$base"; } | sha256sum | cut -c1-12)
  bundle=$cache/engine/bundle-$key.redscripts
  if [ ! -f "$bundle" ]; then
    scc=$cache/redscript/scc-0.5.32-$(sha256sum "$root/nix/redscript.nix" | cut -c1-12)/bin/scc
    [ -x "$scc" ] || skip "the redscript compiler is not built (task scripts:check builds it)"
    work=$(mktemp -d "$cache/engine/compile.XXXXXX")
    trap 'rm -rf "$work"' EXIT
    mkdir -p "$work/r6/scripts" "$work/r6/cache" "$work/r6/logs"
    ln -s "$scripts" "$work/r6/scripts/probe"
    ln -s "$base" "$work/r6/cache/final.redscripts"
    : >"$work/paths.txt"
    "${run[@]}" "$scc" -compile "$work/r6/scripts" -compilePathsFile "$work/paths.txt" \
      -outputCacheFile "$work/out.redscripts" >"$work/log" 2>&1 || {
      grep -v '^\[INFO' "$work/log" >&2
      exit 1
    }
    mv "$work/out.redscripts" "$bundle"
  fi
fi
if [ "${args[0]:-}" = test ]; then
  python3 "$here/probe_test.py" --library "$library" --bundle "$bundle"
else
  python3 "$here/vm.py" --library "$library" --bundle "$bundle" "${args[@]}"
fi
