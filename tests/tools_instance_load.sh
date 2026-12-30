#!/usr/bin/env bash
# tools/instance.sh load, on a pretend game that answers its log to clicks and
# Spaces as 2.51 does, with and without a role, with and without Load Begone;
# then Load Begone put in and taken out of an instance.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
box=$(mktemp -d)
game=''
trap '[ -z "$game" ] || kill "$game" 2>/dev/null || true; rm -rf "$box"' EXIT
export GAME_HOST=local TANDEM_INSTANCES=$box/instances GAME_DIR=$box/player INSTANCE_ALLOW_FOREIGN=1
at=$box/instances/z
tool() { "$here/tools/instance.sh" "$@"; }
bad() {
  echo "tools_instance_load: $1" >&2
  [ ! -s "$box/out" ] || cat "$box/out" >&2
  exit 1
}
mkdir -p "$box/bin" "$box/player" "$at"/{run,game/red4ext/logs,game/red4ext/plugins/tandem,game/archive/pc/mod,game/bin/x64}
touch "$at/.tandem-instance" "$at/game/bin/x64/Cyberpunk2077.exe"
echo 'Starting Xwayland on :77' >"$at/run/launch.log"
cat >"$box/bin/xdotool" <<'X'
#!/usr/bin/env bash
case $* in *click*) echo click ;; *space*) echo space ;; esac >>"$KEYS"
X
chmod +x "$box/bin/xdotool"
export PATH=$box/bin:$PATH KEYS=$box/keys

# The pretend game. ROLE host|off, SKIPS 1: Load Begone's skips.
cat >"$box/game.sh" <<'G'
#!/usr/bin/env bash
log=$AT/game/red4ext/logs/tandem-1.log
say() { echo "[info] [tandem] $*" >>"$log"; }
pressed() { # KIND: a new one since the last look
  local n
  n=$(grep -c "^$1" "$KEYS" 2>/dev/null)
  [ "$n" -gt "${seen[$1]:-0}" ] && seen[$1]=$n
}
declare -A seen
sleep 0.2
[ "$ROLE" = off ] || say '[script] system attached'
say '[script] main menu world: not a game'
sleep 1
say '[script] coop: main menu closed (page root)'
place=title
[ "$SKIPS" = 0 ] || place=menu
while :; do
  file=$AT/game/red4ext/plugins/tandem/tandem.cmd
  [ ! -f "$file" ] || { queued+=("$(cat "$file")") && rm -f "$file"; }
  if [ "$place" != title ] && [ "$place" != loading ]; then
    for c in "${queued[@]}"; do say "command: $c"; done
    case ${queued[*]} in *health*) say 'test query: health = 100.0' ;; esac
    queued=()
  fi
  case $place in
  title)
    pressed click && say "a click lost"
    pressed space && place=menu
    ;;
  menu)
    pressed space
    if pressed click; then
      say '[script] coop: main menu closed (page root)'
      [ "$ROLE" = off ] || say '[script] system attached'
      place=loading
      sleep 1
      pressed space
    fi
    ;;
  loading)
    if [ "$SKIPS" = 1 ] || pressed space; then
      [ "$ROLE" = off ] || say '[script] in game, body 2'
      if [ "$ROLE" = off ]; then say '[script] playing (solo)'; else say '[script] playing'; fi
      place=world
    fi
    ;;
  esac
  sleep 0.1
done
G
play() { # ROLE SKIPS
  local start=$SECONDS
  : >"$KEYS"
  : >"$box/out"
  rm -f "$at"/game/red4ext/logs/*
  touch "$at/run/pid"
  sleep 0.1
  env TANDEM_INSTANCE_ID="$at" AT="$at" ROLE="$1" SKIPS="$2" bash "$box/game.sh" &
  game=$!
  timeout 100 "$here/tools/instance.sh" load z >"$box/out" 2>&1 || bad "role $1, skips $2: load failed"
  kill "$game"
  wait "$game" 2>/dev/null || true
  game=''
  grep -q 'playing (health 100.0), [0-9]* s from its launch' "$box/out" || bad "role $1, skips $2: no last word"
  [ "$(grep -c click "$KEYS")" = 1 ] || bad "role $1, skips $2: $(grep -c click "$KEYS") clicks, one was enough"
  ! grep -q 'a click lost' "$at"/game/red4ext/logs/* || bad "role $1, skips $2: a click under the title screen"
  # (The old waits alone were 40 s, 100 with no role.)
  ((SECONDS - start < 30)) || bad "role $1, skips $2: $((SECONDS - start)) s"
}
play host 0
play off 0
play host 1

# Load Begone in and out, a copy of it made up (its version as Windows keeps it).
from=$box/instances/loadbegone
out() { tool loadbegone z "$@" 2>&1; }
files() { (cd "$at/game" && find . -ipath '*loadbegone*' -type f | sort); }
echo mine >"$at/game/archive/pc/mod/LoadBegone.archive"
[[ $(out say) == *"off (an archive of it"* ]] || bad "say: $(out say)"
! out on >/dev/null || bad "put in with no copy on the machine"
mkdir -p "$from/red4ext/plugins/LoadBegone/scripts" "$from/archive/pc/mod"
version() { printf 'MZ..ProductVersion..%s..' "$1" | sed 's/\(.\)/\1\x00/g; s/\.\x00\.\x00/\x00\x00/g' >"$from/red4ext/plugins/LoadBegone/LoadBegone.dll"; }
echo new >"$from/archive/pc/mod/LoadBegone.archive"
touch "$from/red4ext/plugins/LoadBegone/scripts/Config.reds"
version 3.4.0
! out on >/dev/null || bad "3.4.0 put in: it ends the game on 2.51"
[ "$(cat "$at/game/archive/pc/mod/LoadBegone.archive")" = mine ] || bad "a refusal changed the instance"
version 3.5.1
[[ $(out on) == *"Load Begone 3.5.1: on"* ]] || bad "on: $(out say)"
[ "$(files | wc -l)" = 3 ] || bad "on left: $(files)"
grep -qx 'checkpoints = Vanilla' "$at/game/red4ext/plugins/mod_settings/user.ini" || bad "the Dogtown gate is the mod's"
[[ $(out off) == *"as most players have it"* ]] || bad "off: $(out say)"
[ -z "$(files)" ] || bad "off left: $(files)"
[ ! -e "$at/game/red4ext/plugins/mod_settings/user.ini" ] || bad "its settings stayed"
out on >/dev/null || bad "on again"
out on >/dev/null || bad "twice on"
# The player's whole mod set: left as it is.
touch "$at/game/red4ext/plugins/mod_settings/mod_settings.dll"
out off >/dev/null
[ "$(files | wc -l)" = 3 ] || bad "the player's own set was changed"
echo "tools_instance_load: ok"
