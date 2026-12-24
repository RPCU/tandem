#!/usr/bin/env bash
# The game's own code in a small Linux process, without the game
# (docs/architecture/testing.md, "The engine outside the game").
#
#   tools/engine.sh vm list [WORD] [--in CLASS]
#   tools/engine.sh vm call NAME [TYPE:VALUE...] [--in CLASS]
#   tools/engine.sh vm test                 what the VM does where a stand-in guesses
#   tools/engine.sh scripts [CLASS-PREFIX...]   tests/scripts in the game's VM
#   tools/engine.sh fall --test | fall [--late MS] [--height M] [--fps N]
#   tools/engine.sh street X Y Z [--late MS]    a V on real ground, in the game's PhysX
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
what=${args[0]:-}
case $what in
vm | scripts | fall | street) args=("${args[@]:1}") ;;
*)
  sed -n '2,17s/^# \{0,1\}//p' "$0" >&2
  exit 2
  ;;
esac

python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import game; game.game_files()' "$here" 2>/dev/null ||
  skip "no local copy of the 2.51 exe (.cache/re/v2.51, tools/re/README.md)"
base=$cache/redscript-base/r6/cache/final.redscripts
if [ "$what" != fall ] && [ "$what" != street ]; then
  [ -f "$base.bk" ] && base=$base.bk
  [ -f "$base" ] || skip "no local copy of the game's script bundle (task scripts:check copies it)"
fi

mkdir -p "$cache/engine"
key=$(cat "$here"/*.cpp "$here"/*.hpp | sha256sum | cut -c1-12)
library=$cache/engine/libengine-$key.so
if [ ! -f "$library" ]; then
  "${run[@]}" g++ -std=c++20 -O1 -g -shared -fPIC -mno-red-zone -o "$library.$$" \
    "$here/host.cpp" "$here/win32.cpp" -lpthread
  mv "$library.$$" "$library"
fi

case $what in
fall)
  python3 "$here/street.py" --library "$library" fall "${args[@]}"
  exit
  ;;
street)
  "$root/tools/archive/with-oodle.sh" "$here/street.py" --library "$library" street "${args[@]}"
  exit
  ;;
esac

# A folder's scripts over a bundle, the game's or one already compiled over it:
# $bundle, once per contents. redscript-cli and not scc, which refuses a bundle
# that is not the game's own; the same compiler, no other mod and no check.
over() { # DIR BASE
  local dir=$1 base=$2 key cli
  key=$({ cat "$dir"/*.reds && stat -L -c %Y%s "$base"; } | sha256sum | cut -c1-12)
  bundle=$cache/engine/bundle-$key.redscripts
  [ ! -f "$bundle" ] || return 0
  cli=$cache/redscript/cli-$(sha256sum "$root/nix/redscript.nix" | cut -c1-12)/bin/redscript-cli
  [ -x "$cli" ] || skip "redscript-cli is not built (task scripts:check builds it)"
  "${run[@]}" "$cli" compile -s "$dir" -b "$base" -o "$bundle.$$" >"$bundle.log" 2>&1 || true
  if [ ! -f "$bundle.$$" ]; then # (it ends with 0 on a script it refuses)
    grep -A4 ERROR "$bundle.log" >&2 || cat "$bundle.log" >&2
    rm -f "$bundle.log"
    exit 1
  fi
  mv "$bundle.$$" "$bundle"
  rm -f "$bundle.log"
}

bundle=$base
if [ "$what" = scripts ]; then
  # Our scripts with the other mods', as the game compiles them, then the tests.
  key=$({ cat "$root"/scripts/tandem/*.reds && stat -L -c %Y%s "$base"; } | sha256sum | cut -c1-12)
  ours=$cache/engine/ours-$key.redscripts
  [ -f "$ours" ] || TANDEM_REDSCRIPT_VERSIONS=0.5.32 TANDEM_BUNDLE_OUT=$ours \
    "${run[@]}" "$root/tools/scripts-check.sh" >&2
  # (Not Harsh.reds: what redscript-vm refuses on purpose, some of which the
  # compiler refuses too.)
  tests=$(mktemp -d "$cache/engine/tests.XXXXXX")
  trap 'rm -rf "$tests"' EXIT
  for file in "$root"/tests/scripts/*.reds; do
    [ "$(basename "$file")" = Harsh.reds ] || cp "$file" "$tests/"
  done
  over "$tests" "$ours"
  python3 "$here/scripts_test.py" --library "$library" --bundle "$bundle" "${args[@]}"
  exit
fi
[ "${args[0]:-}" = test ] && scripts=$here/scripts
[ -z "$scripts" ] || over "$scripts" "$base"
if [ "${args[0]:-}" = test ]; then
  python3 "$here/probe_test.py" --library "$library" --bundle "$bundle"
else
  python3 "$here/vm.py" --library "$library" --bundle "$bundle" "${args[@]}"
fi
