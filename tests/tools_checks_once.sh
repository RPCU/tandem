#!/usr/bin/env bash
# tools/checks-once.sh: a pass is remembered, a failure is not, and any file
# the checks read makes them run again.
set -euo pipefail
cd "$(dirname "$0")/.."
box=$(mktemp -d)
trap 'rm -rf "$box"' EXIT
mkdir -p "$box/tree/tools" "$box/tree/scripts/tandem" "$box/cache/tandem/redscript-base"
cp tools/checks-once.sh "$box/tree/tools/"
echo one >"$box/tree/scripts/tandem/A.reds"
export XDG_CACHE_HOME=$box/cache COUNT=$box/count
# shellcheck disable=SC2016 # (expanded by the check itself)
printf '#!/usr/bin/env bash\necho x >>"$COUNT"\n[ ! -e "$COUNT.fail" ]\n' >"$box/check"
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
echo mod >"$box/cache/tandem/redscript-base/mod.reds"
runs 5 "another mod's script changed"
TANDEM_CHECKS=always runs 6 "asked to check always"
