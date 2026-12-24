#!/usr/bin/env bash
# tools/instance.sh without / with, on a folder that looks like an instance:
# tandem taken out whole, no start left so unseen, put back as it was.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
box=$(mktemp -d)
trap 'rm -rf "$box"' EXIT
export GAME_HOST=local TANDEM_INSTANCES=$box/instances GAME_DIR=$box/player INSTANCE_ALLOW_FOREIGN=1
at=$box/instances/z
mkdir -p "$box/player" "$at"/game/{red4ext/plugins/tandem/recordings,r6/scripts/tandem,r6/scripts/other,r6/tweaks/tandem,bin/x64}
touch "$at/.tandem-instance" "$at/game/bin/x64/Cyberpunk2077.exe" "$at/game/r6/scripts/tandem/A.reds" "$at/game/r6/scripts/other/B.reds"
echo role=host >"$at/game/red4ext/plugins/tandem/tandem.ini"
before=$(cd "$at/game" && find . | sort)
tool() { "$here/tools/instance.sh" "$@"; }
bad() {
  echo "tools_without_tandem: $1" >&2
  exit 1
}

tool with z # nothing taken out: nothing to do
[ "$(cd "$at/game" && find . | sort)" = "$before" ] || bad "with changed an instance that had its tandem"
tool without z >/dev/null 2>&1
[ -z "$(find "$at/game" -path '*tandem*')" ] || bad "some of tandem stayed"
[ -f "$at/game/r6/scripts/other/B.reds" ] || bad "another mod went with it"
! tool without z >/dev/null 2>&1 || bad "taken out twice"
out=$(tool start z 2>&1) && bad "started without tandem unasked"
[[ $out == *"not put back"* ]] || bad "start's refusal says: $out"
! tool role z host >/dev/null 2>&1 || bad "a role written with tandem out"
tool -n with z >/dev/null 2>&1 || bad "a dry run says it failed"
[ -d "$at/without-tandem/r6/scripts/tandem" ] || bad "a dry run moved something"
# A deploy came meanwhile: the instance's own comes back, the other kept.
mkdir -p "$at/game/r6/scripts/tandem" && touch "$at/game/r6/scripts/tandem/New.reds"
tool with z >/dev/null 2>&1
[ "$(cd "$at/game" && find . | sort)" = "$before" ] || bad "not put back as it was"
[ "$(cat "$at/game/red4ext/plugins/tandem/tandem.ini")" = role=host ] || bad "its ini changed"
[ -f "$at/without-tandem.replaced/r6/scripts/tandem/New.reds" ] || bad "what stood in its place is lost"
[ ! -e "$at/without-tandem" ] || bad "without-tandem left behind"
echo "tools_without_tandem: ok"
