#!/usr/bin/env bash
# tools/scenarios-seen.py on a repository of its own: a line a kept log holds
# is not named, one none holds is; what was found stays found without its log.
set -euo pipefail
cd "$(dirname "$0")/.."
box=$(mktemp -d)
trap 'rm -rf "$box"' EXIT
export TANDEM_LINES_SEEN=$box/seen.json
mkdir -p "$box/tools/scenarios" "$box/.cache/scenarios/one-010101"
cp tools/scenarios-seen.py "$box/tools/"
git -C "$box" init -q
cat >"$box/tools/scenarios/one.sh" <<'S'
# One
ensure host
expect 'doors: [0-9]{2,} opened by player [0-9]+' 5
name=$(since | tail -1)
expect "doors: \"$name\" closed \(no one near\)" 5
expect_partner 'doors: locked for good' 5
await_report 5 'doors: (one|two) here' doors
reject 'doors: never this'
S
log=$box/.cache/scenarios/one-010101/game.log
printf '%s\r\n' 'x doors: 12 opened by player 1' 'x doors: "front" closed (no one near)' >"$log"
want() { # WHAT EXPECTED: the lines it names, as "LINE PATTERN;"
  local got
  got=$("$box/tools/scenarios-seen.py" one | sed -nE 's/.*one\.sh:([0-9]+): warning: never seen in a log: (.*)/\1 \2/p' | paste -sd';' -)
  [ "$got" = "$2" ] || { echo "FAIL: $1: '$got', wanted '$2'" && exit 1; }
  echo "ok: $1"
}
want 'two lines met, two not' '6 doors: locked for good;7 doors: (one|two) here'
rm "$log"
echo 'x doors: two here' >"$box/.cache/scenarios/one-010101/partner.log"
touch -d '+1 minute' "$box/.cache/scenarios/one-010101/partner.log"
want 'found stays found; a newer log is read' '6 doors: locked for good'
rm -r "$box/.cache"
want 'no log, nothing to say' ''
echo "all passed"
