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
#   tools/checks-once.sh --key [CHECK-COMMAND...]   that hash alone
#                        (scripts-check.sh keeps its passes under it)
#   TANDEM_CHECKS=always   check whatever passed before
set -euo pipefail
cd "$(dirname "$0")/.."

[ $# -gt 0 ] || set -- task natives:check scripts:check
cache=${XDG_CACHE_HOME:-$HOME/.cache}/tandem
passed=$cache/checks-passed
base=${TANDEM_REDSCRIPT_BASE:-$cache/redscript-base}
mkdir -p "$passed"

# The files here (a check that reads others needs them in this list; the
# scenarios and the pilot's routines, which record-names.py reads for names
# only, are left out on purpose: no deploy carries them), and the other mods'
# copy, which scripts:check itself refreshes.
ours_of() {
  {
    echo "$*"
    { find scripts/tandem tweaks plugin/src core/src core/include peer dist/exceptions.txt tools nix/redscript.nix \
      Taskfile.yml docs/research/data -type f ! -path '*/__pycache__/*' ! -path 'tools/scenarios/*' \
      ! -path 'tools/pilot/*' -print0 2>/dev/null || true; } | LC_ALL=C sort -z | xargs -0 sha256sum
  } | sha256sum | cut -c1-32
}
base_of() {
  { find "$base" -type f -printf '%P %s %T@\n' 2>/dev/null || true; } | LC_ALL=C sort | sha256sum | cut -c1-32
}

if [ "$1" = --key ]; then
  shift
  echo "$(ours_of "$@")-$(base_of)"
  exit 0
fi

# Two games deploying at once: the second waits, then finds it passed.
exec 7>"$passed/lock"
flock 7
find "$passed" -type f ! -name lock -mmin +720 -delete
ours=$(ours_of "$@")
print=$ours-$(base_of)
if [ "${TANDEM_CHECKS:-}" != always ] && [ -e "$passed/$print" ]; then
  echo "checks: these files passed at $(date -r "$passed/$print" +%H:%M): not checked again"
  exit 0
fi
"$@"
# A file changed while the check ran was perhaps not the one it read: nothing
# is kept, the next deploy checks it.
if [ "$(ours_of "$@")" != "$ours" ]; then
  echo "checks: passed, but files changed meanwhile: checked again next time"
  exit 0
fi
: >"$passed/$ours-$(base_of)"
