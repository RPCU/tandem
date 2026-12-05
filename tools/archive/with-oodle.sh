#!/usr/bin/env bash
# Runs a tools/archive script with Kraken available: Wine and the loader
# (tools/archive/oodle.c, built with mingw-w64) come from the repository's
# pinned nixpkgs (default.nix: wine, oodleLoader), fetched from the binary
# cache on the first call only; the game's own oo2ext_7_win64.dll is copied
# to ~/.cache/tandem/archive (TANDEM_OODLE_DLL: a local copy; else from the
# game on --host). Opt-in: neither the devenv shell nor CI has Wine.
#   tools/archive/with-oodle.sh tools/archive/sectors.py ARGS…   (task re:sectors)
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
mapfile -t built < <(nix-build "$root" -A oodleLoader -A wine --no-out-link)
export TANDEM_OODLE_EXE="${built[0]}/bin/oodle.exe"
export TANDEM_WINE="${built[1]}/bin/wine"
script=$1
shift
exec python3 -I "$script" "$@"
