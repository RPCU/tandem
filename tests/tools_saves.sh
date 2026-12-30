#!/usr/bin/env bash
# tools/saves.sh on a folder that looks as an instance does (no game, no
# network): its own saves always come back whole, whatever was put, written by
# a test or stopped half way, and none of them is ever taken into the library.
set -euo pipefail
cd "$(dirname "$0")/.."
box=$(mktemp -d)
trap 'rm -rf "${box:?}"' EXIT
mkdir -p "$box/bin" "$box/manifests"
cat >"$box/bin/ssh" <<'SSH'
#!/usr/bin/env bash
exec bash -c "${!#}"
SSH
chmod +x "$box/bin/ssh"
export PATH=$box/bin:$PATH TANDEM_SAVES=$box/library TANDEM_SAVE_MANIFESTS=$box/manifests
export TANDEM_INSTANCE=fake-a GAME_DIR=$box/fake-a/game
saves="$box/fake-a/compatdata/pfx/drive_c/users/steamuser/Saved Games/CD Projekt Red/Cyberpunk 2077"
run=$box/fake-a/run
mkdir -p "$saves" "$GAME_DIR" "$run"
touch "$box/fake-a/.tandem-instance"
write() { # FOLDER TEXT
  mkdir -p "$saves/$1"
  echo "$2" >"$saves/$1/sav.dat"
  printf '{"Data":{"metadata":{"level":17.0,"gameVersion":"2.51","name":"A Person"}}}' >"$saves/$1/metadata.9.json"
  echo secret >"$saves/$1/more.txt"
}
state() { (cd "$saves" && find . -type f -exec sha256sum {} + | sort -k2); }
check() {
  [ "$2" = "$3" ] || {
    printf 'tools_saves: %s: got\n%s\nwant\n%s\n' "$1" "$2" "$3"
    exit 1
  }
}
refused() { # WHAT COMMAND…
  local what=$1
  shift
  if "$@" >/dev/null 2>&1; then echo "tools_saves: $what: not refused" && exit 1; fi
}
printf 'serves = smoke\nstory = a test\nplace = 1 2 3\nmade = by hand\n' >"$box/manifests/field.save"
write AutoSave-0 own-0
write QuickSave-0 own-1
echo settings >"$saves/user.gls"
own=$(state)
refused 'its own save taken' tools/saves.sh take field
refused 'a save not made put' tools/saves.sh put field
refused 'the Steam game' env TANDEM_INSTANCE=main tools/saves.sh back
check 'nothing done, nothing moved' "$(state)" "$own"
tools/saves.sh back
check 'back with nothing aside' "$(state)" "$own"

tools/saves.sh empty
check 'empty: only the settings' "$(cd "$saves" && find . -type f)" ./user.gls
write QuickSave-0 made-by-us
tools/saves.sh take field >/dev/null
tools/saves.sh have field
check 'what is kept' "$(cd "$box/library/field/QuickSave-0" && ls)" "$(printf 'metadata.9.json\nsav.dat')"
check 'its level and version' "$(sed -n '/^level\|^game/p' "$box/manifests/field.save")" "$(printf 'level = 17\ngame = 2.51')"
! grep -rq 'A Person' "$box/manifests" || { echo 'tools_saves: a name in the manifest' && exit 1; }
tools/saves.sh back
check 'its own back after a save was made' "$(state)" "$own"
check 'the test'"'"'s save kept' "$(cat "$run"/saves-made/*/QuickSave-0/sav.dat)" made-by-us

# Put over a save of the same name; a test writes beside it; put again; back.
tools/saves.sh put field
check 'put' "$(cat "$saves"/*/sav.dat) $(tools/saves.sh now)" 'made-by-us field'
write AutoSave-0 by-a-test
tools/saves.sh put field
check 'put again: alone' "$(cd "$saves" && find . -name sav.dat)" ./QuickSave-0/sav.dat
tools/saves.sh back
check 'its own back' "$(state) $(tools/saves.sh now)" "$own own"

# Stopped half way through setting aside, then through putting back.
mkdir "$run/saves-own.part" && mv "$saves/AutoSave-0" "$run/saves-own.part/"
tools/saves.sh put field
check 'put after a stop' "$(cat "$saves"/*/sav.dat)" made-by-us
tools/saves.sh back
check 'back after it' "$(state)" "$own"
mkdir "$run/saves-own.part" && mv "$saves/QuickSave-0" "$run/saves-own.part/"
tools/saves.sh back
check 'back goes on' "$(state)" "$own"
check 'the copy of its own' "$(cat "$run"/saves-kept/*/sav.dat)" "$(printf 'own-0\nown-1')"

# A library file that is not the one its manifest names is not here.
echo other >"$box/library/field/QuickSave-0/sav.dat"
refused 'another file' tools/saves.sh put field
check 'nothing moved by it' "$(state)" "$own"
echo "tools_saves: passed"
