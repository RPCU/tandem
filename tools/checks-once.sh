#!/usr/bin/env bash
# The checks before a deploy (task natives:check, scripts:check), once per
# content: files that passed are not checked again for each game started or
# role changed (scripts:check took 81 s on a loaded laptop, twice per change
# of build with two games, 2026-12-23). What passed: a hash of every file the
# checks read here (scripts, tweaks, plugin and core sources, the checks
# themselves) and of the other mods' scripts as last copied; kept 12 h, since
# a mod installed on the game machine meanwhile is seen only by a real check.
#
#   tools/checks-once.sh [CHECK-COMMAND...]   default: the two tasks
#   TANDEM_CHECKS=always   check whatever passed before
set -euo pipefail
cd "$(dirname "$0")/.."

[ $# -gt 0 ] || set -- task natives:check scripts:check
cache=${XDG_CACHE_HOME:-$HOME/.cache}/tandem
passed=$cache/checks-passed
base=${TANDEM_REDSCRIPT_BASE:-$cache/redscript-base}
mkdir -p "$passed"

print_of() {
  {
    echo "$*"
    find scripts/tandem tweaks plugin/src core/src core/include dist/exceptions.txt tools nix/redscript.nix Taskfile.yml \
      -type f ! -path '*/__pycache__/*' ! -path 'tools/scenarios/*' ! -path 'tools/pilot/*' -print0 2>/dev/null |
      LC_ALL=C sort -z | xargs -0 sha256sum
    find "$base" -type f -printf '%P %s %T@\n' 2>/dev/null | LC_ALL=C sort
  } | sha256sum | cut -c1-32
}

# Two games deploying at once: the second waits, then finds it passed.
exec 7>"$passed/lock"
flock 7
find "$passed" -type f ! -name lock -mmin +720 -delete
print=$(print_of "$@")
if [ "${TANDEM_CHECKS:-}" != always ] && [ -e "$passed/$print" ]; then
  echo "checks: these files passed at $(date -r "$passed/$print" +%H:%M): not checked again"
  exit 0
fi
"$@"
# (Named after: the check itself may have refreshed the other mods' copy.)
: >"$passed/$(print_of "$@")"
