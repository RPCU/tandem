#!/usr/bin/env bash
# tools/checks-once.sh: a pass is remembered, a failure is not, and any file
# the checks read makes them run again.
set -euo pipefail
cd "$(dirname "$0")/.."
box=$(mktemp -d)
trap 'rm -rf "$box"' EXIT
mkdir -p "$box/tree/tools" "$box/tree/scripts/tandem"
cp tools/checks-once.sh "$box/tree/tools/"
echo one >"$box/tree/scripts/tandem/A.reds"
export XDG_CACHE_HOME=$box/cache COUNT=$box/count
# shellcheck disable=SC2016 # (expanded by the check itself)
printf '#!/usr/bin/env bash\necho x >>"$COUNT"\n[ ! -e "$COUNT.edit" ] || echo three >scripts/tandem/A.reds\n[ ! -e "$COUNT.fail" ]\n' >"$box/check"
chmod +x "$box/check"
: >"$COUNT"
runs() { # WANT WHAT
  "$box/tree/tools/checks-once.sh" "$box/check" >/dev/null || true
  [ "$(wc -l <"$COUNT")" = "$1" ] || {
    echo "tools_checks_once: $2: $(wc -l <"$COUNT") checks, want $1"
    exit 1
  }
  echo "ok: $2"
}
touch "$COUNT.fail"
runs 1 "the first time"
runs 2 "a failure is not remembered"
rm "$COUNT.fail"
runs 3 "checked after the failure"
runs 3 "a pass is remembered"
echo two >"$box/tree/scripts/tandem/A.reds"
runs 4 "a script changed"
touch "$COUNT.edit"
echo four >"$box/tree/scripts/tandem/A.reds"
runs 5 "a script edited while it is checked"
rm "$COUNT.edit"
runs 6 "that edit is checked, not taken as passed"
runs 6 "then remembered"
mkdir -p "$box/cache/tandem/redscript-base" # (none until here: a fresh machine)
echo mod >"$box/cache/tandem/redscript-base/mod.reds"
runs 7 "another mod's script changed"
TANDEM_CHECKS=always runs 8 "asked to check always"

# --key: that hash alone (scripts-check.sh keeps its passes under it), the
# same for the same files and question, another for any other.
key() { "$box/tree/tools/checks-once.sh" --key "$@"; }
was=$(key a)
[ "$(key a)" = "$was" ] || { echo "tools_checks_once: --key: not the same twice" && exit 1; }
[ "$(key b)" != "$was" ] || { echo "tools_checks_once: --key: another question, the same hash" && exit 1; }
echo five >"$box/tree/scripts/tandem/A.reds"
[ "$(key a)" != "$was" ] || { echo "tools_checks_once: --key: a script changed, the same hash" && exit 1; }
was=$(key a)
echo mod2 >"$box/cache/tandem/redscript-base/mod2.reds"
[ "$(key a)" != "$was" ] || { echo "tools_checks_once: --key: another mod's script, the same hash" && exit 1; }
[ "$(wc -l <"$COUNT")" = 8 ] || { echo "tools_checks_once: --key ran the check" && exit 1; }
echo "ok: --key"
